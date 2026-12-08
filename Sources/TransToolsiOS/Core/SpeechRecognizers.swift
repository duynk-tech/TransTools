import Accelerate
import AVFoundation
import Foundation
import NaturalLanguage
import Speech

/// Text coming out of a recogniser while someone speaks, tagged with who said it.
enum RecognitionEvent: Sendable, Equatable {
    /// The words heard so far in the current utterance; they may still change.
    case partial(String, ConversationSpeaker)
    /// A stretch of speech the recogniser will not change any more.
    case final(String, ConversationSpeaker)
}

enum RecognizerError: LocalizedError {
    case notSupported(ConversationLanguage)
    case modelMissing(ConversationLanguage)

    var errorDescription: String? {
        switch self {
        case .notSupported(let language):
            return "Máy này chưa nhận dạng được \(language.inSentence) ngoại tuyến."
        case .modelMissing(let language):
            return "Chưa có gói giọng nói \(language.displayName). Mở “Gói ngôn ngữ” để tải."
        }
    }
}

/// Listens to the microphone and reports what was said (and by whom).
///
/// `feed` is called from the audio thread; events arrive on any thread.
protocol SpeechRecognizing: AnyObject, Sendable {
    func start(onEvent: @escaping @Sendable (RecognitionEvent) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void)
    /// Takes ownership of `buffer` (pass a copy of a tap buffer).
    func feed(_ buffer: AVAudioPCMBuffer)
    /// Lets the recogniser commit the last words, then stops it.
    func finish() async
    /// Stops at once and drops anything not yet committed.
    func cancel()
}

/// What the pipeline listens for.
enum ListeningMode: Hashable, Codable, Sendable {
    /// Only one person speaks (step 1: the guest; or only me).
    case oneWay(ConversationSide)
    /// Both speak; each utterance is assigned to the guest or to me automatically.
    case twoWay(guest: ConversationLanguage)

    var guestLanguage: ConversationLanguage {
        switch self {
        case .oneWay(let side): return side.speaker == .guest ? side.pair.source : side.pair.target
        case .twoWay(let guest): return guest
        }
    }

    func side(for speaker: ConversationSpeaker) -> ConversationSide {
        speaker == .guest ? .guest(guestLanguage) : .me(answering: guestLanguage)
    }

    /// Every side this mode can hear (for pack checks and prewarming).
    var sides: [ConversationSide] {
        switch self {
        case .oneWay(let side): return [side]
        case .twoWay(let guest): return [.guest(guest), .me(answering: guest)]
        }
    }
}

enum RecognizerFactory {
    static func make(for mode: ListeningMode) throws -> any SpeechRecognizing {
        switch mode {
        case .oneWay(let side):
            return SingleLanguageRecognizer(language: side.pair.source, speaker: side.speaker)
        case .twoWay(let guest):
            return TwoWayRecognizer(guest: guest)
        }
    }
}

// MARK: - One analyzer for one language

/// A recognition result with its time span in the fed audio and the recogniser's confidence.
struct TimedResult: Sendable {
    var text: String
    var isFinal: Bool
    var start: Double
    var end: Double
    var confidence: Double?
}

/// `SpeechAnalyzer` with one transcriber module: `SpeechTranscriber` for en/ja/zh,
/// `DictationTranscriber` for Vietnamese (which `SpeechTranscriber` does not support).
///
/// Modelled on the Mac app's `SpeechAnalyzerBackend` (same queue-then-convert feeding), plus
/// what a conversation needs: the model is loaded before the first word (`prewarm`, kept for
/// the process lifetime), the last words are committed on stop, and `finalize(through:)`
/// commits everything up to an utterance boundary on demand.
final class AnalyzerChannel: @unchecked Sendable {
    let language: ConversationLanguage
    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var targetFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var pending: [AVAudioPCMBuffer] = []
    private var setupTask: Task<SpeechAnalyzer?, Never>?
    private var resultsTask: Task<Void, Never>?
    private var closed = false
    /// Seconds of audio fed so far, and where the current analyzer's timeline starts.
    private var fedSeconds = 0.0
    private var offset = 0.0
    private var restarts = 0
    private var onResult: (@Sendable (TimedResult) -> Void)?
    private var onFailure: (@Sendable (Error) -> Void)?
    /// Called after the analyzer failed and was replaced (its partial text is gone).
    var onRestart: (@Sendable () -> Void)?

