import { test, describe, after } from 'node:test';
import assert from 'node:assert/strict';
import { startFakeOpenAI, okReply, startApp } from './helpers.js';

const cleanup = [];
after(async () => { for (const c of cleanup) await c(); });

async function setup(handler = okReply(), env) {
  const fake = await startFakeOpenAI(handler);
  const app = await startApp({ fake, env });
  cleanup.push(app.close, fake.close);
  return { fake, ...app };
}

describe('POST /api/chat', () => {
  test('успех: формат ответа из задания и вызов OpenAI с ключом сервера', async () => {
    const { api, fake } = await setup(okReply('Flutter — это UI-фреймворк'));
    const r = await api('/api/chat', {
      method: 'POST',
      body: { message: 'Что такое Flutter?', conversationId: 'conv_001' },
    });
    assert.equal(r.status, 200);
    assert.deepEqual(await r.json(), {
      success: true,
      reply: 'Flutter — это UI-фреймворк',
      conversationId: 'conv_001',
    });
    assert.equal(fake.calls.length, 1);
    assert.equal(fake.calls[0].headers.authorization, 'Bearer sk-test');
    assert.equal(fake.calls[0].body.messages[0].role, 'system');
    assert.equal(fake.calls[0].body.messages.at(-1).content, 'Что такое Flutter?');
  });

  test('conversationId создаётся сервером, если не передан', async () => {
    const { api } = await setup();
    const j = await (await api('/api/chat', { method: 'POST', body: { message: 'hi' } })).json();
    assert.match(j.conversationId, /^conv_/);
  });

  test('контекст диалога: второй запрос содержит предыдущие реплики', async () => {
    const { api, fake } = await setup();
    const body = (m) => ({ message: m, conversationId: 'c1' });
    await api('/api/chat', { method: 'POST', body: body('первый') });
    await api('/api/chat', { method: 'POST', body: body('второй') });
    const msgs = fake.calls[1].body.messages.map((m) => m.content);
    assert.ok(msgs.includes('первый'));
    assert.ok(msgs.includes('Привет!'));
    assert.equal(msgs.at(-1), 'второй');
  });

  test('роль меняет system prompt и сохраняется в диалоге', async () => {
    const { api, fake } = await setup();
    await api('/api/chat', { method: 'POST', body: { message: 'x', conversationId: 'c1', role: 'translator' } });
    assert.match(fake.calls[0].body.messages[0].content, /переводчик/);
    await api('/api/chat', { method: 'POST', body: { message: 'y', conversationId: 'c1' } });
    assert.match(fake.calls[1].body.messages[0].content, /переводчик/);
  });

  test('контекст ограничен CONTEXT_MESSAGES', async () => {
    const { api, fake } = await setup(okReply(), { CONTEXT_MESSAGES: '4' });
    for (let i = 0; i < 5; i++) {
      await api('/api/chat', { method: 'POST', body: { message: `m${i}`, conversationId: 'c1' } });
    }
    // system + 4 из истории + новое сообщение
    assert.equal(fake.calls.at(-1).body.messages.length, 6);
  });

  test('изображение уходит в OpenAI как image_url, в БД хранится только флаг', async () => {
    const { api, fake, store, client } = await setup();
    const img = 'data:image/png;base64,iVBORw0KGgo=';
    const r = await api('/api/chat', { method: 'POST', body: { message: 'что тут?', conversationId: 'c1', image: img } });
    assert.equal(r.status, 200);
    const last = fake.calls[0].body.messages.at(-1).content;
    assert.equal(last[1].image_url.url, img);
    const stored = store.getMessages(client, 'c1');
    assert.equal(stored[0].hasImage, true);
    assert.ok(!JSON.stringify(stored).includes('iVBOR'));
  });
});

