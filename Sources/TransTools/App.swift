import SwiftUI
import Speech
import AVFoundation
import ScreenCaptureKit
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import Combine
import ServiceManagement
import SharedCore
#if canImport(Translation)
import Translation
#endif

struct Caption: Identifiable, Equatable {
    let id: UUID
    let start: TimeInterval
    var end: TimeInterval
    var original: String
    var vietnamese = ""
    var sourceLanguage: String? = nil
    var targetLanguage: String? = nil
    var translationProvider: String? = nil
    var translationModel: String? = nil
    var translationSource: String? = nil
    var translationRevision: Int? = nil
    var sourceRevision = 0
    /// nil only for captions restored from single-stream notebooks.
    var streamRole: MeetingStreamRole? = nil
    var state: CaptionLifecycle = .partial
    /// Microphone caption judged to be speaker echo: hidden from live subtitles, kept in the record.
    var echoSuspected = false
    var latency: CaptionLatency? = nil

    var record: CaptionRecord {
        CaptionRecord(id: id, start: start, end: end, original: original, vietnamese: vietnamese,
            sourceLanguage: sourceLanguage, targetLanguage: targetLanguage,
            translationProvider: translationProvider, translationModel: translationModel,
            sourceRevision: sourceRevision, translationSource: translationSource, translationRevision: translationRevision,
            streamRole: streamRole, echoSuspected: echoSuspected ? true : nil, latency: latency)
    }
}

/// data-model.md `Caption.state`: only moves forward. `locked` = finalized and its final
/// translation shown; only the user may change it afterwards.
enum CaptionLifecycle: Int, Comparable, Sendable {
    case partial
    case finalized
    case locked

    static func < (lhs: CaptionLifecycle, rhs: CaptionLifecycle) -> Bool { lhs.rawValue < rhs.rawValue }
}

var appVersionDisplay: String {
    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty {
        return "v\(version)"
    }
    return "v1.3.1"
}

/// Centralized idle & low-impact resource policy for animations, timers, and inactive heavy studio tabs.
enum AppPerformancePolicy {
    /// Heavy tabs released when switching away so live caption updates (up to ~16 Hz)
    /// do not re-evaluate hidden SwiftUI view trees in the background.
    /// Tab 0 (Meeting) and Tab 2 (Quick Translate) remain warm in normal mode.
    static let heavyStudioTabs: Set<Int> = [1, 3, 4, 5, 6]

    static func isConserving(
        ecoMode: Bool,
        lowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled,
        thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    ) -> Bool {
        ecoMode || lowPowerMode || thermalState == .serious || thermalState == .critical
    }

    static func tabsToRetain(visited: Set<Int>, activeTab: Int, ecoMode: Bool) -> Set<Int> {
        if ecoMode {
            return [activeTab]
        }
        return visited.filter { $0 == activeTab || !heavyStudioTabs.contains($0) }
    }
}

// MARK: - Meeting Session Notebook Records & Persistence

// MARK: - Chip Chip Mascot Idle Activities

public enum MascotIdleActivity: String, CaseIterable, Identifiable {
    case writing = "writing"
    case thinking = "thinking"
    case auto = "auto"                     // Tự chọn hoạt cảnh theo ngữ cảnh khi rảnh
    case fishing = "fishing"               // Ngồi câu cá thảnh thơi 🎣
    case sleeping = "sleeping"             // Nằm ngủ khò khò
    case strolling = "strolling"           // Đi dạo ngó nghiêng
    case catchingButterfly = "butterfly"   // Bắt bướm dập dờn
    case pickingFlowers = "flowers"        // Hái hoa ngát hương
    case listeningMusic = "music"          // Chill nhạc bồng bềnh
    case sippingTea = "tea"                // Nhâm nhi tách trà ấm

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .writing: return "Ghi chép vào sổ 📓"
        case .thinking: return "Đang suy nghĩ 💭"
        case .auto: return "Tự động thông minh ✨"
        case .fishing: return "Ngồi câu cá thảnh thơi 🎣"
        case .sleeping: return "Nằm ngủ khò khò 💤"
        case .strolling: return "Đi dạo ngắm nhìn 🚶‍♂️"
        case .catchingButterfly: return "Bắt bướm dập dờn 🦋"
        case .pickingFlowers: return "Hái hoa ngát hương 🌸"
        case .listeningMusic: return "Chill nhạc bồng bềnh 🎵"
        case .sippingTea: return "Nhâm nhi cà phê ☕️"
        }
    }

    public var shortTitle: String {
        switch self {
        case .writing: return "Ghi chép"
        case .thinking: return "Suy nghĩ"
        case .auto: return "Tự động"
        case .fishing: return "Câu cá"
        case .sleeping: return "Nằm ngủ"
        case .strolling: return "Đi dạo"
        case .catchingButterfly: return "Bắt bướm"
        case .pickingFlowers: return "Hái hoa"
        case .listeningMusic: return "Nghe nhạc"
        case .sippingTea: return "Cà phê"
        }
    }

    public var icon: String {
        switch self {
        case .writing: return "book.closed"
        case .thinking: return "ellipsis.bubble"
        case .auto: return "sparkles"
        case .fishing: return "water.waves"
        case .sleeping: return "moon.zzz.fill"
        case .strolling: return "figure.walk"
        case .catchingButterfly: return "heart.fill"
        case .pickingFlowers: return "camera.macro"
        case .listeningMusic: return "headphones"
        case .sippingTea: return "cup.and.saucer.fill"
        }
    }
}

// MARK: - App Permissions Management

/// Keep the application icon centered in permission dialogs on macOS.
private final class CenteredPermissionAlert: NSAlert {
    override func layout() {
        super.layout()
        guard let content = window.contentView else { return }
        centerIcon(in: content, content: content)
    }

    private func centerIcon(in view: NSView, content: NSView) {
        for child in view.subviews {
            if let imageView = child as? NSImageView, imageView.image === icon,
               let parent = imageView.superview {
                let center = parent.convert(NSPoint(x: content.bounds.midX, y: 0), from: content)
                var frame = imageView.frame
                frame.origin.x = center.x - frame.width / 2
                imageView.frame = frame
            } else {
                centerIcon(in: child, content: content)
            }
        }
    }
}

enum AppPermissionType {
    case screenCapture
    case microphone
    case speechRecognition
    case dictation
    case accessibility

    var title: String {
        switch self {
        case .screenCapture: return "Ghi màn hình & Âm thanh hệ thống"
        case .microphone: return "Microphone"
        case .speechRecognition: return "Nhận diện giọng nói (Speech Recognition)"
        case .dictation: return "Siri & Đọc chính tả (Dictation)"
        case .accessibility: return "Trợ năng (Accessibility - Phím tắt)"
        }
    }

    var message: String {
        switch self {
        case .screenCapture:
            return "Trans Tools cần quyền 'Ghi màn hình & Âm thanh hệ thống' để thu và dịch âm thanh từ các cuộc họp (Teams, Zoom, Meet, trình duyệt).\n\nBạn có muốn mở Cài đặt hệ thống (System Settings) để cấp quyền ngay không?"
        case .microphone:
            return "Trans Tools cần quyền 'Microphone' để thu âm giọng nói của bạn.\n\nBạn có muốn mở Cài đặt hệ thống để cấp quyền ngay không?"
        case .speechRecognition:
            return "Trans Tools cần quyền 'Nhận diện giọng nói' (Speech Recognition) để chuyển giọng nói cuộc họp thành văn bản phụ đề.\n\nBạn có muốn mở Cài đặt hệ thống để cấp quyền ngay không?"
        case .dictation:
            return "Ngôn ngữ này cần bật Siri & Đọc chính tả (Dictation) trong Cài đặt Bàn phím.\n\nBạn có muốn mở Cài đặt Bàn phím ngay không?"
        case .accessibility:
            return "Trans Tools cần quyền Trợ năng để đọc văn bản bạn bôi đen khi bấm phím tắt Option + D / Option + F.\n\nBạn có muốn mở Cài đặt hệ thống để cấp quyền ngay không?"
        }
    }

    var settingsURLString: String {
        switch self {
        case .screenCapture:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        case .microphone:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .speechRecognition:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition"
        case .dictation:
            return "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        case .accessibility:
            return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
    }
}

@MainActor final class MeetingModel: ObservableObject {
    /// Which translated sentences of each caption have been read aloud.
    var liveSpeech = LiveSpeechPlanner()
    static weak var shared: MeetingModel?
    @Published var lastDeletedNotebookSession: MeetingSession?
    @Published var lastDeletedNotebookSessions: [MeetingSession] = []

    @Published var applications: [SCRunningApplication] = []
    @Published var source = "system"
    @Published var provider: AIProvider = .apple
    @Published var modelName: String = "Tiêu chuẩn"
    @Published var availableModels: [String] = []
    @Published var isFetchingModels = false
    @Published var modelFetchMessage = ""
    @Published var isTestingAI = false
    @Published var aiTestMessage = ""
    @Published var key = ""

    // AI Meeting Co-Pilot (Phân tích ngữ cảnh & gợi ý câu trả lời tiếng Anh khi giao tiếp)
    /// Meeting terminology, one rule per line: `term = translation` or a bare term to keep.
    /// Structured meeting glossary (FR-023). Saving also writes `meetingGlossary` back in the
    /// legacy text form used by AI prompts and older releases.
    @Published var glossary: MeetingGlossary = MeetingGlossary.load() {
        didSet {
            guard glossary != oldValue else { return }
            glossary.save()
            let text = glossary.legacyText()
            if meetingGlossary != text { meetingGlossary = text }
        }
    }
    @Published var meetingGlossary: String = UserDefaults.standard.string(forKey: "TransTools_MeetingGlossary") ?? "" {
        didSet { UserDefaults.standard.set(meetingGlossary, forKey: "TransTools_MeetingGlossary") }
    }
    @Published var coPilotProvider: AIProvider = .gemini
    @Published var coPilotModel: String = AIProvider.gemini.defaultModel
    @Published var coPilotKey: String = ""
    @Published var availableCoPilotModels: [String] = []
    @Published var isFetchingCoPilotModels = false
    @Published var coPilotFetchMessage = ""

