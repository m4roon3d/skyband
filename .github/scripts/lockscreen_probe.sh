#!/usr/bin/env bash
# Runs the lock-screen probe and asks Android what it sees while skyband plays.
set -u
cd "$(dirname "$0")/../../mobile"
PKG=io.github.m4roon3d.skyband
adb logcat -c
adb logcat -v brief > /tmp/logcat.txt 2>&1 &
flutter test integration_test/lock_screen_test.dart -d emulator-5554 --reporter expanded > /tmp/lock.log 2>&1 &
TEST=$!
dump() {
  echo "==================== $1 ===================="
  echo "--- media_session (skyband) ---"
  adb shell dumpsys media_session | grep -A25 -i "$PKG" | head -60
  echo "--- notification (skyband) ---"
  adb shell dumpsys notification --noredact | grep -B2 -A30 "pkg=$PKG" | head -90
  echo "--- channel ---"
  adb shell dumpsys notification | grep -i "skyband.nowplaying\|skyband.playback" | head -6
  echo "--- foreground services ---"
  adb shell dumpsys activity services "$PKG" | grep -iE "isForeground|foregroundId|ServiceRecord" | head -10
  echo "--- notification permission ---"
  adb shell dumpsys package "$PKG" | grep -i "POST_NOTIFICATIONS" | head -3
}
wait_for() { for _ in $(seq 1 900); do grep -aq "$1" /tmp/logcat.txt && return 0; kill -0 $TEST 2>/dev/null || return 1; sleep 1; done; return 1; }
# Playback starts ~3 s before Android pushes skyband's session to the top; the test pauses at ~38 s and
# plays again at ~41 s, then holds until ~77 s.
if wait_for "Pushing session to top.*io.github.m4roon3d.skyband"; then
  sleep 12; dump "playing, notification permission NOT granted" > /tmp/dump1.txt 2>&1
  adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS
  echo "granted POST_NOTIFICATIONS" >> /tmp/dump1.txt
  sleep 38; dump "playing again after pause/play, permission granted" > /tmp/dump2.txt 2>&1
fi
wait $TEST
echo "test exit: $?"
grep -aiE "AudioService|MediaSession|NotificationService.*skyband|skyband.*notif|ForegroundService|startForeground|E AndroidRuntime" /tmp/logcat.txt | head -60 > /tmp/logcat_hits.txt
