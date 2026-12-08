#!/bin/zsh
# Offline regression checks for recognized text, audio pacing, and transcript metrics.
set -eu
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
swiftc Sources/TransTools/SpeechTextReconciler.swift Tests/SpeechTextReconcilerTests/main.swift -o "$test_dir/text-check"
"$test_dir/text-check"
swiftc Sources/TransTools/SpeechAudioPolicy.swift Sources/TransTools/LiveTranslationPacing.swift Tests/SpeechAudioPolicyTests/main.swift -o "$test_dir/audio-check"
"$test_dir/audio-check"
python3 -m unittest discover -s Tests -p 'test_meeting_stream_metrics.py'
