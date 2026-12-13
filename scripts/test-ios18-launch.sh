#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
derived_path="$RUNNER_TEMP/YuBing-iOS18"
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
runtime = "com.apple.CoreSimulator.SimRuntime.iOS-18-6"
for device in json.load(sys.stdin)["devices"].get(runtime, []):
    if device["name"] == "iPhone 16 Pro Max":
        print(device["udid"])
        break
else:
    sys.exit("The iOS 18.6 iPhone simulator is unavailable.")
')

xcrun simctl boot "$device"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcodebuild build \
  -project apple/YuBing.xcodeproj \
  -scheme YuBing \
  -configuration Release \
  -destination "platform=iOS Simulator,id=$device" \
  -derivedDataPath "$derived_path" \
  CODE_SIGNING_ALLOWED=NO \
  -quiet

xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$derived_path/Build/Products/Release-iphonesimulator/YuBing.app"
launch_result=$(xcrun simctl launch "$device" top.lordly.yubing)
echo "$launch_result"
app_pid=${launch_result##*: }
sleep 5
xcrun simctl spawn "$device" launchctl list | awk -v pid="$app_pid" '
    $1 == pid { running = 1 }
    END { exit !running }
'
echo "YuBing installed and remained running on iOS 18.6."
