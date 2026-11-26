import http from 'node:http';
import { loadConfig } from '../src/config.js';
import { openDb, Store } from '../src/db.js';
import { OpenAIClient } from '../src/openai.js';
import { createApp } from '../src/app.js';

/** Фейковый OpenAI: поведение задаётся функцией handler(req, body, res). */
export async function startFakeOpenAI(handler) {
  const calls = [];
  const server = http.createServer((req, res) => {
    let raw = '';
    req.on('data', (c) => (raw += c));
    req.on('end', () => {
      const body = raw ? JSON.parse(raw) : {};
      calls.push({ headers: req.headers, body });
      handler(req, body, res);
    });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  return {
    url: `http://127.0.0.1:${server.address().port}/v1`,
    calls,
    close: () => new Promise((r) => { server.closeAllConnections?.(); server.close(r); }),
  };
}

export const okReply = (text = 'Привет!', usage = { prompt_tokens: 10, completion_tokens: 5 }) =>
  (_req, _body, res) => {
    res.setHeader('content-type', 'application/json');
    res.end(JSON.stringify({ choices: [{ message: { content: text } }], usage }));
  };

export async function startApp({ fake, env = {} } = {}) {
  const config = loadConfig({
    AI_API_KEY: 'sk-test',
    AI_BASE_URL: fake.url,
    RETRY_DELAY_MS: '0',
    DB_PATH: ':memory:',
    ADMIN_TOKEN: 'adm-secret',
    REQUEST_TIMEOUT_MS: '500',
    ...env,
  });
  const store = new Store(openDb(':memory:'));
  const logs = [];
  const openai = new OpenAIClient({
    apiKey: config.aiApiKey,
    baseUrl: config.aiBaseUrl,
    model: config.model,
    timeoutMs: config.requestTimeoutMs,
    retryDelayMs: config.retryDelayMs,
  });
  const app = createApp({ config, store, openai, log: (o) => logs.push(o) });
  const server = await new Promise((r) => {
    const s = app.listen(0, '127.0.0.1', () => r(s));
  });
  const base = `http://127.0.0.1:${server.address().port}`;
  const client = 'client-aaaa-1111';
  const api = (path, { method = 'GET', body, headers = {}, cid = client } = {}) =>
    fetch(base + path, {
      method,
      headers: {
        ...(body !== undefined ? { 'content-type': 'application/json' } : {}),
        ...(cid ? { 'x-client-id': cid } : {}),
        ...headers,
      },
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
    });
  return {
    api,
    store,
    logs,
    app,
    client,
    close: () => new Promise((r) => { server.closeAllConnections?.(); server.close(r); }),
  };
}
