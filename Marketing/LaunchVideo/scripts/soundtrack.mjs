// Original instrumental for the LocalPress launch film, synthesised from scratch.
// 120 BPM (one beat = 0.5 s) so every scene cut (6, 12, 25, 37, 48 s) lands on a beat.
// Writes public/soundtrack.wav (48 kHz, 16-bit stereo).
import { writeFileSync, mkdirSync } from 'node:fs';

const RATE = 48000;
const LENGTH = 55;
const N = RATE * LENGTH;
const BEAT = 0.5;

const L = new Float32Array(N), R = new Float32Array(N);       // dry
const sendL = new Float32Array(N), sendR = new Float32Array(N); // reverb send

let seed = 7;
const rand = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296) * 2 - 1;
const hz = (midi) => 440 * Math.pow(2, (midi - 69) / 12);
const smooth = (x) => x * x * (3 - 2 * x);

function add(i, l, r, send = 0) {
  if (i < 0 || i >= N) return;
  L[i] += l; R[i] += r; sendL[i] += l * send; sendR[i] += r * send;
}

// Envelope: attack, decay to sustain, release after `hold`.
function env(t, a, d, s, hold, rel) {
  if (t < 0) return 0;
  if (t < a) return t / a;
  if (t < a + d) return 1 - (1 - s) * ((t - a) / d);
  if (t < hold) return s;
  if (t < hold + rel) return s * (1 - (t - hold) / rel);
  return 0;
}

// Warm detuned saw pad through a gentle one-pole low-pass.
function pad(start, dur, notes, gain, cutoff, pan = 0) {
  const s0 = Math.floor(start * RATE), len = Math.floor((dur + 2.5) * RATE);
  notes.forEach((note, n) => {
    for (const detune of [-0.11, 0.0, 0.12]) {
      const f = hz(note + detune);
      let phase = rand() * 0.5 + 0.5, lp = 0;
      const p = Math.max(-1, Math.min(1, pan + (n - notes.length / 2) * 0.18 + detune * 2));
      for (let k = 0; k < len; k++) {
        const t = k / RATE;
        phase += f / RATE; if (phase >= 1) phase -= 1;
        const saw = phase * 2 - 1;
        const c = typeof cutoff === 'function' ? cutoff(start + t) : cutoff;
        const a = 1 - Math.exp((-2 * Math.PI * c) / RATE);
        lp += a * (saw - lp);
        const v = lp * env(t, 1.2, 1.0, 0.85, dur, 2.4) * gain;
        add(s0 + k, v * (1 - p) * 0.5, v * (1 + p) * 0.5, 0.55);
      }
    }
  });
}

// Plucked tone: triangle + sine with a fast decay.
function pluck(start, note, gain, pan = 0, decay = 0.28, send = 0.35) {
  const s0 = Math.floor(start * RATE), len = Math.floor(1.2 * RATE), f = hz(note);
  for (let k = 0; k < len; k++) {
    const t = k / RATE;
    const ph = (t * f) % 1;
    const tri = 1 - 4 * Math.abs(ph - 0.5);
    const v = (tri * 0.6 + Math.sin(2 * Math.PI * f * t) * 0.4) * Math.exp(-t / decay) * Math.min(1, t / 0.003) * gain;
    add(s0 + k, v * (1 - pan) * 0.5, v * (1 + pan) * 0.5, send);
  }
}

function bass(start, dur, note, gain) {
  const s0 = Math.floor(start * RATE), len = Math.floor((dur + 0.2) * RATE), f = hz(note);
  for (let k = 0; k < len; k++) {
    const t = k / RATE;
    const v = (Math.sin(2 * Math.PI * f * t) + 0.25 * Math.sin(4 * Math.PI * f * t)) * env(t, 0.01, 0.2, 0.7, dur, 0.15) * gain;
    add(s0 + k, v * 0.5, v * 0.5, 0.05);
  }
}

function kick(start, gain) {
  const s0 = Math.floor(start * RATE), len = Math.floor(0.45 * RATE);
  let phase = 0;
  for (let k = 0; k < len; k++) {
    const t = k / RATE;
    phase += (45 + 95 * Math.exp(-t * 28)) / RATE;
    const v = Math.sin(2 * Math.PI * phase) * Math.exp(-t * 7.5) * gain;
    add(s0 + k, v * 0.5, v * 0.5, 0.02);
  }
}

