// Bee Kingdom online games — one Durable Object per game, inside the leaderboard Worker.
//
// The server keeps each game's ordered log and knows nothing of the rules: every phone replays
// the log through the same Swift engine and works out the same game (see
// ios/BeeKingdomCore/Sources/BeeKingdomCore/Online.swift). The server's jobs are to seat the
// players, number and time-stamp each entry, check that a phone only posts for its own seat,
// tell the phones with the game open that something changed, and send push notifications.
//
// POST /bees/games                 {players, followEachDie, watches, name, hive, [followSeconds, turnSeconds, code]}
//                                  -> {code, seat: 0, key, game}
// POST /bees/games/:code/join      {name, hive} -> {seat, key, game}
// GET  /bees/games/:code?since=N   -> {game, entries: [{seq, seat, time, id, post}]}  entries after N
// POST /bees/games/:code/post      {key, id, post, [notify: {seats, text}]} -> {entry}
//                                  `id` is the phone's own: a post sent again is kept once.
//                                  `notify`: who it's now waiting on (the phone worked it out).
// POST /bees/games/:code/remind    {key, seat} -> {ok}  a "your move is waiting" notification
// POST /bees/games/:code/device    {key, token, env: 'sandbox'|'production', [player]} -> {ok}  for pushes;
//                                  `player`: this seat's Game Center player (teamPlayerID), kept only
//                                  if that player signed this token up (POST /bees/players)
// GET  /bees/games/:code/live      WebSocket: sends {"changed": seq} whenever the game changes
// POST /bees/games/:code/invite    {key, players: [teamPlayerID]} -> {sent: [teamPlayerID]}
//                                  a notification to Game Center friends, while seats are open
//
// POST /bees/players               {player, name, token, env, proof: {publicKeyURL, signature, salt, timestamp}}
//                                  -> {ok}  this phone can be invited by its Game Center player
//                                  (teamPlayerID); `proof` is Game Center's identity signature,
//                                  so nobody can sign up as someone else.
// POST /bees/players/reachable     {players: [teamPlayerID]} -> {players: [...]} those who can be invited
//
// `game` is {code, players, followEachDie, watches, followSeconds, turnSeconds, created, started,
// seed, seats: [{name, hive, [player]}], count}. Seats fill in join order; the game starts (started is set,
// and seed is shown) when the last seat fills. Times are milliseconds since 1970.
//
// Push notifications need three secrets on the Worker (Cloudflare → Workers → sudoku-leaderboard →
// Settings → Variables and Secrets): APNS_KEY (the .p8 file's text), APNS_KEY_ID and APNS_TEAM_ID.
// Without them games work the same, just with no notifications.
//
// A game nobody has touched for 120 days is deleted.

const TOPIC = 'com.targames.app';
const KEEP_FOR = 120 * 24 * 3600 * 1000;
const MAX_ENTRY = 4000;   // bytes of JSON per post
const MAX_ENTRIES = 20000;

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });
const clean = (s, n) => String(s || '').replace(/[\u0000-\u001f<>]/g, '').trim().slice(0, n);
const randomHex = bytes => [...crypto.getRandomValues(new Uint8Array(bytes))].map(b => b.toString(16).padStart(2, '0')).join('');
const newCode = () => String(100000 + (crypto.getRandomValues(new Uint32Array(1))[0] % 900000));

/// Routes /bees/… from the Worker's fetch.
export async function handleBees(req, env) {
  const url = new URL(req.url);
  const parts = url.pathname.split('/').filter(Boolean);   // ['bees', 'games', code?, action?]
  if (parts[1] === 'players' && req.method === 'POST') {
    let b;
    try { b = await req.json(); } catch { return json({ error: 'Send JSON.' }, 400); }
    if (parts.length === 2) return registerPlayer(env, b);
    if (parts[2] === 'reachable') return reachable(env, b);
  }
  if (parts[1] !== 'games') return json({ error: 'Not found.' }, 404);

  if (parts.length === 2 && req.method === 'POST') {
    let b;
    try { b = await req.json(); } catch { return json({ error: 'Send JSON.' }, 400); }
    // A code asked for (testing) is used if it's free; otherwise a new one until one is free.
    const wanted = /^\d{6}$/.test(String(b.code || '')) ? [String(b.code)] : [];
    for (const code of [...wanted, newCode(), newCode(), newCode(), newCode(), newCode()]) {
      const stub = env.BEE_GAMES.get(env.BEE_GAMES.idFromName(code));
      const res = await stub.fetch(new Request(`https://game/${code}/create`, { method: 'POST', body: JSON.stringify(b) }));
      if (res.status !== 409) return res;
    }
    return json({ error: 'No free game code. Try again.' }, 503);
  }

  const code = parts[2];
  if (!/^\d{6}$/.test(code || '')) return json({ error: 'A game code has 6 digits.' }, 400);
  const stub = env.BEE_GAMES.get(env.BEE_GAMES.idFromName(code));
  const action = parts[3] || '';
  const inner = new URL(`https://game/${code}/${action}`);
  inner.search = url.search;
  return stub.fetch(new Request(inner, req));
}

