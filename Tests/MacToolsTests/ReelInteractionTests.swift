import XCTest
import AppKit
import CoreImage
import CryptoKit
@testable import MacTools
@testable import SharedCore

final class ReelInteractionTests: XCTestCase {
    func testRotationBoundsStayInCanvasAtEveryCorner() {
        let canvas = CGSize(width: 1080, height: 1920)
        let size = CGSize(width: 380, height: 180)
        for degrees in [0.0, -90, -45, 45, 90, 180] {
            for x in [0.0, 1] { for y in [0.0, 1] {
                let centre = ReelTextGeometry.centre(x: x, y: y, size: size, degrees: degrees, canvas: canvas)
                let rotated = ReelTextGeometry.rotatedSize(size, degrees: degrees)
                XCTAssertGreaterThanOrEqual(centre.x - rotated.width / 2, -0.001)
                XCTAssertLessThanOrEqual(centre.x + rotated.width / 2, canvas.width + 0.001)
                XCTAssertGreaterThanOrEqual(centre.y - rotated.height / 2, -0.001)
                XCTAssertLessThanOrEqual(centre.y + rotated.height / 2, canvas.height + 0.001)
            } }
        }
    }
    func testPointerRotationWrapsAtPiAndScaleUsesRadius() {
        XCTAssertEqual(ReelTextGeometry.angle(from: CGPoint(x: -100, y: 1), to: CGPoint(x: -100, y: -1), around: .zero), 1.1459, accuracy: 0.01)
        XCTAssertEqual(ReelTextGeometry.scale(from: CGPoint(x: 20, y: 0), to: CGPoint(x: 40, y: 0), around: .zero), 2)
    }
    @MainActor func testLongGestureCommitsOneUndoAndCancellationDoesNotChangeProject() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var project = ReelProject()
        let text = ReelText(text: "Tiếng Việt có dấu", animation: ReelTextAnimation.none)
        project.texts = [text]
        let model = ReelEditorModel(project: project, store: ReelStore(root: root))
        model.beginTextGesture(text.id)
        for index in 0..<200 { model.updateText(text.id) { $0.rotation = Double(index) } }
        XCTAssertEqual(model.project.texts[0].rotation, 0)
        XCTAssertFalse(model.canUndo)
        model.commitTextGesture()
        XCTAssertEqual(model.project.texts[0].rotation, 199)
        model.undo()
        XCTAssertEqual(model.project.texts[0].rotation, 0)
        XCTAssertFalse(model.canUndo)
        model.redo()
        XCTAssertEqual(model.project.texts[0].rotation, 199)
        model.beginTextGesture(text.id)
        model.updateText(text.id) { $0.scale = 2 }
        model.cancelTextGesture()
        model.updateText(text.id) { $0.scale = 2.5 }
        model.commitTextGesture()
        XCTAssertEqual(model.project.texts[0].scale, 1)
    }
    func testCatalogueCoversThreeMoodsAndRejectsAlteredPayload() {
        XCTAssertEqual(Set(StudioMusicCatalog.tracks.map(\.category)), Set(["Piano", "Thư giãn", "Sôi động"]))
        for track in StudioMusicCatalog.tracks {
            XCTAssertEqual(track.license, "CC0 1.0")
            XCTAssertEqual(track.sha256.count, 64)
            XCTAssertEqual(track.source.scheme, "https")
            XCTAssertFalse(StudioMusicLibrary.validates(Data("wrong file".utf8), track: track))
        }
    }
    func testTextBitmapIsUprightAndProducesVietnameseVisualFixtures() throws {
        var text = ReelText(text: "F", style: "minimal", animation: ReelTextAnimation.none)
        text.bgStyle = .none
        let cg = try XCTUnwrap(ReelTextRenderer.cgImage(text, width: 1080))
        let fixtureFolder = URL(fileURLWithPath: "/tmp/trans-tools-reel-qa", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureFolder, withIntermediateDirectories: true)
        try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])).write(to: fixtureFolder.appendingPathComponent("orientation-F.png"))
        let bytes = try XCTUnwrap(cg.dataProvider?.data) as Data
        var rows = [Int](repeating: 0, count: cg.height)
        for y in 0..<cg.height { for x in 0..<cg.width {
            if bytes[y * cg.bytesPerRow + x * 4 + 3] > 200 { rows[y] += 1 }
        } }
        let nonempty = rows.indices.filter { rows[$0] > 1 }
        let first = try XCTUnwrap(nonempty.first), last = try XCTUnwrap(nonempty.last)
        let quarter = max(1, (last-first) / 4)
        let top = rows[first..<(first+quarter)].reduce(0,+)
        let bottom = rows[(last-quarter)...last].reduce(0,+)
        XCTAssertGreaterThan(top, bottom, "F's top bar must be above its stem; no vertical mirror")
        let folder = URL(fileURLWithPath: "/tmp/trans-tools-reel-qa", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        text.text = "Đà Lạt, Việt Nam\nẤm áp · Cảm ơn bạn 🌿"; text.iconSymbol = "mappin.circle.fill"
        let image = try XCTUnwrap(ReelTextRenderer.image(text, width: 1080))
        let context = CIContext()
        for degrees in [0.0, -90, -45, 45, 90, 180] {
            text.rotation = degrees
            let canvas = CGRect(x: 0, y: 0, width: 1080, height: 1920)
            let result = ReelRenderer.overlay(image, text: text, time: 1, canvas: canvas)
                .composited(over: CIImage(color: CIColor(red: 0.15, green: 0.15, blue: 0.15)).cropped(to: canvas))
            let rendered = try XCTUnwrap(context.createCGImage(result, from: canvas))
            let bitmap = NSBitmapImageRep(cgImage: rendered)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent("text-\(Int(degrees)).png"))
        }
    }

    func testPhotoTemplatesGenerateValidTimelineAndDraft() async throws {
        var project = ReelProject()
        for i in 0..<4 {
            var clip = ReelClip(kind: .photo, path: "/tmp/sample-\(i).jpg")
            clip.inPoint = 0
            clip.outPoint = 3.0
            project.clips.append(clip)
        }

        for template in ReelPhotoTemplate.allCases {
            let result = await ReelAutoDirector.buildPhotoTemplate(from: project, template: template, allowCloud: false)
            XCTAssertFalse(result.clips.isEmpty, "Template \(template) must retain clips")
            XCTAssertNotNil(result.aiSummary, "Template \(template) must have a summary")
            if let key = result.colorPreset { XCTAssertNotNil(PhotoPreset.preset(key), "Template \(template) must select a renderable look") }

            switch template {
            case .beatSync:
                XCTAssertEqual(result.colorPreset, "vivid")
                let dur = try XCTUnwrap(result.clips.first?.outputDuration)
                XCTAssertEqual(dur, 0.32, accuracy: 0.01)
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "hook")
            case .storyVlog:
                XCTAssertEqual(result.colorPreset, "warmFilm")
                let dur = try XCTUnwrap(result.clips.first?.outputDuration)
                XCTAssertEqual(dur, 2.4, accuracy: 0.01)
            case .cinematic:
                XCTAssertEqual(result.colorPreset, "cinematic")
                let dur = try XCTUnwrap(result.clips.first?.outputDuration)
                XCTAssertEqual(dur, 3.2, accuracy: 0.01)
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "cinema")
            case .travel:
                XCTAssertEqual(result.colorPreset, "vivid")
                let dur = try XCTUnwrap(result.clips.first?.outputDuration)
                XCTAssertEqual(dur, 2.0, accuracy: 0.01)
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "label")
            case .matchCut:
                XCTAssertEqual(result.colorPreset, "bright")
            case .photoDump:
                XCTAssertEqual(result.colorPreset, "bright")
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "label")
            case .retroVintage:
                XCTAssertEqual(result.colorPreset, "warmFilm")
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "caption")
            case .velocityBounce:
                XCTAssertEqual(result.colorPreset, "vivid")
                XCTAssertFalse(result.texts.isEmpty)
            case .beforeAfter:
                XCTAssertEqual(result.colorPreset, "vivid")
                XCTAssertFalse(result.texts.isEmpty)
            case .splitGrid:
                XCTAssertEqual(result.colorPreset, "bright")
                XCTAssertFalse(result.texts.isEmpty)
            case .magazineEditorial:
                XCTAssertEqual(result.colorPreset, "bright")
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.behindSubject, true)
            case .cyberNeon:
                XCTAssertEqual(result.colorPreset, "vivid")
                XCTAssertFalse(result.texts.isEmpty)
                XCTAssertEqual(result.texts.first?.style, "neon")
            case .familyParty, .kidsMoment, .birthdayCelebration, .glitchFlash, .zoomPunch, .natureChill, .foodCafe, .goldenHour:
                XCTAssertNotNil(result.colorPreset)
            }
        }
    }

    @MainActor func testAddOverlaySetsProperDurationAndSelectsLayer() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        var project = ReelProject()
        var clip = ReelClip(kind: .video, path: "/tmp/main.mp4")
        clip.inPoint = 0
        clip.outPoint = 20.0
        project.clips.append(clip)

        let model = ReelEditorModel(project: project, store: ReelStore(root: root))
        model.seek(to: 20.0) // At end of timeline

        let overlaySource = ReelClip(kind: .photo, path: "/tmp/overlay.jpg")
        model.addOverlay(overlaySource)

        XCTAssertEqual(model.project.overlays.count, 1)
        let overlay = try XCTUnwrap(model.project.overlays.first)
        XCTAssertGreaterThanOrEqual(overlay.clip.outputDuration, 1.5, "Overlay must not be clipped to 0.15s")
        XCTAssertLessThanOrEqual(overlay.start, 20.0 - 1.5, "Overlay start must be set within visible range")
        XCTAssertEqual(model.selectedLayer, overlay.id, "Overlay must be auto-selected")
        XCTAssertNil(model.selectedClip, "Clip selection must be cleared")
        XCTAssertTrue(model.exportMessage?.contains("✓ Đã thêm lớp phủ") == true)
    }

    @MainActor func testCollageAutoDetectsPlayheadClip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }

        var project = ReelProject()
        for i in 0..<3 {
            var c = ReelClip(kind: .photo, path: "/tmp/photo-\(i).jpg")
            c.inPoint = 0
            c.outPoint = 2.0
            project.clips.append(c)
        }

        let model = ReelEditorModel(project: project, store: ReelStore(root: root))
        model.selectedClip = nil // User has not selected any clip
        model.seek(to: 0.5)      // Playhead is over clip 0

        model.collageSelected(count: 2)

        XCTAssertEqual(model.project.overlays.count, 1, "Collage should succeed using playhead clip")
        XCTAssertTrue(model.exportMessage?.contains("✓ Đã ghép 2 ảnh") == true)
    }
}
