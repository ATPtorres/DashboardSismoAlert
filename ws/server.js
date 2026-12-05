// Foreground-only WebSocket relay. It never holds a PHP/Apache request open and
// never reads private tables: it polls the existing public status endpoint and
// retransmits only { estado, receivedAt }. Polling in the app remains the
// fallback, so this service is an acceleration, not a delivery guarantee.
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import tls from 'node:tls';
import { WebSocket, WebSocketServer } from 'ws';
import {
  ConnectionLimiter,
  formatStatusMessage,
  formatUnavailableMessage,
  isOriginAllowed,
  normalizeStatus,
  parseAllowedOrigins,
} from './lib/policy.js';

const env = process.env;
const port = Number(env.WS_PORT || 8444);
const host = env.WS_HOST || '0.0.0.0';
const wsPath = env.WS_PATH || '/ws';
const tlsEnabled = String(env.WS_TLS || 'true').toLowerCase() !== 'false';
const statusUrl = env.STATUS_URL || 'https://app:8443/api/public/status';
const statusCa = env.STATUS_CA || '';
const statusServerName = env.STATUS_SERVER_NAME || '';
// Host header sent to the API. The API validates Host against APP_ORIGIN, which
// usually contains the public port (e.g. localhost:8443), not the container
// hostname. Default to the hostname of STATUS_URL when unset.
const statusHost = env.STATUS_HOST || (() => {
  try {
    const url = new URL(statusUrl);
    return url.host;
  } catch {
    return '';
  }
})();
const pollMs = Math.max(1000, Number(env.STATUS_INTERVAL_MS || 5000));
const staleMs = Math.max(pollMs * 2, Number(env.STATUS_STALE_MS || 15000));
const heartbeatMs = Math.max(5000, Number(env.HEARTBEAT_MS || 30000));
const allowedOrigins = parseAllowedOrigins(env.WS_ALLOWED_ORIGINS || '', env.APP_ORIGIN || '');
const limiter = new ConnectionLimiter(env.WS_MAX_CONNECTIONS || 1000, env.WS_MAX_PER_IP || 10);
const cache = { estado: null, fetchedAt: 0, unavailable: true };

function log(...args) {
  console.log(new Date().toISOString(), ...args);
}

function createServer() {
  if (!tlsEnabled) return http.createServer();
  const certFile = env.WS_TLS_CERT || '';
  const keyFile = env.WS_TLS_KEY || '';
  if (!certFile || !keyFile) throw new Error('WS_TLS_CERT y WS_TLS_KEY son obligatorios con WS_TLS=true');
  return https.createServer({ cert: fs.readFileSync(certFile), key: fs.readFileSync(keyFile) });
}

function fetchStatus() {
  return new Promise((resolve, reject) => {
    let url;
    try {
      url = new URL(statusUrl);
    } catch {
      reject(new Error('STATUS_URL inválida'));
      return;
    }
    const options = {
      method: 'GET',
      headers: {
        Accept: 'application/json',
        'User-Agent': 'SismoAlert-WS/1',
        ...(statusHost ? { Host: statusHost } : {}),
      },
      timeout: 4000,
    };
    if (url.protocol === 'https:') {
      if (statusCa) {
        try {
          options.ca = fs.readFileSync(statusCa);
        } catch {
          reject(new Error('No se pudo leer STATUS_CA'));
          return;
        }
      }
      if (statusServerName) {
        options.checkServerIdentity = (_host, cert) => tls.checkServerIdentity(statusServerName, cert);
      }
    }
    const client = url.protocol === 'https:' ? https : http;
    const request = client.request(url, options, (response) => {
      if (response.statusCode !== 200) {
        response.resume();
        reject(new Error('HTTP ' + response.statusCode));
        return;
      }
      let body = '';
      response.setEncoding('utf8');
      response.on('data', (chunk) => {
        body += chunk;
        if (body.length > 65536) request.destroy(new Error('Respuesta demasiado grande'));
      });
      response.on('end', () => {
        try {
          resolve(JSON.parse(body));
        } catch {
          reject(new Error('JSON inválido'));
        }
      });
    });
    request.on('timeout', () => request.destroy(new Error('Timeout')));
    request.on('error', reject);
    request.end();
  });
}