    /// Apple's Vietnamese model fails outright on some utterances; a fresh analyzer carries
    /// on, so only that utterance is lost.
    static let maxRestarts = 20

    private static let options = SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .processLifetime)

    init(language: ConversationLanguage) {
        self.language = language
    }

    /// Loads the language's model now so the first words of the next turn appear quickly.
    static func prewarm(_ language: ConversationLanguage) async {
        guard let (module, _, format) = try? await makeModule(language) else { return }
        let analyzer = SpeechAnalyzer(modules: [module], options: options)
        try? await analyzer.prepareToAnalyze(in: format)
        await analyzer.cancelAndFinishNow()
    }

    typealias ResultStream = AsyncThrowingStream<TimedResult, Error>

    /// The transcriber module for a language (no analyzer attached).
    static func module(for language: ConversationLanguage) async throws -> any SpeechModule {
        let identifier = Locale(identifier: language.speechLocaleIdentifier)
        switch language.recognizerKind {
        case .speechTranscriber:
            guard SpeechTranscriber.isAvailable,
                  let locale = await SpeechTranscriber.supportedLocale(equivalentTo: identifier)
            else { throw RecognizerError.notSupported(language) }
            return SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                     reportingOptions: [.volatileResults, .fastResults],
                                     attributeOptions: [.audioTimeRange, .transcriptionConfidence])
        case .dictation:
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: identifier)
            else { throw RecognizerError.notSupported(language) }
            return DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
                                        reportingOptions: [.volatileResults, .frequentFinalization],
                                        attributeOptions: [.audioTimeRange, .transcriptionConfidence])
        }
    }

    /// The module, a stream of its results as `TimedResult`, and its preferred audio format.
    static func makeModule(_ language: ConversationLanguage) async throws -> (any SpeechModule, ResultStream, AVAudioFormat) {
        let module = try await module(for: language)
        let results = ResultStream { continuation in
            let task = Task {
                do {
                    if let transcriber = module as? SpeechTranscriber {
                        for try await result in transcriber.results { continuation.yield(timed(result.text, isFinal: result.isFinal)) }
                    } else if let transcriber = module as? DictationTranscriber {
                        for try await result in transcriber.results { continuation.yield(timed(result.text, isFinal: result.isFinal)) }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw RecognizerError.notSupported(language)
        }
        return (module, results, format)
    }

    private static func timed(_ text: AttributedString, isFinal: Bool) -> TimedResult {
        var start = Double.infinity, end = 0.0
        var weighted = 0.0, weight = 0.0
        for run in text.runs {
            if let range = run.audioTimeRange {
                start = min(start, range.start.seconds)
                end = max(end, CMTimeRangeGetEnd(range).seconds)
            }
            if let confidence = run.transcriptionConfidence {
                let length = Double(text[run.range].characters.count)
                weighted += confidence * length
                weight += length
            }
        }
        let plain = String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        return TimedResult(text: plain, isFinal: isFinal, start: start.isFinite ? start : 0, end: end,
                           confidence: weight > 0 ? weighted / weight : nil)
    }

    func start(onResult: @escaping @Sendable (TimedResult) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void) {
        lock.withLock {
            self.onResult = onResult
            self.onFailure = onFailure
        }
        launch()
    }

    /// Starts an analyzer whose time 0 is the audio fed so far.
    private func launch() {
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let (offset, onResult, onFailure) = lock.withLock { () -> (Double, (@Sendable (TimedResult) -> Void)?, (@Sendable (Error) -> Void)?) in
            self.continuation = continuation
            self.targetFormat = nil
            self.converter = nil
            self.offset = fedSeconds
            return (fedSeconds, self.onResult, self.onFailure)
        }
        guard let onResult, let onFailure else { return }
        let language = language
        setupTask = Task { [weak self] () -> SpeechAnalyzer? in
            do {
                let (module, results, format) = try await Self.makeModule(language)
                let analyzer = SpeechAnalyzer(modules: [module], options: Self.options)
                if ProcessInfo.processInfo.environment["TWOWAY_TRACE"] == "1" { print("      · \(language.rawValue) analyzer format: \(format)") }
                do {
                    try await analyzer.prepareToAnalyze(in: format)
                } catch {
                    throw await SpeechPacks.status(language) == .ready ? error : RecognizerError.modelMissing(language)
                }
                self?.resultsTask = Task { [weak self] in
                    do {
                        for try await result in results {
                            var shifted = result
                            shifted.start += offset
                            shifted.end += offset
                            onResult(shifted)
                        }
                    } catch {
                        guard !Task.isCancelled else { return }
                        if self?.restartAfterFailure(analyzer) != true { onFailure(error) }
                    }
                }
                try await analyzer.start(inputSequence: stream)
                // Hand over what was spoken while the model was loading, in order.
                self?.lock.withLock {
                    guard let self else { return }
                    self.targetFormat = format
                    for buffer in self.pending { self.convertAndYield(buffer) }
                    self.pending = []
                }
                return analyzer
            } catch {
                if !Task.isCancelled { onFailure(error) }
                return nil
            }
        }
    }

    /// Replaces a failed analyzer; false when the channel is closing or failed too often.
    private func restartAfterFailure(_ failed: SpeechAnalyzer) -> Bool {
        let old = lock.withLock { () -> AsyncStream<AnalyzerInput>.Continuation? in
            guard !closed, restarts < Self.maxRestarts else { return nil }
            restarts += 1
            defer { continuation = nil }
            return continuation
        }
        guard let old else { return false }
        old.finish()
        Task { await failed.cancelAndFinishNow() }
        launch()
        onRestart?()
        return true
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard !closed else { return }
            fedSeconds += Double(buffer.frameLength) / buffer.format.sampleRate
            if targetFormat == nil {
                pending.append(buffer)
                if pending.count > 600 { pending.removeFirst() }
            } else {
                convertAndYield(buffer)
            }
        }
    }

    /// Commits everything heard up to `seconds` (time in the fed audio).
    func finalize(through seconds: Double) async {
        let local = seconds - lock.withLock { offset }
        guard local > 0, let analyzer = await withTimeout(3, { await self.setupTask?.value }) ?? nil else { return }
        _ = await withTimeout(2) {
            try? await analyzer.finalize(through: CMTime(seconds: local, preferredTimescale: 48_000))
        }
    }

    func finish() async {
        lock.withLock { closed = true }
        let analyzer = await withTimeout(3, { await self.setupTask?.value }) ?? nil
        let continuation = lock.withLock { () -> AsyncStream<AnalyzerInput>.Continuation? in
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.finish()
        if let analyzer {
            let done = await withTimeout(3) { () -> Bool in
                (try? await analyzer.finalizeAndFinishThroughEndOfInput()) != nil
            }
            if done != true { await analyzer.cancelAndFinishNow() }
        }
        if await withTimeout(2, { await self.resultsTask?.value }) == nil { resultsTask?.cancel() }
    }

    func cancel() {
        let continuation = lock.withLock { () -> AsyncStream<AnalyzerInput>.Continuation? in
            closed = true
            defer { self.continuation = nil }
            return self.continuation
        }
        continuation?.finish()
        resultsTask?.cancel()
        let setup = setupTask
        Task { await setup?.value?.cancelAndFinishNow() }
    }

    /// Call with `lock` held.
    private func convertAndYield(_ buffer: AVAudioPCMBuffer) {
        guard let target = targetFormat, let continuation else { return }
        if buffer.format == target {
            continuation.yield(AnalyzerInput(buffer: buffer))
            return
        }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter else { return }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status != .error, output.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: output)) }
    }
}

