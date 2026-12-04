// Prints Trail puzzles from the JS engine (trail/engine.js), in the same form as main.swift.
const path = require('path');
require(path.join(__dirname, '../../../trail/engine.js')); // sets globalThis.TrailEngine
const T = globalThis.TrailEngine;
const days = +process.argv[2] || 40, seeds = +process.argv[3] || 12;
function show(label, p) {
  console.log(label + ' N=' + p.N + ' K=' + p.K + ' nums=' + p.nums.join(',') + ' walls=' + (p.walls || []).map(w => w[0] + '-' + w[1]).join(',') + ' sol=' + p.sol.join(','));
}
// hashStr and rng are private to engine.js: these are copies of its two lines, checked here so a
// slip in the Swift arithmetic shows up on its own line.
function hashStr(s) { let h = 1779033703 ^ s.length; for (let i = 0; i < s.length; i++) { h = Math.imul(h ^ s.charCodeAt(i), 3432918353); h = h << 13 | h >>> 19; } return h >>> 0; }
function rng(seed) { let a = seed >>> 0; return function () { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
for (const s of ['', 'a', 'trail-daily-2026-12-03', 'Tărcău ✓ 🐝']) console.log('hash ' + hashStr(s));
const r = rng(12345), out = []; for (let k = 0; k < 8; k++) out.push(Math.floor(r() * 4294967296)); console.log('rng ' + out.join(','));

let y = 2026, m = 1, d = 1; const monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
for (let k = 0; k < days; k++) {
  const date = y + '-' + String(m).padStart(2, '0') + '-' + String(d).padStart(2, '0');
  show('daily ' + date, T.daily(date));
  d += 9;
  while (d > monthDays[m - 1]) { d -= monthDays[m - 1]; m++; if (m > 12) { m = 1; y++; } }
}
for (const level of ['easy', 'hard']) for (let k = 0; k < seeds; k++) {
  const seed = (Math.imul(k, 2654435761) + 7) >>> 0;
  show(level + ' ' + seed, T.generate(level, seed));
}
