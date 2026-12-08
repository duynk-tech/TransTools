import XCTest
@testable import TransTools

/// data-model.md `SubtitleDisplayPreferences` (FR-015) and the latency warning (FR-016).
final class SubtitlePreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "SubtitlePreferencesTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testDefaultsMatchDataModel() {
        let prefs = SubtitleDisplayPreferences.load(from: defaults)
        XCTAssertEqual(prefs.fontStep, 1)
        XCTAssertEqual(prefs.fontSize, 18)
        XCTAssertEqual(prefs.backgroundOpacity, 1)
        XCTAssertEqual(prefs.mode, .bilingual)
        XCTAssertEqual(prefs.position, .bottom)
        XCTAssertFalse(prefs.hideFromScreenSharing)
        XCTAssertTrue(prefs.earlyTranslation)
    }

    func testEarlyTranslationTurnsOnOnceForExistingInstalls() {
        // An older launch stored the previous default (off) by itself.
        defaults.set(false, forKey: SubtitleDisplayPreferences.Key.earlyTranslation)
        SubtitleDisplayPreferences.migrate(defaults)
        XCTAssertTrue(SubtitleDisplayPreferences.load(from: defaults).earlyTranslation)
        // Turning it off afterwards is kept across later launches.
        defaults.set(false, forKey: SubtitleDisplayPreferences.Key.earlyTranslation)
        SubtitleDisplayPreferences.migrate(defaults)
        XCTAssertFalse(SubtitleDisplayPreferences.load(from: defaults).earlyTranslation)
    }

    func testValuesClampToTheirRanges() {
        var prefs = SubtitleDisplayPreferences()
        prefs.fontStep = 9
        prefs.backgroundOpacity = 0.1
        prefs.contextSentences = -3
        let clamped = prefs.clamped()
        XCTAssertEqual(clamped.fontStep, 4)
        XCTAssertEqual(clamped.backgroundOpacity, 0.4)
        XCTAssertEqual(clamped.contextSentences, 0)
        prefs.fontStep = -1; prefs.backgroundOpacity = .nan; prefs.contextSentences = 5
        XCTAssertEqual(prefs.clamped().fontStep, 0)
        XCTAssertEqual(prefs.clamped().backgroundOpacity, 1)
        XCTAssertEqual(prefs.clamped().contextSentences, 2)
    }

    func testOutOfRangeStoredValuesAreClampedOnLoad() {
        defaults.set(12, forKey: SubtitleDisplayPreferences.Key.fontStep)
        defaults.set(0.05, forKey: SubtitleDisplayPreferences.Key.backgroundOpacity)
        let prefs = SubtitleDisplayPreferences.load(from: defaults)
        XCTAssertEqual(prefs.fontStep, 4)
        XCTAssertEqual(prefs.backgroundOpacity, 0.4)
    }

    func testLegacyKeysMigrateWithoutLosingValues() {
        defaults.set(24.0, forKey: "SubtitleFontSize")
        defaults.set("translationOnly", forKey: "SubtitleDisplayMode")
        defaults.set(false, forKey: "SubtitleHUDContext")
        defaults.set("top", forKey: "OverlayPlacement")
        defaults.set(true, forKey: "TransTools_EarlyTranslation")
        SubtitleDisplayPreferences.migrate(defaults)
        let prefs = SubtitleDisplayPreferences.load(from: defaults)
        XCTAssertEqual(prefs.fontStep, 3)
        XCTAssertEqual(prefs.fontSize, 24)
        XCTAssertEqual(prefs.mode, .translationOnly)
        XCTAssertEqual(prefs.contextSentences, 0)
        XCTAssertEqual(prefs.position, .top)
        XCTAssertTrue(prefs.earlyTranslation)
        // Old keys still hold the same choices for views that read them.
        XCTAssertEqual(defaults.double(forKey: "SubtitleFontSize"), 24)
        XCTAssertFalse(defaults.bool(forKey: "SubtitleHUDContext"))
    }

    func testLegacyFontSizesSnapToNearestStep() {
        XCTAssertEqual(SubtitleDisplayPreferences.fontStep(forLegacySize: 15), 0)
        XCTAssertEqual(SubtitleDisplayPreferences.fontStep(forLegacySize: 21), 2)
        XCTAssertEqual(SubtitleDisplayPreferences.fontStep(forLegacySize: 40), 4)
    }

    func testDraggedPanelMigratesToSavedPosition() {
        defaults.set(300.0, forKey: "OverlayWindowX")
        defaults.set(200.0, forKey: "OverlayWindowY")
        XCTAssertEqual(SubtitleDisplayPreferences.load(from: defaults).position, .saved)
    }

    func testSaveRoundTrips() {
        var prefs = SubtitleDisplayPreferences()
        prefs.fontStep = 4; prefs.backgroundOpacity = 0.6; prefs.mode = .originalOnly
        prefs.position = .saved; prefs.contextSentences = 2; prefs.hideFromScreenSharing = true
        prefs.save(to: defaults)
        XCTAssertEqual(SubtitleDisplayPreferences.load(from: defaults), prefs)
    }

    func testLatencyWarningHasHysteresis() {
        var warning = LatencyWarningState()
        warning.update(p50: 2.9); XCTAssertFalse(warning.isShown)
        warning.update(p50: 3.2); XCTAssertTrue(warning.isShown)
        warning.update(p50: 2.5); XCTAssertTrue(warning.isShown, "stays until below 2 s")
        warning.update(p50: nil); XCTAssertTrue(warning.isShown)
        warning.update(p50: 1.9); XCTAssertFalse(warning.isShown)
    }
}
