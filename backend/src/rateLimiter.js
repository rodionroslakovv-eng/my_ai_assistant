/** Скользящее окно: не более [max] запросов за [windowMs] на один ключ (клиент). */
export class RateLimiter {
  constructor({ max, windowMs, now = () => Date.now() }) {
    this.max = max;
    this.windowMs = windowMs;
    this.now = now;
    this.hits = new Map();
  }

  /** Возвращает {allowed, retryAfterSec}. */
  take(key) {
    const t = this.now();
    const arr = (this.hits.get(key) ?? []).filter((x) => t - x < this.windowMs);
    if (arr.length >= this.max) {
      this.hits.set(key, arr);
      return { allowed: false, retryAfterSec: Math.ceil((arr[0] + this.windowMs - t) / 1000) };
    }
    arr.push(t);
    this.hits.set(key, arr);
    return { allowed: true, retryAfterSec: 0 };
  }

  /** Периодическая очистка, чтобы Map не рос бесконечно. */
  sweep() {
    const t = this.now();
    for (const [k, arr] of this.hits) {
      const fresh = arr.filter((x) => t - x < this.windowMs);
      if (fresh.length) this.hits.set(k, fresh);
      else this.hits.delete(k);
    }
  }
}
