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
  const values = visible.flatMap(p => p.axes ? ['x','y','z'].map(a => p.axes[a]).filter(Number.isFinite) : []);
  const amplitude = Math.max(1, ...values.map(v => Math.abs(v))) * 1.12;
  const min = -amplitude, max = amplitude, range = max - min;
  const xAt = at => right - Math.max(0, now - at) / 60000 * (right - left);
  const yAt = value => bottom - (value - min) / range * (bottom - top);

  c.font = '10px system-ui';
  c.fillStyle = '#66748a';
  c.strokeStyle = '#e7edf5';
  c.lineWidth = 1;
  for (let i = 0; i <= 4; i++) {
    const value = max - range * i / 4;
    const y = yAt(value);
    c.beginPath(); c.moveTo(left, y); c.lineTo(right, y); c.stroke();
    c.fillText(value.toFixed(2), 3, y + 3);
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
      if (!point.axes || !Number.isFinite(point.axes[axis])) { open = false; previousX = null; continue; }
      const x = xAt(point.at), y = yAt(point.axes[axis]);
      if (previousX !== null && previousX - x > 2500) open = false;
      if (open) c.lineTo(x, y); else c.moveTo(x, y);
      open = true; previousX = x;
    }
    c.stroke();
  }
}
