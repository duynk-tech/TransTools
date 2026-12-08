import Foundation
import SharedCore

/// How the floating subtitles look (data-model.md `SubtitleDisplayPreferences`, FR-015).
/// Stored in UserDefaults under the keys the views already read; older keys are migrated
/// once so no earlier choice is lost.
struct SubtitleDisplayPreferences: Equatable {
    enum Position: String, CaseIterable {
        case top, bottom
        /// Where the user last dragged the panel.
        case saved
    }

    enum Key {
        static let fontStep = "SubtitleFontStep"
        static let backgroundOpacity = "SubtitleBackgroundOpacity"
        static let mode = "SubtitleDisplayMode"
        static let position = "OverlayPlacement"
        static let contextSentences = "SubtitleContextSentences"
        static let hideFromScreenSharing = "SubtitleHideFromScreenSharing"
        static let earlyTranslation = "TransTools_EarlyTranslation"
        /// Set once the 2026-12-07 default change ("dịch sớm" on) has been applied.
        static let earlyTranslationDefaultOn = "TransTools_EarlyTranslationDefaultOn"
        // Earlier releases.
        static let legacyFontSize = "SubtitleFontSize"
        static let legacyContext = "SubtitleHUDContext"
        static let legacySavedX = "OverlayWindowX"
        static let legacySavedY = "OverlayWindowY"
    }

    static let fontStepRange = 0...4
    static let backgroundOpacityRange = 0.4...1.0
    static let contextSentencesRange = 0...2
    static let defaultFontStep = 1 // 18 pt, the earlier default

    var fontStep = defaultFontStep
    var backgroundOpacity = 1.0
    var mode: SubtitleDisplayMode = .bilingual
    var position: Position = .bottom
    var contextSentences = 1
    var hideFromScreenSharing = false
    var earlyTranslation = true

    var fontSize: CGFloat { TransToolsTypography.subtitleSize(step: fontStep) }

    /// Values forced into their ranges.
    func clamped() -> SubtitleDisplayPreferences {
        var copy = self
        copy.fontStep = Self.clampFontStep(fontStep)
        copy.backgroundOpacity = Self.clampOpacity(backgroundOpacity)
        copy.contextSentences = Self.clampContext(contextSentences)
        return copy
    }

    static func clampFontStep(_ value: Int) -> Int { min(fontStepRange.upperBound, max(fontStepRange.lowerBound, value)) }
    static func clampOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(backgroundOpacityRange.upperBound, max(backgroundOpacityRange.lowerBound, value))
    }
    static func clampContext(_ value: Int) -> Int { min(contextSentencesRange.upperBound, max(contextSentencesRange.lowerBound, value)) }

    /// Nearest font step for a size in points from the old size menu.
    static func fontStep(forLegacySize size: Double) -> Int {
        let sizes = TransToolsTypography.subtitleSizes.map(Double.init)
        return sizes.indices.min { abs(sizes[$0] - size) < abs(sizes[$1] - size) } ?? defaultFontStep
    }

    static func load(from defaults: UserDefaults = .standard) -> SubtitleDisplayPreferences {
        var prefs = SubtitleDisplayPreferences()
        if defaults.object(forKey: Key.fontStep) != nil {
            prefs.fontStep = defaults.integer(forKey: Key.fontStep)
        } else if defaults.object(forKey: Key.legacyFontSize) != nil {
            prefs.fontStep = fontStep(forLegacySize: defaults.double(forKey: Key.legacyFontSize))
        }
        if defaults.object(forKey: Key.backgroundOpacity) != nil {
            prefs.backgroundOpacity = defaults.double(forKey: Key.backgroundOpacity)
        }
        if let raw = defaults.string(forKey: Key.mode), let mode = SubtitleDisplayMode(rawValue: raw) {
            prefs.mode = mode
        }
        if let raw = defaults.string(forKey: Key.position), let position = Position(rawValue: raw) {
            prefs.position = position
        } else if defaults.double(forKey: Key.legacySavedX) > 50, defaults.double(forKey: Key.legacySavedY) > 50 {
            prefs.position = .saved
        }
        if defaults.object(forKey: Key.contextSentences) != nil {
            prefs.contextSentences = defaults.integer(forKey: Key.contextSentences)
        } else if defaults.object(forKey: Key.legacyContext) != nil {
            prefs.contextSentences = defaults.bool(forKey: Key.legacyContext) ? 1 : 0
        }
        prefs.hideFromScreenSharing = defaults.bool(forKey: Key.hideFromScreenSharing)
        if defaults.object(forKey: Key.earlyTranslation) != nil {
            prefs.earlyTranslation = defaults.bool(forKey: Key.earlyTranslation)
        }
        return prefs.clamped()
    }

    /// Writes every field, and the old keys that other views still read.
    func save(to defaults: UserDefaults = .standard) {
        let value = clamped()
        defaults.set(value.fontStep, forKey: Key.fontStep)
        defaults.set(Double(value.fontSize), forKey: Key.legacyFontSize)
        defaults.set(value.backgroundOpacity, forKey: Key.backgroundOpacity)
        defaults.set(value.mode.rawValue, forKey: Key.mode)
        defaults.set(value.position.rawValue, forKey: Key.position)
        defaults.set(value.contextSentences, forKey: Key.contextSentences)
        defaults.set(value.contextSentences > 0, forKey: Key.legacyContext)
        defaults.set(value.hideFromScreenSharing, forKey: Key.hideFromScreenSharing)
        defaults.set(value.earlyTranslation, forKey: Key.earlyTranslation)
    }

    /// "Dịch sớm" became on by default (FR-006, 2026-12-07). Earlier launches stored the old
    /// default (off) on their own through `migrate`, so that stored value is cleared once; a
    /// choice made after this runs is kept. Safe to call more than once.
    static func applyEarlyTranslationDefault(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Key.earlyTranslationDefaultOn) else { return }
        defaults.removeObject(forKey: Key.earlyTranslation)
        defaults.set(true, forKey: Key.earlyTranslationDefaultOn)
    }

    /// Run once at launch: fills the new keys from older ones and clamps stored values.
    static func migrate(_ defaults: UserDefaults = .standard) {
        applyEarlyTranslationDefault(defaults)
        load(from: defaults).save(to: defaults)
    }
}

/// FR-016 latency warning with hysteresis: shows when the recent p50 translation delay
/// passes 3 s and hides only once it falls below 2 s, so it does not flicker.
struct LatencyWarningState: Equatable {
    static let showAbove = 3.0
    static let hideBelow = 2.0

    private(set) var isShown = false

    mutating func update(p50: Double?) {
        guard let p50 else { return }
        if !isShown, p50 > Self.showAbove { isShown = true }
        else if isShown, p50 < Self.hideBelow { isShown = false }
    }
}

/// Below a fully opaque board, subtitle text gets a halo in the board colour so it keeps
/// 4.5:1 over any desktop (FR-018); `DesignSystemTests` checks the colours.
enum SubtitleTextHalo {
    static func isNeeded(backgroundOpacity: Double) -> Bool { backgroundOpacity < 0.999 }
}
