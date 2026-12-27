#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${RUNNER_TEMP:=${TMPDIR:-/tmp}}"
results="$RUNNER_TEMP/YuBing-results"
mkdir -p "$results"
cp apple/YuBing.xcodeproj/project.pbxproj "$results/"
cp apple/YuBing.xcodeproj/xcshareddata/xcschemes/YuBing.xcscheme "$results/"
runtime=com.apple.CoreSimulator.SimRuntime.iOS-27-2
device="${1:?specify unit, launch, iPhone or iPad}"
id=''
cleanup() {
  if [[ -n "$id" ]]; then
    xcrun simctl shutdown "$id" >/dev/null 2>&1 || true
    xcrun simctl delete "$id" || true
  fi
}
trap cleanup EXIT
create_simulator() {
  local name="$1" kind id
  shift
  for kind in "$@"; do
    if id=$(xcrun simctl create "YuBing $name" "com.apple.CoreSimulator.SimDeviceType.$kind" "$runtime"); then
      echo "Testing $kind on $runtime" >&2
      echo "$id"
      return 0
    fi
  done
  return 1
}
case "$device" in
  unit|iPhone|launch)
    id=$(create_simulator "$device" iPhone-15-Pro-Max iPhone-16-Pro-Max iPhone-17-Pro)
    if [[ "$device" == unit ]]; then suite=YuBingTests; minimum=33
    elif [[ "$device" == launch ]]; then suite=YuBingUITests/PlaybackUITests; minimum=2
    else suite=YuBingUITests/PlaybackUITests; minimum=6; fi ;;
  iPad)
    id=$(create_simulator iPad iPad-Pro-13-inch-M4 iPad-Pro-13-inch-M5 iPad-Air-11-inch-M3)
    suite=YuBingUITests/TabletPlaybackUITests; minimum=2 ;;
  *) exit 2 ;;
esac
bundle="$results/$device.xcresult"
xcrun simctl bootstatus "$id" -b >"$results/$device-boot.log"
tests=("-only-testing:$suite")
if [[ "$device" == launch ]]; then
  app="$RUNNER_TEMP/YuBing-iOS27-test/Build/Products/Debug-iphonesimulator/YuBing.app"
  bundle_id=top.lordly.yubing
  test -s "$app/Frameworks/AMSMB2.framework/AMSMB2"
  # Reproduce the missing runtime in a disposable copy, outside XCTest's library paths.
  control="$(mktemp -d)/YuBing.app"
  rsync -a --exclude='/Frameworks/AMSMB2.framework' "$app/" "$control/"
  xcrun simctl install "$id" "$control"
  xcrun simctl launch --stderr="$results/launch-control.stderr" "$id" "$bundle_id" || true
  sleep 6
  xcrun simctl spawn "$id" log show --last 30s --style compact \
    --predicate 'process == "YuBing" OR eventMessage CONTAINS "AMSMB2"' >"$results/launch-control.log" || true
  grep -ihE 'library not loaded|AMSMB2|dyld.*missing' "$results"/launch-control.* | head -20 || true
  xcrun simctl uninstall "$id" "$bundle_id"
  xcrun simctl install "$id" "$app"
  for attempt in 1 2; do
    launch=$(xcrun simctl launch --terminate-running-process --stderr="$results/launch-$attempt.stderr" \
      "$id" "$bundle_id" -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN)
    echo "$launch"
    pid="${launch##* }"
    sleep 10
    xcrun simctl io "$id" screenshot "$results/launch-$attempt.png"
    kill -0 "$pid"
    echo "Standalone launch $attempt survived 10 seconds (PID $pid)"
  done
  xcrun simctl terminate "$id" "$bundle_id"
  tests=("-only-testing:$suite/testChineseTabOrderAndSettingsHeader" \
         "-only-testing:$suite/testLocalPlaybackLyricsQueueAndRestoration")
fi
status=0
xcodebuild test-without-building -project apple/YuBing.xcodeproj -scheme YuBing \
  -destination "platform=iOS Simulator,id=$id,arch=$(uname -m)" CODE_SIGNING_ALLOWED=NO \
  -configuration Debug -parallel-testing-enabled NO -derivedDataPath "$RUNNER_TEMP/YuBing-iOS27-test" \
  "${tests[@]}" -test-timeouts-enabled YES -default-test-execution-time-allowance 240 \
  -resultBundlePath "$bundle" 2>&1 | tee "$results/$device.log" || status=$?
if (( status != 0 )); then
  xcrun simctl io "$id" screenshot "$results/$device-failure.png" || true
fi
xcrun xcresulttool get test-results summary --path "$bundle" | tee "$results/$device-summary.json" || status=1
xcrun xcresulttool export attachments --path "$bundle" --output-path "$results/$device-attachments" || true
if (( status != 0 )); then exit "$status"; fi
python3 - "$results/$device-summary.json" "$minimum" <<'PY'
import json, pathlib, sys
summary = json.loads(pathlib.Path(sys.argv[1]).read_text())
if summary['passedTests'] < int(sys.argv[2]) or summary['failedTests'] or summary['skippedTests']:
    sys.exit(f'Incomplete simulator test run: {sys.argv[1]}')
PY