// MARK: - One person, one language

/// One language, one speaker: committed text is passed straight through.
final class SingleLanguageRecognizer: SpeechRecognizing, @unchecked Sendable {
    private let channel: AnalyzerChannel
    private let speaker: ConversationSpeaker

    init(language: ConversationLanguage, speaker: ConversationSpeaker) {
        channel = AnalyzerChannel(language: language)
        self.speaker = speaker
    }

    func start(onEvent: @escaping @Sendable (RecognitionEvent) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void) {
        let speaker = speaker
        channel.start(onResult: { result in
            onEvent(result.isFinal ? .final(result.text, speaker) : .partial(result.text, speaker))
        }, onFailure: onFailure)
    }

    func feed(_ buffer: AVAudioPCMBuffer) { channel.feed(buffer) }
    func finish() async { await channel.finish() }
    func cancel() { channel.cancel() }
}

// MARK: - Two people, detected automatically

/// Runs the guest's language and Vietnamese side by side on the same microphone audio and
/// decides, utterance by utterance, who was speaking.
///
/// An energy-based voice-activity detector finds the end of each utterance; both analyzers
/// are then finalised up to that point and the more convincing transcript wins:
/// guest score = its recogniser's confidence; my score = the Vietnamese recogniser's
/// confidence × how Vietnamese its text looks. (The Vietnamese dictation model also writes
/// English words when it hears English, with high confidence, so confidence alone is not
/// enough; the language of its text tells them apart.)
final class TwoWayRecognizer: SpeechRecognizing, @unchecked Sendable {
    let guest: ConversationLanguage
    private let guestChannel: AnalyzerChannel
    private let meChannel: AnalyzerChannel
    private let lock = NSLock()
    private var onEvent: (@Sendable (RecognitionEvent) -> Void)?

