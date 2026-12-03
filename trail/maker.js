/* Makes a Trail puzzle off the main thread, so the next Hard (10x10) is ready before it's asked for. */
importScripts('engine.js');
onmessage = e => { try { postMessage({ mode: e.data, puzzle: TrailEngine.generate(e.data) }); } catch (err) {} };
