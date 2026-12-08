#!/bin/zsh
# Speech → translation check for the iPhone app "Trans Tools" (Dịch hội thoại).
# Compiles the app's Core pipeline for macOS, makes English/Japanese/Chinese speech with
# `say`, and feeds each file through the same LiveTranslationPipeline at real-time pace.
# Needs macOS 26+ with the en/ja/zh speech models and en/ja/zh-Hans → vi translation packs.
#
#   scripts/ios-voice-pipeline-check/run.sh [work dir]
set -euo pipefail
ROOT=${0:A:h:h:h}
WORK=${1:-${TMPDIR:-/tmp}/transtools-ios-pipeline-check}
mkdir -p "$WORK"

swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 \
  "$ROOT/scripts/ios-voice-pipeline-check/main.swift" \
  "$ROOT"/Sources/TransToolsiOS/Core/*.swift \
  "$ROOT/Sources/TransToolsiOS/App/AudioIO.swift" \
  -o "$WORK/pipeline-check"

speak() { # voice, file, text
  say -v "$1" -o "$WORK/$2.aiff" "$3"
  afconvert -f WAVE -d LEI16@16000 -c 1 "$WORK/$2.aiff" "$WORK/$2.wav"
}
speak "Samantha" en "Excuse me, where is the nearest train station? I would like to buy two tickets to Tokyo, please."
speak "Kyoko"    ja "すみません、駅はどこですか。東京までの切符を二枚買いたいです。"
speak "Tingting" zh "你好，请问附近有好吃的餐厅吗？我们想吃越南河粉。"

# Three sentences with pauses, read aloud between them (the "second sentence" case).
say -v Samantha -o "$WORK/en3.aiff" "Excuse me, where is the nearest train station? [[slnc 6500]] I would like to buy two tickets to Tokyo. [[slnc 6500]] How much does it cost?"
afconvert -f WAVE -d LEI16@16000 -c 1 "$WORK/en3.aiff" "$WORK/en3.wav"

# Two-way conversations: guest and Vietnamese sentences alternating with 1.5 s pauses.
concat() { # output, inputs… (16 kHz mono 16-bit WAVs, joined with 1.5 s of silence)
  python3 -I - "$@" <<'PY'
import sys, wave
out, *ins = sys.argv[1:]
with wave.open(out, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
    for path in ins:
        with wave.open(path) as r: w.writeframes(r.readframes(r.getnframes()))
        w.writeframes(b"\0\0" * 24000)
PY
}
speak "Linh"     vi1 "Anh đi thẳng khoảng năm phút là tới."
# Apple's Vietnamese model fails outright on this synthetic sentence: the session must go on.
speak "Linh"     vicrash "Ga tàu ở phía bên kia đường, anh đi thẳng khoảng năm phút."
speak "Samantha" en2 "Thank you. How much is a ticket?"
speak "Linh"     vi2 "Khoảng ba nghìn yên một vé."
speak "Kyoko"    ja2 "ありがとうございます。"
speak "Tingting" zh2 "谢谢，多少钱？"
speak "Linh"     vi3 "Một trăm nghìn đồng."
concat "$WORK/conv-en.wav" "$WORK/en.wav" "$WORK/vi1.wav" "$WORK/en2.wav" "$WORK/vi2.wav"
concat "$WORK/conv-ja.wav" "$WORK/ja.wav" "$WORK/vi1.wav" "$WORK/ja2.wav"
concat "$WORK/conv-zh.wav" "$WORK/zh.wav" "$WORK/vi3.wav" "$WORK/zh2.wav"
concat "$WORK/conv-crash.wav" "$WORK/en2.wav" "$WORK/vicrash.wav" "$WORK/vi2.wav" "$WORK/en2.wav"

# One-word replies, which give the language model little to go on.
speak "Samantha" s_en1 "Do you have a table for two?"
speak "Linh"     s_vi1 "Có ạ."
speak "Samantha" s_en2 "OK."
speak "Linh"     s_vi2 "Mời anh ngồi bên này."
speak "Samantha" s_en3 "Yes, thank you."
speak "Linh"     s_vi3 "Vâng."
speak "Kyoko"    s_ja1 "はい。"
speak "Linh"     s_vi4 "Được."
speak "Tingting" s_zh1 "好的。"
speak "Linh"     s_vi5 "Cảm ơn."
concat "$WORK/short-en.wav" "$WORK/s_en1.wav" "$WORK/s_vi1.wav" "$WORK/s_en2.wav" "$WORK/s_vi2.wav" "$WORK/s_en3.wav" "$WORK/s_vi3.wav"
concat "$WORK/short-ja.wav" "$WORK/s_ja1.wav" "$WORK/s_vi4.wav" "$WORK/s_ja1.wav" "$WORK/s_vi5.wav"
concat "$WORK/short-zh.wav" "$WORK/s_zh1.wav" "$WORK/s_vi5.wav" "$WORK/s_zh1.wav" "$WORK/s_vi4.wav"

rc=0
"$WORK/pipeline-check" en "$WORK/en.wav" station tickets Tokyo || rc=1
"$WORK/pipeline-check" ja "$WORK/ja.wav" 駅 東京 || rc=1
"$WORK/pipeline-check" zh "$WORK/zh.wav" 餐厅 || rc=1
READ_ALOUD=1 "$WORK/pipeline-check" en "$WORK/en3.wav" station Tokyo cost || rc=1
SPEAKERS=g,m,g,m "$WORK/pipeline-check" en+vi "$WORK/conv-en.wav" station ticket || rc=1
SPEAKERS=g,m,g "$WORK/pipeline-check" ja+vi "$WORK/conv-ja.wav" 駅 || rc=1
SPEAKERS=g,m,g "$WORK/pipeline-check" zh+vi "$WORK/conv-zh.wav" 餐厅 || rc=1
SPEAKERS=g,m,g "$WORK/pipeline-check" en+vi "$WORK/conv-crash.wav" ticket || rc=1
SPEAKERS=g,m,g,m,g,m "$WORK/pipeline-check" en+vi "$WORK/short-en.wav" table || rc=1
SPEAKERS=g,m,g,m "$WORK/pipeline-check" ja+vi "$WORK/short-ja.wav" || rc=1
SPEAKERS=g,m,g,m "$WORK/pipeline-check" zh+vi "$WORK/short-zh.wav" || rc=1
exit $rc
