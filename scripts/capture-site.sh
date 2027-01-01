#!/usr/bin/env bash
set -euo pipefail
id=""
if [[ $1 == tablet ]]; then
    kinds=$(xcrun simctl list devicetypes -j | python3 -c 'import json,sys
models = json.load(sys.stdin)["devicetypes"]
for category in ["iPad Pro 13", "iPad Pro", "iPad Air", "iPad"]:
    for item in reversed(models):
        if item["name"].startswith(category): print(item["identifier"])')
else
    kinds=com.apple.CoreSimulator.SimDeviceType.iPhone-15-Pro-Max
fi
for kind in $kinds; do
    if id=$(xcrun simctl create "YuBing $1" "$kind" com.apple.CoreSimulator.SimRuntime.iOS-27-2); then
        echo "Selected $kind"
        break
    fi
done
[[ -n $id ]]
trap 'xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id"' EXIT
xcrun simctl bootstatus "$id" -b > /dev/null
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
