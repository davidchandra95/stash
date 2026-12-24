#!/bin/sh
# Runs the checks that need a phone or emulator: test-device.sh <serial>. Installs Stash Preview and its
# checks there, and removes the checks at the end. Being killed in the middle of a save is tried 8 times.
set -eu
cd "$(dirname "$0")"
app=local.upnote2.native
adb="adb -s $1"
./gradlew --offline -q :app:assembleDebug :app:assembleDebugAndroidTest
$adb install -r app/build/outputs/apk/debug/app-debug.apk >/dev/null
$adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk >/dev/null
trap '$adb uninstall $app.test >/dev/null' EXIT
run() {
  output=$($adb shell am instrument -w "$@" $app.test/local.stash.app.DeviceChecks)
  # am instrument can exit successfully even when a check failed or the app crashed.
  if ! printf '%s\n' "$output" | grep -q '^INSTRUMENTATION_RESULT: result=PASSED '; then
    printf '%s\n' "$output" >&2
    exit 1
  fi
  printf '%s\n' "$output" | sed -n 's/^INSTRUMENTATION_RESULT: result=//p'
}

run -e check noteScroll
run -e check pdfText
run -e check tokens
run -e check tls
for round in 1 2 3 4 5 6 7 8; do
  $adb logcat -c
  $adb shell am instrument -e check save $app.test/local.stash.app.DeviceChecks >/dev/null
  # Android 15 takes a moment to start it, and then it saves many times a second.
  sleep "2.$round"
  $adb shell "run-as $app kill -9 \$(pidof $app)"
  last=$($adb logcat -d -s DeviceChecks | sed -n 's/.*saved //p' | tail -1)
  cleanup=""; [ $round = 8 ] && cleanup="-e cleanup yes"
  run -e check saved -e last "${last:-0}" $cleanup
done
