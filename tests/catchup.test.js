'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { loadApp, plain } = require('./helpers/load');
const { many } = require('./helpers/fixtures');

const soma = { stationuuid: 'soma-groove', name: 'SomaFM — Groove Salad', url_resolved: 'https://ice1.somafm.com/groovesalad-128-mp3', country: 'United States', countrycode: 'US', codec: 'MP3', bitrate: 128, lastcheckok: 1 };

describe('themes', () => {
  it('offers the six Android looks; Midnight changes nothing, others repaint and are remembered', async () => {
    const app = await loadApp();
    assert.deepEqual(Object.keys(app.sb.THEMES), ['midnight', 'daylight', 'onyx', 'mist', 'dial', 'graphite']);
    const root = app.document.documentElement;
    assert.equal(root.hasAttribute('data-theme'), false);
    assert.equal(app.document.querySelectorAll('#theme-switcher [data-theme-id]').length, 6);
    app.click('[data-theme-id="daylight"]');
    assert.equal(root.getAttribute('data-theme'), 'daylight');
    assert.equal(root.style.getPropertyValue('--t-bg'), '#f4f1ea');
    assert.equal(app.sb.accentColor(), '#b84508');
    assert.equal(app.document.getElementById('active-theme-name').textContent, 'Daylight');
    assert.equal(app.window.localStorage.getItem('skyband_theme'), '"daylight"');
    assert.equal(app.document.querySelector('meta[name="theme-color"]').getAttribute('content'), '#f4f1ea');
    app.sb.applyTheme('nope');
    assert.equal(root.hasAttribute('data-theme'), false, 'unknown ids fall back to Midnight');
    app.close();
  });

  it('starts in the saved theme and carries it in backups', async () => {
    const app = await loadApp({ storage: { skyband_theme: '"onyx"' } });
    assert.equal(app.document.documentElement.getAttribute('data-theme'), 'onyx');
    const b = app.sb.buildBackup();
    assert.equal(b.prefs.skyband_theme.v, 'onyx');
    app.close();
  });
});

describe('sleep timer', () => {
  it('fades the volume over the last 30 s, pauses, then restores the volume', async () => {
    const app = await loadApp({ radio: () => many(2) });
    app.sb.playStation(app.sb.getVisibleStations()[0]); app.audioEvent('playing');
    app.audio.volume = 0.8;
    app.sb.setSleepTimer(15);
    assert.match(app.document.getElementById('pill-sleep').textContent, /15m/);
    app.clock.tick((15 * 60 - 31) * 1000);
    assert.equal(app.audio.volume, 0.8);
    app.clock.tick(16 * 1000);
    assert.ok(app.audio.volume < 0.8 && app.audio.volume > 0, `fading: ${app.audio.volume}`);
    assert.equal(app.calls.audio.pause, 0);
    app.clock.tick(16 * 1000);
    assert.equal(app.calls.audio.pause, 1);
    assert.equal(app.audio.volume, 0.8);
    assert.equal(app.document.getElementById('pill-sleep').classList.contains('hidden'), true);
    app.close();
  });

  it('"After this song" needs a song name, then fades when the song changes', async () => {
    let track = 'Mindex - Jagga-jah';
    const app = await loadApp({ nowPlaying: () => ({ channels: [{ id: 'groovesalad', lastPlaying: track }] }) });
    app.sb.setSleepTimer('song');
    assert.equal(app.sb.state.sleepAfterSong, false);
    app.sb.playStation(soma); app.audioEvent('playing'); await app.flush();
    app.sb.setSleepTimer('song');
    assert.equal(app.sb.state.sleepAfterSong, true);
    assert.match(app.document.getElementById('pill-sleep').textContent, /song/);
    track = 'Bonobo - Kerala';
    app.clock.tick(30 * 1000); await app.flush();
    assert.equal(app.sb.state.sleepAfterSong, false);
    app.clock.tick(9 * 1000);
    assert.equal(app.calls.audio.pause, 1);
    app.close();
  });
});

describe('add a station', () => {
  it('cleans pasted links and reads playlists', async () => {
    const app = await loadApp();
    assert.equal(app.sb.normaliseStreamLink('listen: https://radio.example/live.mp3 now'), 'https://radio.example/live.mp3');
    assert.equal(app.sb.normaliseStreamLink('radio.example/stream'), 'https://radio.example/stream');
    assert.equal(app.sb.normaliseStreamLink(''), null);
    assert.equal(app.sb.streamFromPlaylist('[playlist]\nFile1=https://a.example/s\n'), 'https://a.example/s');
    assert.equal(app.sb.streamFromPlaylist('#EXTM3U\n#EXTINF:-1,X\nhttps://b.example/s\n'), 'https://b.example/s');
    await assert.rejects(app.sb.checkStreamLink('http://plain.example/s'), /http:\/\/ stream/);
    app.close();
  });

  it('saves the stream pinned to the map place, lists it with an Add button, and plays it', async () => {
    const app = await loadApp();
    const st = app.sb.addCustomStation({ url: 'https://pv.example/live', codec: 'MP3' }, { name: 'Persian Vibe', genre: 'Persian' });
    assert.match(st.stationuuid, /^custom-/);
    assert.equal(st.name, 'Persian Vibe');
    assert.equal(st.tags, 'persian');
    assert.equal(st.hasExactGeo, true);
    assert.equal(app.sb.state.favorites[0].stationuuid, st.stationuuid);
    app.sb.addCustomStation({ url: 'https://pv.example/live' }, { name: 'PV' });
    assert.equal(app.sb.state.favorites.filter((f) => f.stationuuid.startsWith('custom-')).length, 1);
    app.click('[data-tab="favorites"]');
    assert.ok(app.document.getElementById('btn-add-station'));
    app.click('#btn-add-station');
    assert.equal(app.document.getElementById('add-station-dialog').classList.contains('hidden'), false);
    app.close();
  });
});

