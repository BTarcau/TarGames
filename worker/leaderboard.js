// Sudoku family leaderboard — Cloudflare Worker.
// Needs one KV namespace bound to this Worker under the variable name SCORES.
//
// POST /score   {family, name, id, mode, level, date, time, mistakes, hints}
// GET  /daily?family=…&date=YYYY-MM-DD   -> {rows:[{id,name,time,mistakes,hints}]}  fastest first
// GET  /best?family=…                    -> {rows:[{level,id,name,time}]}         fastest per level

const ORIGINS = ['https://btarcau.github.io'];
const LEVELS = ['easy', 'medium', 'hard', 'expert', 'k6', 'k4'];
const MODES = ['daily', ...LEVELS];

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
    const url = new URL(req.url);
    const family = clean(url.searchParams.get('family') || 'tarcau', 30).toLowerCase();

    if (req.method === 'POST' && url.pathname === '/score') {
      let b;
      try { b = await req.json(); } catch { return json(req, { error: 'Send JSON.' }, 400); }
      const fam = clean(b.family || 'tarcau', 30).toLowerCase();
      const name = clean(b.name, 20), id = clean(b.id, 40);
      const mode = String(b.mode), level = String(b.level), date = String(b.date);
      const time = Math.round(Number(b.time));
      if (!name || !id || !MODES.includes(mode) || !LEVELS.includes(level) || !isDate(date) || !(time > 0 && time < 86400))
        return json(req, { error: 'Score is missing a field or out of range.' }, 400);
      const entry = { id, name, time, mistakes: Math.max(0, Math.min(999, b.mistakes | 0)), hints: Math.max(0, Math.min(999, b.hints | 0)) };

      if (mode === 'daily') {
        const key = `d:${fam}:${date}`;
        const day = (await env.SCORES.get(key, 'json')) || {};
        const prev = day[id];
        day[id] = prev && prev.time <= time ? { ...prev, name } : entry;
        await env.SCORES.put(key, JSON.stringify(day), { expirationTtl: 60 * 60 * 24 * 60 });
      }
      const bkey = `b:${fam}`;
      const best = (await env.SCORES.get(bkey, 'json')) || {};
      best[level] = best[level] || {};
      const pb = best[level][id];
      best[level][id] = pb && pb.time <= time ? { ...pb, name } : { name, time };
      for (const lv of Object.keys(best)) if (best[lv][id]) best[lv][id].name = name; // keep renames in sync
      await env.SCORES.put(bkey, JSON.stringify(best));
      return json(req, { ok: true });
    }

    if (req.method === 'GET' && url.pathname === '/daily') {
      const date = url.searchParams.get('date') || '';
      if (!isDate(date)) return json(req, { error: 'Add ?date=YYYY-MM-DD.' }, 400);
      const day = (await env.SCORES.get(`d:${family}:${date}`, 'json')) || {};
      const rows = Object.values(day).sort((a, b) => a.time - b.time);
      return json(req, { rows });
    }

    if (req.method === 'GET' && url.pathname === '/best') {
      const best = (await env.SCORES.get(`b:${family}`, 'json')) || {};
      const rows = [];
      for (const lv of LEVELS) {
        const ps = Object.entries(best[lv] || {}).map(([id, v]) => ({ level: lv, id, ...v })).sort((a, b) => a.time - b.time);
        if (ps.length) rows.push(ps[0]);
      }
      return json(req, { rows });
    }

    return json(req, { error: 'Not found.' }, 404);
  }
};