const server = createServer();

server.on('request', (request, response) => {
  if (request.url === '/healthz') {
    response.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
    response.end(JSON.stringify({
      ok: true,
      clients: limiter.total,
      estado: cache.estado,
      ageMs: cache.fetchedAt ? Date.now() - cache.fetchedAt : null,
    }));
    return;
  }
  response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
  response.end('No encontrado');
});

const wss = new WebSocketServer({
  server,
  path: wsPath,
  maxPayload: 4096,
  perMessageDeflate: false,
  verifyClient(info, done) {
    const ip = info.req.socket.remoteAddress || 'unknown';
    if (!isOriginAllowed(info.origin, allowedOrigins)) {
      done(false, 403, 'Origen no permitido');
      return;
    }
    if (!limiter.canAccept(ip)) {
      done(false, 503, 'Capacidad temporal agotada');
      return;
    }
    limiter.add(ip);
    info.req.__sismoIp = ip;
    done(true);
  },
});

function sendCurrent(ws) {
  if (cache.estado && !cache.unavailable && Date.now() - cache.fetchedAt <= staleMs) {
    ws.send(JSON.stringify(formatStatusMessage(cache.estado, cache.fetchedAt)));
  } else {
    ws.send(JSON.stringify(formatUnavailableMessage()));
  }
}

function broadcast(message) {
  const payload = JSON.stringify(message);
  for (const ws of wss.clients) {
    if (ws.readyState === WebSocket.OPEN) ws.send(payload);
  }
}

wss.on('connection', (ws, req) => {
  const ip = req.__sismoIp || req.socket.remoteAddress || 'unknown';
  ws.isAlive = true;
  ws.on('pong', () => { ws.isAlive = true; });
  ws.on('message', () => ws.close(1008, 'Solo mensajes del servidor'));
  ws.on('error', () => {});
  ws.on('close', () => limiter.remove(ip));
  sendCurrent(ws);
});

let failures = 0;
async function poll() {
  try {
    const status = normalizeStatus(await fetchStatus());
    if (!status) throw new Error('Estado público inválido');
    failures = 0;
    const changed = cache.estado !== status.estado || cache.unavailable;
    cache.estado = status.estado;
    cache.fetchedAt = Date.now();
    cache.unavailable = false;
    if (changed) broadcast(formatStatusMessage(status.estado, cache.fetchedAt));
  } catch (error) {
    failures += 1;
    if (failures === 1 || failures % 12 === 0) log('status poll failed:', error.message);
    if (!cache.unavailable && Date.now() - cache.fetchedAt > staleMs) {
      cache.unavailable = true;
      broadcast(formatUnavailableMessage());
    }
  }
}

const pollTimer = setInterval(poll, pollMs);
const heartbeatTimer = setInterval(() => {
  for (const ws of wss.clients) {
    if (ws.isAlive === false) {
      ws.terminate();
      continue;
    }
    ws.isAlive = false;
    ws.ping();
  }
}, heartbeatMs);

function shutdown(signal) {
  log('shutting down:', signal);
  clearInterval(pollTimer);
  clearInterval(heartbeatTimer);
  for (const ws of wss.clients) ws.close(1001, 'Servicio detenido');
  wss.close();
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 5000).unref();
}

process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));

server.listen(port, host, () => {
  log(`WebSocket ${tlsEnabled ? 'WSS' : 'WS'} en ${host}:${port}${wsPath}`);
  log(`estado público: ${statusUrl}; orígenes permitidos: ${allowedOrigins.length ? allowedOrigins.join(', ') : 'solo clientes sin Origin'}`);
  poll();
});
