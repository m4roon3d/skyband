# skyband for Android (Flutter)

Native skyband app. The web app at the repo root stays the main site; this is its phone sibling.

Map-first, like the web app: the map *is* the home screen.

- **Map:** native **Globe** (orthographic, Natural Earth 110m outlines bundled in `assets/`) and **Flat** maps with live day/night shading, station dots coloured by signal, dashed flight arcs, drag to spin, pinch to zoom, tap to tune. **Street** and **Satellite** use the same keyless Esri tiles as the web app.
- **Journeys:** World Tour (45 s per stop, Stay here / Next stop / End tour, route trail, prefers countries you haven't stamped), Spin the Globe, Follow the Night, Golden Hour, Moods.
- **Station sheet:** Nearby / City / State / Country / World, Best, Featured, filters (band, sort, genre, match the hour).
- **Discover:** search, Featured, All India Radio, 8 mood stations, Quick hop cities.
- **Now Playing:** track names (SomaFM, KEXP), signal, Save, Share, sleep timer, wake-up alarm, ambient mixer (Soft Rain, Vinyl Warmth, Night Hum, synthesised on the phone), auto-skip.
- **Library:** World Passport, listening stats, Saved and Log. **Appearance:** Midnight, Daylight, Aurora and Saffron themes, follow day and night, 5 app fonts, default map view, shading on/off.
- Background playback with notification, lock-screen and headset controls; the last station is remembered and never autoplayed.

## Build

CI (`.github/workflows/android.yml`) runs `flutter analyze`, `flutter test` and `flutter build apk` on every PR touching `mobile/`, and publishes a GitHub Release with the APK on every merge to `main`.

Locally: `cd mobile && flutter pub get && flutter run`.

## Signing

Release APKs are signed from four repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Without them CI signs with a throwaway debug key, and each build then needs an uninstall before it can be installed over the last one.

## iOS (later)

`ios/` is generated and already has background audio and the location prompt set in `Info.plist`. Building needs a Mac with Xcode (`flutter build ios`) and an Apple Developer account to sign.
