// Prints the Sudoku engine's puzzles for a fixed set of cases, from sudoku/engine.js.
// ios/check-sudoku.sh compares this with the same cases from SudokuEngine.swift (main.swift).
const E = require(process.argv[2]);
const line = (label, p) => console.log([label, p.level, p.grade, p.N, p.clues, p.puz.join(''), p.sol.join('')].join(' '));
const pad = n => String(n).padStart(2, '0');

// the Daily: 70 days in a row, then days around leap days, year ends and far dates
const dates = [];
for (let k = 0; k < 70; k++) { const d = new Date(Date.UTC(2026, 10, 1 + k)); dates.push(d.getUTCFullYear() + '-' + pad(d.getUTCMonth() + 1) + '-' + pad(d.getUTCDate())); }
dates.push('2024-02-29', '2025-12-31', '2028-02-29', '2030-01-01', '2000-01-01', '1999-12-31', '2100-03-01');
for (const d of dates) { console.log('level ' + d + ' ' + E.dailyLevel(d)); line('daily ' + d, E.daily(d)); }

// seeded puzzles on every level
for (const lv of ['easy', 'medium', 'hard', 'expert', 'k6', 'k4'])
  for (const seed of [1, 2, 3, 7, 42, 20261203, 4294967295, 2654435769])
    line('seed ' + lv + ' ' + seed, E.generate(lv, { rnd: E.mulberry32(seed) }));

// the pieces on their own
for (const s of ['', 'a', 'sudoku-daily-v1:2026-12-03', 'TarGames é ✓']) console.log('hash ' + JSON.stringify(s) + ' ' + E.hashString(s));
{ const r = E.mulberry32(123456789); const out = []; for (let k = 0; k < 8; k++) out.push(r()); console.log('rnd ' + out.join(' ')); }
for (const lv of ['easy', 'hard', 'expert', 'k6']) {
  const p = E.generate(lv, { rnd: E.mulberry32(99), attempts: 1 }), G = E.geom(p.N);
  const g = E.gradePuzzle(G, p.puz);
  console.log('grade ' + lv + ' ' + g.solved + ' ' + g.level + ' count ' + E.countSolutions(G, p.puz, 2) + ' open ' + E.countSolutions(G, p.puz.map((v, i) => i % 3 ? v : 0), 50));
}
