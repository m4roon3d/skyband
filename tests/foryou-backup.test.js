'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { loadApp, plain } = require('./helpers/load');

const st = (id, o = {}) => ({ stationuuid: id, name: o.name || `Station ${id}`, url_resolved: `https://x.test/${id}.mp3`, tags: o.tags || '', language: o.lang || '', countrycode: o.cc || 'IN', country: o.country || 'India', clickcount: o.clicks ?? 100, votes: 0, lastcheckok: o.ok === false ? 0 : 1, codec: 'MP3', bitrate: 128 });

describe('For you', () => {
  it('ranks shared genres first, says why, and leaves out what you know', async () => {
    const app = await loadApp({ radio: () => [] });
    const { buildTaste, rankSuggestions, tasteQueries, tagsOf } = app.sb;
    assert.deepEqual(plain(tagsOf(st('a', { tags: 'Radio, FM, Hip-Hop, RnB, music, Lofi' }))), ['hip hop', 'r&b', 'lo-fi']);
    const liked = st('liked', { tags: 'jazz,smooth jazz', lang: 'english', cc: 'US', name: 'Smooth Jazz 24' });
    const p = buildTaste({ favorites: [liked], recent: [liked] });
    assert.deepEqual(plain(tasteQueries(p))[0], { tag: 'jazz', limit: '60' });
    const r = rankSuggestions(p, [
      st('pop', { tags: 'pop,top 40', lang: 'english', cc: 'US', clicks: 90000 }),
      st('jazz2', { tags: 'jazz', lang: 'french', cc: 'FR', clicks: 50 }),
      st('liked', { tags: 'jazz' }),
      st('dead', { tags: 'jazz', ok: false }),
      st('same', { tags: 'jazz', name: 'Smooth Jazz 24!' }),
      st('metal', { tags: 'metal', lang: 'german', cc: 'DE' })
    ]);
    assert.equal(r[0].st.stationuuid, 'jazz2');
    assert.equal(r[0].reason, 'Jazz, like Smooth Jazz 24');
    assert.deepEqual(plain(r.map((x) => x.st.stationuuid)).sort(), ['jazz2', 'pop']);
    app.close();
  });

  it('the For you tab searches for your taste and lists suggestions with reasons', async () => {
    const searched = [];
    const radio = (sp) => {
      if (sp.get('tag') || sp.get('language')) { searched.push(Object.fromEntries(sp)); return [st('n1', { tags: 'carnatic,classical', lang: 'tamil', name: 'Carnatic Live' }), st('n2', { tags: 'news', lang: 'hindi' })]; }
      return [];
    };
    const fav = st('fav', { tags: 'carnatic', lang: 'tamil', name: 'Radio Carnatica' });
    const app = await loadApp({ radio, storage: { atlasfm_favorites: JSON.stringify([fav]) } });
    app.click('[data-tab="foryou"]');
    await app.flush(10);
    assert.ok(searched.some((q) => q.tag === 'carnatic'));
    assert.deepEqual(plain(app.sb.state.suggestions.map((s) => s.stationuuid)), ['n1']);
    const html = app.sb.dom.stationList.textContent;
    assert.match(html, /Carnatic Live/);
    assert.match(html, /Carnatic, like Radio Carnatica/);
    assert.match(app.document.getElementById('foryou-sound').textContent, /carnatic/);
    app.close();
  });

  it('with nothing played, it asks you to listen first and searches nothing', async () => {
    let searches = 0;
    const app = await loadApp({ radio: (sp) => { if (sp.get('tag')) searches++; return []; } });
    await app.flush(5);
    searches = 0; // the Dial's own loading done
    app.click('[data-tab="foryou"]');
    await app.flush(5);
    assert.equal(searches, 0);
    assert.match(app.document.getElementById('foryou-empty').textContent, /Play or save a few stations/);
    app.close();
  });

  it('More like this uses just the station that is playing', async () => {
    const radio = (sp) => (sp.get('tag') === 'lo-fi' ? [st('m1', { tags: 'lofi', cc: 'DE' }), st('m2', { tags: 'metal' })] : [st('cur', { tags: 'lofi,chill' })]);
    const app = await loadApp({ radio });
    app.sb.playStation(app.sb.normalizeStation(st('cur', { tags: 'lofi,chill' })));
    await app.flush();
    app.click('#btn-more-like');
    await app.flush(10);
    assert.equal(app.sb.state.activeTab, 'foryou');
    assert.equal(app.sb.state.similarSeed.stationuuid, 'cur');
    assert.deepEqual(plain(app.sb.state.suggestions.map((s) => s.stationuuid)), ['m1']);
    assert.match(app.sb.dom.stationList.textContent, /More like/);
    app.close();
  });
});

