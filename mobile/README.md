# skyband for Android (Flutter)

Native skyband app. The web app at the repo root stays the main site; this is its phone sibling.

- **Explore:** dark map (tap anywhere to tune), Nearby / State / Country / World, Near me, Spin, band filters, Best.
- **Featured** and **AIR (All India Radio)** tabs, the same catalogue and AIR rules as the web app.
- **Library:** Saved stations and the listening Log.
- **Search:** station names and genres worldwide, "Fly to" a typed place, `AIR` / `akashvani` jumps to AIR.
- **Player:** background playback with notification, lock-screen and headset controls (just_audio + just_audio_background), auto-skip of dead streams after 12 s, sleep timer, share link that opens in the web app.

## Build

CI (`.github/workflows/android.yml`) runs `flutter analyze`, `flutter test` and `flutter build apk` on every PR touching `mobile/`, and publishes a GitHub Release with the APK on every merge to `main`.

Locally: `cd mobile && flutter pub get && flutter run`.

## Signing

Release APKs are signed from four repository secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Without them CI signs with a throwaway debug key, and each build then needs an uninstall before it can be installed over the last one.

## iOS (later)

`ios/` is generated and already has background audio and the location prompt set in `Info.plist`. Building needs a Mac with Xcode (`flutter build ios`) and an Apple Developer account to sign.
