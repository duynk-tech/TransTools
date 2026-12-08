import AVFoundation
import Foundation

/// Feeds audio files through the iPhone app's `LiveTranslationPipeline` (same sources,
/// compiled for macOS) at real-time pace, like the microphone does, and prints what the
/// screen would show: live partials, committed lines and their Vietnamese translations.
///
/// Usage: pipeline-check <en|ja|zh> <audio file> [expected keyword …]
///        pipeline-check <en|ja|zh>+vi <audio file> [expected keyword …]   (two-way)
///        SPEAKERS=g,m,g checks who said each committed line (g = guest, m = me).
@main
struct PipelineCheck {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let args = CommandLine.arguments
        let twoWay = args.count >= 2 && args[1].hasSuffix("+vi")
        guard args.count >= 3, let language = language(String(args[1].prefix(2))) else {
            print("usage: pipeline-check <en|ja|zh>[+vi] <audio file> [expected keywords…]")
            exit(2)
        }
        let url = URL(fileURLWithPath: args[2])
        let keywords = Array(args.dropFirst(3))
        do {
            let mode: ListeningMode = twoWay ? .twoWay(guest: language) : .oneWay(.guest(language))
            let ok = try await run(mode: mode, url: url, keywords: keywords)
            exit(ok ? 0 : 1)
        } catch {
            print("FAIL: \(LiveTranslationPipeline.describe(error))")
            exit(1)
        }
    }

    static func language(_ code: String) -> ConversationLanguage? {
        ["en": .english, "ja": .japanese, "zh": .chinese][code]
    }

    @MainActor
    static func run(mode: ListeningMode, url: URL, keywords: [String]) async throws -> Bool {
        let title = mode.sides.map { $0.pair.label }.joined(separator: " + ")
        print("== \(title)  (\(url.lastPathComponent))")

        // Offline packs, exactly as the app's “Gói ngôn ngữ” screen checks them.
        let translator = OfflineTranslator()
        for side in mode.sides {
            let language = side.pair.source
            var speech = await SpeechPacks.status(language)
            if speech == .notDownloaded {
                print("   speech pack \(language.displayName): not on this Mac, downloading…")
                try await SpeechPacks.install(language) { _ in }
                speech = await SpeechPacks.status(language)
            }
            let translation = await TranslationPacks.status(side.pair)
            print("   speech pack \(language.displayName): \(speech.label) · translation pack \(side.pair.label): \(translation.label)")
            guard speech.isReady, translation.isReady else { return false }
            await translator.prewarm(side.pair)
        }
        await RecognizerPrewarm.prewarm(mode)
        let pipeline = LiveTranslationPipeline(mode: mode, translator: translator)
        let start = Date()
        func stamp() -> String { String(format: "%5.2fs", Date().timeIntervalSince(start)) }
        // READ_ALOUD=1: read each translation aloud and mute the "mic" meanwhile, exactly
        // like the app (SpeechOutput + MicrophoneCapture's gate, which zeroes the audio).
        let readAloud = ProcessInfo.processInfo.environment["READ_ALOUD"] == "1"
        let reader = SpeechOutput()
        let gate = AudioGate()
        var mutedChunks = 0
        reader.onSpeakingChanged = { speaking in
            gate.muted = speaking
            print("   [\(stamp())] 🔈 read-aloud \(speaking ? "started → mic muted" : "ended → mic open")")
        }
        pipeline.onSegmentTranslated = { segment in
            let who = segment.speaker == .guest ? "👤 khách" : "🙋 tôi"
            print("   [\(stamp())] ✅ \(who): \(segment.original)\n              → \(segment.translation ?? "")")
            if readAloud, let text = segment.translation {
                reader.speak(text, language: pipeline.side(for: segment.speaker).pair.target)
            }
        }
        try pipeline.begin()

        // Watch what the live area would show.
        var partialUpdates = 0
        var previewUpdates = 0
        let watcher = Task { @MainActor in
            var lastPartial = "", lastPreview = ""
            while !Task.isCancelled {
                if pipeline.partialOriginal != lastPartial {
                    lastPartial = pipeline.partialOriginal
                    let who = pipeline.partialSpeaker == .guest ? "khách" : "tôi"
                    if !lastPartial.isEmpty { partialUpdates += 1; print("   [\(stamp())] … (\(who)) \(lastPartial)") }
                }
                if pipeline.partialTranslation != lastPreview {
                    lastPreview = pipeline.partialTranslation
                    if !lastPreview.isEmpty { previewUpdates += 1; print("   [\(stamp())]   ≈ \(lastPreview)") }
                }
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }

        // Real-time feed in 4096-frame chunks, like the microphone tap.
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let chunk: AVAudioFrameCount = 4096
        while file.framePosition < file.length {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { break }
            try file.read(into: buffer, frameCount: chunk)
            if buffer.frameLength == 0 { break }
            if gate.muted { buffer.silence(); mutedChunks += 1 }
            pipeline.append(buffer)
            try await Task.sleep(nanoseconds: UInt64(Double(buffer.frameLength) / format.sampleRate * 1_000_000_000))
        }
        let audioEnd = Date()
        print("   [\(stamp())] ⏹ audio ended (\(String(format: "%.1f", Double(file.length) / format.sampleRate)) s) — releasing mic")
        await pipeline.end()
        watcher.cancel()
        if readAloud {
            while reader.isSpeaking { try? await Task.sleep(nanoseconds: 100_000_000) }
            print("   read-aloud finished; mic muted for \(mutedChunks) chunks; gate now \(gate.muted ? "MUTED (bug)" : "open")")
            if gate.muted { return false }
        }
        let tail = Date().timeIntervalSince(audioEnd)

        let original = pipeline.segments.map(\.original).joined(separator: " ")
        let vietnamese = pipeline.segments.compactMap(\.translation).joined(separator: " ")
        print("   original : \(original)")
        print("   tiếng Việt: \(vietnamese)")
        print(String(format: "   partial updates %d · live previews %d · segments %d · stop→all translated %.2fs",
                     partialUpdates, previewUpdates, pipeline.segments.count, tail))
        if let error = pipeline.lastError { print("   error: \(error)") }

        let missing = keywords.filter { !original.localizedCaseInsensitiveContains($0) }
        var ok = !vietnamese.isEmpty && pipeline.segments.allSatisfy { $0.translation != nil } && missing.isEmpty
        var speakerNote = ""
        if let expected = ProcessInfo.processInfo.environment["SPEAKERS"], !expected.isEmpty {
            // Consecutive lines by the same person count as one turn.
            var turns: [String] = []
            for segment in pipeline.segments {
                let tag = segment.speaker == .guest ? "g" : "m"
                if turns.last != tag { turns.append(tag) }
            }
            let got = turns.joined(separator: ",")
            speakerNote = " · speakers \(got) (expected \(expected))"
            if got != expected { ok = false }
        }
        print((ok ? "   PASS" : "   FAIL") + speakerNote + (missing.isEmpty ? "" : " — missing keywords: \(missing.joined(separator: ", "))"))
        return ok
    }
}
