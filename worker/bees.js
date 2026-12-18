// Bee Kingdom online games: the watch server, one Durable Object per Game Center match.
//
// Turns travel through Game Center's turn-based matches; this server only keeps what any player
// may change at any time, from any phone, without holding the match (see
// ios/BeeKingdomCore/Sources/BeeKingdomCore/Online.swift):
//
// - each seat's watches (a list: watches stack), with a version that goes up whenever they change;
// - "your watch went off" news for each seat, kept until their phone has shown it, and pushed;
// - a vote to end the game early.
//
// It knows nothing of the rules. Before a die is used, the phone holding the match reads the
// watches, works out which go off, and claims them here: the claim counts only if none of those
// watches changed meanwhile (otherwise it gets the watches as they are now and works it out again).
// A claim used them up: each fire says what that seat has left (`left`), and their owners hear about it.
//
// :id is the Game Center match ID. A phone takes its seat once, proving its Game Center player;
// it gets a key for that seat (the same player asking again gets the same key, on a new phone).
//
// POST /bees/matches/:id/seat   {seat, players, name, player, proof, [token, env]} -> {key, book}
// GET  /bees/matches/:id        -> {book}
// POST /bees/matches/:id/watch  {key, watch: [..]|null} -> {book}     set or clear your watches
// POST /bees/matches/:id/claim  {key, id, fires: [{seat, version, text, left}]} -> {book}
//                               409 {conflict: true, book} when a watch changed meanwhile.
//                               `id`: the holder's, so a claim sent again counts once.
// POST /bees/matches/:id/news   {key} -> {news: [{id, move, text, time}]}   your watches that went off
// POST /bees/matches/:id/seen   {key, ids} -> {ok}                    shown: forget them
// POST /bees/matches/:id/vote   {key, agree} -> {book}                ask/agree to end, or keep playing
// POST /bees/matches/:id/moved  {key, next?, text?} -> {ok, pushes, sent}
//                               the match changed: tell open phones; with `next` (a seat) and
//                               `text`, also push "your turn" to that seat. `pushes`: the server
//                               can push at all; `sent`: how many of that seat's phones took it.
// POST /bees/matches/:id/device {key, token, env} -> {ok}             for pushes
// GET  /bees/matches/:id/live   WebSocket: {"changed": "book"|"match"|"news", book}
//
// `book` is {players, watches: [{watch, version}], vote: {proposer, agreed} | null,
// names: [name|null]}. `watch` is the app's list of Watches, as JSON; the server only stores it.
//
// Pushes need three secrets on the Worker (Cloudflare → Workers → sudoku-leaderboard → Settings →
// Variables and Secrets): APNS_KEY (the .p8 file's text), APNS_KEY_ID and APNS_TEAM_ID. Without
// them everything works, with no pushes. A match nobody has touched for 120 days is deleted.

const TOPIC = 'com.targames.app';
const KEEP_FOR = 120 * 24 * 3600 * 1000;
const MAX_WATCH = 4000;  // bytes of JSON: a seat's whole list of watches
const NEWS_KEPT = 30;

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });
const clean = (s, n) => String(s || '').replace(/[\u0000-\u001f<>]/g, '').trim().slice(0, n);
const randomHex = bytes => [...crypto.getRandomValues(new Uint8Array(bytes))].map(b => b.toString(16).padStart(2, '0')).join('');
const validPlayer = id => /^[A-Za-z0-9:._-]{4,100}$/.test(id);
const validMatch = id => /^[A-Za-z0-9:._-]{4,100}$/.test(id);

/// Routes /bees/… from the Worker's fetch.
export async function handleBees(req, env) {
  const url = new URL(req.url);
  const parts = url.pathname.split('/').filter(Boolean);   // ['bees', 'matches', id, action?]
  if (parts[1] !== 'matches' || !parts[2]) return json({ error: 'Not found.' }, 404);
  const id = decodeURIComponent(parts[2]);
  if (!validMatch(id)) return json({ error: 'Not a match.' }, 400);
  const stub = env.BEE_GAMES.get(env.BEE_GAMES.idFromName('match:' + id));
  const inner = new URL(`https://match/${encodeURIComponent(id)}/${parts[3] || ''}`);
  return stub.fetch(new Request(inner, req));
}

