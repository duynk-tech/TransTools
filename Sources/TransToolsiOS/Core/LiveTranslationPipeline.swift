import AVFoundation
import Foundation
import Observation

/// One committed stretch of speech and its translation.
struct TranslatedSegment: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    /// Who said it (older saved history has none: the guest).
    var speaker: ConversationSpeaker
    var original: String
    var translation: String?
    var failed: Bool = false

    init(id: UUID = UUID(), speaker: ConversationSpeaker = .guest, original: String,
         translation: String? = nil, failed: Bool = false) {
        self.id = id
        self.speaker = speaker
        self.original = original
        self.translation = translation
        self.failed = failed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        speaker = try container.decodeIfPresent(ConversationSpeaker.self, forKey: .speaker) ?? .guest
        original = try container.decode(String.self, forKey: .original)
        translation = try container.decodeIfPresent(String.self, forKey: .translation)
        failed = try container.decodeIfPresent(Bool.self, forKey: .failed) ?? false
    }
}

/// Speech → text → translation for a conversation, all on the device.
///
/// One-way mode hears one side; two-way mode hears both and tags each utterance with who
/// said it, translating guest lines into Vietnamese and mine into the guest's language.
/// The app feeds it microphone buffers and the pipeline check feeds it audio files —
/// the same code path. Committed segments are translated in order, one at a time;
/// while nothing is waiting, the words still being spoken get a live preview translation.
@MainActor
@Observable
final class LiveTranslationPipeline {
    enum Phase: Equatable { case idle, listening, finishing }

    let mode: ListeningMode
    private(set) var phase: Phase = .idle
    /// Words heard but not yet committed by the recogniser, and who seems to be saying them.
    private(set) var partialOriginal = ""
    private(set) var partialSpeaker: ConversationSpeaker = .guest
    /// Preview translation of `partialOriginal` (may lag a little).
    private(set) var partialTranslation = ""
    /// Committed segments of the current listening session, in order.
    private(set) var segments: [TranslatedSegment] = []
    private(set) var lastError: String?

    /// Called once per segment when its translation is ready (for read-aloud).
    @ObservationIgnored var onSegmentTranslated: ((TranslatedSegment) -> Void)?
    /// Shows a provisional translation of the words still being spoken.
    @ObservationIgnored var livePreview = true
    /// When anyone was last heard (for stopping after a long silence).
    @ObservationIgnored private(set) var lastActivity = Date()

    @ObservationIgnored private let translator: OfflineTranslator
    @ObservationIgnored private let feeder = RecognizerFeeder()
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var pendingFinals: [UUID] = []
    @ObservationIgnored private var partialDirty = false
    @ObservationIgnored private var workerRunning = false
    /// Last preview (speaker + words, translation): reused when the committed text is the same words.
    @ObservationIgnored private var lastPreview: (key: String, translation: String)?

    init(mode: ListeningMode, translator: OfflineTranslator) {
        self.mode = mode
        self.translator = translator
    }

    convenience init(side: ConversationSide, translator: OfflineTranslator) {
        self.init(mode: .oneWay(side), translator: translator)
    }

    func side(for speaker: ConversationSpeaker) -> ConversationSide { mode.side(for: speaker) }

