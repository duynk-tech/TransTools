import AVFoundation
import Foundation
import Observation
import WidgetKit
#if canImport(UIKit)
import UIKit
#endif

/// One finished turn: what one person said and its translation.
struct ConversationTurn: Identifiable, Codable, Hashable {
    let id: UUID
    let side: ConversationSide
    let date: Date
    var segments: [TranslatedSegment]

    var original: String { Self.join(segments.map(\.original), language: side.pair.source) }
    var translation: String {
        Self.join(segments.map { $0.translation ?? "" }.filter { !$0.isEmpty }, language: side.pair.target)
    }
    var hasFailures: Bool { segments.contains(where: \.failed) }

    static func join(_ parts: [String], language: ConversationLanguage) -> String {
        parts.joined(separator: language == .japanese || language == .chinese ? "" : " ")
    }
}

/// The conversation screen's state: language, mic, live pipelines and history.
@MainActor
@Observable
final class ConversationStore {
    var guestLanguage: ConversationLanguage {
        didSet {
            UserDefaults.standard.set(guestLanguage.rawValue, forKey: Keys.language)
            prewarm()
        }
    }
    /// Both people talk; each sentence is assigned to the guest or to me automatically.
    var twoWay: Bool {
        didSet {
            UserDefaults.standard.set(twoWay, forKey: Keys.twoWay)
            prewarm()
        }
    }
    var speakAloud: Bool {
        didSet {
            UserDefaults.standard.set(speakAloud, forKey: Keys.speak)
            if !speakAloud { speech.stop() }
        }
    }
    /// Shows an upside-down panel in the guest's language for the person across the table.
    var facingGuest: Bool {
        didSet { UserDefaults.standard.set(facingGuest, forKey: Keys.facing) }
    }
    /// The character on screen (same choices and setting key as the Mac app); nil hides it.
    var mascot: MascotSpecies? {
        didSet {
            UserDefaults.standard.set(mascot?.rawValue ?? Self.noMascot, forKey: Keys.mascot)
            scheduleWidgetUpdate()
        }
    }
    /// Snow, falling leaves… behind the conversation.
    var ambientEffect: AmbientEffect {
        didSet { UserDefaults.standard.set(ambientEffect.rawValue, forKey: Keys.effect) }
    }
    /// Listening stopped by itself after a long silence: the mascot dozes until the next start.
    private(set) var napping = false
    /// A short message shown for a few seconds (not an error).
    private(set) var notice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var silenceWatch: Task<Void, Never>?
    /// Listening stops by itself after this long with nobody speaking (saves battery).
    static let silenceTimeout: TimeInterval = 180
    private(set) var history: [ConversationTurn] = [] {
        didSet { scheduleWidgetUpdate() }
    }
    @ObservationIgnored private var widgetTask: Task<Void, Never>?
    @ObservationIgnored private var lastWidgetSnapshot: WidgetSnapshot?
    /// Turns still being heard or translated (the newest one may be listening).
    private(set) var livePipelines: [LiveTranslationPipeline] = []
    private(set) var isListening = false {
        didSet {
            guard isListening != oldValue else { return }
            scheduleWidgetUpdate()
        }
    }
    var alertMessage: String? {
        didSet { if let alertMessage { debugLog("alert: \(alertMessage)") } }
    }

    let packs = LanguagePacksModel()
    let microphone = MicrophoneCapture()
    let speech = SpeechOutput()
    @ObservationIgnored private let translator = OfflineTranslator()
    @ObservationIgnored private var listeningPipeline: LiveTranslationPipeline?
    @ObservationIgnored private var startDates: [ObjectIdentifier: Date] = [:]
    /// A start is waiting on packs/permission; a stop during it cancels the start.
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var stopRequested = false

    var guestSide: ConversationSide { .guest(guestLanguage) }
    var mode: ListeningMode { twoWay ? .twoWay(guest: guestLanguage) : .oneWay(guestSide) }

    private enum Keys {
        static let language = "guestLanguage"
        static let speak = "speakAloud"
        static let twoWay = "twoWay"
        static let facing = "facingGuest"
        static let mascot = "MascotStyle"
        static let effect = "ambientEffect"
    }
    private static let noMascot = "off"

