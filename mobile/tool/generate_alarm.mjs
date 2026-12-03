// Genera una sirena de alarma (WAV PCM 16-bit mono 44.1 kHz) en bucle.
// Uso: node tool/generate_alarm.mjs
import { writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const outPath = resolve(here, '../assets/audio/alarm.wav');

const sampleRate = 44100;
const durationSec = 4.0;
const totalSamples = Math.round(sampleRate * durationSec);
const segmentSec = 0.5; // dos tonos alternos
const freqA = 880;
const freqB = 1100;
const attackSec = 0.02;
const releaseSec = 0.03;

const samples = new Int16Array(totalSamples);
for (let i = 0; i < totalSamples; i++) {
  const t = i / sampleRate;
  const segmentIndex = Math.floor(t / segmentSec);
  const freq = segmentIndex % 2 === 0 ? freqA : freqB;
  const segPos = t - segmentIndex * segmentSec;
  const attack = Math.min(segPos / attackSec, 1);
  const release = Math.min((segmentSec - segPos) / releaseSec, 1);
  const env = Math.max(0, Math.min(attack, release, 1));
  const base = Math.sin(2 * Math.PI * freq * segPos);
  const harmonic = 0.18 * Math.sin(2 * Math.PI * freq * 2 * segPos);
  const value = (base + harmonic) * env * 0.62;
  const clipped = Math.max(-1, Math.min(1, value));
  samples[i] = Math.round(clipped * 32767);
}

const dataBytes = Buffer.from(samples.buffer);
const header = Buffer.alloc(44);
header.write('RIFF', 0, 'ascii');
header.writeUInt32LE(36 + dataBytes.length, 4);
header.write('WAVE', 8, 'ascii');
header.write('fmt ', 12, 'ascii');
header.writeUInt32LE(16, 16); // fmt chunk size
header.writeUInt16LE(1, 20); // PCM
header.writeUInt16LE(1, 22); // mono
header.writeUInt32LE(sampleRate, 24);
header.writeUInt32LE(sampleRate * 2, 28); // byte rate
header.writeUInt16LE(2, 32); // block align
header.writeUInt16LE(16, 34); // bits per sample
header.write('data', 36, 'ascii');
header.writeUInt32LE(dataBytes.length, 40);

const out = Buffer.concat([header, dataBytes]);
mkdirSync(dirname(outPath), { recursive: true });
writeFileSync(outPath, out);
console.log(`alarm.wav generado: ${outPath} (${out.length} bytes)`);
