'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const EXT = path.resolve(__dirname, '..', 'extension');
const load = (rel) => import(pathToFileURL(path.join(EXT, rel)).href);

function fakeChrome() {
  const store = { session: {}, local: {} };
  const area = (k) => ({
    get: async (keys) => {
      const ks = typeof keys === 'string' ? [keys] : Array.isArray(keys) ? keys : Object.keys(store[k]);
      return Object.fromEntries(ks.filter((x) => x in store[k]).map((x) => [x, JSON.parse(JSON.stringify(store[k][x]))]));
    },
    set: async (obj) => { Object.assign(store[k], JSON.parse(JSON.stringify(obj))); }
  });
  const sent = [];
  let offscreen = 0;
  return {
    store, sent, get offscreenCount() { return offscreen; },
    storage: { session: area('session'), local: area('local') },
    action: { setBadgeText() {}, setBadgeBackgroundColor() {}, setTitle() {} },
    runtime: {
      sendMessage: async (m) => { sent.push(m); },
      getContexts: async () => (offscreen ? [{}] : [])
    },
    offscreen: { createDocument: async (o) => { assert.equal(o.reasons[0], 'AUDIO_PLAYBACK'); offscreen++; } }
  };
}

function fakeTimers() {
  const t = new Map(); let id = 0;
  return {
    setTimer: (fn, ms) => { t.set(++id, { fn, ms }); return id; },
    clearTimer: (i) => t.delete(i),
    fireAll: () => { const all = [...t.values()]; t.clear(); all.forEach((x) => x.fn()); },
    count: () => t.size
  };
}

const st = (id, extra = {}) => ({ id, name: `Station ${id}`, url: `https://s.example.com/${id}.mp3`, codec: 'MP3', bitrate: 128, ...extra });
const settle = () => new Promise((r) => setImmediate(r));

describe('extension manifest', () => {
  const m = JSON.parse(fs.readFileSync(path.join(EXT, 'manifest.json'), 'utf8'));
  it('is MV3 with lowercase skyband, a popup and a module service worker', () => {
    assert.equal(m.manifest_version, 3);
    assert.equal(m.name, 'skyband');
    assert.equal(m.action.default_popup, 'popup.html');
    assert.deepEqual(m.background, { service_worker: 'background.js', type: 'module' });
  });
  it('asks for the minimum permissions and no host access', () => {
    assert.deepEqual([...m.permissions].sort(), ['offscreen', 'storage']);
    assert.equal(m.host_permissions, undefined);
  });
  it('every referenced file exists', () => {
    const files = [m.action.default_popup, m.background.service_worker, 'offscreen.html', 'offscreen.js', 'popup.js', 'popup.css',
      'vendor/hls.light.min.js', ...Object.values(m.icons), ...Object.values(m.action.default_icon)];
    for (const f of files) assert.ok(fs.existsSync(path.join(EXT, f)), f);
  });
  it('popup and offscreen pages use no inline scripts (MV3 CSP)', () => {
    for (const f of ['popup.html', 'offscreen.html']) {
      const html = fs.readFileSync(path.join(EXT, f), 'utf8');
      for (const m2 of html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g)) {
        assert.match(m2[1], /\bsrc=/, `${f}: inline script`);
        assert.equal(m2[2].trim(), '', `${f}: inline script body`);
      }
      assert.doesNotMatch(html, /\son[a-z]+=/i, `${f}: inline handler`);
    }
  });
  it('the popup offers the full app', () => {
    const html = fs.readFileSync(path.join(EXT, 'popup.html'), 'utf8');
    assert.match(html, /id="open-full"[^>]*>Open full skyband/);
  });
});

describe('extension radio helpers', () => {
  it('normalizeStation keeps HTTPS only and flags HLS', async () => {
    const { normalizeStation } = await load('lib/radio.js');
    assert.equal(normalizeStation({ url_resolved: 'http://x/1' }), null);
    const s = normalizeStation({ stationuuid: 'u', name: ' A ', url_resolved: 'https://x/live.m3u8', codec: 'aac' });
    assert.equal(s.name, 'A'); assert.equal(s.isHls, true); assert.equal(s.codec, 'HLS');
  });

  it('AIR matcher and search shortcut match the web app', async () => {
    const { isAirStation, isAirShortcut } = await load('lib/radio.js');
    assert.equal(isAirStation({ name: 'Akashvani Mysuru', countrycode: 'IN' }), true);
    assert.equal(isAirStation({ name: 'Radio Fairplay', countrycode: 'IN' }), false);
    assert.equal(isAirStation({ name: 'All India Radio', countrycode: 'US' }), false);
    assert.equal(isAirShortcut(' AIR '), true);
    assert.equal(isAirShortcut('airport'), false);
  });

  it('searchStations fails over to the next mirror and sends HTTPS + hidebroken', async () => {
    const { searchStations } = await load('lib/radio.js');
    const urls = [];
    const fetchImpl = async (u) => {
      urls.push(u);
      if (urls.length === 1) throw new Error('down');
      return { ok: true, json: async () => [{ name: 'x' }] };
    };
    const out = await searchStations({ name: 'jazz' }, { fetchImpl });
    assert.equal(out.length, 1);
    assert.equal(urls.length, 2);
    assert.match(urls[1], /^https:\/\/nl1\.api\.radio-browser\.info\/json\/stations\/search\?/);
    const q = new URL(urls[1]).searchParams;
    assert.equal(q.get('is_https'), 'true'); assert.equal(q.get('hidebroken'), 'true'); assert.equal(q.get('name'), 'jazz');
  });

  it('fetchAir filters, dedupes and tolerates partial failures', async () => {
    const { fetchAir, AIR_QUERIES } = await load('lib/radio.js');
    let n = 0;
    const fetchImpl = async (u) => {
      n++;
      if (new URL(u).searchParams.get('name') === 'Akashvani') throw new Error('flaky');
      return { ok: true, json: async () => [
        { stationuuid: '1', name: 'Vividh Bharati', countrycode: 'IN', url_resolved: 'https://a/vb.m3u8' },
        { stationuuid: '2', name: 'Radio Mirchi', countrycode: 'IN', url_resolved: 'https://a/m.mp3' }
      ] };
    };
    const out = await fetchAir({ fetchImpl, timeoutMs: 50 });
    assert.deepEqual(out.map((s) => s.name), ['Vividh Bharati']);
    assert.ok(n >= AIR_QUERIES.length);
  });

  it('share link opens the station in the web app', async () => {
    const { shareUrl, WEB_APP_URL } = await load('lib/radio.js');
    assert.equal(shareUrl(null), WEB_APP_URL);
    const u = new URL(shareUrl(st('abc')));
    assert.equal(u.origin + u.pathname, 'https://m4roon3d.github.io/skyband/');
    assert.equal(new URLSearchParams(u.hash.slice(1)).get('u'), 'abc');
  });
});

