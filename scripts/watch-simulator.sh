#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$RUNNER_TEMP/shots"
command -v xcodegen >/dev/null || brew install xcodegen
cd apple
cat > standalone.yml <<'YAML'
name: Standalone
settings:
  base:
    SWIFT_VERSION: '5.0'
    SWIFT_STRICT_CONCURRENCY: minimal
    MARKETING_VERSION: '2027.1.1'
    CURRENT_PROJECT_VERSION: '180'
targets:
YAML
sed -n '/^  YuBingWatch:$/,/^  YuBingTests:$/p' project.yml | sed '$d' >> standalone.yml
cat >> standalone.yml <<'YAML'
  WatchUI:
    type: bundle.ui-testing
    platform: watchOS
    sources: [Tests/WatchUI]
    dependencies:
      - target: YuBingWatch
    settings:
      base:
        WATCHOS_DEPLOYMENT_TARGET: '11.0'
        PRODUCT_BUNDLE_IDENTIFIER: top.lordly.yubing.watchuitests
        GENERATE_INFOPLIST_FILE: true
        TEST_TARGET_NAME: YuBingWatch
schemes:
  Standalone:
    build:
      targets:
        YuBingWatch: all
        WatchUI: [test]
    test:
      config: Debug
      targets: [WatchUI]
YAML
cat > Sources/WatchApp/Probe.swift <<'SWIFT'
import AVFoundation
@MainActor func probeFormats() async {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OfflineMusic")
    let output = dir.appendingPathComponent("probe.log")
    var log = ""
    for name in ["15.m4a", "13.m4a", "original.flac", "hires.flac", "10.m4a"] {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            let player = try AVAudioPlayer(contentsOf: dir.appendingPathComponent(name))
            let active = await withCheckedContinuation { c in session.activate(options: []) { ok, _ in c.resume(returning: ok) } }
            let start = player.play()
            try await Task.sleep(for: .milliseconds(1050))
            player.pause()
            let elapsed = player.currentTime
            player.currentTime = 42
            let resume = player.play()
            try await Task.sleep(for: .milliseconds(1050))
            let end = player.currentTime
            player.stop()
            log += "\(name) active=\(active) codec=\(player.format) start=\(start) elapsed=\(elapsed) resume=\(resume) seek=\(end) duration=\(player.duration)\n"
        } catch { log += "\(name) error=\(error)\n" }
        try? log.write(to: output, atomically: true, encoding: .utf8)
    }
}
SWIFT
sed -i '' 's/connectivity.activate()/connectivity.activate(); if CommandLine.arguments.contains("-probe") { await probeFormats() }/' Sources/WatchApp/YuBingWatchApp.swift
xcodegen generate --spec standalone.yml
args=(-project Standalone.xcodeproj -scheme Standalone -configuration Debug CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" -derivedDataPath "$RUNNER_TEMP/dd")
xcodebuild build-for-testing "${args[@]}" -destination 'generic/platform=watchOS Simulator' -quiet
python3 ../scripts/watch-sample.py "$RUNNER_TEMP"
app="$RUNNER_TEMP/dd/Build/Products/Debug-watchsimulator/YuBing Watch.app"
plutil -p "$app/Info.plist"
id=''
cleanup() {
  if [[ -n "$id" ]]; then xcrun simctl shutdown "$id" || true; xcrun simctl delete "$id" || true; fi
}
trap cleanup EXIT
failed=0
for model in 11-46mm; do
  id=$(xcrun simctl create "W$model" "com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-$model" com.apple.CoreSimulator.SimRuntime.watchOS-27-2)
  xcrun simctl bootstatus "$id" -b > /dev/null
  xcrun simctl install "$id" "$app"
  bundle=top.lordly.yubing.watchkitapp
  root="$(xcrun simctl get_app_container "$id" "$bundle" data)/Library/Application Support/OfflineMusic"
  mkdir -p "$root"
  cp "$RUNNER_TEMP/music/"* "$root/"
  cp "$RUNNER_TEMP/library/5.flac" "$root/original.flac"
  cp "$RUNNER_TEMP/library/1.flac" "$root/hires.flac"
  xcrun simctl launch "$id" "$bundle" -probe -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
  sleep 24
  cat "$root/probe.log"
  xcrun simctl io "$id" screenshot "$RUNNER_TEMP/shots/$model-start.png"
  xcodebuild test-without-building "${args[@]}" -destination "platform=watchOS Simulator,id=$id" -parallel-testing-enabled NO -resultBundlePath "$RUNNER_TEMP/$model.xcresult" || failed=1
  xcrun xcresulttool export attachments --path "$RUNNER_TEMP/$model.xcresult" --output-path "$RUNNER_TEMP/$model-out" || true
  mkdir -p "$RUNNER_TEMP/shots/$model"
  cp "$RUNNER_TEMP/$model-out/"*.png "$RUNNER_TEMP/$model-out/manifest.json" "$RUNNER_TEMP/shots/$model/" || true
  cleanup
  id=''
done
exit "$failed"
