import Foundation

// Meeting/ holds UI-free building blocks for the Meeting feature
// (specs/001-realtime-en-vi-translation): stream roles and state, latency, echo policy,
// glossary, subtitle preferences and caption coordination. Keep SwiftUI/AppKit out of
// this folder so every type stays testable in Tests/LocalTTSTests.

/// Who a stream belongs to. data-model.md `MeetingStreamRole`.
enum MeetingStreamRole: String, Codable, CaseIterable, Sendable {
    case partner
    case me

    var label: String {
        switch self {
        case .partner: return "Đối tác"
        case .me: return "Tôi"
        }
    }
}

/// Per-stream configuration. data-model.md `MeetingStreamConfig`.
struct MeetingStreamConfig: Codable, Equatable, Sendable {
    static let microphoneSource = "microphone"

    var role: MeetingStreamRole
    /// "system", "microphone" or an application bundle identifier.
    var audioSource: String
    var sourceLanguage: AppLanguage
    var targetLanguage: AppLanguage
    /// `AIProvider.rawValue`; never switched automatically to an online provider.
    var provider: String
    var enabled: Bool

    enum ValidationError: Equatable, Sendable {
        case meRequiresMicrophone
        case partnerCannotUseMicrophone
        case emptySource
        case sameLanguage
    }

    static func defaults(for role: MeetingStreamRole) -> MeetingStreamConfig {
        switch role {
        case .partner:
            return MeetingStreamConfig(role: .partner, audioSource: "system", sourceLanguage: .english,
                                       targetLanguage: .vietnamese, provider: "apple", enabled: true)
        case .me:
            return MeetingStreamConfig(role: .me, audioSource: microphoneSource, sourceLanguage: .vietnamese,
                                       targetLanguage: .english, provider: "apple", enabled: false)
        }
    }

    var validationErrors: [ValidationError] {
        var errors: [ValidationError] = []
        let source = audioSource.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.isEmpty {
            errors.append(.emptySource)
        } else if role == .me, source != Self.microphoneSource {
            errors.append(.meRequiresMicrophone)
        } else if role == .partner, source == Self.microphoneSource {
            errors.append(.partnerCannotUseMicrophone)
        }
        if sourceLanguage == targetLanguage { errors.append(.sameLanguage) }
        return errors
    }

    var isValid: Bool { validationErrors.isEmpty }

    private static func key(_ role: MeetingStreamRole) -> String { "TransTools_MeetingStream_\(role.rawValue)" }

    /// Saved configuration for a role; invalid or missing data falls back to the defaults.
    static func load(_ role: MeetingStreamRole, from defaults: UserDefaults = .standard) -> MeetingStreamConfig {
        guard let data = defaults.data(forKey: key(role)),
              let config = try? JSONDecoder().decode(MeetingStreamConfig.self, from: data),
              config.role == role, config.isValid else {
            return .defaults(for: role)
        }
        return config
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key(role))
    }
}

/// Why a stream cannot run normally, with the action the UI offers. Never switches provider on its own.
struct MeetingStreamIssue: Equatable, Sendable {
    enum Reason: String, Equatable, Sendable {
        case microphonePermission
        case screenCapturePermission
        case speechPermission
        case languagePackMissing
        case serverRecognitionNeedsConsent
        case network
        case invalidKey
        case quota
        case translationFailed
        case recognitionFailed
        case captureFailed
    }

    enum Action: String, Equatable, Sendable {
        case openPrivacySettings
        case installLanguagePack
        case allowServerRecognition
        case switchToOnDevice
        case openAISettings
        case retry

        /// Button title; the action runs only when the user presses it (FR-013).
        var title: String {
            switch self {
            case .openPrivacySettings: return "Mở Cài đặt hệ thống"
            case .installLanguagePack: return "Cài bộ ngôn ngữ"
            case .allowServerRecognition: return "Cho phép nhận diện trực tuyến"
            case .switchToOnDevice: return "Chuyển sang Apple trên máy"
            case .openAISettings: return "Mở Cài đặt AI"
            case .retry: return "Thử lại"
            }
        }
    }

    var reason: Reason
    var action: Action?
    var detail: String = ""

