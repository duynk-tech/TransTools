import Foundation

/// A language the face-to-face translator can hear or speak.
///
/// Step 1 only listens to English, Japanese and Chinese and translates into Vietnamese.
/// Vietnamese is already modelled here (recognised by `DictationTranscriber` /
/// on-device `SFSpeechRecognizer`, since `SpeechTranscriber` has no vi-VN model) so step 2
/// — the user answering in Vietnamese — only needs a second `ConversationSide`.
enum ConversationLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case english, japanese, chinese, vietnamese

    var id: String { rawValue }

    /// Languages the other person can speak in step 1.
    static let guestLanguages: [ConversationLanguage] = [.english, .japanese, .chinese]

    /// Short label for the picker.
    var shortCode: String {
        switch self {
        case .english: return "EN"
        case .japanese: return "JA"
        case .chinese: return "ZH"
        case .vietnamese: return "VI"
        }
    }

    var flag: String {
        switch self {
        case .english: return "🇺🇸"
        case .japanese: return "🇯🇵"
        case .chinese: return "🇨🇳"
        case .vietnamese: return "🇻🇳"
        }
    }

    /// Vietnamese UI name ("Tiếng Anh", …).
    var displayName: String {
        switch self {
        case .english: return "Tiếng Anh"
        case .japanese: return "Tiếng Nhật"
        case .chinese: return "Tiếng Trung"
        case .vietnamese: return "Tiếng Việt"
        }
    }

    /// Mid-sentence name ("tiếng Anh").
    var inSentence: String { "tiếng " + shortName }

    /// Name without "Tiếng" for compact places ("Anh → Việt").
    var shortName: String {
        switch self {
        case .english: return "Anh"
        case .japanese: return "Nhật"
        case .chinese: return "Trung"
        case .vietnamese: return "Việt"
        }
    }

    /// Locale for the on-device speech model.
    var speechLocaleIdentifier: String {
        switch self {
        case .english: return "en_US"
        case .japanese: return "ja_JP"
        case .chinese: return "zh_CN"
        case .vietnamese: return "vi_VN"
        }
    }

    /// Language for Apple's Translation framework (Mandarin is Simplified Chinese).
    var translationLanguage: Locale.Language {
        switch self {
        case .english: return Locale.Language(identifier: "en")
        case .japanese: return Locale.Language(identifier: "ja")
        case .chinese: return Locale.Language(identifier: "zh-Hans")
        case .vietnamese: return Locale.Language(identifier: "vi")
        }
    }

    /// BCP-47 code for `AVSpeechSynthesisVoice`.
    var voiceLanguageCode: String {
        switch self {
        case .english: return "en-US"
        case .japanese: return "ja-JP"
        case .chinese: return "zh-CN"
        case .vietnamese: return "vi-VN"
        }
    }

    /// Labels on the panel the guest reads (in their own language).
    var facingPrompt: String {
        switch self {
        case .english: return "Please speak — I'll translate."
        case .japanese: return "どうぞお話しください。翻訳します。"
        case .chinese: return "请说话，我来为您翻译。"
        case .vietnamese: return "Mời nói — app sẽ dịch."
        }
    }

    var facingYouSaid: String {
        switch self {
        case .english: return "You said"
        case .japanese: return "あなたの言葉"
        case .chinese: return "您说的"
        case .vietnamese: return "Bạn nói"
        }
    }

    var facingTranslation: String {
        switch self {
        case .english: return "Translation"
        case .japanese: return "翻訳"
        case .chinese: return "翻译"
        case .vietnamese: return "Bản dịch"
        }
    }

    /// Which on-device recogniser listens to this language.
    var recognizerKind: RecognizerKind {
        switch self {
        case .english, .japanese, .chinese: return .speechTranscriber
        case .vietnamese: return .dictation
        }
    }

    /// Sentence end marks the recogniser may produce for this language.
    var sentenceTerminators: Set<Character> {
        switch self {
        case .japanese, .chinese: return ["。", "！", "？", "!", "?", "."]
        default: return [".", "!", "?"]
        }
    }
}

/// The on-device engine that turns one side's speech into text.
enum RecognizerKind: String, Codable, Sendable {
    /// `SpeechAnalyzer` + `SpeechTranscriber` (en/ja/zh; fastest, no time limit).
    case speechTranscriber
    /// `SpeechAnalyzer` + `DictationTranscriber`, falling back to on-device
    /// `SFSpeechRecognizer`. Needed for Vietnamese (step 2).
    case dictation
}

/// One direction of translation.
struct LanguagePair: Hashable, Codable, Sendable {
    var source: ConversationLanguage
    var target: ConversationLanguage

    var reversed: LanguagePair { LanguagePair(source: target, target: source) }
    var label: String { "\(source.shortName) → \(target.shortName)" }
}

/// Who is speaking. Step 1 only uses `.guest`; step 2 adds `.me` with the reversed pair.
enum ConversationSpeaker: String, Codable, Sendable {
    /// The other person (speaks English / Japanese / Chinese).
    case guest
    /// The phone's owner (speaks Vietnamese) — step 2.
    case me
}

/// One person in the conversation: what they speak and which recogniser hears them.
struct ConversationSide: Hashable, Codable, Sendable {
    var speaker: ConversationSpeaker
    var pair: LanguagePair
    var recognizer: RecognizerKind { pair.source.recognizerKind }

    static func guest(_ language: ConversationLanguage) -> ConversationSide {
        ConversationSide(speaker: .guest, pair: LanguagePair(source: language, target: .vietnamese))
    }

    /// Step 2: the owner answers in Vietnamese, translated into the guest's language.
    static func me(answering guest: ConversationLanguage) -> ConversationSide {
        ConversationSide(speaker: .me, pair: LanguagePair(source: .vietnamese, target: guest))
    }
}
