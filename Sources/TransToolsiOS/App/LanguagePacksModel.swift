import Foundation
import Observation
import Translation

/// Readiness of everything one guest language needs offline, and the downloads.
@MainActor
@Observable
final class LanguagePacksModel {
    private(set) var speech: [ConversationLanguage: PackState] = [:]
    private(set) var translation: [LanguagePair: PackState] = [:]
    private(set) var voice: PackState = .checking
    private(set) var voiceLabel = ""
    /// Set to ask the packs screen's `.translationTask` to download this pair.
    var translationRequest: TranslationSession.Configuration?
    @ObservationIgnored private var requestedPair: LanguagePair?

    /// The guest speaking each language (→ Việt).
    var sides: [ConversationSide] { ConversationLanguage.guestLanguages.map(ConversationSide.guest) }
    /// Me answering in Vietnamese (Việt → each language), for two-way mode.
    var mySides: [ConversationSide] { ConversationLanguage.guestLanguages.map(ConversationSide.me(answering:)) }
    var allSides: [ConversationSide] { sides + mySides }

    func speechState(_ language: ConversationLanguage) -> PackState { speech[language] ?? .checking }
    func translationState(_ pair: LanguagePair) -> PackState { translation[pair] ?? .checking }

    /// What is missing to use `mode` offline, in Vietnamese, or nil when ready.
    func missingDescription(for mode: ListeningMode) -> String? {
        var missing: [String] = []
        for side in mode.sides {
            let speechState = speechState(side.pair.source)
            let translationState = translationState(side.pair)
            if speechState == .unsupported {
                return "Máy này không có nhận dạng giọng nói ngoại tuyến cho \(side.pair.source.inSentence) (cần iPhone thật, iOS 26 trở lên)."
            }
            if translationState == .unsupported {
                return "Máy này không dịch \(side.pair.label) ngoại tuyến được."
            }
            if !speechState.isReady, speechState != .checking { missing.append("giọng nói \(side.pair.source.displayName)") }
            if !translationState.isReady, translationState != .checking { missing.append("dịch \(side.pair.label)") }
        }
        guard !missing.isEmpty else { return nil }
        return "Thiếu gói " + missing.joined(separator: ", gói ")
    }

    func isReady(_ side: ConversationSide) -> Bool {
        speechState(side.pair.source).isReady && translationState(side.pair).isReady
    }

    func isReady(_ mode: ListeningMode) -> Bool { mode.sides.allSatisfy(isReady) }

    func refreshAll() async {
        for side in allSides { await refresh(side) }
        voice = VoicePacks.status(.vietnamese)
        voiceLabel = VoicePacks.qualityLabel(.vietnamese)
    }

    func refresh(_ side: ConversationSide) async {
        if case .downloading = speech[side.pair.source] {} else {
            speech[side.pair.source] = await SpeechPacks.status(side.pair.source)
        }
        translation[side.pair] = await TranslationPacks.status(side.pair)
    }

    func downloadSpeech(_ language: ConversationLanguage) async {
        speech[language] = .downloading(0)
        do {
            try await SpeechPacks.install(language) { [weak self] fraction in
                Task { @MainActor in
                    guard let self, case .downloading = self.speech[language] else { return }
                    self.speech[language] = .downloading(fraction)
                }
            }
            speech[language] = await SpeechPacks.status(language)
        } catch {
            speech[language] = .failed("Tải lỗi: cần Wi-Fi hoặc 4G để tải lần đầu")
        }
    }

    /// Shows Apple's download sheet for the pair (handled by the packs screen).
    func downloadTranslation(_ pair: LanguagePair) {
        requestedPair = pair
        translation[pair] = .downloading(0)
        if translationRequest?.source == pair.source.translationLanguage,
           translationRequest?.target == pair.target.translationLanguage {
            translationRequest?.invalidate()
        } else {
            translationRequest = TranslationSession.Configuration(source: pair.source.translationLanguage,
                                                                  target: pair.target.translationLanguage)
        }
    }

    /// Runs inside `.translationTask`; `prepareTranslation` asks the user to download.
    func prepare(_ session: TranslationSession) async {
        guard let pair = requestedPair else { return }
        do {
            try await session.prepareTranslation()
        } catch {
            translation[pair] = .failed("Chưa tải được — thử lại khi có mạng")
            return
        }
        translation[pair] = await TranslationPacks.status(pair)
    }

    func downloadEverything() async {
        for side in allSides {
            if speechState(side.pair.source) == .notDownloaded { await downloadSpeech(side.pair.source) }
        }
        // Translation downloads go through one system sheet at a time; start with the first missing.
        if let pair = allSides.map(\.pair).first(where: { translationState($0) == .notDownloaded }) {
            downloadTranslation(pair)
        }
    }
}
