import { DatabaseSync } from 'node:sqlite';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';

/** Хранилище на SQLite: диалоги, сообщения, журнал запросов. */
export function openDb(path) {
  if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA foreign_keys = ON;
    CREATE TABLE IF NOT EXISTS conversations (
      id TEXT NOT NULL,
      client_id TEXT NOT NULL,
      title TEXT NOT NULL DEFAULT 'Новый чат',
      role TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (client_id, id)
    );
    CREATE TABLE IF NOT EXISTS messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      client_id TEXT NOT NULL,
      conversation_id TEXT NOT NULL,
      sender TEXT NOT NULL CHECK (sender IN ('user','assistant')),
      content TEXT NOT NULL,
      has_image INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      FOREIGN KEY (client_id, conversation_id) REFERENCES conversations(client_id, id) ON DELETE CASCADE
    );
    CREATE INDEX IF NOT EXISTS idx_messages_conv ON messages(client_id, conversation_id, id);
    CREATE TABLE IF NOT EXISTS request_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      ts INTEGER NOT NULL,
      client_id TEXT NOT NULL,
      conversation_id TEXT,
      status TEXT NOT NULL,
      error_code TEXT,
      latency_ms INTEGER NOT NULL,
      prompt_tokens INTEGER NOT NULL DEFAULT 0,
      completion_tokens INTEGER NOT NULL DEFAULT 0,
      cost_usd REAL NOT NULL DEFAULT 0
    );
    CREATE INDEX IF NOT EXISTS idx_log_ts ON request_log(ts);
  `);
  return db;
}

export class Store {
  constructor(db) {
    this.db = db;
  }

  getConversation(clientId, id) {
    return this.db
      .prepare('SELECT * FROM conversations WHERE client_id = ? AND id = ?')
      .get(clientId, id);
  }

  createConversation(clientId, id, role, now = Date.now()) {
    this.db
      .prepare(
        'INSERT INTO conversations (id, client_id, role, created_at, updated_at) VALUES (?,?,?,?,?)',
      )
      .run(id, clientId, role, now, now);
    return this.getConversation(clientId, id);
  }

  listConversations(clientId) {
    return this.db
      .prepare(
        `SELECT c.id, c.title, c.role, c.created_at AS createdAt, c.updated_at AS updatedAt,
                (SELECT content FROM messages m WHERE m.client_id = c.client_id
                   AND m.conversation_id = c.id ORDER BY m.id DESC LIMIT 1) AS lastMessage
           FROM conversations c WHERE c.client_id = ? ORDER BY c.updated_at DESC`,
      )
      .all(clientId);
  }

  deleteConversation(clientId, id) {
    const r = this.db
      .prepare('DELETE FROM conversations WHERE client_id = ? AND id = ?')
      .run(clientId, id);
    return r.changes > 0;
  }

  getMessages(clientId, conversationId, limit = 1000) {
    return this.db
      .prepare(
        `SELECT id, sender, content, has_image AS hasImage, created_at AS createdAt
           FROM messages WHERE client_id = ? AND conversation_id = ?
          ORDER BY id DESC LIMIT ?`,
      )
      .all(clientId, conversationId, limit)
      .reverse()
      .map((m) => ({ ...m, hasImage: !!m.hasImage }));
  }

  /** Пара «вопрос + ответ» сохраняется атомарно, только после успешного ответа AI. */
  saveExchange(clientId, conversationId, userText, hasImage, assistantText, now = Date.now()) {
    const ins = this.db.prepare(
      'INSERT INTO messages (client_id, conversation_id, sender, content, has_image, created_at) VALUES (?,?,?,?,?,?)',
    );
    this.db.exec('BEGIN');
    try {
      ins.run(clientId, conversationId, 'user', userText, hasImage ? 1 : 0, now);
      ins.run(clientId, conversationId, 'assistant', assistantText, 0, now + 1);
      const conv = this.getConversation(clientId, conversationId);
      const title = conv.title === 'Новый чат' ? makeTitle(userText) : conv.title;
      this.db
        .prepare('UPDATE conversations SET updated_at = ?, title = ? WHERE client_id = ? AND id = ?')
        .run(now + 1, title, clientId, conversationId);
      this.db.exec('COMMIT');
    } catch (e) {
      this.db.exec('ROLLBACK');
      throw e;
    }
  }

  logRequest(r) {
    this.db
      .prepare(
        `INSERT INTO request_log (ts, client_id, conversation_id, status, error_code, latency_ms,
                                  prompt_tokens, completion_tokens, cost_usd)
         VALUES (?,?,?,?,?,?,?,?,?)`,
      )
      .run(
        r.ts ?? Date.now(),
        r.clientId,
        r.conversationId ?? null,
        r.status,
        r.errorCode ?? null,
        r.latencyMs,
        r.promptTokens ?? 0,
        r.completionTokens ?? 0,
        r.costUsd ?? 0,
      );
  }

  stats(sinceTs = 0) {
    const total = this.db
      .prepare(
        `SELECT COUNT(*) AS requests,
                SUM(status = 'ok') AS ok,
                SUM(status = 'error') AS errors,
                COALESCE(AVG(latency_ms), 0) AS avgLatencyMs,
                COALESCE(SUM(prompt_tokens), 0) AS promptTokens,
                COALESCE(SUM(completion_tokens), 0) AS completionTokens,
                COALESCE(SUM(cost_usd), 0) AS costUsd
           FROM request_log WHERE ts >= ?`,
      )
      .get(sinceTs);
    const users = this.db
      .prepare(
        `SELECT client_id AS clientId, COUNT(*) AS requests, COALESCE(SUM(cost_usd),0) AS costUsd,
                MAX(ts) AS lastSeen
           FROM request_log WHERE ts >= ? GROUP BY client_id ORDER BY requests DESC LIMIT 20`,
      )
      .all(sinceTs);
    const errors = this.db
      .prepare(
        `SELECT error_code AS code, COUNT(*) AS count FROM request_log
          WHERE status = 'error' AND ts >= ? GROUP BY error_code ORDER BY count DESC`,
      )
      .all(sinceTs);
    const counts = this.db
      .prepare(
        `SELECT (SELECT COUNT(*) FROM conversations) AS conversations,
                (SELECT COUNT(*) FROM messages) AS messages,
                (SELECT COUNT(DISTINCT client_id) FROM conversations) AS users`,
      )
      .get();
    return {
      ...counts,
      requests: total.requests,
      ok: total.ok ?? 0,
      errors: total.errors ?? 0,
      avgLatencyMs: Math.round(total.avgLatencyMs),
      promptTokens: total.promptTokens,
      completionTokens: total.completionTokens,
      costUsd: Number(total.costUsd.toFixed(6)),
      topUsers: users.map((u) => ({ ...u, costUsd: Number(u.costUsd.toFixed(6)) })),
      errorsByCode: errors,
    };
  }
}

function makeTitle(text) {
  const t = text.replace(/\s+/g, ' ').trim();
  return t.length > 40 ? `${t.slice(0, 40)}…` : t || 'Новый чат';
}
