import XCTest
import AppKit
@testable import MacTools
@testable import SharedCore

final class ImagePipelineTests: XCTestCase {
    /// 40×20 white image with a red 10×10 block in its top-left corner.
    private func makeImage() -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        ctx.setFillColor(NSColor.red.cgColor)
        ctx.fill(CGRect(x: 0, y: 10, width: 10, height: 10)) // CoreGraphics is bottom-left: this is the top-left block
        return ctx.makeImage()!
    }

    /// Colour at a top-left based pixel.
    private func color(_ image: CGImage, _ x: Int, _ y: Int) -> NSColor {
        NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    }

    private func isRed(_ c: NSColor) -> Bool { c.redComponent > 0.8 && c.greenComponent < 0.3 }

    func testRotationMovesPixelsAndAnnotationsTogether() throws {
        var look = ImageLook()
        look.orientation = look.oriented(by: ImageLook.rotateRight)
        let rotated = try XCTUnwrap(ImageRenderPipeline.orient(makeImage(), look: look))
        XCTAssertEqual(rotated.width, 20)
        XCTAssertEqual(rotated.height, 40)
        XCTAssertTrue(isRed(color(rotated, 15, 5)), "top-left block ends up top-right after turning clockwise")
        XCTAssertFalse(isRed(color(rotated, 5, 5)))

        // The same transform moves an annotation sitting on the block to the same place.
        let transform = ImageLook.transform(ImageLook.rotateRight, for: CGSize(width: 40, height: 20))
        let mark = AnnotationElement(tool: .rectangle, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 10, y: 10))
        XCTAssertEqual(mark.mapped(by: transform).box, CGRect(x: 10, y: 0, width: 10, height: 10))
    }

    func testFourTurnsAndDoubleFlipsReturnToStart() {
        var look = ImageLook()
        for _ in 0..<4 { look.orientation = look.oriented(by: ImageLook.rotateRight) }
        XCTAssertFalse(look.hasOrientation)
        look.orientation = look.oriented(by: ImageLook.flipHorizontal)
        XCTAssertTrue(look.hasOrientation)
        look.orientation = look.oriented(by: ImageLook.flipHorizontal)
        XCTAssertFalse(look.hasOrientation)
    }

    func testCropFrameAndOutputScaleSetTheExportSize() throws {
        let original = makeImage()
        var edits = ScreenshotEdits()
        edits.look.crop = CGRect(x: 0, y: 0, width: 10, height: 10)
        let cropped = try XCTUnwrap(ImageRenderPipeline.render(original: original, pointSize: CGSize(width: 40, height: 20), edits: edits))
        XCTAssertEqual(cropped.width, 10)
        XCTAssertTrue(isRed(color(cropped, 5, 5)), "the crop keeps the top-left block")

        edits.look.background = "ocean"
        edits.look.padding = 5
        edits.look.shadow = 0
        let framed = try XCTUnwrap(ImageRenderPipeline.render(original: original, pointSize: CGSize(width: 40, height: 20), edits: edits))
        XCTAssertEqual(framed.width, 20)
        XCTAssertEqual(framed.height, 20)
        XCTAssertTrue(isRed(color(framed, 10, 10)), "the image sits inside the padding")
        XCTAssertFalse(isRed(color(framed, 1, 1)), "the padding shows the background")

        edits.look.outputScale = 2
        let doubled = try XCTUnwrap(ImageRenderPipeline.render(original: original, pointSize: CGSize(width: 40, height: 20), edits: edits))
        XCTAssertEqual(doubled.width, 40)
        XCTAssertEqual(ImageRenderPipeline.outputPixelSize(pointSize: CGSize(width: 40, height: 20), pixelsPerPoint: 1, look: edits.look),
                       CGSize(width: 40, height: 40))
    }

    func testFrameLayoutHonoursAspectAndWindowBar() {
        var look = ImageLook()
        look.background = "mint"
        look.padding = 10
        look.aspect = "16:9"
        look.windowChrome = true
        let layout = ImageFrameLayout(imageSize: CGSize(width: 100, height: 100), look: look)
        XCTAssertEqual(layout.canvas.width / layout.canvas.height, 16.0 / 9.0, accuracy: 0.001)
        let chrome = try? XCTUnwrap(layout.chrome)
        XCTAssertEqual(chrome?.maxY, layout.image.minY, "the window bar sits right above the image")
        XCTAssertEqual(layout.image.midX, layout.canvas.width / 2, accuracy: 0.001)

        XCTAssertEqual(ImageFrameLayout(imageSize: CGSize(width: 30, height: 20), look: ImageLook()).canvas, CGSize(width: 30, height: 20),
                       "no background and no window bar means no frame")
    }

    func testColorGradingChangesPixelsAndDefaultsDoNot() throws {
        var look = ImageLook()
        XCTAssertFalse(look.hasColor)
        look.filter = "mono"
        let mono = ImageRenderPipeline.base(original: makeImage(), pointSize: CGSize(width: 40, height: 20), look: look)
        let pixel = color(try XCTUnwrap(mono.cgImage(forProposedRect: nil, context: nil, hints: nil)), 5, 5)
        XCTAssertEqual(pixel.redComponent, pixel.greenComponent, accuracy: 0.05, "mono removes the red")
    }

    func testOlderEditsWithoutLookDecodeAsUnedited() throws {
        let edits = try JSONDecoder().decode(ScreenshotEdits.self, from: Data("{\"annotations\":[]}".utf8))
        XCTAssertTrue(edits.look.isDefault)
        XCTAssertTrue(edits.isEmpty)
        let look = try JSONDecoder().decode(ImageLook.self, from: Data("{\"background\":\"rose\"}".utf8))
        XCTAssertEqual(look.background, "rose")
        XCTAssertEqual(look.padding, ImageLook().padding)
    }
}
