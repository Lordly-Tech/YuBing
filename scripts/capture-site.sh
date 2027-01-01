#!/usr/bin/env bash
set -euo pipefail
runtime=iOS-27-2
case "$1" in
  phone) model=iPhone-15-Pro ;;
  duo) model=iPhone-Duo; runtime=iOS-27-2-iPhone19-4 ;;
  tablet) model=iPad-Pro-13-inch-M4-8GB ;;
esac
echo "Creating $model"
id=$(xcrun simctl create "YuBing $1" "com.apple.CoreSimulator.SimDeviceType.$model" "com.apple.CoreSimulator.SimRuntime.$runtime")
trap 'xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id"' EXIT
xcrun simctl bootstatus "$id" -b > /dev/null || exit 1
xcrun simctl status_bar "$id" override --time '9:41' --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl ui "$id" appearance dark
xcrun simctl install "$id" "$RUNNER_TEMP/derived/Build/Products/Debug-iphonesimulator/YuBing.app"
root="$(xcrun simctl get_app_container "$id" top.lordly.yubing data)/Documents/YuBing Library"
mkdir -p "$root" "$RUNNER_TEMP/screens"
cp "$RUNNER_TEMP/library/"* "$root/"
status=0
xcodebuild test-without-building -project apple/YuBing.xcodeproj -scheme YuBing -destination "platform=iOS Simulator,id=$id,arch=$(uname -m)" CODE_SIGNING_ALLOWED=NO -configuration Debug -parallel-testing-enabled NO -derivedDataPath "$RUNNER_TEMP/derived" -only-testing:YuBingUITests/SiteCapture -resultBundlePath "$RUNNER_TEMP/$1.xcresult" || status=$?
xcrun xcresulttool export attachments --path "$RUNNER_TEMP/$1.xcresult" --output-path "$RUNNER_TEMP/$1-out"
find "$RUNNER_TEMP/$1-out" -iname '*.png' -exec cp {} "$RUNNER_TEMP/screens/" \;
exit "$status"
