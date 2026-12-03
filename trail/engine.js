/* Trail engine: one path that visits every square of a grid exactly once, moving up, down,
   left or right, and passes the numbered squares in order (1 first, the last number last).
   Generates puzzles with exactly one solution, from a seed so the Daily is the same for everyone. */
(function (root) {
  'use strict';

  // ---------- seeded random numbers ----------
  function hashStr(s) { let h = 1779033703 ^ s.length; for (let i = 0; i < s.length; i++) { h = Math.imul(h ^ s.charCodeAt(i), 3432918353); h = h << 13 | h >>> 19; } return h >>> 0; }
  function rng(seed) { let a = seed >>> 0; return function () { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }

  // ---------- grid ----------
  const NB = {};
  function neighbors(N) {
    if (NB[N]) return NB[N];
    const out = [];
    for (let i = 0; i < N * N; i++) {
      const r = Math.floor(i / N), c = i % N, n = [];
      if (r > 0) n.push(i - N); if (r < N - 1) n.push(i + N); if (c > 0) n.push(i - 1); if (c < N - 1) n.push(i + 1);
      out.push(n);
    }
    return (NB[N] = out);
  }
  const adjacent = (N, a, b) => neighbors(N)[a].includes(b);

  // ---------- a random path through every square ----------
  // Start from a back-and-forth path and apply many "backbite" moves: join one end to a square
  // next to it, and reverse the part of the path in between. This mixes the shape thoroughly.
  function randomPath(N, rand) {
    const C = N * N, path = [];
    for (let r = 0; r < N; r++) for (let k = 0; k < N; k++) path.push(r * N + (r % 2 ? N - 1 - k : k));
    const nb = neighbors(N), pos = new Int32Array(C);
    const reindex = () => { for (let k = 0; k < C; k++) pos[path[k]] = k; };
    reindex();
    const moves = C * C * 3;
    for (let m = 0; m < moves; m++) {
      if (rand() < .5) path.reverse(), reindex();
      const end = path[C - 1], opts = nb[end].filter(x => x !== path[C - 2]);
      const x = opts[Math.floor(rand() * opts.length)], k = pos[x];
      // path[k] is next to the end: reverse path[k+1 .. C-1]
      for (let a = k + 1, b = C - 1; a < b; a++, b--) { const t = path[a]; path[a] = path[b]; path[b] = t; }
      for (let a = k + 1; a < C; a++) pos[path[a]] = a;
    }
    if (rand() < .5) path.reverse();
    return path;
  }

  // ---------- solver ----------
  // Finds up to `limit` solutions. nums[i] = the number on square i, or 0.
  // Returns {sols, complete}; complete is false if it gave up after `budget` steps.
  // walls: optional list of [a, b] square pairs the trail may not cross between.
  const edgeKey = (a, b) => a < b ? a * 4096 + b : b * 4096 + a;
  function openNeighbors(N, walls) {
    if (!walls || !walls.length) return neighbors(N);
    const w = new Set(walls.map(([a, b]) => edgeKey(a, b)));
    return neighbors(N).map((ns, i) => ns.filter(j => !w.has(edgeKey(i, j))));
  }
  function solve(N, nums, limit, budget, walls) {
    const C = N * N, nb = openNeighbors(N, walls);
    let K = 0, start = -1; for (let i = 0; i < C; i++) if (nums[i]) { K = Math.max(K, nums[i]); if (nums[i] === 1) start = i; }
    const endCell = nums.indexOf(K);
    const used = new Uint8Array(C), path = [start]; used[start] = 1;
    const sols = []; let steps = 0; budget = budget || 2e6;
    const seen = new Int32Array(C); let stamp = 0;
    // Every unused square must still be reachable from the head, and no unused square may be a
    // dead end (fewer than two free sides), except the last number's square, which ends the path.
    function ok(head) {
      stamp++; let reach = 0;
      const stack = [head]; seen[head] = stamp;
      while (stack.length) { const x = stack.pop(); for (const y of nb[x]) if (!used[y] && seen[y] !== stamp) { seen[y] = stamp; reach++; stack.push(y); } }
      if (reach !== C - path.length) return false;
      let deadEnds = 0;
      for (let i = 0; i < C; i++) {
        if (used[i]) continue;
        let free = 0; for (const y of nb[i]) if (!used[y] || y === head) free++;
        if (free < 2) { if (i !== endCell) { if (free === 0) return false; deadEnds++; if (deadEnds > 1) return false; } else if (free === 0) return false; }
      }
      return true;
    }
    function dfs(head, next) {
      if (sols.length >= limit || ++steps > budget) return;
      if (path.length === C) { if (head === endCell) sols.push(path.slice()); return; }
      for (const y of nb[head]) {
        if (used[y]) continue;
        if (nums[y] && nums[y] !== next) continue;
        if (y === endCell && path.length !== C - 1) continue;
        used[y] = 1; path.push(y);
        if (ok(y)) dfs(y, nums[y] ? next + 1 : next);
        path.pop(); used[y] = 0;
        if (sols.length >= limit) return;
      }
    }
    if (start < 0 || endCell < 0) return { sols, complete: true };
    dfs(start, 2);
    return { sols, complete: steps <= budget };
  }

  // ---------- puzzles ----------
  // easy: 7x7; hard: 10x10. Both have walls: a wall between two squares means the trail can't
  // go straight from one to the other. The puzzle starts with only a few numbers, and walls are
  // added only where another solution would get through, so the board stays open and twisty.
  // daily: 6x6, numbers only (unchanged, so every past and present Daily stays the same puzzle).
  const LEVELS = {
    easy: { N: 7, start: 5, walls: true, wallStart: .25 },
    hard: { N: 10, start: 6, walls: true, wallStart: .3 },
    daily: { N: 6, start: 6 }
  };
  function makeFromRand(level, rand) {
    const L = LEVELS[level];
    return L.walls ? makeWalled(level, rand) : makeNumbered(level, rand);
  }
  function spreadMarks(L, C, rand) {
    const marks = new Set([0, C - 1]);
    const gap = (C - 1) / (L.start - 1);
    for (let k = 1; k < L.start - 1; k++) marks.add(Math.max(1, Math.min(C - 2, Math.round(k * gap + (rand() - .5) * gap * .6))));
    return marks;
  }
  function makeWalled(level, rand) {
    const L = LEVELS[level], N = L.N, C = N * N;
    for (let attempt = 0; attempt < 20; attempt++) {
      const sol = randomPath(N, rand);
      const marks = spreadMarks(L, C, rand);
      const nums = new Array(C).fill(0);
      [...marks].sort((a, b) => a - b).forEach((p, k) => { nums[sol[p]] = k + 1; });
      const onPath = new Set(); for (let k = 1; k < C; k++) onPath.add(edgeKey(sol[k - 1], sol[k]));
      const free = []; // edges the answer never crosses: the only places a wall can go
      for (let i = 0; i < C; i++) for (const j of neighbors(N)[i]) if (i < j && !onPath.has(edgeKey(i, j))) free.push([i, j]);
      const walls = [], walled = new Set();
      const addWall = (a, b) => { const k = edgeKey(a, b); if (walled.has(k) || onPath.has(k)) return false; walled.add(k); walls.push(a < b ? [a, b] : [b, a]); return true; };
      // a few walls to start with, so the search has less to try
      for (let n = Math.round(free.length * (L.wallStart || 0)); n > 0;) { const [a, b] = free[Math.floor(rand() * free.length)]; if (addWall(a, b)) n--; }
      for (let tries = 0; tries < free.length + 5; tries++) {
        const r = solve(N, nums, 2, 4e5, walls);
        if (r.complete && r.sols.length === 1) return { N, level, nums, sol: r.sols[0], K: marks.size, walls };
        const alt = r.sols.find(p => p.some((x, k) => x !== sol[k]));
        if (alt) { const d = alt.findIndex((x, k) => x !== sol[k]); addWall(alt[d - 1], alt[d]); continue; }
        // Too many ways to search through: add a few walls where the answer doesn't go.
        for (let n = 0, added = 0; n < 50 && added < 3; n++) { const [a, b] = free[Math.floor(rand() * free.length)]; if (addWall(a, b)) added++; }
      }
    }
    throw new Error('Could not make a puzzle');
  }
  function makeNumbered(level, rand) {
    const L = LEVELS[level], N = L.N, C = N * N;
    for (let attempt = 0; attempt < 20; attempt++) {
      const sol = randomPath(N, rand);
      // Spread the starting numbers evenly along the path, with a little jitter.
      const marks = new Set([0, C - 1]);
      const gap = (C - 1) / (L.start - 1);
      for (let k = 1; k < L.start - 1; k++) marks.add(Math.max(1, Math.min(C - 2, Math.round(k * gap + (rand() - .5) * gap * .6))));
      const build = () => { const nums = new Array(C).fill(0); [...marks].sort((a, b) => a - b).forEach((p, k) => { nums[sol[p]] = k + 1; }); return nums; };
      let nums = build();
      // Add a number where another solution first strays from ours, until only ours is left.
      for (let tries = 0; tries <= C; tries++) {
        const r = solve(N, nums, 2);
        if (!r.complete) break;
        if (r.sols.length === 1) return { N, level, nums, sol: r.sols[0], K: marks.size };
        // Number a square (not yet numbered) that the other solution reaches at a different step,
        // choosing the one nearest to where the two paths first split.
        const alt = r.sols.find(p => p.some((x, k) => x !== sol[k]));
        const d = alt.findIndex((x, k) => x !== sol[k]);
        // Best: a number that the other solution would pass out of order, which rules it out.
        const altPos = new Int32Array(C); alt.forEach((x, k) => { altPos[x] = k; });
        const sorted = [...marks].sort((a, b) => a - b);
        const kills = j => { // with sol[j] numbered too, does alt still pass the numbers in order?
          const order = sorted.concat(j).sort((a, b) => a - b).map(m => altPos[sol[m]]);
          for (let k = 1; k < order.length; k++) if (order[k] < order[k - 1]) return true;
          return false;
        };
        let pick = -1, fallback = -1;
        for (let j = 1; j < C - 1; j++) {
          if (marks.has(j) || alt[j] === sol[j]) continue;
          const closer = p => p < 0 || Math.abs(j - d) < Math.abs(p - d);
          if (kills(j)) { if (closer(pick)) pick = j; } else if (closer(fallback)) fallback = j;
        }
        if (pick < 0) pick = fallback;
        if (pick < 0) break;
        marks.add(pick);
        nums = build();
      }
    }
    throw new Error('Could not make a puzzle');
  }

  function generate(level, seed) {
    const rand = rng(seed == null ? (Math.random() * 4294967296) >>> 0 : seed);
    return makeFromRand(level, rand);
  }
  function daily(dateStr) { const p = makeFromRand('daily', rng(hashStr('trail-daily-' + dateStr))); p.daily = dateStr; return p; }

  root.TrailEngine = { LEVELS, generate, daily, solve, neighbors, adjacent, randomPath };
})(typeof window !== 'undefined' ? window : globalThis);
