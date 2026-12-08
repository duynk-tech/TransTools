import Foundation

/// Developer timing of the quick-translation path: launched with
/// `TRANS_TOOLS_TRANSLATION_PROBE=<file>`, the app times Apple translation a few times after
/// launch and writes one line per attempt to that file. Does nothing without the variable.
@MainActor
enum TranslationProbe {
    static func runIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["TRANS_TOOLS_TRANSLATION_PROBE"], !path.isEmpty else { return }
        #if canImport(Translation)
        guard #available(macOS 15.0, *) else { return }
        Task { @MainActor in
            var lines: [String] = []
            let samples = ["Let's ship the API change after the sprint review.",
                           "Can you share your screen and walk us through the deploy?",
                           "The staging build failed because of a missing environment variable.",
                           "Let's ship the API change after the sprint review."]
            for (delay, label) in [(0.5, "t+0.5s"), (3.0, "t+3.5s")] {
                try? await Task.sleep(for: .seconds(delay))
                for text in samples {
                    let hosted = AppleNativeTranslator.hasHostedSession(from: .english, to: .vietnamese)
                    let start = Date()
                    var outcome: String
                    do {
                        let out = try await withThrowingTaskGroup(of: String.self) { group in
                            group.addTask { try await AppleNativeTranslator.translate(text, from: .english, to: .vietnamese) }
                            group.addTask { try await Task.sleep(for: .seconds(8)); throw CancellationError() }
                            let first = try await group.next() ?? ""
                            group.cancelAll()
                            return first
                        }
                        outcome = "ok \(out.prefix(40))"
                    } catch is CancellationError {
                        outcome = "TIMEOUT 8s"
                    } catch {
                        outcome = "error \(error.localizedDescription)"
                    }
                    let ms = Int(Date().timeIntervalSince(start) * 1000)
                    lines.append("\(label) apple hosted=\(hosted) \(ms) ms \(outcome)")
                }
                let start = Date()
                let quick = (try? await AITranslator.quickTranslateFast("Please review my pull request before lunch.",
                                                                        from: .english, to: .vietnamese, preferInstant: true)) ?? "(failed)"
                lines.append("\(label) quickTranslateFast \(Int(Date().timeIntervalSince(start) * 1000)) ms \(quick.prefix(40))")
            }
            try? lines.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        #endif
    }
}
