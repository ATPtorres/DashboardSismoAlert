// Genera los iconos de lanzador (PNG RGBA) con una onda sísmica sobre fondo verde.
// Uso: node tool/generate_icons.mjs
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { deflateSync } from 'node:zlib';

const here = dirname(fileURLToPath(import.meta.url));
const resDir = resolve(here, '../android/app/src/main/res');

const GREEN = [0x22, 0xc5, 0x5e];
const WHITE = [0xff, 0xff, 0xff];

const crcTable = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c >>> 0;
  }
  return table;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const typeBuf = Buffer.from(type, 'ascii');
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crc]);
}

function encodePng(size, pixels) {
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 6; // color type RGBA
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;
  const raw = Buffer.alloc((size * 4 + 1) * size);
  for (let y = 0; y < size; y++) {
    const rowStart = y * (size * 4 + 1);
    raw[rowStart] = 0; // filtro none
    pixels.copy(raw, rowStart + 1, y * size * 4, (y + 1) * size * 4);
  }
  const idat = deflateSync(raw, { level: 9 });
  return Buffer.concat([
    sig,
    chunk('IHDR', ihdr),
    chunk('IDAT', idat),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

function distToSegment(px, py, ax, ay, bx, by) {
  const vx = bx - ax;
  const vy = by - ay;
  const wx = px - ax;
  const wy = py - ay;
  const len2 = vx * vx + vy * vy;
  let t = len2 === 0 ? 0 : (wx * vx + wy * vy) / len2;
  t = Math.max(0, Math.min(1, t));
  const dx = ax + t * vx - px;
  const dy = ay + t * vy - py;
  return Math.sqrt(dx * dx + dy * dy);
}

const pulse = [
  [0.14, 0.56],
  [0.34, 0.56],
  [0.44, 0.30],
  [0.56, 0.78],
  [0.64, 0.44],
  [0.70, 0.56],
  [0.86, 0.56],
];

function renderIcon(size) {
  const pixels = Buffer.alloc(size * size * 4);
  const r = size * 0.22;
  const half = size * 0.075 * 0.5;
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const fx = x + 0.5;
      const fy = y + 0.5;
      const cx = Math.min(Math.max(fx, r), size - r);
      const cy = Math.min(Math.max(fy, r), size - r);
      const dx = fx - cx;
      const dy = fy - cy;
      const inBg = dx * dx + dy * dy <= r * r;
      const idx = (y * size + x) * 4;
      let color = [0, 0, 0, 0];
      if (inBg) {
        color = [GREEN[0], GREEN[1], GREEN[2], 255];
        let best = Infinity;
        for (let i = 0; i < pulse.length - 1; i++) {
          const a = pulse[i];
          const b = pulse[i + 1];
          const d = distToSegment(fx, fy, a[0] * size, a[1] * size, b[0] * size, b[1] * size);
          if (d < best) best = d;
        }
        if (best <= half) {
          color = [WHITE[0], WHITE[1], WHITE[2], 255];
        } else if (best <= half + 1.0) {
          const a = 1 - (best - half) / 1.0;
          color = [
            Math.round(GREEN[0] + (WHITE[0] - GREEN[0]) * a),
            Math.round(GREEN[1] + (WHITE[1] - GREEN[1]) * a),
            Math.round(GREEN[2] + (WHITE[2] - GREEN[2]) * a),
            255,
          ];
        }
      }
      pixels[idx] = color[0];
      pixels[idx + 1] = color[1];
      pixels[idx + 2] = color[2];
      pixels[idx + 3] = color[3];
    }
  }
  return encodePng(size, pixels);
}

const targets = [
  ['mipmap-mdpi', 48],
  ['mipmap-hdpi', 72],
  ['mipmap-xhdpi', 96],
  ['mipmap-xxhdpi', 144],
  ['mipmap-xxxhdpi', 192],
];

for (const [dir, size] of targets) {
  const out = resolve(resDir, dir, 'ic_launcher.png');
  mkdirSync(dirname(out), { recursive: true });
  writeFileSync(out, renderIcon(size));
  console.log(`icono generado: ${out} (${size}x${size})`);
}
