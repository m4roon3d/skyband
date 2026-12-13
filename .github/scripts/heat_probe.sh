#!/usr/bin/env bash
set -u
cd "$(dirname "$0")/../../mobile"
PKG=io.github.m4roon3d.skyband
adb logcat -c
adb logcat -v brief > /tmp/logcat.txt 2>&1 &
flutter test integration_test/heat_probe_test.dart -d emulator-5554 --reporter expanded > /tmp/heat.log 2>&1 &
TEST=$!
for _ in $(seq 1 600); do grep -aq "SB|HEAT|.*READY" /tmp/heat.log && break; kill -0 $TEST 2>/dev/null || break; sleep 1; done
PID=$(adb shell pidof $PKG | tr -d '\r')
echo "pid=$PID"
sample() {
  echo "==== $1 ($(date +%T))"
  adb shell top -b -n 1 -p "$PID" | tail -2
  adb shell top -b -n 1 -H -p "$PID" -s 9 | sed -n 6,16p
}
for i in 1 2 3; do sleep 25; sample "foreground, map screen #$i"; done
echo "==== gfx"; adb shell dumpsys gfxinfo io.github.m4roon3d.skyband | grep -i "Total frames rendered\|Janky" | head -3
adb shell input keyevent KEYCODE_HOME
for i in 1 2 3; do sleep 25; sample "background (home) #$i"; done
adb shell input keyevent KEYCODE_SLEEP
for i in 1 2 3; do sleep 25; sample "screen off #$i"; done
echo "==== wake locks"; adb shell dumpsys power | grep -i "skyband\|PARTIAL_WAKE" | head
echo "==== wifi locks"; adb shell dumpsys wifi | grep -i "skyband" | head -5
wait $TEST
