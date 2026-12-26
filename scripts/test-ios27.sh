#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${RUNNER_TEMP:=${TMPDIR:-/tmp}}"
results="$RUNNER_TEMP/YuBing-results"
mkdir -p "$results"
cp apple/YuBing.xcodeproj/project.pbxproj "$results/"
cp apple/YuBing.xcodeproj/xcshareddata/xcschemes/YuBing.xcscheme "$results/"
runtime=com.apple.CoreSimulator.SimRuntime.iOS-27-2
phone=''
tablet=''
cleanup() {
  for id in "$phone" "$tablet"; do
    if [[ -n "$id" ]]; then
      xcrun simctl shutdown "$id" >/dev/null 2>&1 || true
      xcrun simctl delete "$id" || true
    fi
  done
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
phone=$(create_simulator iPhone iPhone-15-Pro-Max iPhone-16-Pro-Max iPhone-17-Pro)
tablet=$(create_simulator iPad iPad-Pro-13-inch-M4 iPad-Pro-13-inch-M5 iPad-Air-11-inch-M3)
project=( -project apple/YuBing.xcodeproj -scheme YuBing CODE_SIGNING_ALLOWED=NO -configuration Debug -parallel-testing-enabled NO -derivedDataPath "$RUNNER_TEMP/YuBing-iOS27-test" )
status=0
run_tests() {
  local name="$1" id="$2" action="$3" rc=0 bundle="$results/$1.xcresult"
  shift 3
  xcrun simctl bootstatus "$id" -b >"$results/$name-boot.log"
  xcodebuild "$action" "${project[@]}" -destination "platform=iOS Simulator,id=$id,arch=$(uname -m)" \
    "$@" -resultBundlePath "$bundle" -quiet 2>&1 | tee "$results/$name.log" || rc=$?
  if (( rc != 0 )); then
    status=1
    xcrun simctl io "$id" screenshot "$results/$name-failure.png" || true
  fi
  xcrun xcresulttool get test-results summary --path "$bundle" | tee "$results/$name-summary.json" || status=1
  xcrun xcresulttool export attachments --path "$bundle" --output-path "$results/$name-attachments" || true
  xcrun simctl shutdown "$id"
}
run_tests iPhone "$phone" test -only-testing:YuBingTests -only-testing:YuBingUITests/PlaybackUITests
run_tests iPad "$tablet" test-without-building -only-testing:YuBingUITests/TabletPlaybackUITests
if (( status != 0 )); then exit "$status"; fi
python3 - "$results" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
for device, minimum in [('iPhone', 25), ('iPad', 2)]:
    summary = json.loads((root / (device+'-summary.json')).read_text())
    if summary['passedTests'] < minimum or summary['failedTests'] or summary['skippedTests']:
        sys.exit(f'Incomplete simulator test run: {device}')
PY
