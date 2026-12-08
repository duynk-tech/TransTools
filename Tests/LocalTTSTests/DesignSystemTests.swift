import XCTest
@testable import TransTools
@testable import SharedCore

final class DesignSystemTests: XCTestCase {
    func testLegacyHeightsSnapToThreeStandardSizes() {
        // Every height used in the code base before the clean-up lands on 28 / 32 / 36.
        let expected: [CGFloat: CGFloat] = [22: 28, 24: 28, 26: 28, 28: 28, 30: 32, 32: 32, 34: 32, 36: 36, 38: 36, 40: 36]
        for (legacy, standard) in expected {
            XCTAssertEqual(TransToolsControlSize.snapped(legacy).height, standard, "height \(legacy)")
        }
        XCTAssertEqual(Set(TransToolsControlSize.allCases.map(\.height)), [28, 32, 36])
    }

    func testDefaultButtonIsRegular() {
        XCTAssertEqual(TransToolsActionButtonStyle().height, TransToolsControlSize.regular.height)
        XCTAssertEqual(TransToolsPanelQuickActionButtonStyle(height: 30).height, 32)
        XCTAssertEqual(TransToolsPanelQuickActionButtonStyle(height: 22).height, 28)
    }
}

/// FR-018, SC-007: every Meeting/subtitle text and background pair reaches 4.5:1.
final class ContrastTests: XCTestCase {
    func testContrastCheckerMatchesWCAG() {
        XCTAssertEqual(ContrastChecker.ratio(.black, .white), 21, accuracy: 0.01)
        XCTAssertEqual(ContrastChecker.ratio(.white, .white), 1, accuracy: 1e-9)
        XCTAssertEqual(ContrastChecker.ratio(.init(118, 118, 118), .white), 4.54, accuracy: 0.01)
        XCTAssertFalse(ContrastChecker.passes(.init(130, 130, 130), on: .white))
    }