    // Results since the last utterance boundary, per channel.
    private var guestFinals: [TimedResult] = []
    private var meFinals: [TimedResult] = []
    private var guestVolatile: TimedResult?
    private var meVolatile: TimedResult?
    private var guestFailed = false
    private var meFailed = false
    /// A channel crashed and restarted during the current utterance.
    private var guestRestarted = false
    private var meRestarted = false

    // Voice activity (times in seconds of fed audio).
    private var fedSeconds = 0.0
    private var noiseFloor = -60.0
    private var inSpeech = false
    private var speechStart = 0.0
    private var lastVoice = 0.0
    private var boundaryChain: Task<Void, Never>?
    private var lastBoundary = 0.0
    private var lastPartialSpeaker: ConversationSpeaker = .guest
    /// Who said the last committed line (turn-taking hint for close calls).
    private var lastSpeaker: ConversationSpeaker?
    /// Mic audio → 16 kHz mono once, shared by both analyzers (and the VAD).
    private let downsampler = Downsampler()

    /// Silence that ends an utterance.
    static let pause = 0.7
    /// Longest utterance before it is committed anyway.
    static let maxUtterance = 14.0

    init(guest: ConversationLanguage) {
        self.guest = guest
        guestChannel = AnalyzerChannel(language: guest)
        meChannel = AnalyzerChannel(language: .vietnamese)
    }

    func start(onEvent: @escaping @Sendable (RecognitionEvent) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void) {
        lock.withLock { self.onEvent = onEvent }
        guestChannel.onRestart = { [weak self] in
            self?.lock.withLock { self?.guestVolatile = nil; self?.guestRestarted = true }
        }
        meChannel.onRestart = { [weak self] in
            self?.lock.withLock { self?.meVolatile = nil; self?.meRestarted = true }
        }
        guestChannel.start(onResult: { [weak self] in self?.received($0, speaker: .guest) },
                           onFailure: { [weak self] error in self?.channelFailed(.guest, error, onFailure) })
        meChannel.start(onResult: { [weak self] in self?.received($0, speaker: .me) },
                        onFailure: { [weak self] error in self?.channelFailed(.me, error, onFailure) })
    }

