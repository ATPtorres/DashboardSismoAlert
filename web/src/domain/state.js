export const labels = {
  NORMAL: 'Sin anomalía detectada', ANOMALIA: 'Vibración anómala', CALIBRANDO: 'Estableciendo referencia',
  PERFIL_NO_VALIDO: 'Perfil no válido', NO_DISPONIBLE: 'Detección no disponible', ESPERANDO_DATOS: 'Esperando datos',
  VIGENTE: 'Enlace vigente', DEGRADADO: 'Enlace degradado', SIN_ENLACE: 'Sin enlace',
  OK: 'Operativo', ERROR_SENSOR: 'Falla del sensor', DESCONOCIDO: 'Desconocido', REINICIO: 'Reinicio detectado',
  RECEPTOR_DESCONECTADO: 'Receptor desconectado', RECEPTOR_RECONECTADO: 'Receptor reconectado',
  EMISOR_DESCONECTADO: 'Emisor desconectado', EMISOR_RECONECTADO: 'Emisor reconectado',
  ERROR_COMUNICACION: 'Error de comunicación', SENSOR_CAIDO: 'Sensor con fallo', SENSOR_RECUPERADO: 'Sensor recuperado',
};
const nonnegative = x => Number.isSafeInteger(x) && x >= 0;
const knownOrFuture = (value, known) => known.includes(value)
  || value === 'DESCONOCIDO'
  || (typeof value === 'string' && /^FUTURO_[A-Z][A-Z0-9_]{0,31}$/.test(value));
