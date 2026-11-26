import { AppError } from './errors.js';
import { DEFAULT_ROLE, getRole } from './roles.js';

/**
 * Бизнес-логика чата: подготовка контекста, вызов AI, сохранение истории и учёт расходов.
 * Не зависит от Express — удобно тестировать отдельно.
 */
export class ChatService {
  constructor({ store, openai, config, log }) {
    this.store = store;
    this.openai = openai;
    this.config = config;
    this.log = log;
  }

  /** Находит диалог или создаёт его (id может придумать клиент, например conv_001). */
  ensureConversation(clientId, id, role) {
    let conv = this.store.getConversation(clientId, id);
    if (!conv) conv = this.store.createConversation(clientId, id, role ?? DEFAULT_ROLE);
    return conv;
  }

  /** system prompt роли + последние N сообщений истории + новое сообщение пользователя. */
  buildMessages(clientId, conv, roleId, text, image) {
    const role = getRole(roleId ?? conv.role) ?? getRole(DEFAULT_ROLE);
    const history = this.store
      .getMessages(clientId, conv.id, this.config.contextMessages)
      .map((m) => ({
        role: m.sender === 'user' ? 'user' : 'assistant',
        content: m.hasImage ? `${m.content}\n[к сообщению было приложено изображение]` : m.content,
      }));
    const userContent = image
      ? [
          { type: 'text', text },
          { type: 'image_url', image_url: { url: image } },
        ]
      : text;
    return {
      role,
      messages: [{ role: 'system', content: role.prompt }, ...history, { role: 'user', content: userContent }],
    };
  }

  cost({ promptTokens, completionTokens }) {
    return (
      (promptTokens * this.config.priceInPer1M + completionTokens * this.config.priceOutPer1M) /
      1_000_000
    );
  }

  #record(clientId, convId, started, status, usage, errorCode) {
    const u = usage ?? { promptTokens: 0, completionTokens: 0 };
    const entry = {
      clientId,
      conversationId: convId,
      status,
      errorCode,
      latencyMs: Date.now() - started,
      promptTokens: u.promptTokens,
      completionTokens: u.completionTokens,
      costUsd: this.cost(u),
    };
    this.store.logRequest(entry);
    this.log({ level: status === 'ok' ? 'info' : 'warn', msg: 'chat', ...entry });
  }

  #prepare(clientId, input) {
    const convId = input.conversationId ?? `conv_${Date.now().toString(36)}`;
    const conv = this.ensureConversation(clientId, convId, input.role);
    if (input.role && input.role !== conv.role) {
      this.store.db
        .prepare('UPDATE conversations SET role = ? WHERE client_id = ? AND id = ?')
        .run(input.role, clientId, convId);
      conv.role = input.role;
    }
    return conv;
  }

  async reply(clientId, input) {
    const started = Date.now();
    const conv = this.#prepare(clientId, input);
    const { role, messages } = this.buildMessages(clientId, conv, input.role, input.text, input.image);
    try {
      const { text, usage } = await this.openai.complete(messages, { temperature: role.temperature });
      this.store.saveExchange(clientId, conv.id, input.text, !!input.image, text);
      this.#record(clientId, conv.id, started, 'ok', usage);
      return { reply: text, conversationId: conv.id };
    } catch (e) {
      this.#record(clientId, conv.id, started, 'error', null, e.code ?? 'INTERNAL');
      throw e;
    }
  }

  /** Потоковая версия: onChunk вызывается по мере поступления текста. */
  async replyStream(clientId, input, onChunk) {
    const started = Date.now();
    const conv = this.#prepare(clientId, input);
    const { role, messages } = this.buildMessages(clientId, conv, input.role, input.text, input.image);
    let full = '';
    let usage = { promptTokens: 0, completionTokens: 0 };
    try {
      const gen = this.openai.stream(messages, { temperature: role.temperature });
      while (true) {
        const { value, done } = await gen.next();
        if (done) {
          usage = value ?? usage;
          break;
        }
        full += value;
        onChunk(value);
      }
      if (!full.trim()) throw new AppError(502, 'UPSTREAM_EMPTY', 'AI вернул пустой ответ');
      this.store.saveExchange(clientId, conv.id, input.text, !!input.image, full);
      this.#record(clientId, conv.id, started, 'ok', usage);
      return { conversationId: conv.id };
    } catch (e) {
      this.#record(clientId, conv.id, started, 'error', null, e.code ?? 'INTERNAL');
      throw e;
    }
  }
}