export class BeeGame {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
  }

  async fetch(req) {
    const url = new URL(req.url);
    const [, code, action] = url.pathname.split('/');
    const meta = await this.ctx.storage.get('meta');

    if (action === 'create') {
      if (meta) return json({ error: 'Taken.' }, 409);
      return this.create(code, await req.json());
    }
    if (!meta) return json({ error: 'No game with that code.' }, 404);

    if (action === 'live') {
      if (req.headers.get('upgrade') !== 'websocket') return json({ error: 'Expected a WebSocket.' }, 426);
      const pair = new WebSocketPair();
      this.ctx.acceptWebSocket(pair[1]);
      return new Response(null, { status: 101, webSocket: pair[0] });
    }
    if (action === '' && req.method === 'GET') {
      const since = Math.max(0, parseInt(url.searchParams.get('since') || '0', 10) || 0);
      return json({ game: this.shown(meta), entries: await this.entries(since, meta.count) });
    }
    if (req.method !== 'POST') return json({ error: 'Not found.' }, 404);
    let b;
    try { b = await req.json(); } catch { return json({ error: 'Send JSON.' }, 400); }

    if (action === 'join') return this.join(meta, b);
    const seat = meta.seats.findIndex(s => s.key && s.key === b.key);
    if (seat < 0) return json({ error: 'This phone isn’t seated in that game.' }, 403);
    if (action === 'post') return this.post(meta, seat, b);
    if (action === 'device') return this.device(meta, seat, b);
    if (action === 'remind') return this.remind(meta, seat, b);
    if (action === 'invite') return this.invite(meta, seat, b);
    return json({ error: 'Not found.' }, 404);
  }

  async create(code, b) {
    const players = b.players | 0;
    if (players < 2 || players > 5) return json({ error: 'A game has 2 to 5 players.' }, 400);
    const name = clean(b.name, 20), hive = clean(b.hive, 20);
    if (!name || !hive) return json({ error: 'Send your name and hive.' }, 400);
    const seed = crypto.getRandomValues(new BigUint64Array(1))[0] || 1n;
    const limit = v => (Number.isFinite(v) && v >= 10 && v <= 7 * 86400) ? Math.round(v) : null;
    const meta = {
      code, players,
      followEachDie: b.followEachDie !== false,
      watches: b.watches === true,
      followSeconds: limit(b.followSeconds), turnSeconds: limit(b.turnSeconds),
      created: Date.now(), started: null, seed: seed.toString(),
      seats: [{ name, hive, key: randomHex(16), devices: [] }],
      count: 0
    };
    await this.ctx.storage.put('meta', meta);
    await this.touch();
    return json({ code, seat: 0, key: meta.seats[0].key, game: this.shown(meta) });
  }

  async join(meta, b) {
    if (meta.seats.length >= meta.players) return json({ error: 'That game is full.' }, 409);
    const name = clean(b.name, 20), hive = clean(b.hive, 20);
    if (!name || !hive) return json({ error: 'Send your name and hive.' }, 400);
    if (meta.seats.some(s => s.hive === hive)) return json({ error: 'That hive is taken: pick another.', taken: meta.seats.map(s => s.hive) }, 409);
    const key = randomHex(16);
    meta.seats.push({ name, hive, key, devices: [] });
    const seat = meta.seats.length - 1;
    const full = meta.seats.length === meta.players;
    if (full) meta.started = Date.now();
    await this.ctx.storage.put('meta', meta);
    await this.touch();
    this.broadcast(meta);
    const others = meta.seats.map((_, i) => i).filter(i => i !== seat);
    if (full) this.ctx.waitUntil(this.push(meta, others, `Everyone's in: your Bee Kingdom game has started.`));
    else this.ctx.waitUntil(this.push(meta, others, `${name} joined your Bee Kingdom game.`));
    return json({ seat, key, game: this.shown(meta) });
  }

  async post(meta, seat, b) {
    if (!meta.started) return json({ error: 'The game starts when everyone has joined.' }, 409);
    const id = clean(b.id, 64);
    if (!id || typeof b.post !== 'object' || b.post === null) return json({ error: 'Send an id and a post.' }, 400);
    const known = await this.ctx.storage.get('id:' + id);
    if (known) return json({ entry: await this.ctx.storage.get(entryKey(known)) });
    if (JSON.stringify(b.post).length > MAX_ENTRY) return json({ error: 'That post is too big.' }, 413);
    if (meta.count >= MAX_ENTRIES) return json({ error: 'This game is too long to carry on.' }, 409);
    const entry = { seq: meta.count + 1, seat, time: Date.now(), id, post: b.post };
    meta.count = entry.seq;
    await this.ctx.storage.put({ meta, [entryKey(entry.seq)]: entry, ['id:' + id]: entry.seq });
    await this.touch();
    this.broadcast(meta);
    const n = b.notify;
    if (n && Array.isArray(n.seats)) {
      const seats = n.seats.filter(s => Number.isInteger(s) && s >= 0 && s < meta.seats.length && s !== seat);
      if (seats.length) this.ctx.waitUntil(this.push(meta, seats, clean(n.text, 180)));
    }
    return json({ entry });
  }

  async device(meta, seat, b) {
    const token = String(b.token || '');
    if (!/^[0-9a-f]{32,200}$/i.test(token)) return json({ error: 'Not a device token.' }, 400);
    const env = b.env === 'sandbox' ? 'sandbox' : 'production';
    // A token belongs to one phone: take it off any other seat (the same phone in two seats can't happen).
    const s = meta.seats[seat];
    s.devices = [{ token, env }, ...(s.devices || []).filter(d => d.token !== token)].slice(0, 3);
    // Who sits here, so the others can invite them to their next game: believed only when Game
    // Center's proof signed this very phone up as that player.
    const player = String(b.player || '');
    if (validPlayer(player) && s.player !== player) {
      const p = await this.env.SCORES.get(playerKey(player), 'json');
      if (p && (p.devices || []).some(d => d.token === token)) s.player = player;
    }
    await this.ctx.storage.put('meta', meta);
    return json({ ok: true });
  }

  async remind(meta, seat, b) {
    const to = b.seat | 0;
    if (to === seat || !meta.seats[to]) return json({ error: 'No such player.' }, 400);
    const last = (await this.ctx.storage.get('reminded:' + to)) || 0;
    if (Date.now() - last < 10 * 60 * 1000) return json({ ok: true, already: true });
    await this.ctx.storage.put('reminded:' + to, Date.now());
    this.ctx.waitUntil(this.push(meta, [to], `${meta.seats[seat].name} is waiting for you in Bee Kingdom.`));
    return json({ ok: true });
  }

  // A notification to each Game Center friend asked for who has a phone signed up. Each friend
  // hears about this game at most once every 10 minutes, and a game sends 30 invites at most.
  async invite(meta, seat, b) {
    if (meta.seats.length >= meta.players) return json({ error: 'That game is full.' }, 409);
    const ids = [...new Set((Array.isArray(b.players) ? b.players : []).map(p => String(p)).filter(validPlayer))].slice(0, 10);
    const total = (await this.ctx.storage.get('invites')) || 0;
    if (total + ids.length > 30) return json({ error: 'This game has sent all the invites it can.' }, 429);
    const sent = [];
    const from = meta.seats[seat].name;
    for (const id of ids) {
      const last = (await this.ctx.storage.get('invited:' + id)) || 0;
      if (Date.now() - last < 10 * 60 * 1000) { sent.push(id); continue; }
      const p = await this.env.SCORES.get(playerKey(id), 'json');
      if (!p || !p.devices || !p.devices.length) continue;
      await this.ctx.storage.put('invited:' + id, Date.now());
      sent.push(id);
      if (!this.env.APNS_KEY || !this.env.APNS_KEY_ID || !this.env.APNS_TEAM_ID) continue;
      const body = `${from} invited you to a Bee Kingdom game for ${meta.players}. Tap to join.`;
      const payload = { aps: { alert: { title: 'Bee Kingdom', body }, sound: 'default', 'thread-id': meta.code }, invite: meta.code };
      let kept = [];
      for (const d of p.devices) {
        const status = await sendPush(this.env, d, payload);
        if (status !== 410 && status !== 400) kept.push(d);
      }
      if (kept.length !== p.devices.length) { p.devices = kept; await this.env.SCORES.put(playerKey(id), JSON.stringify(p), { expirationTtl: PLAYER_KEEP }); }
    }
    await this.ctx.storage.put('invites', total + ids.length);
    return json({ sent });
  }

  // The game as anyone may see it: no seat keys or device tokens, and no seed until it starts.
  shown(meta) {
    return {
      code: meta.code, players: meta.players, followEachDie: meta.followEachDie, watches: meta.watches,
      followSeconds: meta.followSeconds, turnSeconds: meta.turnSeconds,
      created: meta.created, started: meta.started, seed: meta.started ? meta.seed : null,
      seats: meta.seats.map(s => s.player ? { name: s.name, hive: s.hive, player: s.player } : { name: s.name, hive: s.hive }), count: meta.count
    };
  }

  async entries(since, count) {
    if (since >= count) return [];
    const got = await this.ctx.storage.list({ start: entryKey(since + 1), end: entryKey(count + 1) });
    return [...got.values()];
  }

  broadcast(meta) {
    const msg = JSON.stringify({ changed: meta.count, seats: meta.seats.length });
    for (const ws of this.ctx.getWebSockets()) { try { ws.send(msg); } catch { } }
  }

  async touch() { await this.ctx.storage.setAlarm(Date.now() + KEEP_FOR); }
  async alarm() { await this.ctx.storage.deleteAll(); }

  webSocketMessage(ws, msg) { if (msg === 'ping') ws.send('pong'); }
  webSocketClose(ws, code) { try { ws.close(code, 'bye'); } catch { } }
  webSocketError() { }

  async push(meta, seats, text) {
    if (!text || !this.env.APNS_KEY || !this.env.APNS_KEY_ID || !this.env.APNS_TEAM_ID) return;
    let changed = false;
    for (const seat of seats) {
      const s = meta.seats[seat];
      for (const d of [...(s.devices || [])]) {
        const status = await sendPush(this.env, d, { aps: { alert: { title: 'Bee Kingdom', body: text }, sound: 'default', 'thread-id': meta.code }, code: meta.code });
        if (status === 410 || status === 400) { s.devices = s.devices.filter(x => x.token !== d.token); changed = true; }
      }
    }
    if (changed) {
      // Saved against the latest copy, so a move posted meanwhile isn't lost.
      const latest = await this.ctx.storage.get('meta');
      for (const [i, s] of meta.seats.entries()) if (latest.seats[i]) latest.seats[i].devices = s.devices;
      await this.ctx.storage.put('meta', latest);
    }
  }
}