    /// Starts a new listening session.
    func begin() throws {
        guard phase == .idle else { return }
        let recognizer = try RecognizerFactory.make(for: mode)
        segments = []
        lastActivity = Date()
        lastPreview = nil
        partialOriginal = ""
        partialTranslation = ""
        lastError = nil
        pendingFinals = []
        let (stream, continuation) = AsyncStream.makeStream(of: RecognitionEvent.self)
        let failures = AsyncStream.makeStream(of: String.self)
        eventTask = Task { [weak self] in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor [weak self] in
                    for await event in stream { self?.handle(event) }
                }
                group.addTask { @MainActor [weak self] in
                    for await message in failures.stream { self?.lastError = message }
                }
            }
        }
        feeder.set(recognizer)
        phase = .listening
        recognizer.start(onEvent: { continuation.yield($0) },
                         onFailure: { failures.continuation.yield(Self.describe($0)) })
        feeder.onFinish = {
            continuation.finish()
            failures.continuation.finish()
        }
    }

    /// Safe to call from the audio thread.
    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        feeder.feed(buffer)
    }

    /// Stops listening, commits the last words and waits for every translation.
    func end() async {
        guard phase == .listening else { return }
        phase = .finishing
        await feeder.finish()
        await eventTask?.value
        eventTask = nil
        let leftover = partialOriginal.trimmingCharacters(in: .whitespacesAndNewlines)
        if !leftover.isEmpty { commit(leftover, speaker: partialSpeaker) }
        partialOriginal = ""
        partialTranslation = ""
        await waitForTranslations()
        phase = .idle
    }

    /// Stops at once (e.g. the app went to background); keeps what was translated.
    func cancel() {
        feeder.cancel()
        eventTask?.cancel()
        eventTask = nil
        partialOriginal = ""
        partialTranslation = ""
        phase = .idle
    }

    #if DEBUG
    /// Fills the live state by hand (Simulator screenshots only).
    func showDemo(segments: [TranslatedSegment], partialOriginal: String, partialTranslation: String,
                  partialSpeaker: ConversationSpeaker = .guest) {
        self.segments = segments
        self.partialOriginal = partialOriginal
        self.partialTranslation = partialTranslation
        self.partialSpeaker = partialSpeaker
        phase = .listening
    }
    #endif

    // MARK: - Events

    private func handle(_ event: RecognitionEvent) {
        if case .partial(let text, _) = event, text.isEmpty {} else { lastActivity = Date() }
        switch event {
        case .partial(let raw, let speaker):
            let text = TranscriptText.clean(raw, language: side(for: speaker).pair.source)
            guard text != partialOriginal || speaker != partialSpeaker else { return }
            if speaker != partialSpeaker { partialTranslation = "" }
            partialOriginal = text
            partialSpeaker = speaker
            if text.isEmpty { partialTranslation = "" }
            partialDirty = TranscriptText.worthPreviewing(text, language: side(for: speaker).pair.source)
            kickWorker()
        case .final(let raw, let speaker):
            partialOriginal = ""
            partialTranslation = ""
            partialDirty = false
            let text = TranscriptText.clean(raw, language: side(for: speaker).pair.source)
            if !text.isEmpty { commit(text, speaker: speaker) }
        }
    }

    private func commit(_ text: String, speaker: ConversationSpeaker) {
        let segment = TranslatedSegment(speaker: speaker, original: text)
        segments.append(segment)
        pendingFinals.append(segment.id)
        kickWorker()
    }

    // MARK: - Translation worker (one request at a time; the system serialises anyway)

    private func kickWorker() {
        guard !workerRunning else { return }
        workerRunning = true
        Task { await drain() }
    }

    private func previewKey(_ text: String, _ speaker: ConversationSpeaker) -> String {
        speaker.rawValue + ":" + TranscriptText.matchKey(text)
    }

    private func drain() async {
        defer { workerRunning = false }
        while true {
            if !pendingFinals.isEmpty {
                let id = pendingFinals.removeFirst()
                guard let segment = segments.first(where: { $0.id == id }) else { continue }
                do {
                    let translated: String
                    if let preview = lastPreview, preview.key == previewKey(segment.original, segment.speaker) {
                        translated = preview.translation
                    } else {
                        translated = try await translator.translate(segment.original, pair: side(for: segment.speaker).pair)
                    }
                    if let index = segments.firstIndex(where: { $0.id == id }) {
                        segments[index].translation = translated
                        onSegmentTranslated?(segments[index])
                    }
                } catch {
                    if let index = segments.firstIndex(where: { $0.id == id }) { segments[index].failed = true }
                    lastError = Self.describe(error)
                }
                continue
            }
            // No previews once the mic stopped: the final translation is what matters then.
            if livePreview, phase == .listening, partialDirty, !partialOriginal.isEmpty {
                partialDirty = false
                let text = partialOriginal
                let speaker = partialSpeaker
                if let preview = try? await translator.translate(text, pair: side(for: speaker).pair) {
                    lastPreview = (previewKey(text, speaker), preview)
                    if !partialOriginal.isEmpty, partialSpeaker == speaker { partialTranslation = preview }
                }
                continue
            }
            return
        }
    }

    private func waitForTranslations() async {
        let deadline = Date().addingTimeInterval(15)
        while (workerRunning || !pendingFinals.isEmpty), Date() < deadline {
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
    }

    nonisolated static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

/// Tidies recogniser text for display and translation.
enum TranscriptText {
    /// Trims, and for Japanese/Chinese drops the spaces the recogniser puts around
    /// CJK punctuation ("你好 ，请问" → "你好，请问").
    static func clean(_ text: String, language: ConversationLanguage) -> String {
        // Also drops punctuation a recogniser leaves at the start (", you." / ".. How much").
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .drop { $0.isWhitespace || $0.unicodeScalars.allSatisfy(CharacterSet.punctuationCharacters.contains) })
        guard language == .japanese || language == .chinese else { return trimmed }
        var result = ""
        let chars = Array(trimmed)
        for (index, char) in chars.enumerated() {
            if char.isWhitespace {
                let before = index > 0 ? chars[index - 1] : " "
                let after = index + 1 < chars.count ? chars[index + 1] : " "
                if isWide(before) || isWide(after) { continue }
            }
            result.append(char)
        }
        return result
    }

    /// The words only (no spaces, punctuation or case), to tell whether a committed line
    /// is the same text a preview already translated.
    static func matchKey(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0)
        }.map(Character.init))
    }

    /// Skips live previews of one or two syllables, which translate to noise.
    static func worthPreviewing(_ text: String, language: ConversationLanguage) -> Bool {
        switch language {
        case .japanese, .chinese: return text.count >= 3
        default: return text.split(separator: " ").count >= 2
        }
    }

    private static func isWide(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3000...0x303F, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xFF00...0xFFEF: return true
        default: return false
        }
    }
}

/// Holds the active recogniser so the audio thread can feed it without the main actor.
final class RecognizerFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private var recognizer: (any SpeechRecognizing)?
    var onFinish: (() -> Void)?

    func set(_ recognizer: any SpeechRecognizing) {
        lock.withLock { self.recognizer = recognizer }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { recognizer }?.feed(buffer)
    }

    func finish() async {
        let current = lock.withLock { () -> (any SpeechRecognizing)? in
            defer { recognizer = nil }
            return recognizer
        }
        await current?.finish()
        // Let the last events reach the main actor before closing the stream.
        try? await Task.sleep(nanoseconds: 80_000_000)
        onFinish?()
        onFinish = nil
    }

    func cancel() {
        let current = lock.withLock { () -> (any SpeechRecognizing)? in
            defer { recognizer = nil }
            return recognizer
        }
        current?.cancel()
        onFinish?()
        onFinish = nil
    }
}