    func feed(_ input: AVAudioPCMBuffer) {
        // Resampled once; each analyzer still gets its own buffer (an analyzer may work on
        // the samples in place — sharing one buffer made the other miss short words).
        guard let buffer = downsampler.convert(input), let copy = buffer.deepCopy() else { return }
        let level = Self.decibels(buffer)
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        let boundary: Double? = lock.withLock {
            fedSeconds += seconds
            // Noise floor follows quiet stretches quickly and loud ones slowly.
            noiseFloor = level < noiseFloor ? level : noiseFloor + (level - noiseFloor) * 0.002
            let voiced = level > max(noiseFloor + 12, -52)
            if voiced {
                if !inSpeech { inSpeech = true; speechStart = fedSeconds - seconds }
                lastVoice = fedSeconds
            }
            guard inSpeech else { return nil }
            if fedSeconds - lastVoice >= Self.pause || fedSeconds - speechStart >= Self.maxUtterance {
                inSpeech = false
                return min(fedSeconds, lastVoice + 0.3)
            }
            return nil
        }
        guestChannel.feed(buffer)
        meChannel.feed(copy)
        if let boundary { scheduleBoundary(at: boundary) }
    }

    func finish() async {
        // Let pending utterance decisions finish; the last utterance is committed by
        // finishing the analyzers (a finalize "through the end" would wait for samples
        // lost to resampling rounding).
        let chain = lock.withLock { () -> Task<Void, Never>? in
            inSpeech = false
            return boundaryChain
        }
        _ = await withTimeout(6) { await chain?.value }
        async let a: Void = guestChannel.finish()
        async let b: Void = meChannel.finish()
        _ = await (a, b)
        // Anything the analyzers committed only while finishing.
        await decide(through: .infinity)
    }

    func cancel() {
        guestChannel.cancel()
        meChannel.cancel()
    }

    // MARK: Results

    private static let trace = ProcessInfo.processInfo.environment["TWOWAY_TRACE"] == "1"

    private func received(_ result: TimedResult, speaker: ConversationSpeaker) {
        if Self.trace, result.isFinal {
            print(String(format: "      · %@ final [%.2f–%.2f] conf %.2f: %@", speaker.rawValue, result.start, result.end,
                         result.confidence ?? -1, result.text))
        }
        let partial: (String, ConversationSpeaker)? = lock.withLock {
            if speaker == .guest {
                if result.isFinal { guestFinals.append(result); guestVolatile = nil } else { guestVolatile = result }
            } else {
                if result.isFinal { meFinals.append(result); meVolatile = nil } else { meVolatile = result }
            }
            // Live text: the more convincing side so far.
            let g = Self.join(guestFinals.map(\.text) + [guestVolatile?.text ?? ""], language: guest)
            let m = Self.join(meFinals.map(\.text) + [meVolatile?.text ?? ""], language: .vietnamese)
            let gConf = Self.confidence(guestFinals + [guestVolatile].compactMap { $0 })
            let mConf = Self.confidence(meFinals + [meVolatile].compactMap { $0 })
            let leader = winner(guestText: g, guestConfidence: gConf, meText: m, meConfidence: mConf)
            guard let leader else { return nil }
            lastPartialSpeaker = leader
            return (Self.text(for: leader, guest: g, me: m), leader)
        }
        if let partial { emit(.partial(partial.0, partial.1)) }
    }

    private func channelFailed(_ speaker: ConversationSpeaker, _ error: Error, _ onFailure: @Sendable (Error) -> Void) {
        let both: Bool = lock.withLock {
            if speaker == .guest { guestFailed = true } else { meFailed = true }
            return guestFailed && meFailed
        }
        // One side failing still leaves the other side working.
        if both || error is RecognizerError { onFailure(error) }
    }

