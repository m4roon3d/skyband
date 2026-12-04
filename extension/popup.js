import { FEATURED_STATIONS } from './lib/catalogue.js';
import { fetchAir, fetchSearch, isAirShortcut, normalizeStation, shareUrl, subtitle, WEB_APP_URL } from './lib/radio.js';

const $ = (id) => document.getElementById(id);
const featured = FEATURED_STATIONS.map(normalizeStation);

const view = {
  tab: 'featured',
  lists: { featured, air: [], saved: [], recent: [], search: [] },
  status: { air: 'idle', search: 'idle' },
  query: '',
  player: null
};

const send = (msg) => chrome.runtime.sendMessage(msg).catch(() => null);

function esc(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function bandOf(s) {
  const t = `${s.name} ${s.tags}`;
  if (/\b([5-9]\d{2}|1[0-7]\d{2})\s*(khz|am|mw)\b|\bam\b|\bmw\b|akashvani|all\s*india\s*radio/i.test(t) && !/\bfm\b/i.test(t)) return 'AM';
  if (/\bfm\b|fm\s*\d|\d\s*fm|\b(8[7-9]|9\d|10[0-8])\.\d\b|rainbow|vividh\s*bharati/i.test(t)) return 'FM';
  return 'WEB';
}

async function loadLocal() {
  const { favorites = [], recent = [] } = await chrome.storage.local.get(['favorites', 'recent']);
  view.lists.saved = favorites;
  view.lists.recent = recent;
}

function isSaved(s) { return view.lists.saved.some((f) => f.id === s.id); }

async function toggleSaved(s) {
  const was = isSaved(s);
  view.lists.saved = was ? view.lists.saved.filter((f) => f.id !== s.id) : [s, ...view.lists.saved];
  await chrome.storage.local.set({ favorites: view.lists.saved });
  render();
}

function setTab(tab) {
  view.tab = tab;
  if (tab === 'air' && (view.status.air === 'idle' || view.status.air === 'error')) loadAir();
  if (tab !== 'search') $('search-input').value = '';
  render();
}

async function loadAir() {
  view.status.air = 'loading'; render();
  try {
    view.lists.air = await fetchAir();
    view.status.air = 'ready';
  } catch (_e) {
    view.status.air = 'error';
  }
  render();
}

async function runSearch(q) {
  const query = q.trim();
  if (!query) return setTab('featured');
  if (isAirShortcut(query)) return setTab('air');
  view.query = query;
  view.tab = 'search';
  view.status.search = 'loading'; render();
  try {
    view.lists.search = await fetchSearch(query);
    view.status.search = 'ready';
  } catch (_e) {
    view.lists.search = [];
    view.status.search = 'error';
  }
  render();
}

function emptyState() {
  const { tab, status } = view;
  if (status[tab] === 'loading') return `<div class="empty"><div class="spinner"></div>${tab === 'air' ? 'Tuning All India Radio…' : 'Searching worldwide…'}</div>`;
  if (status[tab] === 'error') {
    return `<div class="empty">${tab === 'air' ? 'Couldn’t reach All India Radio right now.' : 'Couldn’t reach the station directory.'}<br><button type="button" id="btn-retry">Try again</button></div>`;
  }
  const text = { saved: 'Tap ♡ on any station to save it here.', recent: 'Stations you play show up here.', air: 'No AIR stations are online right now.', search: `No stations named “${esc(view.query)}”.` }[tab] || 'Nothing here yet.';
  return `<div class="empty">${text}</div>`;
}

function render() {
  document.querySelectorAll('.tabs button').forEach((b) => {
    b.setAttribute('aria-selected', String(b.dataset.tab === view.tab));
    if (b.dataset.tab === 'search') b.classList.toggle('hidden', view.tab !== 'search');
  });
  const list = view.lists[view.tab] || [];
  const p = view.player;
  const failed = new Set((p && p.failed) || []);
  const listEl = $('list');
  if (!list.length || view.status[view.tab] === 'loading') {
    listEl.innerHTML = emptyState();
    const retry = $('btn-retry');
    if (retry) retry.addEventListener('click', () => (view.tab === 'air' ? loadAir() : runSearch(view.query)));
  } else {
    listEl.innerHTML = list.map((s, i) => {
      const cur = p && p.current && p.current.id === s.id;
      return `<div class="st${cur ? ' current' : ''}${failed.has(s.id) ? ' failed' : ''}" data-i="${i}">
        <div class="badge">${cur && p.status === 'playing' ? '♪' : bandOf(s)}</div>
        <div class="st-text"><div class="st-name">${esc(s.name)}</div><div class="st-sub">${esc(subtitle(s))}</div></div>
        <button type="button" class="fav${isSaved(s) ? ' on' : ''}" data-fav="${i}" title="${isSaved(s) ? 'Remove from Saved' : 'Save'}">${isSaved(s) ? '♥' : '♡'}</button>
      </div>`;
    }).join('');
  }
  renderPlayer();
}

function renderPlayer() {
  const p = view.player;
  const st = p && p.current;
  $('player').classList.toggle('hidden', !st);
  if (!st) return;
  $('np-name').textContent = st.name;
  const sub = $('np-sub');
  const err = p.status === 'error';
  sub.classList.toggle('err', err || !!p.lastError);
  sub.textContent = err ? (p.lastError || 'Offline') : p.status === 'loading' ? 'Tuning…' : (p.lastError ? `${p.lastError}, skipped` : subtitle(st));
  $('btn-toggle').textContent = p.status === 'playing' || p.status === 'loading' ? '❚❚' : '▶';
  const fav = isSaved(st);
  $('btn-fav').textContent = fav ? '♥' : '♡';
  $('btn-fav').classList.toggle('on', fav);
  $('auto-skip').checked = p.autoSkip !== false;
  if (document.activeElement !== $('volume')) $('volume').value = String(typeof p.volume === 'number' ? p.volume : 0.9);
}

async function playAt(i) {
  const list = view.lists[view.tab];
  const st = await send({ type: 'play-list', list, index: i });
  if (st) { view.player = st; render(); }
}

function wire() {
  document.querySelectorAll('.tabs button').forEach((b) => b.addEventListener('click', () => setTab(b.dataset.tab)));
  $('search-form').addEventListener('submit', (e) => { e.preventDefault(); runSearch($('search-input').value); });
  $('list').addEventListener('click', (e) => {
    const favBtn = e.target.closest('[data-fav]');
    if (favBtn) { e.stopPropagation(); toggleSaved(view.lists[view.tab][Number(favBtn.dataset.fav)]); return; }
    const row = e.target.closest('.st');
    if (row) playAt(Number(row.dataset.i));
  });
  $('btn-toggle').addEventListener('click', async () => { view.player = (await send({ type: 'toggle' })) || view.player; render(); });
  $('btn-next').addEventListener('click', async () => { view.player = (await send({ type: 'next' })) || view.player; render(); });
  $('btn-prev').addEventListener('click', async () => { view.player = (await send({ type: 'prev' })) || view.player; render(); });
  $('btn-fav').addEventListener('click', () => { if (view.player && view.player.current) toggleSaved(view.player.current); });
  $('auto-skip').addEventListener('change', (e) => send({ type: 'set-auto-skip', value: e.target.checked }));
  $('volume').addEventListener('input', (e) => send({ type: 'volume', value: Number(e.target.value) }));
  $('open-full').addEventListener('click', () => {
    const st = view.player && view.player.current;
    chrome.tabs.create({ url: st ? shareUrl(st) : WEB_APP_URL });
    window.close();
  });
  chrome.runtime.onMessage.addListener((msg) => {
    if (msg && msg.type === 'state') {
      view.player = msg.state;
      loadLocal().then(render);
    }
  });
}

(async function init() {
  wire();
  await loadLocal();
  view.player = await send({ type: 'get-state' });
  if (view.player && view.player.current && view.lists.saved.length === 0 && view.lists.recent.length === 0) view.tab = 'featured';
  render();
  $('search-input').focus();
})();
