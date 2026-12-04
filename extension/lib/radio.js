// Pure station helpers shared by the popup and the background worker (no chrome.* here, so they unit-test in Node).

export const RADIO_MIRRORS = [
  'https://de1.api.radio-browser.info',
  'https://nl1.api.radio-browser.info',
  'https://at1.api.radio-browser.info'
];

export const WEB_APP_URL = 'https://m4roon3d.github.io/skyband/';

export const AIR_QUERIES = ['All India Radio', 'Akashvani', 'Aakashvani', 'Vividh Bharati', 'AIR FM', 'News On AIR', 'FM Gold', 'FM Rainbow', 'Prasar Bharati'];
const AIR_NAME_RE = /\b(all\s*india\s*radio|a{1,2}kashvani|vividh\s*bharati|news\s*on\s*air|prasar\s*bharati|fm\s*gold|fm\s*rainbow|air\s*fm)\b|^air\b/i;
const AIR_SHORTCUT_RE = /^(air|a{1,2}kashvani|all\s*india\s*radio|vividh\s*bharati|prasar\s*bharati)$/i;

/** Same rule as the web app's AIR tab: Indian AIR / Akashvani / Prasar Bharati streams only. */
export function isAirStation(raw) {
  if (!raw || String(raw.countrycode || '').toUpperCase() !== 'IN') return false;
  const homepage = String(raw.homepage || '');
  return AIR_NAME_RE.test(String(raw.name || '')) ||
    /\b(akashvani|all india radio|prasar bharati)\b/i.test(`${raw.tags || ''} ${homepage}`) ||
    /(newsonair|prasarbharati)\./i.test(homepage);
}

export const isAirShortcut = (q) => AIR_SHORTCUT_RE.test(String(q || '').trim());

/** Keeps only what the extension needs, HTTPS streams only. Returns null for unusable records. */
export function normalizeStation(raw) {
  if (!raw) return null;
  const url = String(raw.url_resolved || raw.url || '').trim();
  if (!url.startsWith('https://')) return null;
  const codec = String(raw.codec || '').toUpperCase();
  const isHls = /\.m3u8(\?|$)/i.test(url) || Number(raw.hls) === 1 || codec === 'HLS';
  return {
    id: String(raw.stationuuid || url),
    name: String(raw.name || 'Unnamed').trim() || 'Unnamed',
    url,
    country: String(raw.country || '').trim(),
    countrycode: String(raw.countrycode || '').trim().toUpperCase(),
    state: String(raw.state || '').trim(),
    tags: String(raw.tags || '').trim(),
    codec: isHls ? 'HLS' : (codec || 'STREAM'),
    bitrate: Number(raw.bitrate) || 0,
    homepage: String(raw.homepage || '').trim(),
    favicon: String(raw.favicon || '').trim(),
    clickcount: Number(raw.clickcount) || 0,
    isHls
  };
}

export function dedupe(list) {
  const ids = new Set(), urls = new Set(), out = [];
  for (const s of list) {
    if (!s || ids.has(s.id) || urls.has(s.url)) continue;
    ids.add(s.id); urls.add(s.url); out.push(s);
  }
  return out;
}

export const subtitle = (s) => [[s.state, s.country].filter(Boolean).join(', '), s.bitrate ? `${s.codec} · ${s.bitrate}k` : s.codec].filter(Boolean).join(' · ');

/** Radio Browser search with mirror failover. `fetchImpl` is injectable for tests. */
export async function searchStations(params, { fetchImpl = fetch, timeoutMs = 8000 } = {}) {
  const q = new URLSearchParams({ is_https: 'true', hidebroken: 'true', order: 'clickcount', reverse: 'true', limit: '100', ...params });
  for (const base of RADIO_MIRRORS) {
    const ctrl = new AbortController();
    const tid = setTimeout(() => ctrl.abort(), timeoutMs);
    try {
      const res = await fetchImpl(`${base}/json/stations/search?${q}`, { signal: ctrl.signal });
      if (!res.ok) continue;
      const data = await res.json();
      if (Array.isArray(data)) return data;
    } catch (_e) { /* next mirror */ } finally { clearTimeout(tid); }
  }
  throw new Error('Radio Browser unreachable');
}

async function fanOut(queries, opts) {
  const settled = await Promise.allSettled(queries.map((p) => searchStations(p, opts)));
  const ok = settled.filter((r) => r.status === 'fulfilled');
  if (!ok.length) throw new Error('Radio Browser unreachable');
  return ok.flatMap((r) => r.value);
}

export async function fetchAir(opts) {
  const raw = await fanOut(AIR_QUERIES.map((name) => ({ countrycode: 'IN', name, limit: '100' })), opts);
  return dedupe(raw.filter(isAirStation).map(normalizeStation));
}

export async function fetchSearch(query, opts) {
  const q = String(query || '').trim();
  if (!q) return [];
  const raw = await fanOut([{ name: q, limit: '80' }, { tag: q.toLowerCase(), limit: '50' }], opts);
  return dedupe(raw.map(normalizeStation)).sort((a, b) => b.clickcount - a.clickcount);
}

/** A link that opens the same station in the full web app (same hash format as the web app's Share). */
export function shareUrl(station) {
  if (!station) return WEB_APP_URL;
  const p = new URLSearchParams({ u: station.id, n: station.name.slice(0, 80) });
  return `${WEB_APP_URL}#${p}`;
}
