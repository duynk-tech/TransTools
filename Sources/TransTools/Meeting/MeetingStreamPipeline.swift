import Foundation
import AVFoundation
import CoreMedia
import Combine

/// Settings shared by every stream's translation requests, captured per request.
struct MeetingTranslationSettings: Equatable {
    var provider: AIProvider
    var modelName: String
    var key: String
    var domain: DomainSpecialty
    /// Legacy glossary text for AI prompts; per stream once a request is snapshotted.
    var glossary: String
    /// Structured glossary (FR-023): recognition hints, display spelling, Apple placeholders.
    var entries = MeetingGlossary()
}

/// What a stream needs from the meeting that owns it. `MeetingModel` keeps the merged,
/// published caption list (the UI reads it directly); pipelines only touch their own rows.
@MainActor
protocol MeetingStreamHost: AnyObject {
    var captions: [Caption] { get set }
    var running: Bool { get }
    var isFinishingMeeting: Bool { get }
    var meetingSessionToken: UUID { get }
    var meetingStartedAt: Date { get }
    var subtitleMode: SubtitleDisplayMode { get }
    var liveTranslationPacing: LiveTranslationPacing { get }
    /// FR-006: translate the caption still being spoken before it is finalized.
    var earlyTranslation: Bool { get }
    var translationSettings: MeetingTranslationSettings { get }
    var warning: String { get set }
    var activeRecognitionTrace: MeetingRecognitionTrace? { get }
    func stream(_ pipeline: MeetingStreamPipeline, didFinalize row: Caption)
    func stream(_ pipeline: MeetingStreamPipeline, didTranslate rowID: UUID, source: String, translation: String)
    /// A translation of the caption still being spoken was shown (read-aloud streams from here).
    func stream(_ pipeline: MeetingStreamPipeline, didShowLiveTranslation rowID: UUID, source: String, translation: String)
    func stream(_ pipeline: MeetingStreamPipeline, didFail error: Error)
    func streamDidReceiveAudio(_ pipeline: MeetingStreamPipeline, at date: Date)
    /// Level readings of another running stream, for echo checks; nil when it is not running.
    func audioActivity(of role: MeetingStreamRole, from start: Double, to end: Double) -> [AudioActivitySample]?
}

/// One audio stream of a meeting: capture → recognition → reconciliation → translation queue.
/// Logic moved unchanged from the single-stream `MeetingModel`; state is now per stream so two
/// pipelines (partner, me) can run side by side. contracts/stream-pipeline.md.
@MainActor
final class MeetingStreamPipeline {
    let role: MeetingStreamRole
    private(set) var config: MeetingStreamConfig
    private(set) var state: MeetingStreamState = .off
    weak var host: MeetingStreamHost?

    let capture = AudioCapture()
    let speech = LiveSpeech()

    private(set) var currentID = UUID()
    private(set) var lastRecognitionUpdate = Date.distantPast
    private(set) var translatedOriginal: [UUID: String] = [:]
    private var sessionFinalizedWordsCount = 0
    private var sessionFinalizedPrefix = ""
    private var immediateTranslationRequested = false
    private var lastRawRecognizedText = ""
    private var captionCommitTask: Task<Void, Never>?
    private var recognitionSessionStarted = Date()
    private var speechRotationTail = ""
    private var speechContinuation = ""
    private(set) var translationTask: Task<Void, Never>?
    private nonisolated(unsafe) var lastAudioUpdateTime: Date = .distantPast
    /// Per-caption timing for SC-001 (research.md R6). Holds no text.
    private(set) var latencyTracker = CaptionLatencyTracker()
    /// The live row the user asked to translate now, even with early translation off.
    private var liveTranslationRequestedID: UUID?
    /// Translation jobs this stream may run at once (research.md R8).
    var maxConcurrentTranslations = 3
    /// Echo cancellation on the microphone while the partner stream plays (research.md R2).
    var voiceProcessing = false
    var echoPolicy = EchoSuppressionPolicy.default
    /// Recent level readings, ≤ 10 a second, newest last; times are session seconds.
    private(set) var activity: [AudioActivitySample] = []
    private static let activityRetention: Double = 120
    private var levelSubscription: AnyCancellable?

    var sourceLanguage: AppLanguage { config.sourceLanguage }
    var targetLanguage: AppLanguage { config.targetLanguage }
    var isTranslating: Bool { translationTask != nil }

    init(role: MeetingStreamRole, config: MeetingStreamConfig) {
        self.role = role
        self.config = config
        wireCallbacks()
        // The meter already publishes at most ten times a second (contract `audioActivity`).
        levelSubscription = speech.audioMeter.level.sink { [weak self] rms in
            let now = Date()
            Task { @MainActor [weak self] in self?.recordActivity(rms: rms, at: now) }
        }
    }

    private func recordActivity(rms: Double, at date: Date) {
        guard let host, isActive else { return }
        let time = date.timeIntervalSince(host.meetingStartedAt)
        activity.append(AudioActivitySample(time: time, rms: rms))
        if let first = activity.first, time - first.time > Self.activityRetention + 10 {
            activity.removeAll { time - $0.time > Self.activityRetention }
        }
    }

    /// Level readings within `[start, end]` session seconds.
    func activity(from start: Double, to end: Double) -> [AudioActivitySample] {
        activity.filter { $0.time >= start && $0.time <= end }
    }