    /// FR-012/FR-013: a translation failure leaves the original captions running and says
    /// what the user can do. The provider is never changed automatically.
    static func translationFailure(_ error: Error, provider: AIProvider) -> MeetingStreamIssue {
        let detail = error.localizedDescription
        if let error = error as? AIError {
            switch error {
            case .notConfigured, .unauthorized: return .init(reason: .invalidKey, action: .openAISettings, detail: detail)
            case .rateLimited: return .init(reason: .quota, action: .switchToOnDevice, detail: detail)
            default: break
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain || (nsError.domain == "Translate" && nsError.code == 1) {
            return .init(reason: .network, action: provider == .apple ? .retry : .switchToOnDevice, detail: detail)
        }
        if nsError.domain == "AppleTranslation" {
            return .init(reason: .languagePackMissing, action: .installLanguagePack, detail: detail)
        }
        return .init(reason: .translationFailed, action: .retry, detail: detail)
    }

    /// contracts/meeting-ui.md §6: "[Luồng] · what happened". The action is its own button.
    func formatted(role: MeetingStreamRole) -> String { "\(role.label) · \(message)" }

    /// The message shown beside the stream: what happened and what to do next.
    var message: String {
        switch reason {
        case .microphonePermission: return "Chưa có quyền micro. Luồng còn lại vẫn chạy."
        case .screenCapturePermission: return "Chưa có quyền ghi âm thanh hệ thống."
        case .speechPermission: return "Chưa có quyền nhận diện giọng nói."
        case .serverRecognitionNeedsConsent: return "Ngôn ngữ này chỉ nhận diện được qua máy chủ Apple; cần bạn cho phép."
        case .recognitionFailed, .captureFailed:
            return detail.isEmpty ? "Không khởi động được. Luồng còn lại vẫn chạy." : "\(detail) Luồng còn lại vẫn chạy."
        case .network: return "Mất kết nối dịch vụ dịch. Lời gốc vẫn chạy; bản dịch sẽ tiếp tục khi có mạng hoặc chuyển sang dịch trên máy."
        case .invalidKey: return "API key không hợp lệ hoặc chưa cấu hình. Mở Cài đặt › AI để sửa; lời gốc vẫn chạy."
        case .quota: return "Dịch vụ dịch đã hết hạn mức. Lời gốc vẫn chạy; hãy thử lại sau hoặc chuyển sang dịch trên máy."
        case .languagePackMissing:
            let pair = detail.isEmpty ? "" : " \(detail)"
            return "Chưa có gói ngôn ngữ\(pair) để dịch trên máy; lời gốc vẫn chạy."
        default: return detail.isEmpty ? "Chưa dịch được câu này. Lời gốc vẫn được giữ lại." : detail
        }
    }
}

/// Run state of one stream. data-model.md `MeetingStreamState`.
enum MeetingStreamState: Equatable, Sendable {
    case off
    case preparing
    case listening
    case paused
    case blocked(MeetingStreamIssue)
    case degraded(MeetingStreamIssue)

    enum Event: Equatable, Sendable {
        case start
        case ready
        case pause
        case resume
        case fail(MeetingStreamIssue, recoverable: Bool)
        case recover
        case stop
    }

    /// Applies an event; transitions not in the data-model diagram leave the state unchanged.
    func applying(_ event: Event) -> MeetingStreamState {
        if event == .stop { return .off }
        switch (self, event) {
        case (.off, .start), (.blocked, .start):
            return .preparing
        case (.preparing, .ready):
            return .listening
        case (.preparing, .fail(let issue, _)):
            return .blocked(issue)
        case (.listening, .pause):
            return .paused
        case (.paused, .resume), (.degraded, .recover):
            return .listening
        case (.listening, .fail(let issue, let recoverable)):
            return recoverable ? .degraded(issue) : .blocked(issue)
        case (.degraded, .fail(let issue, let recoverable)):
            return recoverable ? .degraded(issue) : .blocked(issue)
        case (.paused, .fail(let issue, false)):
            return .blocked(issue)
        default:
            return self
        }
    }

    var issue: MeetingStreamIssue? {
        switch self {
        case .blocked(let issue), .degraded(let issue): return issue
        default: return nil
        }
    }

    /// Audio is captured and captions keep flowing.
    var isCapturing: Bool {
        switch self {
        case .listening, .degraded: return true
        default: return false
        }
    }
}

/// One-time consent, per recognizer locale, to send meeting audio to Apple's speech servers
/// when the locale cannot be recognized on this Mac (research.md R3, Constitution I).
enum MeetingServerRecognitionConsent {
    private static let key = "TransTools_ServerRecognitionConsent"

    static func isGranted(for localeIdentifier: String, in defaults: UserDefaults = .standard) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(localeIdentifier)
    }

    static func grant(for localeIdentifier: String, in defaults: UserDefaults = .standard) {
        var granted = Set(defaults.stringArray(forKey: key) ?? [])
        granted.insert(localeIdentifier)
        defaults.set(granted.sorted(), forKey: key)
    }
}