const recognized = (value, known) => known.includes(value) ? value : 'DESCONOCIDO';
export function validLocation(p) {
  return p != null && Number.isFinite(p.latitude) && Math.abs(p.latitude) <= 90 && Number.isFinite(p.longitude) && Math.abs(p.longitude) <= 180;
}
// Radio de referencia del nodo (metros). Devuelve null cuando el firmware no lo informa.
export function locationRadius(p) {
  const r = p?.radiusM;
  return Number.isFinite(r) && r > 0 && r <= 1000000 ? r : null;
}
export function validateSnapshot(s) {
  if (!s || s.schemaVersion !== 1 || !['REAL', 'SIMULATED'].includes(s.dataOrigin) || !Array.isArray(s.nodes) || s.nodes.length > 20) throw new Error('Contrato de estado desconocido o inválido.');
  for (const n of s.nodes) {
    if (!n || !['string', 'number'].includes(typeof n.id) || String(n.id).length > 64 || typeof n.bootId !== 'string' || n.bootId.length > 64 || !nonnegative(n.sequence) || !nonnegative(n.lastRxAgeMs) || !nonnegative(n.staleAfterMs) || n.staleAfterMs < 1 || n.staleAfterMs > 60000) throw new Error('Identidad o vigencia del nodo inválida.');
    if (!knownOrFuture(n.linkState, ['ESPERANDO_DATOS', 'VIGENTE', 'DEGRADADO', 'SIN_ENLACE']) || !knownOrFuture(n.sensorState, ['OK', 'ERROR_SENSOR']) || !knownOrFuture(n.detectionState, ['NORMAL', 'ANOMALIA', 'CALIBRANDO', 'PERFIL_NO_VALIDO', 'NO_DISPONIBLE'])) throw new Error('Estado del nodo inválido.');
    if (n.configuredLocation !== undefined && n.configuredLocation !== null
      && (!validLocation(n.configuredLocation)
        || !['string', 'number'].includes(typeof n.configuredLocation.version)
        || !Number.isSafeInteger(Number(n.configuredLocation.version)) || Number(n.configuredLocation.version) < 1
        || ![true, false].includes(n.configuredLocation.physicalInstallationVerified)
        || n.configuredLocation.appliedToHardware !== false
        || (n.configuredLocation.radiusM !== null && n.configuredLocation.radiusM !== undefined && locationRadius(n.configuredLocation) === null))) {
      throw new Error('Ubicación administrativa del nodo inválida.');
    }
  }
  return s;
}
export function deriveState(snapshot, receivedAt, now, receiverAvailable = true) {
  const n = snapshot?.nodes?.[0];
  const base = {receiver: receiverAvailable ? 'DISPONIBLE' : 'NO_DISPONIBLE', link: 'ESPERANDO_DATOS', sensor: 'DESCONOCIDO', detection: 'ESPERANDO_DATOS', ageMs: null, axes: null, node: n ?? null, origin: snapshot?.dataOrigin ?? 'REAL'};
  if (!n) return base;
  const age = n.lastRxAgeMs + Math.max(0, now - receivedAt);
  base.ageMs = age; base.sensor = recognized(n.sensorState, ['OK', 'ERROR_SENSOR']);
  base.link = age >= n.staleAfterMs ? 'SIN_ENLACE' : recognized(n.linkState, ['ESPERANDO_DATOS', 'VIGENTE', 'DEGRADADO', 'SIN_ENLACE']);
  const m = n.measurement;
  const validAxes = m?.valid === true && ['x', 'y', 'z'].every(a => Number.isFinite(m.accelerationG?.[a]) && Math.abs(m.accelerationG[a]) <= 16);
  const valid = receiverAvailable && base.link === 'VIGENTE' && base.sensor === 'OK' && validAxes;
  base.detection = valid ? recognized(n.detectionState, ['NORMAL', 'ANOMALIA', 'CALIBRANDO', 'PERFIL_NO_VALIDO', 'NO_DISPONIBLE']) : 'NO_DISPONIBLE';
  if (valid && base.detection === 'NORMAL' && !['PROVISIONAL_REFERENCE', 'VALIDATED'].includes(n.calibration?.status)) base.detection = 'PERFIL_NO_VALIDO';
  if (valid && !['CALIBRANDO', 'PERFIL_NO_VALIDO', 'NO_DISPONIBLE'].includes(base.detection)) base.axes = {...m.accelerationG};
  return base;
}
export class Timeline {
  constructor() { this.points = []; this.key = null; this.sequence = null; this.gaps = 0; }
  add(snapshot, state, at) {
    const n = state.node; if (!n) { this.gap(at); return; }
    const key = `${snapshot.dataOrigin}/${snapshot.gateway?.bootId}/${n.id}/${n.bootId}`;
    if (key !== this.key) { if (this.key) this.gaps++; this.points = []; this.sequence = null; this.key = key; }
    const last = this.points.at(-1);
    if (this.sequence !== null && n.sequence <= this.sequence) {
      // Secuencia repetida: se ignora. Secuencia menor: el emisor se reinició sin cambiar de arranque.
      if (n.sequence < this.sequence) { this.points = []; this.sequence = null; this.gaps++; }
      else { if (!state.axes) this.gap(at); return; }
    } else if (this.sequence !== null && at - (last?.at ?? at) > 1500) {
      // Hueco real: más de 1,5 s sin muestras. Un salto de secuencia NO es un hueco:
      // el emisor publica cada 250 ms y el panel muestrea cada 500 ms, así que la
      // secuencia avanza de 2 en 2 y la regla anterior cortaba la línea en puntos sueltos.
      this.gap(at - 1);
    }
    this.sequence = n.sequence;
    const change = state.axes && Number.isFinite(n.measurement?.changeG) ? n.measurement.changeG : null;
    this.points.push({at, axes: state.axes, change});
    this.trim(at);
  }
  gap(at) { if (this.points.length && this.points.at(-1).axes !== null) this.points.push({at, axes: null, change: null}); this.trim(at); }
  // Inserta una muestra individual procedente del endpoint de alta frecuencia.
  // Mantiene el orden por secuencia y reutiliza la clave de la sesión del nodo.
  addSample(at, axes, change, sequence, key = this.key) {
    if (key && key !== this.key) { if (this.key) this.gaps++; this.points = []; this.sequence = null; this.key = key; }
    if (Number.isSafeInteger(sequence) && this.sequence !== null && sequence <= this.sequence) return false;
    if (Number.isSafeInteger(sequence)) this.sequence = sequence;
    this.points.push({at, axes: axes ?? null, change: Number.isFinite(change) ? change : null});
    this.trim(at);
    return true;
  }
  trim(now) { this.points = this.points.filter(p => now - p.at <= 60000).slice(-240); }
}