describe('describe a vibe', () => {
  it('without a key: known words become tags, languages and countries', async () => {
    const app = await loadApp();
    const p = plain(app.sb.guessVibe('Calm Tamil retro from the 80s'));
    assert.deepEqual(p.tags, ['80s', 'chillout', 'ambient', 'retro', 'oldies']);
    assert.deepEqual(p.languages, ['tamil']);
    assert.deepEqual(p.countries, ['IN']);
    const q = plain(app.sb.vibeQueries({ tags: ['jazz'], languages: [], countries: ['FR'], label: '' }));
    assert.deepEqual(q, [{ tag: 'jazz', countrycode: 'FR', limit: '60' }, { countrycode: 'FR', limit: '100' }]);
    app.close();
  });

  it('with a Gemini key: asks the model, searches the plan, lists and plays the result', async () => {
    const seen = [];
    let asked = null;
    const vibe = many(3, (i) => ({ name: `Vibe ${i}`, tags: 'persian,pop' }));
    const radio = (sp) => { seen.push(Object.fromEntries(sp)); return vibe; };
    const app = await loadApp({
      radio,
      storage: { skyband_gemini_key: '"k-123"' },
      extraFetch: (u, init) => {
        if (!u.startsWith('https://generativelanguage.googleapis.com/')) return null;
        asked = { key: init.headers['x-goog-api-key'], body: JSON.parse(init.body) };
        return { ok: true, status: 200, json: async () => ({ candidates: [{ content: { parts: [{ text: '```json\n{"tags":["pop"],"languages":["persian"],"countries":["IR"],"label":"Persian pop"}\n```' }] } }] }) };
      }
    });
    await app.sb.askVibe('something like Persian Vibe radio');
    assert.equal(asked.key, 'k-123');
    assert.match(asked.body.contents[0].parts[0].text, /Persian Vibe/);
    assert.ok(seen.some((q) => q.tag === 'pop' && q.language === 'persian'));
    assert.equal(app.sb.state.stations.length, 3);
    assert.match(app.toast().text, /Persian pop · 3 stations \(AI\)/);
    assert.equal(app.calls.audio.play.length, 1);
    app.close();
  });

  it('a failing key falls back to known words', async () => {
    const app = await loadApp({ radio: () => many(2), storage: { skyband_gemini_key: '"bad"' }, extraFetch: (u) => (u.includes('generativelanguage') ? { ok: false, status: 403, json: async () => ({}) } : null) });
    const r = await app.sb.planVibe('chill jazz');
    assert.equal(r.ai, false);
    assert.deepEqual(plain(r.plan.tags), ['chillout', 'jazz']);
    app.close();
  });
});

describe('cast and swipe', () => {
  it('the Cast button only shows where the browser can cast', async () => {
    const app = await loadApp();
    assert.equal(app.sb.castSupported(), false);
    assert.equal(app.document.getElementById('btn-cast').classList.contains('hidden'), true);
    app.close();
  });

  it('swiping the player left plays the next station', async () => {
    const app = await loadApp({ radio: () => many(3) });
    const list = app.sb.getVisibleStations();
    app.sb.playStation(list[0]); app.audioEvent('playing');
    const pill = app.document.getElementById('player-pill');
    const touch = (type, x) => { const e = new app.window.Event(type, { bubbles: true }); e.touches = [{ clientX: x, clientY: 10 }]; e.changedTouches = e.touches; pill.dispatchEvent(e); };
    touch('touchstart', 300); touch('touchend', 150);
    assert.equal(app.sb.state.currentStation.stationuuid, list[1].stationuuid);
    app.close();
  });
});

describe('listen together links', () => {
  it('share links carry the stream, so stations you added work for friends', async () => {
    const app = await loadApp();
    const st = app.sb.addCustomStation({ url: 'https://pv.example/live' }, { name: 'Persian Vibe' });
    app.sb.playStation(st);
    const u = new URL(app.sb.buildShareUrl());
    const p = new URLSearchParams(u.hash.slice(1));
    assert.equal(p.get('s'), 'https://pv.example/live');
    app.close();
  });

  it('a shared custom station opens from its stream; on Android it offers the app', async () => {
    const app = await loadApp({ userAgent: 'Mozilla/5.0 (Linux; Android 15) Chrome/131', url: 'https://m4roon3d.github.io/skyband/#u=custom-abc&n=Persian%20Vibe&s=https%3A%2F%2Fpv.example%2Flive&la=12.972&lo=77.594&c=Bengaluru&cc=IN' });
    await app.flush(10);
    assert.equal(app.sb.state.currentStation.name, 'Persian Vibe');
    assert.equal(app.sb.state.currentStation.url_resolved, 'https://pv.example/live');
    assert.equal(app.toast().text, 'Shared: Persian Vibe');
    assert.equal(app.document.getElementById('toast-action').textContent, 'Open in app');
    app.close();
  });
});
