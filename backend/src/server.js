import { loadConfig } from './config.js';
import { openDb, Store } from './db.js';
import { OpenAIClient } from './openai.js';
import { createApp } from './app.js';

const config = loadConfig();
const log = (o) => console.log(JSON.stringify({ t: new Date().toISOString(), ...o }));

if (!config.aiApiKey) {
  log({ level: 'warn', msg: 'AI_API_KEY не задан: /api/chat будет отвечать AI_NOT_CONFIGURED' });
}

const store = new Store(openDb(config.dbPath));
const openai = new OpenAIClient({
  apiKey: config.aiApiKey,
  baseUrl: config.aiBaseUrl,
  model: config.model,
  timeoutMs: config.requestTimeoutMs,
  retryDelayMs: config.retryDelayMs,
});
const app = createApp({ config, store, openai, log });
setInterval(() => app._rate.sweep(), 60_000).unref();

app.listen(config.port, () => log({ level: 'info', msg: 'listening', port: config.port }));