    private func scheduleBoundary(at seconds: Double) {
        if Self.trace { print(String(format: "      · boundary at %.2f", seconds)) }
        lock.withLock {
            let previous = boundaryChain
            boundaryChain = Task { [weak self] in
                await previous?.value
                guard let self else { return }
                async let a: Void = self.guestChannel.finalize(through: seconds)
                async let b: Void = self.meChannel.finalize(through: seconds)
                _ = await (a, b)
                await self.waitForFinals(through: seconds)
                await self.decide(through: seconds)
            }
        }
    }

    /// Results arrive just after `finalize` returns; give them a moment.
    private func waitForFinals(through seconds: Double) async {
        for _ in 0..<12 {
            let settled = lock.withLock { () -> Bool in
                func done(_ finals: [TimedResult], _ volatile: TimedResult?, failed: Bool) -> Bool {
                    failed || volatile == nil || (finals.last?.end ?? 0) >= seconds - 0.35
                }
                return done(guestFinals, guestVolatile, failed: guestFailed) && done(meFinals, meVolatile, failed: meFailed)
            }
            if settled { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// Picks the speaker of everything committed up to `seconds` and emits it.
    private func decide(through seconds: Double) async {
        let event: RecognitionEvent? = lock.withLock {
            let guestPart = guestFinals.filter { $0.start < seconds }
            let mePart = meFinals.filter { $0.start < seconds }
            guestFinals.removeAll { $0.start < seconds }
            meFinals.removeAll { $0.start < seconds }
            if seconds.isInfinite { guestVolatile = nil; meVolatile = nil }
            lastBoundary = min(seconds, fedSeconds)
            let g = Self.join(guestPart.map(\.text), language: guest)
            let m = Self.join(mePart.map(\.text), language: .vietnamese)
            let gConf = Self.confidence(guestPart), mConf = Self.confidence(mePart)
            let restarted = (guestRestarted, meRestarted)
            guestRestarted = false
            meRestarted = false
            guard let speaker = winner(guestText: g, guestConfidence: gConf, meText: m, meConfidence: mConf) else { return nil }
            if Self.trace {
                print(String(format: "      · decide: guest %.2f “%@” vs me %.2f “%@” → %@", guestScore(g, gConf), g,
                             meScore(m, mConf), m, speaker.rawValue))
            }
            // The other side's recogniser crashed on this utterance, so it never got a say;
            // a weak transcript from this side is then most likely the other language misheard.
            let otherCrashed = speaker == .guest ? restarted.1 : restarted.0
            if otherCrashed, (speaker == .guest ? gConf : mConf) < 0.6 { return nil }
            lastSpeaker = speaker
            return .final(Self.text(for: speaker, guest: g, me: m), speaker)
        }
        if let event { emit(event) }
        emit(.partial("", lock.withLock { lastPartialSpeaker }))
    }

    /// Call with `lock` held.
    private func winner(guestText: String, guestConfidence: Double, meText: String, meConfidence: Double) -> ConversationSpeaker? {
        let guestEmpty = TranscriptText.matchKey(guestText).isEmpty
        let meEmpty = TranscriptText.matchKey(meText).isEmpty
        if guestEmpty && meEmpty { return nil }
        if meEmpty || meFailed { return guestEmpty ? nil : .guest }
        if guestEmpty || guestFailed {
            // The English model missed a short word ("OK") that the Vietnamese model wrote
            // down in English: it is still the guest speaking.
            if guest == .english, Self.vietnameseLikelihood(meText) < 0.3 { return .guest }
            return .me
        }
        var guest = guestScore(guestText, guestConfidence)
        var me = meScore(meText, meConfidence)
        // People take turns: in a close call, favour the one who did not speak last.
        switch lastSpeaker {
        case .guest?: me *= Self.turnBonus
        case .me?: guest *= Self.turnBonus
        case nil: break
        }
        return me > guest ? .me : .guest
    }

    static let turnBonus = 1.1

    /// The winner's transcript (the Vietnamese model's, for an English guest it alone heard).
    private static func text(for speaker: ConversationSpeaker, guest: String, me: String) -> String {
        guard speaker == .guest else { return me }
        return TranscriptText.matchKey(guest).isEmpty ? me : guest
    }

    /// The guest recogniser's confidence; for Japanese/Chinese only as far as its text is
    /// actually Japanese/Chinese (it writes Latin letters for some Vietnamese words).
    private func guestScore(_ text: String, _ confidence: Double) -> Double {
        guard guest == .japanese || guest == .chinese else { return confidence }
        return confidence * VietnameseText.wideFraction(text)
    }

    /// The Vietnamese recogniser's confidence × how Vietnamese its text looks.
    private func meScore(_ text: String, _ confidence: Double) -> Double {
        confidence * Self.vietnameseLikelihood(text)
    }

    private func emit(_ event: RecognitionEvent) {
        lock.withLock { onEvent }?(event)
    }

    // MARK: Helpers

    /// 0…1: the language model's guess, raised by spelling evidence (valid Vietnamese
    /// syllables with Vietnamese diacritics) that also works for one-word replies like
    /// “vâng” or “cảm ơn”, where the language model has too little text to go on.
    static func vietnameseLikelihood(_ text: String) -> Double {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.vietnamese, .english, .japanese, .simplifiedChinese]
        recognizer.processString(text)
        let model = recognizer.languageHypotheses(withMaximum: 4)[.vietnamese] ?? 0
        return max(model, VietnameseText.spellingEvidence(text))
    }

    static func confidence(_ results: [TimedResult]) -> Double {
        var weighted = 0.0, weight = 0.0
        for result in results where !result.text.isEmpty {
            let length = Double(result.text.count)
            weighted += (result.confidence ?? 0.5) * length
            weight += length
        }
        return weight > 0 ? weighted / weight : 0
    }

    static func join(_ parts: [String], language: ConversationLanguage) -> String {
        let pieces = parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return pieces.joined(separator: language == .japanese || language == .chinese ? "" : " ")
    }

    static func decibels(_ buffer: AVAudioPCMBuffer) -> Double {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return -120 }
        var rms: Float = 0
        if let data = buffer.floatChannelData?[0] {
            vDSP_rmsqv(data, 1, &rms, vDSP_Length(frames))
        } else if let data = buffer.int16ChannelData?[0] {
            var floats = [Float](repeating: 0, count: frames)
            vDSP_vflt16(data, 1, &floats, 1, vDSP_Length(frames))
            vDSP_rmsqv(floats, 1, &rms, vDSP_Length(frames))
            rms /= 32768
        } else {
            return -120
        }
        return 20 * log10(max(Double(rms), 0.000_001))
    }
}

/// Spelling checks that tell Vietnamese text from other languages written in Latin letters.
enum VietnameseText {
    private static let onsets = ["ngh", "ng", "nh", "ch", "gh", "gi", "kh", "ph", "qu", "th", "tr",
                                 "b", "c", "d", "đ", "g", "h", "k", "l", "m", "n", "p", "r", "s", "t", "v", "x", ""]
    private static let codas = ["ng", "nh", "ch", "c", "m", "n", "p", "t", ""]
    private static let nuclei: Set<String> = [
        "a", "ă", "â", "e", "ê", "i", "o", "ô", "ơ", "u", "ư", "y",
        "ai", "ao", "au", "ay", "âu", "ây", "eo", "êu", "ia", "iê", "iu", "oa", "oă", "oe", "oi", "ôi", "ơi",
        "oo", "ua", "uâ", "uê", "ui", "uô", "uơ", "uy", "ưa", "ưi", "ươ", "ưu", "yê",
        "iêu", "yêu", "oai", "oay", "oao", "oeo", "uây", "uôi", "ươi", "ươu", "uya", "uyê", "uyu",
    ]
    /// Tone marks (the vowel-quality marks ˆ ˘ and the horn stay).
    private static let toneMarks: Set<UInt32> = [0x300, 0x301, 0x303, 0x309, 0x323]
    private static let vietnameseOnly = Set("ăâđêôơưàáạảãằắặẳẵầấậẩẫèéẹẻẽềếệểễìíịỉĩòóọỏõồốộổỗờớợởỡùúụủũừứựửữỳýỵỷỹ")