    func testStatusAndStreamColorsReadOnEverySurface() {
        for status in TransToolsStatusColor.allCases {
            for surface in TransToolsSurface.light {
                let ratio = ContrastChecker.ratio(status.tokens.light, surface)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(status) light on \(surface)")
                // Labels sit on a tint of their own colour.
                let tint = status.tokens.light.over(surface, alpha: TransToolsStatusColor.tintOpacity)
                XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(status.tokens.light, tint), 4.5, "\(status) light on tint")
            }
            for surface in TransToolsSurface.dark {
                XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(status.tokens.dark, surface), 4.5, "\(status) dark on \(surface)")
                let tint = status.tokens.dark.over(surface, alpha: TransToolsStatusColor.tintOpacity)
                XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(status.tokens.dark, tint), 4.5, "\(status) dark on tint")
            }
        }
    }

    func testTwoStreamsAreDistinguishableByColor() {
        let partner = TransToolsStatusColor.streamPartner.tokens, me = TransToolsStatusColor.streamMe.tokens
        XCTAssertNotEqual(partner.light, me.light)
        XCTAssertNotEqual(partner.dark, me.dark)
    }

    func testWhiteLabelOnToolbarPrimaryAction() {
        for fill in [TransToolsSurface.primaryActionFill, TransToolsSurface.stopActionFill] {
            XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(.white, fill.light), 4.5)
            XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(.white, fill.dark), 4.5)
        }
    }

    /// T072 (FR-017b): text on glass panels stays readable over any wallpaper.
    func testGlassTextOverWorstCaseWallpaper() {
        for dark in [false, true] {
            let worst = TransToolsSurface.glassWorstCase(dark: dark)
            let best = dark ? TransToolsSurface.glassTint.dark.over(.black, alpha: TransToolsSurface.glassTintOpacityDark)
                            : TransToolsSurface.glassTint.light.over(.white, alpha: TransToolsSurface.glassTintOpacityLight)
            for token in [TransToolsSurface.glassText, TransToolsSurface.glassSecondaryText, TransToolsSurface.glassTertiaryText] {
                let ink = dark ? token.dark : token.light
                XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(ink, worst), 4.5, "dark=\(dark) worst \(ink)")
                XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(ink, best), 4.5, "dark=\(dark) best \(ink)")
            }
        }
    }

    /// Primary text keeps a wide margin (≥ 7:1, WCAG AAA) on the weakest glass.
    func testGlassPrimaryTextReachesAAA() {
        for dark in [false, true] {
            let ink = dark ? TransToolsSurface.glassText.dark : TransToolsSurface.glassText.light
            XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(ink, TransToolsSurface.glassWorstCase(dark: dark)), 7, "dark=\(dark)")
        }
    }

    /// Accessibility settings only ever make the tint thicker.
    func testGlassTintFollowsAccessibilitySettings() {
        for dark in [false, true] {
            let normal = TransToolsSurface.glassTintOpacity(dark: dark, increasedContrast: false, reduceTransparency: false)
            XCTAssertGreaterThan(TransToolsSurface.glassTintOpacity(dark: dark, increasedContrast: true, reduceTransparency: false), normal)
            XCTAssertEqual(TransToolsSurface.glassTintOpacity(dark: dark, increasedContrast: false, reduceTransparency: true), 1)
        }
    }

    func testSubtitleInkOnBoard() {
        let board = TransToolsSurface.subtitleBoard, ink = TransToolsSurface.subtitleInk
        XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(ink, board), 4.5)
        let secondary = ink.over(board, alpha: TransToolsSurface.subtitleSecondaryInkOpacity)
        XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(secondary, board), 4.5, "context and original lines")
        XCTAssertLessThan(ContrastChecker.ratio(ink.over(board, alpha: 0.55), board), 4.5,
                          "0.55 was the old context ink and is below the minimum")
    }

    func testSubtitleTextAtMinimumBackgroundOpacity() {
        // At 40% the board alone cannot guarantee contrast over an unknown desktop, so
        // subtitle text gets a solid halo of the board colour; the text is judged against it.
        let minimum = SubtitleDisplayPreferences.backgroundOpacityRange.lowerBound
        let board = TransToolsSurface.subtitleBoard, ink = TransToolsSurface.subtitleInk
        for backdrop in [TransToolsRGB.black, .white, .init(128, 128, 128), .init(20, 60, 160)] {
            let behind = board.over(backdrop, alpha: minimum)
            let halo = board // the halo is drawn opaque around every glyph
            XCTAssertGreaterThanOrEqual(ContrastChecker.ratio(ink, halo), 4.5)
            if ContrastChecker.ratio(ink, behind) < 4.5 {
                XCTAssertTrue(SubtitleTextHalo.isNeeded(backgroundOpacity: minimum), "backdrop \(backdrop)")
            }
        }
        XCTAssertFalse(SubtitleTextHalo.isNeeded(backgroundOpacity: 1))
    }
}

final class TypographyTests: XCTestCase {
    func testFiveSubtitleSteps() {
        XCTAssertEqual(TransToolsTypography.subtitleSizes.count, 5)
        XCTAssertEqual(TransToolsTypography.subtitleSize(step: -2), 15)
        XCTAssertEqual(TransToolsTypography.subtitleSize(step: 99), 28)
        XCTAssertEqual(TransToolsTypography.subtitleSizes, TransToolsTypography.subtitleSizes.sorted())
    }
}

final class FeatureColorTests: XCTestCase {
    func testWhiteGlyphsStayReadableOnEveryTile() {
        // WCAG contrast of white on the darkest stop must be at least 3:1 (large glyphs).
        for color in FeatureColor.allCases {
            let ratio = 1.05 / (color.darkStopLuminance + 0.05)
            XCTAssertGreaterThanOrEqual(ratio, 3.0, "\(color)")
        }
    }

    func testEveryDashboardTabHasItsOwnColour() {
        let tabs = (0...10).map { FeatureColor.forTab($0) }
        XCTAssertEqual(Set(tabs.map { "\($0)" }).count, tabs.count, "no two tabs share a colour")
    }
}
