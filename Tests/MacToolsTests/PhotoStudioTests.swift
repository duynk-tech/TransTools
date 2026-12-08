import XCTest
import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import MacTools
@testable import SharedCore

final class PhotoStudioTests: XCTestCase {
    private let size = CGSize(width: 64, height: 64)

    /// A flat colour image.
    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, width: Int = 64, height: Int = 64) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func rendered(_ image: CGImage, _ photo: PhotoEdits, key: String = UUID().uuidString) -> CGImage {
        var look = ImageLook()
        look.photo = photo
        return ImageRenderPipeline.base(original: image, pointSize: CGSize(width: image.width, height: image.height),
                                        look: look, maskKey: key, computeMasks: false)
            .cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }

    /// Colour at a top-left based pixel.
    private func color(_ image: CGImage, _ x: Int, _ y: Int) -> NSColor {
        NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    }

    private func brightness(_ c: NSColor) -> CGFloat { (c.redComponent + c.greenComponent + c.blueComponent) / 3 }

    /// Grey level of a mask at a top-left based point.
    private func maskValue(_ mask: CIImage, _ x: Int, _ y: Int, extent: CGRect) -> CGFloat {
        let cg = CIContext().createCGImage(mask, from: extent)!
        return color(cg, x, y).redComponent
    }

    // MARK: Adjustments

    func testDefaultEditsLeaveTheImageAlone() {
        XCTAssertTrue(PhotoEdits().isDefault)
        XCTAssertFalse(PhotoEdits().needsSubjectMask)
        let grey = solid(0.5, 0.5, 0.5)
        var photo = PhotoEdits()
        photo.adjust.exposure = 0
        let out = rendered(grey, photo)
        XCTAssertEqual(brightness(color(out, 32, 32)), brightness(color(grey, 32, 32)), accuracy: 0.01)
    }

    func testAdjustmentsMovePixelsTheRightWay() {
        let grey = solid(0.5, 0.5, 0.5)
        let start = brightness(color(grey, 32, 32))

        var photo = PhotoEdits()
        photo.adjust.exposure = 1
        XCTAssertGreaterThan(brightness(color(rendered(grey, photo), 32, 32)), start + 0.1, "exposure brightens")

        photo = PhotoEdits()
        photo.adjust.exposure = -1
        XCTAssertLessThan(brightness(color(rendered(grey, photo), 32, 32)), start - 0.1, "negative exposure darkens")

        photo = PhotoEdits()
        photo.adjust.temperature = 80
        let warm = color(rendered(grey, photo), 32, 32)
        XCTAssertGreaterThan(warm.redComponent, warm.blueComponent + 0.03, "warmer is redder than bluer")

        photo = PhotoEdits()
        photo.adjust.saturation = -1
        let flat = color(rendered(solid(0.8, 0.3, 0.2), photo), 32, 32)
        XCTAssertEqual(flat.redComponent, flat.blueComponent, accuracy: 0.03, "no saturation is grey")
    }

    func testCurvesAndColourBandsGoThroughTheLookupTable() {
        var photo = PhotoEdits()
        photo.curves.rgb = [0, 0.35, 0.7, 0.88, 1]
        XCTAssertTrue(photo.hasLUT)
        let grey = solid(0.5, 0.5, 0.5)
        XCTAssertGreaterThan(brightness(color(rendered(grey, photo), 32, 32)), brightness(color(grey, 32, 32)) + 0.1, "lifting the midpoint brightens mid grey")

        photo = PhotoEdits()
        photo.hsl[HSLColor.red.rawValue].saturation = -1
        let red = color(rendered(solid(0.85, 0.1, 0.1), photo), 32, 32)
        XCTAssertLessThan(red.redComponent - red.greenComponent, 0.4, "desaturating the red band greys red")
        let blue = color(rendered(solid(0.1, 0.2, 0.85), photo), 32, 32)
        XCTAssertGreaterThan(blue.blueComponent - blue.redComponent, 0.5, "other colours are untouched")
    }

    func testPresetStrengthBlendsWithTheOriginal() {
        let image = solid(0.6, 0.45, 0.3)
        var photo = PhotoEdits()
        photo.preset = "bw"
        photo.presetAmount = 1
        let full = color(rendered(image, photo), 32, 32)
        XCTAssertEqual(full.redComponent, full.blueComponent, accuracy: 0.04, "black and white")

        photo.presetAmount = 0
        let none = color(rendered(image, photo), 32, 32)
        XCTAssertEqual(none.redComponent, color(image, 32, 32).redComponent, accuracy: 0.02)
        XCTAssertEqual(none.blueComponent, color(image, 32, 32).blueComponent, accuracy: 0.02)
        XCTAssertEqual(PhotoPreset.all.count, Set(PhotoPreset.all.map(\.key)).count, "preset keys are unique")
    }

    // MARK: Masks

    func testLinearRadialAndBrushMasksCoverTheRightPlaces() throws {
        let extent = CGRect(origin: .zero, size: size)

        var linear = LocalAdjustment(kind: .linear)
        linear.start = CGPoint(x: 0.5, y: 0)
        linear.end = CGPoint(x: 0.5, y: 1)
        let gradient = try XCTUnwrap(MaskRenderer.mask(for: linear, extent: extent, source: nil))
        let top = maskValue(gradient, 32, 1, extent: extent), middle = maskValue(gradient, 32, 32, extent: extent)
        let bottom = maskValue(gradient, 32, 62, extent: extent)
        XCTAssertGreaterThan(top, 0.9, "full effect at the start (top)")
        XCTAssertGreaterThan(top, middle)
        XCTAssertGreaterThan(middle, bottom)
        XCTAssertLessThan(bottom, 0.3, "fading to none at the end (bottom)")

        var radial = LocalAdjustment(kind: .radial)
        radial.center = CGPoint(x: 0.5, y: 0.5)
        radial.radius = 0.3
        radial.feather = 0.2
        let circle = try XCTUnwrap(MaskRenderer.mask(for: radial, extent: extent, source: nil))
        XCTAssertGreaterThan(maskValue(circle, 32, 32, extent: extent), 0.9)
        XCTAssertLessThan(maskValue(circle, 2, 2, extent: extent), 0.1)
        radial.invert = true
        let inverted = try XCTUnwrap(MaskRenderer.mask(for: radial, extent: extent, source: nil))
        XCTAssertLessThan(maskValue(inverted, 32, 32, extent: extent), 0.1)

        var brush = LocalAdjustment(kind: .brush)
        brush.feather = 0
        brush.strokes = [BrushStroke(points: [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.3, y: 0.2)], radius: 0.06)]
        let painted = try XCTUnwrap(MaskRenderer.mask(for: brush, extent: extent, source: nil))
        XCTAssertGreaterThan(maskValue(painted, 16, 13, extent: extent), 0.9, "painted near the top-left")
        XCTAssertLessThan(maskValue(painted, 50, 50, extent: extent), 0.1)
    }

    func testLocalAdjustmentOnlyChangesItsRegion() {
        var radial = LocalAdjustment(kind: .radial)
        radial.center = CGPoint(x: 0.5, y: 0.5)
        radial.radius = 0.25
        radial.feather = 0.1
        radial.adjust.exposure = 1.5
        var photo = PhotoEdits()
        photo.masks = [radial]
        let grey = solid(0.4, 0.4, 0.4)
        let out = rendered(grey, photo)
        XCTAssertEqual(out.colorSpace?.name, CGColorSpace.sRGB, "the original's colour space is kept")
        XCTAssertGreaterThan(brightness(color(out, 32, 32)), brightness(color(grey, 32, 32)) + 0.15, "centre brightened")
        XCTAssertEqual(brightness(color(out, 2, 2)), brightness(color(grey, 2, 2)), accuracy: 0.02, "corner untouched")
    }

    // MARK: Cutout

    /// A subject mask covering the left half, so cutouts run without Vision.
    private func leftHalfMask(key: String) {
        let mask = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 64))
            .composited(over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)))
        SmartMaskCache.shared.insert(mask, .subject, key: "\(key)-\(ImageLook().orientation)")
    }

    func testCutoutKeepsTheSubjectAndReplacesTheBackground() {
        let key = UUID().uuidString
        leftHalfMask(key: key)
        let image = solid(0.2, 0.5, 0.8)
        var photo = PhotoEdits()
        photo.cutout.enabled = true
        photo.cutout.feather = 0
        XCTAssertTrue(photo.needsSubjectMask)

        let transparent = rendered(image, photo, key: key)
        XCTAssertGreaterThan(color(transparent, 8, 32).alphaComponent, 0.95, "subject kept")
        XCTAssertLessThan(color(transparent, 56, 32).alphaComponent, 0.05, "background removed")

        photo.cutout.background = .color
        photo.cutout.colorHex = "#FF0000"
        let filled = rendered(image, photo, key: key)
        let back = color(filled, 56, 32)
        XCTAssertGreaterThan(back.redComponent, 0.9)
        XCTAssertLessThan(back.blueComponent, 0.1, "background is the chosen colour")
        XCTAssertGreaterThan(color(filled, 8, 32).blueComponent, 0.7, "subject keeps its colour")

        photo.cutout.background = .transparent
        photo.cutout.strokes = [BrushStroke(points: [CGPoint(x: 0.85, y: 0.5)], radius: 0.08)]
        let refined = rendered(image, photo, key: key)
        XCTAssertGreaterThan(color(refined, 54, 32).alphaComponent, 0.9, "a brush stroke adds back to the subject")
    }

    func testSmartMaskWithoutVisionResultLeavesImageUnchanged() {
        var photo = PhotoEdits()
        var subject = LocalAdjustment(kind: .subject)
        subject.adjust.exposure = 2
        photo.masks = [subject]
        let grey = solid(0.4, 0.4, 0.4)
        // No cached mask and computeMasks off: the preview skips the region instead of blocking.
        XCTAssertEqual(brightness(color(rendered(grey, photo), 32, 32)), brightness(color(grey, 32, 32)), accuracy: 0.02)
    }

    // MARK: Saved data

    func testOlderEditsStillDecode() throws {
        let old = #"{"annotations":[],"look":{"filter":"none","brightness":0.1,"orientation":[1,0,0,1]}}"#
        let edits = try JSONDecoder().decode(ScreenshotEdits.self, from: Data(old.utf8))
        XCTAssertEqual(edits.look.brightness, 0.1, accuracy: 0.0001)
        XCTAssertTrue(edits.look.photo.isDefault)

        let partial = #"{"adjust":{"exposure":0.5},"cutout":{"enabled":true},"masks":[{"kind":"radial"}]}"#
        let photo = try JSONDecoder().decode(PhotoEdits.self, from: Data(partial.utf8))
        XCTAssertEqual(photo.adjust.exposure, 0.5)
        XCTAssertTrue(photo.cutout.enabled)
        XCTAssertEqual(photo.cutout.background, .transparent)
        XCTAssertEqual(photo.masks.first?.kind, .radial)
        XCTAssertEqual(photo.curves, ToneCurves())

        var full = PhotoEdits()
        full.adjust.vibrance = 0.3
        full.masks = [LocalAdjustment(kind: .brush)]
        full.preset = "golden"
        let roundTrip = try JSONDecoder().decode(PhotoEdits.self, from: JSONEncoder().encode(full))
        XCTAssertEqual(roundTrip, full)
    }

    func testUserPresetsSaveAndLoad() {
        let saved = UserPresetStore.load()
        defer { UserPresetStore.save(saved) }
        var adjust = PhotoAdjust()
        adjust.temperature = 20
        let preset = UserPhotoPreset(name: "Ấm", adjust: adjust, curves: ToneCurves(), hsl: PhotoEdits().hsl)
        UserPresetStore.save([preset])
        XCTAssertEqual(UserPresetStore.load(), [preset])
    }

    func testImportedPhotosAreUprightFromExif() throws {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, solid(0.3, 0.6, 0.9, width: 40, height: 20),
                                   [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data, nil))
        let (image, pointSize) = try XCTUnwrap(ScreenshotLibrary.upright(source))
        XCTAssertEqual(image.width, 20, "orientation 6 turns a landscape file upright")
        XCTAssertEqual(image.height, 40)
        XCTAssertEqual(pointSize, CGSize(width: 20, height: 40))
    }

}
