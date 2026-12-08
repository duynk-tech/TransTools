import XCTest
import AppKit
import CoreImage
@testable import MacTools
@testable import SharedCore

final class SmartEditTests: XCTestCase {
    /// 40×40 pixels with a value per pixel from `shade(x, y)` (r, g, b), top row first.
    private func pixels(_ shade: (Int, Int) -> (CGFloat, CGFloat, CGFloat)) -> Pixels {
        let w = 40, h = 40
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for y in 0..<h {
            for x in 0..<w {
                let (r, g, b) = shade(x, y)
                ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
                ctx.fill(CGRect(x: x, y: h - 1 - y, width: 1, height: 1))
            }
        }
        return Pixels(ctx.makeImage()!)!
    }

    /// Importance 1 in the centre square (the "subject"), low elsewhere.
    private var centreImportance: [Double] {
        (0..<1600).map { i in let x = i % 40, y = i / 40; return (12..<28).contains(x) && (12..<28).contains(y) ? 1 : 0.1 }
    }

    func testBacklitSubjectIsLiftedNotTheBrightBackground() throws {
        let p = pixels { x, y in (12..<28).contains(x) && (12..<28).contains(y) ? (0.12, 0.11, 0.1) : (0.85, 0.88, 0.92) }
        let analysis = ContextShadows.analyze(p, importance: centreImportance)
        XCTAssertTrue(analysis.backlit)
        XCTAssertNotNil(analysis.mask)
        let steps = SmartEditPlanner.darkAreaSteps(analysis, night: false)
        let lift = try XCTUnwrap(steps.first { $0.id == "dark-lift" })
        XCTAssertEqual(lift.region, .darkAreas)
        XCTAssertGreaterThan(lift.adjust.exposure, 0.3)

        var insights = PhotoInsights(); insights.meanLuma = 0.7; insights.meanSaturation = 0.3; insights.lumaSpread = 0.3
        let plan = SmartEditPlanner.rulesPlan(insights: insights, shadows: analysis)
        let tone = plan.steps.first { $0.id == "tone" }?.adjust ?? PhotoAdjust()
        XCTAssertLessThanOrEqual(tone.exposure, 0.1, "the whole photo is not pushed up for a backlit subject")
    }

    func testLowKeyKeepsTheDarkBackground() {
        // Dark frame with a lit subject: dark on purpose.
        let p = pixels { x, y in (14..<26).contains(x) && (14..<26).contains(y) ? (0.75, 0.6, 0.5) : (0.04, 0.04, 0.05) }
        let lit = (0..<1600).map { i -> Double in let x = i % 40, y = i / 40; return (14..<26).contains(x) && (14..<26).contains(y) ? 1 : 0.1 }
        let analysis = ContextShadows.analyze(p, importance: lit)
        XCTAssertFalse(analysis.backlit)
        XCTAssertTrue(analysis.lowKey)
        XCTAssertLessThan(analysis.importantDarkFraction, 0.05, "the dark is not where the eye goes")
        var insights = PhotoInsights(); insights.meanLuma = 0.15; insights.meanSaturation = 0.3
        let tone = SmartEditPlanner.rulesPlan(insights: insights, shadows: analysis).steps.first { $0.id == "tone" }?.adjust ?? PhotoAdjust()
        XCTAssertLessThanOrEqual(tone.exposure, 0, "a low-key photo is not brightened overall")
    }

    func testGreenShadowCastIsCountered() throws {
        let p = pixels { x, _ in x < 20 ? (0.08, 0.2, 0.08) : (0.7, 0.7, 0.7) }
        let analysis = ContextShadows.analyze(p, importance: [Double](repeating: 0.6, count: 1600))
        let cast = try XCTUnwrap(analysis.shadowCast)
        XCTAssertGreaterThan(cast[1], cast[0], "green shadows")
        let plan = SmartEditPlanner.rulesPlan(insights: PhotoInsights(), shadows: analysis)
        let fix = try XCTUnwrap(plan.steps.first { $0.id == "cast" })
        XCTAssertGreaterThan(fix.adjust.tint, 0, "push towards magenta to cancel green")
    }

