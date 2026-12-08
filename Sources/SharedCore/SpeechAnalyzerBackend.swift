import AVFoundation
import Speech

/// Apple's newer on-device recogniser (`SpeechAnalyzer` + `SpeechTranscriber`). It has no
/// one-minute session limit and returns word timings, so `LiveSpeech` keeps one analyzer
/// running for the whole meeting and only resets its text when the meeting rotates.
@available(macOS 26.0, *)
public final class SpeechAnalyzerBackend: @unchecked Sendable {
    public typealias TimedWords = [(String, Double, Double)]
    public enum Event {
        case volatile(String, TimedWords)
        case finalized(String, TimedWords)
    }

    /// Locales whose model is on this Mac. `installedLocales` is async, so recognition
    /// start (which is synchronous) reads this cache, refreshed in the background.
    nonisolated(unsafe) private static var installedCache: Set<String> = []
    private static let cacheLock = NSLock()

    private static func key(_ locale: Locale) -> String { locale.identifier(.bcp47).lowercased() }

    public static func isInstalled(_ identifier: String) -> Bool {
        cacheLock.withLock {
            SpeechTranscriber.isAvailable && installedCache.contains(key(Locale(identifier: identifier)))
        }
    }

    public static func refreshInstalledLocales() async {
        let installed = Set(await SpeechTranscriber.installedLocales.map(key))
        cacheLock.withLock { installedCache = installed }
    }

    /// Downloads the locale's model in the background so the next meeting can use it.
    public static func prepareInBackground(_ identifier: String) {
        Task.detached(priority: .utility) {
            await refreshInstalledLocales()
            guard SpeechTranscriber.isAvailable, !isInstalled(identifier),
                  let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: identifier)) else { return }
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            if let request = try? await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try? await request.downloadAndInstall()
            }
            await refreshInstalledLocales()
        }
    }

    public let localeIdentifier: String
    public var onEvent: ((Event) -> Void)?
    public var onFailure: ((Error) -> Void)?

    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var runTask: Task<Void, Never>?
    private var resultsTask: Task<Void, Never>?
    private var targetFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var pending: [AVAudioPCMBuffer] = []
    /// Wall-clock time of the first audio frame; analyzer times are offsets from it.
    private var origin: Date?
    private var stopped = false

    public init(localeIdentifier: String) {
        self.localeIdentifier = localeIdentifier
    }

    public func start() {
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        lock.withLock { self.continuation = continuation }
        runTask = Task { [weak self] in
            guard let self else { return }
            do {
                let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: self.localeIdentifier))
                    ?? Locale(identifier: self.localeIdentifier)
                let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                                    reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
                guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                    throw NSError(domain: "SpeechAnalyzer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không có định dạng âm thanh phù hợp cho engine nhận dạng mới."])
                }
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                let queued: [AVAudioPCMBuffer] = self.lock.withLock {
                    self.analyzer = analyzer
                    self.targetFormat = format
                    let items = self.pending
                    self.pending = []
                    return items
                }
                for buffer in queued { self.forward(buffer) }
                self.resultsTask = Task { [weak self] in
                    do {
                        for try await result in transcriber.results {
                            self?.handle(text: result.text, isFinal: result.isFinal)
                        }
                    } catch {
                        if !Task.isCancelled { self?.onFailure?(error) }
                    }
                }
                try await analyzer.start(inputSequence: stream)
            } catch {
                if !Task.isCancelled { self.onFailure?(error) }
            }
        }
    }

    /// Takes ownership of `buffer` (callers pass a copy).
    public func feed(_ buffer: AVAudioPCMBuffer) {
        let shouldForward: Bool = lock.withLock {
            guard !stopped else { return false }
            if origin == nil {
                origin = Date().addingTimeInterval(-Double(buffer.frameLength) / buffer.format.sampleRate)
            }
            guard targetFormat != nil else {
                pending.append(buffer)
                if pending.count > 400 { pending.removeFirst() }
                return false
            }
            return true
        }
        if shouldForward { forward(buffer) }
    }

    public func stop() {
        let (continuation, analyzer) = lock.withLock { () -> (AsyncStream<AnalyzerInput>.Continuation?, SpeechAnalyzer?) in
            stopped = true
            let c = self.continuation
            let a = self.analyzer
            self.continuation = nil
            return (c, a)
        }
        continuation?.finish()
        resultsTask?.cancel()
        runTask?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    }

    private func forward(_ buffer: AVAudioPCMBuffer) {
        enum ForwardAction {
            case skip
            case direct(AsyncStream<AnalyzerInput>.Continuation)
            case convert(AsyncStream<AnalyzerInput>.Continuation, AVAudioConverter, AVAudioFormat)
        }
        let action: ForwardAction = lock.withLock {
            guard let target = targetFormat, let continuation else { return .skip }
            if buffer.format == target { return .direct(continuation) }
            if converter == nil || converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: target)
            }
            guard let converter else { return .skip }
            return .convert(continuation, converter, target)
        }
        let continuation: AsyncStream<AnalyzerInput>.Continuation
        let converter: AVAudioConverter
        let target: AVAudioFormat
        switch action {
        case .skip:
            return
        case .direct(let directContinuation):
            directContinuation.yield(AnalyzerInput(buffer: buffer))
            return
        case .convert(let convContinuation, let conv, let format):
            continuation = convContinuation
            converter = conv
            target = format
        }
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

    private func handle(text: AttributedString, isFinal: Bool) {
        let origin = lock.withLock { self.origin ?? Date() }
        let plain = String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        var words: TimedWords = []
        for run in text.runs {
            guard let range = run.audioTimeRange else { continue }
            let piece = String(text[run.range].characters).trimmingCharacters(in: .whitespaces)
            guard !piece.isEmpty else { continue }
            let start = origin.timeIntervalSince1970 + range.start.seconds
            let end = origin.timeIntervalSince1970 + CMTimeRangeGetEnd(range).seconds
            words.append((piece, start, max(start, end)))
        }
        onEvent?(isFinal ? .finalized(plain, words) : .volatile(plain, words))
    }
}

@available(macOS 26.0, *)
extension SpeechAnalyzerBackend {
    /// Words with times (seconds from the start of the file) for a whole recorded file.
    /// Runs offline once the locale's model is installed; downloads it first if needed.
    public static func transcribeFile(_ url: URL, localeIdentifier: String) async throws -> TimedWords {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier)) else {
            throw NSError(domain: "SpeechAnalyzer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Engine nhận dạng mới chưa hỗ trợ ngôn ngữ này."])
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
            await refreshInstalledLocales()
        }
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collector = Task { () throws -> TimedWords in
            var words: TimedWords = []
            for try await result in transcriber.results {
                for run in result.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    let piece = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !piece.isEmpty else { continue }
                    words.append((piece, range.start.seconds, max(range.start.seconds, CMTimeRangeGetEnd(range).seconds)))
                }
            }
            return words
        }
        do {
            try await withTaskCancellationHandler {
                if let end = try await analyzer.analyzeSequence(from: file) {
                    try await analyzer.finalizeAndFinish(through: end)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
            try Task.checkCancellation()
        } catch {
            collector.cancel()
            throw error
        }
        return try await collector.value
    }
}
