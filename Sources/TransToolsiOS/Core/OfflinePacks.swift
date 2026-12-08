import AVFoundation
import Foundation
import Speech
import Translation

/// Whether one downloadable piece (speech model or translation pack) is on the device.
enum PackState: Equatable, Sendable {
    case checking
    case ready
    case notDownloaded
    case downloading(Double)
    /// This device/OS has no offline model for it (e.g. the Simulator).
    case unsupported
    case failed(String)

    var isReady: Bool { self == .ready }

    var label: String {
        switch self {
        case .checking: return "Đang kiểm tra…"
        case .ready: return "Sẵn sàng ngoại tuyến"
        case .notDownloaded: return "Chưa tải"
        case .downloading(let fraction): return fraction > 0 ? "Đang tải \(Int(fraction * 100))%" : "Đang tải…"
        case .unsupported: return "Máy này không hỗ trợ"
        case .failed(let message): return message
        }
    }
}

/// On-device speech models (`SpeechTranscriber` / `DictationTranscriber` assets, `AssetInventory`).
enum SpeechPacks {
    static func status(_ language: ConversationLanguage) async -> PackState {
        guard let module = try? await AnalyzerChannel.module(for: language) else { return .unsupported }
        switch await AssetInventory.status(forModules: [module]) {
        case .installed: return .ready
        case .downloading: return .downloading(0)
        case .supported: return .notDownloaded
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }

    /// Downloads the model (needs internet once). `progress` is called on any thread.
    static func install(_ language: ConversationLanguage, progress: @escaping @Sendable (Double) -> Void) async throws {
        let module = try await AnalyzerChannel.module(for: language)
        _ = try? await AssetInventory.reserve(locale: Locale(identifier: language.speechLocaleIdentifier))
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) else { return }
        let observation = request.progress.observe(\.fractionCompleted, options: [.initial, .new]) { item, _ in
            progress(item.fractionCompleted)
        }
        defer { observation.invalidate() }
        try await request.downloadAndInstall()
    }
}

/// Apple Translation language packs.
enum TranslationPacks {
    static func status(_ pair: LanguagePair) async -> PackState {
        let status = await LanguageAvailability().status(from: pair.source.translationLanguage,
                                                          to: pair.target.translationLanguage)
        switch status {
        case .installed: return .ready
        case .supported: return .notDownloaded
        case .unsupported: return .unsupported
        @unknown default: return .unsupported
        }
    }
}

/// Vietnamese voice for reading translations aloud.
enum VoicePacks {
    static func bestVoice(for language: ConversationLanguage) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language.voiceLanguageCode }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language.voiceLanguageCode)
    }

    static func status(_ language: ConversationLanguage) -> PackState {
        bestVoice(for: language) == nil ? .notDownloaded : .ready
    }

    static func qualityLabel(_ language: ConversationLanguage) -> String {
        guard let voice = bestVoice(for: language) else { return "Chưa có giọng đọc" }
        switch voice.quality {
        case .premium: return "Giọng \(voice.name) · cao cấp"
        case .enhanced: return "Giọng \(voice.name) · nâng cao"
        default: return "Giọng \(voice.name) · cơ bản"
        }
    }
}

enum TranslatorError: LocalizedError {
    case packMissing(LanguagePair)
    case unsupported(LanguagePair)

    var errorDescription: String? {
        switch self {
        case .packMissing(let pair):
            return "Chưa có gói dịch \(pair.label). Mở “Gói ngôn ngữ” để tải."
        case .unsupported(let pair):
            return "Máy này không dịch \(pair.label) ngoại tuyến được."
        }
    }
}

/// Translates with packs already on the device only (never goes online), one session per pair.
actor OfflineTranslator {
    private var sessions: [LanguagePair: TranslationSession] = [:]
    private var readyPairs: Set<LanguagePair> = []

    func translate(_ text: String, pair: LanguagePair) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard pair.source != pair.target else { return trimmed }
        let session = try await session(for: pair)
        do {
            return try await session.translate(trimmed).targetText
        } catch {
            // A pack removed in Settings after we cached the session.
            readyPairs.remove(pair)
            sessions[pair] = nil
            let state = await TranslationPacks.status(pair)
            if state == .notDownloaded { throw TranslatorError.packMissing(pair) }
            throw error
        }
    }

    /// Loads the model so the first real sentence is fast.
    func prewarm(_ pair: LanguagePair) async {
        let greeting: [ConversationLanguage: String] = [.english: "Hello.", .japanese: "こんにちは。", .chinese: "你好。", .vietnamese: "Xin chào."]
        _ = try? await translate(greeting[pair.source] ?? "Hello.", pair: pair)
    }

    func session(for pair: LanguagePair) async throws -> TranslationSession {
        if let session = sessions[pair] { return session }
        if !readyPairs.contains(pair) {
            switch await TranslationPacks.status(pair) {
            case .ready: readyPairs.insert(pair)
            case .unsupported: throw TranslatorError.unsupported(pair)
            default: throw TranslatorError.packMissing(pair)
            }
        }
        let session = TranslationSession(installedSource: pair.source.translationLanguage,
                                         target: pair.target.translationLanguage)
        sessions[pair] = session
        return session
    }
}