    func testScreenshotsAreOnlySharpened() {
        var insights = PhotoInsights(); insights.scenes = [.document]; insights.meanLuma = 0.85; insights.meanSaturation = 0.05
        let plan = SmartEditPlanner.rulesPlan(insights: insights, shadows: ShadowAnalysis())
        XCTAssertTrue(plan.steps.allSatisfy { $0.region == nil })
        for step in plan.steps {
            XCTAssertEqual(step.adjust.vibrance, 0)
            XCTAssertEqual(step.adjust.temperature, 0)
            XCTAssertEqual(step.adjust.saturation, 0)
        }
    }

    func testModelAnswersAreClampedAndUnknownRegionsDropped() {
        var ai = AIPhotoPlanValues()
        ai.description = "Chân dung ngược sáng"; ai.intent = "Làm sáng mặt"; ai.darkAreas = "keepMood"
        ai.exposure = 5; ai.temperature = -400; ai.vibrance = .nan
        ai.regions = [.init(region: "faces", title: "Sáng mặt", reason: "", exposure: 2),
                      .init(region: "sky", title: "Trời", reason: "", saturation: 0.3),
                      .init(region: "nonsense", title: "?", reason: "", exposure: 0.3)]
        ai.preset = "warmFilm"; ai.presetAmount = 3
        var insights = PhotoInsights(); insights.faces = [CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.2)]
        let state = SmartEditPlanner.merge(ai: ai, source: .device, rules: SmartEditState(), insights: insights, shadows: ShadowAnalysis())
        let tone = state.steps.first { $0.id == "tone" }!.adjust
        XCTAssertEqual(tone.exposure, 0.8)
        XCTAssertEqual(tone.temperature, -35)
        XCTAssertEqual(tone.vibrance, 0, "not-a-number becomes neutral")
        XCTAssertEqual(state.steps.first { $0.region == .faces }?.adjust.exposure, 0.8)
        XCTAssertNil(state.steps.first { $0.region == .sky }, "no sky detected, so no sky step")
        XCTAssertEqual(state.presetAmount, 0.8)
        XCTAssertEqual(state.summary, "Chân dung ngược sáng")
        XCTAssertEqual(state.source, .device)
    }

    func testStrengthAndSwitchesShapeTheRenderedEdits() {
        var photo = PhotoEdits()
        var tone = PhotoAdjust(); tone.exposure = 0.6
        var face = PhotoAdjust(); face.exposure = 0.4
        photo.smartEdit = SmartEditState(steps: [SmartEditStep(id: "tone", title: "T", adjust: tone),
                                                 SmartEditStep(id: "faces", title: "F", region: .faces, adjust: face)])
        XCTAssertEqual(photo.effective.adjust.exposure, 0.6, accuracy: 0.0001)
        XCTAssertEqual(photo.effective.masks.map(\.kind), [.faces])
        XCTAssertEqual(photo.effective.masks.first?.id, photo.effective.masks.first?.id, "stable region id")

        photo.smartEdit?.strength = 0.5
        XCTAssertEqual(photo.effective.adjust.exposure, 0.3, accuracy: 0.0001)

        photo.smartEdit?.steps[1].enabled = false
        XCTAssertTrue(photo.effective.masks.isEmpty)

        photo.smartEdit?.strength = 0
        XCTAssertEqual(photo.effective, { var p = photo; return p }(), "0% leaves the photo as it was")
        XCTAssertEqual(photo.effective.adjust.exposure, 0)
    }

    func testSmartEditSurvivesSavingAndOldEditsStillOpen() throws {
        var photo = PhotoEdits()
        photo.smartEdit = SmartEditState(source: .cloud, summary: "Biển lúc hoàng hôn", steps: [SmartEditStep(id: "sky", title: "Trời", region: .sky)])
        let decoded = try JSONDecoder().decode(PhotoEdits.self, from: JSONEncoder().encode(photo))
        XCTAssertEqual(decoded.smartEdit?.summary, "Biển lúc hoàng hôn")
        XCTAssertEqual(decoded.smartEdit?.steps.first?.region, .sky)
        XCTAssertNil(try JSONDecoder().decode(PhotoEdits.self, from: Data("{}".utf8)).smartEdit)
    }
}
