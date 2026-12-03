/* Sudoku engine: any size (4x4, 6x6, 9x9), seeded generation, uniqueness check,
   and a human-style logic solver used to grade difficulty. */
(function (root) {
  'use strict';

  // ---------- Geometry ----------
  const GEO = {};
  function geom(N) {
    if (GEO[N]) return GEO[N];
    const BR = N === 9 ? 3 : 2;            // box rows
    const BC = N === 4 ? 2 : 3;            // box cols
    const C = N * N;
    const ROW = new Int8Array(C), COL = new Int8Array(C), BOX = new Int8Array(C);
    for (let i = 0; i < C; i++) {
      const r = Math.floor(i / N), c = i % N;
      ROW[i] = r; COL[i] = c;
      BOX[i] = Math.floor(r / BR) * (N / BC) + Math.floor(c / BC);
    }
    const rows = [], cols = [], boxes = [];
    for (let k = 0; k < N; k++) { rows.push([]); cols.push([]); boxes.push([]); }
    for (let i = 0; i < C; i++) { rows[ROW[i]].push(i); cols[COL[i]].push(i); boxes[BOX[i]].push(i); }
    const units = rows.concat(cols, boxes);
    const PEERS = [];
    for (let i = 0; i < C; i++) {
      const s = new Set();
      for (const u of [rows[ROW[i]], cols[COL[i]], boxes[BOX[i]]]) for (const j of u) if (j !== i) s.add(j);
      PEERS.push(Array.from(s));
    }
    const FULL = ((1 << (N + 1)) - 1) & ~1;
    return (GEO[N] = { N, BR, BC, C, ROW, COL, BOX, rows, cols, boxes, units, PEERS, FULL });
  }

  function popcount(x) { let c = 0; while (x) { x &= x - 1; c++; } return c; }
  function lowDigit(m) { let d = 0; while (!(m & (1 << d))) d++; return d; }

  // ---------- Random ----------
  function mulberry32(seed) {
    let a = seed >>> 0;
    return function () {
      a = (a + 0x6D2B79F5) >>> 0;
      let t = a;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  function hashString(s) {
    let h = 2166136261 >>> 0;
    for (let i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; }
    return h;
  }
  function shuffle(a, rnd) {
    for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); const t = a[i]; a[i] = a[j]; a[j] = t; }
    return a;
  }

  // ---------- Solution counting (bitmask backtracking, MRV) ----------
  function countSolutions(G, g, limit) {
    const { N, C, ROW, COL, BOX, FULL } = G;
    const grid = g.slice(); let count = 0;
    const rows = new Int32Array(N), cols = new Int32Array(N), boxes = new Int32Array(N);
    for (let i = 0; i < C; i++) if (grid[i]) { const b = 1 << grid[i]; rows[ROW[i]] |= b; cols[COL[i]] |= b; boxes[BOX[i]] |= b; }
    function rec() {
      let best = -1, bestMask = 0, bestCount = 99;
      for (let i = 0; i < C; i++) if (!grid[i]) {
        const m = ~(rows[ROW[i]] | cols[COL[i]] | boxes[BOX[i]]) & FULL;
        const c = popcount(m);
        if (c === 0) return;
        if (c < bestCount) { bestCount = c; best = i; bestMask = m; if (c === 1) break; }
      }
      if (best < 0) { count++; return; }
      const r = ROW[best], c = COL[best], b = BOX[best];
      for (let d = 1; d <= N; d++) if (bestMask & (1 << d)) {
        const bit = 1 << d; grid[best] = d; rows[r] |= bit; cols[c] |= bit; boxes[b] |= bit;
        rec();
        grid[best] = 0; rows[r] &= ~bit; cols[c] &= ~bit; boxes[b] &= ~bit;
        if (count >= limit) return;
      }
    }
    rec(); return count;
  }

  function fullGrid(G, rnd) {
    const { N, C, PEERS } = G;
    const g = new Array(C).fill(0);
    const digits = []; for (let d = 1; d <= N; d++) digits.push(d);
    function ok(i, d) { const p = PEERS[i]; for (let k = 0; k < p.length; k++) if (g[p[k]] === d) return false; return true; }
    function rec(i) {
      if (i === C) return true;
      for (const d of shuffle(digits.slice(), rnd)) if (ok(i, d)) { g[i] = d; if (rec(i + 1)) return true; }
      g[i] = 0; return false;
    }
    rec(0); return g;
  }

  // ---------- Logic solver for grading ----------
  // Returns {solved, level}. level: 1 singles, 2 locked candidates, 3 pairs/triples, 9 needs more.
  function gradePuzzle(G, puz) {
    const { N, C, PEERS, units, rows, cols, boxes, ROW, COL, BOX, FULL } = G;
    const vals = puz.slice();
    const cand = new Int32Array(C);
    for (let i = 0; i < C; i++) cand[i] = vals[i] ? 0 : FULL;
    for (let i = 0; i < C; i++) if (vals[i]) for (const p of PEERS[i]) cand[p] &= ~(1 << vals[i]);
    let left = 0; for (let i = 0; i < C; i++) if (!vals[i]) left++;
    let level = 0;
    function place(i, d) { vals[i] = d; cand[i] = 0; left--; for (const p of PEERS[i]) cand[p] &= ~(1 << d); }

    function singles() {
      let any = false;
      for (let i = 0; i < C; i++) if (!vals[i] && popcount(cand[i]) === 1) { place(i, lowDigit(cand[i])); any = true; }
      for (const u of units) for (let d = 1; d <= N; d++) {
        const bit = 1 << d; let pos = -1, n = 0, placed = false;
        for (const i of u) { if (vals[i] === d) { placed = true; break; } if (cand[i] & bit) { n++; pos = i; } }
        if (!placed && n === 1) { place(pos, d); any = true; }
      }
      return any;
    }
    function locked() {
      let changed = false;
      // pointing: digit in a box confined to one row/col
      for (const b of boxes) for (let d = 1; d <= N; d++) {
        const bit = 1 << d; const ps = b.filter(i => cand[i] & bit);
        if (ps.length < 2) continue;
        const r = ROW[ps[0]], c = COL[ps[0]];
        if (ps.every(i => ROW[i] === r)) for (const i of rows[r]) if (BOX[i] !== BOX[ps[0]] && (cand[i] & bit)) { cand[i] &= ~bit; changed = true; }
        if (ps.every(i => COL[i] === c)) for (const i of cols[c]) if (BOX[i] !== BOX[ps[0]] && (cand[i] & bit)) { cand[i] &= ~bit; changed = true; }
      }
      // claiming: digit in a row/col confined to one box
      for (const line of rows.concat(cols)) for (let d = 1; d <= N; d++) {
        const bit = 1 << d; const ps = line.filter(i => cand[i] & bit);
        if (ps.length < 2) continue;
        const bx = BOX[ps[0]];
        if (ps.every(i => BOX[i] === bx)) for (const i of boxes[bx]) if (!line.includes(i) && (cand[i] & bit)) { cand[i] &= ~bit; changed = true; }
      }
      return changed;
    }
    function subsets() {
      let changed = false;
      for (const u of units) {
        const open = u.filter(i => !vals[i]);
        // naked pairs / triples
        for (let k = 2; k <= 3; k++) {
          const pool = open.filter(i => { const c = popcount(cand[i]); return c >= 2 && c <= k; });
          const combo = (start, chosen, mask) => {
            if (chosen.length === k) {
              if (popcount(mask) !== k) return;
              for (const i of open) if (!chosen.includes(i) && (cand[i] & mask)) { cand[i] &= ~mask; changed = true; }
              return;
            }
            for (let s = start; s < pool.length; s++) { const m = mask | cand[pool[s]]; if (popcount(m) <= k) combo(s + 1, chosen.concat(pool[s]), m); }
          };
          combo(0, [], 0);
        }
        // hidden pairs
        const where = {};
        for (let d = 1; d <= N; d++) { const ps = open.filter(i => cand[i] & (1 << d)); if (ps.length === 2) where[d] = ps; }
        const ds = Object.keys(where).map(Number);
        for (let a = 0; a < ds.length; a++) for (let b = a + 1; b < ds.length; b++) {
          const A = where[ds[a]], B = where[ds[b]];
          if (A[0] === B[0] && A[1] === B[1]) {
            const keep = (1 << ds[a]) | (1 << ds[b]);
            for (const i of A) if (cand[i] & ~keep) { cand[i] &= keep; changed = true; }
          }
        }
      }
      return changed;
    }

    let guard = 0;
    while (left > 0 && guard++ < 2000) {
      if (singles()) { level = Math.max(level, 1); continue; }
      if (locked()) { level = Math.max(level, 2); continue; }
      if (subsets()) { level = Math.max(level, 3); continue; }
      return { solved: false, level: 9 };
    }
    return { solved: left === 0, level: Math.max(level, 1) };
  }

  // ---------- Levels ----------
  // target: clue count to dig down to (0 = as few as possible)
  // accept(grade): whether the puzzle is the right kind; score picks the best fallback
  const LEVELS = {
    k4:     { N: 4, target: 7,  accept: g => g.level <= 1, attempts: 20 },
    k6:     { N: 6, target: 15, accept: g => g.level <= 1, attempts: 20 },
    easy:   { N: 9, target: 38, accept: g => g.level <= 1, attempts: 12 },
    medium: { N: 9, target: 30, accept: g => g.level <= 2, attempts: 12 },
    hard:   { N: 9, target: 25, accept: g => g.level >= 2 && g.level <= 3, attempts: 40 },
    expert: { N: 9, target: 0,  accept: g => g.level === 9, attempts: 40 }
  };
  function score(lv, g, clues) {
    if (lv === 'expert') return g.level * 100 - clues;
    if (lv === 'hard') return (g.level >= 2 && g.level <= 3 ? 1000 : g.level === 9 ? 500 : 0) - clues;
    return (LEVELS[lv].accept(g) ? 1000 : 0) - clues;
  }

  function digOnce(G, rnd, target) {
    const sol = fullGrid(G, rnd), puz = sol.slice();
    let clues = G.C;
    const order = shuffle(Array.from({ length: G.C }, (_, i) => i), rnd);
    for (const i of order) {
      if (target && clues <= target) break;
      const keep = puz[i]; puz[i] = 0;
      if (countSolutions(G, puz, 2) !== 1) puz[i] = keep; else clues--;
    }
    return { sol, puz, clues };
  }

  // opts: {rnd, attempts, timeMs}
  function generate(lv, opts) {
    opts = opts || {};
    const L = LEVELS[lv], G = geom(L.N);
    const rnd = opts.rnd || Math.random;
    const attempts = opts.attempts || L.attempts;
    const t0 = Date.now();
    let best = null, bestScore = -Infinity;
    for (let a = 0; a < attempts; a++) {
      const p = digOnce(G, rnd, L.target);
      const g = gradePuzzle(G, p.puz);
      const s = score(lv, g, p.clues);
      if (s > bestScore) { bestScore = s; best = Object.assign(p, { grade: g.level, level: lv, N: L.N }); }
      if (L.accept(g)) break;
      if (opts.timeMs && Date.now() - t0 > opts.timeMs) break;
    }
    return best;
  }

  // Daily: same puzzle for everyone on a date. Difficulty rises through the week.
  const DAILY_BY_WEEKDAY = ['expert', 'easy', 'easy', 'medium', 'medium', 'hard', 'hard']; // Sun..Sat
  function dailyLevel(dateStr) {
    const [y, m, d] = dateStr.split('-').map(Number);
    return DAILY_BY_WEEKDAY[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
  }
  function daily(dateStr) {
    const lv = dailyLevel(dateStr);
    const rnd = mulberry32(hashString('sudoku-daily-v1:' + dateStr));
    return Object.assign(generate(lv, { rnd, attempts: lv === 'expert' ? 25 : LEVELS[lv].attempts }), { daily: dateStr });
  }

  const API = { geom, generate, daily, dailyLevel, gradePuzzle, countSolutions, LEVELS, mulberry32, hashString };
  if (typeof module !== 'undefined' && module.exports) module.exports = API; else root.SudokuEngine = API;
})(typeof window !== 'undefined' ? window : globalThis);
