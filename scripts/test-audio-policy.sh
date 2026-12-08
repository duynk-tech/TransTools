#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
swiftc Sources/TransTools/LiveTranslationPacing.swift Sources/TransTools/SpeechAudioPolicy.swift Tests/SpeechAudioPolicyTests/main.swift -o "$test_dir/policy"
"$test_dir/policy"
swiftc Sources/TransTools/Theme.swift Sources/TransTools/AudioLevelMeter.swift Tests/AudioLevelMeterTests/main.swift -o "$test_dir/rms"
"$test_dir/rms"