const entryKey = seq => 'e:' + String(seq).padStart(8, '0');

// MARK: - Game Center players
//
// Kept in the Worker's KV (SCORES) under beeplayer:<teamPlayerID>: {name, devices: [{token, env}]},
// for 180 days after the phone last signed up (every launch does).

const PLAYER_KEEP = 180 * 24 * 3600;
const playerKey = id => 'beeplayer:' + id;
const validPlayer = id => /^[A-Za-z0-9:._-]{4,100}$/.test(id);

async function registerPlayer(env, b) {
  const player = String(b.player || '');
  if (!validPlayer(player)) return json({ error: 'Not a Game Center player.' }, 400);
  const token = String(b.token || '');
  if (!/^[0-9a-f]{32,200}$/i.test(token)) return json({ error: 'Not a device token.' }, 400);
  if (!await gameCenterProof(env, player, b.proof)) return json({ error: 'Game Center couldn’t confirm that player.' }, 403);
  const p = (await env.SCORES.get(playerKey(player), 'json')) || { devices: [] };
  p.name = clean(b.name, 40);
  const denv = b.env === 'sandbox' ? 'sandbox' : 'production';
  p.devices = [{ token, env: denv }, ...(p.devices || []).filter(d => d.token !== token)].slice(0, 5);
  await env.SCORES.put(playerKey(player), JSON.stringify(p), { expirationTtl: PLAYER_KEEP });
  return json({ ok: true });
}

async function reachable(env, b) {
  const ids = [...new Set((Array.isArray(b.players) ? b.players : []).map(p => String(p)).filter(validPlayer))].slice(0, 200);
  const found = await Promise.all(ids.map(async id => {
    const p = await env.SCORES.get(playerKey(id), 'json');
    return p && p.devices && p.devices.length ? id : null;
  }));
  return json({ players: found.filter(Boolean) });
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

async function sendPush(env, device, payload) {
  try {
    const host = device.env === 'sandbox' ? 'api.sandbox.push.apple.com' : 'api.push.apple.com';
    const res = await fetch(`https://${host}/3/device/${device.token}`, {
      method: 'POST',
      headers: {
        authorization: 'bearer ' + await apnsJWT(env),
        'apns-topic': TOPIC, 'apns-push-type': 'alert', 'apns-priority': '10',
        'content-type': 'application/json'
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
