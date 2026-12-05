const eventTypes = new Set([
  'ANOMALIA','NORMAL','ERROR_SENSOR','SIN_ENLACE','REINICIO','CALIBRANDO','PERFIL_NO_VALIDO',
  'RECEPTOR_DESCONECTADO','RECEPTOR_RECONECTADO','EMISOR_DESCONECTADO','EMISOR_RECONECTADO',
  'ERROR_COMUNICACION','SENSOR_CAIDO','SENSOR_RECUPERADO','DESCONOCIDO',
]);
const validType = type => typeof type === 'string'
  && (eventTypes.has(type) || /^FUTURO_[A-Z][A-Z0-9_]{0,31}$/.test(type));
const validId = value => ['string','number'].includes(typeof value)
  && String(value).length > 0 && String(value).length <= 64;

export function eligibleAutoActivation(event, state, {receiverAvailable, role, isPanel}) {
  return role === 'ADMINISTRADOR' && isPanel && receiverAvailable && state?.detection === 'ANOMALIA'
    && event?.type === 'ANOMALIA' && event.origin === 'REAL' && event.drill === false
    && event.freshness === 'CURRENT' && validId(event.storageId) && validId(event.gatewayId)
    && validId(event.sectorId) && validId(event.nodeId) && validId(event.id);
}

export class EventStore {
  constructor(limit = 100) { this.limit = limit; this.items = []; this.seen = new Set(); this.seenOrder = []; this.dismissed = new Set(); this.active = null; this.dropped = 0; }
  add(e, observedAt, allowCurrent = false) {
    if (!e || !['REAL','SIMULATED'].includes(e.origin) || !validType(e.type)
      || !['id','nodeId','nodeBootId'].every(k => validId(e[k]))
      || (e.gatewayId !== undefined && !validId(e.gatewayId))
      || (e.storageId !== undefined && !/^\d{1,20}$/.test(String(e.storageId)))
      || (e.drill !== undefined && typeof e.drill !== 'boolean')
      || (e.sequence !== undefined && (!Number.isSafeInteger(e.sequence) || e.sequence < 0))
      || (e.freshness !== undefined && !['CURRENT','HISTORICAL','UNKNOWN'].includes(e.freshness))
      || (e.ingestedAt !== undefined && (typeof e.ingestedAt !== 'string' || !Number.isFinite(Date.parse(e.ingestedAt))))) return false;
    const key = `${e.origin}/${e.gatewayId ?? 'session'}/${e.nodeId}/${e.nodeBootId}/${e.id}`;
    if (this.seen.has(key)) return false;
    this.seen.add(key); this.seenOrder.push(key);
    if (this.seenOrder.length > 1000) { const old = this.seenOrder.shift(); this.seen.delete(old); this.dismissed.delete(old); }
    const event = {...e, key, observedAt, observedAtUtc: new Date().toISOString(), observationTimeSource: e.ingestedAt ? 'server_utc' : 'browser_observed'};
    this.items.unshift(event);
    if (this.items.length > this.limit) { this.items.pop(); this.dropped++; }
    if (allowCurrent && e.freshness === 'CURRENT' && e.type === 'ANOMALIA') this.active = event;
    return true;
  }
  dismiss() { if (this.active) this.dismissed.add(this.active.key); this.active = null; }
  clearActive() { this.active = null; }
}