    // MARK: Configuration and state

    func update(config newConfig: MeetingStreamConfig) {
        config = newConfig
    }

    func setLanguages(source: AppLanguage, target: AppLanguage) {
        let targetChanged = config.targetLanguage != target
        config.sourceLanguage = source
        config.targetLanguage = target
        if targetChanged { translatedOriginal.removeAll() }
    }

    func apply(_ event: MeetingStreamState.Event) {
        state = state.applying(event)
    }

    func hasCurrentTranslation(for caption: Caption) -> Bool {
        translatedOriginal[caption.id] == caption.original && !caption.vietnamese.isEmpty
    }

    func clearTranslations() { translatedOriginal.removeAll() }

    func isPending(_ caption: Caption) -> Bool {
        !caption.original.isEmpty && translatedOriginal[caption.id] != caption.original
    }

    // MARK: Lifecycle

    /// Resets per-session state; call before `startCapture`.
    func prepareForNewSession() {
        captionCommitTask?.cancel(); captionCommitTask = nil
        translatedOriginal = [:]
        currentID = UUID()
        lastRawRecognizedText = ""
        speechRotationTail = ""
        speechContinuation = ""
        sessionFinalizedWordsCount = 0
        sessionFinalizedPrefix = ""
        immediateTranslationRequested = false
        liveTranslationRequestedID = nil
        latencyTracker.reset()
        activity.removeAll()
        recognitionSessionStarted = Date()
        state = MeetingStreamState.off.applying(.start)
    }

    /// Starts recognition on this Mac. Apple's server recognizer is used only after the
    /// user has agreed for this locale; otherwise the stream is blocked with that action.
    func startRecognition() throws {
        let locale = config.sourceLanguage.speechLocale
        speech.serverRecognitionAllowed = MeetingServerRecognitionConsent.isGranted(for: locale)
        // Glossary terms of this stream help the recognizer catch names (FR-023).
        speech.contextualStrings = host?.translationSettings.entries.contextualStrings(for: role) ?? []
        do {
            try speech.start(localeIdentifier: locale)
        } catch let error as LiveSpeech.ServerRecognitionNeedsConsent {
            apply(.fail(MeetingStreamIssue(reason: .serverRecognitionNeedsConsent, action: .allowServerRecognition,
                                           detail: locale), recoverable: false))
            throw error
        }
    }

    /// Recognition label for the status line (FR-011).
    var recognitionLabel: String { speech.recognizesOnDevice ? "nhận diện trên máy" : "nhận diện trực tuyến (Apple)" }

    /// Starts audio for `config.audioSource`. A failed app capture never widens to all system audio.
    func startCapture() async throws {
        switch config.audioSource {
        case MeetingStreamConfig.microphoneSource:
            try capture.startMicrophone(voiceProcessing: voiceProcessing)
        case "system":
            try await capture.startSystemAudio()
        default:
            try await capture.start(applicationID: config.audioSource)
        }
        apply(.ready)
    }

    /// Commits the live caption and stops recognition and audio. Translations already
    /// queued keep running so the meeting can drain them before saving.
    func finishForStop() async {
        captionCommitTask?.cancel(); captionCommitTask = nil
        finalizeCurrentCaption(immediateTranslation: true)
        speech.stop()
        await capture.stop()
        currentID = UUID()
    }

    func resetAfterStop() {
        sessionFinalizedWordsCount = 0
        sessionFinalizedPrefix = ""
        immediateTranslationRequested = false
        lastRawRecognizedText = ""
        translationTask?.cancel(); translationTask = nil
        apply(.stop)
    }

    func restartRecognition() throws {
        preserveCaptionBeforeRecognitionRestart()
        recognitionSessionStarted = Date()
        sessionFinalizedWordsCount = 0
        sessionFinalizedPrefix = ""
        try startRecognition()
    }

    // MARK: Callbacks

