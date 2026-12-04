'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const ROOT = path.resolve(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(ROOT, p), 'utf8');

function webFeatured() {
  const html = read('index.html');
  const blk = html.slice(html.indexOf('const FEATURED_STATIONS = ['), html.indexOf('].map(', html.indexOf('const FEATURED_STATIONS = [')));
  return [...blk.matchAll(/^\s*\['([^']+)', '((?:[^'\\]|\\.)*)', '([^']+)'/gm)].map((m) => ({ id: m[1], name: m[2], url: m[3] }));
}

describe('Featured catalogue stays in sync across web, Android app and extension', () => {
  const web = webFeatured();

  it('web catalogue parsed', () => assert.ok(web.length >= 20));

  it('Android app (mobile/lib/data/catalogue.dart) has every web station, and no others', () => {
    const dart = read('mobile/lib/data/catalogue.dart');
    const ids = [...dart.matchAll(/id: 'featured-([^']+)'/g)].map((m) => m[1]);
    assert.deepEqual(ids, web.map((s) => s.id));
    for (const s of web) assert.ok(dart.includes(`url: "${s.url}"`), s.url);
  });

  it('extension (extension/lib/catalogue.js) has every web station, and no others', async () => {
    const { FEATURED_STATIONS } = await import(pathToFileURL(path.join(ROOT, 'extension/lib/catalogue.js')).href);
    assert.deepEqual(FEATURED_STATIONS.map((s) => s.stationuuid), web.map((s) => `featured-${s.id}`));
    assert.deepEqual(FEATURED_STATIONS.map((s) => s.url_resolved), web.map((s) => s.url));
  });
});
