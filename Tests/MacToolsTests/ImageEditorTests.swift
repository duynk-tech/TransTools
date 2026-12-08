import XCTest
import AppKit
@testable import MacTools
@testable import SharedCore

final class ImageEditorTests: XCTestCase {
    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, tool: AnnotationTool = .rectangle) -> AnnotationElement {
        AnnotationElement(tool: tool, startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + w, y: y + h), lineWidth: 4)
    }

    func testHitTestingFollowsTheVisibleShape() {
        let box = rect(10, 10, 100, 60)
        XCTAssertTrue(box.hitTest(CGPoint(x: 11, y: 40), tolerance: 4), "on the outline")
        XCTAssertFalse(box.hitTest(CGPoint(x: 60, y: 40), tolerance: 4), "an empty frame is click-through inside")
        var filled = box
        filled.filled = true
        XCTAssertTrue(filled.hitTest(CGPoint(x: 60, y: 40), tolerance: 4), "a filled frame is solid")

        let arrow = AnnotationElement(tool: .arrow, startPoint: .zero, endPoint: CGPoint(x: 100, y: 0), lineWidth: 4)
        XCTAssertTrue(arrow.hitTest(CGPoint(x: 50, y: 5), tolerance: 4))
        XCTAssertFalse(arrow.hitTest(CGPoint(x: 50, y: 20), tolerance: 4))

        let blur = rect(0, 0, 40, 40, tool: .blur)
        XCTAssertTrue(blur.hitTest(CGPoint(x: 20, y: 20), tolerance: 2), "cover tools are solid")

        // The topmost (last drawn) object wins.
        let under = rect(0, 0, 50, 50), over = rect(0, 0, 50, 50)
        XCTAssertEqual([under, over].topmost(at: CGPoint(x: 1, y: 25), tolerance: 4)?.id, over.id)
    }

    func testResizeFromCornerAndEdgeKeepsTheOppositeSide() {
        let box = rect(10, 10, 100, 60)
        let corner = box.resized(.box(4), to: CGPoint(x: 150, y: 120))
        XCTAssertEqual(corner.box, CGRect(x: 10, y: 10, width: 140, height: 110))
        let edge = box.resized(.box(7), to: CGPoint(x: 0, y: 999))
        XCTAssertEqual(edge.box, CGRect(x: 0, y: 10, width: 110, height: 60), "the left edge only moves x")
        let flipped = box.resized(.box(4), to: CGPoint(x: 0, y: 0))
        XCTAssertEqual(flipped.box, CGRect(x: 0, y: 0, width: 10, height: 10), "dragging past the corner normalises")
        let square = box.resized(.box(4), to: CGPoint(x: 150, y: 90), constrain: true)
        XCTAssertEqual(square.box.width, square.box.height)
    }

    func testFreehandScalesWithItsBounds() {
        var pen = AnnotationElement(tool: .pen, startPoint: .zero, endPoint: .zero, lineWidth: 2)
        pen.points = [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 30)]
        let before = pen.bounds
        let after = pen.resized(.box(4), to: CGPoint(x: before.maxX + before.width, y: before.maxY + before.height))
        XCTAssertEqual(after.points.count, 2)
        XCTAssertEqual(after.points[0].x, before.minX + (10 - before.minX) * 2, accuracy: 0.001)
    }

    func testLinesSnapTo45DegreesWithShift() {
        let snapped = AnnotationElement.snapped(CGPoint(x: 100, y: 8), from: .zero)
        XCTAssertEqual(snapped.y, 0, accuracy: 0.001)
        let diagonal = AnnotationElement.snapped(CGPoint(x: 100, y: 90), from: .zero)
        XCTAssertEqual(diagonal.x, diagonal.y, accuracy: 0.001)
        XCTAssertEqual(AnnotationElement.squared(CGPoint(x: -30, y: 10), from: .zero), CGPoint(x: -30, y: 30))
    }

    func testDeletingAStepRenumbersTheRest() {
        let steps = (1...4).map { AnnotationElement(tool: .stepCounter, startPoint: .zero, endPoint: .zero, stepNumber: $0) }
        let remaining = steps.filter { $0.stepNumber != 2 }.renumberedSteps()
        XCTAssertEqual(remaining.map(\.stepNumber), [1, 2, 3])
        XCTAssertEqual(remaining.nextStepNumber, 4)
    }

    func testHistoryCoalescesSliderDragsIntoOneStep() {
        var history = AnnotationHistory()
        let a = [rect(0, 0, 10, 10)]
        var b = a
        b[0].lineWidth = 8
        let now = Date()
        history.record([], now: now)
        history.record(a, coalescing: "width", now: now)
        history.record(b, coalescing: "width", now: now.addingTimeInterval(0.2))
        XCTAssertEqual(history.undo(from: b), a, "the whole drag undoes at once")
        XCTAssertEqual(history.undo(from: a), [])
        XCTAssertEqual(history.redo(from: []), a)
    }

    func testOlderSavedAnnotationsDecodeWithDefaults() throws {
        let json = """
        {"id":"\(UUID().uuidString)","tool":"text","startPoint":[1,2],"endPoint":[1,2],"points":[],
         "colorHex":"#3B82F6","lineWidth":4.5,"text":"Xin chào","stepNumber":1}
        """
        let element = try JSONDecoder().decode(AnnotationElement.self, from: Data(json.utf8))
        XCTAssertEqual(element.tool, .text)
        XCTAssertEqual(element.opacity, 1)
        XCTAssertNil(element.fontSize)
        XCTAssertTrue(element.textBackground, "old text keeps its label")
        XCTAssertEqual(element.resolvedFontSize, 4.5 * 3.2, accuracy: 0.01)
    }

    func testRendererCoversSpotlightAndBlurAreas() throws {
        let size = 60
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.setFillColor(NSColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size / 2, height: size))
        let base = NSImage(cgImage: context.makeImage()!, size: NSSize(width: size, height: size))

        func pixel(_ image: NSImage, _ x: Int, _ y: Int) -> NSColor {
            let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
            let sx = rep.pixelsWide / size
            return rep.colorAt(x: x * sx, y: y * sx)!.usingColorSpace(.deviceRGB)!
        }

        let spot = AnnotationElement(tool: .spotlight, startPoint: CGPoint(x: 40, y: 10), endPoint: CGPoint(x: 58, y: 50))
        let lit = AnnotationRenderer.renderCompositeImage(base: base, annotations: [spot])
        XCTAssertGreaterThan(pixel(lit, 50, 30).brightnessComponent, 0.95, "inside the spotlight stays bright")
        XCTAssertLessThan(pixel(lit, 35, 30).brightnessComponent, 0.6, "outside is dimmed")

        let blur = AnnotationElement(tool: .blur, startPoint: CGPoint(x: 20, y: 0), endPoint: CGPoint(x: 40, y: 60), lineWidth: 6)
        let blurred = AnnotationRenderer.renderCompositeImage(base: base, annotations: [blur])
        let edge = pixel(blurred, 30, 30).brightnessComponent
        XCTAssertGreaterThan(edge, 0.15, "the hard black/white edge is smeared")
        XCTAssertLessThan(edge, 0.85)
    }
}
