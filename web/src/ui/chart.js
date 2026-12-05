export function sizeCanvas(canvas) {
  const rect = canvas.getBoundingClientRect();
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const width = Math.max(1, Math.round(rect.width * dpr));
  const height = Math.max(1, Math.round(rect.height * dpr));
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }
  const ctx = canvas.getContext('2d');
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  return {ctx, width: rect.width, height: rect.height};
}

export function drawChart(canvas, points, now) {
  const {ctx: c, width: w, height: h} = sizeCanvas(canvas);
  if (w < 40 || h < 40) return;
  c.clearRect(0, 0, w, h);
  const left = 43, right = w - 14, top = 18, bottom = h - 29;
  const visible = points.filter(p => Number.isFinite(p.at) && now - p.at <= 60000);
  // Cada eje se representa como variación (Δ) respecto a su propia referencia.
  // Así la gravedad o el sesgo del MPU6050 no aplastan la señal: el reposo se ve
  // como ruido de milésimas y un movimiento real desplaza la línea con claridad.
  const axes = ['x', 'y', 'z'];
  const baseline = {};
  for (const axis of axes) {
    const samples = [];
    for (const point of visible) {
      const value = point.axes?.[axis];
      if (Number.isFinite(value)) samples.push(value);
      if (samples.length >= 12) break;
    }
    samples.sort((a, b) => a - b);
    baseline[axis] = samples.length ? samples[Math.floor(samples.length / 2)] : 0;
  }
  const delta = (point, axis) => point.axes?.[axis] - baseline[axis];
  const values = visible.flatMap(p => p.axes ? axes.map(a => delta(p, a)).filter(Number.isFinite) : []);
  const amplitude = Math.max(0.01, ...values.map(v => Math.abs(v))) * 1.15;
  const min = -amplitude, max = amplitude, range = max - min;
  const xAt = at => right - Math.max(0, now - at) / 60000 * (right - left);
  const yAt = value => bottom - (value - min) / range * (bottom - top);
  const digits = amplitude < 0.1 ? 3 : 2;

  c.font = '10px system-ui';
  c.fillStyle = '#66748a';
  c.strokeStyle = '#e7edf5';
  c.lineWidth = 1;
  for (let i = 0; i <= 4; i++) {
    const value = max - range * i / 4;
    const y = yAt(value);
    c.beginPath(); c.moveTo(left, y); c.lineTo(right, y); c.stroke();
    c.fillText(value.toFixed(digits), 3, y + 3);
  }
  c.save();
  c.strokeStyle = '#aab7c9';
  c.setLineDash([4, 4]);
  c.beginPath(); c.moveTo(left, yAt(0)); c.lineTo(right, yAt(0)); c.stroke();
  c.restore();

  for (let i = 0; i <= 4; i++) {
    const x = left + (right - left) * i / 4;
    const label = i === 4 ? 'ahora' : `−${60 - 15 * i}s`;
    c.fillStyle = '#66748a';
    c.fillText(label, Math.max(left - 10, x - 13), h - 7);
  }

  for (const [axis, color] of [['x','#1346a0'],['y','#987800'],['z','#798da9']]) {
    c.strokeStyle = color; c.lineWidth = 1.8; c.lineJoin = 'round'; c.lineCap = 'round';
    c.beginPath();
    let open = false, previousX = null;
    for (const point of visible) {
      const value = delta(point, axis);
      if (!point.axes || !Number.isFinite(value)) { open = false; previousX = null; continue; }
      const x = xAt(point.at), y = yAt(value);
      if (previousX !== null && previousX - x > 2500) open = false;
      if (open) c.lineTo(x, y); else c.moveTo(x, y);
      open = true; previousX = x;
    }
    c.stroke();
  }
}

// Intensidad: magnitud del cambio de aceleración (g) con el umbral de entrada 0.12 g.
export function drawChangeChart(canvas, points, now, threshold = 0.12) {
  const {ctx: c, width: w, height: h} = sizeCanvas(canvas);
  if (w < 40 || h < 40) return;
  c.clearRect(0, 0, w, h);
  const left = 43, right = w - 14, top = 14, bottom = h - 24;
  const visible = points.filter(p => Number.isFinite(p.at) && now - p.at <= 60000);
  const values = visible.map(p => p.change).filter(Number.isFinite);
  // Escala según la señal recibida: en reposo el cambio real es de milésimas de g y una
  // escala fija en el umbral dejaba la curva aplastada contra el eje.
  const dataMax = Math.max(0, ...values);
  const max = Math.max(dataMax * 1.25, 0.02);
  const thresholdVisible = threshold <= max;
  const xAt = at => right - Math.max(0, now - at) / 60000 * (right - left);
  const yAt = value => bottom - Math.max(0, Math.min(value, max)) / max * (bottom - top);

  c.font = '10px system-ui';
  c.fillStyle = '#66748a';
  c.strokeStyle = '#e7edf5';
  c.lineWidth = 1;
  for (let i = 0; i <= 3; i++) {
    const value = max * (3 - i) / 3;
    const y = yAt(value);
    c.beginPath(); c.moveTo(left, y); c.lineTo(right, y); c.stroke();
    c.fillText(value.toFixed(2), 3, y + 3);
  }
  for (let i = 0; i <= 4; i++) {
    const x = left + (right - left) * i / 4;
    const label = i === 4 ? 'ahora' : `−${60 - 15 * i}s`;
    c.fillStyle = '#66748a';
    c.fillText(label, Math.max(left - 10, x - 13), h - 6);
  }

  c.save();
  c.strokeStyle = '#b91c1c';
  c.setLineDash([5, 4]);
  const ty = thresholdVisible ? yAt(threshold) : top;
  c.beginPath(); c.moveTo(left, ty); c.lineTo(right, ty); c.stroke();
  c.restore();
  c.fillStyle = '#b91c1c';
  const thresholdLabel = 'umbral '+threshold.toFixed(2).replace('.', ',')+' g';
  c.fillText(thresholdVisible ? thresholdLabel : thresholdLabel+' ↑ fuera de escala', left + 6, thresholdVisible ? ty - 5 : ty + 11);

  c.strokeStyle = '#798da9';
  c.fillStyle = '#798da9';
  c.lineWidth = 1.8;
  c.lineJoin = 'round';
  c.lineCap = 'round';
  c.beginPath();
  let open = false, previousX = null;
  for (const point of visible) {
    if (!Number.isFinite(point.change)) { open = false; previousX = null; continue; }
    const x = xAt(point.at), y = yAt(point.change);
    if (previousX !== null && previousX - x > 2500) open = false;
    if (open) c.lineTo(x, y); else c.moveTo(x, y);
    open = true; previousX = x;
  }
  c.stroke();
}
