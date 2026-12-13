#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${RUNNER_TEMP:=${TMPDIR:-/tmp}}"
results="$RUNNER_TEMP/YuBing-results"
mkdir -p "$results"
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-18-6"
devices = json.load(sys.stdin)["devices"].get(runtime, [])
for name in ("iPhone 15 Pro Max", "iPhone 16 Pro Max"):
    for device in devices:
        if device["name"] == name:
            print(device["udid"])
            sys.exit()
sys.exit("An iOS 18.6 iPhone simulator is required.")
')
project=( -project apple/YuBing.xcodeproj -scheme YuBing -destination "platform=iOS Simulator,id=$device" CODE_SIGNING_ALLOWED=NO )
xcrun simctl bootstatus "$device" -b
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcodebuild build "${project[@]}" -configuration Release -derivedDataPath "$RUNNER_TEMP/YuBing-iOS18-release" -quiet
app="$RUNNER_TEMP/YuBing-iOS18-release/Build/Products/Release-iphonesimulator/YuBing.app"
test "$(/usr/libexec/PlistBuddy -c 'Print MinimumOSVersion' "$app/Info.plist")" = 18.0
xcrun simctl install "$device" "$app"
launch_result=$(xcrun simctl launch "$device" top.lordly.yubing)
echo "$launch_result"
app_pid=${launch_result##*: }
sleep 4
xcrun simctl spawn "$device" launchctl list | awk -v pid="$app_pid" '$1 == pid { running = 1 } END { exit !running }'
xcrun simctl terminate "$device" top.lordly.yubing

echo 'Release build installed and launched on iOS 18.6.'
xcodebuild test "${project[@]}" -configuration Debug -parallel-testing-enabled NO \
  -derivedDataPath "$RUNNER_TEMP/YuBing-iOS18-test" -resultBundlePath "$results/Tests.xcresult" -quiet
xcrun xcresulttool export attachments --path "$results/Tests.xcresult" --output-path "$results/attachments" || true
