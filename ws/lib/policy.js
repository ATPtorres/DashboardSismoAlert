// Pure policy helpers for the foreground WebSocket relay. Kept dependency-free
// so they can be unit tested without opening sockets or reading the database.

export const PUBLIC_ESTADOS = Object.freeze(['NORMAL', 'ALERTA', 'REFERENCIA', 'ERROR_SENSOR', 'SIN_ENLACE']);

export function parseAllowedOrigins(value, appOrigin = '') {
  const origins = new Set();
  for (const raw of String(value || '').split(',')) {
    const origin = raw.trim();
    if (origin) origins.add(origin);
  }
  const canonical = String(appOrigin || '').trim();
  if (canonical) origins.add(canonical);
  return [...origins];
}

// Native mobile clients do not send Origin. Browsers always do. A missing
// origin is accepted; a present origin must match the exact allow-list.
export function isOriginAllowed(origin, allowed) {
  if (origin === undefined || origin === null || origin === '') return true;
  return Array.isArray(allowed) && allowed.includes(String(origin));
}

export function normalizeStatus(payload) {
  if (!payload || typeof payload !== 'object') return null;
  const estado = typeof payload.estado === 'string' ? payload.estado.trim().toUpperCase() : '';
  return PUBLIC_ESTADOS.includes(estado) ? { estado } : null;
}

export function formatStatusMessage(estado, now = Date.now()) {
  return { type: 'status', estado, receivedAt: new Date(now).toISOString() };
}

export function formatUnavailableMessage(now = Date.now()) {
  return { type: 'status-unavailable', receivedAt: new Date(now).toISOString() };
}

export class ConnectionLimiter {
  constructor(maxTotal = 1000, maxPerIp = 10) {
    this.maxTotal = Math.max(1, Number(maxTotal) || 1000);
    this.maxPerIp = Math.max(1, Number(maxPerIp) || 10);
    this.total = 0;
    this.byIp = new Map();
  }

  canAccept(ip) {
    if (this.total >= this.maxTotal) return false;
    return (this.byIp.get(ip) || 0) < this.maxPerIp;
  }

  add(ip) {
    this.total += 1;
    this.byIp.set(ip, (this.byIp.get(ip) || 0) + 1);
  }

  remove(ip) {
    if (this.total > 0) this.total -= 1;
    const current = this.byIp.get(ip) || 0;
    if (current <= 1) this.byIp.delete(ip);
    else this.byIp.set(ip, current - 1);
  }

  countFor(ip) {
    return this.byIp.get(ip) || 0;
  }
}
