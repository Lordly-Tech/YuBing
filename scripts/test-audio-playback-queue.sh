#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d -t yubing-audio-playback-queue)"
binary="$scratch/queue-tests"
trap 'rm -f "$binary" && rmdir "$scratch"' EXIT

xcrun swiftc -swift-version 5 -o "$binary" \
  "$root/apple/Services/AppLocalization.swift" \
  "$root/apple/Models/LibraryItem.swift" \
  "$root/apple/Services/AudioPlaybackQueue.swift" \
  "$root/scripts/test-audio-playback-queue.swift"
"$binary"
