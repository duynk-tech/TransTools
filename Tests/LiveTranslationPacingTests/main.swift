import Foundation
func check(_ result: Bool, _ message: String) {
    precondition(result, message)
}
check(LiveTranslationPacing.balanced.ready(text: "We should", quiet: 0.18, elapsed: 0.18), "Balanced translates short fragments promptly")
check(!LiveTranslationPacing.balanced.ready(text: "We should", quiet: 0.12, elapsed: 0.12), "Short fragment still gets a brief context pause")
check(LiveTranslationPacing.balanced.ready(text: "Yes.", quiet: 0.12, elapsed: 0.12), "Complete short answer translates quickly")
check(LiveTranslationPacing.balanced.ready(text: "We should meet tomorrow", quiet: 0.12, elapsed: 0.12), "Balanced clause translates promptly")
check(LiveTranslationPacing.contextual.ready(text: "We should meet tomorrow", quiet: 0.45, elapsed: 0.45), "Contextual mode retains a longer pause")
check(LiveTranslationPacing.contextual.ready(text: "We should meet tomorrow", quiet: 0.1, elapsed: 1.0), "Continuous speech remains bounded")
check(LiveTranslationPacing.balanced.ready(text: "你好。", quiet: 0.12, elapsed: 0.12), "CJK sentence boundary")
print("Pacing checks passed")