// JSON with keys sorted, so the same watch compares equal however the app wrote it.
function canon(v) {
  if (Array.isArray(v)) return '[' + v.map(canon).join(',') + ']';
  if (v && typeof v === 'object') return '{' + Object.keys(v).sort().map((k) => JSON.stringify(k) + ':' + canon(v[k])).join(',') + '}';
  return JSON.stringify(v);
}

// True when `left` is the list `stored` with exactly one entry taken out.
function lessOne(stored, left) {
  const list = Array.isArray(stored) ? stored : stored ? [stored] : [];
  // apps write none as null and one as a single watch, more as a list
  left = Array.isArray(left) ? left : left ? [left] : [];
  if (left.length !== list.length - 1) return false;
  const rest = list.map(canon);
  for (const w of left) {
    const i = rest.indexOf(canon(w));
    if (i < 0) return false;
    rest.splice(i, 1);
  }
  return true;
}

export class BeeGame {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }

  async fetch(req) {
    const url = new URL(req.url);
    const [, rawId, action] = url.pathname.split('/');
    const id = decodeURIComponent(rawId);
    const meta = await this.ctx.storage.get('meta');

    if (action === 'live') {
      if (req.headers.get('upgrade') !== 'websocket') return json({ error: 'Expected a WebSocket.' }, 426);
      const pair = new WebSocketPair();
      this.ctx.acceptWebSocket(pair[1]);
      return new Response(null, { status: 101, webSocket: pair[0] });
    }
    if (action === '' && req.method === 'GET') return json({ book: this.book(meta) });
    if (req.method !== 'POST') return json({ error: 'Not found.' }, 404);
    let b;
    try { b = await req.json(); } catch { return json({ error: 'Send JSON.' }, 400); }

    if (action === 'seat') return this.takeSeat(id, meta, b);
    if (!meta) return json({ error: 'Nobody has taken a seat in this match yet.' }, 404);
    const seat = meta.seats.findIndex(s => s && s.key && s.key === b.key);
    if (seat < 0) return json({ error: 'This phone hasn’t taken its seat in that match.' }, 403);
    await this.touch();
    if (action === 'watch') return this.setWatch(meta, seat, b);
    if (action === 'claim') return this.claim(meta, seat, b);
    if (action === 'news') return json({ news: (await this.ctx.storage.get('news:' + seat)) || [] });
    if (action === 'seen') return this.seen(seat, b);
    if (action === 'vote') return this.vote(meta, seat, b);
    if (action === 'moved') return this.moved(meta, seat, b);
    if (action === 'device') return this.device(meta, seat, b);
    return json({ error: 'Not found.' }, 404);
  }

  async takeSeat(id, meta, b) {
    const players = b.players | 0;
    const seat = b.seat | 0;
    if (players < 2 || players > 5 || seat < 0 || seat >= players) return json({ error: 'No such seat.' }, 400);
    const player = String(b.player || '');
    if (!validPlayer(player)) return json({ error: 'Not a Game Center player.' }, 400);
    if (!await gameCenterProof(this.env, player, b.proof)) return json({ error: 'Game Center couldn’t confirm that player.' }, 403);
    meta = meta || {
      id, players, created: Date.now(),
      seats: Array(players).fill(null),
      watches: Array.from({ length: players }, () => ({ watch: null, version: 0 })),
      vote: null, claims: []
    };
    if (meta.players !== players) return json({ error: 'That match has a different number of players.' }, 409);
    const elsewhere = meta.seats.findIndex((s, i) => s && s.player === player && i !== seat);
    if (elsewhere >= 0) return json({ error: 'You already have a seat in this match.', seat: elsewhere }, 409);
    let s = meta.seats[seat];
    if (s && s.player !== player) return json({ error: 'Someone else has that seat.' }, 409);
    if (!s) s = meta.seats[seat] = { player, key: randomHex(16), devices: [] };
    s.name = clean(b.name, 20) || s.name || null;
    addDevice(s, b);
    await this.ctx.storage.put('meta', meta);
    await this.touch();
    this.broadcast('book', meta);
    return json({ key: s.key, book: this.book(meta) });
  }

  async setWatch(meta, seat, b) {
    const w = b.watch === null || b.watch === undefined ? null : b.watch;
    if (w !== null && (typeof w !== 'object' || JSON.stringify(w).length > MAX_WATCH)) return json({ error: 'Not a watch.' }, 400);
    const cur = meta.watches[seat];
    // Newer apps say which version they changed: if a watch went off since, refuse, so a used-up
    // watch isn't put back. (Older apps send none.)
    if (typeof b.version === 'number' && b.version !== cur.version) {
      return json({ conflict: true, book: this.book(meta) }, 409);
    }
    if (JSON.stringify(cur.watch) !== JSON.stringify(w)) {
      meta.watches[seat] = { watch: w, version: cur.version + 1 };
      await this.ctx.storage.put('meta', meta);
      this.broadcast('book', meta);
    }
    return json({ book: this.book(meta) });
  }

  // The holder's phone says which watches went off for a die. All or nothing: if any of them
  // changed since the phone read them, nothing is used and it gets the watches as they are now.
  async claim(meta, seat, b) {
    const cid = clean(b.id, 100);
    if (!cid) return json({ error: 'Send the claim’s id.' }, 400);
    if (meta.claims.includes(cid)) return json({ book: this.book(meta), again: true });
    const fires = Array.isArray(b.fires) ? b.fires.slice(0, 5) : [];
    for (const f of fires) {
      const w = meta.watches[f.seat | 0];
      if (!w || f.seat === seat || w.watch === null || w.version !== (f.version | 0)) {
        return json({ conflict: true, book: this.book(meta) }, 409);
      }
    }
    const time = Date.now();
    const holder = meta.seats[seat] && meta.seats[seat].name;
    for (const f of fires) {
      const s = f.seat | 0;
      // What the seat has left once this watch is used up (older apps send none: all cleared).
      // (Older apps send none: all cleared. Newer ones send null when none are left.)
      let left = f.left && typeof f.left === 'object' && JSON.stringify(f.left).length <= MAX_WATCH ? f.left : null;
      // Only ever one watch used up: what's left must be the stored list less exactly one.
      if (left !== null && !lessOne(meta.watches[s].watch, left)) left = null;
      meta.watches[s] = { watch: left, version: meta.watches[s].version + 1 };
      const text = clean(f.text, 200);
      const list = (await this.ctx.storage.get('news:' + s)) || [];
      list.push({ id: cid + ':' + s, move: b.move | 0, text, time });
      await this.ctx.storage.put('news:' + s, list.slice(-NEWS_KEPT));
      const body = `${holder ? holder + '’s die set off your watch: ' : 'Your watch went off: '}${text} Set another while you have the Pollen.`;
      this.ctx.waitUntil(this.push(meta, [s], body, { news: true }));
    }
    meta.claims = [...meta.claims, cid].slice(-50);
    await this.ctx.storage.put('meta', meta);
    this.broadcast(fires.length ? 'news' : 'book', meta);
    return json({ book: this.book(meta) });
  }

  async seen(seat, b) {
    const ids = new Set(Array.isArray(b.ids) ? b.ids.map(String) : []);
    const list = (await this.ctx.storage.get('news:' + seat)) || [];
    await this.ctx.storage.put('news:' + seat, list.filter(n => !ids.has(n.id)));
    return json({ ok: true });
  }

  async vote(meta, seat, b) {
    const agree = b.agree === true;
    const before = meta.vote;
    if (!meta.vote) {
      if (agree) meta.vote = { proposer: seat, agreed: [seat] };
    } else if (!agree) {
      meta.vote = null;
    } else if (!meta.vote.agreed.includes(seat)) {
      meta.vote.agreed.push(seat);
    }
    await this.ctx.storage.put('meta', meta);
    this.broadcast('book', meta);
    if (!before && meta.vote) {
      const name = (meta.seats[seat] && meta.seats[seat].name) || 'Someone';
      const others = meta.seats.map((_, i) => i).filter(i => i !== seat);
      this.ctx.waitUntil(this.push(meta, others, `${name} wants to end your Bee Kingdom game. Do you agree?`));
    }
    return json({ book: this.book(meta) });
  }

  // The holder's phone saved a move. Phones with the game open load it again; and when the turn
  // went to another seat, that seat's phones get "your turn" from here too. Game Center sends its
  // own, but it doesn't always show (builds 10 and 11: often only the icon number changed).
  async moved(meta, seat, b) {
    this.broadcast('match', meta);
    const pushes = this.canPush();
    let sent = 0;
    const next = Number.isInteger(b.next) ? b.next : -1;
    const text = clean(b.text, 200);
    if (pushes && text && next !== seat && meta.seats[next]) {
      // The same id as the app's own "your turn" for this match, so the two never stack up.
      sent = await this.push(meta, [next], text, { turn: true }, ('turn-' + meta.id).slice(0, 64));
    }
    return json({ ok: true, pushes, sent });
  }

  canPush() { return !!(this.env.APNS_KEY && this.env.APNS_KEY_ID && this.env.APNS_TEAM_ID); }

  async device(meta, seat, b) {
    if (!addDevice(meta.seats[seat], b)) return json({ error: 'Not a device token.' }, 400);
    await this.ctx.storage.put('meta', meta);
    return json({ ok: true });
  }

  // What every phone in the match may see: no keys, players or device tokens.
  book(meta) {
    if (!meta) return null;
    return {
      players: meta.players,
      watches: meta.watches,
      vote: meta.vote,
      names: meta.seats.map(s => (s && s.name) || null)
    };
  }

  broadcast(what, meta) {
    const msg = JSON.stringify({ changed: what, book: this.book(meta) });
    for (const ws of this.ctx.getWebSockets()) { try { ws.send(msg); } catch { } }
  }

  async touch() { await this.ctx.storage.setAlarm(Date.now() + KEEP_FOR); }
  async alarm() { await this.ctx.storage.deleteAll(); }

  webSocketMessage(ws, msg) { if (msg === 'ping') ws.send('pong'); }
  webSocketClose(ws, code) { try { ws.close(code, 'bye'); } catch { } }
  webSocketError() { }

  // Returns how many phones Apple accepted it for.
  async push(meta, seats, text, extra = {}, collapse = null) {
    if (!text || !this.canPush()) return 0;
    let changed = false, sent = 0;
    for (const seat of seats) {
      const s = meta.seats[seat];
      if (!s) continue;
      for (const d of [...(s.devices || [])]) {
        const payload = { aps: { alert: { title: 'Bee Kingdom', body: text }, sound: 'default', 'thread-id': meta.id }, match: meta.id, ...extra };
        const status = await sendPush(this.env, d, payload, collapse);
        if (status === 200) sent++;
        if (status === 410 || status === 400) { s.devices = s.devices.filter(x => x.token !== d.token); changed = true; }
      }
    }
    if (changed) {
      // Saved against the latest copy, so a watch set meanwhile isn't lost.
      const latest = await this.ctx.storage.get('meta');
      for (const [i, s] of meta.seats.entries()) if (s && latest.seats[i]) latest.seats[i].devices = s.devices;
      await this.ctx.storage.put('meta', latest);
    }
    return sent;
  }
}

