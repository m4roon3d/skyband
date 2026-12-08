# skyband

A calm, location-aware world radio player: a floating search dock and a bottom player pill over a full-bleed interactive map.

**Live:** https://m4roon3d.github.io/skyband/

- **Map views:** Globe, Flat, Street and Satellite (D3 + Natural Earth vectors, Leaflet + keyless ArcGIS tiles), with a live day/night terminator.
- **Radio:** FM, AM and web stations from [Radio Browser](https://www.radio-browser.info/), scoped Nearby, City, State, Country or World, with natural-language search ("Tokyo jazz", "FM").
- **Playback:** native HLS on Safari, `hls.js` elsewhere, a 7 second stall guard that auto-skips dead streams, and a 15–99% playability meter.
- **Extras:** Explore (Spin the Globe, Follow the Night, Golden Hour, World Tour), a World Passport, an ambient mixer, a sleep timer and five font themes.

No backend, no API keys, no build step: the whole app is the single static `index.html`.

## Also on Android and in your browser toolbar

- **Android app** (`mobile/`, Flutter): map explore, Featured, AIR, Saved/Log, search, background playback with lock-screen controls (save and stop included), a home-screen widget with adjustable transparency, and passphrase-encrypted backups. Download the APK from the latest `android-v…` [release](https://github.com/m4roon3d/skyband/releases). See [mobile/README.md](mobile/README.md).
- **Chrome & Edge extension** (`extension/`, MV3): a toolbar mini player (Featured, AIR, search, Saved, Log) that keeps playing after the popup closes, plus **Open full skyband**. Download the zip from the latest `extension-v…` release, unzip, then `chrome://extensions` or `edge://extensions` → Developer mode → Load unpacked.

The web app is still a single `index.html`; the app and extension live in their own folders and don't change what GitHub Pages deploys.

## Run locally

```sh
python3 -m http.server 8000   # then open http://localhost:8000
```

Geolocation ("Near Me") needs HTTPS or `localhost`.

## Tests

```sh
npm ci
npm test
```

Tests run on Node's built-in runner against the real `index.html` loaded into jsdom (real D3/TopoJSON, stubbed audio/Leaflet/Web Audio/network). They cover pure logic, station loading and failover, the player and auto-heal, the omnibox, map views, keyboard shortcuts, HTML-escaping, and the GitHub Pages/PWA packaging.

## Deploy

Every push to `main` runs the tests, then deploys `index.html`, `manifest.json`, `.nojekyll` and `icons/` to GitHub Pages (`.github/workflows/pages.yml`). A failing test blocks the deploy.

## Design guardrails

- The brand is always lowercase: **skyband**.
- Two floating surfaces (top-left omnibox + station sheet, bottom player pill) over the map.
- Explore and the Globe | Flat | Street | Satellite switcher are always visible.
- All external requests are HTTPS-only.

See [docs/CLAUDE_HANDOVER.md](docs/CLAUDE_HANDOVER.md) for the original handover notes.

## Listening extras

- **World Tour / Spin**: about 80 cities across every continent; prefers countries you haven't collected in your passport yet.
- **Remembers where you left off**: last place, scope and station come back on reload (it never autoplays).
- **Lock-screen controls**: play, pause, next and previous from the lock screen, headset or car (Media Session).
- **Now playing**: track names for SomaFM and KEXP streams. Other stations don't publish an open feed, so they show the normal subtitle.
- **Mood radio**: Explore menu, worldwide tag search (Focus, Chill, Cozy, Party, Workout, Classical, Sleep, World).
- **Wake-up alarm**: player menu. Rings only while skyband is open in a tab; browsers can't wake a sleeping phone or closed page.
- **Install**: Explore menu shows Install when the browser allows it (iPhone Safari shows an Add to Home Screen hint). No service worker is used.
- **Share link**: the share button in the player copies (or opens the share sheet for) a link to your station and place. Opening it loads them without autoplay.
- **Listening stats**: Today, last 7 days, countries heard and most-played stations, in the skyband menu. Stored only in this browser.
- **Featured chip**: one tap next to Best for the free official high-quality streams.
- **For you**: a tab of stations like the ones you save and play, each with a reason ("Jazz, like Smooth Jazz 24"). **More like this station** in the player menu does the same for one station.
- **Album covers**: when the song is known, its cover comes from Apple's free iTunes Search. It's used only when the artist and title really match, and shows in the player pill, the player menu and the lock screen.
- **Songs**: when a station names its track (SomaFM, KEXP), the player menu links it to Spotify, YouTube Music, Apple Music, JioSaavn and YouTube, and keeps a Recent songs list.
- **Encrypted backup**: skyband menu › Encrypted backup downloads saved stations, passport, log, stats and songs locked with your passphrase (AES-256-GCM, PBKDF2-SHA256, done in the browser). It's the same file format as the Android app, so backups move both ways.
- **AIR (All India Radio)**: an AIR tab in the filter shelf (or type `AIR` / `akashvani` in search) lists Akashvani, Vividh Bharati, FM Gold, FM Rainbow and regional AIR stations, fetched live and health-checked from Radio Browser.