describe('Валидация', () => {
  const bad = [
    ['нет message', {}, 'BAD_MESSAGE'],
    ['message не строка', { message: 5 }, 'BAD_MESSAGE'],
    ['пустое сообщение', { message: '   ' }, 'EMPTY_MESSAGE'],
    ['слишком длинное', { message: 'a'.repeat(5000) }, 'MESSAGE_TOO_LONG'],
    ['плохой conversationId', { message: 'x', conversationId: '../etc' }, 'BAD_CONVERSATION_ID'],
    ['неизвестная роль', { message: 'x', role: 'hacker' }, 'BAD_ROLE'],
    ['плохое изображение', { message: 'x', image: 'http://evil/x.png' }, 'BAD_IMAGE'],
  ];
  for (const [name, body, code] of bad) {
    test(name, async () => {
      const { api, fake } = await setup();
      const r = await api('/api/chat', { method: 'POST', body });
      assert.equal(r.status, 400);
      const j = await r.json();
      assert.equal(j.success, false);
      assert.equal(j.error.code, code);
      assert.equal(fake.calls.length, 0, 'до OpenAI невалидный запрос не доходит');
    });
  }

  test('массив вместо объекта и битый JSON', async () => {
    const { api } = await setup();
    assert.equal((await api('/api/chat', { method: 'POST', body: [] })).status, 400);
    const r = await api('/api/chat', { method: 'POST', body: '{oops', headers: { 'content-type': 'application/json' } });
    assert.equal(r.status, 400);
    assert.equal((await r.json()).error.code, 'BAD_JSON');
  });

  test('без X-Client-Id → 400', async () => {
    const { api } = await setup();
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' }, cid: null });
    assert.equal(r.status, 400);
  });

  test('большое изображение → 413', async () => {
    const { api } = await setup(okReply(), { MAX_IMAGE_BYTES: '100' });
    const big = `data:image/png;base64,${'A'.repeat(400)}`;
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x', image: big } });
    assert.equal(r.status, 413);
  });
});

describe('Ошибки AI и безопасность', () => {
  test('ошибка OpenAI 401: клиент не видит деталей, сообщение не сохраняется', async () => {
    const { api, store, client } = await setup((_r, _b, res) => {
      res.statusCode = 401;
      res.end('{"error":{"message":"Incorrect API key sk-test-LEAK"}}');
    });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x', conversationId: 'c1' } });
    const text = await r.text();
    assert.equal(r.status, 502);
    assert.ok(!text.includes('sk-test'));
    assert.equal(store.getMessages(client, 'c1').length, 0);
  });

  test('OpenAI 429 → 503 UPSTREAM_BUSY', async () => {
    const { api } = await setup((_r, _b, res) => { res.statusCode = 429; res.end('{}'); });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 503);
    assert.equal((await r.json()).error.code, 'UPSTREAM_BUSY');
  });

  test('перегрузка 503 лечится одним повтором', async () => {
    let n = 0;
    const { api, fake } = await setup((req, b, res) => {
      if (n++ === 0) { res.statusCode = 503; return res.end('{}'); }
      okReply('после повтора')(req, b, res);
    });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 200);
    assert.equal((await r.json()).reply, 'после повтора');
    assert.equal(fake.calls.length, 2);
  });

  test('404 (неверная модель) → понятная ошибка конфигурации', async () => {
    const { api } = await setup((_r, _b, res) => { res.statusCode = 404; res.end('{}'); });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 502);
    assert.equal((await r.json()).error.code, 'UPSTREAM_MODEL');
  });

  test('OpenAI 500 → 502', async () => {
    const { api } = await setup((_r, _b, res) => { res.statusCode = 500; res.end('boom'); });
    assert.equal((await api('/api/chat', { method: 'POST', body: { message: 'x' } })).status, 502);
  });

  test('таймаут OpenAI → 504 TIMEOUT', async () => {
    const { api } = await setup(() => { /* не отвечаем */ }, { REQUEST_TIMEOUT_MS: '200' });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 504);
    assert.equal((await r.json()).error.code, 'TIMEOUT');
  });

  test('пустой ответ AI → 502', async () => {
    const { api } = await setup((_r, _b, res) => { res.end(JSON.stringify({ choices: [] })); });
    assert.equal((await api('/api/chat', { method: 'POST', body: { message: 'x' } })).status, 502);
  });

  test('нет ключа → 503 AI_NOT_CONFIGURED', async () => {
    const { api } = await setup(okReply(), { AI_API_KEY: '' });
    const r = await api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 503);
    assert.equal((await r.json()).error.code, 'AI_NOT_CONFIGURED');
  });

  test('повтор после ошибки не дублирует сообщение в истории', async () => {
    let fail = true;
    const { api, store, client } = await setup((req, b, res) => {
      if (fail) { res.statusCode = 500; return res.end('x'); }
      okReply()(req, b, res);
    });
    const body = { message: 'повтори меня', conversationId: 'c1' };
    await api('/api/chat', { method: 'POST', body });
    fail = false;
    await api('/api/chat', { method: 'POST', body });
    assert.equal(store.getMessages(client, 'c1').filter((m) => m.sender === 'user').length, 1);
  });

  test('rate limit: после лимита 429 и Retry-After', async () => {
    const { api, fake } = await setup(okReply(), { RATE_LIMIT_MAX: '2' });
    const post = () => api('/api/chat', { method: 'POST', body: { message: 'x' } });
    assert.equal((await post()).status, 200);
    assert.equal((await post()).status, 200);
    const r = await post();
    assert.equal(r.status, 429);
    assert.ok(Number(r.headers.get('retry-after')) >= 1);
    assert.equal(fake.calls.length, 2);
    // другой клиент не затронут
    const other = await api('/api/chat', { method: 'POST', body: { message: 'x' }, cid: 'other-client-22' });
    assert.equal(other.status, 200);
  });

  test('невалидные запросы тоже считаются в лимит (защита от перебора)', async () => {
    const { api } = await setup(okReply(), { RATE_LIMIT_MAX: '1' });
    await api('/api/chat', { method: 'POST', body: {} });
    assert.equal((await api('/api/chat', { method: 'POST', body: {} })).status, 429);
  });

  test('журнал запросов не содержит текста сообщений и ключа', async () => {
    const { api, logs } = await setup(okReply('секретный ответ'));
    await api('/api/chat', { method: 'POST', body: { message: 'секретный вопрос', conversationId: 'c1' } });
    const dump = JSON.stringify(logs);
    assert.ok(logs.length > 0);
    assert.ok(!dump.includes('секретный'));
    assert.ok(!dump.includes('sk-test'));
  });
});