    @Published var showMascot: Bool = UserDefaults.standard.object(forKey: "ShowMascot") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showMascot, forKey: "ShowMascot")
        }
    }
    @Published var mascotStyle: String = {
        let saved = UserDefaults.standard.string(forKey: "MascotStyle") ?? "sprite"
        return (saved == "pixel" || MascotSpecies(rawValue: saved) != nil) ? saved : "sprite"
    }() {
        didSet {
            UserDefaults.standard.set(mascotStyle, forKey: "MascotStyle")
        }
    }
    @Published var mascotIdleActivity: MascotIdleActivity = {
        let saved = UserDefaults.standard.string(forKey: "MascotIdleActivity") ?? "auto"
        return MascotIdleActivity(rawValue: saved) ?? .auto
    }() {
        didSet {
            UserDefaults.standard.set(mascotIdleActivity.rawValue, forKey: "MascotIdleActivity")
        }
    }

    // Domain Specialty for Prompt Customization (Developer, Business, etc.)
    @Published var domainSpecialty: DomainSpecialty = {
        let saved = UserDefaults.standard.string(forKey: "DomainSpecialty") ?? "developer"
        return DomainSpecialty(rawValue: saved) ?? .developer
    }() {
        didSet {
            UserDefaults.standard.set(domainSpecialty.rawValue, forKey: "DomainSpecialty")
        }
    }

    /// Selected keyed AI first, then configured assistant, then another saved AI.
    var configuredAI: (provider: AIProvider, model: String, key: String)? {
        let candidates = [provider, coPilotProvider] + AIProvider.allCases
        for candidate in candidates where candidate != .apple && candidate != .free {
            let candidateKey = (candidate == provider ? key : candidate == coPilotProvider ? coPilotKey : CredentialStore.read(for: candidate)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !candidateKey.isEmpty {
                let name = candidate == provider ? modelName : candidate == coPilotProvider ? coPilotModel : UserDefaults.standard.string(forKey: "AIModel_\(candidate.rawValue)") ?? candidate.defaultModel
                return (candidate, name, candidateKey)
            }
        }
        return nil
    }

    /// Keyed AI when configured, otherwise the free on-device Apple Intelligence model.
    /// For features that generate text (summaries, notes, chat, scripts); translation keeps
    /// using `configuredAI` because free translators beat a small on-device model there.
    var generativeAI: (provider: AIProvider, model: String, key: String)? {
        if let ai = configuredAI { return ai }
        return AppleOnDeviceModel.isAvailable ? (.onDevice, "on-device", "") : nil
    }

    /// Why AI features are locked, or nil when `generativeAI` / `AIRouter` is available.
    var generativeAILockReason: String? {
        if case .locked(let reason) = AIRouter.availability(for: .smart) {
            return reason
        }
        return nil
    }

    func preferConfiguredAIIfNeeded() {
        guard UserDefaults.standard.object(forKey: "TranslationProviderExplicitChoice") == nil,
              let ai = configuredAI else { return }
        setProvider(ai.provider)
    }

    func hasKeyForProvider(_ p: AIProvider) -> Bool {
        let k = CredentialStore.read(for: p).trimmingCharacters(in: .whitespacesAndNewlines)
        return !k.isEmpty
    }

    @Published var running = false
    @Published var busy = false
    @Published var status = "Chọn nguồn âm thanh để bắt đầu."
    @Published var warning = ""
    @Published var captions: [Caption] = []
    @Published var sessions: [MeetingSession] = []
    @Published var selectedSessionID: UUID? = nil
    @Published var meetingSuggestionsEnabled = false {
        didSet {
            if !meetingSuggestionsEnabled { suggestionTask?.cancel(); suggestedReplies = [] }
        }
    }
    @Published var suggestedReplies: [ReplySuggestion] = []
    @Published var isGeneratingSuggestions = false
    // Sample arrival must not invalidate the entire dashboard four times a second.
    // Signal views read the timestamp on their own timeline; only first arrival
    // changes the waiting screen.
    var audioMeter: AudioLevelMeter { primaryPipeline.speech.audioMeter }
    var lastAudio: Date?
    @Published private(set) var hasReceivedAudio = false
    private func noteAudioArrival(_ date: Date) {
        lastAudio = date
        if !hasReceivedAudio { hasReceivedAudio = true }
    }

    private var finishingMeeting = false
    private var checkpointTask: Task<Void, Never>?
    private var recordingSourceName = ""

    // Meeting streams (specs/001-realtime-en-vi-translation). Each pipeline owns its
    // capture, recognizer and translation queue; captions stay merged in `captions`.
    let pipelines: [MeetingStreamRole: MeetingStreamPipeline] = [
        .partner: MeetingStreamPipeline(role: .partner, config: MeetingStreamConfig.load(.partner)),
        .me: MeetingStreamPipeline(role: .me, config: MeetingStreamConfig.load(.me))
    ]
    /// Roles running in the current (or last) meeting.
    private(set) var activeRoles: [MeetingStreamRole] = [.partner]
    /// Stream used for the single-source meeting: the microphone source is the user's own voice.
    var primaryRole: MeetingStreamRole { source == MeetingStreamConfig.microphoneSource ? .me : .partner }
    var primaryPipeline: MeetingStreamPipeline { pipelines[primaryRole]! }
    var activePipelines: [MeetingStreamPipeline] { activeRoles.compactMap { pipelines[$0] } }
    /// FR-008: also caption the user's own microphone (Tôi) next to the partner's audio.
    @Published var meStreamEnabled: Bool = MeetingStreamConfig.load(.me).enabled {
        didSet {
            guard let pipeline = pipelines[.me] else { return }
            var config = pipeline.config
            config.enabled = meStreamEnabled
            pipeline.update(config: config)
            config.save()
        }
    }
    /// Both streams are running now.
    var isTwoStreamMeeting: Bool { activeRoles.count > 1 }
    /// The meeting started with both streams: captions keep their speaker labels even if one stops.
    @Published private(set) var showsStreamLabels = false
    /// Pre-start checks (contracts/meeting-ui.md §1); refreshed by `refreshReadiness()`.
    @Published private(set) var readinessFacts = MeetingReadinessFacts(screenCaptureAllowed: true, microphoneAllowed: true,
        speechAllowed: true, onDeviceLocales: [], missingPacks: [])
    /// FR-019: the floating subtitles keep the sentence on screen while capture continues.
    @Published var subtitlePinned = false
    /// Review mode: also list captions hidden as speaker echo (contracts/meeting-ui.md §2).
    @Published var showsFilteredCaptions = false
    /// FR-016: latency warning per stream, with hysteresis.
    @Published private(set) var latencyWarnings: [MeetingStreamRole: LatencyWarningState] = [:]

    // Ergonomics & Health Assistant (Nhắc nhở nghỉ ngơi, uống nước khi họp kéo dài)
    @Published var healthReminderMinutes: Int = {
        let saved = UserDefaults.standard.object(forKey: "HealthReminderMinutes") as? Int
        return saved ?? 45
    }() {
        didSet {
            UserDefaults.standard.set(healthReminderMinutes, forKey: "HealthReminderMinutes")
        }
    }
    private var healthReminderFiredCount: Int = 0

    // Multi-Language Support (EN, VI, ZH, JA, KO, FR, DE, ES)
    @Published var sourceLanguage: AppLanguage = {
        let saved = UserDefaults.standard.string(forKey: "SourceLanguage") ?? "en"
        return AppLanguage(rawValue: saved) ?? .english
    }() {
        didSet {
            UserDefaults.standard.set(sourceLanguage.rawValue, forKey: "SourceLanguage")
            // Existing captions keep their language pair; restartSpeechRecognition
            // changes only the recognizer after it snapshots the live phrase.
        }
    }

    @Published var targetLanguage: AppLanguage = {
        let saved = UserDefaults.standard.string(forKey: "TargetLanguage") ?? "vi"
        return AppLanguage(rawValue: saved) ?? .vietnamese
    }() {
        didSet {
            UserDefaults.standard.set(targetLanguage.rawValue, forKey: "TargetLanguage")
            primaryPipeline.setLanguages(source: sourceLanguage, target: targetLanguage)
            if running && subtitleMode != .originalOnly {
                primaryPipeline.requestImmediateTranslationOfLiveCaption()
            }
        }
    }

    // Subtitle Display Mode (Bilingual / Original CC 0ms / Translation Only)
    @Published var subtitleMode: SubtitleDisplayMode = {
        let saved = UserDefaults.standard.string(forKey: "SubtitleDisplayMode") ?? "bilingual"
        return SubtitleDisplayMode(rawValue: saved) ?? .bilingual
    }() {
        didSet {
            UserDefaults.standard.set(subtitleMode.rawValue, forKey: "SubtitleDisplayMode")
            if subtitleMode != .originalOnly && running {
                activePipelines.forEach { $0.requestImmediateTranslationOfLiveCaption() }
            }
        }
    }

    func swapLanguages() {
        let temp = sourceLanguage
        sourceLanguage = targetLanguage
        targetLanguage = temp
    }

    func setLanguagePair(source: AppLanguage, target: AppLanguage) {
        sourceLanguage = source
        targetLanguage = target
    }

    func restartSpeechRecognition() async {
        guard running, !finishingMeeting else { return }
        // `LiveSpeech.start` already rotates its recognition task while retaining
        // the recent audio ring and pending buffers. Calling `stop` here erased
        // that audio and made an in-progress phrase appear to vanish.
        primaryPipeline.setLanguages(source: sourceLanguage, target: targetLanguage)
        do {
            try primaryPipeline.restartRecognition()
            status = "Đang nhận diện [\(sourceLanguage.displayName)] ➔ Dịch sang [\(targetLanguage.displayName)]..."
        } catch {
            await fail(error)
        }
    }
    private var suggestionTask: Task<Void, Never>?
    /// Live caption of the single-source stream.
    var currentID: UUID { primaryPipeline.currentID }
    func isLiveCaption(_ id: UUID) -> Bool { activePipelines.contains { $0.currentID == id } }
    private var started = Date()
    private var recordingSessionID = UUID()
    @Published var liveTranslationPacing: LiveTranslationPacing = LiveTranslationPacing(rawValue: UserDefaults.standard.string(forKey: "LiveTranslationPacing") ?? "balanced") ?? .balanced {
        didSet { UserDefaults.standard.set(liveTranslationPacing.rawValue, forKey: "LiveTranslationPacing") }
    }
    /// FR-006 "dịch sớm": translate the sentence still being spoken. On by default (data-model.md).
    @Published var earlyTranslation: Bool = {
        SubtitleDisplayPreferences.applyEarlyTranslationDefault()
        return SubtitleDisplayPreferences.load().earlyTranslation
    }() {
        didSet { UserDefaults.standard.set(earlyTranslation, forKey: "TransTools_EarlyTranslation") }
    }

    func hasCurrentTranslation(for caption: Caption) -> Bool {
        let role = caption.streamRole ?? primaryRole
        return pipelines[role]?.hasCurrentTranslation(for: caption) ?? false
    }
    private var rotationTask: Task<Void, Never>?
    private var session = UUID()
    private var activeKey = ""
    private var overlay: NSWindow?

    @Published var storageError: String?
    @Published var pendingConversationID: UUID?
    @Published var selectedNotebookTab: Int = UserDefaults.standard.object(forKey: "SelectedNotebookTab") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(selectedNotebookTab, forKey: "SelectedNotebookTab") }
    }
    @Published var selectedSettingsSection: Int = UserDefaults.standard.object(forKey: "SelectedSettingsSection") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(selectedSettingsSection, forKey: "SelectedSettingsSection") }
    }
    /// The settings page on screen (chosen in the drill-down sidebar).
    @Published var activeSettingsSection: Int = UserDefaults.standard.object(forKey: "ActiveSettingsSection") as? Int ?? 0 {
        didSet { UserDefaults.standard.set(activeSettingsSection, forKey: "ActiveSettingsSection") }
    }
    @Published var showSettingsSheet: Bool = false
    @Published var showAboutSheet: Bool = false
    @Published var isOverlayVisible: Bool = false
    private var mascotInSubtitleHUD = false

    func setMascotInSubtitleHUD(_ visible: Bool) {
        guard mascotInSubtitleHUD != visible else { return }
        mascotInSubtitleHUD = visible
        if visible {
            mascotWindow?.orderOut(nil)
            mascotWindow?.contentView = nil
        } else if isFloatingMascotVisible {
            showFloatingMascot()
        }
    }

    // MARK: - System Permissions & Launch at Login Management
    @Published var hasScreenCapturePermission: Bool = CGPreflightScreenCaptureAccess()
    @Published var hasMicrophonePermission: Bool = (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
    @Published var hasSpeechRecognitionPermission: Bool = (SFSpeechRecognizer.authorizationStatus() == .authorized)
    @Published var hasAccessibilityPermission: Bool = AXIsProcessTrusted()
    @Published var isLaunchAtLoginEnabled: Bool = false

    var hasAllEssentialPermissions: Bool {
        hasScreenCapturePermission && hasMicrophonePermission && hasSpeechRecognitionPermission
    }

    func checkAllPermissions() {
        hasScreenCapturePermission = CGPreflightScreenCaptureAccess()
        hasMicrophonePermission = (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        hasSpeechRecognitionPermission = (SFSpeechRecognizer.authorizationStatus() == .authorized)
        hasAccessibilityPermission = AXIsProcessTrusted()
        updateLaunchAtLoginStatus()
    }

    func updateLaunchAtLoginStatus() {
        if #available(macOS 13.0, *) {
            isLaunchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
        }
    }

    func setLaunchAtLogin(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    if SMAppService.mainApp.status == .enabled {
                        try? SMAppService.mainApp.unregister()
                    }
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                print("Lỗi cấu hình Launch at Login: \(error)")
            }
            updateLaunchAtLoginStatus()
        }
    }

    func requestMicrophonePermission() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
            DispatchQueue.main.async {
                self?.checkAllPermissions()
            }
        }
    }

    func requestSpeechRecognitionPermission() {
        SFSpeechRecognizer.requestAuthorization { [weak self] _ in
            DispatchQueue.main.async {
                self?.checkAllPermissions()
            }
        }
    }

    func requestScreenCapturePermission() {
        triggerScreenCapturePrompt()
        openPermissionSettings(for: .screenCapture)
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPermissionSettings(for: .accessibility)
    }

    init() {
        AIRouter.migrateLegacyChoicesIfNeeded()
        // Subtitle translation defaults to Apple; latency depends on model readiness and text length.
        let savedProviderRaw = UserDefaults.standard.string(forKey: "AIProvider") ?? "apple"
        let initialProvider = AIProvider(rawValue: savedProviderRaw) ?? .apple
        self.provider = initialProvider
        self.key = CredentialStore.read(for: initialProvider)
        var savedModel = UserDefaults.standard.string(forKey: "AIModel_\(initialProvider.rawValue)") ?? initialProvider.defaultModel
        if initialProvider == .gemini && (savedModel.isEmpty || savedModel == "gemini-1.5-flash") {
            savedModel = initialProvider.defaultModel
            UserDefaults.standard.set(savedModel, forKey: "AIModel_\(initialProvider.rawValue)")
        }
        self.modelName = savedModel
        self.availableModels = initialProvider.defaultModels

        // 2. AI Meeting Co-Pilot (Phân tích & gợi ý câu trả lời): Default to Gemini / Cloud AI
        let savedCoPilotRaw = UserDefaults.standard.string(forKey: "AICoPilotProvider") ?? "gemini"
        let initialCoPilot = AIProvider(rawValue: savedCoPilotRaw) ?? .gemini
        self.coPilotProvider = initialCoPilot
        self.coPilotKey = CredentialStore.read(for: initialCoPilot)
        var savedCoPilotModel = UserDefaults.standard.string(forKey: "AICoPilotModel_\(initialCoPilot.rawValue)") ?? initialCoPilot.defaultModel
        if initialCoPilot == .gemini && (savedCoPilotModel.isEmpty || savedCoPilotModel == "gemini-1.5-flash") {
            savedCoPilotModel = initialCoPilot.defaultModel
            UserDefaults.standard.set(savedCoPilotModel, forKey: "AICoPilotModel_\(initialCoPilot.rawValue)")
        }
        self.coPilotModel = savedCoPilotModel
        self.availableCoPilotModels = initialCoPilot.defaultModels

        for pipeline in pipelines.values { pipeline.host = self }
        Task { [weak self] in
            await self?.refresh()
            // The mascot is the launch surface; the dashboard opens on demand.
            self?.showFloatingMascot()
        }
        loadSessions()
        preferConfiguredAIIfNeeded()

        MeetingModel.shared = self
        GlobalHotkeyManager.shared.registerHotkeys()
        WritingSelectionButton.shared.refresh()
        checkAllPermissions()

        // 3. Tự động kiểm tra bản cập nhật mới sau 3 giây khởi động
        Task { @MainActor in
            let autoCheck = UserDefaults.standard.object(forKey: "AutoCheckUpdates") as? Bool ?? true
            if autoCheck {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                AppUpdater.shared.checkForUpdates(userInitiated: false)
            }
        }
    }

    func restartApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }

    func triggerScreenCapturePrompt() {
        CGRequestScreenCaptureAccess()
    }

    func promptPermissionSettings(for type: AppPermissionType) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let alert = CenteredPermissionAlert()
            alert.icon = NSApp.applicationIconImage
            alert.alertStyle = .warning
            alert.messageText = "Cần cấp quyền: \(type.title)"
            alert.informativeText = type.message
            alert.addButton(withTitle: "Mở Cài đặt hệ thống")
            alert.addButton(withTitle: "Để sau")

            // Đảm bảo popup confirm LUÔN nổi trên ứng dụng, không bị nằm dưới App hiện có
            alert.window.level = .floating
            NSApp.activate(ignoringOtherApps: true)
            alert.window.center()

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                self.openPermissionSettings(for: type)
            }
        }
    }

    func openPermissionSettings(for type: AppPermissionType) {
        if type == .screenCapture {
            triggerScreenCapturePrompt()
        }
        guard let url = URL(string: type.settingsURLString) else { return }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open(url, configuration: config) { app, error in
            DispatchQueue.main.async {
                // Đảm bảo cửa sổ Cài đặt hệ thống (System Settings) nổi lên TRÊN ứng dụng hiện có
                if let settingsApp = app ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first {
                    if #available(macOS 14.0, *) {
                        NSApp.yieldActivation(to: settingsApp)
                        settingsApp.activate()
                    } else {
                        settingsApp.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
                    }
                }
            }
        }

        // Kích hoạt bổ sung sau 0.25s để đảm bảo System Settings không bị ứng dụng hiện có đè lên
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            if let settingsApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first {
                if #available(macOS 14.0, *) {
                    NSApp.yieldActivation(to: settingsApp)
                    settingsApp.activate()
                } else {
                    settingsApp.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
                }
            }
        }
    }

    func openScreenCaptureSettings() {
        openPermissionSettings(for: .screenCapture)
    }

    private var lastApplicationsRefresh: Date = .distantPast

    func refresh(userInitiated: Bool = false) async {
        let now = Date()
        if !userInitiated && !applications.isEmpty && now.timeIntervalSince(lastApplicationsRefresh) < 8.0 {
            return
        }
        lastApplicationsRefresh = now
        let hasAccess = CGPreflightScreenCaptureAccess()
        if hasAccess {
            if warning.localizedCaseInsensitiveContains("TCC") || warning.localizedCaseInsensitiveContains("màn hình") {
                warning = ""
            }
        } else if userInitiated {
            warning = "Chưa cấp quyền Ghi màn hình & Âm thanh hệ thống. Hãy cấp quyền trong Cài đặt hệ thống."
            promptPermissionSettings(for: .screenCapture)
        }
        do {
            let apps = try await pipelines[.partner]!.capture.applications()
            self.applications = apps
            if warning.localizedCaseInsensitiveContains("TCC") || warning.localizedCaseInsensitiveContains("màn hình") {
                warning = ""
            }
        } catch {
            let msg = error.localizedDescription
            if msg.localizedCaseInsensitiveContains("TCC") || msg.localizedCaseInsensitiveContains("declined") || !hasAccess {
                warning = "Chưa cấp quyền Ghi màn hình & Âm thanh hệ thống. Hãy cấp quyền trong Cài đặt hệ thống."
                if userInitiated {
                    promptPermissionSettings(for: .screenCapture)
                }
            } else {
                warning = "Không lấy được danh sách ứng dụng: \(msg)"
            }
        }
    }

    var subtitleEngineLabel: String {
        if provider == .apple { return "Translate · local" }
        if provider == .free || activeKey.isEmpty { return "Google Dịch · online" }
        return "\(provider.shortName) · online"
    }

    func setProvider(_ newProvider: AIProvider) {
        UserDefaults.standard.set(true, forKey: "TranslationProviderExplicitChoice")
        guard provider != newProvider else { return }
        provider = newProvider
        UserDefaults.standard.set(newProvider.rawValue, forKey: "AIProvider")
        key = CredentialStore.read(for: newProvider)
        activeKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        var savedModel = UserDefaults.standard.string(forKey: "AIModel_\(newProvider.rawValue)") ?? newProvider.defaultModel
        if newProvider == .gemini && (savedModel.isEmpty || savedModel == "gemini-1.5-flash") {
            savedModel = newProvider.defaultModel
            UserDefaults.standard.set(savedModel, forKey: "AIModel_\(newProvider.rawValue)")
        }
        modelName = savedModel
        availableModels = newProvider.defaultModels
        modelFetchMessage = ""
        if coPilotProvider == newProvider && coPilotKey.isEmpty {
            coPilotKey = activeKey
        }
        if !activeKey.isEmpty {
            Task { await fetchModels() }
        }
        if running {
            status = "Đang nghe \(sourceLanguage.displayName) và dịch sang \(targetLanguage.displayName) (\(subtitleEngineLabel))"
        }
    }

    func updateModelName(_ newModel: String, for targetProvider: AIProvider) {
        if provider == targetProvider {
            modelName = newModel
            UserDefaults.standard.set(newModel, forKey: "AIModel_\(targetProvider.rawValue)")
            if running {
                status = "Đang nghe \(sourceLanguage.displayName) và dịch sang \(targetLanguage.displayName) (\(provider.shortName) • \(modelName))"
            }
        } else {
            UserDefaults.standard.set(newModel, forKey: "AIModel_\(targetProvider.rawValue)")
        }
        if coPilotProvider == targetProvider {
            coPilotModel = newModel
            UserDefaults.standard.set(newModel, forKey: "AICoPilotModel_\(targetProvider.rawValue)")
        }
    }

    func fetchModels() async {
        guard !isFetchingModels else { return }
        let targetProvider = provider
        let apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            modelFetchMessage = "Vui lòng nhập API Key trước khi lấy model."
            return
        }
        isFetchingModels = true
        modelFetchMessage = ""
        do {
            let list = try await AITranslator.fetchModels(for: targetProvider, key: apiKey)
            guard provider == targetProvider, key.trimmingCharacters(in: .whitespacesAndNewlines) == apiKey else { isFetchingModels = false; return }
            if !list.isEmpty {
                availableModels = list
                if coPilotProvider == provider {
                    availableCoPilotModels = list
                }
                modelFetchMessage = list.contains(modelName)
                    ? "Đã tải \(list.count) model khả dụng từ \(provider.shortName)."
                    : "Model đã lưu không có trong danh sách mới. Hãy chọn model khả dụng."
            } else {
                modelFetchMessage = "Không có model phù hợp."
            }
        } catch {
            modelFetchMessage = "Lỗi: \(error.localizedDescription)"
        }
        isFetchingModels = false
    }

    func acceptResolvedModel(_ notification: Notification) {
        guard let raw = notification.userInfo?["provider"] as? String,
              let target = AIProvider(rawValue: raw),
              let previous = notification.userInfo?["previous"] as? String,
              let resolved = notification.userInfo?["model"] as? String else { return }
        if provider == target && modelName == previous { updateModelName(resolved, for: target) }
        if coPilotProvider == target && coPilotModel == previous {
            coPilotModel = resolved
            UserDefaults.standard.set(resolved, forKey: "AICoPilotModel_\(target.rawValue)")
        }
    }

    func testAIConnection() async {
        guard !isTestingAI else { return }
        guard case .ready(let ref, _) = AIRouter.availability(for: .quick) else {
            aiTestMessage = "Thêm API key hoặc bật Apple Intelligence trong Cài đặt › AI trước khi kiểm tra."
            return
        }
        isTestingAI = true; aiTestMessage = "Đang gọi thử AI…"
        defer { isTestingAI = false }
        let connName = AIConnections.connection(ref.connectionID)?.name ?? ref.connectionID
        do {
            _ = try await AI.generateText(AIRequest(model: ref, messages: [.user("Reply with exactly: Hello!")], maxTokens: 32), timeout: 25)
            aiTestMessage = "Kết nối thành công · \(connName) · \(ref.model)"
        } catch { aiTestMessage = "Chưa kết nối được: \(error.localizedDescription)" }
    }

    func saveSettings() {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try CredentialStore.save(trimmedKey, for: provider)
            UserDefaults.standard.set(modelName, forKey: "AIModel_\(provider.rawValue)")
            UserDefaults.standard.set(provider.rawValue, forKey: "AIProvider")
            activeKey = trimmedKey
            if coPilotProvider == provider {
                coPilotKey = trimmedKey
            }
            status = "Đã lưu thiết lập \(provider.displayName)."
        } catch {
            warning = "Không lưu được khóa mã hóa: \(error.localizedDescription)"
        }
    }

    func setCoPilotProvider(_ newProvider: AIProvider) {
        guard coPilotProvider != newProvider else { return }
        coPilotProvider = newProvider
        UserDefaults.standard.set(newProvider.rawValue, forKey: "AICoPilotProvider")
        coPilotKey = CredentialStore.read(for: newProvider)
        var savedModel = UserDefaults.standard.string(forKey: "AICoPilotModel_\(newProvider.rawValue)") ?? newProvider.defaultModel
        if newProvider == .gemini && (savedModel.isEmpty || savedModel == "gemini-1.5-flash") {
            savedModel = newProvider.defaultModel
            UserDefaults.standard.set(savedModel, forKey: "AICoPilotModel_\(newProvider.rawValue)")
        }
        coPilotModel = savedModel
        availableCoPilotModels = newProvider.defaultModels
        coPilotFetchMessage = ""
        if provider == newProvider && key.isEmpty {
            key = coPilotKey
            activeKey = coPilotKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let apiKey = coPilotKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !apiKey.isEmpty {
            Task { await fetchCoPilotModels() }
        }
    }

    func fetchCoPilotModels() async {
        let apiKey = coPilotKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else {
            coPilotFetchMessage = "Vui lòng nhập API Key trước khi lấy model."
            return
        }
        isFetchingCoPilotModels = true
        coPilotFetchMessage = ""
        do {
            let list = try await AITranslator.fetchModels(for: coPilotProvider, key: apiKey)
            if !list.isEmpty {
                availableCoPilotModels = list
                if provider == coPilotProvider {
                    availableModels = list
                }
                if !list.contains(coPilotModel) {
                    coPilotModel = list.first ?? coPilotModel
                }
                coPilotFetchMessage = "Đã tải \(list.count) model khả dụng từ \(coPilotProvider.shortName)."
            } else {
                coPilotFetchMessage = "Không có model phù hợp."
            }
        } catch {
            coPilotFetchMessage = "Lỗi: \(error.localizedDescription)"
        }
        isFetchingCoPilotModels = false
    }

    func saveCoPilotSettings() {
        let trimmedKey = coPilotKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try CredentialStore.save(trimmedKey, for: coPilotProvider)
            UserDefaults.standard.set(coPilotModel, forKey: "AICoPilotModel_\(coPilotProvider.rawValue)")
            UserDefaults.standard.set(coPilotProvider.rawValue, forKey: "AICoPilotProvider")
            if provider == coPilotProvider {
                key = trimmedKey
                activeKey = trimmedKey
                modelName = coPilotModel
                UserDefaults.standard.set(coPilotModel, forKey: "AIModel_\(provider.rawValue)")
            }
        } catch {
            warning = "Không lưu được khóa mã hóa: \(error.localizedDescription)"
        }
    }

    func saveKeyForProvider(_ newKey: String, for targetProvider: AIProvider) {
        let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try CredentialStore.save(trimmedKey, for: targetProvider)
            if provider == targetProvider {
                key = trimmedKey
                activeKey = trimmedKey
            }
            if coPilotProvider == targetProvider {
                coPilotKey = trimmedKey
            }
            if !trimmedKey.isEmpty {
                Task {
                    if let list = try? await AITranslator.fetchModels(for: targetProvider, key: trimmedKey), !list.isEmpty {
                        await MainActor.run {
                            if self.provider == targetProvider {
                                self.availableModels = list
                            }
                            if self.coPilotProvider == targetProvider {
                                self.availableCoPilotModels = list
                            }
                        }
                    }
                }
            }
        } catch {
            warning = "Không lưu được khóa mã hóa: \(error.localizedDescription)"
        }
    }

    func start() async {
        guard !busy, !running else { return }
        guard !source.isEmpty else {
            warning = "Hãy chọn nguồn âm thanh trước khi bắt đầu."
            PanelRouter.open(.meeting)
            return
        }
        busy = true; warning = ""; defer { busy = false }
        if SFSpeechRecognizer.authorizationStatus() != .authorized {
            let authorized = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
            guard authorized else {
                warning = "Cần quyền Speech Recognition trong System Settings → Privacy & Security."
                promptPermissionSettings(for: .speechRecognition)
                return
            }
        }
        do {
            if source == "microphone" {
                if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
                    let allowed = await AVCaptureDevice.requestAccess(for: .audio)
                    guard allowed else {
                        warning = "Cần cấp quyền Microphone."
                        promptPermissionSettings(for: .microphone)
                        return
                    }
                }
            } else if source.isEmpty {
                warning = "Hãy chọn nguồn âm thanh."
                return
            } else {
                let hasAccess = CGPreflightScreenCaptureAccess()
                if !hasAccess {
                    warning = "Chưa cấp quyền Ghi màn hình & Âm thanh hệ thống. Hãy cấp quyền trong Cài đặt hệ thống."
                    promptPermissionSettings(for: .screenCapture)
                    return
                }
            }
            activeKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            var roles = MeetingStreamCoordinator.roles(source: source, meEnabled: meStreamEnabled)
            // A missing microphone permission blocks only the Tôi stream (T041).
            var meIssue: MeetingStreamIssue?
            if primaryRole == .partner, roles.contains(.me),
               AVCaptureDevice.authorizationStatus(for: .audio) != .authorized,
               !(await AVCaptureDevice.requestAccess(for: .audio)) {
                meIssue = MeetingStreamIssue(reason: .microphonePermission, action: .openPrivacySettings)
                roles.removeAll { $0 == .me }
            }
            activeRoles = roles
            showsStreamLabels = roles.count > 1
            var primaryConfig = primaryPipeline.config
            primaryConfig.audioSource = source
            primaryConfig.sourceLanguage = sourceLanguage
            primaryConfig.targetLanguage = targetLanguage
            primaryConfig.provider = provider.rawValue
            primaryPipeline.update(config: primaryConfig)
            if primaryRole == .partner, let mePipeline = pipelines[.me] {
                // The user answers in the meeting's target language, translated back to the source.
                var meConfig = mePipeline.config
                meConfig.audioSource = MeetingStreamConfig.microphoneSource
                meConfig.sourceLanguage = targetLanguage
                meConfig.targetLanguage = sourceLanguage
                meConfig.provider = provider.rawValue
                mePipeline.update(config: meConfig)
                mePipeline.voiceProcessing = activeRoles.contains(.me)
            }
            primaryPipeline.voiceProcessing = false
            let perStream = MeetingStreamCoordinator.maxConcurrentTranslations(streamCount: activeRoles.count)
            pipelines.values.forEach { $0.maxConcurrentTranslations = perStream }
            for role in roles { pipelines[role]?.config.save() }
            meetingAssistantDraft.resetSession()
            subtitleQuick.resetSession()
            miniTools.state.translation.resetSession()
            started = Date(); recordingSessionID = UUID(); captions = []; lastAudio = nil; hasReceivedAudio = false; session = UUID()
            latencyWarnings = [:]; showsFilteredCaptions = false
            activePipelines.forEach { $0.prepareForNewSession() }
            if let meIssue, let mePipeline = pipelines[.me] {
                mePipeline.prepareForNewSession()
                mePipeline.apply(.fail(meIssue, recoverable: false))
                warning = meIssue.formatted(role: .me)
            }
            MeetingInsightsStore.shared.reset(sessionID: recordingSessionID)
            MeetingQAStore.shared.reset()
            healthReminderFiredCount = 0
            running = true
            TTSService.shared.meetingDidStart(source: sourceLanguage, target: targetLanguage)
            recordingSourceName = currentSourceName()
            beginMeetingCheckpoints()
            status = "Đang kết nối luồng âm thanh..."
            for pipeline in activePipelines {
                do { try startRecognitionAskingForServerConsent(pipeline) }
                catch where pipeline.role != primaryRole { blockSecondaryStream(pipeline, reason: .recognitionFailed, error: error) }
            }
            rotationTask?.cancel()
            rotationTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 2_000_000_000) }
                    catch { return }
                    guard let self, self.running else { break }
                    await MainActor.run {
                        self.activePipelines.forEach { $0.rotateSpeechSessionIfNeeded() }
                        self.checkHealthReminder()
                    }
                }
            }
            // A failed app-specific capture never widens the selected source:
            // unrelated audio would contaminate captions and AI context.
            for pipeline in activePipelines {
                do { try await pipeline.startCapture() }
                catch where pipeline.role != primaryRole { blockSecondaryStream(pipeline, reason: .captureFailed, error: error) }
            }
            status = "Đang nghe \(sourceLanguage.displayName) và dịch sang \(targetLanguage.displayName) (\(subtitleEngineLabel) · \(primaryPipeline.recognitionLabel))"
            if isTwoStreamMeeting {
                status += " · Tôi: \(targetLanguage.displayName) → \(sourceLanguage.displayName). Nên dùng tai nghe để micro không thu lại tiếng loa."
                checkReverseLanguagePack()
            }
        } catch { await fail(error) }
    }

    /// Open the compact meeting view only after capture starts successfully.
    func startFromMascot() async {
        guard !busy, !running else { return }
        if source.isEmpty { source = "system" }
        mascotQuickSubtitle.connect(self)
        MascotWordQuizController.shared.connect(self)
        mascotQuickSubtitle.showCompact()
        await start()
        guard running else {
            mascotQuickSubtitle.hideCompact()
            PanelRouter.open(.meeting)
            return
        }
    }

    func stop() async {
        guard !finishingMeeting else { return }
        finishingMeeting = true
        busy = true
        defer { finishingMeeting = false; busy = false }
        let checkpoint = checkpointTask
        checkpointTask?.cancel(); checkpointTask = nil
        await checkpoint?.value
        // Freeze recognition before draining translations. Keep the session token
        // valid so the final in-flight result can still reach its original row.
        rotationTask?.cancel(); rotationTask = nil
        for pipeline in activePipelines { await pipeline.finishForStop() }
        TTSService.shared.stop()
        TTSService.shared.meetingDidStop()
        let deadline = Date().addingTimeInterval(8)
        status = "Đang hoàn tất bản dịch và lưu cuộc họp…"
        while activePipelines.contains(where: \.isTranslating), Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let pendingCount = subtitleMode == .originalOnly ? 0 : captions.filter { caption in
            (pipelines[caption.streamRole ?? primaryRole]?.isPending(caption) ?? false)
        }.count
        running = false; session = UUID()
        rotationTask?.cancel(); rotationTask = nil
        activePipelines.forEach { $0.resetAfterStop() }
        if !captions.isEmpty {
            saveCurrentSession()
            if storageError == nil {
                do { try await MeetingCheckpointStore.shared.remove(sessionID: recordingSessionID, from: checkpointFileURL) }
                catch { warning = "Đã lưu Sổ tay; bản khôi phục vẫn được giữ lại." }
            }
            if storageError == nil {
                status = "Đã dừng. Cuộc họp đã được lưu vào Sổ tay."
                if pendingCount > 0 {
                    warning = "Đã giữ toàn bộ lời nhận diện. Còn \(pendingCount) đoạn chưa dịch xong; không xóa lời gốc."
                }
            }
            if storageError == nil, AIRouter.availability(for: .smart).model != nil,
               let savedID = sessions.first(where: { $0.id == recordingSessionID })?.id {
                let transcript = captions.map { "[\(Self.timestamp($0.start))] \($0.original)" }.joined(separator: "\n")
                let domain = domainSpecialty
                Task { [weak self] in
                    do {
                        let summary = try await AITranslator.summarizeMeeting(transcript, domain: domain)
                        guard let self, let index = self.sessions.firstIndex(where: { $0.id == savedID }) else { return }
                        let existing = self.sessions[index].notes
                        self.updateSessionNotes(id: savedID, notes: existing + (existing.isEmpty ? "" : "\n\n") + "Tóm tắt cuộc họp\n" + summary)
                    } catch {
                        self?.warning = "Đã lưu phụ đề. Chưa thể tóm tắt cuộc họp: \(error.localizedDescription)"
                    }
                }
            }
        } else {
            status = "Đã dừng. Chọn nguồn âm thanh để bắt đầu phiên mới."
        }
    }
    func prepareForTermination() async -> Bool {
        // A user may quit while the HUD is already finalizing the meeting.
        while finishingMeeting { try? await Task.sleep(for: .milliseconds(100)) }
        if running { await stop() }
        return captions.isEmpty || storageError == nil
    }

    private func fail(_ error: Error) async {
        guard (running || busy), !finishingMeeting else { return }
        await stop()
        let msg = error.localizedDescription
        if msg.localizedCaseInsensitiveContains("TCC") || msg.localizedCaseInsensitiveContains("declined") {
            warning = "Chưa cấp quyền Ghi màn hình & Âm thanh hệ thống. Hãy cấp quyền trong Cài đặt hệ thống."
            promptPermissionSettings(for: .screenCapture)
        } else {
            warning = msg
        }
    }

    private func checkHealthReminder() {
        guard running, healthReminderMinutes > 0 else { return }
        let elapsedMinutes = Int(Date().timeIntervalSince(started) / 60)
        let expectedCount = elapsedMinutes / healthReminderMinutes
        if expectedCount > healthReminderFiredCount {
            healthReminderFiredCount = expectedCount
            let mins = expectedCount * healthReminderMinutes
            showSpeechBubble(
                word: "Đến giờ giải lao rồi 🌱",
                meaning: "Bạn đã họp liên tục hơn \(mins) phút. Hãy uống một ngụm nước ấm, chớp mắt và thả lỏng vai một chút nhé!",
                phonetic: "",
                context: "⏰ Trợ lý sức khỏe công thái học",
                sourceApp: "Trans Tools Health"
            )
            mascotIdleActivity = .sippingTea
        }
    }

    private var recognitionTrace = MeetingRecognitionTrace.fromEnvironment()
    @Published private(set) var recognitionTraceURL: URL?
    var recognitionTraceEnabled: Bool { recognitionTrace != nil }

    func toggleRecognitionTrace() {
        if recognitionTrace != nil {
            recognitionTraceURL = recognitionTrace?.destination
            recognitionTrace = nil
            return
        }
        guard !running else { return }
        let alert = NSAlert()
        alert.messageText = "Bật nhật ký kiểm thử nhận dạng?"
        alert.informativeText = "Nhật ký chứa lời nói nhận dạng và thời gian từng từ, chỉ lưu trên máy (tối đa 10 MB). Hãy dùng audio mẫu, không dùng cuộc họp riêng. Nhật ký tự tắt khi thoát app."
        alert.addButton(withTitle: "Bật để kiểm thử")
        alert.addButton(withTitle: "Hủy")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("TransTools/Diagnostics", isDirectory: true)
        let url = directory.appendingPathComponent("recognition-\(UUID().uuidString).jsonl")
        recognitionTrace = MeetingRecognitionTrace(url: url)
        recognitionTraceURL = url
    }

    func revealRecognitionTrace() {
        guard let url = recognitionTrace?.destination ?? recognitionTraceURL,
              FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private var lastSuggestionRequest = Date.distantPast
    private var meetingAssistWindow: NSWindow?
    let meetingAssistantDraft = MeetingAssistantDraftStore()
    @Published var subtitleAssistantVisible = UserDefaults.standard.bool(forKey: "SubtitleAssistantVisible") {
        didSet { UserDefaults.standard.set(subtitleAssistantVisible, forKey: "SubtitleAssistantVisible") }
    }
    func showAssistantInSubtitles() {
        closeSeparateMeetingAssistant()
        showOverlay()
        subtitleAssistantVisible = true
        setSubtitleAssistantExpanded(true)
        overlay?.makeKeyAndOrderFront(nil)
    }
    @Published private(set) var meetingAssistantInSeparateWindow = false
    func separateMeetingAssistantDidClose() {
        meetingAssistantInSeparateWindow = false
    }
    func closeSeparateMeetingAssistant() {
        meetingAssistantInSeparateWindow = false
        meetingAssistWindow?.close()
    }
    func showMeetingAssistBoard() {
        meetingAssistantInSeparateWindow = true
        if let window = meetingAssistWindow { window.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 560), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("meeting-assist-board")
        window.title = "Trợ giúp cuộc họp"
        window.contentView = NSHostingView(rootView: MeetingWorkspaceView(model: self))
        window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 560, height: 420)
        meetingAssistWindow = window; window.center(); window.makeKeyAndOrderFront(nil)
    }

    func generateSuggestions(for customText: String? = nil) {
        meetingSuggestionsEnabled = true
        let latestUtterance = customText ?? captions.last(where: { !$0.original.isEmpty })?.original ?? ""
        guard !latestUtterance.isEmpty, !isGeneratingSuggestions else { return }
        if customText != nil && Date().timeIntervalSince(lastSuggestionRequest) < 30 { return }
        guard AIRouter.isAnyModelReady else { return }
        lastSuggestionRequest = Date()

        suggestionTask?.cancel()
        let domain = domainSpecialty
        let replyLanguage: AppLanguage = sourceLanguage == .vietnamese ? targetLanguage : sourceLanguage

        // Gather deep conversation context (last 8-10 captions with original & translation)
        let recentCaptions = captions.suffix(10).compactMap { caption -> String? in
            let orig = caption.original.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !orig.isEmpty else { return nil }
            let trans = caption.vietnamese.trimmingCharacters(in: .whitespacesAndNewlines)
            return trans.isEmpty ? orig : "\(orig) (Dịch: \(trans))"
        }

        suggestionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isGeneratingSuggestions = true
            defer { self.isGeneratingSuggestions = false }

            let results = await AITranslator.suggestReplies(
                recentContext: recentCaptions,
                latestUtterance: latestUtterance,
                targetLanguage: replyLanguage,
                domain: domain
            )
            guard !Task.isCancelled else { return }
            self.suggestedReplies = results
        }
    }

    private var subtitleFrameBeforeAssistant: NSRect?
    private var subtitleFrameWithAssistant: NSRect?
    func setSubtitleAssistantExpanded(_ expanded: Bool) {
        guard let panel = overlay else { return }
        if expanded {
            guard subtitleFrameBeforeAssistant == nil else { return }
            subtitleFrameBeforeAssistant = panel.frame
            let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? panel.frame
            var frame = panel.frame
            frame.size.width = min(screen.width, max(frame.width + 340, 920))
            frame.size.height = min(screen.height, frame.height)
            frame.origin.x = min(max(screen.minX, frame.minX), screen.maxX - frame.width)
            frame.origin.y = min(max(screen.minY, frame.minY), screen.maxY - frame.height)
            subtitleFrameWithAssistant = frame
            panel.setFrame(frame, display: true, animate: false)
        } else if let previous = subtitleFrameBeforeAssistant {
            subtitleFrameBeforeAssistant = nil
            let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? previous
            let resized = MeetingAssistantLayout.preservingResize(previous: previous, expanded: subtitleFrameWithAssistant ?? panel.frame, current: panel.frame)
            subtitleFrameWithAssistant = nil
            let restored = MeetingAssistantLayout.restoredFrame(previous: resized, current: panel.frame, screen: screen)
            panel.setFrame(restored, display: true, animate: false)
        }
    }

    func showOverlay() {
        PopupPresentation.beginAction()
        miniTools.hide()
        if let overlay {
            PopupPresentation.constrain(overlay)
            PopupPresentation.registerAction(overlay, onHide: { [weak self] in self?.hideOverlay() })
            overlay.orderFrontRegardless()
            isOverlayVisible = true
            if UserDefaults.standard.object(forKey: "SubtitleQuickInputVisible") as? Bool ?? true { ensureSubtitleComposerSpace() }
            return
        }

        var initialRect: NSRect
        let savedX = UserDefaults.standard.double(forKey: "OverlayWindowX")
        let savedY = UserDefaults.standard.double(forKey: "OverlayWindowY")
        let savedW = UserDefaults.standard.double(forKey: "OverlayWindowW")
        let savedH = UserDefaults.standard.double(forKey: "OverlayWindowH")

        // Wider and more comfortable default width (780pt) for dual-language subtitles
        let defaultW: CGFloat = 780
        let defaultH: CGFloat = 180
        let w: CGFloat = (savedW >= 500) ? savedW : defaultW
        let h: CGFloat = max(280, (savedH >= 90) ? savedH : defaultH)

        if savedX > 50 && savedY > 50 {
            initialRect = NSRect(x: savedX, y: savedY, width: w, height: h)
        } else if let screen = NSScreen.main {
            let v = screen.visibleFrame
            initialRect = NSRect(x: v.midX - (w / 2), y: v.minY + 60, width: w, height: h)
        } else {
            initialRect = NSRect(x: 200, y: 120, width: w, height: h)
        }

        let panel = FloatingSubtitlePanel(
            contentRect: initialRect,
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.title = "Phụ đề trực tiếp"
        panel.identifier = NSUserInterfaceItemIdentifier("meeting-subtitle-hud")
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 380, height: 150)
        panel.sharingType = UserDefaults.standard.bool(forKey: SubtitleDisplayPreferences.Key.hideFromScreenSharing) ? .none : .readOnly
        panel.contentView = OverlayHostingView(rootView: FloatingSubtitleView(model: self))

        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak panel] _ in
            guard let frame = panel?.frame else { return }
            UserDefaults.standard.set(Double(frame.origin.x), forKey: "OverlayWindowX")
            UserDefaults.standard.set(Double(frame.origin.y), forKey: "OverlayWindowY")
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: panel,
            queue: .main
        ) { [weak panel, weak self] _ in
            MainActor.assumeIsolated {
                guard let frame = panel?.frame else { return }
                var size = frame.size
                if let previous = self?.subtitleFrameBeforeAssistant, let expanded = self?.subtitleFrameWithAssistant {
                    size = MeetingAssistantLayout.preservingResize(previous: previous, expanded: expanded, current: frame).size
                }
                UserDefaults.standard.set(Double(size.width), forKey: "OverlayWindowW")
                UserDefaults.standard.set(Double(size.height), forKey: "OverlayWindowH")
            }
        }

        overlay = panel
        PopupPresentation.constrain(panel)
        PopupPresentation.registerAction(panel, onHide: { [weak self] in self?.hideOverlay() })
        if subtitleAssistantVisible { setSubtitleAssistantExpanded(true) }
        panel.orderFrontRegardless()
        isOverlayVisible = true
    }

    /// FR-021: keep the subtitle panel out of screen sharing and recordings where the
    /// capturing app honours `sharingType` (research.md R10; verified per app in T058).
    func setSubtitleHiddenFromScreenSharing(_ hidden: Bool) {
        UserDefaults.standard.set(hidden, forKey: SubtitleDisplayPreferences.Key.hideFromScreenSharing)
        overlay?.sharingType = hidden ? .none : .readOnly
    }

    func positionOverlay(atTop: Bool) {
        showOverlay()
        guard let overlay, let screen = overlay.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        var frame = overlay.frame
        frame.size.width = min(frame.width, area.width - 32)
        frame.origin.x = area.midX - frame.width / 2
        frame.origin.y = atTop ? area.maxY - frame.height - 20 : area.minY + 80
        overlay.setFrame(frame, display: true)
        UserDefaults.standard.set(atTop ? "top" : "bottom", forKey: "OverlayPlacement")
    }

    func lockSubtitleHUD(_ locked: Bool) {
        overlay?.isMovableByWindowBackground = !locked
    }

    func resizeSubtitleHUD(side: Bool) {
        guard let overlay, let screen = overlay.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let width = side ? min(440, area.width - 32) : min(900, area.width * 0.60)
        let height: CGFloat = side ? 300 : 180
        let x = side ? area.maxX - width - 20 : area.midX - width / 2
        overlay.setFrame(NSRect(x: x, y: area.minY + 80, width: width, height: height), display: true)
    }

    func ensureSubtitleComposerSpace() {
        guard let panel = overlay, panel.frame.height < 280 else { return }
        let screen = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? panel.frame
        var frame = panel.frame
        frame.size.height = min(280, screen.height)
        frame.origin.y = max(screen.minY, min(frame.minY, screen.maxY - frame.height))
        panel.setFrame(frame, display: true)
    }

    func hideOverlay() {
        subtitleQuick.cancel()
        overlay?.orderOut(nil)
        isOverlayVisible = false
        setMascotInSubtitleHUD(false)
        mascotQuickSubtitle.refresh()
    }

    /// The subtitles' "open app" button: the Meeting panel.
    func showMainWindowFromSubtitles() {
        PanelRouter.open(.meeting)
    }

    func toggleOverlay() {
        mascotQuickSubtitle.connect(self)
        MascotWordQuizController.shared.connect(self)
        if mascotQuickSubtitle.isVisible {
            mascotQuickSubtitle.hideCompact()
        } else {
            mascotQuickSubtitle.showCompact()
        }
    }

    func clearCaptions() {
        guard !running, !finishingMeeting else {
            warning = "Dừng cuộc họp để lưu lời đã nhận trước khi xóa màn hình."
            return
        }
        captions.removeAll()
        subtitleQuick.resetSession()
        miniTools.state.translation.resetSession()
        meetingAssistantDraft.resetSession()
        pipelines.values.forEach { $0.clearTranslations() }
        liveSpeech.reset()
        TTSService.shared.clearHistory()
    }

    func export(srt: Bool) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = srt ? "TransTools.srt" : "TransTools.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let content = Self.transcriptText(captions, srt: srt)
        do { try content.write(to: url, atomically: true, encoding: .utf8) } catch { warning = error.localizedDescription }
    }
    /// The bilingual transcript as plain text (or SRT): the same rows the exports write.
    nonisolated static func transcriptText(_ captions: [Caption], srt: Bool = false) -> String {
        let rows = NotebookSubtitleExport.exportable(captions.map(\.record))
        let labels = NotebookSubtitleExport.labelsSpeakers(rows)
        return rows.enumerated().map { index, row in
            let speaker = NotebookSubtitleExport.speakerPrefix(row, labels: labels)
            if srt { return "\(index + 1)\n\(Self.timestamp(row.start)) --> \(Self.timestamp(max(row.end, row.start + 1)))\n\(speaker)\(row.original)\n\(row.vietnamese)\n" }
            return "[\(Self.timestamp(row.start))] \(speaker)\n\(row.original)\n\(row.vietnamese)\n"
        }.joined(separator: "\n")
    }
    /// Copies the bilingual transcript, also while the meeting runs (exports wait for the end).
    @discardableResult
    func copyTranscript() -> Bool {
        let text = Self.transcriptText(captions)
        guard !text.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        PanelAnnouncer.announce("Đã chép bản ghi song ngữ")
        return true
    }
    nonisolated static func timestamp(_ time: TimeInterval) -> String {
        let ms = Int(max(0, time) * 1000)
        return String(format: "%02d:%02d:%02d,%03d", ms / 3600000, (ms / 60000) % 60, (ms / 1000) % 60, ms % 1000)
    }

    // MARK: - Meeting Notebook Sessions & Persistence

    private var sessionsFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("TransTools", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("meeting_sessions.json")
    }

    func loadSessions() {
        do {
            let snapshot = try SessionStore.load(from: sessionsFileURL)
            sessions = snapshot.sessions.sorted { $0.createdAt > $1.createdAt }
            if selectedSessionID == nil { selectedSessionID = sessions.first?.id }
            recoverMeetingCheckpoint()
            if snapshot.recovered {
                storageError = "Đã khôi phục sổ tay từ bản sao lưu. Bản sao có thể chưa chứa lần lưu gần nhất; file lỗi được giữ lại khi bạn lưu tiếp."
            }
        } catch {
            storageError = "Không đọc được sổ tay. App giữ nguyên file để tránh mất dữ liệu. \(error.localizedDescription)"
        }
    }

    private var checkpointFileURL: URL {
        sessionsFileURL.deletingLastPathComponent().appendingPathComponent("meeting-in-progress.json")
    }

    private func beginMeetingCheckpoints() {
        checkpointTask?.cancel()
        let token = session
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "HH:mm • dd/MM/yyyy"
        let checkpointTitle = "Cuộc họp \(recordingSourceName) (\(formatter.string(from: started)))"
        checkpointTask = Task { [weak self] in
            var lastSaved: MeetingSession?
            var reportedError: String?
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self, self.running, !self.finishingMeeting, self.session == token else { return }
                guard !self.captions.isEmpty else { continue }
                let snapshot = MeetingSession(id: self.recordingSessionID,
                    title: checkpointTitle,
                    createdAt: self.started,
                    durationSeconds: self.captions.reduce(1) { max($0, $1.end) },
                    audioSource: self.recordingSourceName, captions: self.captions.map(\.record),
                    streams: self.sessionStreams)
                guard snapshot != lastSaved else { continue }
                do {
                    try await MeetingCheckpointStore.shared.write(snapshot, to: self.checkpointFileURL)
                    lastSaved = snapshot
                } catch {
                    // Report a failure once per meeting: re-raising it every 2 s kept the
                    // alert up and blocked the Meeting panel behind it.
                    let message = "Chưa lưu được bản khôi phục cuộc họp: \(error.localizedDescription)"
                    if reportedError != message {
                        reportedError = message
                        self.storageError = message
                    }
                }
            }
        }
    }

    private func recoverMeetingCheckpoint() {
        // A journal without its base cannot be recovered; set it aside instead of failing here.
        _ = try? MeetingCheckpointStore.setAsideOrphanJournal(for: checkpointFileURL)
        do {
            guard let recovered = try MeetingCheckpointStore.load(from: checkpointFileURL) else { return }
            let merged = MeetingCheckpointStore.merging(recovered, into: sessions)
            try persistSessions(merged)
            selectedSessionID = recovered.id
            warning = "Đã khôi phục cuộc họp trước vào Sổ tay. Nội dung được giữ đến lần lưu tự động gần nhất."
            // Leave removal to the serialized writer so a pending write cannot
            // resurrect a completed checkpoint. Recovery is idempotent on launch.
            Task {
                do { try await MeetingCheckpointStore.shared.remove(sessionID: recovered.id, from: checkpointFileURL) }
                catch { /* Keep the recovery file; notebook is already persisted. */ }
            }
        } catch {
            storageError = "Không đọc được bản khôi phục. File được giữ nguyên: \(error.localizedDescription)"
        }
    }

    private func persistSessions(_ updated: [MeetingSession]) throws {
        try SessionStore.write(updated, to: sessionsFileURL)
        sessions = updated.sorted { $0.createdAt > $1.createdAt }
        storageError = nil
    }

    /// Write first, then publish; failed writes preserve the previous notebook.
    func saveConversationSession(_ session: MeetingSession) throws {
        var updated = sessions
        if let index = updated.firstIndex(where: { $0.id == session.id }) { updated[index] = session }
        else { updated.insert(session, at: 0) }
        try persistSessions(updated)
        selectedSessionID = session.id
    }

    func saveCurrentSession(customTitle: String? = nil, notes: String = "") {
        guard !captions.isEmpty else { return }
        let now = Date()
        let elapsed = max(1, now.timeIntervalSince(started))
        let records = captions.map(\.record)

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "vi_VN")
        dateFormatter.dateFormat = "HH:mm • dd/MM/yyyy"
        let dateString = dateFormatter.string(from: started)

        let appName = recordingSourceName.isEmpty ? currentSourceName() : recordingSourceName
        let defaultTitle = customTitle ?? "Cuộc họp \(appName) (\(dateString))"

        let existing = sessions.first { $0.id == recordingSessionID }
        let newSession = MeetingSession(
            id: recordingSessionID,
            title: customTitle ?? existing?.title ?? defaultTitle,
            createdAt: started,
            durationSeconds: elapsed,
            audioSource: appName,
            notes: notes.isEmpty ? (existing?.notes ?? "") : notes,
            captions: records,
            streams: sessionStreams ?? existing?.streams
        )

        var updated = sessions
        if let idx = updated.firstIndex(where: { $0.id == newSession.id }) {
            updated[idx] = newSession
        } else {
            updated.insert(newSession, at: 0)
        }
        do {
            try persistSessions(updated)
            selectedSessionID = newSession.id
            status = "Đã lưu cuộc họp vào Sổ tay."
        } catch { storageError = "Chưa lưu được cuộc họp: \(error.localizedDescription)"; status = "Chưa lưu được cuộc họp." }
    }

    func updateSessionTitle(id: UUID, title: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        var updated = sessions; updated[index].title = title
        do { try persistSessions(updated) }
        catch { storageError = "Chưa đổi được tên: \(error.localizedDescription)" }
    }

    func updateSessionNotes(id: UUID, notes: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        var updated = sessions; updated[index].notes = notes
        do { try persistSessions(updated) }
        catch { storageError = "Chưa lưu được ghi chú: \(error.localizedDescription)" }
    }

    func deleteConversationSession(id: UUID) throws {
        try persistSessions(sessions.filter { !($0.id == id && $0.audioSource == "Luyện nói với AI") })
        if selectedSessionID == id { selectedSessionID = sessions.first?.id }
    }

    func deleteSession(id: UUID) {
        do {
            let deleted = sessions.first { $0.id == id }
            try persistSessions(sessions.filter { $0.id != id })
            lastDeletedNotebookSession = deleted
            lastDeletedNotebookSessions = []
            if selectedSessionID == id { selectedSessionID = sessions.first?.id }
        } catch { storageError = "Chưa xóa được bản ghi: \(error.localizedDescription)" }
    }

    func undoNotebookDeletion() {
        if !lastDeletedNotebookSessions.isEmpty {
            let existingIDs = Set(sessions.map(\.id))
            let restored = lastDeletedNotebookSessions.filter { !existingIDs.contains($0.id) }
            do {
                try persistSessions((restored + sessions).sorted { $0.createdAt > $1.createdAt })
                selectedSessionID = restored.first?.id ?? selectedSessionID
                lastDeletedNotebookSessions = []
            } catch { storageError = "Chưa khôi phục được bản ghi: " + error.localizedDescription }
            return
        }
        guard let session = lastDeletedNotebookSession, !sessions.contains(where: { $0.id == session.id }) else { return }
        do {
            try persistSessions(([session] + sessions).sorted { $0.createdAt > $1.createdAt })
            selectedSessionID = session.id
            lastDeletedNotebookSession = nil
        } catch { storageError = "Chưa khôi phục được bản ghi: " + error.localizedDescription }
    }

    func deleteNotebookSessions(ids: Set<UUID>) {
        guard !running else {
            storageError = "Dừng và lưu cuộc họp trước khi xóa tất cả bản ghi."
            return
        }
        let deleted = sessions.filter { ids.contains($0.id) }
        guard !deleted.isEmpty else { return }
        do {
            try persistSessions(sessions.filter { !ids.contains($0.id) })
            lastDeletedNotebookSessions = deleted
            lastDeletedNotebookSession = nil
            if let selected = selectedSessionID, ids.contains(selected) { selectedSessionID = sessions.first?.id }
        } catch { storageError = "Chưa xóa được các bản ghi: " + error.localizedDescription }
    }

    func currentSourceName() -> String {
        switch source {
        case "system": return "Âm thanh hệ thống"
        case "microphone": return "Microphone"
        case "": return "Chưa chọn nguồn âm thanh"
        default:
            return applications.first(where: { $0.bundleIdentifier == source })?.applicationName ?? source
        }
    }

    func exportSessionToDocx(_ session: MeetingSession) {
        let panel = NSSavePanel()
        let sanitizedName = session.title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        panel.nameFieldStringValue = "\(sanitizedName).docx"
        panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        panel.prompt = "Xuất file Word"

        guard panel.runModal() == .OK, let targetURL = panel.url else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "vi_VN")
        dateFormatter.dateFormat = "HH:mm:ss, EEEE dd/MM/yyyy"
        let dateString = dateFormatter.string(from: session.createdAt)

        let minutes = Int(session.durationSeconds) / 60
        let seconds = Int(session.durationSeconds) % 60
        let durationString = minutes > 0 ? "\(minutes) phút \(seconds) giây" : "\(seconds) giây"

        var rowsHtml = ""
        let exportedRows = NotebookSubtitleExport.exportable(session.captions)
        let speakerLabels = NotebookSubtitleExport.labelsSpeakers(exportedRows)
        for record in exportedRows {
            let speaker = NotebookSubtitleExport.speakerPrefix(record, labels: speakerLabels)
            let startTs = Self.timestamp(record.start) + (speaker.isEmpty ? "" : "<br>" + speaker.dropLast(2))
            let orig = record.original.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            let viet = record.vietnamese.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            rowsHtml += """
            <tr>
              <td class="time">\(startTs)</td>
              <td class="en">\(orig)</td>
              <td class="vi">\(viet)</td>
            </tr>
            """
        }

        let notesHtml = session.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : """
        <div class="notes-box">
          <div class="notes-header">📝 GHI CHÚ & HÀNH ĐỘNG (ACTION ITEMS)</div>
          <p style="white-space: pre-wrap; margin: 0; line-height: 1.5;">\(session.notes.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;"))</p>
        </div>
        """

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; margin: 30px; color: #1e293b; }
          h1 { color: #1e40af; font-size: 22px; border-bottom: 2px solid #3b82f6; padding-bottom: 8px; margin-bottom: 8px; }
          .meta { color: #64748b; font-size: 13px; line-height: 1.6; margin-bottom: 20px; }
          .notes-box { background-color: #f1f5f9; border-left: 4px solid #6366f1; padding: 12px 16px; margin-bottom: 24px; }
          .notes-header { font-weight: bold; color: #4338ca; margin-bottom: 6px; font-size: 13px; }
          h2 { font-size: 16px; color: #0f172a; margin-top: 24px; margin-bottom: 12px; }
          table { width: 100%; border-collapse: collapse; margin-top: 10px; font-size: 12px; }
          th { background-color: #e2e8f0; color: #1e293b; text-align: left; padding: 8px 10px; border: 1px solid #cbd5e1; }
          td { padding: 8px 10px; border: 1px solid #e2e8f0; vertical-align: top; }
          .time { color: #64748b; font-family: Menlo, monospace; font-size: 11px; width: 75px; white-space: nowrap; }
          .en { color: #0f172a; font-weight: 500; }
          .vi { color: #2563eb; }
        </style>
        </head>
        <body>
          <h1>\(session.title)</h1>
          <div class="meta">
            <strong>Thời gian:</strong> \(dateString)<br>
            <strong>Thời lượng:</strong> \(durationString)<br>
            <strong>Nguồn thu âm:</strong> \(session.audioSource)<br>
            <strong>Tổng số câu hội thoại:</strong> \(session.captions.count) đoạn
          </div>
          \(notesHtml)
          <h2>Nội dung hội thoại chi tiết (Song ngữ Anh - Việt)</h2>
          <table>
            <thead>
              <tr>
                <th style="width: 75px;">Thời gian</th>
                <th>Tiếng Anh (Original)</th>
                <th>Tiếng Việt (Bản dịch)</th>
              </tr>
            </thead>
            <tbody>
              \(rowsHtml)
            </tbody>
          </table>
        </body>
        </html>
        """

        let tempHTMLURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".html")
        do {
            try html.write(to: tempHTMLURL, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
            process.arguments = ["-convert", "docx", tempHTMLURL.path, "-output", targetURL.path]
            try process.run()
            process.waitUntilExit()
            try? FileManager.default.removeItem(at: tempHTMLURL)
            if process.terminationStatus == 0 {
                NSWorkspace.shared.activateFileViewerSelecting([targetURL])
                status = "Đã xuất thành công file Word: \(targetURL.lastPathComponent)"
            } else {
                warning = "Không thể chuyển đổi sang Word docx (Mã lỗi \(process.terminationStatus))."
            }
        } catch {
            warning = "Lỗi khi xuất Word: \(error.localizedDescription)"
        }
    }

    func exportSessionToTxt(_ session: MeetingSession) {
        let panel = NSSavePanel()
        let sanitizedName = session.title.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
        panel.nameFieldStringValue = "\(sanitizedName).txt"
        panel.allowedContentTypes = [.plainText]
        panel.prompt = "Xuất file TXT"

        guard panel.runModal() == .OK, let targetURL = panel.url else { return }

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "vi_VN")
        dateFormatter.dateFormat = "HH:mm:ss, dd/MM/yyyy"
        let dateString = dateFormatter.string(from: session.createdAt)

        var content = """
        ============================================================
        TRANSTOOLS - SỔ TAY CUỘC HỌP
        Tiêu đề: \(session.title)
        Thời gian: \(dateString)
        Nguồn âm thanh: \(session.audioSource)
        Số đoạn hội thoại: \(session.captions.count)
        ============================================================

        """

        if !session.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            content += """
            [GHI CHÚ & HÀNH ĐỘNG]
            \(session.notes)

            ============================================================

            """
        }

        content += "[NỘI DUNG HỘI THOẠI SONG NGỮ]\n\n"
        let exportedRows = NotebookSubtitleExport.exportable(session.captions)
        let speakerLabels = NotebookSubtitleExport.labelsSpeakers(exportedRows)
        for (idx, record) in exportedRows.enumerated() {
            let time = Self.timestamp(record.start)
            let speaker = NotebookSubtitleExport.speakerPrefix(record, labels: speakerLabels)
            let source = (record.sourceLanguage.flatMap(AppLanguage.init(rawValue:)) ?? .english).shortName.uppercased()
            let target = (record.targetLanguage.flatMap(AppLanguage.init(rawValue:)) ?? .vietnamese).shortName.uppercased()
            content += "#\(idx + 1) [\(time)]\(speaker.isEmpty ? "" : " " + speaker.dropLast(2))\n"
            content += "\(source): \(record.original)\n"
            content += "\(target): \(record.vietnamese)\n\n"
        }

        do {
            try content.write(to: targetURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([targetURL])
            status = "Đã xuất file TXT thành công."
        } catch {
            warning = error.localizedDescription
        }
    }

    func exportCurrentDocx() {
        let tempSession = MeetingSession(
            title: "Cuộc họp Trans Tools (\(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)))",
            createdAt: started,
            durationSeconds: Date().timeIntervalSince(started),
            audioSource: currentSourceName(),
            captions: captions.map { CaptionRecord(id: $0.id, start: $0.start, end: $0.end, original: $0.original, vietnamese: $0.vietnamese) }
        )
        exportSessionToDocx(tempSession)
    }

    // MARK: - Floating Mascot Window Management
    @Published var isChipChipLearning = false
    func beginChipChipLearning() {
        isChipChipLearning = true
        showFloatingMascot()
    }
    func endChipChipLearning(hideMascot: Bool) {
        isChipChipLearning = false
        if hideMascot { hideFloatingMascot() }
    }

    @Published var isFloatingMascotVisible: Bool = false
    var mascotWindow: NSWindow?

    // Chip Chip Speech Bubble Management
    var mascotBubbleWindow: NSWindow?
    var bubbleDismissTask: Task<Void, Never>?
    @Published var bubbleOnRight = true
    @Published var bubbleArrowY: CGFloat = 0.5
    @Published var bubbleWord: String = ""
    @Published var bubbleMeaning: String = ""
    @Published var bubblePhonetic: String = ""
    @Published var bubbleContext: String = ""
    @Published var bubbleSourceApp: String = ""
    @Published var isBubbleLoading: Bool = false
    @Published var isBubbleVisible: Bool = false
    @Published var isBubbleHovered: Bool = false
    @Published var isMascotHovered: Bool = false
    @Published var isMascotQuickMenuPresented: Bool = false
    @Published var bubbleCanReplace = false
    @Published var bubbleMode: String = "translate" // "translate" hoặc "grammar"

    @Published var isEcoModeEnabled: Bool = UserDefaults.standard.bool(forKey: "TransTools_EcoModeEnabled") {
        didSet {
            UserDefaults.standard.set(isEcoModeEnabled, forKey: "TransTools_EcoModeEnabled")
        }
    }

    func toggleEcoMode() {
        isEcoModeEnabled.toggle()
    }

    func convenientMascotRect() -> NSRect {
        let mascotWidth: CGFloat = 190
        let mascotHeight: CGFloat = 186

        // Pick active screen: window screen, mouse cursor screen, or main screen
        let targetScreen: NSScreen = {
            if let panelScreen = MenuBarManager.shared.anchorScreen, MenuBarManager.shared.isPanelVisible {
                return panelScreen
            }
            let mouseLoc = NSEvent.mouseLocation
            if let screenWithMouse = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) {
                return screenWithMouse
            }
            return NSScreen.main ?? NSScreen.screens.first ?? NSScreen()
        }()

        let visible = targetScreen.visibleFrame
        // Place in bottom-right corner: 24pt from right edge, 36pt above bottom dock
        let x = visible.maxX - mascotWidth - 24
        let y = visible.minY + 36
        return NSRect(x: x, y: y, width: mascotWidth, height: mascotHeight)
    }

    func snapMascotToConvenientPosition() {
        let targetRect = convenientMascotRect()
        guard let window = mascotWindow else {
            showFloatingMascot()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            window.animator().setFrame(targetRect, display: true)
        }
        UserDefaults.standard.set(Double(targetRect.origin.x), forKey: "FloatingMascotX")
        UserDefaults.standard.set(Double(targetRect.origin.y), forKey: "FloatingMascotY")
    }

    func showFloatingMascot() {
        MascotResourceImages.preloadIfNeeded(conserving: AppPerformancePolicy.isConserving(ecoMode: isEcoModeEnabled))
        if mascotInSubtitleHUD {
            isFloatingMascotVisible = true
            UserDefaults.standard.set(true, forKey: "FloatingMascotEnabled")
            return
        }
        mascotQuickSubtitle.connect(self)
        MascotWordQuizController.shared.connect(self)
        let convenient = convenientMascotRect()

        if let mascotWindow {
            if mascotWindow.contentView == nil {
                mascotWindow.contentView = MascotHostingView(rootView: FloatingMascotView(model: self))
            }
            // Check if existing window is visible on any active screen
            let isVisibleOnScreen = NSScreen.screens.contains { screen in
                let intersection = screen.visibleFrame.intersection(mascotWindow.frame)
                return intersection.width >= 40 && intersection.height >= 40
            }
            if !isVisibleOnScreen || mascotWindow.frame.size.height < 180 || mascotWindow.frame.size.width < 180 {
                var f = mascotWindow.frame
                f.size = convenient.size
                mascotWindow.setFrame(f, display: true)
            }
            mascotWindow.orderFrontRegardless()
            isFloatingMascotVisible = true
            UserDefaults.standard.set(true, forKey: "FloatingMascotEnabled")
            return
        }

        var initialRect: NSRect = convenient
        let savedX = UserDefaults.standard.double(forKey: "FloatingMascotX")
        let savedY = UserDefaults.standard.double(forKey: "FloatingMascotY")

        if savedX > 0 && savedY > 0 {
            let candidateRect = NSRect(x: savedX, y: savedY, width: convenient.width, height: convenient.height)
            let isCandidateOnScreen = NSScreen.screens.contains { screen in
                let intersection = screen.visibleFrame.intersection(candidateRect)
                return intersection.width >= 40 && intersection.height >= 40
            }
            if isCandidateOnScreen {
                initialRect = candidateRect
            }
        }

        let panel = MascotPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.contentView = MascotHostingView(rootView: FloatingMascotView(model: self))

        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self, weak panel] _ in
            MainActor.assumeIsolated {
                guard let self = self, let origin = panel?.frame.origin else { return }
                UserDefaults.standard.set(Double(origin.x), forKey: "FloatingMascotX")
                UserDefaults.standard.set(Double(origin.y), forKey: "FloatingMascotY")
                if MascotDragState.isDragging && self.isMascotQuickMenuPresented {
                    self.isMascotQuickMenuPresented = false
                }
                self.updateBubblePosition()
            }
        }

        mascotWindow = panel
        panel.orderFrontRegardless()
        isFloatingMascotVisible = true
        UserDefaults.standard.set(true, forKey: "FloatingMascotEnabled")
    }

    func hideFloatingMascot() {
        if let origin = mascotWindow?.frame.origin {
            UserDefaults.standard.set(Double(origin.x), forKey: "FloatingMascotX")
            UserDefaults.standard.set(Double(origin.y), forKey: "FloatingMascotY")
        }
        isMascotQuickMenuPresented = false
        mascotWindow?.orderOut(nil)
        // orderOut hides the panel but retains SwiftUI's periodic clock.
        // Release the view tree and recreate it when the mascot returns.
        mascotWindow?.contentView = nil
        // Bounds are relative to FloatingMascotView's canvas. Discard them
        // with that view tree so a later presentation cannot anchor a bubble
        // using coordinates from the expanded orbit or an older layout.
        mascotHeadBounds = nil
        hideSpeechBubble()
        isFloatingMascotVisible = false
        UserDefaults.standard.set(false, forKey: "FloatingMascotEnabled")
    }

    func toggleFloatingMascot() {
        if isFloatingMascotVisible {
            hideFloatingMascot()
        } else {
            showFloatingMascot()
        }
    }

    func showBubbleLoading(word: String, sourceApp: String, mode: String = "translate") {
        bubbleDismissTask?.cancel()
        bubbleMode = mode
        bubbleWord = word
        bubbleCanReplace = false
        bubbleMeaning = (mode == "grammar") ? "\(MascotIdentity.name) đang sửa ngữ pháp..." : (mode == "viToEn" ? "Đang dịch VI → EN theo \(domainSpecialty.title)..." : "\(MascotIdentity.name) đang dịch...")
        bubblePhonetic = ""
        bubbleContext = ""
        bubbleSourceApp = sourceApp
        isBubbleLoading = true
        isBubbleVisible = true
        showFloatingMascot()
        presentBubbleWindow()
    }

    func showSpeechBubble(word: String, meaning: String, phonetic: String = "", context: String = "", sourceApp: String = "", mode: String = "translate", canReplace: Bool = false) {
        bubbleMode = mode
        bubbleWord = word
        bubbleMeaning = meaning
        bubbleCanReplace = canReplace
        bubblePhonetic = phonetic
        bubbleContext = context
        bubbleSourceApp = sourceApp
        isBubbleLoading = false
        isBubbleVisible = true
        showFloatingMascot()
        presentBubbleWindow()

        bubbleDismissTask?.cancel()
        if mode == "grammar" || mode == "viToEn" { return }
        bubbleDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self = self else { return }
            if !self.isBubbleHovered && self.isBubbleVisible {
                self.hideSpeechBubble()
            }
        }
    }

    func hideSpeechBubble() {
        bubbleDismissTask?.cancel()
        bubbleDismissTask = nil
        isBubbleVisible = false
        isBubbleLoading = false
        mascotBubbleWindow?.orderOut(nil)
    }

    var speechBubbleHeight: CGFloat {
        if isBubbleLoading { return 100 }
        func textHeight(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
            ceil((text as NSString).boundingRect(
                with: NSSize(width: 320, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]
            ).height)
        }
        var content = textHeight(bubbleMeaning, size: 12.5, weight: .bold)
        if bubbleMode == "translate" {
            content += 8 + textHeight(bubbleWord, size: 11, weight: .regular)
        } else if bubbleWord != bubbleMeaning {
            content += 5 + textHeight("Gốc: \"\(bubbleWord)\"", size: 10, weight: .regular)
        }
        return min(260, max(115, content + 88 + (bubblePhonetic.isEmpty ? 0 : 14)))
    }

    private func speechBubbleRect() -> NSRect? {
        guard let mascotWin = mascotWindow else { return nil }
        let visible = (mascotWin.screen ?? NSScreen.main ?? NSScreen()).visibleFrame
        let width = min(360, visible.width - 20)
        let height = min(speechBubbleHeight, visible.height - 20)
        let anchor = MascotMiniToolPlacement.visualAnchor(
            windowFrame: mascotWin.frame, localBounds: mascotHeadBounds)
        let bodyPoint = MascotMiniToolPlacement.bodyAnchor(
            windowFrame: mascotWin.frame, localBounds: mascotHeadBounds)
        let placement = MascotSpeechCardPlacement.resolve(
            anchor: anchor, target: bodyPoint, screen: visible,
            size: CGSize(width: width, height: height), gap: 8, margin: 10)
        bubbleOnRight = placement.onRight
        bubbleArrowY = placement.arrowY
        return placement.frame
    }

    func updateBubblePosition() {
        guard isBubbleVisible, let bubbleWin = mascotBubbleWindow, let rect = speechBubbleRect() else { return }
        bubbleWin.setFrame(rect, display: true)
    }

    func presentBubbleWindow() {
        guard let bubbleRect = speechBubbleRect() else { return }

        if let bubbleWin = mascotBubbleWindow {
            bubbleWin.setFrame(bubbleRect, display: true)
            bubbleWin.orderFrontRegardless()
        } else {
            let panel = NSPanel(
                contentRect: bubbleRect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = MascotHostingView(rootView: MascotBubbleView(model: self))
            mascotBubbleWindow = panel
            panel.orderFrontRegardless()
        }
    }

    // Main Window lifecycle management
    let miniTools = MascotMiniToolsController()
    var mascotHeadBounds: CGRect?
    func updateMascotHeadBounds(_ bounds: CGRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if let old = mascotHeadBounds,
           abs(old.minX - bounds.minX) < 3, abs(old.minY - bounds.minY) < 3,
           abs(old.width - bounds.width) < 3, abs(old.height - bounds.height) < 3 { return }
        mascotHeadBounds = bounds
        // Selection translation may have shown its card before SwiftUI's
        // geometry preference arrived. Re-anchor it as soon as fresh bounds
        // are available, especially after the mascot window is recreated.
        updateBubblePosition()
        mascotQuickSubtitle.refresh()
        miniTools.refreshPlacement()
    }
    let mascotQuickSubtitle = MascotQuickSubtitleController()
    let subtitleQuick = SubtitleQuickStore()
    func saveAssistantQuickNote(_ text: String) {
        guard !captions.isEmpty else { subtitleQuick.status = "Bắt đầu cuộc họp để lưu câu vào ghi chú."; return }
        let existing = sessions.first { $0.id == recordingSessionID }?.notes ?? ""
        saveCurrentSession(notes: existing + (existing.isEmpty ? "" : "\n\n") + "Trợ lý\n" + text)
        subtitleQuick.status = storageError == nil ? "Đã lưu vào ghi chú." : "Chưa lưu được ghi chú."
    }
    /// Launch: a menu bar app with the mascot, unless the user hid it (FR-022a, FR-022d).
    func prepareMascotFirstLaunch() {
        NSApp.setActivationPolicy(.accessory)
        if MenuBarPanelPreferences().mascotVisible { showFloatingMascot() }
    }
}

enum AppReopenPolicy {
    static func shouldOpenDashboard(now: Date, suppressUntil: Date?) -> Bool {
        guard let suppressUntil else { return true }
        return now >= suppressUntil
    }

    static let firstLaunchKey = "TransTools_HasCompletedFirstLaunch"
    /// Decided once in `TransToolsApp.init`, before anything else writes settings.
    private(set) static var isFirstLaunch = false

    /// True exactly once: the first launch after installing, which opens the dashboard.
    /// Later launches stay in the background until the user opens the app. Installs
    /// upgraded from a version without this flag already have "TransTools_" settings,
    /// so they are not treated as new.
    static func consumeFirstLaunch(defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: firstLaunchKey) else { return false }
        let upgraded = defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("TransTools_") && $0 != firstLaunchKey }
        defaults.set(true, forKey: firstLaunchKey)
        return !upgraded
    }

    static func recordLaunch(defaults: UserDefaults = .standard) {
        isFirstLaunch = consumeFirstLaunch(defaults: defaults)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    /// The app's model, created in `TransToolsApp.init` before any scene exists.
    static var launchModel: MeetingModel?
    var model: MeetingModel? {
        didSet {
            if let model {
                MenuBarManager.shared.setup(with: model)
                initializeStartupPresentationIfReady()
            }
        }
    }
    private var didFinishLaunching = false
    private var didInitializeStartupPresentation = false
    private var suppressReopenUntil: Date?

    static func suppressReopen(for duration: TimeInterval = 2.0) {
        shared?.suppressReopenUntil = Date().addingTimeInterval(duration)
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        // Start as a menu-bar/mascot utility. The dashboard switches to regular
        // activation only when the user explicitly opens it.
        NSApp.setActivationPolicy(.accessory)
        // No main window (FR-022a): shared code that asks for one gets the Settings window if open.
        AppHostBridge.mainWindowProvider = { NSApp.windows.first { $0.identifier?.rawValue == "transtools-settings" && $0.isVisible } }
        AppHostBridge.isEcoModeProvider = { MeetingModel.shared?.isEcoModeEnabled ?? false }
        AppHostBridge.suppressReopenHandler = { AppDelegate.suppressReopen(for: $0) }
        AppHostBridge.closeMenuBarPanelHandler = { MenuBarManager.shared.closePanel() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let myPID = ProcessInfo.processInfo.processIdentifier
            for other in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where other.processIdentifier != myPID {
                other.terminate()
            }
        }
        didFinishLaunching = true
        if model == nil, let launchModel = Self.launchModel { model = launchModel }
        PanelRouter.launchedAt = Date()
        PanelSnapshot.runIfRequested(model: model)
        MascotGallerySnapshot.runIfRequested(model: model)
        SettingsSnapshot.runIfRequested(model: model)
        SnowfallOverlay.shared.start()
        TranslationProbe.runIfRequested()
        OCRProbe.runIfRequested()
        PanelRouter.openSettingsWindow = { [weak self] in
            guard let model = self?.model else { return }
            SettingsWindowController.shared.show(model: model)
        }
        // Launch Services can send an immediate reopen event as part of app
        // launch. Let the mascot-first presentation settle before treating a
        // later Dock click as an explicit request for the dashboard.
        suppressReopenUntil = Date().addingTimeInterval(1.5)
        initializeStartupPresentationIfReady()
    }

    private func initializeStartupPresentationIfReady() {
        guard didFinishLaunching, !didInitializeStartupPresentation, let model else { return }
        didInitializeStartupPresentation = true
        DispatchQueue.main.async { [weak model] in
            guard let model else { return }
            model.checkAllPermissions()
            TranslationHostPanel.shared.start(model: model)
            model.prepareMascotFirstLaunch()
            // The first launch after installing opens the Meeting panel so the user sees where
            // the app lives; afterwards it starts quietly in the menu bar.
            if AppReopenPolicy.isFirstLaunch || ProcessInfo.processInfo.arguments.contains("--open-dashboard") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { PanelRouter.open(.meeting) }
            }
        }
    }

    private var terminationPending = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.running else { return .terminateNow }
        guard !terminationPending else { return .terminateLater }
        terminationPending = true
        Task {
            let saved = await model.prepareForTermination()
            terminationPending = false
            // The save error shows in the Meeting panel (research R12).
            if !saved { PanelRouter.open(.meeting) }
            sender.reply(toApplicationShouldTerminate: saved)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false // Keep running in background with Menubar Tray Icon
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppReopenPolicy.shouldOpenDashboard(now: Date(), suppressUntil: suppressReopenUntil) {
            PanelRouter.open(.meeting)
        }
        return true
    }
}

// MARK: - Menu Bar Status Item (Tray Icon) Manager

@MainActor
final class TransToolsMenuBarPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        MenuBarManager.shared.closePanel()
    }
}

@MainActor
final class MenuBarManager: NSObject, NSMenuDelegate {
    static let shared = MenuBarManager()
    private var statusItem: NSStatusItem?
    private var panel: TransToolsMenuBarPanel?
    private var hostingController: NSHostingController<MenuBarMeetingPanelView>?
    private var contentSizeObservation: NSKeyValueObservation?
    private var globalDismissMonitor: Any?
    private var localDismissMonitor: Any?
    private let contextMenu = NSMenu()
    private weak var model: MeetingModel?
    var meetingRunning: Bool { model?.running == true }
    var voiceScriptAI: (provider: AIProvider, model: String, key: String)? { model?.generativeAI }
    private var cancellables = Set<AnyCancellable>()

    var isPanelVisible: Bool {
        panel?.isVisible == true
    }

    /// Where the tool panel sits when opened from the menu bar: beside the visible Meeting panel,
    /// or else under the status item.
    var anchorFrameForToolPanel: CGRect? {
        if let panel, panel.isVisible { return panel.frame }
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    var anchorScreen: NSScreen? { statusItem?.button?.window?.screen ?? panel?.screen }

    /// Opens the Meeting panel from anywhere (mascot wheel, router, ⌥M); keeps it open if shown.
    func showPanelFromAnywhere() {
        guard let button = statusItem?.button else { return }
        if !isPanelVisible { showPanel(relativeTo: button) } else { panel?.makeKeyAndOrderFront(nil) }
    }

    func setup(with model: MeetingModel) {
        self.model = model
        cancellables.removeAll()
        makePanel(model: model)

        contextMenu.delegate = self

        if statusItem == nil {
            // Without an autosave name macOS drops the icon at the far-left end on every
            // launch. Seed a spot right next to Wi-Fi (positions are points from the right
            // edge; Wi-Fi sits around 216); a later ⌘-drag by the user overwrites it.
            let autosaveName = "TransTools.MainStatusItem"
            let positionKey = "NSStatusItem Preferred Position \(autosaveName)"
            if UserDefaults.standard.object(forKey: positionKey) == nil {
                UserDefaults.standard.set(240, forKey: positionKey)
            }
            let item = NSStatusBar.system.statusItem(withLength: 32)
            item.autosaveName = autosaveName
            if let button = item.button {
                button.imagePosition = .imageOnly
                button.imageScaling = .scaleProportionallyDown
                button.toolTip = "Trans Tools - Phiên dịch cuộc họp & Tiện ích Hệ thống"
                button.target = self
                button.action = #selector(statusItemClicked(_:))
                button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            }
            self.statusItem = item
            // Now that the status item exists, move the panel under it.
            DispatchQueue.main.async { [weak self] in self?.placePanel() }
        } else {
            statusItem?.length = 32
            if let button = statusItem?.button {
                button.imageScaling = .scaleProportionallyDown
                button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            }
        }

        model.$running
            .receive(on: RunLoop.main)
            .sink { [weak self] isRunning in
                self?.updateStatusIcon(isRunning: isRunning)
            }
            .store(in: &cancellables)

        updateStatusIcon(isRunning: model.running)
    }

    private var lastToggleTime: TimeInterval = 0

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            closePanel()
            contextMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
            return
        }

        let now = CACurrentMediaTime()
        guard now - lastToggleTime > 0.15 else { return }
        lastToggleTime = now

        if isPanelVisible {
            closePanel()
        } else {
            showPanel(relativeTo: sender)
        }
    }

    func toggleQuickPanel() {
        guard let button = statusItem?.button else { return }
        if isPanelVisible { closePanel() } else { showPanel(relativeTo: button) }
    }

    func showPanel(relativeTo sender: NSStatusBarButton) {
        sender.highlight(true)

        if panel == nil, let model = self.model { makePanel(model: model) }
        guard let panel = self.panel else { return }

        placePanel()
        // A short fade instead of popping in; none with Reduce Motion.
        let fades = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if fades { panel.alphaValue = 0 }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if fades {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
        PanelAnnouncer.announce("Bảng Cuộc họp")

        startDismissalMonitors()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPanelVisible else { return }
            self.placePanel()
        }
    }

    private func makePanel(model: MeetingModel) {
        let panelWindow = TransToolsMenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: MenuBarMeetingPanelView.width, height: 560)
        )
        panelWindow.title = "Bảng Cuộc họp"
        panelWindow.setAccessibilityLabel("Bảng Cuộc họp")
        let hosting = NSHostingController(
            rootView: MenuBarMeetingPanelView(
                model: model,
                onClose: { [weak self] in
                    self?.closePanel()
                }
            )
        )
        // Do not let NSHostingController auto-resize the NSPanel from its bottom-left origin;
        // placePanel() explicitly sizes and anchors the top edge flush under the menu bar.
        // `.preferredContentSize` only reports the new size (observed below), so the panel
        // grows when content appears, such as the headphone warning, instead of clipping its bottom.
        hosting.sizingOptions = [.preferredContentSize]
        panelWindow.contentViewController = hosting
        contentSizeObservation = hosting.observe(\.preferredContentSize) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isPanelVisible else { return }
                self.placePanel()
            }
        }
        self.hostingController = hosting
        self.panel = panelWindow
        // Hang it under the menu bar from the start: something other than the status item,
        // such as a data alert, can reveal the panel before showPanel has placed it, and it
        // then appeared at (0, 0), half off the bottom-left of the screen.
        placePanel()
    }

    /// Sizes the panel to its content and hangs it from the status item, top edge on the menu bar.
    private func placePanel() {
        guard let panel, let hosting = hostingController else { return }
        let button = statusItem?.button
        let buttonWindow = button?.window
        let rawAnchor: CGRect = if let button, let buttonWindow {
            buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        } else {
            .zero
        }

        let candidateScreen = buttonWindow?.screen
            ?? PopupPresentation.screen(for: rawAnchor.width > 1 ? rawAnchor : nil)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = candidateScreen else { return }

        let visible = screen.visibleFrame
        let isValidAnchor = rawAnchor.width > 1
            && rawAnchor.height > 1
            && rawAnchor.minY >= visible.maxY - 40
            && rawAnchor.minY <= visible.maxY + 80
            && rawAnchor.midX >= visible.minX - 40
            && rawAnchor.midX <= visible.maxX + 40

        let anchor: CGRect
        if isValidAnchor {
            anchor = rawAnchor
        } else {
            let mouse = NSEvent.mouseLocation
            let mouseInMenuBar = mouse.y >= visible.maxY - 12 && mouse.x >= visible.minX && mouse.x <= visible.maxX
            let fallbackX = mouseInMenuBar ? mouse.x : (visible.maxX - 36)
            anchor = CGRect(x: fallbackX - 14, y: visible.maxY, width: 28, height: 22)
        }

        let width = min(MenuBarMeetingPanelView.width, max(1, visible.width - 24))
        // A small gap under the menu bar, bridged by the panel's arrow (like a popover).
        let gap = MenuBarMeetingPanelView.menuBarGap
        let topEdge = min(anchor.minY, visible.maxY) - gap
        // Up to 70% of the screen (research R13).
        let maxHeight = max(200, min(topEdge - visible.minY - 12, visible.height * 0.7))
        let fitted = hosting.sizeThatFits(in: CGSize(width: width, height: maxHeight))
        let height = min(max(fitted.height.rounded(.up), 200), maxHeight)
        let lowered = CGRect(x: anchor.minX, y: topEdge, width: anchor.width, height: anchor.height)
        let frame = PopupPlacementResolver.menubar(anchor: lowered,
                                                   size: CGSize(width: width, height: height), in: visible)
        let arrowX = (anchor.midX - frame.minX).rounded()
        if MenuBarPanelArrow.shared.x != arrowX {
            MenuBarPanelArrow.shared.x = arrowX
            // The window shadow follows the drawn outline; redo it once the arrow has moved.
            DispatchQueue.main.async { panel.invalidateShadow() }
        }
        if panel.frame != frame { panel.setFrame(frame, display: true, animate: false) }
    }

    func closePanel() {
        stopDismissalMonitors()
        statusItem?.button?.highlight(false)
        panel?.orderOut(nil)
        if !SettingsWindowController.shared.isOpen {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// Clicks in our own floating panels (tool panel, subtitles, mascot) do not close the
    /// Meeting panel, and a pinned panel never closes on an outside click.
    private func shouldKeepOpen(for window: NSWindow?) -> Bool {
        if MenuBarPanelPreferences().pinned { return true }
        guard let window else { return false }
        return window === panel || window is MascotToolPanel || window is NSPanel
    }

    private func startDismissalMonitors() {
        stopDismissalMonitors()

        globalDismissMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isPanelVisible, !MenuBarPanelPreferences().pinned else { return }
            if let button = self.statusItem?.button, let buttonWindow = button.window {
                let mouseLoc = NSEvent.mouseLocation
                let buttonScreenRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
                if buttonScreenRect.insetBy(dx: -3, dy: -3).contains(mouseLoc) {
                    return
                }
            }
            self.closePanel()
        }

        localDismissMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isPanelVisible else { return event }
            if self.shouldKeepOpen(for: event.window) {
                return event
            }
            if let button = self.statusItem?.button, let buttonWindow = button.window {
                let mouseLoc = NSEvent.mouseLocation
                let buttonScreenRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
                if buttonScreenRect.insetBy(dx: -3, dy: -3).contains(mouseLoc) {
                    return event
                }
            }
            self.closePanel()
            return event
        }
    }

    private func stopDismissalMonitors() {
        if let gm = globalDismissMonitor {
            NSEvent.removeMonitor(gm)
            globalDismissMonitor = nil
        }
        if let lm = localDismissMonitor {
            NSEvent.removeMonitor(lm)
            localDismissMonitor = nil
        }
    }

    func updateStatusIcon(isRunning: Bool) {
        guard let button = statusItem?.button else { return }
        button.image = MascotMenuBarIcon.image(live: isRunning)
        button.toolTip = isRunning
            ? "Trans Tools: Đang nghe & phiên dịch cuộc họp (LIVE) 🟢"
            : "Trans Tools - Phiên dịch cuộc họp & Tiện ích Hệ thống"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let model = self.model else { return }

        func add(_ title: String, _ symbol: String?, _ action: Selector?, key: String = "",
                 modifiers: NSEvent.ModifierFlags = [.command], state: Bool? = nil, enabled: Bool = true,
                 represented: Any? = nil, to target: NSMenu? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = self
            item.isEnabled = enabled && action != nil
            item.representedObject = represented
            if let state { item.state = state ? .on : .off }
            if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
            (target ?? menu).addItem(item)
        }

        // Status (contracts/shell-ui.md §5)
        let status = NSMenuItem(title: model.running ? "Trans Tools · Đang dịch cuộc họp" : "Trans Tools · Sẵn sàng",
                                action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        // Meeting
        add("Mở bảng Cuộc họp (⌥M)", "rectangle.topthird.inset.filled", #selector(openMeetingPanelAction))
        add(model.running ? "Dừng cuộc họp" : "Bắt đầu cuộc họp", model.running ? "stop.circle" : "play.circle",
            #selector(toggleRunningAction), key: "r", modifiers: [.command, .shift], enabled: !model.busy)
        add(model.isOverlayVisible ? "Ẩn phụ đề nổi" : "Hiện phụ đề nổi", "captions.bubble",
            #selector(toggleOverlayAction), key: "t", modifiers: [.command, .shift])
        add(model.meStreamEnabled ? "Tắt luồng micro (Tôi)" : "Bật luồng micro (Tôi)", "mic",
            #selector(toggleMeStreamAction), key: "m", modifiers: [.command, .shift],
            enabled: !model.running && model.source != MeetingStreamConfig.microphoneSource)
        add(model.subtitlePinned ? "Bỏ ghim phụ đề" : "Ghim phụ đề", "pin",
            #selector(togglePinAction), key: "l", modifiers: [.command, .shift])
        let modeMenu = NSMenu(title: "Chế độ phụ đề")
        for mode in SubtitleDisplayMode.allCases {
            add(mode.title, mode.icon, #selector(setSubtitleModeAction(_:)), state: model.subtitleMode == mode,
                represented: mode, to: modeMenu)
        }
        let modeItem = NSMenuItem(title: "Chế độ phụ đề: \(model.subtitleMode.shortTitle)", action: nil, keyEquivalent: "")
        modeItem.image = NSImage(systemSymbolName: model.subtitleMode.icon, accessibilityDescription: nil)
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)
        menu.addItem(.separator())

        // Tools (FR-022c)
        for tool in [ToolKind.translation, .notebook, .learning, .conversation, .reader] {
            add(tool.title, tool.icon, #selector(openToolAction(_:)), represented: tool.rawValue)
        }
        add("Chụp và dịch màn hình (⌥S)", "text.viewfinder", #selector(triggerOCRAction))
        add("Dịch nội dung clipboard", "doc.on.clipboard", #selector(translateClipboardAction))
        add("Bảng lệnh", "command", #selector(openCommandPaletteAction), key: "k")
        menu.addItem(.separator())

        // Mascot (FR-022d)
        add(model.isFloatingMascotVisible ? "Ẩn \(MascotIdentity.name)" : "Hiện \(MascotIdentity.name)", "sparkles",
            #selector(toggleMimoAction), state: model.isFloatingMascotVisible)
        if model.isFloatingMascotVisible {
            add("Đưa \(MascotIdentity.name) về góc màn hình", "arrow.down.forward.and.arrow.up.backward", #selector(snapMimoAction))
        }
        menu.addItem(.separator())

        add("Cài đặt…", "gearshape", #selector(openSettingsAction), key: ",")
        add("Kiểm tra bản cập nhật…", "arrow.triangle.2.circlepath", #selector(checkForUpdatesAction))
        add("Giới thiệu Trans Tools", "info.circle", #selector(openAboutAction))
        menu.addItem(.separator())
        add("Thoát Trans Tools", nil, #selector(quitAppAction), key: "q")
    }

    @objc private func openMeetingPanelAction() {
        PanelRouter.open(.meeting)
    }

    @objc private func toggleRunningAction() {
        guard let model else { return }
        Task { @MainActor in
            if model.running {
                await model.stop()
            } else {
                await model.start()
            }
        }
    }

    @objc private func toggleOverlayAction() {
        model?.toggleOverlay()
    }

    @objc private func toggleMeStreamAction() {
        model?.meStreamEnabled.toggle()
    }

    @objc private func togglePinAction() {
        model?.subtitlePinned.toggle()
    }

    @objc private func setSubtitleModeAction(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? SubtitleDisplayMode else { return }
        model?.subtitleMode = mode
    }

    @objc private func openToolAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Int, let tool = ToolKind(rawValue: raw) else { return }
        PanelRouter.open(.tool(tool), from: .menuBar)
    }

    @objc private func openCommandPaletteAction() {
        CommandPalettePanel.shared.toggle()
    }

    @objc private func toggleMimoAction() {
        model?.toggleFloatingMascot()
    }

    @objc private func snapMimoAction() {
        model?.snapMascotToConvenientPosition()
    }

    @objc private func openSettingsAction() {
        PanelRouter.open(.settings())
    }

    @objc private func openAboutAction() {
        model?.showAboutSheet = true
        PanelRouter.open(.settings())
    }

    @objc private func checkForUpdatesAction() {
        AppUpdater.shared.showUpdateSheet = true
        AppUpdater.shared.checkForUpdates(userInitiated: true)
        PanelRouter.open(.settings())
    }

    @objc private func translateClipboardAction() {
        guard let model else { return }
        model.miniTools.showClipboardTranslation(model: model)
    }

    @objc private func triggerOCRAction() {
        ScreenOCRService.shared.triggerScreenOCRTranslation()
    }

    @objc private func copyCaptionTextAction(_ sender: NSMenuItem) {
        if let text = sender.representedObject as? String {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    @objc private func quitAppAction() {
        NSApp.terminate(nil)
    }
}

// MARK: - Native Draggable Subtitle Window Hosting View
// (Moved to FloatingSubtitleView.swift)

#if canImport(Translation)
@available(macOS 15.0, *)
private struct AppleTranslationContainer<Content: View>: View {
    let source: AppLanguage
    let target: AppLanguage
    @ViewBuilder let content: () -> Content

    @State private var forwardConfig: TranslationSession.Configuration?
    @State private var reverseConfig: TranslationSession.Configuration?
    @State private var viToEnConfig: TranslationSession.Configuration?
    @State private var enToViConfig: TranslationSession.Configuration?

    var body: some View {
        content()
            .translationTask(forwardConfig) { session in
                await AppleNativeTranslator.host(session, from: source, to: target)
            }
            .translationTask(reverseConfig) { session in
                await AppleNativeTranslator.host(session, from: target, to: source)
            }
            .translationTask(viToEnConfig) { session in
                await AppleNativeTranslator.host(session, from: .vietnamese, to: .english)
            }
            .translationTask(enToViConfig) { session in
                await AppleNativeTranslator.host(session, from: .english, to: .vietnamese)
            }
            .onAppear {
                updateConfig()
            }
            .onChange(of: source) { _, _ in updateConfig() }
            .onChange(of: target) { _, _ in updateConfig() }
    }

    private func updateConfig() {
        forwardConfig = TranslationSession.Configuration(
            source: Locale.Language(identifier: source.appleLanguageCode),
            target: Locale.Language(identifier: target.appleLanguageCode)
        )
        reverseConfig = TranslationSession.Configuration(
            source: Locale.Language(identifier: target.appleLanguageCode),
            target: Locale.Language(identifier: source.appleLanguageCode)
        )
        viToEnConfig = TranslationSession.Configuration(
            source: Locale.Language(identifier: AppLanguage.vietnamese.appleLanguageCode),
            target: Locale.Language(identifier: AppLanguage.english.appleLanguageCode)
        )
        enToViConfig = TranslationSession.Configuration(
            source: Locale.Language(identifier: AppLanguage.english.appleLanguageCode),
            target: Locale.Language(identifier: AppLanguage.vietnamese.appleLanguageCode)
        )
    }
}
#endif

extension View {
    @ViewBuilder
    func enableAppleTranslationSession(when enabled: Bool = true, source: AppLanguage = .english, target: AppLanguage = .vietnamese) -> some View {
        #if canImport(Translation)
        if enabled, #available(macOS 15.0, *) {
            AppleTranslationContainer(source: source, target: target) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// MARK: - Modern Subtitle Overlay (Floating HUD - Adaptive Dark/Light & Compact)
// (Moved to FloatingSubtitleView.swift)

// MARK: - Application Mascot Icon

struct AppLogoView: View {
    let size: CGFloat

    var body: some View {
        if let nsImage = MascotResourceImages.images["AppIcon"] {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .blue.opacity(0.3), radius: size > 40 ? 12 : 4, y: size > 40 ? 6 : 1)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [TransToolsTheme.accent, TransToolsTheme.navy],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)

                Image(systemName: "waveform.badge.mic")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}

// MARK: - Mimo Eye Expressions & Winking/Blinking Animations

enum MascotExpression: Int, CaseIterable {
    case winkLeft = 0          // > ‿ •
    case winkRight             // • ‿ <
    case happySmile            // ^ ‿ ^
    case happySquint           // > ‿ <
    case sleeping              // u ‿ u (nhắm ngủ say)
    case loveHeart             // ♥ ‿ ♥ (mắt trái tim ngắm hoa / bướm)
}

struct EyeClosedArc: View {
    let size: CGFloat

    var body: some View {
        Path { path in
            let w = size
            let h = size
            path.move(to: CGPoint(x: w * 0.12, y: h * 0.66))
            path.addQuadCurve(
                to: CGPoint(x: w * 0.88, y: h * 0.66),
                control: CGPoint(x: w * 0.5, y: h * 0.12)
            )
        }
        .stroke(
            LinearGradient(
                colors: [Color(red: 0.4, green: 0.95, blue: 1.0), Color.white],
                startPoint: .leading,
                endPoint: .trailing
            ),
            style: StrokeStyle(lineWidth: max(2.0, size * 0.20), lineCap: .round)
        )
        .shadow(color: Color.cyan.opacity(0.85), radius: 2)
    }
}

struct SleepingEyeView: View {
    let size: CGFloat
    let isLeft: Bool

    var body: some View {
        let w = size * 1.25
        let h = size * 1.22

        ZStack {
            // 1. Pearl-white 3D robotic eyelid that matches Chip Chip's shell and 100% covers the blue eye
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.81, green: 0.84, blue: 0.90), // Top socket depth shadow
                            Color(red: 0.95, green: 0.96, blue: 0.98), // Pearl-white robotic eyelid center
                            Color(red: 0.87, green: 0.90, blue: 0.94)  // Lower eyelid soft shading
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: w, height: h)
                .overlay(
                    Ellipse()
                        .strokeBorder(
                            Color(red: 0.72, green: 0.76, blue: 0.84).opacity(0.55),
                            lineWidth: 0.9
                        )
                )
                .shadow(color: Color(red: 0.3, green: 0.35, blue: 0.45).opacity(0.18), radius: 1.5, y: 1)

            // 2. Delicate upper eyelid crease / fold (depth effect)
            Path { path in
                path.move(to: CGPoint(x: w * 0.22, y: h * 0.30))
                path.addQuadCurve(
                    to: CGPoint(x: w * 0.78, y: h * 0.30),
                    control: CGPoint(x: w * 0.50, y: h * 0.22)
                )
            }
            .stroke(
                Color(red: 0.60, green: 0.65, blue: 0.75).opacity(0.35),
                style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
            )

            // 3. Natural soft dark closed eye seam: serene curved seam line (︶)
            Path { path in
                let startY = h * 0.52
                let ctrlY = h * 0.70 // Soft natural resting downward curve (︶)
                path.move(to: CGPoint(x: w * 0.16, y: startY))
                path.addQuadCurve(
                    to: CGPoint(x: w * 0.84, y: startY),
                    control: CGPoint(x: w * 0.50, y: ctrlY)
                )

                // Delicate soft eyelashes at outer corner
                if isLeft {
                    path.move(to: CGPoint(x: w * 0.24, y: startY + 0.8))
                    path.addLine(to: CGPoint(x: w * 0.10, y: startY - 2.8))
                    path.move(to: CGPoint(x: w * 0.30, y: startY + 2.0))
                    path.addLine(to: CGPoint(x: w * 0.18, y: startY - 1.2))
                } else {
                    path.move(to: CGPoint(x: w * 0.76, y: startY + 0.8))
                    path.addLine(to: CGPoint(x: w * 0.90, y: startY - 2.8))
                    path.move(to: CGPoint(x: w * 0.70, y: startY + 2.0))
                    path.addLine(to: CGPoint(x: w * 0.82, y: startY - 1.2))
                }
            }
            .stroke(
                LinearGradient(
                    colors: [
                        Color(red: 0.22, green: 0.25, blue: 0.34),
                        Color(red: 0.28, green: 0.32, blue: 0.42)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                style: StrokeStyle(lineWidth: max(1.8, size * 0.15), lineCap: .round, lineJoin: .round)
            )

            // 4. Soft gentle blush beneath the closed eyelid
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.45, blue: 0.60).opacity(0.40),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: w * 0.3
                    )
                )
                .frame(width: w * 0.65, height: h * 0.30)
                .offset(y: h * 0.30)
        }
        .frame(width: w, height: h)
    }
}

struct EyeHeartTwinkle: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: size * 0.70, weight: .bold))
            .foregroundStyle(
                LinearGradient(colors: [Color(red: 1.0, green: 0.4, blue: 0.7), Color.white], startPoint: .top, endPoint: .bottom)
            )
            .shadow(color: Color.pink.opacity(0.85), radius: 2)
    }
}

struct EyeSquintAngle: View {
    let size: CGFloat
    let isLeft: Bool

    var body: some View {
        Path { path in
            let w = size
            let h = size
            if isLeft {
                path.move(to: CGPoint(x: w * 0.2, y: h * 0.25))
                path.addLine(to: CGPoint(x: w * 0.8, y: h * 0.50))
                path.addLine(to: CGPoint(x: w * 0.2, y: h * 0.75))
            } else {
                path.move(to: CGPoint(x: w * 0.8, y: h * 0.25))
                path.addLine(to: CGPoint(x: w * 0.2, y: h * 0.50))
                path.addLine(to: CGPoint(x: w * 0.8, y: h * 0.75))
            }
        }
        .stroke(
            LinearGradient(
                colors: [Color(red: 0.4, green: 0.95, blue: 1.0), Color.white],
                startPoint: .top,
                endPoint: .bottom
            ),
            style: StrokeStyle(lineWidth: max(2.0, size * 0.20), lineCap: .round, lineJoin: .round)
        )
        .shadow(color: Color.cyan.opacity(0.85), radius: 2)
    }
}

struct EyeOpenTwinkle: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.65, weight: .black))
                .foregroundStyle(
                    LinearGradient(colors: [Color.white, Color(red: 0.6, green: 0.95, blue: 1.0)], startPoint: .top, endPoint: .bottom)
                )
                .shadow(color: Color.cyan, radius: 2)
        }
    }
}

private struct EyeContainer<Content: View>: View {
    let size: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.10, green: 0.15, blue: 0.28),
                            Color(red: 0.05, green: 0.09, blue: 0.18)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(Circle().strokeBorder(Color.cyan.opacity(0.35), lineWidth: 0.8))

            content()
        }
        .frame(width: size, height: size)
    }
}

struct MascotFacialExpressionOverlay: View {
    let size: CGFloat
    let expression: MascotExpression
    var gazeOffset: CGSize = .zero

    var body: some View {
        let w = size * (621.0 / 783.0)
        let h = size
        let eyeD = h * 0.165
        let leftEyeCenter = CGPoint(x: w * 0.362 + gazeOffset.width, y: h * 0.408 + gazeOffset.height)
        let rightEyeCenter = CGPoint(x: w * 0.638 + gazeOffset.width, y: h * 0.408 + gazeOffset.height)
        let leftCheekCenter = CGPoint(x: w * 0.245, y: h * 0.495)
        let rightCheekCenter = CGPoint(x: w * 0.755, y: h * 0.495)
        let cheekW = h * 0.13
        let cheekH = h * 0.055

        ZStack {
            // 1. Left Eye
            if expression == .sleeping {
                SleepingEyeView(size: eyeD, isLeft: true)
                    .position(leftEyeCenter)
            } else {
                EyeContainer(size: eyeD) {
                    switch expression {
                    case .happySmile:
                        EyeClosedArc(size: eyeD)
                    case .winkLeft:
                        EyeClosedArc(size: eyeD)
                    case .winkRight:
                        EyeOpenTwinkle(size: eyeD)
                    case .happySquint:
                        EyeSquintAngle(size: eyeD, isLeft: true)
                    case .sleeping:
                        EmptyView()
                    case .loveHeart:
                        EyeHeartTwinkle(size: eyeD)
                    }
                }
                .position(leftEyeCenter)
            }

            // 2. Right Eye
            if expression == .sleeping {
                SleepingEyeView(size: eyeD, isLeft: false)
                    .position(rightEyeCenter)
            } else {
                EyeContainer(size: eyeD) {
                    switch expression {
                    case .happySmile:
                        EyeClosedArc(size: eyeD)
                    case .winkLeft:
                        EyeOpenTwinkle(size: eyeD)
                    case .winkRight:
                        EyeClosedArc(size: eyeD)
                    case .happySquint:
                        EyeSquintAngle(size: eyeD, isLeft: false)
                    case .sleeping:
                        EmptyView()
                    case .loveHeart:
                        EyeHeartTwinkle(size: eyeD)
                    }
                }
                .position(rightEyeCenter)
            }

            // 3. Cheeks (Soft cute blush)
            Ellipse()
                .fill(RadialGradient(colors: [Color(red: 1.0, green: 0.4, blue: 0.6).opacity(0.55), Color.clear], center: .center, startRadius: 0, endRadius: cheekW * 0.5))
                .frame(width: cheekW, height: cheekH)
                .position(leftCheekCenter)

            Ellipse()
                .fill(RadialGradient(colors: [Color(red: 1.0, green: 0.4, blue: 0.6).opacity(0.55), Color.clear], center: .center, startRadius: 0, endRadius: cheekW * 0.5))
                .frame(width: cheekW, height: cheekH)
                .position(rightCheekCenter)
        }
        .frame(width: w, height: h)
    }
}

// MARK: - Mimo Companion Avatar View

struct MiniAvatarView: View {
    let size: CGFloat
    var style: String? = nil
    var isWorking: Bool = false
    var isHovered: Bool? = nil
    var hoverPoint: CGPoint? = nil
    var isBackView: Bool = false
    var isSleeping: Bool = false
    var isWalking: Bool = false
    var activity: MascotIdleActivity = .auto
    var walkingTowardRight: Bool = true
    var walkingDistance: CGFloat? = nil
    var facing: MascotFacing? = nil
    var legSwing: Double = 0.0
    var time: Double? = nil

    @State private var internalHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMascotMotion
    private var activeStyle: String {
        "sprite"
    }

    private var activeHovered: Bool {
        isHovered ?? internalHovered
    }

    var body: some View {
        ZStack {
            if let species = MascotSpecies.drawn(style) {
                CritterMascotView(species: species, size: size,
                                  pose: CritterPose(working: isWorking, sleeping: isSleeping, walking: isWalking,
                                                    towardRight: walkingTowardRight || facing.map { [.right, .frontRight, .backRight].contains($0) } ?? false,
                                                    activity: activity),
                                  time: time ?? 0)
            } else if activeStyle == "sprite", let image = MascotActivityImages.image(activity: activity, working: isWorking, sleeping: isSleeping, walking: isWalking, time: time, reduceMotion: reduceMascotMotion) {
                Image(nsImage: image).resizable().scaledToFit()
                    // Constrain both dimensions: a height-only resizable image
                    // can report the full launcher width despite drawing a
                    // narrow avatar, leaving speech pointers far from its edge.
                    .frame(width: size * image.size.width / max(image.size.height, 1), height: size)
            } else if let seedling = MascotResourceImages.images["MascotSeedling"] {
                Image(nsImage: seedling)
                    .interpolation(.high)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * seedling.size.width / max(seedling.size.height, 1), height: size)
            } else {
                AppLogoView(size: size)
            }
        }
        .scaleEffect(activeHovered ? 1.05 : 1.0)
        .animation(.spring(response: 0.35, dampingFraction: 0.65), value: activeHovered)
        .onHover { hovering in
            if isHovered == nil {
                internalHovered = hovering
            }
        }
    }
}

// MARK: - Native Draggable Mascot Window Hosting View

@MainActor
enum MascotDragState {
    static var isDragging: Bool = false
    static var lastDragEndTime: Date = .distantPast
    static var onDragStarted: (() -> Void)?
    /// Compact frame before the wheel opened and the expanded frame it became. Opening near
    /// a screen edge pushes the window inwards; closing puts the mascot back where it was.
    static var frameBeforeWheel: (compact: NSRect, expanded: NSRect)?

    /// Keeps the visible mascot, not its transparent canvas, inside the screen under the
    /// cursor so it can sit flush against any edge, including right under the menu bar.
    /// `content` is the mascot's rendered bounds in top-left window coordinates.
    static func constrainedOrigin(_ origin: NSPoint, windowSize: NSSize, content: CGRect, in area: CGRect) -> NSPoint {
        var result = origin
        result.x = min(max(result.x, area.minX - content.minX), area.maxX - content.maxX)
        result.y = min(max(result.y, area.minY - windowSize.height + content.maxY), area.maxY - windowSize.height + content.minY)
        return result
    }
}

/// The mascot window is mostly transparent canvas above the avatar (room for captions and
/// the feature wheel). AppKit's default constraint keeps a window's top below the menu bar,
/// which stopped the avatar far from the top edge; MascotDragState.constrainedOrigin keeps
/// the visible avatar on screen instead.
final class MascotPanel: NSPanel {
    /// True while the mascot's menu is open, so arrow keys, Return and Esc reach it. The panel
    /// is non-activating: taking key does not bring Trans Tools to the front.
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class MascotHostingView<Content: View>: NSHostingView<Content> {
    private var mouseDownLocation: NSPoint?

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = event.locationInWindow
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window = self.window else {
            super.mouseDragged(with: event)
            return
        }
        if let start = mouseDownLocation {
            let dx = abs(event.locationInWindow.x - start.x)
            let dy = abs(event.locationInWindow.y - start.y)
            if dx > 3 || dy > 3 {
                MascotDragState.isDragging = true
                MascotDragState.lastDragEndTime = Date()
                MascotDragState.onDragStarted?()
                NSCursor.closedHand.push()
                // Track the drag manually instead of performDrag: the system drag keeps the
                // whole transparent canvas below the menu bar, and after the wheel collapses
                // it would measure the grab point against the old, larger frame.
                trackDrag(of: window)
                NSCursor.pop()
                MascotDragState.lastDragEndTime = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    MascotDragState.isDragging = false
                }
                return
            }
        }
        super.mouseDragged(with: event)
    }

    /// Moves the window with the cursor until mouse-up, keeping the grab point
    /// measured against the window's current frame.
    private func trackDrag(of window: NSWindow) {
        let start = NSEvent.mouseLocation
        let grab = NSPoint(x: start.x - window.frame.minX, y: start.y - window.frame.minY)
        let fallbackContent = CGRect(x: 55, y: 90, width: 80, height: 92)
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]),
              next.type == .leftMouseDragged {
            let mouse = NSEvent.mouseLocation
            var origin = NSPoint(x: mouse.x - grab.x, y: mouse.y - grab.y)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? window.screen {
                origin = MascotDragState.constrainedOrigin(
                    origin, windowSize: window.frame.size,
                    content: MeetingModel.shared?.mascotHeadBounds ?? fallbackContent,
                    in: screen.visibleFrame
                )
            }
            window.setFrameOrigin(origin)
        }
    }
}

// MARK: - Chip Chip Idle Activities Accessories & Visual Effects

struct MascotSleepingDeskBase: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            // Shadow beneath desk
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: 96, height: 14)
                .offset(y: 5)

            // Wooden Desk surface where Chip Chip rests peacefully
            ZStack {
                // Table top wood plank
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.82, green: 0.65, blue: 0.48),
                                Color(red: 0.65, green: 0.48, blue: 0.32)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 88, height: 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(Color(red: 0.92, green: 0.78, blue: 0.62).opacity(0.6), lineWidth: 0.8)
                    )

                // Table edge trim
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(red: 0.52, green: 0.36, blue: 0.22))
                    .frame(width: 86, height: 3)
                    .offset(y: 4)
            }
            .offset(y: 2)

            // Cozy warm night cup on the right side of the desk
            HStack {
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color(red: 0.95, green: 0.85, blue: 0.75))
                        .frame(width: 7, height: 8)
                    Circle()
                        .fill(Color.yellow.opacity(0.6))
                        .frame(width: 5, height: 2)
                        .offset(y: -3)
                }
                .offset(x: -8, y: -2)
            }
            .frame(width: 88)
        }
    }
}

struct MascotSleepingEffects: View {
    let time: Double

    var body: some View {
        ZStack {
            // Floating Zzz letters softly ascending from sleeping Chip Chip
            ForEach(0..<3) { i in
                let offsetPhase = fmod(time * 0.40 + Double(i) * 0.33, 1.0)
                let zX = CGFloat(8 + sin(offsetPhase * .pi * 2) * 6 + Double(i) * 6)
                let zY = CGFloat(-36 - offsetPhase * 32)
                let zScale = CGFloat(0.55 + offsetPhase * 0.65)
                let zAlpha = sin(offsetPhase * .pi) * 0.95

                Text(i == 0 ? "Z" : (i == 1 ? "z" : "z"))
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(red: 0.4, green: 0.85, blue: 1.0), Color(red: 0.7, green: 0.5, blue: 1.0)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: TransToolsTheme.navy.opacity(0.45), radius: 2)
                    .scaleEffect(zScale)
                    .opacity(zAlpha)
                    .offset(x: zX, y: zY)
            }
        }
    }
}

struct MascotMusicEffects: View {
    let time: Double

    var body: some View {
        ZStack {
            headphoneWaves
            floatingNotes
            beatSparkles
        }
    }

    private var headphoneWaves: some View {
            // Sound wave pulses radiating directly from Chip Chip's built-in headphones
            ForEach(0..<2) { i in
                let pulsePhase = fmod(time * 1.8 + Double(i) * 0.5, 1.0)
                let waveScale = CGFloat(0.7 + pulsePhase * 0.9)
                let waveAlpha = (1.0 - pulsePhase) * 0.75

                // Left ear sound wave
                Circle()
                    .stroke(
                        LinearGradient(colors: [Color.cyan.opacity(0.85), TransToolsTheme.navy.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1.5
                    )
                    .frame(width: 18, height: 18)
                    .scaleEffect(waveScale)
                    .opacity(waveAlpha)
                    .offset(x: -26, y: -22)

                // Right ear sound wave
                Circle()
                    .stroke(
                        LinearGradient(colors: [TransToolsTheme.navy.opacity(0.85), Color.pink.opacity(0.4)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1.5
                    )
                    .frame(width: 18, height: 18)
                    .scaleEffect(waveScale)
                    .opacity(waveAlpha)
                    .offset(x: 26, y: -22)
            }

    }

    private var floatingNotes: some View {
            // Dancing colorful musical notes floating around
            ForEach(0..<4) { i in
                let phase = fmod(time * 0.65 + Double(i) * 0.25, 1.0)
                let noteIcons = ["music.note", "music.quarternote.3", "music.note.list", "music.mic"]
                let isLeft = (i % 2 == 0)
                let horizontalDrift: Double = sin(phase * Double.pi * 2.0 + Double(i)) * 8.0
                let horizontalDistance: Double = 16.0 + horizontalDrift + Double(i) * 4.0
                let nX: CGFloat = CGFloat(isLeft ? -horizontalDistance : horizontalDistance)
                let nY = CGFloat(-38 - phase * 32)
                let nScale = CGFloat(0.65 + phase * 0.45)
                let nRot = sin(time * 3.5 + Double(i)) * 22.0
                let nAlpha = sin(phase * .pi) * 0.95

                Image(systemName: noteIcons[i % noteIcons.count])
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: isLeft
                                ? [Color(red: 0.35, green: 0.85, blue: 1.0), Color(red: 0.75, green: 0.45, blue: 1.0)]
                                : [Color(red: 1.0, green: 0.40, blue: 0.75), Color(red: 1.0, green: 0.75, blue: 0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: isLeft ? Color.cyan.opacity(0.6) : Color.pink.opacity(0.6), radius: 3)
                    .rotationEffect(.degrees(nRot))
                    .scaleEffect(nScale)
                    .opacity(nAlpha)
                    .offset(x: nX, y: nY)
            }

    }

    private var beatSparkles: some View {
            // Sparkle beats on rhythm
            ForEach(0..<2) { i in
                let spPhase = fmod(time * 1.4 + Double(i) * 0.5, 1.0)
                Image(systemName: "sparkle")
                    .font(.system(size: 7))
                    .foregroundStyle(Color.yellow)
                    .offset(x: (i == 0 ? -18 : 18) + CGFloat(sin(spPhase * 4) * 4), y: -48 - CGFloat(spPhase * 10))
                    .opacity(sin(spPhase * .pi) * 0.8)
                    .scaleEffect(CGFloat(0.5 + spPhase * 0.5))
            }
    }
}

struct MascotButterflyEffects: View {
    let time: Double

    var body: some View {
        let bx = CGFloat(sin(time * 1.6) * 26)
        let by = CGFloat(-40 + cos(time * 2.2) * 16)
        let wingFlap = abs(sin(time * 16.0))
        let flightAngle = cos(time * 1.6) * 25.0

        ZStack {
            // Sparkle pollen trail behind butterfly
            ForEach(0..<2) { i in
                let trailPhase = fmod(time * 1.5 + Double(i) * 0.5, 1.0)
                let trailAlpha = sin(trailPhase * .pi) * 0.8
                Circle()
                    .fill(Color(red: 1.0, green: 0.85, blue: 0.3))
                    .frame(width: 2.5, height: 2.5)
                    .shadow(color: Color.yellow, radius: 2)
                    .offset(x: bx - CGFloat(sin(time * 1.6) * 4) - CGFloat(trailPhase * 6),
                            y: by + CGFloat(cos(time * 2.2) * 4) + CGFloat(trailPhase * 6))
                    .opacity(trailAlpha)
            }

            // The animated flapping butterfly
            ZStack {
                HStack(spacing: 0.5) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(
                            LinearGradient(colors: [Color.cyan, TransToolsTheme.navy], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .rotationEffect(.degrees(-70))
                        .scaleEffect(x: CGFloat(0.3 + wingFlap * 0.7), y: 1.0, anchor: .trailing)

                    Image(systemName: "heart.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(
                            LinearGradient(colors: [Color.pink, Color.orange], startPoint: .topTrailing, endPoint: .bottomLeading)
                        )
                        .rotationEffect(.degrees(70))
                        .scaleEffect(x: CGFloat(0.3 + wingFlap * 0.7), y: 1.0, anchor: .leading)
                }

                Capsule()
                    .fill(Color(white: 0.15))
                    .frame(width: 2, height: 7)
            }
            .rotationEffect(.degrees(flightAngle))
            .shadow(color: Color.cyan.opacity(0.65), radius: 3)
            .offset(x: bx, y: by)
        }
    }
}

struct MascotFlowerPlant: View {
    var body: some View {
        VStack(spacing: -3) {
            // Flower blossom
            Image(systemName: "camera.macro")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.pink, Color.orange, Color.yellow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.pink.opacity(0.65), radius: 2.5)

            // Stem with attached leaves
            ZStack {
                // Stem
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.35, green: 0.82, blue: 0.40),
                                Color(red: 0.20, green: 0.65, blue: 0.28)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2.4, height: 16)

                // Left leaf firmly attached to the stem
                Image(systemName: "leaf.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Color(red: 0.28, green: 0.74, blue: 0.35))
                    .rotationEffect(.degrees(-45))
                    .offset(x: -4.5, y: 1)

                // Right small leaf
                Image(systemName: "leaf.fill")
                    .font(.system(size: 5.5))
                    .foregroundStyle(Color(red: 0.35, green: 0.80, blue: 0.42))
                    .rotationEffect(.degrees(40))
                    .offset(x: 4, y: -2.5)
            }
            .frame(width: 14, height: 16)
        }
    }
}

/// Custom cartoon thought cloud shape with soft rounded lobes
struct ThoughtCloudShape: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> some InsettableShape { insetted(by: amount) }

    func insetted(by amount: CGFloat) -> ThoughtCloudShape {
        var shape = self
        shape.insetAmount += amount
        return shape
    }

    func path(in inputRect: CGRect) -> Path {
        let rect = inputRect.insetBy(dx: insetAmount, dy: insetAmount)
        var path = Path()
        let cx = rect.midX
        let cy = rect.midY
        let rx = max(12, rect.width / 2 - 5)
        let ry = max(10, rect.height / 2 - 4)

        let lobeCount = 8
        let bumpFactors: [CGFloat] = [6.5, 5.0, 6.0, 7.5, 6.0, 4.5, 5.5, 6.5]

        var points: [CGPoint] = []
        var controls: [CGPoint] = []

        for i in 0..<lobeCount {
            let a = -CGFloat.pi / 2.0 + CGFloat(i) * 2.0 * CGFloat.pi / CGFloat(lobeCount)
            let x = cx + rx * cos(a)
            let y = cy + ry * sin(a)
            points.append(CGPoint(x: x, y: y))
        }

        for i in 0..<lobeCount {
            let midA = -CGFloat.pi / 2.0 + (CGFloat(i) + 0.5) * 2.0 * CGFloat.pi / CGFloat(lobeCount)
            let bump = bumpFactors[i]
            let ctrlX = cx + (rx + bump) * cos(midA)
            let ctrlY = cy + (ry + bump) * sin(midA)
            controls.append(CGPoint(x: ctrlX, y: ctrlY))
        }

        path.move(to: points[0])
        for i in 0..<lobeCount {
            let nextI = (i + 1) % lobeCount
            path.addQuadCurve(to: points[nextI], control: controls[i])
        }
        path.closeSubpath()
        return path
    }
}

private struct ChipChipThoughtItem {
    let main: String
    let sub: String?
}

struct MascotThinkingCloudEffect: View {
    let time: Double

    private let thoughts: [ChipChipThoughtItem] = [
        // 🇻🇳 Tiếng Việt
        ChipChipThoughtItem(main: "Hôm nay học từ\nmới chưa nè?", sub: nil),
        ChipChipThoughtItem(main: "Trà sữa hay\ncà phê ta?", sub: nil),
        ChipChipThoughtItem(main: "Giờ làm gì\nta nhỉ?", sub: nil),
        ChipChipThoughtItem(main: "Buồn ngủ ghê á…\nngủ xíu nha", sub: nil),
        ChipChipThoughtItem(main: "Cố lên nha!\nBạn làm được mà", sub: nil),
        ChipChipThoughtItem(main: "Ăn lẩu hay\ngà rán ta?", sub: nil),
        ChipChipThoughtItem(main: "\(MascotIdentity.name) đang\nsuy nghĩ…", sub: nil),

        // 🇬🇧 Tiếng Anh
        ChipChipThoughtItem(main: "What should I\ndo now?", sub: "Giờ làm gì ta?"),
        ChipChipThoughtItem(main: "Boba or coffee\ntoday?", sub: "Trà sữa hay cà phê?"),
        ChipChipThoughtItem(main: "Time to learn\nnew words!", sub: "Học từ mới thôi!"),
        ChipChipThoughtItem(main: "Keep going!\nYou got this!", sub: "Cố lên bạn ơi!"),
        ChipChipThoughtItem(main: "So sleepy…\nneed a nap", sub: "Buồn ngủ quá à"),
        ChipChipThoughtItem(main: "Nice weather\ntoday!", sub: "Trời hôm nay đẹp ghê!"),

        // 🇯🇵 Tiếng Nhật
        ChipChipThoughtItem(main: "何しようかな？", sub: "Giờ làm gì ta?"),
        ChipChipThoughtItem(main: "がんばってね！", sub: "Cố lên nhé bạn ơi!"),
        ChipChipThoughtItem(main: "タピオカ飲む？", sub: "Uống trà sữa hông?"),
        ChipChipThoughtItem(main: "単語覚えた？", sub: "Nhớ từ vựng chưa nè?"),
        ChipChipThoughtItem(main: "お腹すいたな〜", sub: "Đói bụng rồi nè~"),
        ChipChipThoughtItem(main: "今日もいい天気！", sub: "Hôm nay trời đẹp ghê!"),

        // 🇨🇳 Tiếng Trung
        ChipChipThoughtItem(main: "今天做什么呢？", sub: "Hôm nay làm gì nhỉ?"),
        ChipChipThoughtItem(main: "加油哦！你可以的", sub: "Cố lên! Bạn làm được mà"),
        ChipChipThoughtItem(main: "奶茶还是咖啡？", sub: "Trà sữa hay cà phê?"),
        ChipChipThoughtItem(main: "今天背单词了没？", sub: "Thuộc từ mới chưa nè?"),
        ChipChipThoughtItem(main: "好困呀…想睡觉", sub: "Buồn ngủ quá đi..."),
        ChipChipThoughtItem(main: "想吃好吃的啦！", sub: "Thèm ăn đồ ngon quá!")
    ]

    private var currentThoughtIndex: Int {
        // Luân phiên câu suy nghĩ mỗi 5.0 giây mượt mà
        let cycle = Int(time / 5.0)
        return abs(cycle) % thoughts.count
    }

    var body: some View {
        let thought = thoughts[currentThoughtIndex]
        let floatY = CGFloat(sin(time * 2.2) * 2.5)
        let popPhase = fmod(time, 5.0)
        let alpha = popPhase < 0.4 ? (popPhase / 0.4) : (popPhase > 4.5 ? (5.0 - popPhase) / 0.5 : 1.0)
        let scale = popPhase < 0.4 ? (0.75 + (popPhase / 0.4) * 0.25) : 1.0

        ZStack(alignment: .bottom) {
            // Little bubble 1 (gần đỉnh đầu Chip Chip)
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(Circle().strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 0.8))
                .frame(width: 4, height: 4)
                .shadow(color: Color.black.opacity(0.10), radius: 1.5, y: 1)
                .offset(x: 2, y: -65 + floatY * 0.2)

            // Little bubble 2 (giữa)
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(Circle().strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 0.8))
                .frame(width: 6.5, height: 6.5)
                .shadow(color: Color.black.opacity(0.10), radius: 1.5, y: 1)
                .offset(x: 3.5, y: -75 + floatY * 0.5)

            // Little bubble 3 (sát đáy đám mây)
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .overlay(Circle().strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 0.8))
                .frame(width: 9, height: 9)
                .shadow(color: Color.black.opacity(0.10), radius: 1.5, y: 1)
                .offset(x: 4.5, y: -86 + floatY * 0.8)

            // Đám mây suy nghĩ chính (Lobed Cartoon Cloud)
            VStack(spacing: 4) {
                Text(thought.main.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .lineSpacing(1.2)
                        .frame(maxWidth: .infinity)
                if let sub = thought.sub {
                    Text("(\(sub))")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.glassSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(width: thought.sub == nil ? 140 : 172)
            .background(
                ThoughtCloudShape()
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.97))
                    .shadow(color: Color.black.opacity(0.18), radius: 6, y: 2.5)
            )
            .overlay(
                ThoughtCloudShape()
                    .strokeBorder(TransToolsTheme.accent.opacity(0.30), lineWidth: 1.2)
            )
            .scaleEffect(scale)
            .opacity(alpha)
            .offset(x: 2, y: -104 + floatY)
        }
        .allowsHitTesting(false)
    }
}

/// A soft, irregular meadow outline, shared by the turf and its shadow.
struct MascotMeadowShape: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0.02, 0.52))
        path.addCurve(to: point(0.22, 0.16), control1: point(-0.02, 0.25), control2: point(0.13, 0.04))
        path.addCurve(to: point(0.48, 0.10), control1: point(0.32, 0.30), control2: point(0.36, -0.05))
        path.addCurve(to: point(0.75, 0.18), control1: point(0.59, 0.27), control2: point(0.65, 0.02))
        path.addCurve(to: point(0.98, 0.48), control1: point(0.85, 0.35), control2: point(1.02, 0.18))
        path.addCurve(to: point(0.79, 0.86), control1: point(1.04, 0.79), control2: point(0.88, 1.02))
        path.addCurve(to: point(0.53, 0.91), control1: point(0.69, 0.68), control2: point(0.65, 1.04))
        path.addCurve(to: point(0.25, 0.87), control1: point(0.40, 0.77), control2: point(0.37, 1.05))
        path.addCurve(to: point(0.02, 0.52), control1: point(0.12, 0.69), control2: point(-0.02, 0.86))
        path.closeSubpath()
        return path
    }
}

/// Small garden island beneath the PNG poses.
struct MascotDefaultGround: View {
    private func flower(_ color: Color, height: CGFloat) -> some View {
        ZStack {
            Capsule().fill(Color(red: 0.37, green: 0.49, blue: 0.18))
                .frame(width: 1.3, height: height).offset(y: height / 2)
            Ellipse().fill(Color(red: 0.57, green: 0.68, blue: 0.28))
                .frame(width: 5, height: 2.5).rotationEffect(.degrees(-30))
                .offset(x: -2.3, y: height * 0.55)
            ForEach(0..<5) { petal in
                Circle().fill(color).frame(width: 4.2, height: 4.2)
                    .offset(y: -2.7).rotationEffect(.degrees(Double(petal) * 72))
            }
            Circle().fill(Color(red: 1, green: 0.78, blue: 0.30))
                .frame(width: 3, height: 3)
        }
        .frame(width: 11, height: 11)
    }

    var body: some View {
        ZStack {
            MascotMeadowShape()
                .fill(Color.black.opacity(0.10))
                .frame(width: 72, height: 10)
                .blur(radius: 3)
                .offset(y: 4)
            MascotMeadowShape()
                .fill(LinearGradient(
                    colors: [Color(red: 0.65, green: 0.75, blue: 0.36),
                             Color(red: 0.35, green: 0.48, blue: 0.19)],
                    startPoint: .top, endPoint: .bottom))
                .overlay(MascotMeadowShape().stroke(Color(red: 0.79, green: 0.86, blue: 0.55).opacity(0.65), lineWidth: 0.6))
                .frame(width: 84, height: 16)
            // Keep plants at the edges so the mascot's feet remain visible.
            ForEach(0..<2) { side in
                let x: CGFloat = side == 0 ? -24 : 25
                ZStack {
                    ForEach(0..<3) { blade in
                        Capsule().fill(Color(red: 0.45, green: 0.59, blue: 0.23).opacity(0.90))
                            .frame(width: 1.3, height: CGFloat(5 + blade * 2))
                            .rotationEffect(.degrees(Double(blade - 1) * 23), anchor: .bottom)
                            .offset(x: CGFloat(blade - 1) * 2, y: -2)
                    }
                }
                .offset(x: x, y: -1)
            }
            flower(Color(red: 1, green: 0.68, blue: 0.78), height: 10)
                .offset(x: -34, y: -9)
            flower(Color(red: 0.97, green: 0.98, blue: 1), height: 7)
                .scaleEffect(0.85).offset(x: 34, y: -6)
        }
        .frame(width: 80, height: 12)
        .offset(y: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MascotOutdoorSky: View {
    let time: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func cloud(width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            Capsule().frame(width: width, height: width * 0.28)
            Circle().frame(width: width * 0.43, height: width * 0.43).offset(x: -width * 0.14, y: -width * 0.06)
            Circle().frame(width: width * 0.34, height: width * 0.34).offset(x: width * 0.17, y: -width * 0.04)
        }
        .foregroundStyle(Color.white.opacity(0.82))
        .shadow(color: Color.cyan.opacity(0.12), radius: 2, y: 1)
    }

    var body: some View {
        // Keep the clock live even when Reduce Motion freezes cloud animation.
        TimelineView(.periodic(from: .now, by: 60)) { tick in
            let hour = Double(Calendar.current.component(.hour, from: tick.date))
                + Double(Calendar.current.component(.minute, from: tick.date)) / 60
            let daylight = hour >= 6 && hour < 18
            let warm = hour < 8 || hour >= 16
            let drift = reduceMotion ? 0 : sin(time * 0.18) * 3
            let sky = daylight
                ? (warm ? Color(red: 1, green: 0.73, blue: 0.55) : Color(red: 0.52, green: 0.80, blue: 0.98))
                : Color(red: 0.34, green: 0.38, blue: 0.72)
            ZStack {
                Ellipse()
                    .fill(LinearGradient(colors: [sky.opacity(0.30), sky.opacity(0.14), .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .blur(radius: 4)
                if daylight {
                    let progress = (hour - 6) / 12
                    ZStack {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 27)).foregroundStyle(warm ? .orange.opacity(0.75) : .yellow.opacity(0.85))
                        Circle().fill(Color(red: 1, green: 0.88, blue: 0.46)).frame(width: 17, height: 17)
                        HStack(spacing: 4) {
                            Circle().frame(width: 1.5, height: 1.5)
                            Circle().frame(width: 1.5, height: 1.5)
                        }.foregroundStyle(Color.brown.opacity(0.7)).offset(y: -1)
                        Path { path in
                            path.move(to: CGPoint(x: 10, y: 15))
                            path.addQuadCurve(to: CGPoint(x: 16, y: 15), control: CGPoint(x: 13, y: 19))
                        }.stroke(Color.brown.opacity(0.7), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
                    }
                    .frame(width: 27, height: 27)
                    .shadow(color: .orange.opacity(0.2), radius: 5)
                    .offset(x: -42 + progress * 84, y: -9 - sin(progress * .pi) * 14)
                } else {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 19)).foregroundStyle(Color(red: 1, green: 0.94, blue: 0.72).opacity(0.85))
                        .offset(x: 20, y: -20)
                }
                cloud(width: 29).opacity(daylight ? 1 : 0.45).offset(x: -32 + drift, y: -4)
                cloud(width: 22).opacity(daylight ? 0.75 : 0.35).offset(x: 33 - drift * 0.7, y: -8)
            }
            .frame(width: 126, height: 64)
        }
        .frame(width: 126, height: 64)
        .offset(y: -55)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MascotFlowerEffects: View {
    let time: Double

    var body: some View {
        let sway = sin(time * 2.0) * 4.0
        ZStack {
            // Small yellow side bud on the left to balance the scene
            VStack(spacing: -2) {
                Image(systemName: "camera.macro")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(colors: [Color.yellow, Color.orange], startPoint: .top, endPoint: .bottom)
                    )
                Capsule()
                    .fill(Color(red: 0.25, green: 0.70, blue: 0.32))
                    .frame(width: 1.8, height: 8)
            }
            .rotationEffect(.degrees(-sway * 0.7), anchor: .bottom)
            .offset(x: -24, y: 0)

            // Main Blooming Flower at lower right corner with stem, leaves, and gentle wind sway
            MascotFlowerPlant()
                .rotationEffect(.degrees(sway), anchor: .bottom)
                .offset(x: 24, y: -2)

            // Floral sparkles
            ForEach(0..<2) { i in
                let pPhase = fmod(time * 0.7 + Double(i) * 0.5, 1.0)
                Image(systemName: "sparkle")
                    .font(.system(size: 7))
                    .foregroundStyle(Color(red: 1.0, green: 0.6, blue: 0.8))
                    .offset(x: 23 - CGFloat(pPhase * 8), y: -16 - CGFloat(pPhase * 14))
                    .opacity(sin(pPhase * .pi) * 0.85)
                    .scaleEffect(CGFloat(0.5 + pPhase * 0.5))
            }
        }
    }
}

struct MascotTeaEffects: View {
    let time: Double

    var body: some View {
        ZStack {
            // Rising fragrant coffee steam curls above the coffee mug held by Chip Chip
            ForEach(0..<2) { i in
                let sPhase = fmod(time * 0.8 + Double(i) * 0.5, 1.0)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 12))
                    path.addCurve(to: CGPoint(x: 2, y: 0), control1: CGPoint(x: -3, y: 8), control2: CGPoint(x: 3, y: 4))
                }
                .stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                .frame(width: 6, height: 14)
                .offset(x: CGFloat((i == 0 ? -2.5 : 2.5) + sin(sPhase * 4.0) * 1.5), y: CGFloat(-32 - sPhase * 11))
                .opacity(sin(sPhase * .pi) * 0.75)
            }
        }
    }
}


// MARK: - Fishing Activity Diorama (Tiểu cảnh câu cá trọn vẹn)

struct MascotBambooRodShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + 2.0)
        )
        return path
    }
}

struct MascotFishingLineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

struct MascotFishingBase: View {
    let time: Double

    var body: some View {
        ZStack(alignment: .bottom) {
            // 1. Soft island drop shadow
            Ellipse()
                .fill(Color.black.opacity(0.18))
                .frame(width: 108, height: 16)
                .offset(y: 4)

            // 2. Clear Blue Curved Pond on the right
            ZStack {
                // Pond water basin
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.15, green: 0.75, blue: 0.92).opacity(0.40),
                                Color(red: 0.08, green: 0.45, blue: 0.78).opacity(0.25)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 58, height: 14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.cyan.opacity(0.40), lineWidth: 0.8)
                    )
                    .offset(x: 20, y: 1)

                // Expanding water ripples under the bobber
                ForEach(0..<2) { i in
                    let rPhase = fmod(time * 0.85 + Double(i) * 0.5, 1.0)
                    Ellipse()
                        .stroke(Color.white.opacity(Double(1.0 - rPhase) * 0.45), lineWidth: 0.8)
                        .frame(width: CGFloat(8 + rPhase * 16), height: CGFloat(3.5 + rPhase * 6))
                        .offset(x: 34, y: 1)
                }

                // Tiny water lily leaf & flower
                ZStack {
                    Circle()
                        .fill(Color(red: 0.25, green: 0.78, blue: 0.45).opacity(0.85))
                        .frame(width: 7.5, height: 5.5)
                    Circle()
                        .fill(Color.pink.opacity(0.9))
                        .frame(width: 2.8, height: 2.8)
                        .offset(y: -1)
                }
                .offset(x: 13, y: 0)
            }

            // 3. Wooden Pier / Dock on the left (Where Chip Chip sits facing the pond)
            ZStack {
                HStack(spacing: 1.5) {
                    ForEach(0..<5) { plank in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.74, green: 0.54, blue: 0.36),
                                        Color(red: 0.56, green: 0.38, blue: 0.22)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 8.5, height: 6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 1.5)
                                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 0.5)
                            )
                    }
                }
                .offset(x: -20, y: 1)

                // Dock pier wooden piles into the water
                HStack(spacing: 24) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color(red: 0.45, green: 0.30, blue: 0.18))
                        .frame(width: 3.5, height: 7)
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color(red: 0.45, green: 0.30, blue: 0.18))
                        .frame(width: 3.5, height: 7)
                }
                .offset(x: -20, y: 5)

                // Cute wooden bait bucket sitting behind Chip Chip on the dock
                ZStack {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.65, green: 0.45, blue: 0.28), Color(red: 0.42, green: 0.28, blue: 0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 8, height: 7.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2)
                                .strokeBorder(Color(red: 0.85, green: 0.75, blue: 0.5).opacity(0.6), lineWidth: 0.6)
                        )

                    // Water shimmer inside bucket
                    Ellipse()
                        .fill(Color.cyan.opacity(0.7))
                        .frame(width: 6.5, height: 2.2)
                        .offset(y: -2.8)

                    // Tiny metal wire handle (properly bounded Ellipse)
                    Ellipse()
                        .stroke(Color.gray.opacity(0.75), lineWidth: 0.8)
                        .frame(width: 7, height: 5)
                        .offset(y: -4.5)
                }
                .offset(x: -37, y: -1)
            }
        }
    }
}

struct MascotFishingOverlay: View {
    let time: Double
    var walkX: CGFloat = -13.0
    var bobY: CGFloat = 4.0
    var tilt: Double = 3.0

    var body: some View {
        let bobberY = sin(time * 3.0) * 1.8
        let isNibbling = sin(time * 0.9) > 0.65
        let extraNibbleDip: CGFloat = isNibbling ? CGFloat(abs(sin(time * 12.0)) * 2.5) : 0

        // Chip Chip sits on the dock (walkX = -13, bobY = 4).
        // From this rear angle, the rod is held in front of Chip Chip's lap and emerges naturally from the right flank toward the pond.
        let rodBaseX: CGFloat = walkX + 13.5 // ~ 0.5 pt (right side of waist, in front of body)
        let rodBaseY: CGFloat = bobY - 12.0  // ~ -8.0 pt (waist/lap level, well below head/ears)

        // Rod tip flexing gracefully over the pond
        let rodTipX: CGFloat = 27.5 + CGFloat(sin(time * 2.5) * 0.8)
        let rodTipY: CGFloat = -22.5 + CGFloat(sin(time * 2.5) * 1.0) - extraNibbleDip

        let rodW = max(2.0, rodTipX - rodBaseX)
        let rodH = max(2.0, rodBaseY - rodTipY)
        let rodCenterX = (rodBaseX + rodTipX) / 2.0
        let rodCenterY = (rodBaseY + rodTipY) / 2.0

        let lineTargetX: CGFloat = 34.0
        let lineTargetY: CGFloat = 1.0 + bobberY + extraNibbleDip

        let lineW = max(1.0, lineTargetX - rodTipX)
        let lineH = max(2.0, lineTargetY - rodTipY)
        let lineCenterX = (rodTipX + lineTargetX) / 2.0
        let lineCenterY = (rodTipY + lineTargetY) / 2.0

        ZStack {
            // Flexible bamboo fishing rod extending naturally from in front of Chip Chip's lap out over the pond
            MascotBambooRodShape()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 0.70, green: 0.48, blue: 0.25), // Bamboo handle
                            Color(red: 0.88, green: 0.68, blue: 0.38), // Golden bamboo shaft
                            Color(red: 1.00, green: 0.90, blue: 0.58)  // Light flexible tip
                        ],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    ),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )
                .frame(width: rodW, height: rodH)
                .offset(x: rodCenterX, y: rodCenterY)

            // Fishing line from rod tip down to the bobber with bounded frame
            MascotFishingLineShape()
                .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))
                .frame(width: lineW, height: lineH)
                .offset(x: lineCenterX, y: lineCenterY)

            // Two-tone Red & White Fishing Bobber (Phao câu)
            ZStack {
                Circle()
                    .fill(Color.white)
                    .frame(width: 5.5, height: 5.5)
                Circle()
                    .fill(Color.red)
                    .frame(width: 5.5, height: 5.5)
                    .mask(
                        Rectangle()
                            .frame(width: 6, height: 3)
                            .offset(y: -1.5)
                    )
            }
            .shadow(color: Color.red.opacity(0.4), radius: 1.5)
            .offset(x: lineTargetX, y: lineTargetY)

            // Playful jumping fish leaping out of water
            let fishCycle = fmod(time * 0.35, 1.0)
            if fishCycle > 0.65 {
                let jumpProgress = (fishCycle - 0.65) / 0.35
                let fishX = CGFloat(18 + jumpProgress * 24)
                let fishY = CGFloat(-sin(jumpProgress * .pi) * 16)
                let fishRot = (jumpProgress - 0.5) * 80.0

                Image(systemName: "fish.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.orange, Color.yellow],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .rotationEffect(.degrees(fishRot))
                    .offset(x: fishX, y: fishY)
                    .shadow(color: Color.orange.opacity(0.5), radius: 2)

                // Water splash droplets
                ForEach(0..<2) { d in
                    Circle()
                        .fill(Color.cyan.opacity(0.85))
                        .frame(width: 2, height: 2)
                        .offset(x: fishX + CGFloat((d == 0 ? -3 : 4)), y: fishY + 3)
                        .opacity(sin(jumpProgress * .pi))
                }
            }
        }
    }
}

struct MascotStrollingEffects: View {
    let time: Double
    let walkX: CGFloat

    var body: some View {
        ZStack {
            // The shared meadow supplies the ground; keep only walking effects here.
            // Step dust puffs under Chip Chip's feet
            ForEach(0..<2) { i in
                let dustPhase = fmod(time * 2.4 + Double(i) * 0.5, 1.0)
                Circle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 4 * (1 - dustPhase), height: 2.5 * (1 - dustPhase))
                    .offset(x: walkX + (i == 0 ? -6 : 6), y: 3 + dustPhase * 2.5)
                    .opacity(sin(dustPhase * .pi) * 0.6)
            }

            // Drifting park leaves staying within the diorama
            ForEach(0..<2) { i in
                let leafPhase = fmod(time * 0.8 + Double(i) * 0.5, 1.0)
                let lX = CGFloat(-22 + leafPhase * 44)
                let lY = CGFloat(-8 - sin(leafPhase * .pi) * 12)
                let lRot = leafPhase * 360.0

                Image(systemName: i == 0 ? "leaf.fill" : "sparkle")
                    .font(.system(size: i == 0 ? 6.5 : 5.5))
                    .foregroundStyle(i == 0 ? Color(red: 0.5, green: 0.85, blue: 0.4).opacity(0.7) : Color.yellow.opacity(0.6))
                    .rotationEffect(.degrees(lRot))
                    .offset(x: lX, y: lY)
                    .opacity(sin(leafPhase * .pi) * 0.8)
            }
        }
    }
}

// MARK: - Floating Mimo Assistant Widget

struct FloatingMascotView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var learningCoach = LearningCoach.shared
    @ObservedObject private var lessonAudio = LanguagePronunciationService.shared
    @ObservedObject private var conversation = ConversationController.shared
    @ObservedObject var model: MeetingModel
    @State private var isHovered = false
    private var showQuickMenu: Bool {
        get { model.isMascotQuickMenuPresented }
        nonmutating set { model.isMascotQuickMenuPresented = newValue }
    }
    @State private var lastActiveDate = Date()
    @State private var spinStartTime: Date? = nil
    @State private var renderingVisible = true
    @State private var showContextPanel = false
    @State private var dropTargeted = false
    @State private var mascotBounds: CGRect = .zero
    @State private var contextAnchor: CGRect = .zero
    @State private var contextEdge: Edge = .trailing
    @State private var wheelLayout = MascotMenuGeometry.make(groups: MascotFeatureWheel.groups, center: .zero, screen: nil)

    private struct MascotMotionState {
        var bobY: CGFloat = 0
        var tilt: Double = 0
        var squashX: CGFloat = 1.0
        var squashY: CGFloat = 1.0
        var scaleX: CGFloat = 1.0
        var walkX: CGFloat = 0
        var expression: MascotExpression? = nil
        var strokeX: CGFloat = 0
        var strokeY: CGFloat = 0
        var penAngle: Double = 0
        var shadowRad: CGFloat = 3.2
        var shadowOffsetY: CGFloat = 2.5
        var shadowAlpha: Double = 0.20
        var legSwing: Double = 0.0
        var turnY: Double = 0.0
    }

    private func computeMotion(time: Double, speed: Double, isIdle: Bool, activeActivity: MascotIdleActivity, isSpinning: Bool, spinElapsed: TimeInterval) -> MascotMotionState {
        var m = MascotMotionState()
        if isSpinning {
            let spinDuration: Double = 0.72
            let p = min(1.0, max(0.0, spinElapsed / spinDuration))
            m.bobY = -CGFloat(sin(p * .pi) * 8.0)
            m.tilt = sin(p * .pi * 2.0) * 3.5
            m.scaleX = 1.0
            m.expression = .happySmile
            m.shadowRad = 4.2
            m.shadowOffsetY = 3.5
            m.shadowAlpha = 0.16
            return m
        }
        if model.running {
            m.strokeX = CGFloat(sin(time * 10.0 * speed) * 3.5)
            m.strokeY = CGFloat(cos(time * 10.0 * speed) * 1.8)
            m.penAngle = sin(time * 10.0 * speed) * 14.0
            m.bobY = CGFloat(sin(time * 4.5 * speed) * 1.2)
            m.tilt = sin(time * 4.5 * speed) * 1.8
            m.shadowRad = 3.0
            m.shadowOffsetY = 2.0
            m.shadowAlpha = 0.22
            m.legSwing = 0.0
            m.turnY = 0.0
            return m
        }
        if isIdle {
            switch activeActivity {
            case .fishing:
                let fishBreath = sin(time * 1.5)
                m.walkX = -13.0
                m.bobY = 4.0 + CGFloat(fishBreath * 0.8)
                m.tilt = 3.0 + sin(time * 1.0) * 0.8
                m.expression = nil
                m.shadowRad = 3.5
                m.shadowOffsetY = 2.0
                m.shadowAlpha = 0.22
                m.legSwing = 0.0
            case .sleeping:
                let sleepBreath = sin(time * 1.2)
                m.walkX = -4.0
                m.bobY = 3.0 + CGFloat(sleepBreath * 1.0)
                m.tilt = sin(time * 1.2) * 0.6
                m.squashX = CGFloat(1.02 - sleepBreath * 0.015)
                m.squashY = CGFloat(0.98 + sleepBreath * 0.02)
                m.expression = nil
                m.shadowRad = 3.5
                m.shadowOffsetY = 2.0
                m.shadowAlpha = 0.20
                m.legSwing = 0.0
            case .strolling:
                let strollCycle = sin(time * 0.75) // Nhịp dạo bước êm ái, chu kỳ ~8.4s
                m.walkX = CGFloat(strollCycle * 24.0) // Biên độ bước 48pt
                let strollSpeed = cos(time * 0.75)
                if abs(strollSpeed) > 0.25 {
                    let stepBounce = abs(sin(time * 3.5))
                    m.bobY = -CGFloat(stepBounce * 1.8)
                    m.tilt = sin(time * 3.5) * (strollSpeed > 0 ? 1.5 : -1.5)
                } else {
                    m.bobY = 0.0
                    m.tilt = 0.0
                }
                m.scaleX = 1.0
                m.squashX = 1.0
                m.squashY = 1.0
                m.legSwing = 0.0
                m.expression = nil
                m.shadowRad = 3.2
                m.shadowOffsetY = 2.5
                m.shadowAlpha = 0.22
            case .catchingButterfly:
                let bx = sin(time * 1.6) * 26.0
                m.tilt = (bx / 26.0) * 8.0
                let reachHop = max(0, sin(time * 3.2))
                m.bobY = -CGFloat(reachHop * 3.5)
                m.expression = nil
                m.shadowRad = 3.2
                m.shadowOffsetY = 2.6
                m.shadowAlpha = 0.22
                m.legSwing = Double(reachHop * 10.0)
            case .pickingFlowers:
                let flowerCycle = sin(time * 1.8)
                m.tilt = 10.0 + flowerCycle * 2.0
                m.bobY = 3.5 + CGFloat(flowerCycle * 1.5)
                m.expression = nil
                m.shadowRad = 3.0
                m.shadowOffsetY = 2.2
                m.shadowAlpha = 0.20
                m.legSwing = 0.0
            case .listeningMusic:
                let groovePulse = abs(sin(time * 6.5))
                m.bobY = -CGFloat(groovePulse * 5.0)
                m.tilt = sin(time * 3.25) * 4.5
                m.squashX = CGFloat(1.0 + groovePulse * 0.03)
                m.squashY = CGFloat(1.0 - groovePulse * 0.04)
                m.expression = nil
                m.shadowRad = 3.5
                m.shadowOffsetY = 2.8
                m.shadowAlpha = 0.25
                // Foot tapping to music beat
                m.legSwing = max(0, sin(time * 6.5)) * 14.0
            case .writing:
                m.expression = nil
                m.bobY = 0
                m.tilt = 0
            case .thinking:
                let thinkCycle = sin(time * 1.8)
                m.bobY = CGFloat(thinkCycle * 1.5)
                m.tilt = -4.5 + thinkCycle * 1.5 // Nghiêng nhẹ đầu suy nghĩ
                m.expression = .happySmile
                m.shadowRad = 3.2
                m.shadowOffsetY = 2.4
                m.shadowAlpha = 0.20
            case .sippingTea:
                let sipCycle = sin(time * 1.6)
                m.bobY = 1.0 + CGFloat(sipCycle * 1.2)
                m.tilt = sin(time * 0.8) * 1.5
                m.expression = nil
                m.shadowRad = 3.0
                m.shadowOffsetY = 2.3
                m.shadowAlpha = 0.20
            case .auto:
                let idleCycle = sin(time * 1.5)
                m.bobY = CGFloat(idleCycle * 1.8)
                m.tilt = sin(time * 0.75) * 1.2
                m.squashX = CGFloat(1.0 - idleCycle * 0.012)
                m.squashY = CGFloat(1.0 + idleCycle * 0.018)
                m.shadowRad = 3.2
                m.shadowOffsetY = 2.5
                m.shadowAlpha = 0.20
            }
        } else {
            let idleCycle = sin(time * 1.5)
            m.bobY = CGFloat(idleCycle * 1.8)
            m.tilt = sin(time * 0.75) * 1.2
            m.squashX = CGFloat(1.0 - idleCycle * 0.012)
            m.squashY = CGFloat(1.0 + idleCycle * 0.018)
            m.shadowRad = 3.2
            m.shadowOffsetY = 2.5
            m.shadowAlpha = 0.20
        }
        return m
    }

    private struct MascotRenderContext {
        let motion: MascotMotionState
        let activeActivity: MascotIdleActivity
        let isIdle: Bool
        let isBackView: Bool
        let isSleeping: Bool
        let isWalking: Bool
        let walkingTowardRight: Bool
        let walkingDistance: CGFloat?
        let facing: MascotFacing?
        let sparkPhase1: Double
        let sparkPhase2: Double
    }

    private func makeRenderContext(now: Date) -> MascotRenderContext {
        let time = reduceMotion ? 0 : now.timeIntervalSinceReferenceDate
        let isHearingSpeech = (Date().timeIntervalSince(model.lastAudio ?? .distantPast) < 1.8)
        let speed: Double = isHearingSpeech ? 1.4 : 1.0

        let idleDuration = min(MascotIdlePolicy.systemIdleSeconds, max(0, now.timeIntervalSince(lastActiveDate)))
        let isIdle = !model.isChipChipLearning && !model.running && !conversation.active && !model.busy && !isHovered && !showQuickMenu &&
            !model.isBubbleVisible && !model.isBubbleHovered && idleDuration >= MascotIdlePolicy.idleThreshold

        let activeActivity: MascotIdleActivity = {
            if model.miniTools.mascotFacingTowardPanel != nil {
                return .auto
            } else if !isIdle {
                return .auto
            } else if model.mascotIdleActivity != .auto {
                return model.mascotIdleActivity
            } else {
                return MascotIdlePolicy.activity(
                    idleSeconds: idleDuration,
                    hour: Calendar.current.component(.hour, from: now),
                    foregroundBundle: NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "",
                    conservingEnergy: ProcessInfo.processInfo.isLowPowerModeEnabled ||
                        ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical,
                    heardAudioRecently: now.timeIntervalSince(model.lastAudio ?? .distantPast) < 120)

            }
        }()

        let spinDuration: TimeInterval = 0.72
        let spinElapsed = spinStartTime.map { now.timeIntervalSince($0) } ?? 0.0
        let isSpinning = spinStartTime != nil && spinElapsed >= 0 && spinElapsed < spinDuration

        var m = computeMotion(time: time, speed: speed, isIdle: isIdle, activeActivity: activeActivity, isSpinning: isSpinning, spinElapsed: spinElapsed)

        // A meeting needs a clear writing pose, not perpetual breathing and sparkles.
        if model.running && !isHovered && !isSpinning {
            m = MascotMotionState()
        }

        if model.isChipChipLearning {
            let response = max(0, 1 - now.timeIntervalSince(learningCoach.reactionAt) / 0.8)
            m.bobY = CGFloat(sin(time * 1.7) * 1.5)
            m.tilt = lessonAudio.isSpeaking ? sin(time * 6) * 3 : sin(time * 1.3) * 1.5 + response * 5
            m.walkX = 0
            m.legSwing = 0
        }

        let isBackView = isIdle && activeActivity == .fishing
        let isSleeping = isIdle && activeActivity == .sleeping

        var isWalking = false
        var walkingTowardRight = true
        var walkingDistance: CGFloat? = nil
        var facingToUse: MascotFacing? = nil

        if model.isChipChipLearning {
            facingToUse = .frontLeft
        } else if isSpinning {
            facingToUse = MascotFacing.spin(elapsed: spinElapsed, duration: spinDuration)
        } else if isIdle && activeActivity == .strolling {
            if model.mascotStyle == "pixel" {
                // Pixel mode handled by 2D sprite
            } else {
                let strollCos = cos(time * 0.75)
                if strollCos > 0.25 {
                    isWalking = true
                    walkingTowardRight = true
                    walkingDistance = CGFloat((sin(time * 0.75) + 1.0) * 24.0)
                } else if strollCos < -0.25 {
                    isWalking = true
                    walkingTowardRight = false
                    walkingDistance = CGFloat((1.0 - sin(time * 0.75)) * 24.0)
                } else {
                    // Nhịp quay đầu mượt qua các góc nhìn trước
                    let strollSin = sin(time * 0.75)
                    if strollCos >= 0 {
                        if strollSin > 0.12 { facingToUse = .frontRight }
                        else if strollSin < -0.12 { facingToUse = .frontLeft }
                        else { facingToUse = .front }
                    } else {
                        if strollSin > 0.12 { facingToUse = .frontLeft }
                        else if strollSin < -0.12 { facingToUse = .frontRight }
                        else { facingToUse = .front }
                    }
                }
            }
        } else if conversation.active {
            facingToUse = .front
        } else if !model.running && !isBackView && !isSleeping {
            facingToUse = .front
        }

        if let panelFacing = model.miniTools.mascotFacingTowardPanel,
           !model.running && !conversation.active && !isSleeping && !isBackView {
            isWalking = false
            facingToUse = panelFacing
        }

        // Drawn mascots animate their own bodies, like the sprite clips.
        if MascotSpecies.drawn(model.mascotStyle) != nil || (model.mascotStyle == "sprite" &&
           ((model.running && MascotActivityImages.hasAnimation(.writing)) ||
            (isIdle && MascotActivityImages.hasAnimation(activeActivity)))) {
            m.tilt = 0
            m.bobY = 0
            m.squashX = 1
            m.squashY = 1
            m.legSwing = 0
        }

        return MascotRenderContext(
            motion: m,
            activeActivity: activeActivity,
            isIdle: isIdle,
            isBackView: isBackView,
            isSleeping: isSleeping,
            isWalking: isWalking,
            walkingTowardRight: walkingTowardRight,
            walkingDistance: walkingDistance,
            facing: facingToUse,
            sparkPhase1: fmod(time * 1.3, 1.0),
            sparkPhase2: fmod((time * 1.3) + 0.5, 1.0)
        )
    }

    @ViewBuilder
    private func mascotContent(rc: MascotRenderContext, time: Double) -> some View {
        let m = rc.motion
        ZStack(alignment: .bottom) {
            // Đã bỏ thảm cỏ xanh theo yêu cầu; thay bằng bóng tiếp xúc êm ái dưới chân
            if !(rc.isIdle && (rc.activeActivity == .fishing || (rc.activeActivity == .sleeping && model.mascotStyle == "pixel"))) {
                Ellipse()
                    .fill(Color.black.opacity(0.12))
                    .frame(width: 48, height: 6.5)
                    .blur(radius: 2)
                    .offset(x: m.walkX, y: 3)
                    .allowsHitTesting(false)
            }
            if model.mascotStyle != "pixel", rc.isIdle,
               [.pickingFlowers, .catchingButterfly, .strolling, .fishing].contains(rc.activeActivity) {
                MascotOutdoorSky(time: time)
                    .offset(x: m.walkX)
            }
            // Background Dioramas (Tiểu cảnh trọn vẹn bo tròn):
            if rc.isIdle && rc.activeActivity == .fishing {
                MascotFishingBase(time: time)
            }

            if rc.isIdle && rc.activeActivity == .sleeping && model.mascotStyle == "pixel" {
                MascotSleepingDeskBase()
            }

            if rc.isIdle && rc.activeActivity == .strolling {
                MascotStrollingEffects(time: time, walkX: m.walkX)
            }

            if rc.isIdle && rc.activeActivity == .pickingFlowers {
                MascotFlowerEffects(time: time)
            }

            // Mimo Companion Avatar
            MiniAvatarView(
                size: (model.mascotStyle == "pixel" ? 64 : 80) * 0.88,
                style: model.mascotStyle,
                isWorking: model.running || conversation.active,
                isHovered: false,
                hoverPoint: nil,
                isBackView: rc.isBackView,
                isSleeping: rc.isSleeping,
                isWalking: rc.isWalking,
                activity: rc.isIdle ? rc.activeActivity : .auto,
                walkingTowardRight: rc.walkingTowardRight,
                walkingDistance: rc.walkingDistance,
                facing: rc.facing,
                legSwing: m.legSwing,
                time: model.running ? 0 : time
            )
            .onHover { hovering in
                isHovered = hovering
                model.isMascotHovered = hovering || showQuickMenu
                if hovering { lastActiveDate = Date() }
            }
            .scaleEffect(x: m.squashX * m.scaleX, y: m.squashY, anchor: .bottom)
            .offset(x: m.walkX, y: m.bobY)
            .rotationEffect(.degrees(m.tilt), anchor: .bottom)
            .shadow(
                color: Color.black.opacity(m.shadowAlpha),
                radius: m.shadowRad,
                y: m.shadowOffsetY
            )
            // Measure after the avatar's motion transforms so the speech-card
            // pointer follows the rendered person, not its unshifted layout box.
            .background(GeometryReader { geometry in
                Color.clear.preference(key: MascotHeadBoundsKey.self,
                    value: geometry.frame(in: .named("mascotCanvas")))
            })
            .animation(.spring(response: 0.35, dampingFraction: 0.70), value: m.scaleX)
            .animation(.spring(response: 0.35, dampingFraction: 0.65), value: isHovered)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: model.running)

            // Foreground Activity Overlays:
            if rc.isIdle && rc.activeActivity == .fishing {
                MascotFishingOverlay(time: time, walkX: m.walkX, bobY: m.bobY, tilt: m.tilt)
            }

            if rc.isIdle && rc.activeActivity == .sleeping {
                MascotSleepingEffects(time: time)
                    .offset(x: m.walkX, y: m.bobY)
            }

            if rc.isIdle && rc.activeActivity == .listeningMusic {
                MascotMusicEffects(time: time)
                    .offset(x: m.walkX, y: m.bobY)
            }

            if rc.isIdle && rc.activeActivity == .catchingButterfly && !(model.mascotStyle == "sprite" && MascotActivityImages.hasAnimation(.catchingButterfly)) {
                MascotButterflyEffects(time: time)
            }

            if rc.isIdle && rc.activeActivity == .sippingTea {
                MascotTeaEffects(time: time)
                    .offset(x: m.walkX, y: m.bobY)
            }

            if rc.isIdle && rc.activeActivity == .thinking {
                MascotThinkingCloudEffect(time: time)
                    .offset(x: m.walkX, y: m.bobY)
            }

            // PNG writing clips already contain the pencil and marks on the page.
            if model.running && MascotSpecies.drawn(model.mascotStyle) == nil &&
                !(model.mascotStyle == "sprite" && MascotActivityImages.hasAnimation(.writing)) {
                Group {
                    VStack(alignment: .leading, spacing: 2.0) {
                        Capsule()
                            .fill(Color(red: 0.12, green: 0.52, blue: 0.92).opacity(0.85))
                            .frame(width: max(3.5, min(10.5, 6.5 + m.strokeX * 0.9)), height: 1.5)
                        Capsule()
                            .fill(Color(red: 0.12, green: 0.52, blue: 0.92).opacity(0.65))
                            .frame(width: max(2.5, min(9.0, 7.5 - m.strokeX * 0.7)), height: 1.5)
                    }
                    .rotationEffect(.degrees(-10))
                    .offset(x: 10 + m.walkX, y: -20 + m.bobY)

                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .black))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.82, blue: 0.25),
                                    Color(red: 1.0, green: 0.45, blue: 0.15)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .rotationEffect(.degrees(-35 + m.penAngle), anchor: .bottomLeading)
                        .offset(x: 10 + m.strokeX + m.walkX, y: -21 + m.strokeY + m.bobY)
                        .shadow(color: Color.orange.opacity(0.55), radius: 2, y: 1)


                }
            }
        }
    }

    private var dynamicArrowEdge: Edge {
        guard let win = model.mascotWindow,
              let screen = win.screen ?? NSScreen.main else {
            return .trailing
        }
        let winFrame = win.frame
        let screenFrame = screen.visibleFrame

        // Khoảng trống xung quanh Chip Chip so với mép hiển thị của màn hình
        let spaceLeft = winFrame.minX - screenFrame.minX
        let spaceRight = screenFrame.maxX - winFrame.maxX
        let spaceTop = screenFrame.maxY - winFrame.maxY
        let spaceBottom = winFrame.minY - screenFrame.minY

        let popoverWidth: CGFloat = 370
        let popoverHeight: CGFloat = 460

        // 1. Khi sát mép phải màn hình: Hiện bên TRÁI, mũi tên ở cạnh phải (.trailing) trỏ về Chip Chip
        if spaceRight < popoverWidth && spaceLeft >= popoverWidth {
            return .trailing
        }

        // 2. Khi sát mép trái màn hình: Hiện bên PHẢI, mũi tên ở cạnh trái (.leading) trỏ về Chip Chip
        if spaceLeft < popoverWidth && spaceRight >= popoverWidth {
            return .leading
        }

        // 3. Nếu cả 2 bên đều có đủ diện tích: Ưu tiên bên có nhiều không gian hơn
        if spaceLeft >= popoverWidth && spaceRight >= popoverWidth {
            return spaceLeft >= spaceRight ? .trailing : .leading
        }

        // 4. Nếu không gian 2 bên bị bó hẹp: Ưu tiên theo chiều dọc
        if spaceTop >= popoverHeight {
            return .bottom // Popover ở phía trên, mũi tên ở đáy trỏ xuống Chip Chip
        }
        if spaceBottom >= popoverHeight {
            return .top // Popover ở phía dưới, mũi tên ở đỉnh trỏ lên Chip Chip
        }

        return spaceLeft >= spaceRight ? .trailing : .leading
    }

    private var renderInterval: TimeInterval {
        let conserving = AppPerformancePolicy.isConserving(ecoMode: model.isEcoModeEnabled)
        if showQuickMenu ||
            (spinStartTime.map { Date().timeIntervalSince($0) < 0.72 } ?? false) {
            return conserving ? 1.0 / 12 : 1.0 / 24
        }
        if model.running || model.busy || model.isChipChipLearning || conversation.active {
            return conserving ? 1.0 / 4 : 1.0 / 8
        }
        return 0 // Brief idle animation, separated by quiet resting periods (0Hz in Eco/idle).
    }
    var body: some View {
        ZStack {
            if showQuickMenu {
                MascotFeatureWheel(model: model, isPresented: $model.isMascotQuickMenuPresented, geometry: wheelLayout)
                    .zIndex(1)
            }
            // Keep the same live mascot, pose, scenery and status when opening the orbit.
            companionBody
                .offset(y: showQuickMenu ? -45 : 0)
                .zIndex(2)
        }
        .frame(width: showQuickMenu ? wheelLayout.canvasSize : 190, height: showQuickMenu ? wheelLayout.canvasSize : 186)
        .coordinateSpace(name: "mascotCanvas")
        .onPreferenceChange(MascotHeadBoundsKey.self) { bounds in
            model.updateMascotHeadBounds(bounds)
            mascotBounds = bounds
        }
        .overlay(alignment: .topLeading) { contextPanelAnchor }
        .background(MascotOutsideClickMonitor(expanded: showQuickMenu, contains: { [wheelLayout] point, bounds in
            // AppKit's y grows upward; the layout's offsets grow downward from the centre.
            wheelLayout.contains(CGPoint(x: point.x - bounds.midX, y: bounds.midY - point.y))
        }) {
            showQuickMenu = false
        }.allowsHitTesting(false))
        .onDisappear {
            model.isMascotHovered = false
            MascotDragState.onDragStarted = nil
        }
        .onChange(of: model.isMascotQuickMenuPresented) { _, expanded in
            resizeLauncher(expanded: expanded)
            model.isMascotHovered = expanded || isHovered
            if expanded {
                model.mascotQuickSubtitle.suspendForMascotMenu()
            } else {
                model.mascotQuickSubtitle.resumeAfterMascotMenu()
            }
        }
    }

    /// An invisible box over the mascot as it was drawn when the right-click menu opened,
    /// so the popover's arrow points at the mascot rather than its effects canvas.
    private var contextPanelAnchor: some View {
        Color.clear
            .frame(width: max(contextAnchor.width, 1), height: max(contextAnchor.height, 1))
            .allowsHitTesting(false)
            .popover(isPresented: $showContextPanel, arrowEdge: contextEdge) {
                MascotContextPanel(model: model) { showContextPanel = false }
            }
            .padding(.leading, max(contextAnchor.minX, 0))
            .padding(.top, max(contextAnchor.minY, 0))
    }

    /// Opens the right-click menu beside the mascot, on the side with more room.
    private func openContextPanel() {
        let rect = mascotBounds.isEmpty ? CGRect(x: 47, y: 60, width: 96, height: 110) : mascotBounds
        // The lower half of the avatar's box: its top holds room for the head's bubbles and
        // the translation popup, so the middle of the whole box sits above the body.
        contextAnchor = CGRect(x: rect.minX + rect.width * 0.25, y: rect.minY + rect.height * 0.55,
                               width: rect.width * 0.5, height: rect.height * 0.35)
        if let window = model.mascotWindow, let screen = window.screen ?? NSScreen.main {
            contextEdge = window.frame.midX < screen.visibleFrame.midX ? .trailing : .leading
        }
        showContextPanel = true
    }

    private func resizeLauncher(expanded: Bool) {
        guard let window = model.mascotWindow else { return }
        let old = window.frame
        // A drag may already have collapsed the window; resizing twice would shift it.
        guard (old.width > 200) != expanded else { return }
        // The compact avatar sits near the bottom of its effects canvas; the open wheel is
        // centred on the mascot.
        let center = NSPoint(x: old.midX, y: expanded ? old.minY + 48 : old.midY)
        var frame: NSRect
        if expanded {
            // Near an edge the chips fan out into the screen, so the mascot stays put.
            let screen = window.screen ?? NSScreen.main
            let layout = MascotMenuGeometry.make(groups: MascotFeatureWheel.groups, center: center, screen: screen?.visibleFrame)
            wheelLayout = layout
            let size = layout.canvasSize
            frame = NSRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            if layout.needsClamp, let screen {
                let area = screen.visibleFrame.insetBy(dx: 8, dy: 8)
                frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
                frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
            }
            MascotDragState.frameBeforeWheel = (old, frame)
        } else {
            frame = NSRect(x: center.x - 95, y: center.y - 48, width: 190, height: 186)
            // Closing without moving returns the mascot exactly to where it was.
            if let saved = MascotDragState.frameBeforeWheel, saved.expanded == old { frame = saved.compact }
            MascotDragState.frameBeforeWheel = nil
        }
        // Resize once without forcing a synchronous display during the tap event.
        window.setFrame(frame, display: false)
    }

    private var companionBody: some View {
        ZStack(alignment: .bottom) {
            if showQuickMenu || reduceMotion || !renderingVisible ||
                (model.running && !isHovered) {
                mascotContent(rc: makeRenderContext(now: Date()), time: 0)
            } else {
                TimelineView(MascotAnimationSchedule(interval: renderInterval)) { context in
                    mascotContent(rc: makeRenderContext(now: context.date), time: context.date.timeIntervalSinceReferenceDate)
                }
            }

            // Share the same compact status badge for conversation and meeting capture.
            if conversation.active || model.running {
                HStack(spacing: 5) {
                    Circle()
                        .fill(TransToolsTheme.accent)
                        .frame(width: 6, height: 6)

                    Image(systemName: conversation.active ? (conversation.waiting ? "brain.head.profile" : "waveform") : "note.text")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(TransToolsTheme.accent)

                    Text(conversation.active ? (conversation.waiting ? "AI đang trả lời..." : "Trò chuyện AI") : "Đang ghi chú cuộc họp")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)

                    Button {
                        if conversation.active {
                            conversation.stop()
                        } else {
                            Task { await model.stop() }
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help(conversation.active ? "Tắt nhanh cuộc trò chuyện với \(MascotIdentity.name)" : "Dừng cuộc họp và lưu bản ghi")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.82))
                        .overlay(Capsule().strokeBorder(TransToolsTheme.accent.opacity(0.6), lineWidth: 1))
                )
                .shadow(color: Color.black.opacity(0.35), radius: 4, y: 2)
                .padding(.bottom, 92)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 186, height: 182, alignment: .bottom)
        .padding(.bottom, 4)
        .contentShape(MascotCompanionHitShape(expanded: showQuickMenu))
        .onChange(of: model.isMascotQuickMenuPresented) { _, presented in
            model.isMascotHovered = presented || isHovered
        }
        .onAppear {
            renderingVisible = model.mascotWindow?.occlusionState.contains(.visible) ?? true
            MascotDragState.onDragStarted = {
                guard model.isMascotQuickMenuPresented else { return }
                model.isMascotQuickMenuPresented = false
                // Shrink before performDrag records the cursor offset, otherwise the
                // mascot slides away from the cursor by the size difference.
                resizeLauncher(expanded: false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { notification in
            guard let window = notification.object as? NSWindow, window === model.mascotWindow else { return }
            renderingVisible = window.occlusionState.contains(.visible)
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
            renderingVisible = false
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidWakeNotification)) { _ in
            renderingVisible = model.mascotWindow?.occlusionState.contains(.visible) ?? true
        }
        .onTapGesture {
            guard !MascotDragState.isDragging,
                  Date().timeIntervalSince(MascotDragState.lastDragEndTime) > 0.4 else {
                return
            }
            lastActiveDate = Date()
            model.isMascotQuickMenuPresented.toggle()
        }
        .background(RightClickCatcher {
            model.isMascotQuickMenuPresented = false
            openContextPanel()
        })
        // Drop an image, PDF or text file on the mascot to read and translate it.
        .modifier(MascotDropModifier(isTargeted: $dropTargeted))
        .scaleEffect(dropTargeted ? 1.08 : 1, anchor: .bottom)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: dropTargeted)
        .help("\(MascotIdentity.name): \(conversation.active ? "Đang trò chuyện AI với bạn" : (model.running ? "Đang ghi chép cuộc họp" : "Sẵn sàng hỗ trợ bạn"))")
    }
}

private struct MascotHeadBoundsKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct MascotCompanionHitShape: Shape {
    var expanded: Bool
    func path(in rect: CGRect) -> Path {
        if !expanded { return Path(rect) }
        return Path(ellipseIn: CGRect(x: rect.midX - 52, y: rect.maxY - 100, width: 104, height: 100))
    }
}

struct MascotQuickActionsPopover: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject private var tts = TTSService.shared
    @ObservedObject private var conversation = ConversationController.shared
    @Binding var isPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var tipIndex = 0
    @State private var quickViText = ""
    @State private var quickEnResult = ""
    @State private var quickAlternatives: [TranslationAlternative] = []
    @State private var isTranslatingQuick = false
    @State private var quickCopied = false
    @State private var copiedReplyID: UUID? = nil
    @State private var copiedAltID: UUID? = nil

    private var mimoQuotes: [String] {
        [
            "\(MascotIdentity.name) sẵn sàng hỗ trợ bạn trong mọi cuộc họp!",
            "Mẹo: Bạn có thể kéo \(MascotIdentity.name) đến bất kỳ vị trí nào trên màn hình! 🎈",
            "Mẹo: Bật 'Phụ đề nổi' để vừa họp Teams vừa xem bản dịch song song! 🎧",
            "\(MascotIdentity.name) luôn dịch bằng AI thông minh (\(model.provider.shortName)) cực mượt! ⚡",
            "Có \(MascotIdentity.name) ở đây rồi, bạn cứ tự tin nghe họp nhé! 💪"
        ]
    }

    private var currentDialogue: String {
        if conversation.active {
            if conversation.waiting {
                return "\(MascotIdentity.name) đang suy nghĩ câu trả lời cho bạn nè... 💭"
            }
            if !conversation.draft.isEmpty {
                return "Đang nghe bạn nói: \"\(conversation.draft)\" 🎙️"
            }
            return "\(MascotIdentity.name) đang lắng nghe bạn nói... Bạn cứ thoải mái trò chuyện nha! 🎙️"
        }
        if model.running {
            return "\(MascotIdentity.name) đang chăm chú nghe & ghi chép bản dịch cuộc họp nè! 📝"
        }
        switch model.mascotIdleActivity {
        case .writing: return "\(MascotIdentity.name) đang ghi lại ý tưởng vào sổ 📓"
        case .thinking: return "Để \(MascotIdentity.name) suy nghĩ một chút nhé 💭"
        case .fishing:
            return "Ngồi buông cần câu cá thảnh thơi bên hồ nước trong xanh... Yên bình ghê! 🎣"
        case .sleeping:
            return "Khò khò... \(MascotIdentity.name) chợp mắt tí nha, khi nào bắt đầu họp cứ gọi tớ nhé! 💤"
        case .strolling:
            return "Đi dạo vài bước quanh màn hình cho thư giãn gân cốt nào! 🚶‍♂️"
        case .catchingButterfly:
            return "Oa, có chú bướm xinh dập dờn bay qua nè! Đẹp quá đi mất 🦋"
        case .pickingFlowers:
            return "Bông hoa này ngát hương thơm thật đó! Tặng bạn một ngày thật vui nha 🌸"
        case .listeningMusic:
            return "Giai điệu này chill quá! Đeo tai nghe nhún nhảy chuẩn bị họp nè 🎧"
        case .sippingTea:
            return "Nhâm nhi tách trà ấm thơm lừng cho tỉnh táo làm việc nhé bạn ơi! ☕️"
        case .auto:
            return mimoQuotes[tipIndex % mimoQuotes.count]
        }
    }

    private func translateAndCopyQuickText() {
        let trimmed = quickViText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isTranslatingQuick = true
        let domain = model.domainSpecialty
        let glossary = model.meetingGlossary

        Task {
            do {
                let res = try await AITranslator.quickTranslateDetailed(
                    trimmed,
                    from: .vietnamese,
                    to: .english,
                    domain: domain,
                    glossary: glossary
                )
                await MainActor.run {
                    self.quickEnResult = res.primary
                    self.quickAlternatives = res.alternatives
                    self.isTranslatingQuick = false
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(res.primary, forType: .string)
                    self.quickCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        self.quickCopied = false
                    }
                }
            } catch {
                await MainActor.run {
                    self.quickEnResult = "Lỗi dịch: \(error.localizedDescription)"
                    self.quickAlternatives = []
                    self.isTranslatingQuick = false
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Companion Header
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [TransToolsTheme.accent.opacity(0.18), TransToolsTheme.navy.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)

                    MiniAvatarView(size: 32, style: model.mascotStyle, isWorking: model.running || conversation.active)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("\(MascotIdentity.name)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Text("Seedly 3D")
                            .font(.system(size: 9.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.06))
                            .foregroundStyle(.glassSecondary)
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 4) {
                        Circle()
                            .fill(conversation.active || model.running ? TransToolsTheme.accent : TransToolsTheme.accent)
                            .frame(width: 6, height: 6)
                        Text(
                            conversation.active
                                ? (conversation.waiting ? "AI đang trả lời..." : "Đang trò chuyện • \(conversation.chatLanguage.displayName)")
                                : (model.running ? "Đang ghi chú cuộc họp" : "Sẵn sàng • Nghỉ ngơi")
                        )
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(conversation.active || model.running ? TransToolsTheme.accent : Color.glassSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

                Button {
                    isPresented = false
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .padding(6)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .foregroundStyle(.glassSecondary)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("Đóng (Esc)")
                .keyboardShortcut(.cancelAction)
            }

            // Mini Speech Bubble (Bong bóng lời thoại trò chuyện tươi sáng)
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    tipIndex += 1
                }
            } label: {
                HStack(alignment: .center, spacing: 7) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(
                            LinearGradient(colors: [TransToolsTheme.accent, Color.cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )

                    Text(currentDialogue)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(
                        colors: [
                            TransToolsTheme.accent.opacity(0.08),
                            Color.cyan.opacity(0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(TransToolsTheme.accent.opacity(0.18), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Bấm vào để đổi câu chuyện với \(MascotIdentity.name)")

            // Thẻ Trò chuyện AI đang hoạt động (cho phép tắt nhanh hoặc mở chat)
            if conversation.active {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(TransToolsTheme.accent)
                                .frame(width: 7, height: 7)
                            Text("ĐANG TRÒ CHUYỆN VỚI AI")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(TransToolsTheme.accent)
                        }
                        Spacer()
                        Text(conversation.chatLanguage.displayName)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(TransToolsTheme.accent.opacity(0.12))
                            .foregroundStyle(TransToolsTheme.accent)
                            .clipShape(Capsule())
                    }

                    if !conversation.draft.isEmpty {
                        Text("Đang nghe: \"\(conversation.draft)\"")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text(conversation.status)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.glassSecondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        Button {
                            conversation.stop()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "stop.fill")
                                Text("Dừng trò chuyện")
                            }
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.red)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            isPresented = false
                            PanelRouter.open(.tool(.conversation, expanded: true), from: .mascot)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.forward.app")
                                Text("Mở chat")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(9)
                .background(TransToolsTheme.accent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(TransToolsTheme.accent.opacity(0.25), lineWidth: 1)
                )
            }

            // Bộ chọn hoạt cảnh giải trí khi rảnh
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: model.mascotIdleActivity.icon)
                        .foregroundStyle(TransToolsTheme.accent)
                        .font(.system(size: 10))
                    Text("Hoạt cảnh:")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.glassSecondary)
                }

                Menu {
                    Picker("Hoạt cảnh khi rảnh", selection: $model.mascotIdleActivity) {
                        ForEach(MascotIdleActivity.allCases) { act in
                            HStack {
                                Image(systemName: act.icon)
                                Text(act.title)
                            }
                            .tag(act)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(model.mascotIdleActivity.shortTitle)
                            .font(.system(size: 10.5, weight: .bold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.secondary.opacity(0.12))
                    .foregroundStyle(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .menuStyle(.borderlessButton)

                Spacer()

            }
            .padding(.horizontal, 2)

            // Mini Quick Chat (Khung Dịch nhanh sáng sủa, nền trắng tinh tế)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(TransToolsTheme.accent)
                            .font(.system(size: 9.5))
                        Text("DỊCH NHANH VI → EN")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                    }

                    Spacer()

                    // Menu chọn nhanh chuyên ngành dịch thuật
                    Menu {
                        ForEach(DomainSpecialty.allCases) { d in
                            Button {
                                model.domainSpecialty = d
                            } label: {
                                HStack {
                                    Image(systemName: d.icon)
                                    Text(d.title)
                                    if model.domainSpecialty == d {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: model.domainSpecialty.icon)
                                .font(.system(size: 8.5))
                            Text(model.domainSpecialty.shortName)
                                .font(.system(size: 9, weight: .bold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7, weight: .bold))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(TransToolsTheme.accent.opacity(0.12))
                        .foregroundStyle(TransToolsTheme.accent)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Chọn chuyên ngành: \(model.domainSpecialty.title)")

                    if quickCopied {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Đã copy")
                        }
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(TransToolsTheme.accent)
                    }
                }

                // Gợi ý câu mẫu nhanh theo chuyên ngành đang chọn
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(model.domainSpecialty.quickPhrases.prefix(5), id: \.self) { phrase in
                            Button {
                                quickViText = phrase
                                translateAndCopyQuickText()
                            } label: {
                                Text(phrase)
                                    .font(.system(size: 9))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(Color(nsColor: .textBackgroundColor).opacity(0.9))
                                    .foregroundStyle(.primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(alignment: .bottom, spacing: 6) {
                    TextField("Gõ tiếng Việt, Enter để copy...", text: $quickViText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .lineLimit(2...5)
                        .frame(minHeight: 36, alignment: .topLeading)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                        .onSubmit {
                            translateAndCopyQuickText()
                        }
                        .onChange(of: quickViText) { _, newValue in
                            if newValue.hasSuffix("\n") && !isTranslatingQuick {
                                quickViText = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                translateAndCopyQuickText()
                            }
                        }

                    Button {
                        translateAndCopyQuickText()
                    } label: {
                        if isTranslatingQuick {
                            ProgressView()
                                .controlSize(.mini)
                                .frame(width: 26, height: 26)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(
                                    quickViText.trimmingCharacters(in: .whitespaces).isEmpty
                                        ? Color.secondary.opacity(0.35)
                                        : TransToolsTheme.accent
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(quickViText.trimmingCharacters(in: .whitespaces).isEmpty || isTranslatingQuick)
                    .padding(.bottom, 5)
                }

                if !quickEnResult.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Text(quickEnResult)
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: 4) {
                                let isSpeakingQuick = tts.isSpeaking && tts.currentlySpeakingText == quickEnResult
                                Button {
                                    if isSpeakingQuick {
                                        tts.stop()
                                    } else {
                                        tts.speak(text: quickEnResult, language: .english)
                                    }
                                } label: {
                                    Image(systemName: isSpeakingQuick ? "speaker.wave.3.fill" : "speaker.wave.2")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(isSpeakingQuick ? TransToolsTheme.accent : Color.glassSecondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(Color.secondary.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .help(isSpeakingQuick ? "Dừng đọc" : "Phát âm câu dịch tiếng Anh")

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(quickEnResult, forType: .string)
                                    quickCopied = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { quickCopied = false }
                                } label: {
                                    Label(quickCopied ? "Đã copy" : "Copy", systemImage: quickCopied ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(quickCopied ? TransToolsTheme.accent : Color.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(quickCopied ? TransToolsTheme.accent.opacity(0.2) : TransToolsTheme.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .help("Copy lại câu dịch này")
                            }
                        }

                        // Hiển thị gợi ý các phương án khác nếu có
                        if !quickAlternatives.isEmpty {
                            Divider().opacity(0.3)
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(quickAlternatives) { alt in
                                    HStack(spacing: 6) {
                                        Button {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(alt.text, forType: .string)
                                            copiedAltID = alt.id
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedAltID = nil }
                                        } label: {
                                            HStack(spacing: 6) {
                                                Text(alt.tone)
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1.5)
                                                    .background(Color.secondary.opacity(0.12))
                                                    .clipShape(Capsule())

                                                Text(alt.text)
                                                    .font(.system(size: 10))
                                                    .lineLimit(1)
                                                    .foregroundStyle(.glassSecondary)

                                                Spacer()

                                                Image(systemName: copiedAltID == alt.id ? "checkmark" : "doc.on.doc")
                                                    .font(.system(size: 9))
                                                    .foregroundStyle(copiedAltID == alt.id ? TransToolsTheme.accent : .glassSecondary)
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        let isSpeakingAlt = tts.isSpeaking && tts.currentlySpeakingText == alt.text
                                        Button {
                                            if isSpeakingAlt {
                                                tts.stop()
                                            } else {
                                                tts.speak(text: alt.text, language: .english)
                                            }
                                        } label: {
                                            Image(systemName: isSpeakingAlt ? "speaker.wave.3.fill" : "speaker.wave.2")
                                                .font(.system(size: 9))
                                                .foregroundStyle(isSpeakingAlt ? TransToolsTheme.accent : .glassSecondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Nghe phát âm")
                                    }
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(TransToolsTheme.accent.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.20), lineWidth: 0.8)
                    )
                }
            }
            .padding(9)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )

            // AI Smart Suggestions Preview (nếu có)
            if model.meetingSuggestionsEnabled && !model.suggestedReplies.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.purple)
                            .font(.system(size: 9.5))
                        Text("GỢI Ý PHẢN HỒI CUỘC HỌP")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.purple)
                    }

                    ForEach(model.suggestedReplies.prefix(2)) { reply in
                        MascotSuggestedReplyRow(reply: reply, copiedReplyID: $copiedReplyID, tts: tts)
                    }
                }
            }

            Divider()
                .opacity(0.5)

            // 1. Play / Stop Action
            Button {
                isPresented = false
                Task {
                    if model.running { await model.stop() }
                    else { await model.startFromMascot() }
                }
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(model.running ? Color.red : TransToolsTheme.accent)
                            .frame(width: 24, height: 24)

                        Image(systemName: model.running ? "stop.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    Text(model.running ? "Tạm dừng phiên dịch" : "Bắt đầu dịch cuộc họp")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(model.running ? Color.red : Color.primary)

                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    model.running
                        ? Color.red.opacity(0.09)
                        : Color(nsColor: .controlBackgroundColor).opacity(0.85)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(model.running ? Color.red.opacity(0.25) : TransToolsTheme.accent.opacity(0.22), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            // 2. Overlay Subtitles Toggle
            Button {
                isPresented = false
                model.toggleOverlay()
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(model.isOverlayVisible ? TransToolsTheme.accent : TransToolsTheme.accent)
                            .frame(width: 24, height: 24)

                        Image(systemName: model.isOverlayVisible ? "pip.exit" : "pip.enter")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    Text(model.isOverlayVisible ? "Tắt phụ đề nổi (HUD)" : "Bật phụ đề nổi (HUD)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)

                    Spacer()

                    if model.isOverlayVisible {
                        Text("Đang bật")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(TransToolsTheme.accent.opacity(0.15))
                            .foregroundStyle(TransToolsTheme.accent)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    model.isOverlayVisible
                        ? TransToolsTheme.accent.opacity(0.08)
                        : Color(nsColor: .controlBackgroundColor).opacity(0.85)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(model.isOverlayVisible ? TransToolsTheme.accent.opacity(0.25) : TransToolsTheme.accent.opacity(0.22), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            // 3. Open the Meeting panel
            Button {
                isPresented = false
                PanelRouter.open(.meeting)
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(TransToolsTheme.navy)
                            .frame(width: 24, height: 24)

                        Image(systemName: "macwindow")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    Text("Mở bảng Cuộc họp")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)

                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(TransToolsTheme.accent.opacity(0.22), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Menu {
                Menu("Dịch & chỉnh câu") {
                    Button("Dịch từ bôi đen · Option + D") {
                        isPresented = false
                        Task { await GlobalHotkeyManager.shared.triggerSelectionTranslation() }
                    }
                    Button("Chụp & Dịch màn hình · Option + S") {
                        isPresented = false
                        ScreenOCRService.shared.triggerScreenOCRTranslation()
                    }
                    Button("Dịch VI → EN · Option + E") {
                        isPresented = false
                        Task { await GlobalHotkeyManager.shared.triggerVietnameseToEnglish() }
                    }
                    Button("Sửa ngữ pháp · Option + F") {
                        isPresented = false
                        Task { await WritingAssistantCoordinator.shared.trigger(polish: true) }
                    }
                    Button("Kiểm tra bài viết · Option + G") {
                        isPresented = false
                        Task { await WritingAssistantCoordinator.shared.trigger() }
                    }
                }
                Button {
                    isPresented = false
                    model.selectedNotebookTab = 1
                    PanelRouter.open(.tool(.notebook, expanded: true), from: .mascot)
                } label: {
                    Label("Sổ từ vựng & Flashcards", systemImage: "character.book.closed.fill")
                }
                Divider()
                Button {
                    isPresented = false
                    model.snapMascotToConvenientPosition()
                } label: {
                    Label("Đưa \(MascotIdentity.name) về góc thuận tiện", systemImage: "arrow.down.forward.and.arrow.up.backward")
                }
            } label: {
                Label("Tiện ích \(MascotIdentity.name)", systemImage: "square.grid.2x2")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .menuStyle(.borderlessButton)

            Divider()
                .opacity(0.5)

            // 5. Hide Mascot
            HStack {
                Button {
                    isPresented = false
                    model.hideFloatingMascot()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "eye.slash")
                        Text("Tạm biệt \(MascotIdentity.name)")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.glassSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Trans Tools")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.glassTertiary)
            }
            .padding(.horizontal, 4)
            .padding(.top, 1)
        }
        .padding(14)
        .frame(width: 368)
        .background(
            ConversationScenery(topic: .everyday)
                .overlay(TransToolsTheme.mint.opacity(0.28))
                .overlay(Color(nsColor: .windowBackgroundColor).opacity(0.35))
                .allowsHitTesting(false)
        )
        .enableAppleTranslationSession(source: .vietnamese, target: .english)
    }
}

// MARK: - Mascot Suggested Reply Row

struct MascotSuggestedReplyRow: View {
    let reply: ReplySuggestion
    @Binding var copiedReplyID: UUID?
    @ObservedObject var tts: TTSService

    var body: some View {
        HStack(spacing: 4) {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(reply.english, forType: .string)
                copiedReplyID = reply.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedReplyID = nil }
            } label: {
                HStack(alignment: .top, spacing: 6) {
                    Text(reply.tone)
                        .font(.system(size: 8.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(TransToolsTheme.navy.opacity(0.15))
                        .foregroundStyle(.purple)
                        .clipShape(Capsule())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(reply.english)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(reply.vietnamese)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.glassSecondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: copiedReplyID == reply.id ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundStyle(copiedReplyID == reply.id ? Color.green : .glassSecondary)
                }
            }
            .buttonStyle(.plain)

            let isSpeakingRep = tts.isSpeaking && tts.currentlySpeakingText == reply.english
            Button {
                if isSpeakingRep {
                    tts.stop()
                } else {
                    tts.speak(text: reply.english, language: .english)
                }
            } label: {
                Image(systemName: isSpeakingRep ? "speaker.wave.3.fill" : "speaker.wave.2")
                    .font(.system(size: 9.5))
                    .foregroundStyle(isSpeakingRep ? TransToolsTheme.navy : .glassSecondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
            .help("Phát âm câu trả lời này")
        }
        .padding(6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
        )
    }
}

// MARK: - Meeting panel menus (source, languages, display, headphone reading)

struct AudioSourceSelectorMenu: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        Menu {
            Picker("Nguồn âm thanh", selection: $model.source) {
                Label("Âm thanh hệ thống", systemImage: "speaker.wave.3").tag("system")
                Label("Micro (thử giọng nói)", systemImage: "mic").tag(MeetingStreamConfig.microphoneSource)
                if !model.applications.isEmpty {
                    Divider()
                    ForEach(model.applications, id: \.bundleIdentifier) { app in
                        Text(app.applicationName).tag(app.bundleIdentifier)
                    }
                }
            }
            .pickerStyle(.inline)

            Divider()
            Toggle("Dịch cả giọng tôi qua micro (\(model.targetLanguage.displayName) → \(model.sourceLanguage.displayName))",
                   isOn: $model.meStreamEnabled)
                .disabled(model.source == MeetingStreamConfig.microphoneSource)
            Divider()
            Button("Tải lại danh sách ứng dụng") {
                Task { await model.refresh(userInitiated: true) }
            }
        } label: {
            PanelChipLabel(title: sourceTitle, symbol: sourceIcon)
        }
        .disabled(model.running || model.busy)
        .help("Nguồn âm thanh cần nhận diện và dịch")
    }

    private var sourceTitle: String {
        let base = baseSourceTitle
        guard model.meStreamEnabled, model.source != MeetingStreamConfig.microphoneSource, !model.source.isEmpty else { return base }
        return base + " + Tôi"
    }

    private var baseSourceTitle: String {
        switch model.source {
        case "system": return "Âm thanh hệ thống"
        case MeetingStreamConfig.microphoneSource: return "Micro"
        case "": return "Chọn nguồn"
        default:
            return model.applications.first(where: { $0.bundleIdentifier == model.source })?.applicationName ?? model.source
        }
    }

    private var sourceIcon: String {
        switch model.source {
        case "system": return "speaker.wave.3"
        case MeetingStreamConfig.microphoneSource: return "mic"
        case "": return "waveform.badge.plus"
        default: return "app"
        }
    }
}

/// Icon and title of a meeting panel dropdown. Every layer of the symbol takes the text colour:
/// otherwise the extra layers of multi-layer symbols (speaker waves, the bubble) pick up the
/// panel's faint secondary styles.
struct PanelChipLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.primary, Color.primary, Color.primary)
            Text(title)
        }
    }
}

// MARK: - Language pair

struct LanguagePairSelectorMenu: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        Menu {
            Button("Đổi chiều") {
                model.swapLanguages()
                restartIfRunning()
            }
            .disabled(model.subtitleMode == .originalOnly)
            Divider()
            Picker("Ngôn ngữ nói", selection: Binding(
                get: { model.sourceLanguage },
                set: { lang in
                    guard model.sourceLanguage != lang else { return }
                    model.sourceLanguage = lang
                    restartIfRunning()
                })) {
                ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.displayName)").tag($0) }
            }
            if model.subtitleMode != .originalOnly {
                Picker("Dịch sang", selection: $model.targetLanguage) {
                    ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.displayName)").tag($0) }
                }
            }
            Divider()
            Section("Cặp thông dụng") {
                presetButton("Tiếng Anh → Tiếng Việt", .english, .vietnamese)
                presetButton("Tiếng Anh (Ấn Độ) → Tiếng Việt", .englishIndia, .vietnamese)
                presetButton("Tiếng Việt → Tiếng Anh", .vietnamese, .english)
                presetButton("Tiếng Trung → Tiếng Việt", .chinese, .vietnamese)
                presetButton("Tiếng Nhật → Tiếng Việt", .japanese, .vietnamese)
                presetButton("Tiếng Hàn → Tiếng Việt", .korean, .vietnamese)
                presetButton("Tiếng Ý → Tiếng Việt", .italian, .vietnamese)
            }
        } label: {
            PanelChipLabel(title: title, symbol: "globe")
        }
        .help("Ngôn ngữ nói và ngôn ngữ dịch")
        .accessibilityLabel("Ngôn ngữ: \(title)")
    }

    private var title: String {
        model.subtitleMode == .originalOnly
            ? model.sourceLanguage.shortName
            : "\(model.sourceLanguage.shortName) → \(model.targetLanguage.shortName)"
    }

    private func restartIfRunning() {
        if model.running { Task { await model.restartSpeechRecognition() } }
    }

    private func presetButton(_ title: String, _ source: AppLanguage, _ target: AppLanguage) -> some View {
        Button(title) {
            model.setLanguagePair(source: source, target: target)
            restartIfRunning()
        }
    }
}

// MARK: - Subtitle display mode

struct SubtitleModeSelectorMenu: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        Menu {
            Picker("Hiển thị", selection: $model.subtitleMode) {
                ForEach(SubtitleDisplayMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.icon).tag(mode)
                }
            }
            .pickerStyle(.inline)
        } label: {
            PanelChipLabel(title: model.subtitleMode.shortTitle, symbol: model.subtitleMode.icon)
        }
        .help("Song ngữ, chỉ lời gốc hoặc chỉ bản dịch")
    }
}

// MARK: - Earphone Text-to-Speech (TTS) Control Menu

struct EarphoneTTSControlMenu: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject var tts = TTSService.shared
    @State private var showPanel = false
    @State private var showVoiceSettings = false

    var body: some View {
        // A button that opens the panel, drawn like the dropdowns beside it.
        Button { showPanel.toggle() } label: {
            Label {
                Text(tts.isAutoTTSEnabled ? "Đọc vào tai nghe: bật" : "Đọc vào tai nghe")
            } icon: {
                Image(systemName: tts.isAutoTTSEnabled ? "headphones.circle.fill" : "headphones")
                    .foregroundStyle(tts.isAutoTTSEnabled ? AnyShapeStyle(TransToolsTheme.accent) : AnyShapeStyle(.primary))
            }
            .labelStyle(.titleAndIcon)
        }
        .buttonStyle(TransToolsDropdownButtonStyle(size: .compact))
        .fixedSize()
        .popover(isPresented: $showPanel, arrowEdge: .bottom) {
            EarphoneTTSPanel(model: model) {
                showPanel = false
                showVoiceSettings = true
            }
        }
        .sheet(isPresented: $showVoiceSettings) {
            VStack(alignment: .leading, spacing: 18) {
                HStack { Text("Giọng đọc & Phát âm").font(.title2.bold()); Spacer(); Button("Xong") { showVoiceSettings = false }.buttonStyle(TransToolsActionButtonStyle()) }
                ScrollView { SpeechSettingsView(language: tts.autoTarget == .translation ? model.targetLanguage : model.sourceLanguage) }
            }.padding(24).transToolsSheetSize(width: 640, height: 620)
        }
        .help("Tự động đọc bản dịch vào tai nghe, chọn giọng và tốc độ")
        .accessibilityLabel(tts.isAutoTTSEnabled ? "Đọc vào tai nghe: bật" : "Đọc vào tai nghe: tắt")
    }
}

/// The headphone reading controls: a real on/off switch, then what to read, the voice, the
/// tone and the speed, laid out as grouped rows like the Settings window.
struct EarphoneTTSPanel: View {
    @ObservedObject var model: MeetingModel
    var openVoiceSettings: () -> Void
    @ObservedObject private var tts = TTSService.shared
    @ObservedObject private var localModels = LocalTTSModelManager.shared
    @ObservedObject private var externalModels = ExternalTTSModelManager.shared

    /// The trailing column of the voice rows. Fixed, so a long voice name truncates
    /// instead of pushing over the row title.
    static let pickerWidth: CGFloat = 210

    static let rates: [(Float, String, String)] = [
        (0.40, "Rất chậm", "Rất chậm · Luyện nghe (0.40x)"),
        (0.44, "Chậm rãi", "Chậm rãi · Rõ từng chữ (0.44x)"),
        (0.46, "Tự nhiên", "Tự nhiên · Khuyên dùng (0.46x)"),
        (0.52, "Nhanh", "Nhanh · Tốc độ họp (0.52x)"),
        (0.58, "Rất nhanh", "Rất nhanh (0.58x)"),
    ]

    private var activeEngine: LanguageVoiceEngine {
        let _ = externalModels.revision
        return ModelManager.shared.routedEngine(for: activeLocale, localDefault: localModels.isNaturalVoiceEnabled, edgeDefault: tts.useEdgeNaturalVoice)
    }
    private var activeLanguage: AppLanguage {
        tts.autoTarget == .translation ? model.targetLanguage : model.sourceLanguage
    }
    private var activeLocale: String { activeLanguage.speechLocale }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsGroup {
                SettingsToggleRow("Đọc vào tai nghe",
                                  subtitle: "Tự động đọc câu mới trong lúc họp.",
                                  icon: "headphones", iconColor: .blue,
                                  isOn: $tts.isAutoTTSEnabled)
                SettingsDivider()
                SettingsRow("Nội dung đọc") {
                    Picker("Nội dung đọc", selection: $tts.autoTarget) {
                        ForEach(TTSService.AutoSpeakTarget.allCases) { target in
                            Text(target.shortTitle).tag(target)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }
            }

            SettingsGroup("Giọng đọc " + activeLanguage.displayName.prefix(1).lowercased() + activeLanguage.displayName.dropFirst()) {
                SettingsRow("Giọng") { voicePicker }
                if activeEngine == .system || activeEngine == .local {
                    SettingsDivider()
                    SettingsRow("Phong cách") {
                        FittedPicker(title: "Phong cách giọng đọc", selection: $tts.voiceTone,
                                     current: Self.shortLabel(tts.voiceTone.title)) {
                            ForEach(VoiceTone.allCases) { tone in Text(tone.title).tag(tone) }
                        }
                    }
                }
                SettingsDivider()
                SettingsRow("Tốc độ") {
                    FittedPicker(title: "Tốc độ giọng đọc", selection: $tts.speechRate, current: rateTitle) {
                        ForEach(Self.rates, id: \.0) { rate in Text(rate.2).tag(rate.0) }
                    }
                }
            }

            HStack(spacing: 8) {
                if tts.isSpeaking {
                    Button(role: .destructive) { tts.stop() } label: {
                        Label("Dừng đọc", systemImage: "stop.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                } else {
                    Button { tts.preview(language: activeLanguage) } label: {
                        Label("Nghe thử", systemImage: "play.fill")
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                }
                Spacer(minLength: 8)
                Button("Cấu hình theo ngôn ngữ…", action: openVoiceSettings)
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
            }
        }
        .padding(14)
        .frame(width: 380)
    }

    /// "Tự nhiên & Chuẩn mực (Khuyên dùng)" → "Tự nhiên & Chuẩn mực": the closed picker only
    /// needs the name; the open menu keeps the full title.
    static func shortLabel(_ title: String) -> String {
        title.components(separatedBy: " (").first ?? title
    }

    private var rateTitle: String {
        Self.rates.first { abs($0.0 - tts.speechRate) < 0.001 }?.1 ?? String(format: "Tùy chỉnh · %.2fx", tts.speechRate)
    }

    @ViewBuilder private var voicePicker: some View {
        if let speechModel = activeEngine.externalModel {
            let key = "TTS_" + speechModel.rawValue + "_Voice_" + LanguageVoicePreferences.code(activeLocale)
            let voices = speechModel.voices(for: activeLocale)
            let current = speechModel.selectedVoice(for: activeLocale)
            FittedPicker(title: speechModel.title,
                         selection: Binding(get: { current }, set: { id in
                             UserDefaults.standard.set(id, forKey: key)
                             externalModels.refresh()
                         }),
                         current: voices.first { $0.id == current }?.displayTitle ?? speechModel.title) {
                ForEach(voices) { voice in Text(voice.displayTitle).tag(voice.id) }
            }
        } else {
            let voices = tts.availableVoices(for: activeLocale)
            let automatic = activeEngine.isLocal ? "Tự động · Giọng dự phòng" : "Tự động chọn giọng"
            FittedPicker(title: "Giọng đọc", selection: $tts.selectedVoiceID,
                         current: voices.first { $0.id == tts.selectedVoiceID }?.displayName ?? automatic) {
                Text(automatic).tag(String?.none)
                ForEach(voices) { voice in Text(voice.displayName).tag(Optional(voice.id)) }
            }
        }
    }
}

/// A compact dropdown for the panel's trailing column: hugs a short label, and when the label
/// is wider than the column it fills the column and truncates with "…", so it never runs over
/// the row title.
private struct FittedPicker<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    let current: String
    @ViewBuilder let options: () -> Options

    var body: some View {
        ViewThatFits(in: .horizontal) {
            TransToolsPickerMenu(title: title, selection: $selection, current: current, size: .compact, options: options)
            TransToolsPickerMenu(title: title, selection: $selection, current: current, size: .compact, fill: true, options: options)
        }
        .frame(width: EarphoneTTSPanel.pickerWidth, alignment: .trailing)
    }
}

// MARK: - Meeting panel parts

/// A warning above the stream row, with the action that fixes it.
struct MeetingWarningBar: View {
    @ObservedObject var model: MeetingModel

    var body: some View {
        HStack(spacing: TransToolsSpacing.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(TransToolsStatusColor.warning.color)
            Text(model.warning)
                .font(TransToolsTypography.footnote.font)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: TransToolsSpacing.s)
            actions
        }
        .controlSize(.small)
        .padding(.horizontal, TransToolsSpacing.l)
        .padding(.vertical, TransToolsSpacing.s)
        .background(TransToolsStatusColor.warning.color.opacity(TransToolsStatusColor.tintOpacity))
    }

    @ViewBuilder
    private var actions: some View {
        let text = model.warning
        if text.localizedCaseInsensitiveContains("Dictation") || text.localizedCaseInsensitiveContains("Siri") {
            Button("Mở Cài đặt bàn phím") { model.promptPermissionSettings(for: .dictation) }
        } else if text.localizedCaseInsensitiveContains("Microphone") {
            Button("Cấp quyền micro") { model.promptPermissionSettings(for: .microphone) }
        } else if text.localizedCaseInsensitiveContains("Speech Recognition") {
            Button("Cấp quyền nhận diện giọng nói") { model.promptPermissionSettings(for: .speechRecognition) }
        } else if text.localizedCaseInsensitiveContains("màn hình") || text.localizedCaseInsensitiveContains("Screen")
                    || text.localizedCaseInsensitiveContains("TCC") {
            Button("Cấp quyền ghi màn hình") { model.promptPermissionSettings(for: .screenCapture) }
            Button("Khởi động lại app") { model.restartApp() }
                .help("macOS cần khởi động lại app sau khi bật quyền ghi màn hình và âm thanh hệ thống")
        }
    }
}

// MARK: - Caption row

struct CaptionCardView: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.caption == rhs.caption && lhs.isLive == rhs.isLive &&
        lhs.mode == rhs.mode && lhs.sourceLanguage == rhs.sourceLanguage &&
        lhs.targetLanguage == rhs.targetLanguage &&
        lhs.translationEngineLabel == rhs.translationEngineLabel && lhs.roleLabel == rhs.roleLabel
    }
    let caption: Caption
    /// "Đối tác" / "Tôi" in a two-stream meeting (FR-009a).
    var roleLabel: String? = nil
    var isLive: Bool = false
    var mode: SubtitleDisplayMode = .bilingual
    var sourceLanguage: AppLanguage = .english
    var targetLanguage: AppLanguage = .vietnamese
    var translationEngineLabel: String = ""
    @ObservedObject private var tts = TTSService.shared
    @State private var hovering = false

    private var showsOriginal: Bool { mode != .translationOnly && !caption.original.isEmpty }
    private var showsTranslation: Bool { mode != .originalOnly }
    private var isSpeaking: Bool {
        tts.isSpeaking && (tts.currentlySpeakingCaptionID == caption.id
            || tts.currentlySpeakingText == caption.original || tts.currentlySpeakingText == caption.vietnamese)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TransToolsSpacing.m) {
            gutter.frame(width: 64, alignment: .leading)

            VStack(alignment: .leading, spacing: TransToolsSpacing.xs) {
                if showsOriginal {
                    Text(caption.original)
                        .font(TransToolsTypography.body.font)
                        .foregroundStyle(mode == .originalOnly ? Color.primary : Color.glassSecondary)
                        .textSelection(.enabled)
                        .accessibilityLabel("Lời gốc: \(caption.original)")
                        .accessibilitySortPriority(2)
                }
                if showsTranslation {
                    if caption.vietnamese.isEmpty {
                        Text("Đang dịch…")
                            .font(TransToolsTypography.body.font)
                            .foregroundStyle(.glassTertiary)
                    } else {
                        Text(caption.vietnamese)
                            .font(TransToolsTypography.body.font.weight(.medium))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .accessibilityLabel("Bản dịch: \(caption.vietnamese)")
                            .accessibilitySortPriority(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            actionsMenu
                .opacity(hovering || isSpeaking ? 1 : 0.35)
        }
        .padding(.horizontal, TransToolsSpacing.l)
        .padding(.vertical, TransToolsSpacing.s + 2)
        .background(isLive ? TransToolsStatusColor.listening.color.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu { actions }
        // VoiceOver reads speaker, original, translation, then the actions (contracts/meeting-ui.md §5).
        .accessibilityElement(children: .contain)
    }

    private var gutter: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Self.elapsed(caption.start))
                .font(TransToolsTypography.caption.font.monospacedDigit())
                .foregroundStyle(.glassSecondary)
            if let roleLabel {
                Text(roleLabel)
                    .font(TransToolsTypography.caption.font.weight(.semibold))
                    .foregroundStyle((caption.streamRole ?? .partner).statusColor.color)
                    .accessibilityLabel("Người nói: \(roleLabel)")
                    .accessibilitySortPriority(3)
            }
            if isLive {
                Label("Đang nói", systemImage: "circle.fill")
                    .labelStyle(.titleAndIcon)
                    .font(TransToolsTypography.caption.font)
                    .imageScale(.small)
                    .foregroundStyle(TransToolsStatusColor.listening.color)
            }
            if isSpeaking {
                Image(systemName: "headphones")
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(.glassSecondary)
                    .accessibilityLabel("Đang đọc vào tai nghe")
            }
            if caption.echoSuspected {
                Text("Nghi tiếng vọng")
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(TransToolsStatusColor.warning.color)
                    .help("Micro có thể đã thu lại tiếng loa; câu này không hiện trong phụ đề trực tiếp")
            }
        }
    }

    private var actionsMenu: some View {
        Menu { actions } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Đọc hoặc sao chép câu này")
        .accessibilityLabel("Thao tác với câu")
    }

    @ViewBuilder
    private var actions: some View {
        if showsOriginal {
            Button("Đọc lời gốc") { speak(caption.original, sourceLanguage) }
            Button("Sao chép lời gốc") { copy(caption.original) }
        }
        if showsTranslation && !caption.vietnamese.isEmpty {
            Button("Đọc bản dịch") { speak(caption.vietnamese, targetLanguage) }
            Button("Sao chép bản dịch") { copy(caption.vietnamese) }
        }
        if mode == .bilingual && !caption.original.isEmpty && !caption.vietnamese.isEmpty {
            // FR-020
            Button("Sao chép cả hai") { copy(caption.original + "\n" + caption.vietnamese) }
        }
        if tts.isSpeaking {
            Divider()
            Button("Dừng đọc") { tts.stop() }
        }
    }

    private func speak(_ text: String, _ language: AppLanguage) {
        if tts.isSpeaking && tts.currentlySpeakingText == text { tts.stop() }
        else { tts.speak(id: caption.id, text: text, language: language) }
    }

    /// "0:12" or "1:02:05": short elapsed time for the row (exports keep the SRT format).
    static func elapsed(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Tab 2: Quick Translate (Đa chuyên ngành & Gợi ý thông minh)

struct QuickTranslateView: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject private var quickDraft: SubtitleQuickStore
    private var input: String {
        get { quickDraft.text }
        nonmutating set { quickDraft.text = newValue }
    }
    init(model: MeetingModel) { self.model = model; self.quickDraft = model.miniTools.state.translation }
    @FocusState private var sourceEditorFocused: Bool
    @AppStorage("QuickTranslateTextSize") private var editorTextSize: Double = 15
    @State private var showContext = false
    @State private var adoptedMiniResultID: UUID?
    @State private var output = ""
    @State private var translationResult = QuickTranslationResult()
    @State private var translating = false
    @State private var error = ""
    @State private var copied = false
    @State private var copiedAltID: UUID? = nil
    @State private var polishing = false
    @State private var lastActionWasPolish = false
    @State private var polishedLanguage: AppLanguage = .english
    @State private var translateTask: Task<Void, Never>?
    @State private var alternativesTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 14) {
            TransToolsFlowLayout(spacing: 8) {
                TransToolsStudioBadge(title: model.domainSpecialty.title,
                    icon: model.domainSpecialty.icon, tint: TransToolsTheme.accent, size: .regular)
                translationActions
                Button { showContext.toggle() } label: {
                    Label(showContext ? "Thu gọn" : "Ngữ cảnh & Mẫu câu", systemImage: "slider.horizontal.3")
                }.buttonStyle(TransToolsActionButtonStyle(prominent: showContext))
            }
            .padding(14)
            .transToolsLuxuryCard(emphasized: true, cornerRadius: 16)

            if showContext {
                specialtyBar
                suggestionBar
            }
            HStack(spacing: 16) {
                languageActionBar
                Spacer()
            }
            translationStudio

            if model.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.provider != .free && model.provider != .apple {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.blue)
                    Text("Đang dùng bộ dịch nhanh Google Free (miễn phí). Nhập \(model.provider.displayName) API Key trong Cài đặt nếu bạn muốn nhận đầy đủ gợi ý và phong cách dịch AI chuẩn.")
                        .font(.system(size: 12))
                        .foregroundStyle(.glassSecondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(TransToolsTheme.accent.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(TransToolsLayout.page)
        .enableAppleTranslationSession(source: model.sourceLanguage, target: model.targetLanguage)
        .onAppear { adoptMiniTranslation() }
        .onChange(of: quickDraft.latest?.id) { _, _ in adoptMiniTranslation() }
        // Opened expanded from the tool panel: take over the compact panel's last result.
        .onAppear { adoptMiniTranslation() }
    }

    private func adoptMiniTranslation() {
        guard let entry = quickDraft.latest, entry.mode == .translate,
              entry.id != adoptedMiniResultID, entry.language == model.targetLanguage,
              entry.input == input.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        adoptedMiniResultID = entry.id
        output = entry.output
        translationResult = QuickTranslationResult(primary: entry.output)
        lastActionWasPolish = false
        error = ""
    }


    private var specialtyBar: some View {
            // 1. Chuyên ngành dịch thuật Selector Bar (Dropdown Menu đồng bộ với Cài đặt)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "character.book.closed.fill")
                            .foregroundStyle(TransToolsTheme.accent)
                            .font(.system(size: 13))
                        Text("Chuyên ngành dịch thuật:")
                            .font(.system(size: 13, weight: .bold))
                    }
                    Text("AI tự động tối ưu hóa ngữ cảnh và thuật ngữ theo từng lĩnh vực")
                        .font(.system(size: 11))
                        .foregroundStyle(.glassSecondary)
                }

                Spacer()

                Menu {
                    ForEach(DomainSpecialty.allCases) { d in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                model.domainSpecialty = d
                            }
                        } label: {
                            if model.domainSpecialty == d {
                                Label(d.title + " (Đang chọn)", systemImage: "checkmark")
                            } else {
                                Label(d.title, systemImage: d.icon)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: model.domainSpecialty.icon)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(TransToolsTheme.accent)
                            .frame(width: 18)

                        Text(model.domainSpecialty.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)

                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.glassSecondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )

    }

    private var suggestionBar: some View {
            // 2. Gợi ý mẫu câu nhanh theo chuyên ngành (Interactive Suggestion Chips)
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                        .foregroundStyle(.purple)
                    Text("Gợi ý mẫu:")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.purple)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.domainSpecialty.quickPhrases, id: \.self) { phrase in
                            Button {
                                input = phrase
                                translateNow()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(TransToolsTheme.accent)
                                    Text(phrase)
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("Bấm để chèn và dịch ngay câu này")
                        }
                    }
                }
            }
            .padding(.horizontal, 4)

    }

    private var languageActionBar: some View {
            // 3. Language Selector Bar (Nút chuyển đổi ngôn ngữ nằm ở phía trên ngang hàng ngôn ngữ) & Action Buttons
            HStack(spacing: 8) {
                TransToolsMenuPicker(title: "Ngôn ngữ gốc", selection: $model.sourceLanguage,
                                     options: AppLanguage.allCases, label: { "\($0.flag) \($0.displayName)" })

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        model.swapLanguages()
                        let oldOutput = output
                        if !oldOutput.isEmpty {
                            output = input
                            input = oldOutput
                            translationResult = QuickTranslationResult(primary: output)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(TransToolsTheme.accent)
                }
                .buttonStyle(TransToolsActionButtonStyle())
                .help("Đổi chiều ngôn ngữ & hoán đổi nội dung (⇄)")

                TransToolsMenuPicker(title: "Ngôn ngữ đích", selection: $model.targetLanguage,
                                     options: AppLanguage.allCases, label: { "\($0.flag) \($0.displayName)" })

                Spacer()

            }

    }

    private var translationActions: some View {
        HStack(spacing: 10) {
                // Nút Sửa lỗi & Làm mượt theo ngôn ngữ chọn (Fix & Polish)
                TransToolsSplitButton(title: "Sửa ngữ pháp (\(model.sourceLanguage.shortName))", icon: "sparkles", busy: polishing) {
                    polishLanguageNow(lang: model.sourceLanguage)
                } menu: {
                    Button {
                        polishLanguageNow(lang: model.sourceLanguage)
                    } label: {
                        Label("Sửa ngữ pháp theo \(model.sourceLanguage.displayName) (Nguồn)", systemImage: "checkmark")
                    }
                    Button {
                        polishLanguageNow(lang: model.targetLanguage)
                    } label: {
                        Text("Sửa ngữ pháp theo \(model.targetLanguage.displayName) (Đích)")
                    }
                    Divider()
                    ForEach(AppLanguage.allCases.filter { $0 != model.sourceLanguage && $0 != model.targetLanguage }) { lang in
                        Button {
                            polishLanguageNow(lang: lang)
                        } label: {
                            Text("\(lang.flag) \(lang.displayName)")
                        }
                    }
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || polishing || translating)
                .help("Sửa ngữ pháp và chính tả theo \(model.sourceLanguage.displayName) (hoặc chọn ngôn ngữ khác)")

                // Nút Dịch ngay
                Button {
                    translateNow()
                } label: {
                    HStack(spacing: 6) {
                        if translating {
                            ProgressView()
                                .controlSize(.small)
                                .colorInvert()
                        } else {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                        }
                        Text("Dịch ngay")
                            .font(.system(size: 12, weight: .bold))
                    }
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translating || polishing)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Dịch sang \(model.targetLanguage.displayName) (⌘ + Enter)")
        }
    }

    private var translationStudio: some View {
            // 4. Two-Pane Translation & Polish Studio (Trái: Nhập liệu, Phải: Kết quả)
            HStack(spacing: 14) {
                sourcePanel
                resultPanel
            }

    }

    private var sourcePanel: some View {
                // Left Panel: Source Input
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("Văn bản gốc · \(model.sourceLanguage.shortName.uppercased())", systemImage: "square.and.pencil")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.glassSecondary)

                        Spacer()

                        if !input.isEmpty {
                            Button {
                                input = ""
                                output = ""
                                translationResult = QuickTranslationResult()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.glassSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Xóa văn bản")
                        }
                    }

                    ZStack(alignment: .topLeading) {
                        if input.isEmpty {
                            Text("Nhập hoặc dán văn bản…")
                                .font(.system(size: editorTextSize))
                                .foregroundStyle(.secondary.opacity(0.65))
                                .padding(.horizontal, 20)
                                .padding(.vertical, 18)
                        }

                        TextEditor(text: $quickDraft.text)
                            .font(.system(size: editorTextSize))
                            .scrollContentBackground(.hidden)
                            .padding(16)
                            .lineSpacing(6)
                            .focused($sourceEditorFocused)
                            .accessibilityLabel("Văn bản cần dịch")
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(sourceEditorFocused ? 0.65 : 0.22), lineWidth: sourceEditorFocused ? 1.5 : 1)
                    )

                    // Footer of Left Panel
                    HStack {
                        Text("\(input.count) ký tự")
                            .font(.system(size: 11))
                            .foregroundStyle(.glassTertiary)

                        Spacer()

                        HStack(spacing: 8) {
                            Button { editorTextSize = max(12, editorTextSize - 1) } label: {
                                Image(systemName: "textformat.size.smaller")
                            }
                            .help("Giảm cỡ chữ")
                            Text("\(Int(editorTextSize))")
                                .monospacedDigit()
                            Button { editorTextSize = min(22, editorTextSize + 1) } label: {
                                Image(systemName: "textformat.size.larger")
                            }
                            .help("Tăng cỡ chữ")
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(TransToolsTheme.accent)
                        .buttonStyle(.plain)
                    }
                }

    }

    private var resultPanel: some View {
                // Right Panel: Output & Polish Result
                VStack(alignment: .leading, spacing: 10) {
                    resultHeader
                    resultContent
                    resultFooter
                }
    }


    private var resultHeader: some View {
                    HStack {
                        if lastActionWasPolish {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(.purple)
                                Text("ĐÃ SỬA NGỮ PHÁP (\(polishedLanguage.shortName.uppercased()))")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.purple)
                            }
                        } else {
                            Text("Bản dịch · \(model.targetLanguage.shortName.uppercased())")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.glassSecondary)
                        }

                        Spacer()

                        if !output.isEmpty {
                            HStack(spacing: 8) {
                                if lastActionWasPolish {
                                    Button {
                                        input = output
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "arrow.turn.down.left")
                                            Text("Dùng bản này")
                                        }
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.purple)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(TransToolsTheme.navy.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Gán nội dung đã sửa lỗi vào ô nhập liệu bên trái")
                                }

                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(output, forType: .string)
                                    copied = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                        Text(copied ? "Đã sao chép!" : "Sao chép")
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(copied ? Color.green : TransToolsTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(copied ? Color.green.opacity(0.12) : TransToolsTheme.accent.opacity(0.1))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

    }

    private var resultContent: some View {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if output.isEmpty {
                                Text(translating ? "Đang dịch câu của bạn theo chuyên ngành \(model.domainSpecialty.title)…" : (polishing ? "Đang sửa ngữ pháp theo \(polishedLanguage.displayName)…" : "Bản dịch sẽ hiện tại đây."))
                                    .font(.system(size: editorTextSize))
                                    .foregroundStyle(.glassTertiary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                primaryTranslation
                                // Alternatives / Gợi ý phương án diễn đạt khác (khi dịch)
                                if !lastActionWasPolish && !translationResult.alternatives.isEmpty {
                                    alternativeTranslations
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.22), lineWidth: 1)
                    )

    }


    private var primaryTranslation: some View {
                                // Primary result (Đã bỏ label "BẢN DỊCH CHUẨN" theo yêu cầu người dùng)
                                Text(output)
                                    .font(.system(size: editorTextSize, weight: .regular))
                                    .lineSpacing(6)
                                    .foregroundStyle(.primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)

    }

    private var alternativeTranslations: some View {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(spacing: 5) {
                                            Image(systemName: "sparkles")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.purple)
                                            Text("GỢI Ý PHƯƠNG ÁN DIỄN ĐẠT KHÁC")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.purple)
                                        }
                                        .padding(.top, 4)

                                        ForEach(translationResult.alternatives) { alt in
                                            alternativeRow(alt)
                                        }
                                    }
    }

    private func alternativeRow(_ alt: TranslationAlternative) -> some View {
                                            HStack(alignment: .top, spacing: 10) {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(alt.tone)
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundStyle(.glassSecondary)
                                                    Text(alt.text)
                                                        .font(.system(size: 13, weight: .medium))
                                                        .foregroundStyle(.primary)
                                                        .textSelection(.enabled)
                                                }

                                                Spacer()

                                                Button {
                                                    NSPasteboard.general.clearContents()
                                                    NSPasteboard.general.setString(alt.text, forType: .string)
                                                    copiedAltID = alt.id
                                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                        copiedAltID = nil
                                                    }
                                                } label: {
                                                    HStack(spacing: 3) {
                                                        Image(systemName: copiedAltID == alt.id ? "checkmark" : "doc.on.doc")
                                                        Text(copiedAltID == alt.id ? "Đã chép" : "Chép")
                                                    }
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 3)
                                                    .background(copiedAltID == alt.id ? Color.green.opacity(0.18) : Color.secondary.opacity(0.12))
                                                    .foregroundStyle(copiedAltID == alt.id ? Color.green : Color.primary)
                                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(10)
                                            .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8)
                                            )
    }

    private var resultFooter: some View {
                    // Footer of Right Panel
                    HStack {
                        if !error.isEmpty {
                            Text(error)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                                .lineLimit(1)
                        } else {
                            let engineInfo = AIRouter.isAnyModelReady
                                ? AIRouter.activeDescription(for: .quick)
                                : (model.provider == .apple ? "Translate • Trên thiết bị" : "Google Dịch • Miễn phí")
                            // One line, like "N ký tự" opposite, so both footers share a baseline.
                            Text("\(engineInfo) • \(model.domainSpecialty.title)")
                                .font(.system(size: 11))
                                .foregroundStyle(.glassTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help("\(engineInfo) • \(model.domainSpecialty.title)")
                        }
                        Spacer()
                    }
    }
    private func translateNow() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        translateTask?.cancel()
        alternativesTask?.cancel()
        translating = true; error = ""; copied = false; lastActionWasPolish = false
        let domain = model.domainSpecialty
        let glossary = model.meetingGlossary
        let src = model.sourceLanguage
        let dst = model.targetLanguage
        let preferInstant = (model.provider == .apple || model.provider == .free)
        translateTask = Task {
            do {
                let primary = try await AITranslator.quickTranslateFast(
                    text,
                    from: src,
                    to: dst,
                    domain: domain,
                    glossary: glossary,
                    preferInstant: preferInstant
                ) { partial in
                    output = partial
                    translationResult = QuickTranslationResult(primary: partial, alternatives: translationResult.alternatives)
                }
                guard !Task.isCancelled else { return }
                output = primary
                translationResult = QuickTranslationResult(primary: primary)
                error = ""
                translating = false

                // Load optional Concise / Formal style variants in background without blocking the primary translation.
                if !preferInstant && AIRouter.isAnyModelReady {
                    alternativesTask = Task {
                        let alts = await AITranslator.quickTranslateAlternatives(
                            text,
                            from: src,
                            to: dst,
                            domain: domain,
                            glossary: glossary
                        )
                        guard !Task.isCancelled, !alts.isEmpty else { return }
                        if output == primary {
                            translationResult = QuickTranslationResult(primary: primary, alternatives: alts)
                        }
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
                translating = false
            }
        }
    }

    private func polishLanguageNow(lang: AppLanguage? = nil) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        polishing = true; error = ""; copied = false; lastActionWasPolish = true
        let targetLang = lang ?? model.sourceLanguage
        polishedLanguage = targetLang
        let domain = model.domainSpecialty
        Task {
            do {
                let polished = try await AITranslator.fixAndPolishLanguage(
                    text,
                    language: targetLang,
                    domain: domain
                )
                output = polished
                translationResult = QuickTranslationResult(primary: polished)
                error = ""
            } catch {
                self.error = error.localizedDescription
            }
            polishing = false
        }
    }
}

// MARK: - Settings Popover View

struct SettingsPopoverView: View {
    @ObservedObject var model: MeetingModel
    @Binding var isPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(TransToolsTheme.accent)
                    Text("Cấu hình Trans Tools")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }

                Spacer()

                Button {
                    isPresented = false
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.glassSecondary)
                }
                .buttonStyle(.plain)
                .help("Đóng (Esc)")
                .keyboardShortcut(.cancelAction)
            }

            // Custom Spacious Tab Bar
            HStack(spacing: 4) {
                settingsTabButton(title: "Phụ đề", icon: "captions.bubble", tag: 0)
                settingsTabButton(title: "AI Trợ lý", icon: "sparkles", tag: 1)
                settingsTabButton(title: "Hệ thống & UI", icon: "macwindow.and.cursor", tag: 2)
                settingsTabButton(title: "Cập nhật", icon: "arrow.triangle.2.circlepath", tag: 3)
                settingsTabButton(title: "Giọng đọc", icon: "waveform", tag: 4)
            }
            .padding(4)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Standardized Uniform Tab Content Area (Fixed Height)
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if selectedTab == 0 {
                        // Tab 0: Dịch phụ đề cuộc họp & Chuyên ngành
                        VStack(alignment: .leading, spacing: 14) {
                        // 1. Chuyên ngành dịch thuật (Prompt customization)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("CHUYÊN NGÀNH DỊCH THUẬT & GỢI Ý")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.glassSecondary)

                            Menu {
                                ForEach(DomainSpecialty.allCases) { domain in
                                    Button {
                                        model.domainSpecialty = domain
                                    } label: {
                                        Label(domain.title, systemImage: domain.icon)
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: model.domainSpecialty.icon)
                                        .font(.system(size: 13))
                                        .foregroundStyle(TransToolsTheme.accent)
                                        .frame(width: 16)
                                    Text(model.domainSpecialty.title)
                                        .font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.glassSecondary)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                            }
                            .menuStyle(.borderlessButton)

                            Text("Prompt chuyên sâu sẽ hướng dẫn AI dịch chính xác thuật ngữ (VD: Developer giữ PR, commit, deploy...; Business dùng văn phong họp chuẩn mực).")
                                .font(.system(size: 10))
                                .foregroundStyle(.glassSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Divider()

                        // 2. Bộ dịch miễn phí tích hợp
                        VStack(alignment: .leading, spacing: 6) {
                            Text("BỘ DỊCH MIỄN PHÍ TÍCH HỢP")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.glassSecondary)

                            // Card 1: Translate (Default)
                            Button {
                                model.setProvider(.apple)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "apple.logo")
                                        .font(.system(size: 20))
                                        .foregroundStyle(model.provider == .apple ? TransToolsTheme.accent : .primary)
                                        .frame(width: 22)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text("Translate (Mặc định)")
                                                .font(.system(size: 12, weight: .bold))
                                            Text("Khuyên dùng")
                                                .font(.system(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.green.opacity(0.18))
                                                .foregroundStyle(.green)
                                                .clipShape(Capsule())
                                        }
                                        Text("Miễn phí • Tích hợp trên máy • Tốc độ siêu tốc")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.glassSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: model.provider == .apple ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(model.provider == .apple ? TransToolsTheme.accent : Color.secondary.opacity(0.4))
                                }
                                .padding(9)
                                .background(model.provider == .apple ? TransToolsTheme.accent.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(model.provider == .apple ? TransToolsTheme.accent : Color.primary.opacity(0.08), lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)

                            // Card 2: Google Free
                            Button {
                                model.setProvider(.free)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 18))
                                        .foregroundStyle(model.provider == .free ? Color.orange : .glassSecondary)
                                        .frame(width: 22)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Google Dịch (Miễn phí)")
                                            .font(.system(size: 12, weight: .bold))
                                        Text("Miễn phí • Không cần thiết lập")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.glassSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: model.provider == .free ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(model.provider == .free ? TransToolsTheme.accent : Color.secondary.opacity(0.4))
                                }
                                .padding(9)
                                .background(model.provider == .free ? TransToolsTheme.accent.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(model.provider == .free ? TransToolsTheme.accent : Color.primary.opacity(0.08), lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)
                        }

                        Divider()

                        // 3. Động cơ dịch bằng AI Trợ lý hợp nhất qua AIRouter
                        VStack(alignment: .leading, spacing: 8) {
                            Text("DỊCH PHỤ ĐỀ BẰNG AI TRỢ LÝ (AIRouter HỢP NHẤT)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.glassSecondary)

                            let routerActive = AIRouter.isAnyModelReady
                            let useRouterEngine = (model.provider != .apple && model.provider != .free)

                            Button {
                                if let ref = AIRouter.availability(for: .quick).model,
                                   let legacy = AIProvider(rawValue: ref.connectionID) {
                                    model.setProvider(legacy)
                                } else {
                                    model.setProvider(.onDevice)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 18))
                                        .foregroundStyle(useRouterEngine ? TransToolsTheme.accent : (routerActive ? Color.primary : Color.glassSecondary))
                                        .frame(width: 22)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text("Dịch ngữ cảnh bằng AI (\(AIRouter.activeDescription(for: .quick)))")
                                                .font(.system(size: 12, weight: .bold))
                                                .lineLimit(1)
                                            if routerActive {
                                                Text("Sẵn sàng")
                                                    .font(.system(size: 9, weight: .bold))
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.green.opacity(0.18))
                                                    .foregroundStyle(.green)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                        Text("Áp dụng chuyên ngành \(model.domainSpecialty.shortName) • Dùng model được chọn ở tab AI Trợ lý")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.glassSecondary)
                                    }

                                    Spacer()

                                    Image(systemName: useRouterEngine ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(useRouterEngine ? TransToolsTheme.accent : Color.secondary.opacity(0.4))
                                }
                                .padding(9)
                                .background(useRouterEngine ? TransToolsTheme.accent.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(useRouterEngine ? TransToolsTheme.accent : Color.primary.opacity(0.08), lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)

                            Button {
                                selectedTab = 1
                            } label: {
                                Label("Mở cấu hình Model & API Key (AIRouter)", systemImage: "slider.horizontal.3")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(TransToolsActionButtonStyle())
                            .controlSize(.small)
                        }
                    }
                    .padding(.trailing, 4)
            } else if selectedTab == 1 {
                // Tab 1: Unified AIRouter Connections & Task Routing
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("TRUNG TÂM AI HỢP NHẤT (AIRouter)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.glassSecondary)
                        Text("Một nơi duy nhất để cài Key, chọn Apple Intelligence, Ollama trên máy hoặc model theo từng tác vụ (Nhanh / Thông minh / Agent).")
                            .font(.system(size: 11))
                            .foregroundStyle(.glassSecondary)
                    }

                    AIConnectionsSettingsView()
                }
            } else if selectedTab == 2 {
                // Tab 2: System, Permissions, Launch at Login & UI
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Khởi động cùng máy Mac & Quyền hệ thống
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("KHỞI ĐỘNG CÙNG MÁY MAC & QUYỀN HỆ THỐNG")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.glassSecondary)
                            Spacer()
                            Button {
                                model.checkAllPermissions()
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 9))
                                    Text("Làm mới")
                                        .font(.system(size: 9.5, weight: .medium))
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(TransToolsTheme.accent)
                        }

                        // Launch at Login Toggle Card
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.blue.opacity(0.12))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "power")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(Color.blue)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Khởi động cùng máy Mac (Launch at Login)")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("Tự động mở sẵn màn hình chính (Main Dashboard) khi đăng nhập vào máy tính.")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.glassSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer()

                                Toggle("", isOn: Binding(
                                    get: { model.isLaunchAtLoginEnabled },
                                    set: { model.setLaunchAtLogin(enabled: $0) }
                                ))
                                .toggleStyle(.switch)
                                .disabled(!model.hasAllEssentialPermissions)
                            }

                            if !model.hasAllEssentialPermissions {
                                HStack(spacing: 5) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.orange)
                                    Text("Cần cấp đủ 3 quyền thiết yếu bên dưới để cho phép chạy khi khởi động.")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(Color.orange)
                                }
                                .padding(.top, 2)
                            } else {
                                HStack(spacing: 5) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.green)
                                    Text("Đã cấp đủ quyền. Sẵn sàng khởi động tự động vào màn hình chính.")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(Color.green)
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(10)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

                        // Danh sách quyền truy cập (Permissions Checklist)
                        VStack(spacing: 5) {
                            permissionRow(
                                title: "Ghi màn hình & Âm thanh",
                                subtitle: "Thu và dịch âm thanh họp từ Zoom, Teams, Chrome",
                                icon: "display",
                                isGranted: model.hasScreenCapturePermission,
                                onRequest: { model.requestScreenCapturePermission() }
                            )

                            permissionRow(
                                title: "Microphone",
                                subtitle: "Thu âm thanh từ micro khi dịch giọng nói của bạn",
                                icon: "mic.fill",
                                isGranted: model.hasMicrophonePermission,
                                onRequest: { model.requestMicrophonePermission() }
                            )

                            permissionRow(
                                title: "Nhận diện giọng nói (Speech)",
                                subtitle: "Chuyển giọng nói cuộc họp thành phụ đề văn bản",
                                icon: "waveform.and.mic",
                                isGranted: model.hasSpeechRecognitionPermission,
                                onRequest: { model.requestSpeechRecognitionPermission() }
                            )

                            permissionRow(
                                title: "Trợ năng (Accessibility)",
                                subtitle: "Bắt phím tắt Option + D / Option + F để dịch từ bôi đen",
                                icon: "hand.raised.fill",
                                isGranted: model.hasAccessibilityPermission,
                                onRequest: { model.requestAccessibilityPermission() }
                            )
                        }
                    }

                    Divider()

                    // 2. Giao diện & Trợ lý Chip Chip
                    VStack(alignment: .leading, spacing: 10) {
                        Text("GIAO DIỆN & TRỢ LÝ CHIP CHIP")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.glassSecondary)

                        Toggle(isOn: Binding(
                            get: { model.isFloatingMascotVisible },
                            set: { _ in model.toggleFloatingMascot() }
                        )) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles.tv.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(TransToolsTheme.accent)
                                Text("Trợ lý \(MascotIdentity.name) nổi trên màn hình (Thao tác & Quick Chat)")
                                    .font(.system(size: 12))
                            }
                        }
                        .toggleStyle(.switch)

                        if model.isFloatingMascotVisible {
                            Button {
                                model.snapMascotToConvenientPosition()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.down.forward.and.arrow.up.backward")
                                    Text("Đưa \(MascotIdentity.name) về góc màn hình")
                                }
                                .font(.system(size: 11))
                            }
                            .buttonStyle(TransToolsActionButtonStyle())
                            .controlSize(.small)
                            .padding(.leading, 26)
                        }

                        Toggle(isOn: $model.showMascot.animation(.spring())) {
                            HStack(spacing: 8) {
                                Image(systemName: "face.smiling.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.orange)
                                Text("Hiển thị \(MascotIdentity.name) ở màn hình dashboard")
                                    .font(.system(size: 12))
                            }
                        }
                        .toggleStyle(.switch)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Tạo hình \(MascotIdentity.name)")
                                .font(.system(size: 11))
                                .foregroundStyle(.glassSecondary)

                            Label("Seedly 3D · Mascot mới", systemImage: "leaf.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(TransToolsTheme.accent)
                        }

                        // Nhắc nhở sức khỏe công thái học (Pomodoro Ergonomics)
                        HStack(spacing: 8) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.teal)
                            Text("Nhắc nhở nghỉ ngơi, uống nước khi họp dài:")
                                .font(.system(size: 12))

                            Spacer()

                            TransToolsPickerMenu(title: "Nhắc nghỉ ngơi", selection: $model.healthReminderMinutes,
                                                 current: model.healthReminderMinutes == 0 ? "Tắt" : "Mỗi \(model.healthReminderMinutes) phút") {
                                Text("Mỗi 30 phút").tag(30)
                                Text("Mỗi 45 phút (Khuyên dùng)").tag(45)
                                Text("Mỗi 60 phút").tag(60)
                                Text("Tắt nhắc nhở").tag(0)
                            }
                        }
                    }

                    Divider()

                    // 3. Dịch nhanh từ vựng toàn hệ thống
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DỊCH NHANH TỪ VỰNG TOÀN HỆ THỐNG")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.glassSecondary)

                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(TransToolsTheme.accent.opacity(0.12))
                                    .frame(width: 32, height: 32)
                                Image(systemName: "command.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(TransToolsTheme.accent)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("Phím tắt dịch từ bôi đen:")
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Text("Option + D")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(TransToolsTheme.accent.opacity(0.15))
                                        .foregroundStyle(TransToolsTheme.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    Text("hoặc")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.glassSecondary)
                                    Text("Option + T")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.12))
                                        .foregroundStyle(.glassSecondary)
                                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                }

                                Text("Bôi đen chữ bất kỳ rồi bấm Option + D. \(MascotIdentity.name) sẽ hiện bóng thoại dịch nghĩa trên đầu và cho phép lưu vào Sổ từ vựng.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.glassSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(9)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                    }
                }
            } else if selectedTab == 3 {
                SettingsUpdateTabView()
            } else if selectedTab == 4 {
                SpeechSettingsView()
            }
        }
        .padding(.trailing, 2)
    }
    .frame(height: 380)
}
.padding(20)
        .frame(width: 480)
        .onAppear {
            model.checkAllPermissions()
            let key = model.coPilotKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty && model.availableCoPilotModels.count <= 3 {
                Task { await model.fetchCoPilotModels() }
            }
        }
    }

    private func permissionRow(title: String, subtitle: String, icon: String, isGranted: Bool, onRequest: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(isGranted ? Color.green : Color.orange)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.glassSecondary)
                    .lineLimit(1)
            }

            Spacer()

            if isGranted {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("Đã cấp")
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.green)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.12))
                .clipShape(Capsule())
            } else {
                Button("Cấp quyền") {
                    onRequest()
                }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true))
                .controlSize(.mini)
                .tint(TransToolsTheme.accent)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func settingsTabButton(title: String, icon: String, tag: Int) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedTab = tag
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 12, weight: selectedTab == tag ? .bold : .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(selectedTab == tag ? TransToolsTheme.accent : Color.clear)
            .foregroundStyle(selectedTab == tag ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: selectedTab == tag ? TransToolsTheme.accent.opacity(0.25) : Color.clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func keyPlaceholder(for provider: AIProvider) -> String {
        switch provider {
        case .apple, .free, .onDevice: return ""
        case .gemini: return "AIzaSy..."
        case .openai: return "sk-proj-..."
        case .deepseek: return "sk-..."
        case .claude: return "sk-ant-..."
        }
    }

    private func modelSubtitle(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("2.5-flash") {
            return "Thế hệ mới nhất • Siêu tốc độ & thông minh"
        } else if lower.contains("2.5-pro") {
            return "Mạnh nhất của Google • Phân tích ngữ cảnh sâu"
        } else if lower.contains("2.0-flash-lite") {
            return "Cực nhẹ, tốc độ cao & tối ưu chi phí"
        } else if lower.contains("2.0-flash") {
            return "Tốc độ cao & phản xạ thông minh"
        } else if lower.contains("1.5-flash") {
            return "Bản cũ (Legacy) • Ổn định & nhẹ"
        } else if lower.contains("1.5-pro") {
            return "Bản cũ (Legacy) • Ngữ cảnh lớn"
        } else if lower.contains("4o-mini") {
            return "Tốc độ cao & chi phí tối ưu nhất"
        } else if lower.contains("4o") {
            return "Mô hình đa phương thức hàng đầu OpenAI"
        } else if lower.contains("o3-mini") {
            return "Mô hình suy luận tốc độ cao của OpenAI"
        } else if lower.contains("deepseek-chat") {
            return "Văn phong tự nhiên & chi phí cực rẻ"
        } else if lower.contains("deepseek-reasoner") {
            return "Mô hình lý luận chuyên sâu (DeepSeek-R1)"
        } else if lower.contains("3-7-sonnet") {
            return "Thế hệ mới nhất của Claude • Hybrid reasoning"
        } else if lower.contains("3-5-sonnet") {
            return "Văn phong sắc sảo, tự nhiên nhất"
        } else if lower.contains("haiku") {
            return "Phản hồi chớp mắt & siêu nhanh"
        }
        return "Mô hình ngôn ngữ AI thế hệ mới"
    }

    private func isModelRecommended(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("2.5-flash") || lower.contains("2.0-flash") || lower.contains("4o-mini") || lower.contains("deepseek-chat") || lower.contains("haiku") || lower.contains("3-7-sonnet")
    }
}

// MARK: - About App Popover View

struct AboutAppPopoverView: View {
    @Binding var isPresented: Bool
    @State private var copiedEmail = false

    var body: some View {
        VStack(spacing: 16) {
            // Header: Logo & Name
            HStack(spacing: 14) {
                ZStack {
                    LinearGradient(
                        colors: [TransToolsTheme.accent, TransToolsTheme.accent.opacity(0.8), TransToolsTheme.accent],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .frame(width: 50, height: 50)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: TransToolsTheme.accent.opacity(0.35), radius: 6, y: 2)

                    MiniAvatarView(size: 40)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Trans Tools")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                        Text(appVersionDisplay)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(TransToolsTheme.accent.opacity(0.15))
                            .foregroundStyle(TransToolsTheme.accent)
                            .clipShape(Capsule())
                    }

                    Text("Hiểu nhau dễ hơn. Học ngôn ngữ mỗi ngày.")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.glassSecondary)
                }
                Spacer()
            }

            Text("Trans Tools đồng hành cùng bạn trong cuộc họp, đọc văn bản và luyện ngoại ngữ. Nghe và xem bản dịch, lưu điều quan trọng, rồi tiếp tục học từ những cuộc trò chuyện hằng ngày.")
                .font(.system(size: 12))
                .foregroundStyle(.glassSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)

            Divider()

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                aboutFeature("Cuộc họp & Phụ đề", detail: "Theo dõi hội thoại song ngữ, lưu bản ghi và việc cần làm.", icon: "waveform")
                aboutFeature("Dịch nhanh", detail: "Dịch văn bản, chỉnh ngữ pháp theo ngữ cảnh của bạn.", icon: "character.bubble")
                aboutFeature("Đọc & Học ngôn ngữ", detail: "Nghe văn bản, khám phá truyện và luyện tập mỗi ngày.", icon: "book")
                aboutFeature("Trò chuyện & Trợ lý", detail: "Luyện giao tiếp cùng AI và trợ lý cá nhân trên màn hình.", icon: "bubble.left.and.bubble.right")
            }

            DisclosureGroup("Học liệu & Nguồn phát âm") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tiếng Anh · AudioLang").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("26 bản ghi tên chữ A–Z, tải riêng để nghe offline; giữ tốc độ gốc. Chưa phân loại giọng Anh–Anh / Anh–Mỹ. Chọn US/UK chỉ thay phiên âm, không thay bản ghi.")
                            Link("Nguồn gốc: Bảng chữ cái tiếng Anh ↗", destination: URL(string: "http://audiolang.info/vi/english-alphabet/")!)
                        }
                        Divider()
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tiếng Nhật · NHK WORLD-JAPAN").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("104 bản ghi âm Kana và 208 ảnh hướng dẫn thứ tự nét tải riêng trên máy. Hiragana/Katakana dùng chung âm tương ứng; ảnh nét riêng cho mỗi bảng chữ. Bản ghi từ minh họa còn thiếu sẽ không được thay bằng giọng hệ thống.")
                            Link("Nguồn gốc: Hiragana · âm đọc và nét viết ↗", destination: JapaneseNHKData.nhkHiraganaURL)
                            Link("Nguồn gốc: Katakana · âm đọc và nét viết ↗", destination: JapaneseNHKData.nhkKatakanaURL)
                        }
                        Divider()
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tiếng Trung · ZIM Academy").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("Hướng dẫn khẩu hình, Pinyin và ví dụ tham khảo từ bài gốc. Đã tải 123 mục MP3 thanh mẫu, vận mẫu và từ minh họa để nghe offline, giữ nguyên file nguồn. Có bản ghi cho 44/46 âm trong bảng hiện tại; y/w, một số ví dụ và thanh điệu chưa đủ dữ liệu.")
                            Link("Nguồn gốc: Bảng phiên âm Pinyin và cách phát âm ↗", destination: ChinesePinyinData.zimPinyinURL)
                        }
                        Divider()
                        Text("Các file tải riêng trên máy không kèm trong bản phát hành. Nguồn và tác quyền thuộc đơn vị cung cấp; bản ghi chưa được giáo viên thẩm định độc lập trong TransTools.")
                    }.font(.caption).foregroundStyle(.glassSecondary).textSelection(.enabled)
                }.frame(maxHeight: 320).padding(.top, 8)
            }

            // Info rows
            VStack(spacing: 10) {
                // Developer
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(TransToolsTheme.accent)
                        .frame(width: 20)

                    Text("Tác giả:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.glassSecondary)

                    Text("DuyNK-Tech")
                        .font(.system(size: 12, weight: .bold))

                    Spacer()
                }

                // Email
                HStack(spacing: 10) {
                    Image(systemName: "envelope.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                        .frame(width: 20)

                    Text("Email:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.glassSecondary)

                    Button {
                        if let url = URL(string: "mailto:khacduy90@gmail.com") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Text("khacduy90@gmail.com")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .help("Bấm để mở ứng dụng Mail")

                    Spacer()

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("khacduy90@gmail.com", forType: .string)
                        copiedEmail = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedEmail = false
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: copiedEmail ? "checkmark" : "doc.on.doc")
                            Text(copiedEmail ? "Đã chép" : "Chép")
                        }
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(copiedEmail ? Color.green.opacity(0.15) : Color.secondary.opacity(0.12))
                        .foregroundStyle(copiedEmail ? Color.green : Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép địa chỉ email")
                }

                // GitHub
                HStack(spacing: 10) {
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.purple)
                        .frame(width: 20)

                    Text("Git:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.glassSecondary)

                    Button {
                        if let url = URL(string: "https://github.com/duynk-tech/TransTools") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("github.com/duynk-tech/TransTools")
                                .font(.system(size: 12, weight: .medium))
                                .underline()
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10))
                        }
                        .foregroundStyle(TransToolsTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Mở trang GitHub repository trong trình duyệt")

                    Spacer()
                }

                // Check updates button
                HStack {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(TransToolsTheme.accent)
                        .frame(width: 20)

                    Text("Cập nhật:")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.glassSecondary)

                    Button {
                        isPresented = false
                        AppUpdater.shared.showUpdateSheet = true
                        AppUpdater.shared.checkForUpdates(userInitiated: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text("Kiểm tra phiên bản mới")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(TransToolsTheme.accent.opacity(0.12))
                        .foregroundStyle(TransToolsTheme.accent)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // Highlight Tags
            HStack(spacing: 12) {
                Label("Offline & AI trực tuyến", systemImage: "sparkles")
                Label("Trợ lý \(MascotIdentity.name)", systemImage: "face.smiling.fill")
                Label("Phụ đề nổi", systemImage: "pip.fill")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.glassSecondary)

            Divider()

            // Footer Copyright
            HStack {
                Text("© 2026 DuyNK-Tech. All rights reserved.")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary.opacity(0.8))

                Spacer()

                Button("Đóng") {
                    isPresented = false
                }
                .font(.system(size: 11, weight: .medium))
                .controlSize(.small)
                .buttonStyle(TransToolsActionButtonStyle(height: 36))
            }
        }
        .padding(24)
        .frame(width: 600)
        .background(TransToolsTheme.mint)
    }

    private func aboutFeature(_ title: String, detail: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(TransToolsTheme.accent)
            Text(detail).font(.system(size: 11)).foregroundStyle(.glassSecondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading).padding(12).transToolsPanel()
    }
}

// MARK: - App Entry Point

@main struct TransToolsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var model: MeetingModel

    init() {
        // Before anything reads data: a restore chosen last session replaces it now.
        BackupService.applyPendingRestoreIfNeeded()
        AppReopenPolicy.recordLaunch()
        BackupService.shared.start()
        // Older subtitle settings keep their values under the new keys (FR-015).
        SubtitleDisplayPreferences.migrate()
        // No window creates the model on screen any more (FR-022a): make it now and hand it to
        // the delegate, which sets up the menu bar icon at launch.
        let model = MeetingModel()
        _model = StateObject(wrappedValue: model)
        AppDelegate.launchModel = model
    }

    var body: some Scene {
        // A menu bar app: no WindowGroup. This scene is never shown (⌘, opens the app's own
        // Settings window); it carries the menus shown while the Settings window is open.
        Settings {
            SettingsSceneRedirect()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Cài đặt…") { PanelRouter.open(.settings()) }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .appInfo) {
                Button("Giới thiệu Trans Tools") { model.showAboutSheet = true; PanelRouter.open(.settings()) }
            }
            CommandMenu("Cuộc họp") {
                // contracts/meeting-ui.md §4 (FR-022)
                Button(model.running ? "Dừng cuộc họp" : "Bắt đầu cuộc họp") {
                    Task { if model.running { await model.stop() } else { await model.start() } }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.busy)
                Button(model.isOverlayVisible ? "Ẩn phụ đề nổi" : "Hiện phụ đề nổi") { model.toggleOverlay() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button(model.meStreamEnabled ? "Tắt luồng micro (Tôi)" : "Bật luồng micro (Tôi)") { model.meStreamEnabled.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(model.running || model.source == MeetingStreamConfig.microphoneSource)
                Button(model.subtitlePinned ? "Bỏ ghim phụ đề" : "Ghim phụ đề") { model.subtitlePinned.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Mở trợ lý trong phụ đề") { model.showAssistantInSubtitles() }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                Button("Mở bảng trợ giúp cuộc họp") { model.showMeetingAssistBoard() }
                    .keyboardShortcut("j", modifiers: [.command, .shift])
                Divider()
                Button(model.recognitionTraceEnabled ? "Tắt nhật ký kiểm thử nhận dạng" : "Bật nhật ký kiểm thử nhận dạng…") {
                    model.toggleRecognitionTrace()
                }
                .disabled(model.running && !model.recognitionTraceEnabled)
                Button("Xem file nhật ký kiểm thử") { model.revealRecognitionTrace() }
                    .disabled(!model.recognitionTraceEnabled && model.recognitionTraceURL == nil)
            }
            CommandMenu("Dịch & chỉnh câu") {
                Button("Dịch từ bôi đen · Option + D") {
                    Task { await GlobalHotkeyManager.shared.triggerSelectionTranslation() }
                }
                Button("Chụp & Dịch màn hình (OCR) · Option + S") {
                    ScreenOCRService.shared.triggerScreenOCRTranslation()
                }
                Button("Sửa ngữ pháp · Option + F") {
                    Task { await WritingAssistantCoordinator.shared.trigger(polish: true) }
                }
                Button("Kiểm tra bài viết · Option + G") {
                    Task { await WritingAssistantCoordinator.shared.trigger() }
                }
                Button("Dịch VI → EN · Option + E") {
                    Task { await GlobalHotkeyManager.shared.triggerVietnameseToEnglish() }
                }
            }
            CommandMenu("Cửa sổ") {
                Button("Bảng Cuộc họp") { PanelRouter.open(.meeting) }
                Button("Bảng lệnh") { CommandPalettePanel.shared.toggle() }
                    .keyboardShortcut("k", modifiers: .command)
            }
        }
    }
}

/// Placeholder for SwiftUI's Settings scene, which only carries the app's commands. SwiftUI
/// presents it at launch because the app has no other primary window: it closes its own window
/// at once, and hands over to the real Settings window only when opened after launch.
private struct SettingsSceneRedirect: View {
    var body: some View {
        OwnWindowCloser {
            if let launched = PanelRouter.launchedAt, Date().timeIntervalSince(launched) > 2 {
                PanelRouter.open(.settings())
            }
        }
        .frame(width: 1, height: 1)
    }
}

/// Closes the window that hosts it as soon as it is attached, then runs `then`.
private struct OwnWindowCloser: NSViewRepresentable {
    var then: () -> Void

    func makeNSView(context: Context) -> NSView { Probe(then: then) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        let then: () -> Void
        init(then: @escaping () -> Void) { self.then = then; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.alphaValue = 0
            DispatchQueue.main.async { [then] in
                window.close()
                then()
            }
        }
    }
}

// A hover-only greeting keeps the dashboard still while nobody interacts.
private struct HoverGreetingMascotView: View {
    let style: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        MiniAvatarView(size: 110, style: style)
            .rotationEffect(.degrees(hovered && !reduceMotion ? 5 : 0), anchor: .bottom)
            .offset(y: hovered && !reduceMotion ? -5 : 0)
            .scaleEffect(hovered && !reduceMotion ? 1.04 : 1)
            .animation(hovered && !reduceMotion
                ? .easeInOut(duration: 0.65).repeatForever(autoreverses: true)
                : .easeOut(duration: 0.2), value: hovered)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .onDisappear { hovered = false }
            .accessibilityLabel("\(MascotIdentity.name)")
    }
}

// MARK: - Meeting streams

extension MeetingModel {
    /// data-model.md `MeetingSession.streams`: both stream configs for a two-stream meeting;
    /// nil for a single stream, whose source stays in the legacy `audioSource`.
    var sessionStreams: [MeetingStreamConfig]? {
        guard showsStreamLabels else { return nil }
        return [MeetingStreamRole.partner, .me].compactMap { pipelines[$0]?.config }
    }

    /// A caption's own language pair: the Tôi stream translates the other way.
    func languages(for row: Caption) -> (source: AppLanguage, target: AppLanguage) {
        let reversed = row.streamRole == .me && primaryRole == .partner
        let source = row.sourceLanguage.flatMap(AppLanguage.init(rawValue:)) ?? (reversed ? targetLanguage : sourceLanguage)
        let target = row.targetLanguage.flatMap(AppLanguage.init(rawValue:)) ?? (reversed ? sourceLanguage : targetLanguage)
        return (source, target)
    }

    /// Rows rendered while a meeting runs (FR-004, T030); the model keeps every row for review and export.
    static let liveCaptionWindow = 200

    /// The meeting list: recent rows only while running, all rows after stop. Rows judged to be
    /// speaker echo on the microphone stream are hidden (FR-009b).
    var visibleLiveCaptions: [Caption] {
        let rows = running ? Array(captions.suffix(Self.liveCaptionWindow)) : captions
        if !running && showsFilteredCaptions { return rows }
        return MeetingStreamCoordinator.liveCaptions(rows)
    }

    /// Captions hidden as speaker echo in this meeting.
    var filteredCaptionCount: Int { captions.reduce(0) { $0 + ($1.echoSuspected ? 1 : 0) } }

    var readinessItems: [MeetingReadinessItem] {
        MeetingReadiness.items(partnerSource: source, meEnabled: meStreamEnabled, source: sourceLanguage, target: targetLanguage,
                               usesAppleTranslation: provider == .apple, facts: readinessFacts)
    }

    /// Re-reads permissions, on-device recognition and Apple language packs.
    func refreshReadiness() async {
        var facts = MeetingReadinessFacts.current(locales: [sourceLanguage.speechLocale, targetLanguage.speechLocale])
        #if canImport(Translation)
        if provider == .apple, #available(macOS 15.0, *) {
            for (from, to) in [(sourceLanguage, targetLanguage), (targetLanguage, sourceLanguage)] {
                if await AppleNativeTranslator.isInstalled(from: from, to: to) == false {
                    facts.missingPacks.insert(MeetingReadinessFacts.packKey(from, to))
                }
            }
        }
        #endif
        readinessFacts = facts
    }

    /// Headphone hint: both streams on and sound plays through speakers (contracts/meeting-ui.md §1).
    var showsHeadphoneHint: Bool {
        meStreamEnabled && source != MeetingStreamConfig.microphoneSource && (AudioOutputRoute.isSpeaker() ?? true)
    }

    struct StreamStatus: Equatable {
        let role: MeetingStreamRole
        let state: MeetingStreamState
        let providerName: String
        let translatesOnDevice: Bool
        let recognizesOnDevice: Bool
        /// p50 translation delay of the 10 most recent captions.
        let recentDelay: Double?
    }

    func streamStatus(_ role: MeetingStreamRole) -> StreamStatus? {
        guard let pipeline = pipelines[role] else { return nil }
        return StreamStatus(role: role, state: pipeline.state, providerName: subtitleEngineLabel,
                            translatesOnDevice: provider == .apple || provider == .onDevice,
                            recognizesOnDevice: pipeline.speech.recognizesOnDevice,
                            recentDelay: pipeline.latencyTracker.translationDelaySummary(for: role, window: 10)?.p50)
    }

    /// Updates each stream's latency warning; call when captions change.
    func updateLatencyWarnings() {
        var next = latencyWarnings
        for role in activeRoles {
            var warning = next[role] ?? LatencyWarningState()
            warning.update(p50: pipelines[role]?.latencyTracker.translationDelaySummary(for: role, window: 10)?.p50)
            next[role] = warning
        }
        if next != latencyWarnings { latencyWarnings = next }
    }
}

extension MeetingModel: MeetingStreamHost {
    var isFinishingMeeting: Bool { finishingMeeting }
    var meetingSessionToken: UUID { session }
    var meetingStartedAt: Date { started }
    var activeRecognitionTrace: MeetingRecognitionTrace? { recognitionTrace }
    var translationSettings: MeetingTranslationSettings {
        MeetingTranslationSettings(provider: provider, modelName: modelName, key: activeKey,
                                   domain: domainSpecialty, glossary: meetingGlossary, entries: glossary)
    }

    /// Auto-speak stays off while the Tôi microphone listens: its sound would be captured and
    /// captioned again as the user's own speech.
    private var allowsAutoSpeech: Bool { !activeRoles.contains(.me) }

    /// Translations are read sentence by sentence as they appear (`LiveSpeechPlanner`);
    /// reading the original, or a meeting without translation, still waits for each caption.
    private var streamsTranslationSpeech: Bool {
        subtitleMode != .originalOnly && TTSService.shared.autoTarget == .translation
    }

    func stream(_ pipeline: MeetingStreamPipeline, didFinalize row: Caption) {
        // Reply suggestions answer the partner, never the user's own words.
        if meetingSuggestionsEnabled, pipeline.role == .partner { generateSuggestions(for: row.original) }
        guard allowsAutoSpeech else { return }
        if streamsTranslationSpeech {
            if pipeline.hasCurrentTranslation(for: row) {
                speakTranslation(pipeline, id: row.id, source: row.original, translation: row.vietnamese, final: true)
            }
        } else {
            TTSService.shared.enqueueAutoTTS(id: row.id, original: row.original,
                translation: subtitleMode == .originalOnly ? "" : row.vietnamese,
                sourceLang: pipeline.sourceLanguage, targetLang: pipeline.targetLanguage)
        }
    }

    func stream(_ pipeline: MeetingStreamPipeline, didTranslate rowID: UUID, source: String, translation: String) {
        updateLatencyWarnings()
        guard allowsAutoSpeech else { return }
        if streamsTranslationSpeech {
            speakTranslation(pipeline, id: rowID, source: source, translation: translation, final: true)
        } else {
            TTSService.shared.enqueueAutoTTS(id: rowID, original: source, translation: translation,
                sourceLang: pipeline.sourceLanguage, targetLang: pipeline.targetLanguage)
        }
    }

    func stream(_ pipeline: MeetingStreamPipeline, didShowLiveTranslation rowID: UUID, source: String, translation: String) {
        guard allowsAutoSpeech, streamsTranslationSpeech else { return }
        speakTranslation(pipeline, id: rowID, source: source, translation: translation, final: false)
    }

    private func speakTranslation(_ pipeline: MeetingStreamPipeline, id: UUID, source: String, translation: String, final: Bool) {
        let tts = TTSService.shared
        guard tts.isAutoTTSEnabled else { return }
        let sentences = liveSpeech.sentencesToSpeak(id: id, source: source, translation: translation, final: final)
        tts.enqueueLiveSentences(sentences, id: id, language: pipeline.targetLanguage)
    }

    func stream(_ pipeline: MeetingStreamPipeline, didFail error: Error) {
        // An error in one stream never stops the other (contracts/stream-pipeline.md).
        if pipeline.role != primaryRole, activeRoles.contains(pipeline.role) {
            blockSecondaryStream(pipeline, reason: .recognitionFailed, error: error)
            return
        }
        Task { await self.fail(error) }
    }

    /// Asks once per locale before meeting audio may go to Apple's speech servers.
    func startRecognitionAskingForServerConsent(_ pipeline: MeetingStreamPipeline) throws {
        do {
            try pipeline.startRecognition()
        } catch let error as LiveSpeech.ServerRecognitionNeedsConsent {
            let alert = NSAlert()
            alert.messageText = "Nhận diện \(pipeline.sourceLanguage.displayName) không chạy được trên máy"
            alert.informativeText = "Để có phụ đề, âm thanh của luồng \(pipeline.role.label) sẽ được gửi tới máy chủ nhận diện giọng nói của Apple. Trans Tools không lưu âm thanh. Bạn có thể đổi ngôn ngữ hoặc bật nhận diện trên máy trong Cài đặt hệ thống → Bàn phím → Đọc chính tả."
            alert.addButton(withTitle: "Cho phép gửi tới Apple")
            alert.addButton(withTitle: "Hủy")
            guard alert.runModal() == .alertFirstButtonReturn else { throw error }
            MeetingServerRecognitionConsent.grant(for: error.localeIdentifier)
            pipeline.apply(.start)
            try pipeline.startRecognition()
        }
    }

    func streamDidReceiveAudio(_ pipeline: MeetingStreamPipeline, at date: Date) {
        noteAudioArrival(date)
    }

    func audioActivity(of role: MeetingStreamRole, from start: Double, to end: Double) -> [AudioActivitySample]? {
        guard running, activeRoles.contains(role), let pipeline = pipelines[role], pipeline.state.isCapturing else { return nil }
        return pipeline.activity(from: start, to: end)
    }

    /// The Tôi stream failed to start: block only that stream, the partner keeps running (T041).
    func blockSecondaryStream(_ pipeline: MeetingStreamPipeline, reason: MeetingStreamIssue.Reason, error: Error) {
        let action: MeetingStreamIssue.Action = error is LiveSpeech.ServerRecognitionNeedsConsent ? .allowServerRecognition : .retry
        let issue = MeetingStreamIssue(reason: error is LiveSpeech.ServerRecognitionNeedsConsent ? .serverRecognitionNeedsConsent : reason,
                                       action: action, detail: error.localizedDescription)
        pipeline.apply(.fail(issue, recoverable: false))
        activeRoles.removeAll { $0 == pipeline.role }
        pipeline.speech.stop()
        Task { await pipeline.capture.stop() }
        warning = issue.formatted(role: pipeline.role)
        let perStream = MeetingStreamCoordinator.maxConcurrentTranslations(streamCount: activeRoles.count)
        pipelines.values.forEach { $0.maxConcurrentTranslations = perStream }
    }

    /// Runs the action a stream issue offers. Only ever called from a button the user pressed.
    func perform(_ action: MeetingStreamIssue.Action, for role: MeetingStreamRole) {
        let issue = pipelines[role]?.state.issue
        switch action {
        case .openPrivacySettings:
            switch issue?.reason {
            case .screenCapturePermission: promptPermissionSettings(for: .screenCapture)
            case .speechPermission: promptPermissionSettings(for: .speechRecognition)
            default: promptPermissionSettings(for: .microphone)
            }
        case .installLanguagePack:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        case .allowServerRecognition, .retry:
            Task { await retryStream(role) }
        case .switchToOnDevice:
            setProvider(.apple)
        case .openAISettings:
            PanelRouter.open(.settings(section: SettingsSection.aiModels.rawValue))
        }
    }

    /// Restarts a blocked Tôi stream during a meeting; the partner stream is untouched.
    func retryStream(_ role: MeetingStreamRole) async {
        guard running, role != primaryRole, !activeRoles.contains(role), let pipeline = pipelines[role] else { return }
        if role == .me, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized,
           !(await AVCaptureDevice.requestAccess(for: .audio)) {
            let issue = MeetingStreamIssue(reason: .microphonePermission, action: .openPrivacySettings)
            pipeline.apply(.fail(issue, recoverable: false))
            warning = issue.formatted(role: role)
            return
        }
        pipeline.prepareForNewSession()
        pipeline.voiceProcessing = activeRoles.contains(.partner)
        activeRoles.append(role)
        let perStream = MeetingStreamCoordinator.maxConcurrentTranslations(streamCount: activeRoles.count)
        pipelines.values.forEach { $0.maxConcurrentTranslations = perStream }
        do {
            try startRecognitionAskingForServerConsent(pipeline)
            try await pipeline.startCapture()
            warning = ""
        } catch {
            blockSecondaryStream(pipeline, reason: .recognitionFailed, error: error)
        }
    }

    /// research.md R4: the Tôi stream needs the reverse Apple pack; say how to install it if missing.
    func checkReverseLanguagePack() {
        guard provider == .apple, let mePipeline = pipelines[.me] else { return }
        let source = mePipeline.sourceLanguage, target = mePipeline.targetLanguage, token = meetingSessionToken
        Task { [weak self] in
            #if canImport(Translation)
            guard #available(macOS 15.0, *) else { return }
            let installed = await AppleNativeTranslator.isInstalled(from: source, to: target)
            guard installed == false, let self, self.running, self.meetingSessionToken == token else { return }
            let issue = MeetingStreamIssue(reason: .languagePackMissing, action: .installLanguagePack,
                detail: "\(source.displayName) → \(target.displayName)")
            mePipeline.apply(.fail(issue, recoverable: true))
            self.warning = issue.formatted(role: .me)
            #endif
        }
    }
}
