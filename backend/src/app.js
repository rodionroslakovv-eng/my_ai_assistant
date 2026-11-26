import express from 'express';
import { timingSafeEqual } from 'node:crypto';
import { AppError } from './errors.js';
import { ChatService } from './chatService.js';
import { RateLimiter } from './rateLimiter.js';
import { listRoles } from './roles.js';
import {
  validateChatBody,
  validateClientId,
  validateConversationId,
} from './validate.js';

function safeEqual(a, b) {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

/** Собирает Express-приложение из готовых зависимостей (для сервера и для тестов). */
export function createApp({ config, store, openai, log = () => {}, limiter }) {
  const app = express();
  const service = new ChatService({ store, openai, config, log });
  const rate =
    limiter ?? new RateLimiter({ max: config.rateLimitMax, windowMs: config.rateLimitWindowMs });

  app.disable('x-powered-by');
  // Лимит тела: изображение (base64 ≈ 4/3 размера) + запас на JSON.
  app.use(express.json({ limit: Math.ceil(config.maxImageBytes * 1.4) + 64 * 1024 }));

  app.use((req, res, next) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Cache-Control', 'no-store');
    next();
  });

  const clientId = (req) => validateClientId(req.get('x-client-id'));

  app.get('/api/health', (_req, res) => res.json({ success: true, status: 'ok' }));
  app.get('/api/roles', (_req, res) => res.json({ success: true, roles: listRoles() }));

  function limit(req) {
    const key = clientId(req);
    const r = rate.take(key);
    if (!r.allowed) {
      throw new AppError(429, 'RATE_LIMITED', 'Слишком много запросов. Подождите немного', {
        retryAfterSec: r.retryAfterSec,
      });
    }
    return key;
  }

  // Обязательный endpoint задания.
  app.post('/api/chat', async (req, res, next) => {
    try {
      const cid = limit(req);
      const input = validateChatBody(req.body, config);
      const out = await service.reply(cid, input);
      res.json({ success: true, ...out });
    } catch (e) {
      next(e);
    }
  });

  // Потоковая версия (Server-Sent Events).
  app.post('/api/chat/stream', async (req, res, next) => {
    let started = false;
    try {
      const cid = limit(req);
      const input = validateChatBody(req.body, config);
      const send = (event, data) => res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
      // Заголовки SSE отправляем только с первым куском: если AI упал раньше,
      // клиент получит обычный JSON с корректным HTTP-статусом.
      const begin = () => {
        if (started) return;
        started = true;
        res.status(200).set({
          'Content-Type': 'text/event-stream; charset=utf-8',
          'Cache-Control': 'no-cache',
          Connection: 'keep-alive',
          'X-Accel-Buffering': 'no',
        });
        res.flushHeaders();
      };
      const out = await service.replyStream(cid, input, (delta) => {
        begin();
        send('delta', { text: delta });
      });
      begin();
      send('done', { success: true, conversationId: out.conversationId });
      res.end();
    } catch (e) {
      if (!started) return next(e);
      const err = e instanceof AppError ? e : new AppError(500, 'INTERNAL', 'Внутренняя ошибка сервера');
      res.write(`event: error\ndata: ${JSON.stringify({ success: false, error: { code: err.code, message: err.message } })}\n\n`);
      res.end();
    }
  });

  app.get('/api/conversations', (req, res, next) => {
    try {
      res.json({ success: true, conversations: store.listConversations(clientId(req)) });
    } catch (e) {
      next(e);
    }
  });

  app.get('/api/conversations/:id/messages', (req, res, next) => {
    try {
      const cid = clientId(req);
      const id = validateConversationId(req.params.id);
      const conv = store.getConversation(cid, id);
      if (!conv) throw new AppError(404, 'NOT_FOUND', 'Диалог не найден');
      res.json({
        success: true,
        conversation: { id: conv.id, title: conv.title, role: conv.role, createdAt: conv.created_at },
        messages: store.getMessages(cid, id),
      });
    } catch (e) {
      next(e);
    }
  });

  app.delete('/api/conversations/:id', (req, res, next) => {
    try {
      const cid = clientId(req);
      const ok = store.deleteConversation(cid, validateConversationId(req.params.id));
      if (!ok) throw new AppError(404, 'NOT_FOUND', 'Диалог не найден');
      res.json({ success: true });
    } catch (e) {
      next(e);
    }
  });

  // Панель администратора: статистика запросов, пользователей и расходов.
  app.get('/api/admin/stats', (req, res, next) => {
    try {
      const token = req.get('x-admin-token') ?? '';
      if (!config.adminToken || !safeEqual(token, config.adminToken)) {
        throw new AppError(403, 'FORBIDDEN', 'Доступ запрещён');
      }
      const days = Math.min(Math.max(Number(req.query.days) || 30, 1), 365);
      res.json({ success: true, days, stats: store.stats(Date.now() - days * 86_400_000) });
    } catch (e) {
      next(e);
    }
  });

  app.use((_req, _res, next) => next(new AppError(404, 'NOT_FOUND', 'Маршрут не найден')));

  // eslint-disable-next-line no-unused-vars
  app.use((err, _req, res, _next) => {
    let e = err;
    if (err?.type === 'entity.too.large') {
      e = new AppError(413, 'PAYLOAD_TOO_LARGE', 'Запрос слишком большой');
    } else if (err?.type === 'entity.parse.failed' || err instanceof SyntaxError) {
      e = new AppError(400, 'BAD_JSON', 'Некорректный JSON');
    } else if (!(err instanceof AppError)) {
      log({ level: 'error', msg: 'unhandled', error: String(err?.stack ?? err) });
      e = new AppError(500, 'INTERNAL', 'Внутренняя ошибка сервера');
    }
    if (e.extra?.retryAfterSec) res.set('Retry-After', String(e.extra.retryAfterSec));
    res.status(e.status).json({
      success: false,
      error: { code: e.code, message: e.message, ...e.extra },
    });
  });

  app._rate = rate;
  return app;
}