describe('Streaming', () => {
  const sse = (chunks, usage) => (_r, _b, res) => {
    res.setHeader('content-type', 'text/event-stream');
    for (const c of chunks) res.write(`data: ${JSON.stringify({ choices: [{ delta: { content: c } }] })}\n\n`);
    if (usage) res.write(`data: ${JSON.stringify({ choices: [], usage })}\n\n`);
    res.end('data: [DONE]\n\n');
  };

  test('куски приходят по SSE и итог сохраняется', async () => {
    const { api, store, client } = await setup(sse(['Hel', 'lo ', 'мир'], { prompt_tokens: 7, completion_tokens: 3 }));
    const r = await api('/api/chat/stream', { method: 'POST', body: { message: 'hi', conversationId: 'c1' } });
    assert.equal(r.status, 200);
    assert.match(r.headers.get('content-type'), /text\/event-stream/);
    const text = await r.text();
    const deltas = [...text.matchAll(/event: delta\ndata: (.*)\n/g)].map((m) => JSON.parse(m[1]).text);
    assert.deepEqual(deltas, ['Hel', 'lo ', 'мир']);
    assert.match(text, /event: done/);
    assert.equal(store.getMessages(client, 'c1')[1].content, 'Hello мир');
    assert.equal(store.stats().promptTokens, 7);
  });

  test('ошибка до начала потока → обычный JSON с кодом', async () => {
    const { api } = await setup(okReply());
    const r = await api('/api/chat/stream', { method: 'POST', body: { message: '' } });
    assert.equal(r.status, 400);
  });

  test('ошибка апстрима до первого байта → JSON 502', async () => {
    const { api } = await setup((_r, _b, res) => { res.statusCode = 500; res.end('x'); });
    const r = await api('/api/chat/stream', { method: 'POST', body: { message: 'x' } });
    assert.equal(r.status, 502);
  });
});

