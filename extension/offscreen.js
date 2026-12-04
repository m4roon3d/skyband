'use strict';
// Plays the stream. Lives in an offscreen document so audio survives the popup closing.
(() => {
  const audio = document.getElementById('audio');
  let hls = null;

  const report = (event) => chrome.runtime.sendMessage({ type: 'audio-event', event }).catch(() => {});
  ['playing', 'waiting', 'pause', 'error', 'stalled'].forEach((e) =>
    audio.addEventListener(e, () => report(e === 'stalled' ? 'waiting' : e)));

  function teardown() {
    if (hls) { try { hls.destroy(); } catch (_e) {} hls = null; }
    audio.pause();
    audio.removeAttribute('src');
    audio.load();
  }

  function play(url, isHls, volume) {
    teardown();
    if (typeof volume === 'number') audio.volume = Math.max(0, Math.min(1, volume));
    const nativeHls = audio.canPlayType('application/vnd.apple.mpegurl');
    if (isHls && !nativeHls && window.Hls && window.Hls.isSupported()) {
      hls = new window.Hls({ enableWorker: false, lowLatencyMode: false });
      hls.on(window.Hls.Events.ERROR, (_e, data) => { if (data && data.fatal) report('error'); });
      hls.loadSource(url);
      hls.attachMedia(audio);
    } else {
      audio.src = url;
    }
    audio.play().catch(() => report('error'));
  }

  chrome.runtime.onMessage.addListener((msg) => {
    if (!msg || msg.target !== 'offscreen') return false;
    if (msg.type === 'play') play(msg.url, msg.isHls, msg.volume);
    else if (msg.type === 'pause') audio.pause();
    else if (msg.type === 'stop') teardown();
    else if (msg.type === 'volume') audio.volume = Math.max(0, Math.min(1, Number(msg.volume) || 0));
    return false;
  });
})();
