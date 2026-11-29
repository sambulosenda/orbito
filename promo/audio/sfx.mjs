// Writes the interface sounds (a soft drop and three clicks) to a WAV, silent in between.
// audio/build.sh mixes it under the piano. Usage: node audio/sfx.mjs <out.wav> <seconds>
import { writeFileSync } from "node:fs";

const SR = 44100;
const SECONDS = Number(process.argv[3]);
const N = Math.ceil(SECONDS * SR);
const x = new Float32Array(N);

function click(at, gain) {
  const s = Math.floor(at * SR);
  let lp = 0;
  for (let i = 0; i < SR * 0.06 && s + i < N; i++) {
    const t = i / SR;
    lp += 0.3 * (((Math.sin(i * 12.9898) * 43758.5453) % 1) - lp);
    x[s + i] += (lp * Math.exp(-t * 170) * 1.3 + Math.sin(2 * Math.PI * 1300 * t) * Math.exp(-t * 120) * 0.3) * gain;
  }
}

function thud(at, gain) {
  const s = Math.floor(at * SR);
  let phase = 0;
  for (let i = 0; i < SR * 0.3 && s + i < N; i++) {
    const t = i / SR;
    phase += (2 * Math.PI * (80 + 120 * Math.exp(-t * 26))) / SR;
    x[s + i] += Math.sin(phase) * Math.exp(-t * 15) * gain;
  }
}

// The recording is dropped at 10.72 s; the pointer clicks at 13.38, 18.04 and 20.84 s.
thud(10.72, 0.22);
[13.38, 18.04, 20.84].forEach((t) => click(t, 0.16));

const out = Buffer.alloc(44 + N * 2);
out.write("RIFF", 0); out.writeUInt32LE(36 + N * 2, 4); out.write("WAVEfmt ", 8);
out.writeUInt32LE(16, 16); out.writeUInt16LE(1, 20); out.writeUInt16LE(1, 22);
out.writeUInt32LE(SR, 24); out.writeUInt32LE(SR * 2, 28); out.writeUInt16LE(2, 32); out.writeUInt16LE(16, 34);
out.write("data", 36); out.writeUInt32LE(N * 2, 40);
for (let i = 0; i < N; i++) out.writeInt16LE(Math.round(Math.max(-1, Math.min(1, x[i])) * 32767), 44 + i * 2);
writeFileSync(process.argv[2], out);