    /// 0…1: share of words that are valid Vietnamese syllables, weighted towards those
    /// carrying Vietnamese diacritics (plain “can”, “do”, “it” are valid syllables too).
    static func spellingEvidence(_ text: String) -> Double {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard !words.isEmpty else { return 0 }
        var valid = 0.0, marked = 0.0
        for word in words where isSyllable(word) {
            valid += 1
            if word.contains(where: vietnameseOnly.contains) { marked += 1 }
        }
        let count = Double(words.count)
        return (valid / count) * (0.4 + 0.6 * marked / max(valid, 1))
    }

    static func isSyllable(_ word: String) -> Bool {
        let bare = stripTones(word)
        guard bare.count <= 7 else { return false }
        for onset in onsets where bare.hasPrefix(onset) {
            let rest = String(bare.dropFirst(onset.count))
            // “gi” and “gì”: the i belongs to the onset.
            if rest.isEmpty { if onset == "gi" { return true } else { continue } }
            for coda in codas where rest.hasSuffix(coda) {
                let nucleus = String(rest.dropLast(coda.count))
                if nuclei.contains(nucleus) { return true }
            }
        }
        return false
    }

    private static func stripTones(_ word: String) -> String {
        let scalars = word.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !toneMarks.contains($0.value) }
        return String(String.UnicodeScalarView(scalars)).precomposedStringWithCanonicalMapping
    }

