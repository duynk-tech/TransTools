import XCTest
import AppKit
import CoreImage
@testable import MacTools
@testable import SharedCore

final class PhotoAnalysisTests: XCTestCase {
    /// Top half sky blue, bottom half brown with a fine checker texture (ground, foliage).
    private func landscape(width: Int = 120, height: Int = 90, skyColor: (CGFloat, CGFloat, CGFloat) = (0.35, 0.6, 0.92)) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: skyColor.0, green: skyColor.1, blue: skyColor.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: height / 2, width: width, height: height / 2))   // CG origin is bottom-left: this is the top half
        for y in 0..<(height / 2) {
            for x in 0..<width {
                let light: CGFloat = (x + y).isMultiple(of: 2) ? 0.45 : 0.25
                ctx.setFillColor(CGColor(srgbRed: light, green: light * 0.75, blue: light * 0.45, alpha: 1))
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return ctx.makeImage()!
    }

    private func solid(_ v: CGFloat, width: Int = 80, height: Int = 60) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    /// Grey level at a top-left based point of a mask.
    private func value(_ mask: CIImage, _ x: Int, _ y: Int) -> CGFloat {
        let cg = ImageRenderPipeline.renderCGImage(mask, extent: mask.extent)!
        return NSBitmapImageRep(cgImage: cg).colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent
    }

    func testSkyMaskCoversTheSkyAndNotTheGround() throws {
        let sky = try XCTUnwrap(SkyMask.compute(landscape()))
        XCTAssertGreaterThan(value(sky.mask, 60, 8), 0.8, "top is sky")
        XCTAssertLessThan(value(sky.mask, 60, 80), 0.15, "textured ground is not")
        XCTAssertEqual(sky.fraction, 0.5, accuracy: 0.15)
    }

    func testBlueNotTouchingTheTopIsNotSky() {
        // Blue only in the lower half (a shirt, a car): not connected to the top edge.
        let ctx = CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.25, blue: 0.2, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.55, blue: 0.95, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 5, width: 40, height: 20))
        XCTAssertNil(SkyMask.compute(ctx.makeImage()!))
    }

    func testFaceMaskSitsOnTheFace() throws {
        let mask = try XCTUnwrap(FaceMask.make([CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.3)], size: CGSize(width: 100, height: 100)))
        XCTAssertGreaterThan(value(mask, 50, 35), 0.8, "centre of the face")
        XCTAssertLessThan(value(mask, 10, 90), 0.1, "far corner")
        XCTAssertNil(FaceMask.make([], size: CGSize(width: 10, height: 10)))
    }

    func testAutoEnhanceFixesDarkPhotosAndLeavesBalancedOnesAlone() {
        var dark = PhotoInsights()
        dark.meanLuma = 0.2; dark.shadowsClipped = 0.08; dark.meanSaturation = 0.15
        let fix = AutoEnhance.adjust(for: dark)
        XCTAssertGreaterThan(fix.exposure, 0.3)
        XCTAssertGreaterThan(fix.shadows, 0.2)
        XCTAssertGreaterThan(fix.vibrance, 0)

        var balanced = PhotoInsights()
        balanced.meanLuma = 0.48; balanced.lumaSpread = 0.25; balanced.meanSaturation = 0.4
        let none = AutoEnhance.adjust(for: balanced)
        XCTAssertEqual(none.exposure, 0)
        XCTAssertEqual(none.shadows, 0)
        XCTAssertEqual(none.vibrance, 0)

        var screenshot = PhotoInsights()
        screenshot.scenes = [.document]; screenshot.meanLuma = 0.85; screenshot.meanSaturation = 0.05
        let text = AutoEnhance.adjust(for: screenshot)
        XCTAssertEqual(text.vibrance, 0, "screenshots keep their colours")
        XCTAssertEqual(text.temperature, 0)
        XCTAssertGreaterThan(text.sharpness, 0)
    }

    func testScenesAndSuggestionsMatchWhatIsInThePhoto() {
        let scenes = PhotoInsights.scenes(from: [("sky", 0.8), ("foliage", 0.5), ("night_sky", 0.9), ("food", 0.1)])
        XCTAssertTrue(scenes.contains(.sky))
        XCTAssertTrue(scenes.contains(.plants))
        XCTAssertTrue(scenes.contains(.night))
        XCTAssertFalse(scenes.contains(.food), "below the confidence threshold")

        var landscape = PhotoInsights()
        landscape.skyFraction = 0.4; landscape.scenes = [.plants]
        let ids = SmartSuggestion.suggestions(for: landscape).map(\.id)
        XCTAssertTrue(ids.contains("sky-blue"))
        XCTAssertTrue(ids.contains("plants"))
        XCTAssertFalse(ids.contains("faces"), "no faces, no face suggestion")
        XCTAssertFalse(ids.contains("blur-background"))

        var portrait = PhotoInsights()
        portrait.faces = [CGRect(x: 0.4, y: 0.2, width: 0.2, height: 0.3)]; portrait.hasSubject = true
        XCTAssertEqual(Set(SmartSuggestion.suggestions(for: portrait).map(\.id)), ["faces", "blur-background", "pop-subject"])
        XCTAssertTrue(portrait.summary.contains("1 khuôn mặt"))
    }

    func testSuggestionsToggleTheirRegion() throws {
        var insights = PhotoInsights()
        insights.skyFraction = 0.4
        let sky = try XCTUnwrap(SmartSuggestion.suggestions(for: insights).first { $0.id == "sky-blue" })
        var photo = PhotoEdits()
        sky.toggle(&photo)
        XCTAssertEqual(photo.masks.map(\.kind), [.sky])
        XCTAssertTrue(sky.isApplied(photo))
        sky.toggle(&photo)
        XCTAssertTrue(photo.masks.isEmpty)
    }

    func testSkyRegionBrightensOnlyTheSky() {
        let image = landscape()
        let key = UUID().uuidString
        let small = ImageRenderPipeline.downscaled(image, maxSide: 320)
        let sky = SkyMask.compute(small)!
        SmartMaskCache.shared.insert(SmartMaskCache.scaled(sky.mask, to: CGRect(x: 0, y: 0, width: image.width, height: image.height)),
                                     .sky, key: "\(key)-\(ImageLook().orientation)")
        var look = ImageLook()
        var region = LocalAdjustment(kind: .sky)
        region.adjust.exposure = -1
        look.photo.masks = [region]
        let out = ImageRenderPipeline.base(original: image, pointSize: CGSize(width: image.width, height: image.height),
                                           look: look, maskKey: key, computeMasks: false)
            .cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let before = NSBitmapImageRep(cgImage: image), after = NSBitmapImageRep(cgImage: out)
        XCTAssertLessThan(after.colorAt(x: 60, y: 8)!.blueComponent, before.colorAt(x: 60, y: 8)!.blueComponent - 0.1, "sky darker")
        XCTAssertEqual(after.colorAt(x: 60, y: 80)!.redComponent, before.colorAt(x: 60, y: 80)!.redComponent, accuracy: 0.03, "ground untouched")
    }

    func testOlderEditsWithoutTheNewFieldsDecode() throws {
        let old = #"{"adjust":{"exposure":0.2},"masks":[{"kind":"radial"}]}"#
        let photo = try JSONDecoder().decode(PhotoEdits.self, from: Data(old.utf8))
        XCTAssertFalse(photo.autoEnhanced)
        XCTAssertEqual(photo.appliedSuggestions, [])
        XCTAssertEqual(photo.masks.first?.kind, .radial)
        let sky = #"{"kind":"sky"}"#
        XCTAssertEqual(try JSONDecoder().decode(LocalAdjustment.self, from: Data(sky.utf8)).kind, .sky)
    }

    func testDarkFlatImageAnalysisIsQuick() {
        // Vision classification on a plain image must not hang or crash.
        let insights = PhotoAnalyzer.analyze(solid(0.15), maskKey: UUID().uuidString)
        XCTAssertLessThan(insights.meanLuma, 0.25)
        XCTAssertFalse(insights.hasSky)
    }
}

final class SkyFalsePositiveTests: XCTestCase {
    func testWhiteBarsAreNotSkyUnlessOvercastIsAllowed() {
        // A light-grey title bar over darker content, like a screenshot.
        let ctx = CGContext(data: nil, width: 80, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.3, green: 0.3, blue: 0.32, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 80, height: 60))
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 45, width: 80, height: 15))
        let image = ctx.makeImage()!
        XCTAssertNil(SkyMask.compute(image, overcast: false))
        XCTAssertNotNil(SkyMask.compute(image, overcast: true))
    }
}
