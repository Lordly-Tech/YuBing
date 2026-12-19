#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${RUNNER_TEMP:=${TMPDIR:-/tmp}}"
results="$RUNNER_TEMP/YuBing-results"
mkdir -p "$results"
runtime=com.apple.CoreSimulator.SimRuntime.iOS-18-6
readarray_output=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime = sys.argv[1]
devices = json.load(sys.stdin)["devices"].get(runtime, [])
phones = [d for d in devices if d["name"].startswith("iPhone")]
for name in ("iPhone 15 Pro Max", "iPhone 16 Pro Max"):
    found = next((d for d in phones if d["name"] == name), None)
    if found:
        phones = [found]
        break
if not phones:
    sys.exit("An iOS 18.6 iPhone simulator is required.")
print(phones[0]["udid"])
print(next((d["udid"] for d in devices if d["name"].startswith("iPad")), ""))
' "$runtime")
phone=$(printf '%s\n' "$readarray_output" | sed -n '1p')
tablet=$(printf '%s\n' "$readarray_output" | sed -n '2p')
created_phone=false
if ! xcrun simctl list devices available | grep -F "iPhone 15 Pro Max ($phone)" >/dev/null; then
  if custom_phone=$(xcrun simctl create 'YuBing iPhone 15 Pro Max' 'com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro-Max' "$runtime"); then
    phone="$custom_phone"
    created_phone=true
  fi
fi
created_tablet=false
cleanup() {
  xcrun simctl shutdown "$phone" >/dev/null 2>&1 || true
  if [[ "$created_phone" == true ]]; then xcrun simctl delete "$phone" || true; fi
  if [[ -n "$tablet" ]]; then
    xcrun simctl shutdown "$tablet" >/dev/null 2>&1 || true
    if [[ "$created_tablet" == true ]]; then xcrun simctl delete "$tablet" || true; fi
  fi
}
trap cleanup EXIT
if [[ -z "$tablet" ]]; then
  tablet=$(xcrun simctl create 'YuBing iPad 18.6' 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M4' "$runtime")
  created_tablet=true
fi

project=( -project apple/YuBing.xcodeproj -scheme YuBing CODE_SIGNING_ALLOWED=NO )
phone_destination="platform=iOS Simulator,id=$phone,arch=$(uname -m)"
tablet_destination="platform=iOS Simulator,id=$tablet,arch=$(uname -m)"
xcrun simctl bootstatus "$phone" -b
xcodebuild build "${project[@]}" -destination "$phone_destination" -configuration Release -derivedDataPath "$RUNNER_TEMP/YuBing-iOS18-release" -quiet
app="$RUNNER_TEMP/YuBing-iOS18-release/Build/Products/Release-iphonesimulator/YuBing.app"
test "$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$app/Info.plist")" = 18.0

smoke_launch() {
  local device="$1" family="$2" launch_result app_pid
  xcrun simctl install "$device" "$app" || return $?
  launch_result=$(xcrun simctl launch "$device" top.lordly.yubing) || return $?
  echo "$launch_result"
  app_pid=${launch_result##*: }
  [[ "$app_pid" =~ ^[0-9]+$ ]] || {
    echo "Could not read the launched app process ID on $family." >&2
    return 1
  }
  sleep 4
  xcrun simctl spawn "$device" launchctl list \
    | awk -v pid="$app_pid" '$1 == pid { running = 1 } END { exit !running }' \
    || return $?
  xcrun simctl io "$device" screenshot "$results/Release-$family.png" || return $?
  xcrun simctl terminate "$device" top.lordly.yubing || return $?
  echo "Release build installed and launched on $family with iOS 18.6."
}

smoke_launch "$phone" iPhone
test_status=0
xcodebuild test "${project[@]}" -destination "$phone_destination" -configuration Debug -parallel-testing-enabled NO \
  -only-testing:YuBingTests -only-testing:YuBingUITests/PlaybackUITests \
  -derivedDataPath "$RUNNER_TEMP/YuBing-iOS18-test" \
  -resultBundlePath "$results/Tests.xcresult" -quiet \
  > "$results/xcodebuild-test.log" 2>&1 || test_status=$?
tail -n 120 "$results/xcodebuild-test.log"
if (( test_status != 0 )); then
  xcrun simctl io "$phone" screenshot "$results/Failure.png" || true
  xcrun simctl spawn "$phone" log show --last 5m --style compact \
    --predicate 'process == "YuBing"' > "$results/app.log" 2>&1 || true
  grep -E 'Fatal error:|Terminating app|Assertion failed' "$results/app.log" | tail -n 10 || true
  find "$HOME/Library/Logs/DiagnosticReports" -name 'YuBing-*.ips' -mmin -15 \
    -exec cp {} "$results/" \; || true
fi

# Keep actionable diagnostics even when xcodebuild test exits with a failure.
xcrun xcresulttool get test-results summary \
  --path "$results/Tests.xcresult" \
  > "$results/test-summary.json" || true
xcrun xcresulttool get test-results tests \
  --path "$results/Tests.xcresult" \
  > "$results/test-details.json" || true
xcrun xcresulttool export attachments \
  --path "$results/Tests.xcresult" \
  --output-path "$results/attachments" || true
if [[ -f "$results/test-summary.json" ]]; then
  cat "$results/test-summary.json"
fi
if [[ -f "$results/test-details.json" ]]; then
  cat "$results/test-details.json"
fi

xcrun simctl shutdown "$phone"
xcrun simctl bootstatus "$tablet" -b
tablet_status=0
smoke_launch "$tablet" iPad || tablet_status=$?
if (( tablet_status == 0 )); then
  xcodebuild test-without-building "${project[@]}" -destination "$tablet_destination" \
    -configuration Debug -parallel-testing-enabled NO \
    -only-testing:YuBingUITests/TabletPlaybackUITests \
    -derivedDataPath "$RUNNER_TEMP/YuBing-iOS18-test" \
    -resultBundlePath "$results/iPad.xcresult" -quiet \
    > "$results/xcodebuild-ipad.log" 2>&1 || tablet_status=$?
  tail -n 100 "$results/xcodebuild-ipad.log"
  if (( tablet_status != 0 )); then
    xcrun simctl io "$tablet" screenshot "$results/iPad-Failure.png" || true
    xcrun simctl spawn "$tablet" log show --last 5m --style compact \
      --predicate 'process == "YuBing"' > "$results/ipad-app.log" 2>&1 || true
  fi
  xcrun xcresulttool get test-results summary --path "$results/iPad.xcresult" > "$results/ipad-summary.json" || true
  xcrun xcresulttool export attachments --path "$results/iPad.xcresult" --output-path "$results/ipad-attachments" || true
  cat "$results/ipad-summary.json"
fi

if (( test_status != 0 )); then exit "$test_status"; fi
if (( tablet_status != 0 )); then exit "$tablet_status"; fi
python3 - "$results" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
for filename, minimum in [('test-summary.json', 19), ('ipad-summary.json', 1)]:
    summary = json.loads((root / filename).read_text())
    if summary['passedTests'] < minimum or summary['failedTests'] or summary['skippedTests']:
        sys.exit(f'Incomplete simulator test run: {filename}')
PY