function hat(start, gain, pan = 0.25) {
  const s0 = Math.floor(start * RATE), len = Math.floor(0.08 * RATE);
  let prev = 0;
  for (let k = 0; k < len; k++) {
    const n = rand(), hp = n - prev; prev = n;
    const v = hp * Math.exp(-(k / RATE) * 70) * gain;
    add(s0 + k, v * (1 - pan) * 0.5, v * (1 + pan) * 0.5, 0.1);
  }
}

function clap(start, gain) {
  const s0 = Math.floor(start * RATE), len = Math.floor(0.25 * RATE);
  let lp = 0, prev = 0;
  for (let k = 0; k < len; k++) {
    const t = k / RATE;
    const n = rand(); lp += 0.35 * (n - lp); const bp = lp - prev; prev = lp;
    const burst = t < 0.03 ? (Math.floor(t / 0.01) % 2 === 0 ? 1 : 0.5) : 1;
    const v = bp * 3 * Math.exp(-t * 18) * burst * gain;
    add(s0 + k, v * 0.5, v * 0.5, 0.4);
  }
}

// Low cinematic hit for scene changes.
function impact(start, gain) {
  const s0 = Math.floor(start * RATE), len = Math.floor(3 * RATE);
  let phase = 0, lp = 0;
  for (let k = 0; k < len; k++) {
    const t = k / RATE;
    phase += (38 + 40 * Math.exp(-t * 6)) / RATE;
    lp += 0.08 * (rand() - lp);
    const v = (Math.sin(2 * Math.PI * phase) * 0.9 + lp * 0.6 * Math.exp(-t * 4)) * Math.exp(-t * 1.6) * gain;
    add(s0 + k, v * 0.5, v * 0.5, 0.5);
  }
}

// Filtered noise swell into a downbeat.
function riser(start, end, gain) {
  const s0 = Math.floor(start * RATE), len = Math.floor((end - start) * RATE);
  let lp = 0;
  for (let k = 0; k < len; k++) {
    const x = k / len;
    const c = 300 + 7000 * x * x;
    lp += (1 - Math.exp((-2 * Math.PI * c) / RATE)) * (rand() - lp);
    const v = lp * x * x * gain;
    const p = Math.sin(x * 18) * 0.4;
    add(s0 + k, v * (1 - p) * 0.5, v * (1 + p) * 0.5, 0.6);
  }
}

// ---------- Arrangement ----------
const Fmaj7 = [53, 57, 60, 64], Am7 = [57, 60, 64, 67], Cmaj7 = [48, 55, 59, 64], G6 = [55, 59, 62, 64];
const prog = [Fmaj7, Am7, Cmaj7, G6];
const roots = [41, 45, 36, 43];

// 0–6  The problem: hazy, slightly unresolved.
pad(0, 6.2, [57, 64, 71], 0.05, (t) => 380 + t * 90);
for (let b = 0; b < 12; b++) {
  const t = b * BEAT;
  if (b % 3 !== 2) pluck(t + (b % 2 ? 0.25 : 0), [76, 71, 74, 69][b % 4], 0.05, b % 2 ? 0.5 : -0.5, 0.12, 0.6);
}
riser(4.6, 6, 0.18);

// 6–12  Meet LocalPress: the chord opens up.
impact(6, 0.55);
pad(6, 6, [41, 53, 57, 60, 64, 67], 0.045, (t) => 600 + (t - 6) * 380);
for (let i = 0; i < 12; i++) pluck(6 + i * 0.5, [72, 76, 79, 84][i % 4], 0.045, i % 2 ? 0.4 : -0.4, 0.5, 0.6);
riser(10.5, 12, 0.14);