describe('songs', () => {
  it('parses artist and title and builds listen links', async () => {
    const app = await loadApp({ radio: () => [] });
    assert.deepEqual(plain(app.sb.parseSong('Geese - Taxes')), { a: 'Geese', t: 'Taxes' });
    assert.deepEqual(plain(app.sb.parseSong('Taxes by Geese')), { t: 'Taxes', a: 'Geese' });
    const links = app.sb.songLinks({ a: 'Geese', t: 'Taxes' });
    assert.deepEqual(plain(links.map((l) => l.id)), ['spotify', 'ytmusic', 'apple', 'jiosaavn', 'youtube']);
    assert.equal(links[0].url, 'https://open.spotify.com/search/Geese%20Taxes');
    app.close();
  });

  it('logs each new song once, newest first, and shows links in the player panel', async () => {
    const soma = st('soma', { name: 'SomaFM Groove Salad' });
    soma.url_resolved = 'https://ice1.somafm.com/groovesalad-128-mp3';
    let track = 'Mindex - Jagga-jah';
    const app = await loadApp({ radio: () => [soma], nowPlaying: () => ({ channels: [{ id: 'groovesalad', lastPlaying: track }] }) });
    app.sb.playStation(app.sb.normalizeStation(soma));
    app.audioEvent('playing');
    await app.flush(10);
    assert.equal(app.sb.loadSongs()[0].t, 'Jagga-jah');
    assert.match(app.document.getElementById('song-now').textContent, /Mindex — Jagga-jah/);
    assert.ok(app.document.querySelector('#song-panel [data-song-link="spotify"]'));
    app.sb.logSong('Mindex - Jagga-jah');
    app.sb.logSong('Geese - Taxes');
    assert.deepEqual(plain(app.sb.loadSongs().map((s) => s.t)), ['Taxes', 'Jagga-jah']);
    app.close();
  });
});

