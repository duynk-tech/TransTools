#!/bin/zsh
# Camera translation check for the iPhone app: compiles the app's Core for macOS, draws a
# Japanese menu, a Chinese sign and an English notice, and runs text recognition +
# offline translation on each. Needs macOS 26+ with en/ja/zh-Hans → vi translation packs.
#
#   scripts/ios-camera-translate-check/run.sh [work dir]
set -euo pipefail
ROOT=${0:A:h:h:h}
WORK=${1:-${TMPDIR:-/tmp}/transtools-camera-check}
mkdir -p "$WORK"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 \
  "$ROOT/scripts/ios-camera-translate-check/main.swift" \
  "$ROOT"/Sources/TransToolsiOS/Core/*.swift \
  "$ROOT/Sources/TransToolsiOS/App/AudioIO.swift" \
  -o "$WORK/camera-check"
"$WORK/camera-check"