    init() {
        let saved = UserDefaults.standard.string(forKey: Keys.language).flatMap(ConversationLanguage.init(rawValue:))
        guestLanguage = saved.flatMap { ConversationLanguage.guestLanguages.contains($0) ? $0 : nil } ?? .english
        speakAloud = UserDefaults.standard.object(forKey: Keys.speak) as? Bool ?? true
        twoWay = UserDefaults.standard.object(forKey: Keys.twoWay) as? Bool ?? true
        facingGuest = UserDefaults.standard.bool(forKey: Keys.facing)
        let style = UserDefaults.standard.string(forKey: Keys.mascot)
        mascot = style == Self.noMascot ? nil : (style.flatMap(MascotSpecies.init(rawValue:)) ?? .chipChip)
        ambientEffect = UserDefaults.standard.string(forKey: Keys.effect).flatMap(AmbientEffect.init(rawValue:)) ?? .auto
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-effect"), index + 1 < arguments.count,
           let effect = AmbientEffect(rawValue: arguments[index + 1]) { ambientEffect = effect }
        #endif
        history = HistoryFile.load()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoConversation") { loadDemo() }
        #endif
        speech.onSpeakingChanged = { [weak self] speaking in
            // Don't transcribe our own read-aloud.
            self?.microphone.muted = speaking
            debugLog("read-aloud \(speaking ? "started → mic muted" : "ended → mic open")")
        }
    }

    func onAppear() async {
        scheduleWidgetUpdate()
        debugLog("appeared, checking packs…")
        await packs.refreshAll()
        prewarm()
        #if DEBUG
        for side in packs.allSides {
            debugLog("packs \(side.pair.label): speech \(packs.speechState(side.pair.source).label), translation \(packs.translationState(side.pair).label)")
        }
        debugLog("guest language \(guestLanguage.displayName), read aloud \(speakAloud)")
        if ProcessInfo.processInfo.arguments.contains("-autoStartListening") { await startListening() }
        #endif
    }

    /// Loads the speech and translation models so the first sentence is quick.
    func prewarm() {
        let mode = mode
        Task {
            for side in mode.sides { await packs.refresh(side) }
            guard packs.isReady(mode) else { return }
            await RecognizerPrewarm.prewarm(mode)
            for side in mode.sides { await translator.prewarm(side.pair) }
        }
    }

    // MARK: - Listening

    func startListening() async {
        guard !isListening, !isStarting else { return }
        napping = false
        isStarting = true
        stopRequested = false
        defer { isStarting = false }
        var mode = mode
        if !packs.isReady(mode) { for side in mode.sides { await packs.refresh(side) } }
        // Two-way without the Vietnamese packs: still translate the guest, and say why.
        if case .twoWay = mode, packs.missingDescription(for: mode) != nil,
           packs.missingDescription(for: .oneWay(guestSide)) == nil {
            mode = .oneWay(guestSide)
            show(notice: "Chưa có gói tiếng Việt nên chỉ dịch một chiều. Tải ở Gói ngôn ngữ để dùng hai chiều.")
        }
        if let missing = packs.missingDescription(for: mode) {
            alertMessage = missing + "."
            return
        }
        guard await MicrophoneCapture.requestPermission() else {
            alertMessage = "Trans Tools cần quyền micro. Mở Cài đặt › Trans Tools › Micro để bật."
            return
        }
        // Released the button while the permission prompt was up: don't start.
        guard !stopRequested else { return }
        speech.stop()
        microphone.muted = false
        let pipeline = LiveTranslationPipeline(mode: mode, translator: translator)
        pipeline.onSegmentTranslated = { [weak self] segment in
            debugLog("segment (\(segment.speaker.rawValue)): \(segment.original) → \(segment.translation ?? "-")")
            guard let self, self.speakAloud, let text = segment.translation else { return }
            // Guest lines are read in Vietnamese for me; mine in the guest's language for them.
            self.speech.speak(text, language: mode.side(for: segment.speaker).pair.target)
        }
        do {
            try pipeline.begin()
            try microphone.start { buffer in pipeline.append(buffer) }
        } catch {
            pipeline.cancel()
            alertMessage = LiveTranslationPipeline.describe(error)
            return
        }
        startDates[ObjectIdentifier(pipeline)] = Date()
        listeningPipeline = pipeline
        livePipelines.append(pipeline)
        isListening = true
        setIdleTimer(disabled: true)
        watchForSilence(pipeline)
        debugLog("listening \(mode.sides.map(\.pair.label).joined(separator: " + "))")
    }

