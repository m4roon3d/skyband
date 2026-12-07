'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const { loadApp, plain } = require('./helpers/load');
const { rawStation } = require('./helpers/fixtures');

const AIR = [
  rawStation({ stationuuid: 'air-1', name: 'All India Radio - Bengaluru', url_resolved: 'https://air.example.in/blr.m3u8' }),
  rawStation({ stationuuid: 'air-2', name: 'Vividh Bharati', url_resolved: 'https://air.example.in/vb.m3u8', state: 'Maharashtra' }),
  rawStation({ stationuuid: 'air-3', name: 'AIR FM Gold', url_resolved: 'https://air.example.in/gold.m3u8', state: 'Delhi' }),
  rawStation({ stationuuid: 'air-4', name: 'Akashvani Chennai', url_resolved: 'https://air.example.in/chn.m3u8', state: 'Tamil Nadu' })
];
const NOT_AIR = [
  rawStation({ stationuuid: 'x-1', name: 'Radio Fairplay', url_resolved: 'https://x.example.in/1.mp3' }),
  rawStation({ stationuuid: 'x-2', name: 'Radio Mirchi 98.3', url_resolved: 'https://x.example.in/2.mp3' }),
  rawStation({ stationuuid: 'x-3', name: 'All India Radio Fan Stream', countrycode: 'US', country: 'United States', url_resolved: 'https://x.example.com/3.mp3' })
];

// Every Radio Browser search returns the same mix, so dedupe and filtering are both exercised.
const radio = (sp) => (sp.get('countrycode') === 'IN' && sp.get('name') ? [...AIR, ...NOT_AIR, AIR[0]] : []);

describe('AIR (All India Radio) section', () => {
  it('sits in the nav between Featured and Saved', async () => {
    const app = await loadApp({ radio });
    const tabs = [...app.document.querySelectorAll('.nav-tab')].map((b) => b.dataset.tab);
    assert.deepEqual(tabs, ['explore', 'featured', 'air', 'foryou', 'favorites', 'recent']);
    app.close();
  });

  it('matches only Indian AIR / Akashvani / Prasar Bharati stations', async () => {
    const app = await loadApp({ radio: () => [] });
    for (const s of AIR) assert.equal(app.sb.isAirStation(s), true, s.name);
    for (const s of NOT_AIR) assert.equal(app.sb.isAirStation(s), false, s.name);
    assert.equal(app.sb.isAirStation(rawStation({ name: 'Rainbow', homepage: 'https://newsonair.gov.in/' })), true);
    app.close();
  });

  it('loads live AIR stations over HTTPS, deduped, and lists them', async () => {
    const seen = [];
    const app = await loadApp({ radio: (sp) => { seen.push(Object.fromEntries(sp)); return radio(sp); } });
    app.click('[data-tab="air"]');
    assert.match(app.document.getElementById('station-list').textContent, /Tuning All India Radio/);
    await app.flush(10);
    assert.equal(app.sb.state.airStatus, 'ready');
    const names = plain(app.sb.getVisibleStations().map((s) => s.name)).sort();
    assert.deepEqual(names, AIR.map((s) => s.name).sort());
    assert.equal(app.document.querySelectorAll('#station-list article').length, AIR.length);
    const airQueries = seen.filter((q) => q.countrycode === 'IN' && q.name);
    assert.ok(airQueries.length >= app.sb.AIR_QUERIES.length);
    for (const q of airQueries) { assert.equal(q.is_https, 'true'); assert.equal(q.hidebroken, 'true'); }
    assert.deepEqual(app.errors, []);
    app.close();
  });

  it('fetches once per session, not on every visit', async () => {
    let n = 0;
    const app = await loadApp({ radio: (sp) => { if (sp.get('name')) n++; return radio(sp); } });
    app.click('[data-tab="air"]'); await app.flush(10);
    const first = n;
    app.click('[data-tab="explore"]'); app.click('[data-tab="air"]'); await app.flush(10);
    assert.equal(n, first);
    app.close();
  });

  it('shows a retry when Radio Browser is down, and recovers', async () => {
    let down = true;
    const app = await loadApp({ radio: (sp) => { if (down && sp.get('name')) throw new Error('offline'); return radio(sp); } });
    app.click('[data-tab="air"]'); await app.flush(10);
    assert.equal(app.sb.state.airStatus, 'error');
    assert.match(app.document.getElementById('station-list').textContent, /Couldn’t reach All India Radio/);
    down = false;
    app.click('#btn-retry-air'); await app.flush(10);
    assert.equal(app.sb.state.airStatus, 'ready');
    assert.equal(app.document.querySelectorAll('#station-list article').length, AIR.length);
    app.close();
  });

  it('tapping an AIR card plays it; next stays inside AIR', async () => {
    const app = await loadApp({ radio });
    app.click('[data-tab="air"]'); await app.flush(10);
    const first = app.sb.getVisibleStations()[0];
    app.click('#station-list article');
    assert.equal(app.sb.state.currentStation.stationuuid, first.stationuuid);
    app.click('#btn-next');
    assert.ok(AIR.some((s) => s.stationuuid === app.sb.state.currentStation.stationuuid));
    assert.notEqual(app.sb.state.currentStation.stationuuid, first.stationuuid);
    app.close();
  });

  it('typing "AIR" or "akashvani" in search opens the section', async () => {
    for (const q of ['AIR', 'akashvani', 'All India Radio']) {
      const app = await loadApp({ radio });
      await app.sb.runSmartOmnibox(q); await app.flush(10);
      assert.equal(app.sb.state.activeTab, 'air', q);
      assert.equal(app.document.querySelectorAll('#station-list article').length, AIR.length, q);
      app.close();
    }
  });
});