// 12–48  The groove: 2-second bars cycling the progression.
for (let bar = 6; bar < 24; bar++) {
  const t0 = bar * 2;
  const c = prog[bar % 4];
  const full = t0 >= 25;
  const peak = t0 >= 36;
  pad(t0, 2, c, peak ? 0.034 : 0.03, peak ? 2600 : full ? 1900 : 1300);
  bass(t0, 0.9, roots[bar % 4], full ? 0.2 : 0.13);
  bass(t0 + 1, 0.9, roots[bar % 4] + (bar % 2 ? 7 : 0), full ? 0.17 : 0.11);
  for (let b = 0; b < 4; b++) {
    const t = t0 + b * BEAT;
    kick(t, b === 0 ? 0.42 : 0.34);
    hat(t + 0.25, full ? 0.11 : 0.07);
    if (full) hat(t + 0.125, 0.035, -0.3);
    if (full && (b === 1 || b === 3)) clap(t, peak ? 0.26 : 0.2);
  }
  // 16th-note arpeggio, rising with the energy.
  const tones = [...c.map((n) => n + 12), ...c.map((n) => n + 24)];
  for (let s = 0; s < 16; s++) {
    if (!full && s % 2) continue;
    const note = tones[(s * 3 + bar) % tones.length];
    pluck(t0 + s * 0.125, note, peak ? 0.05 : 0.042, Math.sin(s) * 0.6, peak ? 0.2 : 0.16, 0.3);
  }
  if (peak && bar % 2 === 0) pluck(t0, c[3] + 24, 0.06, 0, 0.9, 0.7); // bell on the downbeat
}
impact(12, 0.35);
impact(25, 0.3);
riser(35, 37, 0.22);
impact(37, 0.5);
riser(46.5, 48, 0.2);

// 48–55  The reveal: everything drops away to one wide chord.
impact(48, 0.7);
pad(48, 4.5, [41, 48, 57, 60, 64, 67, 72], 0.05, (t) => 2400 - (t - 48) * 280);
[72, 76, 79, 84, 88].forEach((n, i) => pluck(48 + i * 0.12, n, 0.06, (i - 2) * 0.3, 1.6, 0.8));

// ---------- Reverb (Schroeder) on the send bus ----------
function reverb(input, combs, mix) {
  const out = new Float32Array(N);
  for (const [delay, fb] of combs) {
    const buf = new Float32Array(delay); let idx = 0, lp = 0;
    for (let i = 0; i < N; i++) {
      const y = buf[idx]; lp = y * 0.6 + lp * 0.4;
      buf[idx] = input[i] + lp * fb; idx = (idx + 1) % delay;
      out[i] += y;
    }
  }
  for (const delay of [556, 441]) {
    const buf = new Float32Array(delay); let idx = 0;
    for (let i = 0; i < N; i++) {
      const b = buf[idx], x = out[i];
      buf[idx] = x + b * 0.5; out[i] = b - x * 0.5; idx = (idx + 1) % delay;
    }
  }
  for (let i = 0; i < N; i++) out[i] *= mix;
  return out;
}
const scale = RATE / 44100;
const wetL = reverb(sendL, [[1557, 0.84], [1617, 0.84], [1491, 0.84], [1422, 0.84]].map(([d, f]) => [Math.round(d * scale), f]), 0.22);
const wetR = reverb(sendR, [[1580, 0.84], [1640, 0.84], [1514, 0.84], [1445, 0.84]].map(([d, f]) => [Math.round(d * scale), f]), 0.22);

// ---------- Master ----------
let peak = 0;
for (let i = 0; i < N; i++) {
  const t = i / RATE;
  const fadeIn = smooth(Math.min(1, t / 0.6));
  const fadeOut = t > 52.5 ? smooth(Math.max(0, (LENGTH - t) / 2.5)) : 1;
  L[i] = Math.tanh((L[i] + wetL[i]) * 1.4) * fadeIn * fadeOut;
  R[i] = Math.tanh((R[i] + wetR[i]) * 1.4) * fadeIn * fadeOut;
  peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
}
const gain = 0.89 / peak; // about -1 dBFS

const data = Buffer.alloc(44 + N * 4);
data.write('RIFF', 0); data.writeUInt32LE(36 + N * 4, 4); data.write('WAVE', 8);
data.write('fmt ', 12); data.writeUInt32LE(16, 16); data.writeUInt16LE(1, 20); data.writeUInt16LE(2, 22);
data.writeUInt32LE(RATE, 24); data.writeUInt32LE(RATE * 4, 28); data.writeUInt16LE(4, 32); data.writeUInt16LE(16, 34);
data.write('data', 36); data.writeUInt32LE(N * 4, 40);
for (let i = 0; i < N; i++) {
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[i] * gain)) * 32767), 44 + i * 4);
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, R[i] * gain)) * 32767), 46 + i * 4);
}
mkdirSync(new URL('../public/', import.meta.url), { recursive: true });
writeFileSync(new URL('../public/soundtrack.wav', import.meta.url), data);
console.log('Wrote public/soundtrack.wav', LENGTH + 's');
