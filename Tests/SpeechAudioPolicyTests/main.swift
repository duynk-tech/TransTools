import Foundation
func check(_ condition: Bool, _ name: String) {
    guard condition else { fatalError(name) }
    print("PASS: \(name)")
}
var gate = SpeechSilenceGate()
for _ in 0..<15 { check(gate.shouldForward(rms: 0, duration: 0.1), "silence hangover preserves context") }
check(!gate.shouldForward(rms: 0, duration: 0.1), "long silence suppressed")
check(gate.shouldForward(rms: 0.001, duration: 0.1), "quiet voice resumes immediately")
check(gate.silentDuration == 0, "voice resets hangover")
check(gate.shouldForward(rms: nil, duration: 0.1), "unknown format fails open")
check(gate.shouldForward(rms: .nan, duration: 0.1), "invalid energy fails open")
var timeline = SpeechAudioTimeline()
timeline.append(duration: 1, endingAt: Date(timeIntervalSince1970: 101))
timeline.append(duration: 1, endingAt: Date(timeIntervalSince1970: 106))
check(timeline.wallTime(at: 0.5, fallback: 0) == 100.5, "first word capture time")
check(timeline.wallTime(at: 1.5, fallback: 0) == 105.5, "word after silence keeps actual time")
check(timeline.duration == 2, "compacted duration excludes silence gap")
check(timeline.spans.count == 2, "silence creates timeline boundary")

check(timeline.wallTime(at: 1, fallback: 0, isEnd: true) == 101, "word end before gap stays before gap")
check(timeline.wallTime(at: 1, fallback: 0) == 105, "word start after gap uses next span")
check(!LiveTranslationPacing.fast.ready(text: "This is a draft sentence", quiet: 0.05, elapsed: 0.05), "draft waits briefly before translation")
check(LiveTranslationPacing.fast.ready(text: "This is a draft sentence", quiet: 0.08, elapsed: 0.08), "fast draft becomes ready promptly")
check(!LiveTranslationPacing.balanced.ready(text: "one two", quiet: 0.12, elapsed: 2), "short fragment retains a brief context pause")
check(LiveTranslationPacing.balanced.ready(text: "one two", quiet: 0.18, elapsed: 2), "short fragment releases after the balanced pause")
check(LiveTranslationPacing.balanced.ready(text: "Done.", quiet: 0.12, elapsed: 0.12), "complete sentence translates after the balanced pause")

let watchdogStart = Date(timeIntervalSince1970: 1000)
var watchdog = SpeechProgressWatchdog()
watchdog.reset(at: watchdogStart)
assert(!watchdog.stalled(at: watchdogStart.addingTimeInterval(60)), "Silence must not restart recognition")
for i in 1...12 { watchdog.audio(rms: 0.02, duration: 0.5, at: watchdogStart.addingTimeInterval(Double(i))) }
assert(watchdog.stalled(at: watchdogStart.addingTimeInterval(12)), "Voiced audio without results must recover")
watchdog.result("Hello", at: watchdogStart.addingTimeInterval(12))
assert(!watchdog.stalled(at: watchdogStart.addingTimeInterval(13)))
for i in 13...24 {
    watchdog.audio(rms: 0.02, duration: 0.5, at: watchdogStart.addingTimeInterval(Double(i)))
    watchdog.result("Hello", at: watchdogStart.addingTimeInterval(Double(i)))
}
assert(watchdog.stalled(at: watchdogStart.addingTimeInterval(24)), "Repeated stale callbacks must not mask a stall")
watchdog.reset(at: watchdogStart)
for i in 1...12 { watchdog.audio(rms: 0.0001, duration: 1, at: watchdogStart.addingTimeInterval(Double(i))) }
assert(!watchdog.stalled(at: watchdogStart.addingTimeInterval(12)), "Low background noise must not trigger recovery")
print("PASS: recognition watchdog silence, progress, repeated results and noise")

watchdog.reset(at: watchdogStart)
for i in 1...12 { watchdog.audio(rms: 0.001, duration: 0.5, at: watchdogStart.addingTimeInterval(Double(i))) }
assert(watchdog.stalled(at: watchdogStart.addingTimeInterval(12)), "Quiet audible speech must trigger recovery too")
print("PASS: quiet speech stalled recovery")

watchdog.reset(at: watchdogStart)
for i in 1...12 { watchdog.audio(rms: nil, duration: 0.5, at: watchdogStart.addingTimeInterval(Double(i))) }
assert(watchdog.stalled(at: watchdogStart.addingTimeInterval(12)), "Unknown audio meter format must not disable stream recovery")
print("PASS: unknown audio format recovery")