describe('extension playback controller', () => {
  it('plays a list through the offscreen document and records the log', async () => {
    const { createController } = await load('lib/controller.js');
    const chrome = fakeChrome(); const t = fakeTimers();
    const c = createController({ chrome, ...t });
    const s = await c.handle({ type: 'play-list', list: [st('a'), st('b')], index: 1 });
    assert.equal(s.current.id, 'b'); assert.equal(s.status, 'loading');
    assert.equal(chrome.offscreenCount, 1);
    assert.deepEqual(chrome.sent.find((m) => m.target === 'offscreen'), { target: 'offscreen', type: 'play', url: 'https://s.example.com/b.mp3', isHls: false, volume: 0.9 });
    await settle();
    assert.equal(chrome.store.local.recent[0].id, 'b');
    assert.equal(chrome.store.local.lastStation.id, 'b');
    await c.handle({ type: 'audio-event', event: 'playing' });
    assert.equal(c.state.status, 'playing');
    assert.equal(t.count(), 0);
  });

  it('reuses one offscreen document', async () => {
    const { createController } = await load('lib/controller.js');
    const chrome = fakeChrome(); const c = createController({ chrome, ...fakeTimers() });
    await c.handle({ type: 'play-list', list: [st('a'), st('b')], index: 0 });
    await c.handle({ type: 'next' });
    assert.equal(chrome.offscreenCount, 1);
    assert.equal(c.state.current.id, 'b');
  });

  it('auto-skips a stream that stays silent for 12 s, and one that errors', async () => {
    const { createController, STALL_MS } = await load('lib/controller.js');
    assert.equal(STALL_MS, 12000);
    const chrome = fakeChrome(); const t = fakeTimers();
    const c = createController({ chrome, ...t });
    await c.handle({ type: 'play-list', list: [st('a'), st('b'), st('c')], index: 0 });
    t.fireAll(); await settle();
    assert.equal(c.state.current.id, 'b');
    assert.deepEqual(c.state.failed, ['a']);
    await c.handle({ type: 'audio-event', event: 'error' }); await settle();
    assert.equal(c.state.current.id, 'c');
    assert.deepEqual(c.state.failed, ['a', 'b']);
  });

  it('stops (no skip) at the end of the list or with auto-skip off', async () => {
    const { createController } = await load('lib/controller.js');
    const chrome = fakeChrome(); const c = createController({ chrome, ...fakeTimers() });
    await c.handle({ type: 'set-auto-skip', value: false });
    await c.handle({ type: 'play-list', list: [st('a'), st('b')], index: 0 });
    await c.handle({ type: 'audio-event', event: 'error' }); await settle();
    assert.equal(c.state.current.id, 'a'); assert.equal(c.state.status, 'error');
    assert.equal(chrome.store.local.autoSkip, false);
  });

  it('toggle pauses and resumes; prev/next stay in bounds', async () => {
    const { createController } = await load('lib/controller.js');
    const chrome = fakeChrome(); const c = createController({ chrome, ...fakeTimers() });
    await c.handle({ type: 'play-list', list: [st('a'), st('b')], index: 0 });
    await c.handle({ type: 'audio-event', event: 'playing' });
    await c.handle({ type: 'toggle' });
    assert.equal(c.state.status, 'paused');
    assert.ok(chrome.sent.some((m) => m.target === 'offscreen' && m.type === 'pause'));
    await c.handle({ type: 'toggle' });
    assert.equal(c.state.status, 'loading');
    await c.handle({ type: 'prev' });
    assert.equal(c.state.current.id, 'a');
    await c.handle({ type: 'next' }); await c.handle({ type: 'next' });
    assert.equal(c.state.current.id, 'b');
  });

  it('rejects non-HTTPS entries and survives a service-worker restart', async () => {
    const { createController } = await load('lib/controller.js');
    const chrome = fakeChrome();
    const c1 = createController({ chrome, ...fakeTimers() });
    await c1.handle({ type: 'play-list', list: [{ id: 'x', name: 'X', url: 'http://plain/x' }, st('a')], index: 0 });
    assert.equal(c1.state.current.id, 'a');
    const c2 = createController({ chrome, ...fakeTimers() });
    const s = await c2.handle({ type: 'get-state' });
    assert.equal(s.current.id, 'a');
  });

  it('ignores unknown messages', async () => {
    const { createController } = await load('lib/controller.js');
    const c = createController({ chrome: fakeChrome(), ...fakeTimers() });
    assert.equal(await c.handle({ type: 'nope' }), undefined);
  });
});
