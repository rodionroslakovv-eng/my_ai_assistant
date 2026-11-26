const num = (v, d) => (v !== undefined && v !== '' && !Number.isNaN(Number(v)) ? Number(v) : d);

/** Все настройки читаются из переменных окружения (.env). Ключ OpenAI живёт только здесь. */
export function loadConfig(env = process.env) {
  return {
    port: num(env.PORT, 3000),
    // Провайдер по умолчанию — Gemini через OpenAI-совместимый endpoint.
    // Для OpenAI задайте AI_BASE_URL=https://api.openai.com/v1 и AI_MODEL=gpt-4o-mini.
    aiApiKey: env.AI_API_KEY ?? env.GEMINI_API_KEY ?? env.OPENAI_API_KEY ?? '',
    aiBaseUrl: (
      env.AI_BASE_URL ?? 'https://generativelanguage.googleapis.com/v1beta/openai'
    ).replace(/\/$/, ''),
    model: env.AI_MODEL ?? 'gemini-3.8-flash',
    retryDelayMs: num(env.RETRY_DELAY_MS, 1500),
    requestTimeoutMs: num(env.REQUEST_TIMEOUT_MS, 30000),
    dbPath: env.DB_PATH ?? './data/assistant.db',
    adminToken: env.ADMIN_TOKEN ?? '',
    rateLimitMax: num(env.RATE_LIMIT_MAX, 20),
    rateLimitWindowMs: num(env.RATE_LIMIT_WINDOW_MS, 60000),
    maxMessageChars: num(env.MAX_MESSAGE_CHARS, 4000),
    maxImageBytes: num(env.MAX_IMAGE_BYTES, 4 * 1024 * 1024),
    contextMessages: num(env.CONTEXT_MESSAGES, 20),
    // Цены за 1 млн токенов (USD) — для оценки расходов в админ-панели.
    priceInPer1M: num(env.PRICE_IN_PER_1M, 0.3),
    priceOutPer1M: num(env.PRICE_OUT_PER_1M, 2.5),
  };
}
