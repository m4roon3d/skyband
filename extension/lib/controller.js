// Playback brain for the extension. Runs in the background service worker; audio itself plays in an
// offscreen document so it keeps going after the popup closes. `chrome` is injected so this unit-tests in Node.

export const STALL_MS = 12000;
const MAX_QUEUE = 100;
const MAX_RECENT = 50;

export function createController({ chrome, setTimer = setTimeout, clearTimer = clearTimeout }) {
  let state = { current: null, queue: [], index: -1, status: 'idle', failed: [], autoSkip: true, volume: 0.9 };
  let stallTimer = null;
  let loaded = false;

  async function load() {
    if (loaded) return;
    loaded = true;
    try {
      const s = await chrome.storage.session.get('player');
      if (s && s.player) state = { ...state, ...s.player };
      const l = await chrome.storage.local.get(['lastStation', 'autoSkip', 'volume']);
      if (!state.current && l.lastStation) state.current = l.lastStation;
      if (typeof l.autoSkip === 'boolean') state.autoSkip = l.autoSkip;
      if (typeof l.volume === 'number') state.volume = l.volume;
    } catch (_e) { /* first run */ }
  }

  async function persist() {
    try { await chrome.storage.session.set({ player: state }); } catch (_e) {}
  }

  function broadcast() {
    try { chrome.action.setBadgeText({ text: state.status === 'playing' ? '♪' : '' }); } catch (_e) {}
    try { chrome.action.setBadgeBackgroundColor({ color: '#ff7a18' }); } catch (_e) {}
    try { chrome.action.setTitle({ title: state.current ? `skyband · ${state.current.name}` : 'skyband' }); } catch (_e) {}
    const p = chrome.runtime.sendMessage({ type: 'state', state });
    if (p && typeof p.catch === 'function') p.catch(() => {}); // popup closed: nobody listening
  }

  async function ensureOffscreen() {
    const has = chrome.runtime.getContexts
      ? (await chrome.runtime.getContexts({ contextTypes: ['OFFSCREEN_DOCUMENT'] })).length > 0
      : false;
    if (has) return;
    try {
      await chrome.offscreen.createDocument({
        url: 'offscreen.html',
        reasons: ['AUDIO_PLAYBACK'],
        justification: 'Keeps the radio playing after the skyband popup closes.'
      });
    } catch (e) {
      if (!/single offscreen|already exists/i.test(String(e && e.message))) throw e;
    }
  }

  async function toAudio(msg) {
    await ensureOffscreen();
    const p = chrome.runtime.sendMessage({ target: 'offscreen', ...msg });
    if (p && typeof p.catch === 'function') await p.catch(() => {});
  }

  function armStall() {
    clearTimer(stallTimer);
    const id = state.current && state.current.id;
    stallTimer = setTimer(() => { if (state.current && state.current.id === id && state.status === 'loading') fail('not responding'); }, STALL_MS);
  }

  async function recordRecent(st) {
    try {
      const { recent = [] } = await chrome.storage.local.get('recent');
      const next = [st, ...recent.filter((r) => r.id !== st.id)].slice(0, MAX_RECENT);
      await chrome.storage.local.set({ recent: next, lastStation: st });
    } catch (_e) {}
  }

  async function startCurrent() {
    const st = state.current;
    if (!st) return;
    state.status = 'loading';
    armStall();
    await persist(); broadcast();
    recordRecent(st);
    await toAudio({ type: 'play', url: st.url, isHls: !!st.isHls, volume: state.volume });
  }

  async function playList(list, index) {
    const clean = (Array.isArray(list) ? list : []).filter((s) => s && typeof s.url === 'string' && s.url.startsWith('https://'));
    if (!clean.length) return;
    const i = Math.max(0, Math.min(clean.length - 1, Number(index) || 0));
    const start = Math.max(0, i - 40);
    state.queue = clean.slice(start, start + MAX_QUEUE);
    state.index = i - start;
    state.current = state.queue[state.index];
    await startCurrent();
  }

  async function step(delta) {
    if (!state.queue.length) return;
    const n = state.index + delta;
    if (n < 0 || n >= state.queue.length) return;
    state.index = n;
    state.current = state.queue[n];
    await startCurrent();
  }

  async function toggle() {
    if (!state.current) return;
    if (state.status === 'playing' || state.status === 'loading') {
      clearTimer(stallTimer);
      state.status = 'paused';
      await persist(); broadcast();
      await toAudio({ type: 'pause' });
    } else if (state.queue.some((s) => s.id === state.current.id)) {
      await startCurrent();
    } else {
      await playList([state.current], 0);
    }
  }

  function fail(why) {
    clearTimer(stallTimer);
    const st = state.current;
    if (!st) return;
    if (!state.failed.includes(st.id)) state.failed = [...state.failed, st.id].slice(-200);
    const canSkip = state.autoSkip && state.index < state.queue.length - 1;
    state.lastError = `${st.name} is ${why}`;
    if (canSkip) { step(1); return; }
    state.status = 'error';
    persist(); broadcast();
    toAudio({ type: 'stop' });
  }

  async function onAudioEvent(event) {
    if (event === 'playing') {
      clearTimer(stallTimer);
      state.status = 'playing';
      if (state.current) state.failed = state.failed.filter((id) => id !== state.current.id);
      state.lastError = null;
    } else if (event === 'waiting') {
      if (state.status !== 'paused') { state.status = 'loading'; armStall(); }
    } else if (event === 'error') {
      fail('offline');
      return;
    } else if (event === 'pause') {
      if (state.status === 'playing') state.status = 'paused';
    } else {
      return;
    }
    await persist(); broadcast();
  }

  async function handle(msg) {
    await load();
    switch (msg && msg.type) {
      case 'get-state': return state;
      case 'play-list': await playList(msg.list, msg.index); return state;
      case 'toggle': await toggle(); return state;
      case 'next': await step(1); return state;
      case 'prev': await step(-1); return state;
      case 'audio-event': await onAudioEvent(msg.event); return state;
      case 'set-auto-skip':
        state.autoSkip = !!msg.value;
        try { await chrome.storage.local.set({ autoSkip: state.autoSkip }); } catch (_e) {}
        await persist(); broadcast(); return state;
      case 'volume':
        state.volume = Math.max(0, Math.min(1, Number(msg.value)));
        try { await chrome.storage.local.set({ volume: state.volume }); } catch (_e) {}
        await toAudio({ type: 'volume', volume: state.volume });
        await persist(); return state;
      default: return undefined;
    }
  }

  return { handle, get state() { return state; } };
}