describe('encrypted backup', () => {
  // The Android app's format, implemented independently with Node's crypto, to prove the two agree.
  const nodeDecrypt = (text, pass) => {
    const f = JSON.parse(text);
    const key = crypto.pbkdf2Sync(pass, Buffer.from(f.salt, 'base64'), f.iter, 32, 'sha256');
    const ct = Buffer.from(f.ct, 'base64');
    const d = crypto.createDecipheriv('aes-256-gcm', key, Buffer.from(f.nonce, 'base64'));
    d.setAAD(Buffer.from('skyband-backup-v1'));
    d.setAuthTag(ct.subarray(ct.length - 16));
    return JSON.parse(Buffer.concat([d.update(ct.subarray(0, ct.length - 16)), d.final()]).toString('utf8'));
  };
  const nodeEncrypt = (payload, pass, iter = 2000) => {
    const salt = crypto.randomBytes(16), nonce = crypto.randomBytes(12);
    const key = crypto.pbkdf2Sync(pass, salt, iter, 32, 'sha256');
    const c = crypto.createCipheriv('aes-256-gcm', key, nonce);
    c.setAAD(Buffer.from('skyband-backup-v1'));
    const ct = Buffer.concat([c.update(JSON.stringify(payload), 'utf8'), c.final(), c.getAuthTag()]);
    return JSON.stringify({ skyband: 'encrypted-backup', v: 1, kdf: 'PBKDF2-HMAC-SHA256', iter, salt: salt.toString('base64'), cipher: 'AES-256-GCM', nonce: nonce.toString('base64'), ct: ct.toString('base64') });
  };

  it('a web backup decrypts with the Android algorithm and holds Android-shaped data', async () => {
    const fav = st('fav', { tags: 'jazz', name: 'Jazz FM' });
    const app = await loadApp({ radio: () => [], storage: { atlasfm_favorites: JSON.stringify([fav]), atlasfm_passport: JSON.stringify([{ country: 'India', countryCode: 'IN', lat: 12, lng: 77, city: 'Bengaluru' }]) } });
    const text = await app.sb.encryptBackup(app.sb.buildBackup(), 'correct horse', 2000);
    assert.doesNotMatch(text, /Jazz FM/);
    const payload = nodeDecrypt(text, 'correct horse');
    assert.equal(payload.format, 'skyband-backup');
    const favs = JSON.parse(payload.prefs.skyband_favorites.v);
    assert.equal(favs[0].stationuuid, 'fav');
    assert.equal(favs[0].url_resolved, 'https://x.test/fav.mp3');
    assert.equal(JSON.parse(payload.prefs.skyband_passport.v)[0].countryCode, 'IN');
    await assert.rejects(app.sb.decryptBackup(text, 'wrong pass'), /Wrong passphrase/);
    await assert.rejects(app.sb.encryptBackup({}, 'short'), /at least 8/);
    app.close();
  });

  it('an Android backup restores here: stations and stamps merged, nothing lost', async () => {
    const mine = st('mine', { name: 'Mine FM' });
    const app = await loadApp({ radio: () => [], storage: { atlasfm_favorites: JSON.stringify([mine]) } });
    const android = {
      format: 'skyband-backup', version: 1, app: 'android', created: '2026-12-05T10:00:00Z',
      prefs: {
        skyband_favorites: { t: 's', v: JSON.stringify([st('a1', { name: 'Phone FM' }), mine]) },
        skyband_passport: { t: 's', v: JSON.stringify([{ country: 'Japan', countryCode: 'JP' }]) },
        skyband_stats: { t: 's', v: JSON.stringify({ total: 3600, days: {}, stations: {}, countries: {} }) },
        skyband_songs: { t: 's', v: JSON.stringify([{ t: 'Taxes', a: 'Geese', l: {}, src: 'identified' }]) },
        skyband_theme: { t: 's', v: 'aurora' },
        skyband_widget_opacity: { t: 'i', v: 40 }
      }
    };
    const text = nodeEncrypt(android, 'phone passphrase');
    const payload = await app.sb.decryptBackup(text, 'phone passphrase');
    assert.deepEqual(plain(app.sb.previewBackup(payload)).saved, 2);
    const r = app.sb.restoreBackup(payload);
    assert.equal(r.savedAdded, 1);
    assert.equal(r.stampsAdded, 1);
    assert.deepEqual(plain(app.sb.state.favorites.map((s) => s.name)), ['Mine FM', 'Phone FM']);
    assert.equal(app.sb.state.passportCountries.at(-1).country, 'Japan');
    assert.equal(app.sb.loadStats().total, 3600);
    assert.equal(app.sb.loadSongs()[0].t, 'Taxes');
    assert.equal(app.sb.restoreBackup(payload).savedAdded, 0, 'restoring twice adds nothing');
    app.close();
  });

  it('the dialog walks through restore from a file', async () => {
    const app = await loadApp({ radio: () => [] });
    app.sb.openBackupDialog();
    assert.equal(app.document.getElementById('backup-dialog').classList.contains('hidden'), false);
    app.document.getElementById('backup-pass').value = 'phone passphrase';
    const file = new app.window.File([nodeEncrypt({ format: 'skyband-backup', version: 1, prefs: { skyband_favorites: { t: 's', v: JSON.stringify([st('z', { name: 'Zed FM' })]) } } }, 'phone passphrase')], 'b.skyband');
    await app.sb.backupOpenFile(file);
    assert.equal(app.document.getElementById('backup-msg').textContent, '');
    assert.match(app.document.getElementById('backup-restore-text').textContent, /1 saved stations/);
    app.sb.backupConfirmRestore();
    assert.ok(app.sb.state.favorites.some((s) => s.name === 'Zed FM'));
    assert.match(app.document.getElementById('backup-msg').textContent, /Restored: 1 new saved stations/);
    app.close();
  });
});