    private func wireCallbacks() {
        capture.onAudio = { [weak self] sample in
            guard let self else { return }
            self.speech.append(sample)
            self.noteAudio()
        }
        capture.onMicrophone = { [weak self] buffer in
            guard let self else { return }
            self.speech.append(buffer)
            self.noteAudio()
        }
        capture.onError = { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.host?.stream(self, didFail: error)
            }
        }
        speech.onTimedResult = { [weak self] text, final, words, generation in
            Task { @MainActor [weak self] in
                guard let self, self.speech.currentGeneration == generation else { return }
                self.receive(text, final: final, timedWords: words)
            }
        }
        speech.onSessionEndedOrTimeout = { [weak self] in
            guard let self else { return }
            let generation = self.speech.currentGeneration
            Task { @MainActor [weak self] in
                guard let self, self.speech.currentGeneration == generation else { return }
                self.handleSpeechSessionEndedOrTimeout()
            }
        }
        speech.onError = { [weak self] error in
            guard let self else { return }
            let generation = self.speech.currentGeneration
            Task { @MainActor [weak self] in
                guard let self, let host = self.host, !host.isFinishingMeeting,
                      self.speech.currentGeneration == generation else { return }
                host.stream(self, didFail: error)
            }
        }
    }

    /// Audio callbacks arrive off the main actor; publish arrival at most four times a second.
    private nonisolated func noteAudio() {
        let now = Date()
        guard now.timeIntervalSince(lastAudioUpdateTime) > 0.25 else { return }
        lastAudioUpdateTime = now
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.host?.streamDidReceiveAudio(self, at: now)
        }
    }

    private var isActive: Bool {
        guard let host else { return false }
        return host.running && !host.isFinishingMeeting
    }

    private func fail(_ error: Error) {
        host?.stream(self, didFail: error)
    }

    // MARK: Recognition rotation

    private func preserveCaptionBeforeRecognitionRestart() {
        captionCommitTask?.cancel()
        captionCommitTask = nil
        finalizeCurrentCaption(immediateTranslation: true)
        speechRotationTail = lastRawRecognizedText
        // A new recognition request owns a new live row. Completed rows must
        // never be revised by hypotheses from a different audio request.
        speechContinuation = ""
        currentID = UUID()
    }

    private func handleSpeechSessionEndedOrTimeout() {
        guard isActive else { return }
        preserveCaptionBeforeRecognitionRestart()
        sessionFinalizedPrefix = ""
        sessionFinalizedWordsCount = 0
        recognitionSessionStarted = Date()
        do { try startRecognition() } catch { fail(error) }
    }

    func rotateSpeechSessionIfNeeded() {
        guard isActive, let host else { return }
        if speech.recognitionStalled {
            print("[Meeting] Recognition stalled with voiced audio; recovering without clearing captions")
            preserveCaptionBeforeRecognitionRestart()
            sessionFinalizedPrefix = ""
            sessionFinalizedWordsCount = 0
            recognitionSessionStarted = Date()
            do { try speech.start(localeIdentifier: config.sourceLanguage.speechLocale, replayDuration: 16) }
            catch { fail(error) }
            return
        }
        let elapsed = Date().timeIntervalSince(recognitionSessionStarted)
        // Rotate only when approaching the Apple 60s speech limit
        guard elapsed >= 50 else { return }

        // NEVER cut sentences off while the user is actively speaking!
        // Rotate only during a natural pause in speech (silence gap >= 1.5s or empty active card)
        let silenceGap = Date().timeIntervalSince(lastRecognitionUpdate)
        let live = currentCaption
        let hasActiveSpeech = silenceGap < 1.5 && !(live?.original.isEmpty ?? true)
            && host.captions.last(where: { $0.streamRole == role })?.id == currentID
        if hasActiveSpeech && elapsed < 58 {
            return
        }

        preserveCaptionBeforeRecognitionRestart()
        sessionFinalizedPrefix = ""
        sessionFinalizedWordsCount = 0
        recognitionSessionStarted = Date()
        do { try startRecognition() } catch { fail(error) }
    }

    // MARK: Reconciliation

    private func currentCaptionIndex() -> Int? {
        guard let host else { return nil }
        return CaptionLookup.index(in: host.captions, id: currentID, identifier: { $0.id })
    }

    private var currentCaption: Caption? {
        guard let host, let index = currentCaptionIndex() else { return nil }
        return host.captions[index]
    }

    private func traceRecognition(_ phase: String, text: String, final: Bool, timedWords: [(String, Double, Double)]) {
        guard let host, let trace = host.activeRecognitionTrace else { return }
        trace.record(.init(phase: phase, generation: speech.currentGeneration, currentID: currentID,
            raw: String(text.prefix(16_000)), committed: String(sessionFinalizedPrefix.prefix(16_000)),
            rotationTail: String(speechRotationTail.prefix(16_000)), captionCount: host.captions.count,
            liveText: String((currentCaption?.original ?? "").prefix(16_000)), final: final,
            elapsed: Date().timeIntervalSince(host.meetingStartedAt),
            words: timedWords.suffix(512).map { .init(text: String($0.0.prefix(128)), start: $0.1, end: $0.2) }))
    }

    /// Seconds since the meeting started, the clock of `CaptionLatency`.
    private var sessionElapsed: Double {
        guard let host else { return 0 }
        return Date().timeIntervalSince(host.meetingStartedAt)
    }

    /// Writes a caption's timing milestones to the opt-in recognition trace: times only, no text.
    private func traceLatency(_ id: UUID, phase: String) {
        guard let host, let trace = host.activeRecognitionTrace,
              let latency = latencyTracker.latency(for: id) else { return }
        var event = MeetingRecognitionTrace.Event(phase: phase, generation: speech.currentGeneration, currentID: id,
            raw: "", committed: "", rotationTail: "", captionCount: host.captions.count,
            liveText: "", final: false, elapsed: sessionElapsed)
        event.streamRole = role.rawValue
        event.latency = latency
        trace.record(event)
    }

    private func newCaption(id: UUID, start: Double, end: Double, original: String) -> Caption {
        Caption(id: id, start: start, end: end, original: original,
                sourceLanguage: config.sourceLanguage.rawValue, streamRole: role)
    }

    private func receive(_ text: String, final: Bool, timedWords: [(String, Double, Double)] = []) {
        guard isActive, let host else { return }
        traceRecognition("before", text: text, final: final, timedWords: timedWords)
        defer { traceRecognition("after", text: text, final: final, timedWords: timedWords) }
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Partial word timestamps can move when recognition revises a sentence.
        // Never discard newly recognized text solely because those times overlap.
        let trimmedRaw = SpeechTextReconciler.removingOverlap(raw, after: speechRotationTail)
        guard !trimmedRaw.isEmpty else {
            if final { handleSpeechSessionEndedOrTimeout() }
            return
        }
        lastRecognitionUpdate = Date()
        let elapsed = Date().timeIntervalSince(host.meetingStartedAt)

        var currentText = speechContinuation.isEmpty ? trimmedRaw : speechContinuation + " " + trimmedRaw
        if !sessionFinalizedPrefix.isEmpty {
            if let remainder = SpeechTextReconciler.remainder(trimmedRaw, committed: sessionFinalizedPrefix) {
                currentText = remainder
            } else {
                // A fresh hypothesis must not overwrite or truncate the previous live paragraph.
                finalizeCurrentCaption(immediateTranslation: true)
                currentID = UUID()
                sessionFinalizedPrefix = ""
                sessionFinalizedWordsCount = 0
            }
        }

        guard !currentText.isEmpty else {
            if final { handleSpeechSessionEndedOrTimeout() }
            return
        }
        if speechContinuation.isEmpty,
           let previous = currentCaption,
           let newTail = SpeechTextReconciler.replacementTail(previous.original, incoming: currentText) {
            finalizeCurrentCaption(immediateTranslation: true)
            currentID = UUID()
            currentText = newTail
            if let range = trimmedRaw.range(of: newTail, options: .backwards), range.upperBound == trimmedRaw.endIndex {
                sessionFinalizedPrefix = String(trimmedRaw[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                sessionFinalizedWordsCount = SpeechTextReconciler.words(sessionFinalizedPrefix).count
            }
        }
        // Some recognition updates begin a fresh utterance without isFinal.
        // A later audio span must not replace the preceding live sentence.
        if speechContinuation.isEmpty,
           let previous = currentCaption,
           previous.original != currentText,
           !currentText.hasPrefix(previous.original), !previous.original.hasPrefix(currentText),
           SpeechTextReconciler.beginsNewUtterance(previous.original, incoming: currentText) {
            finalizeCurrentCaption(immediateTranslation: true)
            currentID = UUID()
        }
        lastRawRecognizedText = trimmedRaw

        // A locked caption is never rewritten by recognition (FR-003); new speech opens a new row.
        if let index = currentCaptionIndex(), !MeetingStreamCoordinator.acceptsSourceUpdate(host.captions[index]) {
            currentID = UUID()
        }

        // Update or append current live caption
        if let index = currentCaptionIndex() {
            let previousText = host.captions[index].original
            currentText = SpeechTextReconciler.keepLongerPartial(host.captions[index].original, incoming: currentText, final: final)
            // Identical partial hypotheses carry no new visible information.
            // Final results still run finalization and preserve end timing.
            if !final && host.captions[index].original == currentText { return }
            var updated = host.captions[index]
            updated.original = currentText
            if previousText != currentText { updated.sourceRevision += 1 }
            updated.end = elapsed
            // Keep the last visible translation while ASR revises the source.
            // Invalidate its source mapping so it is never treated as current,
            // but let the HUD retain it until the replacement is ready.
            if previousText != currentText,
               let translatedSource = translatedOriginal[currentID],
               !SpeechTextReconciler.canPublishTranslation(source: translatedSource, current: currentText) {
                translatedOriginal[currentID] = nil
            }
            host.captions[index] = updated
        } else {
            // Separate audio turns can legitimately repeat the same words.
            // Replay removal happens at the recognition boundary, not by
            // deleting a new row simply because its text matches the last one.
            latencyTracker.speechStarted(id: currentID, role: role, at: elapsed)
            MeetingStreamCoordinator.insert(newCaption(id: currentID, start: elapsed, end: elapsed, original: currentText),
                                            into: &host.captions)
        }

        // Keep enough context for a natural phrase before forcing a safety split.
        // Smaller chunks over-segmented continuous speech and triggered extra
        // translation work, which made both captions and the HUD feel delayed.
        // Chunks are bounded by displayed width so one caption fits three subtitle lines (FR-005).
        let chunks = CaptionSegmenter.chunks(currentText, raw: raw, segments: timedWords, layout: .default)
        // Commit complete sentences / bounded clauses, retaining the last live
        // fragment in the same recognition session instead of restarting audio.
        if chunks.count > 1 {
            let firstID = currentID
            let firstStart = host.captions.first(where: { $0.id == firstID })?.start ?? elapsed
            let duration = max(0, elapsed - firstStart)
            let totalCharacters = max(1, chunks.reduce(0) { $0 + $1.count })
            var consumedCharacters = 0
            for (offset, chunk) in chunks.enumerated() {
                if offset > 0 { currentID = UUID() }
                let start = firstStart + duration * Double(consumedCharacters) / Double(totalCharacters)
                consumedCharacters += chunk.count
                let end = firstStart + duration * Double(consumedCharacters) / Double(totalCharacters)
                if let index = currentCaptionIndex() {
                    if host.captions[index].original != chunk {
                        host.captions[index].original = chunk
                        host.captions[index].sourceRevision += 1
                        // The old translation is no longer considered current,
                        // but remains visible until this chunk's replacement arrives.
                        translatedOriginal[currentID] = nil
                    }
                    host.captions[index].end = end
                } else {
                    latencyTracker.speechStarted(id: currentID, role: role, at: start)
                    MeetingStreamCoordinator.insert(newCaption(id: currentID, start: start, end: end, original: chunk),
                                                    into: &host.captions)
                }
                if offset < chunks.count - 1 { finalizeCurrentCaption(immediateTranslation: true) }
            }
            if let remainder = chunks.last, let range = trimmedRaw.range(of: remainder, options: .backwards), range.upperBound == trimmedRaw.endIndex {
                sessionFinalizedPrefix = String(trimmedRaw[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                sessionFinalizedWordsCount = SpeechTextReconciler.words(sessionFinalizedPrefix).count
                speechContinuation = ""
            }
        }

        if final {
            speechContinuation = ""
            speechRotationTail = lastRawRecognizedText
            finalizeCurrentCaption(immediateTranslation: true)
            sessionFinalizedPrefix = ""
            sessionFinalizedWordsCount = 0
            currentID = UUID()
            recognitionSessionStarted = Date()
            if host.running {
                do { try startRecognition() } catch { fail(error) }
            }
        } else if let row = currentCaption {
            scheduleTranslation(id: row.id, text: row.original, immediate: false)
            scheduleCaptionCommit(row)
        }
    }

    private func scheduleCaptionCommit(_ row: Caption) {
        captionCommitTask?.cancel()
        guard SpeechTextReconciler.words(row.original).count >= 2,
              let last = row.original.last, ".!?。！？".contains(last) else { return }
        captionCommitTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 1_200_000_000) } catch { return }
            guard let self, let host = self.host, host.running, self.currentID == row.id,
                  host.captions.first(where: { $0.id == row.id })?.original == row.original else { return }
            self.finalizeCurrentCaption(immediateTranslation: true)
            self.sessionFinalizedPrefix = self.lastRawRecognizedText
            self.sessionFinalizedWordsCount = SpeechTextReconciler.words(self.sessionFinalizedPrefix).count
            self.speechContinuation = ""
            self.currentID = UUID()
        }
    }

    func finalizeCurrentCaption(immediateTranslation: Bool) {
        guard let host, let index = currentCaptionIndex(), !host.captions[index].original.isEmpty else { return }
        let wasOpen = host.captions[index].state == .partial
        if wasOpen {
            // Show glossary terms in their written form ("techcraft" → "Techcraft", FR-024).
            let original = host.captions[index].original
            let spelled = host.translationSettings.entries.normalizingSpelling(original, role: role)
            if spelled != original {
                host.captions[index].original = spelled
                host.captions[index].sourceRevision += 1
            }
        }
        MeetingStreamCoordinator.advance(&host.captions[index], to: .finalized)
        if wasOpen, role == .me, applyEchoPolicy(at: index) {
            // Kept in the record with its flag, but not translated, spoken or shown live (FR-009b).
            return
        }
        let finalizedRow = host.captions[index]
        // The row's end is the last recognized speech; split chunks carry their interpolated end.
        latencyTracker.speechStarted(id: finalizedRow.id, role: role, at: finalizedRow.start)
        latencyTracker.finalized(id: finalizedRow.id, speechEndAt: finalizedRow.end, at: sessionElapsed)
        host.captions[index].latency = latencyTracker.latency(for: finalizedRow.id)
        traceLatency(finalizedRow.id, phase: "latency-finalized")
        // Translated while it was still open, and unchanged since: lock it now (FR-003) and
        // hand it on, instead of translating the same text again.
        if translatedOriginal[finalizedRow.id] == host.captions[index].original, !host.captions[index].vietnamese.isEmpty {
            MeetingStreamCoordinator.markTranslationShown(&host.captions[index], isLive: false)
            let row = host.captions[index]
            host.stream(self, didFinalize: row)
            if !host.isFinishingMeeting {
                host.stream(self, didTranslate: row.id, source: row.original, translation: row.vietnamese)
            }
            return
        }
        let row = host.captions[index]
        immediateTranslationRequested = immediateTranslation
        scheduleTranslation(id: row.id, text: row.original, immediate: immediateTranslation)
        host.stream(self, didFinalize: row)
    }

    private func traceGlossaryFallback(_ id: UUID) {
        guard let host, let trace = host.activeRecognitionTrace else { return }
        var event = MeetingRecognitionTrace.Event(phase: "glossary-fallback", generation: speech.currentGeneration, currentID: id,
            raw: "", committed: "", rotationTail: "", captionCount: host.captions.count,
            liveText: "", final: true, elapsed: sessionElapsed)
        event.streamRole = role.rawValue
        trace.record(event)
    }

    /// Marks a finalized microphone caption that is the speakers' sound picked up again.
    /// Returns true when it was suppressed.
    private func applyEchoPolicy(at index: Int) -> Bool {
        guard let host else { return false }
        let row = host.captions[index]
        // Captions start when their first words are recognized; widen to cover recognizer lag.
        let start = max(0, row.start - 0.5), end = row.end
        guard let partner = host.audioActivity(of: .partner, from: start, to: end) else { return false }
        let decision = echoPolicy.evaluate(start: start, end: end, text: row.original,
                                           partner: partner, me: activity(from: start, to: end))
        if let trace = host.activeRecognitionTrace {
            var event = MeetingRecognitionTrace.Event(phase: "echo", generation: speech.currentGeneration, currentID: row.id,
                raw: "", committed: "", rotationTail: "", captionCount: host.captions.count,
                liveText: "", final: true, elapsed: sessionElapsed)
            event.streamRole = role.rawValue
            event.echoThresholds = echoPolicy.traceDescription
            event.echoDecision = "\(decision)"
            trace.record(event)
        }
        guard case .suppress = decision else { return false }
        host.captions[index].echoSuspected = true
        return true
    }

    // MARK: Translation queue

    func requestImmediateTranslationOfLiveCaption() {
        liveTranslationRequestedID = currentID
        scheduleTranslation(id: currentID, text: "", immediate: true)
    }

    func scheduleTranslation(id: UUID, text: String, immediate: Bool = false) {
        guard let host, host.subtitleMode != .originalOnly else { return }
        if immediate {
            immediateTranslationRequested = true
        }
        guard translationTask == nil else { return }
        let token = host.meetingSessionToken
        translationTask = Task { [weak self] in
            guard let self else { return }
            // A cancelled meeting task can finish after the next session starts.
            // It must not erase that session's active translation task.
            defer { if self.host?.meetingSessionToken == token { self.translationTask = nil } }

            let maxConcurrent = max(1, self.maxConcurrentTranslations)
            var inFlightIDs = Set<UUID>()
            var failedSources: [UUID: String] = [:]
            var attempts: [UUID: Int] = [:]

            await withTaskGroup(of: (UUID, MeetingTranslationOutcome?).self) { group in
                let initialBatch = self.dequeueReadyTranslationCandidates(
                    token: token,
                    maxConcurrent: maxConcurrent,
                    inFlightIDs: inFlightIDs,
                    failedSources: failedSources
                )
                for candidate in initialBatch {
                    inFlightIDs.insert(candidate.rowID)
                    group.addTask { [weak self] in
                        guard let self else { return (candidate.rowID, nil) }
                        let outcome = await self.runTranslationWorker(candidate: candidate, token: token)
                        return (candidate.rowID, outcome)
                    }
                }

                while !inFlightIDs.isEmpty {
                    guard let (completedRowID, outcome) = await group.next() else { break }
                    inFlightIDs.remove(completedRowID)
                    guard !Task.isCancelled, let host = self.host, host.running, host.meetingSessionToken == token else {
                        group.cancelAll()
                        return
                    }
                    if let outcome {
                        self.handle(outcome, attempts: &attempts, failedSources: &failedSources)
                        if case .failure = outcome.result {
                            try? await Task.sleep(for: .milliseconds(350))
                        }
                    }

                    let nextBatch = self.dequeueReadyTranslationCandidates(
                        token: token,
                        maxConcurrent: maxConcurrent,
                        inFlightIDs: inFlightIDs,
                        failedSources: failedSources
                    )
                    for candidate in nextBatch {
                        inFlightIDs.insert(candidate.rowID)
                        group.addTask { [weak self] in
                            guard let self else { return (candidate.rowID, nil) }
                            let outcome = await self.runTranslationWorker(candidate: candidate, token: token)
                            return (candidate.rowID, outcome)
                        }
                    }
                }
            }
        }
    }

    private func handle(_ outcome: MeetingTranslationOutcome, attempts: inout [UUID: Int], failedSources: inout [UUID: String]) {
        guard let host else { return }
        switch outcome.result {
        case .success(let translated):
            let settings = host.translationSettings
            let sameSettings = settings.provider == outcome.currentProvider
                && settings.modelName == outcome.currentModel
                && settings.key == outcome.currentKey
                && config.targetLanguage == outcome.targetLanguage
                && settings.domain == outcome.domain
            let trimmedTranslation = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard sameSettings else { return }
            if trimmedTranslation.isEmpty {
                host.warning = "Dịch vụ trả về bản dịch trống. Lời gốc vẫn được giữ lại."
                let count = (attempts[outcome.rowID] ?? 0) + 1
                attempts[outcome.rowID] = count
                if count >= 2 { failedSources[outcome.rowID] = outcome.sourceText; attempts[outcome.rowID] = nil }
                return
            }
            attempts[outcome.rowID] = nil
            guard let index = host.captions.firstIndex(where: { $0.id == outcome.rowID }) else { return }
            let currentOriginal = host.captions[index].original
            guard currentOriginal == outcome.sourceText
                    || (outcome.rowID == currentID && SpeechTextReconciler.canPublishTranslation(source: outcome.sourceText, current: currentOriginal)) else { return }
            var translatedRow = host.captions[index]
            translatedRow.vietnamese = trimmedTranslation
            translatedRow.targetLanguage = outcome.targetLanguage.rawValue
            translatedRow.translationProvider = outcome.providerTag
            translatedRow.translationModel = outcome.modelTag
            translatedRow.translationSource = outcome.sourceText
            translatedRow.translationRevision = outcome.revision
            latencyTracker.translationShown(id: outcome.rowID, at: sessionElapsed)
            translatedRow.latency = latencyTracker.latency(for: outcome.rowID)
            // The final translation of a finished row locks it (FR-003).
            if currentOriginal == outcome.sourceText {
                MeetingStreamCoordinator.markTranslationShown(&translatedRow, isLive: outcome.rowID == currentID)
            }
            host.captions[index] = translatedRow
            traceLatency(outcome.rowID, phase: "latency-translated")
            translatedOriginal[outcome.rowID] = outcome.sourceText
            host.warning = ""
            if case .degraded = state { apply(.recover) }
            if outcome.rowID != currentID, !host.isFinishingMeeting {
                host.stream(self, didTranslate: outcome.rowID, source: outcome.sourceText, translation: trimmedTranslation)
            } else if outcome.rowID == currentID, !host.isFinishingMeeting {
                host.stream(self, didShowLiveTranslation: outcome.rowID, source: outcome.sourceText, translation: trimmedTranslation)
            }
        case .failure(let error):
            let issue = MeetingStreamIssue.translationFailure(error, provider: outcome.currentProvider)
            apply(.fail(issue, recoverable: true))
            host.warning = issue.formatted(role: role)
            let count = (attempts[outcome.rowID] ?? 0) + 1
            attempts[outcome.rowID] = count
            if count >= 2 {
                failedSources[outcome.rowID] = outcome.sourceText
                attempts[outcome.rowID] = nil
            }
        }
    }

    private struct ReadyTranslationCandidate: Sendable {
        let rowID: UUID
        let initialText: String
        let isLiveRow: Bool
        let initialImmediate: Bool
    }

    private struct MeetingTranslationOutcome: Sendable {
        let rowID: UUID
        let sourceText: String
        let revision: Int
        let providerTag: String
        let modelTag: String
        let currentProvider: AIProvider
        let currentModel: String
        let currentKey: String
        let sourceLanguage: AppLanguage
        let targetLanguage: AppLanguage
        let domain: DomainSpecialty
        let result: Result<String, Error>
    }

    private func dequeueReadyTranslationCandidates(
        token: UUID,
        maxConcurrent: Int,
        inFlightIDs: Set<UUID>,
        failedSources: [UUID: String]
    ) -> [ReadyTranslationCandidate] {
        guard !Task.isCancelled, let host, host.running, host.meetingSessionToken == token,
              host.subtitleMode != .originalOnly else { return [] }
        var batch: [ReadyTranslationCandidate] = []
        var claimed = inFlightIDs
        while claimed.count < maxConcurrent {
            guard let row = host.captions.first(where: {
                $0.streamRole == role
                && !$0.echoSuspected
                && ($0.id != currentID || $0.state >= .finalized || $0.id == liveTranslationRequestedID
                    || Self.translatesBeforeFinalizing($0.original, role: role, earlyTranslation: host.earlyTranslation))
                && !claimed.contains($0.id)
                && translatedOriginal[$0.id] != $0.original
                && !$0.original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && failedSources[$0.id] != $0.original
            }) else { break }
            claimed.insert(row.id)
            let isLiveRow = (row.id == currentID)
            let initialImmediate = immediateTranslationRequested
            if isLiveRow { immediateTranslationRequested = false }
            batch.append(ReadyTranslationCandidate(
                rowID: row.id,
                initialText: row.original,
                isLiveRow: isLiveRow,
                initialImmediate: initialImmediate
            ))
        }
        return batch
    }

    /// Whether the caption still being recognized may be translated now. With "dịch sớm" on,
    /// always (FR-006). Otherwise only once it already ends a sentence: then it is translated as
    /// soon as it stops changing (pacing), instead of after the 1.2 s finalization wait, which
    /// was most of the delay measured after speech ended. Not for the "Tôi" stream, whose echo
    /// check runs at finalization (FR-009b).
    nonisolated static func translatesBeforeFinalizing(_ text: String, role: MeetingStreamRole, earlyTranslation: Bool) -> Bool {
        if earlyTranslation { return true }
        guard role != .me else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, ".!?。！？".contains(last) else { return false }
        return SpeechTextReconciler.words(trimmed).count >= 2
    }

    nonisolated private func runTranslationWorker(
        candidate: ReadyTranslationCandidate,
        token: UUID
    ) async -> MeetingTranslationOutcome? {
        if candidate.isLiveRow && !candidate.initialImmediate {
            let began = Date()
            var sampledText = candidate.initialText
            var changedAt = began
            while !Task.isCancelled {
                let currentSample = sampledText
                let currentChangedAt = changedAt
                let tick: (latestOriginal: String?, doneWaiting: Bool) = await MainActor.run {
                    guard let host = self.host, host.meetingSessionToken == token,
                          candidate.rowID == self.currentID,
                          !self.immediateTranslationRequested,
                          let latest = host.captions.first(where: { $0.id == candidate.rowID }) else {
                        return (nil, true)
                    }
                    let now = Date()
                    let nextSample = latest.original
                    let nextChangedAt = (nextSample != currentSample) ? now : currentChangedAt
                    let ready = host.liveTranslationPacing.ready(
                        text: nextSample,
                        quiet: now.timeIntervalSince(nextChangedAt),
                        elapsed: now.timeIntervalSince(began)
                    )
                    return (nextSample, ready)
                }
                if let latestOriginal = tick.latestOriginal, latestOriginal != sampledText {
                    sampledText = latestOriginal
                    changedAt = Date()
                }
                if tick.doneWaiting { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            await MainActor.run {
                if candidate.rowID == self.currentID { self.immediateTranslationRequested = false }
            }
        }

        guard !Task.isCancelled else { return nil }

        let snapshot = await MainActor.run { () -> (String, Int, MeetingTranslationSettings, AppLanguage, AppLanguage, [(source: String, translation: String)], AIModelRef?)? in
            guard let host = self.host, host.meetingSessionToken == token, host.running,
                  let latestRow = host.captions.first(where: { $0.id == candidate.rowID }) else { return nil }
            var settings = host.translationSettings
            settings.glossary = settings.entries.legacyText(for: self.role)
            let srcLang = latestRow.sourceLanguage.flatMap(AppLanguage.init(rawValue:)) ?? self.config.sourceLanguage
            let routerRef: AIModelRef? = (settings.provider != .apple && settings.provider != .free)
                ? (AIRouter.availability(for: .quick).model ?? AIModelRef(connectionID: settings.provider.rawValue,
                    model: settings.provider == .onDevice ? "on-device" : settings.modelName))
                : nil
            return (latestRow.original, latestRow.sourceRevision, settings, srcLang, self.config.targetLanguage,
                    self.translationContext(before: candidate.rowID), routerRef)
        }
        guard let (textToTranslate, revisionToTranslate, settings, sourceLang, targetLang, contextLines, routerRef) = snapshot else {
            return nil
        }
        let currentProvider = settings.provider, currentModel = settings.modelName

        do {
            let translated: String
            var usedProviderTag = currentProvider.rawValue
            var usedModelTag = currentModel
            if let routerRef, AITranslator.streamsTranslation(for: routerRef) {
                usedProviderTag = routerRef.connectionID
                usedModelTag = routerRef.model
                var latest = ""
                var lastPublish = Date.distantPast
                for try await partial in AITranslator.streamTranslate(
                    textToTranslate, from: sourceLang, to: targetLang, domain: settings.domain,
                    modelRef: routerRef, context: contextLines, glossary: settings.glossary
                ) {
                    guard !Task.isCancelled else { return nil }
                    latest = partial
                    if Date().timeIntervalSince(lastPublish) >= 0.06 {
                        await MainActor.run {
                            self.publishPartialTranslation(partial, rowID: candidate.rowID, source: textToTranslate)
                        }
                        lastPublish = Date()
                    }
                }
                translated = latest.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                // Apple Translate takes no glossary: protect terms with placeholders (contracts/glossary.md).
                let protected = currentProvider == .apple
                    ? settings.entries.protect(textToTranslate, role: role)
                    : MeetingGlossary.Protected(text: textToTranslate, replacements: [:])
                let raw = try await AITranslator.translate(
                    protected.text,
                    from: sourceLang,
                    to: targetLang,
                    domain: settings.domain,
                    provider: currentProvider,
                    model: currentModel,
                    key: settings.key,
                    allowNetworkFallback: currentProvider != .apple
                )
                if protected.isEmpty {
                    translated = raw
                } else if let restored = MeetingGlossary.restore(raw, protected) {
                    translated = restored
                } else {
                    // The translator changed a placeholder: show a plain translation instead.
                    await MainActor.run { self.traceGlossaryFallback(candidate.rowID) }
                    translated = try await AITranslator.translate(
                        textToTranslate, from: sourceLang, to: targetLang, domain: settings.domain,
                        provider: currentProvider, model: currentModel, key: settings.key,
                        allowNetworkFallback: currentProvider != .apple)
                }
            }
            return MeetingTranslationOutcome(
                rowID: candidate.rowID, sourceText: textToTranslate, revision: revisionToTranslate,
                providerTag: usedProviderTag, modelTag: usedModelTag,
                currentProvider: currentProvider, currentModel: currentModel, currentKey: settings.key,
                sourceLanguage: sourceLang, targetLanguage: targetLang, domain: settings.domain,
                result: .success(translated)
            )
        } catch {
            return MeetingTranslationOutcome(
                rowID: candidate.rowID, sourceText: textToTranslate, revision: revisionToTranslate,
                providerTag: currentProvider.rawValue, modelTag: currentModel,
                currentProvider: currentProvider, currentModel: currentModel, currentKey: settings.key,
                sourceLanguage: sourceLang, targetLanguage: targetLang, domain: settings.domain,
                result: .failure(error)
            )
        }
    }

    /// Up to three translated lines of this stream just before `id`, oldest first.
    func translationContext(before id: UUID) -> [(source: String, translation: String)] {
        guard let host, let index = host.captions.firstIndex(where: { $0.id == id }) else { return [] }
        return host.captions[..<index].reversed()
            .filter { $0.streamRole == role && !$0.vietnamese.isEmpty && !$0.original.isEmpty }
            .prefix(3).reversed()
            .map { ($0.original, $0.vietnamese) }
    }

    /// Shows a streaming translation in progress. The source check matches the final
    /// publish, so a corrected hypothesis never shows an obsolete translation.
    private func publishPartialTranslation(_ text: String, rowID: UUID, source: String) {
        guard let host, let index = host.captions.firstIndex(where: { $0.id == rowID }) else { return }
        let current = host.captions[index].original
        guard current == source || (rowID == currentID && SpeechTextReconciler.canPublishTranslation(source: source, current: current)) else { return }
        host.captions[index].vietnamese = text
    }
}