/// Adds the push token in `b` to the seat. Returns false if there's none or it isn't one.
function addDevice(s, b) {
  const token = String(b.token || '');
  if (!/^[0-9a-f]{32,200}$/i.test(token)) return false;
  const env = b.env === 'sandbox' ? 'sandbox' : 'production';
  s.devices = [{ token, env }, ...(s.devices || []).filter(d => d.token !== token)].slice(0, 3);
  return true;
}

// Game Center's identity signature (GKLocalPlayer.fetchItems(forIdentityVerificationSignature:)):
// Apple's key signs teamPlayerID + bundle ID + timestamp (UInt64, big-endian) + salt.
// BEES_TRUST_PLAYERS=1 (only in a local .dev.vars, for testing) skips the check.
const certKeys = new Map();   // publicKeyURL -> CryptoKey

async function gameCenterProof(env, player, proof) {
  if (env.BEES_TRUST_PLAYERS === '1') return true;
  try {
    if (!proof) return false;
    const url = new URL(String(proof.publicKeyURL || ''));
    if (url.protocol !== 'https:' || !(url.hostname === 'apple.com' || url.hostname.endsWith('.apple.com'))) return false;
    const ts = Number(proof.timestamp);
    const ms = ts > 1e12 ? ts : ts * 1000;
    if (!Number.isFinite(ms) || Math.abs(Date.now() - ms) > 2 * 24 * 3600 * 1000) return false;
    let key = certKeys.get(url.href);
    if (!key) {
      const res = await fetch(url.href, { cf: { cacheTtl: 86400 } });
      if (!res.ok) return false;
      key = await crypto.subtle.importKey('spki', spkiFromCert(new Uint8Array(await res.arrayBuffer())),
        { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);
      certKeys.set(url.href, key);
    }
    const enc = new TextEncoder();
    const time = new Uint8Array(8);
    new DataView(time.buffer).setBigUint64(0, BigInt(Math.round(ts)));
    const salt = fromBase64(proof.salt);
    const data = concat([enc.encode(player), enc.encode(TOPIC), time, salt]);
    return await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, fromBase64(proof.signature), data);
  } catch (e) {
    console.log('Game Center proof failed', String(e));
    return false;
  }
}

