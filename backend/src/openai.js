import { AppError } from './errors.js';

/**
 * Клиент OpenAI-совместимого Chat Completions API (Gemini, OpenAI и др.).
 * Ключ используется только здесь, на сервере.
 * Все сетевые и HTTP-ошибки превращаются в AppError без технических деталей.
 */
export class OpenAIClient {
  constructor({ apiKey, baseUrl, model, timeoutMs, retryDelayMs = 0, fetchImpl = fetch }) {
    this.retryDelayMs = retryDelayMs;
    this.apiKey = apiKey;
    this.baseUrl = baseUrl;
    this.model = model;
    this.timeoutMs = timeoutMs;
    this.fetch = fetchImpl;
  }

  /** Один повтор при перегрузке (429/503): у бесплатных ключей это обычное дело. */
  async #request(body, timeoutMs = this.timeoutMs) {
    try {
      return await this.#requestOnce(body, timeoutMs);
    } catch (e) {
      if (e?.code !== 'UPSTREAM_BUSY' || this.retryDelayMs < 0) throw e;
      await new Promise((r) => setTimeout(r, this.retryDelayMs));
      return this.#requestOnce(body, timeoutMs);
    }
  }

  async #requestOnce(body, timeoutMs) {
    if (!this.apiKey) {
      throw new AppError(503, 'AI_NOT_CONFIGURED', 'AI-сервис не настроен на сервере');
    }
    let res;
    try {
      res = await this.fetch(`${this.baseUrl}/chat/completions`, {
        method: 'POST',
        headers: { 'content-type': 'application/json', authorization: `Bearer ${this.apiKey}` },
        body: JSON.stringify({ model: this.model, ...body }),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch (e) {
      if (e?.name === 'TimeoutError' || e?.name === 'AbortError') {
        throw new AppError(504, 'TIMEOUT', 'AI не ответил вовремя. Попробуйте ещё раз');
      }
      throw new AppError(502, 'UPSTREAM_UNREACHABLE', 'Не удалось связаться с AI-сервисом');
    }
    if (!res.ok) {
      // Тело ответа OpenAI не пробрасываем клиенту, чтобы не раскрывать детали.
      await res.text().catch(() => '');
      if (res.status === 429 || res.status === 503) {
        throw new AppError(503, 'UPSTREAM_BUSY', 'AI перегружен, повторите чуть позже');
      }
      if (res.status === 401 || res.status === 403) {
        throw new AppError(502, 'UPSTREAM_AUTH', 'Ошибка конфигурации AI-сервиса');
      }
      if (res.status === 404) {
        throw new AppError(502, 'UPSTREAM_MODEL', 'Модель AI недоступна: проверьте AI_MODEL на сервере');
      }
      if (res.status === 400) {
        throw new AppError(400, 'AI_REJECTED', 'AI не смог обработать запрос');
      }
      throw new AppError(502, 'UPSTREAM_ERROR', 'Ошибка AI-сервиса');
    }
    return res;
  }

  /** Обычный ответ целиком. */
  async complete(messages, { temperature }) {
    const res = await this.#request({ messages, temperature });
    const data = await res.json().catch(() => null);
    const text = data?.choices?.[0]?.message?.content;
    if (typeof text !== 'string' || !text.trim()) {
      throw new AppError(502, 'UPSTREAM_EMPTY', 'AI вернул пустой ответ');
    }
    return {
      text,
      usage: {
        promptTokens: data.usage?.prompt_tokens ?? 0,
        completionTokens: data.usage?.completion_tokens ?? 0,
      },
    };
  }

  /** Потоковый ответ: асинхронный генератор кусков текста; итог usage — в return(). */
  async *stream(messages, { temperature }) {
    const res = await this.#request({
      messages,
      temperature,
      stream: true,
      stream_options: { include_usage: true },
    }, this.timeoutMs * 3); // поток живёт дольше обычного запроса
    const usage = { promptTokens: 0, completionTokens: 0 };
    const decoder = new TextDecoder();
    let buf = '';
    try {
      for await (const chunk of res.body) {
        buf += decoder.decode(chunk, { stream: true });
        let idx;
        while ((idx = buf.indexOf('\n')) >= 0) {
          const line = buf.slice(0, idx).trim();
          buf = buf.slice(idx + 1);
          if (!line.startsWith('data:')) continue;
          const payload = line.slice(5).trim();
          if (payload === '[DONE]') return usage;
          let json;
          try {
            json = JSON.parse(payload);
          } catch {
            continue;
          }
          if (json.usage) {
            usage.promptTokens = json.usage.prompt_tokens ?? 0;
            usage.completionTokens = json.usage.completion_tokens ?? 0;
          }
          const delta = json.choices?.[0]?.delta?.content;
          if (delta) yield delta;
        }
      }
    } catch (e) {
      if (e instanceof AppError) throw e;
      if (e?.name === 'TimeoutError' || e?.name === 'AbortError') {
        throw new AppError(504, 'TIMEOUT', 'AI не ответил вовремя. Попробуйте ещё раз');
      }
      throw new AppError(502, 'UPSTREAM_ERROR', 'Соединение с AI прервано');
    }
    return usage;
  }
}