    func stopListening() async {
        if isStarting { stopRequested = true }
        guard isListening, let pipeline = listeningPipeline else { return }
        silenceWatch?.cancel()
        isListening = false
        listeningPipeline = nil
        microphone.stop()
        setIdleTimer(disabled: false)
        await pipeline.end()
        finish(pipeline)
    }

    func toggleListening() async {
        if isListening { await stopListening() } else { await startListening() }
    }

    /// Called when the app leaves the foreground.
    func suspend() {
        guard isListening, let pipeline = listeningPipeline else { return }
        silenceWatch?.cancel()
        isListening = false
        listeningPipeline = nil
        microphone.stop()
        setIdleTimer(disabled: false)
        Task {
            await pipeline.end()
            finish(pipeline)
        }
    }

    /// Stops listening after a long stretch with nobody speaking (the screen would
    /// otherwise stay on and both speech models keep running).
    private func watchForSilence(_ pipeline: LiveTranslationPipeline) {
        silenceWatch?.cancel()
        silenceWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled, self.listeningPipeline === pipeline else { return }
                if self.speech.isSpeaking { continue }
                if Date().timeIntervalSince(pipeline.lastActivity) > Self.silenceTimeout {
                    self.show(notice: "Đã tự dừng nghe sau 3 phút im lặng để tiết kiệm pin.")
                    await self.stopListening()
                    self.napping = true
                    return
                }
            }
        }
    }

    /// The Home/Lock Screen widget's content: the newest finished line.
    var widgetSnapshot: WidgetSnapshot {
        var snapshot = WidgetSnapshot.empty
        snapshot.mascot = (mascot ?? .chipChip).rawValue
        snapshot.listening = isListening
        if let turn = history.last {
            snapshot.caption = SpeakerTag.text(turn.side)
            snapshot.text = turn.translation.isEmpty ? turn.original : turn.translation
            snapshot.original = turn.translation.isEmpty ? "" : turn.original
            snapshot.date = turn.date
        }
        return snapshot
    }

    /// Saves the widget's content (shortly after changes settle) and asks iOS to redraw it.
    private func scheduleWidgetUpdate() {
        widgetTask?.cancel()
        widgetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard let self, !Task.isCancelled else { return }
            let snapshot = self.widgetSnapshot
            guard snapshot != self.lastWidgetSnapshot else { return }
            if WidgetSnapshotStore.save(snapshot) {
                self.lastWidgetSnapshot = snapshot
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                debugLog("widget snapshot not saved")
            }
        }
    }

    /// What the mascot is doing right now.
    var mascotMood: MascotMood {
        if speech.isSpeaking { return .speaking }
        if isListening {
            let live = livePipelines.last { $0.phase == .listening }
            return live?.partialOriginal.isEmpty == false ? .hearing : .listening
        }
        if livePipelines.contains(where: { $0.phase == .finishing }) { return .translating }
        return napping ? .sleeping : .idle
    }

    func show(notice message: String) {
        noticeTask?.cancel()
        notice = message.isEmpty ? nil : message
        guard notice != nil else { return }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// What the guest should read on the facing panel: their own words while they speak
    /// (so they see they were heard), my words translated into their language.
    /// The guest's language for the facing panel (the live session's, if any).
    var guestFacingLanguage: ConversationLanguage { livePipelines.last?.mode.guestLanguage ?? guestLanguage }

    var guestFacingLine: (text: String, live: Bool, mine: Bool)? {
        if let pipeline = livePipelines.last {
            if !pipeline.partialOriginal.isEmpty {
                return pipeline.partialSpeaker == .me
                    ? (pipeline.partialTranslation.isEmpty ? "…" : pipeline.partialTranslation, true, true)
                    : (pipeline.partialOriginal, true, false)
            }
            if let segment = pipeline.segments.last {
                return segment.speaker == .me ? (segment.translation ?? "…", false, true) : (segment.original, false, false)
            }
        }
        guard livePipelines.isEmpty, let turn = history.last,
              turn.side.pair.source == guestLanguage || turn.side.pair.target == guestLanguage else { return nil }
        return turn.side.speaker == .me ? (turn.translation, false, true) : (turn.original, false, false)
    }

    /// Lines committed so far in the live session (drives a light haptic per new line).
    var liveLineCount: Int { livePipelines.reduce(0) { $0 + $1.segments.count } }

    private func finish(_ pipeline: LiveTranslationPipeline) {
        let date = startDates.removeValue(forKey: ObjectIdentifier(pipeline)) ?? Date()
        livePipelines.removeAll { $0 === pipeline }
        guard !pipeline.segments.isEmpty else {
            if let error = pipeline.lastError { alertMessage = error }
            return
        }
        // One card per run of lines by the same person.
        var offset = 0.0
        var run: [TranslatedSegment] = []
        func flush() {
            guard let speaker = run.first?.speaker else { return }
            history.append(ConversationTurn(id: UUID(), side: pipeline.side(for: speaker),
                                            date: date.addingTimeInterval(offset), segments: run))
            offset += 0.001
            run = []
        }
        for segment in pipeline.segments {
            if let last = run.last, last.speaker != segment.speaker { flush() }
            run.append(segment)
        }
        flush()
        history.sort { $0.date < $1.date }
        HistoryFile.save(history)
    }

    // MARK: - History actions

    func replay(_ turn: ConversationTurn) {
        speech.stop()
        speech.speak(turn.translation, language: turn.side.pair.target)
    }

    func delete(_ turn: ConversationTurn) {
        history.removeAll { $0.id == turn.id }
        HistoryFile.save(history)
    }

    func clearHistory() {
        history = []
        HistoryFile.save(history)
    }

    var transcript: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return history.map { turn -> String in
            let who = turn.side.speaker == .guest ? "Khách" : "Tôi"
            return "[\(formatter.string(from: turn.date))] \(who) (\(turn.side.pair.source.displayName))\n\(turn.original)\n→ \(turn.translation)"
        }.joined(separator: "\n\n")
    }

    private func setIdleTimer(disabled: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #endif
    }
}

