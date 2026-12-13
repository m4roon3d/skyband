# skyband for Android (Flutter)

Native skyband app. The web app at the repo root stays the main site; this is its phone sibling.

Map-first, like the web app: the map *is* the home screen.

- **Map:** native **Globe** (orthographic, Natural Earth 110m outlines bundled in `assets/`) and **Flat** maps with live day/night shading, station dots coloured by signal, dashed flight arcs, drag to spin, pinch to zoom, tap to tune. **Street** and **Satellite** use the same keyless Esri tiles as the web app.
- **Journeys:** World Tour (45 s per stop, Stay here / Next stop / End tour, route trail, prefers countries you haven't stamped), Spin the Globe, Follow the Night, Golden Hour, Moods.
- **Station sheet:** Nearby / City / State / Country / World, Best, Featured, filters (band, sort, genre, match the hour).
- **Discover:** search, Featured, All India Radio, 8 mood stations, Quick hop cities.
- **Now Playing:** track names (SomaFM, KEXP), signal, Save, Share, sleep timer, wake-up alarm, ambient mixer (Soft Rain, Vinyl Warmth, Night Hum, synthesised on the phone), auto-skip.
- **Library:** World Passport, listening stats, Saved and Log. **Appearance:** six themes (Midnight, Daylight, Onyx, Mist, Dial, Graphite) in a sideways-scrolling gallery, follow day and night, 5 app fonts, default map view, shading on/off.
- **Lock screen and notification:** previous / play-pause / next, plus **Save** (heart) and **Stop**, with the track name when the station publishes one and themed station artwork. Headset, Bluetooth and car buttons work too. The last station is remembered and never autoplayed.
- **Album covers:** when the song is known (from the stream, a station feed or recognition), its cover from iTunes Search shows on Now Playing, the lock screen and the widget. It's used only on a real artist + title match.
- **Android Auto:** skyband is a car media app. The car screen browses Saved, Recently played, For you, Featured and stations around your place. There's voice search ("Play Persian Vibe on skyband"), "continue listening" on start, and Now Playing with the cover, skip, Save and Stop. skyband isn't installed from the Play Store, so turn on Android Auto's **Unknown sources** once: Android Auto settings › tap *Version* about 10 times › ⋮ › Developer settings › Unknown sources.
- **Home-screen widget:** artwork, what's on, save, previous / play / next. Resize it to one row for a slim player. **Settings › Home screen widget** sets the background from fully clear to solid (with Clear / Glass / Frosted / Solid presets and a live preview), toggles the aurora glow, and can add it to your home screen. When skyband is closed, the widget's play button opens it and resumes the last station.
- **Encrypted backup:** Library › 🔒 (or Settings › Encrypted backup) saves saved stations, passport, log, listening stats and settings to a `.skyband` file locked with your passphrase (AES-256-GCM, key from PBKDF2-HMAC-SHA256, 310 000 rounds), anywhere the system picker can reach (Drive, Files, email). Restoring adds stations and stamps to what's already there; settings are replaced. The wake-up alarm stays on the phone it was set on.
- **AI agent** (Settings › AI agent; a Claude and/or Gemini API key that stays on the phone and is never backed up):
  - **Ask for a mood** (Discover, and Android Auto voice search when no station has that name): "calm instrumental for a rainy drive" or "upbeat Tamil retro" becomes tags, languages and countries, searched in Radio Browser, ranked, and played as a short queue. Stations you skipped within a minute are left out. Without a key, a built-in word match does the same for known genres, moods, languages and decades.
  - **Your week** (Library): every song heard is logged with its station; the weekly digest counts songs, artists, genres, stations and countries, and the model writes a one-line description. The song list copies for TuneMyMusic (to build a Spotify or YouTube Music playlist) or shares as text.
  - **Fix dead stations:** when a saved station won't start, skyband searches the directory for a working copy (same name, same country) and swaps it into Saved. Lookalike names are only swapped if the model says it's the same station.
  - **Translate talk** (Now Playing, Gemini key): samples 15 s of the stream at a time and shows English captions when people are talking, about 15–20 s behind. HLS streams aren't supported.

## Build

CI (`.github/workflows/android.yml`) runs `flutter analyze`, `flutter test` and `flutter build apk` on every PR touching `mobile/`, and publishes a GitHub Release with the APK on every merge to `main`.

Locally: `cd mobile && flutter pub get && flutter run`.

## Signing

Release APKs are signed from four repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Without them CI signs with a throwaway debug key, and each build then needs an uninstall before it can be installed over the last one.

## iOS (later)

`ios/` is generated and already has background audio and the location prompt set in `Info.plist`. Building needs a Mac with Xcode (`flutter build ios`) and an Apple Developer account to sign.
