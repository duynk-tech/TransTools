import XCTest
@testable import TransTools

/// Accuracy on the sample set (SC-002, SC-003, SC-004; quickstart step 2). Skipped unless
/// `TRANS_TOOLS_WRITING_EVAL` is `spelling`, `onDevice` or `ai`, because the model layers
/// need Apple Intelligence or a configured AI connection and take a while.
@MainActor
final class WritingEvalTests: XCTestCase {
    private struct Samples: Decodable {
        struct Expected: Decodable { let original: String; let replacement: String; let kind: String }
        struct Mistake: Decodable { let text: String; let expected: [Expected] }
        struct Protected: Decodable { let text: String; let spans: [String] }
        let mistakes: [Mistake]
        let correct: [String]
        let protected: [Protected]
    }

    private enum Mode: String { case spelling, onDevice, ai }

    private func check(_ text: String, mode: Mode) async throws -> [Suggestion] {
        var set = SuggestionSet(text: text)
        set.merge(SpellingChecker.check(text))
        switch mode {
        case .spelling:
            break
        case .onDevice:
            let chunk = WritingTextChunk(text: text, offset: 0)
            if let reply = try await OnDeviceWritingChecker.check(text) {
                set.merge(AIWritingChecker.suggestions(from: reply.issues, chunk: chunk, source: .onDeviceModel, dictionary: []))
            }
        case .ai:
            set.merge(try await AIWritingChecker.check(WritingTextChunk(text: text, offset: 0), dictionary: []).suggestions)
        }
        return set.suggestions
    }

    /// stderr is unbuffered, so the per-sentence lines survive a failing run.
    private func print(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }

    func testSampleSetAccuracy() async throws {
        guard let raw = ProcessInfo.processInfo.environment["TRANS_TOOLS_WRITING_EVAL"], let mode = Mode(rawValue: raw) else {
            throw XCTSkip("Set TRANS_TOOLS_WRITING_EVAL=spelling|onDevice|ai to run the sample set.")
        }
        if mode == .onDevice, !AppleOnDeviceModel.isAvailable { throw XCTSkip("Apple Intelligence is not available.") }
        if mode == .ai, case .locked(let reason) = AIRouter.availability(for: .quick) { throw XCTSkip(reason) }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/writing-samples.json")
        let samples = try JSONDecoder().decode(Samples.self, from: Data(contentsOf: url))

        var expected = 0, found = 0
        for sample in samples.mistakes {
            let suggestions = try await check(sample.text, mode: mode)
            let ns = sample.text as NSString
            var hits = 0
            for item in sample.expected {
                let range = ns.range(of: item.original)
                if suggestions.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) { hits += 1 }
            }
            expected += sample.expected.count
            found += hits
            print("[\(hits)/\(sample.expected.count)] \(sample.text) → \(suggestions.map { "\($0.original)→\($0.replacement) [\($0.kind.rawValue)]" })")
        }

        var falseAlarms = 0
        for text in samples.correct {
            let suggestions = try await check(text, mode: mode)
            if !suggestions.isEmpty {
                falseAlarms += 1
                print("[false alarm] \(text) → \(suggestions.map { "\($0.original)→\($0.replacement) [\($0.kind.rawValue)]" })")
            }
        }

        var touched = 0
        for sample in samples.protected {
            let suggestions = try await check(sample.text, mode: mode)
            let ns = sample.text as NSString
            for span in sample.spans {
                let range = ns.range(of: span)
                if suggestions.contains(where: { NSIntersectionRange($0.range, range).length > 0 }) {
                    touched += 1
                    print("[protected touched] \(span) in \(sample.text)")
                }
            }
        }

        let recall = Double(found) / Double(max(expected, 1))
        let falseRate = Double(falseAlarms) / Double(max(samples.correct.count, 1))
        print(String(format: "WRITING EVAL %@: recall %.0f%% (%d/%d), false alarms %.0f%% (%d/%d), protected touched %d",
                     mode.rawValue, recall * 100, found, expected, falseRate * 100, falseAlarms, samples.correct.count, touched))

        switch mode {
        case .spelling: break
        case .onDevice: XCTAssertGreaterThanOrEqual(recall, 0.60, "SC-002 on-device")
        case .ai: XCTAssertGreaterThanOrEqual(recall, 0.85, "SC-002 with AI")
        }
        XCTAssertLessThan(falseRate, 0.10, "SC-003")
        XCTAssertEqual(touched, 0, "SC-004")
    }
}