#if DEBUG
extension ConversationStore {
    /// Sample turns for Simulator screenshots (launch argument `-demoConversation`); the
    /// Simulator has no offline speech models, so the live card is filled by hand too.
    func loadDemo() {
        let now = Date()
        history = [
            ConversationTurn(id: UUID(), side: .guest(.english), date: now.addingTimeInterval(-240), segments: [
                TranslatedSegment(original: "Excuse me, where is the nearest train station?", translation: "Xin lỗi, ga tàu gần nhất ở đâu?"),
                TranslatedSegment(original: "I would like to buy 2 tickets to Tokyo.", translation: "Tôi muốn mua 2 vé đi Tokyo."),
            ]),
            ConversationTurn(id: UUID(), side: .guest(.japanese), date: now.addingTimeInterval(-120), segments: [
                TranslatedSegment(original: "すみません、駅はどこですか。東京までの切符を2枚買いたいです。", translation: "Xin lỗi, ga ở đâu vậy? Tôi muốn mua 2 vé đến Tokyo."),
            ]),
            ConversationTurn(id: UUID(), side: .me(answering: .japanese), date: now.addingTimeInterval(-100), segments: [
                TranslatedSegment(speaker: .me, original: "Ga ở phía bên kia đường, đi thẳng khoảng năm phút.", translation: "駅は道の向こう側です。まっすぐ5分ほど歩いてください。"),
            ]),
            ConversationTurn(id: UUID(), side: .guest(.chinese), date: now.addingTimeInterval(-30), segments: [
                TranslatedSegment(original: "你好，请问附近有好吃的餐厅吗？我们想吃越南河粉", translation: "Xin chào, bạn có nhà hàng nào ngon gần đây không? Chúng tôi muốn ăn phở Việt Nam."),
            ]),
        ]
        if ProcessInfo.processInfo.arguments.contains("-demoLive") {
            let pipeline = LiveTranslationPipeline(mode: .twoWay(guest: .chinese), translator: translator)
            pipeline.showDemo(segments: [TranslatedSegment(original: "这个多少钱？", translation: "Cái này bao nhiêu tiền?")],
                              partialOriginal: "可以便宜一点", partialTranslation: "Có thể rẻ hơn một chút")
            livePipelines = [pipeline]
            isListening = true
        }
    }
}
#endif

/// Console line in Debug builds (seen with `devicectl device process launch --console`).
func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    FileHandle.standardError.write(Data("[TransTools] \(message())\n".utf8))
    #endif
}

/// History on disk (Application Support), newest 300 turns.
enum HistoryFile {
    private static var url: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("conversation-history.json")
    }

    static func load() -> [ConversationTurn] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([ConversationTurn].self, from: data)) ?? []
    }

    static func save(_ turns: [ConversationTurn]) {
        let data = try? JSONEncoder().encode(Array(turns.suffix(300)))
        try? data?.write(to: url, options: .atomic)
    }
}
