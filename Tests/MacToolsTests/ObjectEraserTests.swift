import XCTest
import AppKit
@testable import MacTools
@testable import SharedCore
@testable import SharedCore

final class ObjectEraserTests: XCTestCase {
    /// A flat colour image, optionally with a square dot (top-left based).
    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, width: Int = 128, height: Int = 96,
                       dot: CGRect? = nil, dotGrey: CGFloat = 0) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let dot {
            ctx.setFillColor(CGColor(srgbRed: dotGrey, green: dotGrey, blue: dotGrey, alpha: 1))
            ctx.fill(CGRect(x: dot.minX, y: CGFloat(height) - dot.maxY, width: dot.width, height: dot.height))
        }
        return ctx.makeImage()!
    }

    private func color(_ image: CGImage, _ x: Int, _ y: Int) -> NSColor {
        NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    }

    private func isRed(_ c: NSColor) -> Bool { c.redComponent > 0.8 && c.greenComponent < 0.2 }
    private func isGreen(_ c: NSColor) -> Bool { c.greenComponent > 0.8 && c.redComponent < 0.2 }

    private func boxMask(_ rect: CGRect, width: Int, height: Int) -> EraseMask {
        var values = [UInt8](repeating: 0, count: width * height)
        for y in Int(rect.minY)..<Int(rect.maxY) { for x in Int(rect.minX)..<Int(rect.maxX) { values[y * width + x] = 255 } }
        return EraseMask(width: width, height: height, values: values)
    }

    // MARK: Crop and blend

    func testContextRectIsSquareAroundTheMaskAndStaysInside() {
        let rect = ObjectEraser.contextRect(around: CGRect(x: 900, y: 10, width: 80, height: 40), imageWidth: 1000, imageHeight: 800)
        XCTAssertEqual(rect.width, 256)
        XCTAssertEqual(rect.height, 256)
        XCTAssertEqual(rect.maxX, 1000, "pushed back inside the right edge")
        XCTAssertEqual(rect.minY, 0)
        let big = ObjectEraser.contextRect(around: CGRect(x: 100, y: 100, width: 200, height: 100), imageWidth: 2000, imageHeight: 1500)
        XCTAssertEqual(big.width, 500, "about 2.5× the object")
        XCTAssertTrue(big.contains(CGRect(x: 100, y: 100, width: 200, height: 100)))
        let tiny = ObjectEraser.contextRect(around: CGRect(x: 10, y: 10, width: 5, height: 5), imageWidth: 120, imageHeight: 90)
        XCTAssertEqual(tiny.size, CGSize(width: 120, height: 90), "never larger than the image")
    }

    func testEraseFillsOnlyTheMaskedAreaOfItsCrop() throws {
        let image = solid(1, 0, 0, width: 400, height: 300)
        let mask = boxMask(CGRect(x: 180, y: 130, width: 30, height: 20), width: 400, height: 300)
        var modelSize: CGSize?
        let patch = try XCTUnwrap(ObjectEraser.erase(image: image, mask: mask, modelSide: 64) { crop, m in
            modelSize = CGSize(width: crop.width, height: crop.height)
            XCTAssertEqual(m.width, 64)
            XCTAssertNotNil(m.bounds)
            return self.solid(0, 1, 0, width: crop.width, height: crop.height)
        })
        XCTAssertEqual(modelSize, CGSize(width: 64, height: 64), "the fill sees the crop at the model size")
        XCTAssertTrue(patch.rect.contains(CGRect(x: 180, y: 130, width: 30, height: 20)))
        XCTAssertEqual(patch.image.width, Int(patch.rect.width))
        let centre = color(patch.image, Int(195 - patch.rect.minX), Int(140 - patch.rect.minY))
        XCTAssertTrue(isGreen(centre), "masked pixels come from the fill")
        XCTAssertTrue(isRed(color(patch.image, 2, 2)), "context pixels keep the original")
    }

    func testEmptyMaskErasesNothing() throws {
        let image = solid(1, 0, 0)
        let empty = EraseMask(width: 128, height: 96, values: [UInt8](repeating: 0, count: 128 * 96))
        XCTAssertNil(try ObjectEraser.erase(image: image, mask: empty) { crop, _ in crop })
    }

    func testQuickFillRemovesADarkDot() {
        let image = solid(1, 1, 1, width: 64, height: 64, dot: CGRect(x: 28, y: 28, width: 8, height: 8))
        XCTAssertLessThan(color(image, 32, 32).redComponent, 0.1)
        let filled = ObjectEraser.quickFill(image, boxMask(CGRect(x: 26, y: 26, width: 12, height: 12), width: 64, height: 64))
        XCTAssertGreaterThan(color(filled, 32, 32).redComponent, 0.9)
    }

    // MARK: Masks

    func testStrokeAndLassoRenderInTopLeftCoordinates() throws {
        let stroke = try XCTUnwrap(EraseInput.stroke([CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.5, y: 0.1)], radius: 0.05).render(width: 100, height: 100))
        XCTAssertEqual(stroke.values[10 * 100 + 30], 255, "on the line near the top")
        XCTAssertEqual(stroke.values[90 * 100 + 30], 0, "nothing at the bottom")
        let lasso = try XCTUnwrap(EraseInput.lasso([CGPoint(x: 0.6, y: 0.6), CGPoint(x: 0.9, y: 0.6), CGPoint(x: 0.9, y: 0.9), CGPoint(x: 0.6, y: 0.9)])
            .render(width: 100, height: 100))
        XCTAssertEqual(lasso.values[75 * 100 + 75], 255)
        XCTAssertEqual(lasso.values[20 * 100 + 75], 0)
        XCTAssertNil(EraseInput.lasso([CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]).render(width: 10, height: 10))
    }

    func testMaskImageScalesToTheFullPhoto() throws {
        let small = try XCTUnwrap(DistractionFinder.boxMask(CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), 20, 20))
        let full = try XCTUnwrap(EraseInput.mask(small).render(width: 200, height: 200))
        XCTAssertEqual(full.values[50 * 200 + 150], 255, "top-right quarter")
        XCTAssertEqual(full.values[150 * 200 + 50], 0)
        let bounds = try XCTUnwrap(full.bounds)
        XCTAssertEqual(bounds.minX, 100, accuracy: 2)
        XCTAssertEqual(bounds.maxY, 100, accuracy: 2)
    }

    // MARK: Layers

    private func layer(_ rect: CGRect, baseWidth: Int, key: String, grey: CGFloat? = nil) throws -> EraseLayer {
        let layer = EraseLayer(name: "Thử", rect: rect, baseWidth: baseWidth, orientation: [1, 0, 0, 1])
        let patch = grey.map { solid($0, $0, $0, width: Int(rect.width), height: Int(rect.height)) }
            ?? solid(0, 1, 0, width: Int(rect.width), height: Int(rect.height))
        try ErasePatchStore.save(patch, key: key, layer: layer.id)
        return layer
    }

    func testPatchIsSavedLoadedAndPlacedAtScale() throws {
        let key = UUID().uuidString
        let saved = try layer(CGRect(x: 40, y: 20, width: 20, height: 20), baseWidth: 128, key: key)
        XCTAssertTrue(FileManager.default.fileExists(atPath: ErasePatchStore.url(key: key, layer: saved.id).path))
        XCTAssertNotNil(ErasePatchStore.load(key: key, layer: saved.id))

        let out = ErasePatchStore.apply([saved], to: solid(1, 0, 0), key: key, orientation: [1, 0, 0, 1])
        XCTAssertTrue(isGreen(color(out, 50, 30)))
        XCTAssertTrue(isRed(color(out, 10, 80)))
        // A half-size preview gets the patch at half the position and size.
        let preview = ErasePatchStore.apply([saved], to: solid(1, 0, 0, width: 64, height: 48), key: key, orientation: [1, 0, 0, 1])
        XCTAssertTrue(isGreen(color(preview, 25, 15)))
        XCTAssertTrue(isRed(color(preview, 50, 15)))
    }

    func testDisabledOrOtherOrientationLayersAreSkipped() throws {
        let key = UUID().uuidString
        var saved = try layer(CGRect(x: 40, y: 20, width: 20, height: 20), baseWidth: 128, key: key)
        XCTAssertTrue(isRed(color(ErasePatchStore.apply([saved], to: solid(1, 0, 0), key: key, orientation: [0, 1, -1, 0]), 50, 30)))
        saved.enabled = false
        XCTAssertTrue(isRed(color(ErasePatchStore.apply([saved], to: solid(1, 0, 0), key: key, orientation: [1, 0, 0, 1]), 50, 30)))
        saved.enabled = true
        XCTAssertTrue(isGreen(color(ErasePatchStore.apply([saved], to: solid(1, 0, 0), key: key, orientation: [1, 0, 0, 1]), 50, 30)))
    }

    func testRemovalComesBeforeColourInThePipeline() throws {
        let key = UUID().uuidString
        let saved = try layer(CGRect(x: 40, y: 20, width: 20, height: 20), baseWidth: 128, key: key, grey: 0.3)
        var look = ImageLook()
        look.photo.erasures = [saved]
        func render() -> CGImage {
            ImageRenderPipeline.base(original: solid(1, 0, 0), pointSize: CGSize(width: 128, height: 96), look: look, maskKey: key, computeMasks: false)
                .cgImage(forProposedRect: nil, context: nil, hints: nil)!
        }
        let plain = color(render(), 50, 30)
        // Same read-back path for both, so only the pipeline is compared.
        let patchOnly = color(ErasePatchStore.apply([saved], to: solid(1, 0, 0), key: key, orientation: [1, 0, 0, 1]), 50, 30)
        XCTAssertEqual(plain.greenComponent, patchOnly.greenComponent, accuracy: 0.02, "no colour shift without adjustments")
        XCTAssertEqual(plain.redComponent, plain.greenComponent, accuracy: 0.02, "the patch replaced the red pixels")
        look.photo.adjust.exposure = 1
        let brighter = color(render(), 50, 30)
        XCTAssertGreaterThan(brighter.greenComponent, plain.greenComponent + 0.1, "the patch is graded with the rest of the photo")
    }

    func testRunErasesOnTheFullPhotoAndStacks() throws {
        let key = UUID().uuidString
        let original = solid(1, 1, 1, width: 200, height: 160, dot: CGRect(x: 40, y: 40, width: 6, height: 6))
        var look = ImageLook()
        let around = [CGPoint(x: 0.17, y: 0.22), CGPoint(x: 0.26, y: 0.22), CGPoint(x: 0.26, y: 0.32), CGPoint(x: 0.17, y: 0.32)]
        let layers = try EraseWork.run(original: original, look: look, maskKey: key, jobs: [EraseJob(input: .lasso(around), name: "Chấm")])
        XCTAssertEqual(layers.count, 1)
        XCTAssertEqual(layers[0].baseWidth, 200)
        look.photo.erasures = layers
        let cleaned = ImageRenderPipeline.cleaned(original, look: look, maskKey: key)
        XCTAssertGreaterThan(color(cleaned, 43, 43).redComponent, 0.8, "the dot is gone")
        look.photo.erasures[0].enabled = false
        XCTAssertLessThan(color(ImageRenderPipeline.cleaned(original, look: look, maskKey: key), 43, 43).redComponent, 0.2, "turning it off restores it")
    }

    // MARK: Saved edits

    func testOldEditsWithoutErasuresStillDecode() throws {
        var photo = PhotoEdits()
        photo.adjust.exposure = 0.5
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(photo)) as? [String: Any])
        json.removeValue(forKey: "erasures")
        let decoded = try JSONDecoder().decode(PhotoEdits.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.erasures, [])
        XCTAssertEqual(decoded.adjust.exposure, 0.5)

        photo.erasures = [EraseLayer(name: "Người", rect: CGRect(x: 1, y: 2, width: 3, height: 4), baseWidth: 10, orientation: [1, 0, 0, 1], usedModel: false)]
        XCTAssertEqual(try JSONDecoder().decode(PhotoEdits.self, from: JSONEncoder().encode(photo)), photo)
    }

    // MARK: Suggestions

    private func candidate(_ id: Int, _ kind: Distraction.Kind = .person) -> Distraction {
        Distraction(id: id, kind: kind, title: "Ứng viên \(id)", box: CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1),
                    mask: DistractionFinder.boxMask(CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1), 10, 10)!)
    }

    @available(macOS 27.0, *)
    func testAIPickKeepsOnlyRealCandidatesAndTheirNames() {
        let all = [candidate(1), candidate(2, .object), candidate(3, .text)]
        let picked = DistractionAI.apply("1, 3, 9", names: "1=Người qua đường bên trái; 9=Bịa ra; 3 = Logo góc phải", to: all)
        XCTAssertEqual(picked.map(\.id), [1, 3])
        XCTAssertEqual(picked.map(\.title), ["Người qua đường bên trái", "Logo góc phải"])
        XCTAssertTrue(DistractionAI.apply("", names: "", to: all).isEmpty, "the model may decide nothing should go")
    }

    func testPlaceAndExtentDescribeWhereTheObjectIs() throws {
        XCTAssertEqual(DistractionFinder.place(CGRect(x: 0.02, y: 0.8, width: 0.1, height: 0.1)), "bên trái, phía dưới")
        XCTAssertEqual(DistractionFinder.place(CGRect(x: 0.45, y: 0.4, width: 0.1, height: 0.1)), "ở giữa")
        let mask = try XCTUnwrap(DistractionFinder.boxMask(CGRect(x: 0.5, y: 0.25, width: 0.25, height: 0.5), 40, 40))
        let (box, area) = try XCTUnwrap(DistractionFinder.extent(mask))
        XCTAssertEqual(box.minX, 0.5, accuracy: 0.03)
        XCTAssertEqual(box.minY, 0.25, accuracy: 0.03)
        XCTAssertEqual(area, 0.125, accuracy: 0.02)
    }

    func testPlainPhotoHasNoDistractions() {
        XCTAssertTrue(DistractionFinder.candidates(in: solid(0.4, 0.6, 0.8, width: 256, height: 192), isDocument: false).isEmpty)
    }
}
