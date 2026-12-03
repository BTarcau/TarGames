// TarGames family leaderboard — Cloudflare Worker, shared by every game in the suite.
// Needs one KV namespace bound to this Worker under the variable name SCORES.
//
// Every request names its game (?game=… or "game" in the JSON body). No game means Sudoku,
// so copies of the app from before the suite keep working.
//
// POST /score   {game, family, name, id, mode, level, date, time, mistakes, hints, helps, reveals}
// GET  /daily?game=…&family=…&date=YYYY-MM-DD -> {rows:[{id,name,time,mistakes,hints}]}  fastest first
// GET  /best?game=…&family=…[&all=1]         -> {rows:[{level,id,name,time}]}         fastest per level (all=1: everyone)
// GET  /players?family=…                      -> {players:[{id,name,dailies,levels}]}  across every game
// GET  /version                               -> {version, games}  which build is running
// Admin (opened in the app with a hidden gesture; no PIN by choice):
// POST /admin/delete-daily  {game, family, date, id}
// POST /admin/delete-best   {game, family, level, id}
// POST /admin/rename        {family, id, name}   every game
// POST /admin/remove-player {family, id}         every game
//
// Adding a game: add it to GAMES with its levels. Its scores are stored under keys that include
// the game's name; Sudoku keeps the keys it had before the suite (d:<family>:<date>, b:<family>).

const ORIGINS = ['https://btarcau.github.io'];
// Bump on each change. GET /version shows which build Cloudflare is running, to check that
// pushes to the TarGames repo still deploy the Worker.
const VERSION = '2026-12-02.1';
const GAMES = {
  sudoku: { levels: ['easy', 'medium', 'hard', 'expert', 'k6', 'k4'] },
  trail: { levels: ['easy', 'hard', 'daily'] }   // the Daily is its own size, so it has its own best time
};
const dailyPrefix = (game, fam) => game === 'sudoku' ? `d:${fam}:` : `d:${game}:${fam}:`;
const dailyKey = (game, fam, date) => dailyPrefix(game, fam) + date;
const bestKey = (game, fam) => game === 'sudoku' ? `b:${fam}` : `b:${game}:${fam}`;

function cors(req) {
  const o = req.headers.get('origin') || '';
  return {
    'access-control-allow-origin': ORIGINS.includes(o) ? o : ORIGINS[0],
    'access-control-allow-methods': 'GET, POST, OPTIONS',
    'access-control-allow-headers': 'content-type',
    'vary': 'origin'
  };
}
function json(req, data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json', ...cors(req) } });
}
const clean = (s, n) => String(s || '').replace(/[\u0000-\u001f<>]/g, '').trim().slice(0, n);
const isDate = s => /^\d{4}-\d{2}-\d{2}$/.test(s);