const fromBase64 = s => Uint8Array.from(atob(String(s || '')), c => c.charCodeAt(0));
function concat(arrays) {
  const out = new Uint8Array(arrays.reduce((n, a) => n + a.length, 0));
  let at = 0;
  for (const a of arrays) { out.set(a, at); at += a.length; }
  return out;
}

// The public key (SubjectPublicKeyInfo) out of an X.509 certificate, DER or PEM.
export function spkiFromCert(bytes) {
  if (bytes[0] === 0x2d) bytes = fromBase64(new TextDecoder().decode(bytes).replace(/-----[^-]+-----/g, '').replace(/\s+/g, ''));
  const tlv = at => {
    let len = bytes[at + 1], head = 2;
    if (len & 0x80) { const n = len & 0x7f; len = 0; for (let i = 0; i < n; i++) len = len * 256 + bytes[at + 2 + i]; head = 2 + n; }
    return { tag: bytes[at], start: at + head, end: at + head + len };
  };
  const cert = tlv(0), tbs = tlv(cert.start);
  let at = tbs.start;
  if (bytes[at] === 0xa0) at = tlv(at).end;          // version
  for (let i = 0; i < 5; i++) at = tlv(at).end;        // serial, signature, issuer, validity, subject
  const spki = tlv(at);
  if (spki.tag !== 0x30) throw new Error('No public key in the certificate.');
  return bytes.slice(at, spki.end);
}