describe('Диалоги', () => {
  test('список, чтение, удаление и изоляция между клиентами', async () => {
    const { api } = await setup();
    await api('/api/chat', { method: 'POST', body: { message: 'Первый вопрос про Flutter', conversationId: 'c1' } });
    await api('/api/chat', { method: 'POST', body: { message: 'Второй', conversationId: 'c2' } });

    const list = (await (await api('/api/conversations')).json()).conversations;
    assert.deepEqual(list.map((c) => c.id).sort(), ['c1', 'c2']);
    assert.equal(list.find((c) => c.id === 'c1').title, 'Первый вопрос про Flutter');

    const msgs = await (await api('/api/conversations/c1/messages')).json();
    assert.deepEqual(msgs.messages.map((m) => m.sender), ['user', 'assistant']);

    // чужой клиент не видит и не удаляет чужое
    assert.equal((await api('/api/conversations/c1/messages', { cid: 'other-client-22' })).status, 404);
    assert.equal((await api('/api/conversations/c1', { method: 'DELETE', cid: 'other-client-22' })).status, 404);

    assert.equal((await api('/api/conversations/c1', { method: 'DELETE' })).status, 200);
    assert.equal((await api('/api/conversations/c1/messages')).status, 404);
    assert.equal((await (await api('/api/conversations')).json()).conversations.length, 1);
  });

  test('роли доступны списком', async () => {
    const { api } = await setup();
    const j = await (await api('/api/roles')).json();
    assert.deepEqual(j.roles.map((r) => r.id).sort(), ['consultant', 'cyber', 'programmer', 'teacher', 'translator']);
  });
});

describe('Админ-панель', () => {
  test('требует токен', async () => {
    const { api } = await setup();
    assert.equal((await api('/api/admin/stats')).status, 403);
    assert.equal((await api('/api/admin/stats', { headers: { 'x-admin-token': 'wrong' } })).status, 403);
  });

  test('отключена, если ADMIN_TOKEN не задан', async () => {
    const { api } = await setup(okReply(), { ADMIN_TOKEN: '' });
    assert.equal((await api('/api/admin/stats', { headers: { 'x-admin-token': '' } })).status, 403);
  });

  test('статистика: запросы, ошибки, токены, стоимость, пользователи', async () => {
    let fail = false;
    const { api } = await setup((req, b, res) => {
      if (fail) { res.statusCode = 500; return res.end('x'); }
      okReply('ok', { prompt_tokens: 1000, completion_tokens: 500 })(req, b, res);
    });
    await api('/api/chat', { method: 'POST', body: { message: 'a', conversationId: 'c1' } });
    await api('/api/chat', { method: 'POST', body: { message: 'b', conversationId: 'c1' } });
    fail = true;
    await api('/api/chat', { method: 'POST', body: { message: 'c', conversationId: 'c1' } });
    await api('/api/chat', { method: 'POST', body: { message: 'd', conversationId: 'c9' }, cid: 'other-client-22' });

    const j = await (await api('/api/admin/stats', { headers: { 'x-admin-token': 'adm-secret' } })).json();
    const s = j.stats;
    assert.equal(s.requests, 4);
    assert.equal(s.ok, 2);
    assert.equal(s.errors, 2);
    assert.equal(s.promptTokens, 2000);
    assert.equal(s.completionTokens, 1000);
    // 2000*0.30/1e6 + 1000*2.50/1e6 = 0.0031
    assert.equal(s.costUsd, 0.0031);
    assert.equal(s.users, 2);
    assert.equal(s.topUsers[0].requests, 3);
    assert.deepEqual(s.errorsByCode, [{ code: 'UPSTREAM_ERROR', count: 2 }]);
  });
});

test('неизвестный маршрут → 404 JSON', async () => {
  const { api } = await setup();
  const r = await api('/api/nope');
  assert.equal(r.status, 404);
  assert.equal((await r.json()).success, false);
});