    /// Share of letters that are Chinese characters or kana (1 for text with no letters).
    static func wideFraction(_ text: String) -> Double {
        var wide = 0.0, letters = 0.0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            letters += 1
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF: wide += 1
            default: break
            }
        }
        return letters > 0 ? wide / letters : 1
    }
}

/// Converts microphone buffers to 16 kHz mono 16-bit, the format the speech models take,
/// so two analyzers listening to the same audio don't each resample it. Audio thread only.
final class Downsampler: @unchecked Sendable {
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let target = Self.format
        if buffer.format == target { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter else { return nil }
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * target.sampleRate / buffer.format.sampleRate).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied { inputStatus.pointee = .noDataNow; return nil }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        return status != .error && output.frameLength > 0 ? output : nil
    }
}

/// Loads the models a mode needs ahead of the first word.
enum RecognizerPrewarm {
    static func prewarm(_ mode: ListeningMode) async {
        for side in mode.sides { await AnalyzerChannel.prewarm(side.pair.source) }
    }
}

extension AVAudioPCMBuffer {
    /// Zeroes the samples (used while the phone reads aloud, instead of dropping audio).
    func silence() {
        let buffers = UnsafeMutableAudioBufferListPointer(mutableAudioBufferList)
        for buffer in buffers {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }
    }

    /// A deep copy, for handing a reused tap buffer to a recogniser.
    func deepCopy() -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return nil }
        copy.frameLength = frameLength
        let source = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBufferList))
        let destination = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (from, to) in zip(source, destination) {
            guard let src = from.mData, let dst = to.mData else { continue }
            memcpy(dst, src, Int(min(from.mDataByteSize, to.mDataByteSize)))
        }
        return copy
    }
}

/// Runs `operation`, giving up after `seconds` (nil). The operation keeps running in the
/// background if it times out; callers use this so a stuck analyzer cannot hang a stop.
/// (Not a task group: a group waits for every child, which would defeat the timeout.)
func withTimeout<T: Sendable>(_ seconds: Double, _ operation: @escaping @Sendable () async -> T) async -> T? {
    let once = ResumeOnce()
    return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
        Task {
            let value = await operation()
            if once.claim() { continuation.resume(returning: value) }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if once.claim() { continuation.resume(returning: nil) }
        }
    }
}

private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
