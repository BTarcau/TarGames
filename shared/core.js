/* TarGames shared code, loaded by every game page as window.TG.
   Storage helpers, dates and times, the family player, the leaderboard server,
   toasts, confetti, sounds, the "update home-screen copies" check and the iPhone zoom lock.
   Each game keeps its own saved games and stats under its own localStorage prefix
   (Sudoku uses "sudoku-…"); the player (name, id, family) is shared by all games. */
(function (root) {
  'use strict';

  // ---------- storage ----------
  const store = {
    get(k, def) { try { const v = localStorage.getItem(k); return v == null ? def : JSON.parse(v); } catch (e) { return def; } },
    set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (e) {} },
    remove(k) { try { localStorage.removeItem(k); } catch (e) {} }
  };

  // ---------- dates and times ----------
  function today(d) { d = d || new Date(); return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); }
  function shiftDay(ds, n) { const [y, m, d] = ds.split('-').map(Number); return today(new Date(y, m - 1, d + n)); }
  const dayBefore = ds => shiftDay(ds, -1), dayAfter = ds => shiftDay(ds, 1);
  function fmt(t) { const m = Math.floor(t / 60), s = t % 60; return m + ':' + String(s).padStart(2, '0'); }
  function niceDay(ds) { const [y, m, d] = ds.split('-').map(Number); return ds === today() ? 'Today' : new Date(y, m - 1, d).toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' }); }

  // ---------- the player (shared by every game) ----------
  // Stored as tg-player. Earlier Sudoku-only versions stored it as sudoku-player; copy that over once.
  const PLAYER_KEY = 'tg-player';
  function player() {
    let p = store.get(PLAYER_KEY, null);
    if (!p) { p = store.get('sudoku-player', null); if (p) store.set(PLAYER_KEY, p); }
    return p;
  }
  function setPlayer(name) {
    const old = player();
    const p = { name, id: (old && old.id) || Math.random().toString(36).slice(2, 10) + Date.now().toString(36), family: (old && old.family) || 'tarcau' };
    store.set(PLAYER_KEY, p);
    return p;
  }
  function renamePlayer(name) { const p = player(); if (!p) return; p.name = name; store.set(PLAYER_KEY, p); }
  function family() { const p = player(); return (p && p.family) || 'tarcau'; }

  // ---------- family leaderboard server (Cloudflare Worker, see worker/leaderboard.js) ----------
  // Every request names its game; the Worker treats a request with no game as Sudoku.
  const LB_API = 'https://sudoku-leaderboard.a1-stucco-invoicer.workers.dev';
  function lbUrl(game, path, params) {
    const q = new URLSearchParams(Object.assign({ family: family(), game }, params || {}));
    return LB_API + path + '?' + q.toString();
  }
  function api(game, path, body) {
    const opts = body ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(Object.assign({ family: family(), game }, body)) } : undefined;
    const url = body ? LB_API + path : lbUrl(game, path);
    return fetch(url, opts).then(r => r.json().then(j => {
      if (!r.ok) throw new Error(j.error || 'Request failed');
      // The server folds a name the family already has into that player's id: use it from now on.
      if (path === '/score' && j.id) adoptId(j.id);
      return j;
    }));
  }
  function adoptId(id) { const p = player(); if (p && id && p.id !== id) { p.id = id; store.set(PLAYER_KEY, p); } }
  // After GET /players: take the name the leaderboard has for this player (it may have been renamed), and if
  // someone with this name was here first (this is a new home-screen icon or browser), become them.
  // Returns true when the name changed.
  const idAge = id => { const t = parseInt(String(id).slice(-8), 36); return Number.isFinite(t) ? t : Infinity; };
  function syncPlayer(players) {
    const me = player(); if (!me || !players) return false;
    const found = players.find(x => x.id === me.id), name = found ? found.name : me.name;
    const same = players.filter(x => x.name.trim().toLowerCase() === name.trim().toLowerCase())
      .sort((a, b) => idAge(a.id) - idAge(b.id) || (a.id < b.id ? -1 : 1))[0];
    if (same && idAge(same.id) < idAge(me.id)) adoptId(same.id);
    const want = same ? same.name : name;
    if (want !== me.name) { renamePlayer(want); return true; }
    return false;
  }

  // ---------- toasts ----------
  const MEDAL = '<svg viewBox="0 0 36 36" aria-hidden="true"><circle class="ring" cx="18" cy="18" r="17"/><path class="star" d="M18 7.5l3.1 6.6 7.2.8-5.4 4.9 1.5 7.1L18 23.3l-6.4 3.6 1.5-7.1-5.4-4.9 7.2-.8z"/></svg>';
  function toastBox() {
    let el = document.getElementById('toasts');
    if (!el) { el = document.createElement('div'); el.className = 'toasts'; el.id = 'toasts'; el.setAttribute('aria-live', 'polite'); document.body.appendChild(el); }
    return el;
  }
  function achievementToast(name) {
    const t = document.createElement('div'); t.className = 'toast';
    t.innerHTML = MEDAL + '<div><span>Achievement unlocked</span><b></b></div>'; t.querySelector('b').textContent = name;
    toastBox().appendChild(t); setTimeout(() => t.remove(), 3200);
  }
  function notice(title, text) {
    const t = document.createElement('div'); t.className = 'toast';
    t.innerHTML = '<div><span></span><b></b></div>'; t.querySelector('span').textContent = title; t.querySelector('b').textContent = text;
    toastBox().appendChild(t); setTimeout(() => t.remove(), 2600);
  }

  // ---------- busy overlay ----------
  function withBusy(text, fn) {
    const b = document.createElement('div'); b.className = 'busy'; b.textContent = text; document.body.appendChild(b);
    requestAnimationFrame(() => setTimeout(() => { try { fn(); } finally { b.remove(); } }, 20));
  }

  // ---------- celebrations ----------
  const reduceMotion = !!(root.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);
  function cssVar(n) { return getComputedStyle(document.documentElement).getPropertyValue(n).trim(); }
  function confetti() {
    if (reduceMotion) return;
    let cv = document.getElementById('confetti');
    if (!cv) { cv = document.createElement('canvas'); cv.id = 'confetti'; document.body.appendChild(cv); }
    const ctx = cv.getContext('2d'); cv.hidden = false;
    const dpr = Math.min(2, root.devicePixelRatio || 1), W = innerWidth, H = innerHeight; cv.width = W * dpr; cv.height = H * dpr; ctx.scale(dpr, dpr);
    const cols = [cssVar('--accent'), cssVar('--gold'), cssVar('--good'), cssVar('--bad'), '#8a5cf0'];
    const ps = []; for (let k = 0; k < 140; k++) ps.push({ x: W / 2 + (Math.random() - .5) * W * .3, y: H * .38, vx: (Math.random() - .5) * 11, vy: -Math.random() * 13 - 4, s: 5 + Math.random() * 6, r: Math.random() * 6.28, vr: (Math.random() - .5) * .35, c: cols[k % cols.length] });
    const t0 = performance.now();
    (function frame(t) {
      const el = t - t0; ctx.clearRect(0, 0, W, H);
      for (const p of ps) { p.vy += .32; p.vx *= .99; p.x += p.vx; p.y += p.vy; p.r += p.vr; ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(p.r); ctx.globalAlpha = Math.max(0, 1 - el / 2600); ctx.fillStyle = p.c; ctx.fillRect(-p.s / 2, -p.s / 3, p.s, p.s * .66); ctx.restore(); }
      if (el < 2600) requestAnimationFrame(frame); else { ctx.clearRect(0, 0, W, H); cv.hidden = true; }
    })(t0);
  }

  // ---------- sounds ----------
  // kind: 'win' (rising chord), 'bad' (low thud), 'good' (one chime, two when n > 1)
  let actx = null;
  function sound(kind, n) {
    try {
      actx = actx || new (root.AudioContext || root.webkitAudioContext)();
      if (actx.state === 'suspended') actx.resume();
      const notes = kind === 'win' ? [523.25, 659.25, 783.99, 1046.5] : kind === 'bad' ? [196] : (n > 1 ? [880, 1174.66] : [880]);
      notes.forEach((f, k) => {
        const o = actx.createOscillator(), g = actx.createGain(), t = actx.currentTime + k * (kind === 'win' ? .11 : .07);
        o.type = kind === 'bad' ? 'triangle' : 'sine'; o.frequency.value = f;
        g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(kind === 'bad' ? .05 : .08, t + .01); g.gain.exponentialRampToValueAtTime(.0001, t + (kind === 'win' ? .5 : .18));
        o.connect(g).connect(actx.destination); o.start(t); o.stop(t + .55);
      });
    } catch (e) {}
  }

  // ---------- updates ----------
  // Home-screen copies can keep running an old page for days. When the page opens or comes back
  // to the front, compare the live files with the ones this copy was built from; if they changed,
  // refresh the cached files and reload. Saved games and stats live in localStorage, which a
  // reload keeps.
  //   files:  the page's own files, relative to the page ('./' is the page itself)
  //   key:    localStorage key for this page's build hash
  //   beforeReload(): save anything in progress
  //   idle():  true when a periodic background check may reload the page (not mid-game)
  function textHash(t) { let h = 2166136261 >>> 0; for (let i = 0; i < t.length; i++) { h ^= t.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; } return h.toString(36); }
  function watchUpdates(opts) {
    const files = opts.files, key = opts.key;
    let updating = false, lastCheck = 0;
    async function check() {
      if (updating || Date.now() - lastCheck < 15000) return; lastCheck = Date.now();
      try {
        const bust = 'check=' + Date.now();
        const texts = await Promise.all(files.map(u => fetch(u + (u.includes('?') ? '&' : '?') + bust, { cache: 'no-store' }).then(r => r.ok ? r.text() : null)));
        if (texts.some(t => t == null)) return;
        const live = textHash(texts.join('\n')), have = store.get(key, null);
        if (!have) { store.set(key, live); return; }
        if (have === live) return;
        updating = true;
        await Promise.all(files.concat(files.includes('./') ? ['index.html'] : []).map(u => fetch(u, { cache: 'reload' }).catch(() => {})));
        store.set(key, live);
        if (opts.beforeReload) opts.beforeReload();
        location.reload();
      } catch (e) {}
    }
    document.addEventListener('visibilitychange', () => { if (!document.hidden) check(); });
    root.addEventListener('pageshow', e => { if (e.persisted) check(); });
    setInterval(() => { if (!document.hidden && (!opts.idle || opts.idle())) check(); }, 10 * 60 * 1000);
    setTimeout(check, 1500);
    return check;
  }

  // ---------- staying in a game ----------
  // A game page calls TG.enterGame('<id>') when it opens. Until someone presses its back link
  // (class "backlink"), opening the TarGames menu goes straight back into that game.
  function enterGame(id) {
    store.set('tg-game', id);
    document.querySelectorAll('.backlink').forEach(a => a.addEventListener('click', () => store.remove('tg-game')));
  }

  // ---------- block pinch and double-tap zoom on iPhone ----------
  function lockZoom() {
    ['gesturestart', 'gesturechange', 'gestureend'].forEach(t => document.addEventListener(t, e => e.preventDefault(), { passive: false }));
    document.addEventListener('touchmove', e => { if (e.scale !== undefined && e.scale !== 1) e.preventDefault(); }, { passive: false });
  }

  root.TG = {
    store, today, dayBefore, dayAfter, fmt, niceDay,
    player, setPlayer, renamePlayer, family,
    LB_API, lbUrl, api, syncPlayer,
    MEDAL, achievementToast, notice, withBusy,
    reduceMotion, cssVar, confetti, sound,
    watchUpdates, lockZoom, enterGame
  };
})(window);
