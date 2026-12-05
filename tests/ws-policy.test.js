import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ConnectionLimiter,
  formatStatusMessage,
  formatUnavailableMessage,
  isOriginAllowed,
  normalizeStatus,
  parseAllowedOrigins,
} from '../ws/lib/policy.js';

test('WebSocket origin allow-list keeps exact origins only', () => {
  const allowed = parseAllowedOrigins('https://a.example, https://b.example ', 'https://app.example');
  assert.deepEqual(allowed.sort(), ['https://a.example', 'https://app.example', 'https://b.example']);
  assert.equal(isOriginAllowed('https://app.example', allowed), true);
  assert.equal(isOriginAllowed('https://evil.example', allowed), false);
  assert.equal(isOriginAllowed('https://app.example.evil', allowed), false);
  assert.equal(isOriginAllowed(undefined, allowed), true);
});

test('WebSocket only relays the minimal public state', () => {
  assert.deepEqual(normalizeStatus({ estado: 'ALERTA', sectorId: 'S01', nodes: [1] }), { estado: 'ALERTA' });
  assert.deepEqual(normalizeStatus({ estado: ' normal ' }), { estado: 'NORMAL' });
  assert.equal(normalizeStatus({ estado: 'DESCONOCIDO' }), null);
  assert.equal(normalizeStatus(null), null);
  const message = formatStatusMessage('NORMAL', 0);
  assert.deepEqual(message, { type: 'status', estado: 'NORMAL', receivedAt: '1970-01-01T00:00:00.000Z' });
  assert.equal(formatUnavailableMessage(0).type, 'status-unavailable');
});

test('WebSocket connection limits are enforced per IP and globally', () => {
  const limiter = new ConnectionLimiter(3, 2);
  assert.equal(limiter.canAccept('a'), true);
  limiter.add('a');
  limiter.add('a');
  assert.equal(limiter.canAccept('a'), false);
  assert.equal(limiter.canAccept('b'), true);
  limiter.add('b');
  assert.equal(limiter.canAccept('c'), false);
  limiter.remove('a');
  assert.equal(limiter.canAccept('a'), true);
  assert.equal(limiter.countFor('a'), 1);
  assert.equal(limiter.total, 2);
});