export default {
  async fetch(req, env) {
    if (req.method === 'OPTIONS') return new Response(null, { headers: cors(req) });
    if (req.method === 'GET' && new URL(req.url).pathname === '/version') return json(req, { version: VERSION, games: Object.keys(GAMES) });
    const url = new URL(req.url);
    const family = clean(url.searchParams.get('family') || 'tarcau', 30).toLowerCase();
    const pickGame = g => { g = String(g || 'sudoku').toLowerCase(); return GAMES[g] ? g : null; };
    const qGame = pickGame(url.searchParams.get('game'));

    if (req.method === 'POST' && url.pathname === '/score') {
      let b;
      try { b = await req.json(); } catch { return json(req, { error: 'Send JSON.' }, 400); }
      const fam = clean(b.family || 'tarcau', 30).toLowerCase();
      const game = pickGame(b.game);
      if (!game) return json(req, { error: 'Unknown game.' }, 400);
      const LEVELS = GAMES[game].levels;
      const name = clean(b.name, 20), id = clean(b.id, 40);
      const mode = String(b.mode), level = String(b.level), date = String(b.date);
      const time = Math.round(Number(b.time));
      if (!name || !id || !(mode === 'daily' || LEVELS.includes(mode)) || !LEVELS.includes(level) || !isDate(date) || !(time > 0 && time < 86400))
        return json(req, { error: 'Score is missing a field or out of range.' }, 400);
      const entry = { id, name, time, mistakes: Math.max(0, Math.min(999, b.mistakes | 0)), hints: Math.max(0, Math.min(999, b.hints | 0)) };

      if (mode === 'daily') {
        const key = dailyKey(game, fam, date);
        const day = (await env.SCORES.get(key, 'json')) || {};
        const prev = day[id];
        day[id] = prev && prev.time <= time ? { ...prev, name } : entry;
        await env.SCORES.put(key, JSON.stringify(day), { expirationTtl: 60 * 60 * 24 * 60 });
      }
      // Any mistake, more than 5 Helps or more than 3 Reveals: the solve still shows on the daily,
      // but not in best times.
      const bestOk = (b.mistakes | 0) === 0 && (b.helps | 0) <= 5 && (b.reveals | 0) <= 3;
      const bkey = bestKey(game, fam);
      const best = (await env.SCORES.get(bkey, 'json')) || {};
      best[level] = best[level] || {};
      const pb = best[level][id];
      if (bestOk) best[level][id] = pb && pb.time <= time ? { ...pb, name } : { name, time };
      for (const lv of Object.keys(best)) if (best[lv][id]) best[lv][id].name = name; // keep renames in sync
      await env.SCORES.put(bkey, JSON.stringify(best));
      return json(req, { ok: true });
    }

    if (req.method === 'GET' && url.pathname === '/daily') {
      if (!qGame) return json(req, { error: 'Unknown game.' }, 400);
      const date = url.searchParams.get('date') || '';
      if (!isDate(date)) return json(req, { error: 'Add ?date=YYYY-MM-DD.' }, 400);
      const day = (await env.SCORES.get(dailyKey(qGame, family, date), 'json')) || {};
      const rows = Object.values(day).sort((a, b) => a.time - b.time);
      return json(req, { rows });
    }

    if (req.method === 'GET' && url.pathname === '/best') {
      if (!qGame) return json(req, { error: 'Unknown game.' }, 400);
      const best = (await env.SCORES.get(bestKey(qGame, family), 'json')) || {};
      const rows = [];
      const all = url.searchParams.get('all') === '1';
      for (const lv of GAMES[qGame].levels) {
        const ps = Object.entries(best[lv] || {}).map(([id, v]) => ({ level: lv, id, ...v })).sort((a, b) => a.time - b.time);
        if (all) rows.push(...ps); else if (ps.length) rows.push(ps[0]);
      }
      return json(req, { rows });
    }

    // Every daily key for a family in one game (dailies expire after 60 days).
    // Sudoku's prefix d:<family>: would also match another game's d:<game>:<family>: if a family were
    // named after a game, so keys are checked to be exactly prefix + date.
    const dailyKeys = async (game, fam) => {
      const keys = [], prefix = dailyPrefix(game, fam); let cursor;
      do { const r = await env.SCORES.list({ prefix, cursor }); keys.push(...r.keys.map(k => k.name).filter(k => isDate(k.slice(prefix.length)))); cursor = r.list_complete ? null : r.cursor; } while (cursor);
      return keys;
    };
    const DAY_TTL = { expirationTtl: 60 * 60 * 24 * 60 };

    if (req.method === 'GET' && url.pathname === '/players') {
      const players = {};
      for (const game of Object.keys(GAMES)) {
        const best = (await env.SCORES.get(bestKey(game, family), 'json')) || {};
        for (const lv of Object.keys(best)) for (const [id, v] of Object.entries(best[lv])) {
          const p = players[id] = players[id] || { id, name: v.name, dailies: 0, levels: 0 }; p.levels++; p.name = v.name;
        }
        for (const key of await dailyKeys(game, family)) {
          const day = (await env.SCORES.get(key, 'json')) || {};
          for (const [id, v] of Object.entries(day)) { const p = players[id] = players[id] || { id, name: v.name, dailies: 0, levels: 0 }; p.dailies++; }
        }
      }
      return json(req, { players: Object.values(players).sort((a, b) => a.name.localeCompare(b.name)) });
    }

    if (req.method === 'POST' && url.pathname.startsWith('/admin/')) {
      let b;
      try { b = await req.json(); } catch { return json(req, { error: 'Send JSON.' }, 400); }
      const fam = clean(b.family || 'tarcau', 30).toLowerCase();
      const id = clean(b.id, 40);
      if (!id) return json(req, { error: 'Which player? Send an id.' }, 400);
      const game = pickGame(b.game);
      if (!game) return json(req, { error: 'Unknown game.' }, 400);
      const bkey = bestKey(game, fam);
      const action = url.pathname.slice(7);

      if (action === 'delete-daily') {
        const date = String(b.date);
        if (!isDate(date)) return json(req, { error: 'Send a date as YYYY-MM-DD.' }, 400);
        const key = dailyKey(game, fam, date), day = (await env.SCORES.get(key, 'json')) || {};
        if (!day[id]) return json(req, { error: 'That score is already gone.' }, 404);
        delete day[id];
        await env.SCORES.put(key, JSON.stringify(day), DAY_TTL);
        return json(req, { ok: true });
      }
      if (action === 'delete-best') {
        const level = String(b.level);
        const best = (await env.SCORES.get(bkey, 'json')) || {};
        if (!best[level] || !best[level][id]) return json(req, { error: 'That time is already gone.' }, 404);
        delete best[level][id];
        await env.SCORES.put(bkey, JSON.stringify(best));
        return json(req, { ok: true });
      }
      if (action === 'rename' || action === 'remove-player') {
        const name = clean(b.name, 20);
        if (action === 'rename' && !name) return json(req, { error: 'Send the new name.' }, 400);
        for (const g of Object.keys(GAMES)) {
          const gkey = bestKey(g, fam);
          const best = (await env.SCORES.get(gkey, 'json')) || {};
          let changed = false;
          for (const lv of Object.keys(best)) if (best[lv][id]) { changed = true; if (action === 'rename') best[lv][id].name = name; else delete best[lv][id]; }
          if (changed) await env.SCORES.put(gkey, JSON.stringify(best));
          for (const key of await dailyKeys(g, fam)) {
            const day = (await env.SCORES.get(key, 'json')) || {};
            if (!day[id]) continue;
            if (action === 'rename') day[id].name = name; else delete day[id];
            await env.SCORES.put(key, JSON.stringify(day), DAY_TTL);
          }
        }
        return json(req, { ok: true });
      }
      return json(req, { error: 'Unknown admin action.' }, 404);
    }

    return json(req, { error: 'Not found.' }, 404);
  }
};