// MARK: - APNs

let cachedJWT = null;   // {token, at}

async function apnsJWT(env) {
  if (cachedJWT && Date.now() - cachedJWT.at < 45 * 60 * 1000) return cachedJWT.token;
  const b64url = buf => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  const enc = obj => b64url(new TextEncoder().encode(JSON.stringify(obj)));
  const pem = env.APNS_KEY.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const head = enc({ alg: 'ES256', kid: env.APNS_KEY_ID }) + '.' + enc({ iss: env.APNS_TEAM_ID, iat: Math.floor(Date.now() / 1000) });
  const sig = await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(head));
  cachedJWT = { token: head + '.' + b64url(sig), at: Date.now() };
  return cachedJWT.token;
}

async function sendPush(env, device, payload, collapse = null) {
  try {
    const host = device.env === 'sandbox' ? 'api.sandbox.push.apple.com' : 'api.push.apple.com';
    const res = await fetch(`https://${host}/3/device/${device.token}`, {
      method: 'POST',
      headers: {
        authorization: 'bearer ' + await apnsJWT(env),
        'apns-topic': TOPIC, 'apns-push-type': 'alert', 'apns-priority': '10',
        'content-type': 'application/json',
        ...(collapse ? { 'apns-collapse-id': collapse } : {})
      },
      body: JSON.stringify(payload)
    });
    if (!res.ok) console.log('APNs', res.status, await res.text());
    return res.status;
  } catch (e) {
    console.log('APNs failed', String(e));
    return 0;
  }
}
