'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { loadApp } = require('./helpers/load');

const hit = (artist, track, id) => ({ artistName: artist, trackName: track, artworkUrl100: `https://is1-ssl.mzstatic.com/image/thumb/${id}/source/100x100bb.jpg` });
const soma = { stationuuid: 'soma', name: 'SomaFM Groove Salad', url_resolved: 'https://ice1.somafm.com/groovesalad-128-mp3', country: 'United States', countrycode: 'US', codec: 'MP3', bitrate: 128, lastcheckok: 1 };

describe('album covers', () => {
  it('only a real artist + title match counts', async () => {
    const app = await loadApp({ radio: () => [] });
    const s = app.sb.parseSong('Daft Punk - Get Lucky');
    assert.equal(app.sb.coverMatches(s, 'Daft Punk, Pharrell Williams', 'Get Lucky (feat. Pharrell Williams)'), true);
    assert.equal(app.sb.coverMatches(s, 'Daft Punk', 'Get Lucky - Radio Edit'), true);
    assert.equal(app.sb.coverMatches(s, 'Karaoke All Stars', 'Get Lucky'), false);
    assert.equal(app.sb.coverMatches(s, 'Daft Punk', 'One More Time'), false);
    assert.equal(app.sb.coverMatches(app.sb.parseSong('Get Lucky'), 'Daft Punk', 'Get Lucky'), false);
    app.close();
  });

  it('shows the cover in the player, the song panel and the lock screen once the song is known', async () => {
    let track = 'Mindex - Jagga-jah';
    const asked = [];
    const app = await loadApp({
      radio: () => [soma],
      mediaSession: true,
      nowPlaying: () => ({ channels: [{ id: 'groovesalad', lastPlaying: track }] }),
      itunes: (sp) => { asked.push(sp.get('term')); return { results: sp.get('term').startsWith('Mindex') ? [hit('Someone Else', 'Jagga-jah', 'x'), hit('Mindex', 'Jagga-jah', 'mx')] : [] }; }
    });
    app.sb.playStation(app.sb.normalizeStation(soma));
    app.audioEvent('playing');
    await app.flush(20);
    const want = 'https://is1-ssl.mzstatic.com/image/thumb/mx/source/600x600bb.jpg';
    assert.equal(app.sb.currentCover(), want);
    const img = app.document.getElementById('player-art');
    assert.equal(img.getAttribute('src'), want);
    assert.equal(img.classList.contains('hidden'), false);
    assert.equal(app.document.getElementById('player-led').classList.contains('hidden'), true);
    assert.equal(app.document.getElementById('song-cover').getAttribute('src'), want);
    assert.equal(app.window.navigator.mediaSession.metadata.artwork[0].src, want);
    assert.deepEqual([...asked], ['Mindex Jagga-jah']);
    app.close();
  });

  it('no match means no cover, and the light comes back', async () => {
    const app = await loadApp({ radio: () => [soma], nowPlaying: () => ({ channels: [{ id: 'groovesalad', lastPlaying: 'Unknown Artist - Lost Track' }] }), itunes: () => ({ results: [hit('Other', 'Other', 'o')] }) });
    app.sb.playStation(app.sb.normalizeStation(soma));
    app.audioEvent('playing');
    await app.flush(20);
    assert.equal(app.sb.currentCover(), null);
    assert.equal(app.document.getElementById('player-art').classList.contains('hidden'), true);
    assert.equal(app.document.getElementById('player-led').classList.contains('hidden'), false);
    app.close();
  });
});
