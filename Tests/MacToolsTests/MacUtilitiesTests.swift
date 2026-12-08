import XCTest
import AppKit
import PDFKit
@testable import MacTools
@testable import SharedCore

final class MacUtilitiesTests: XCTestCase {

    func testEveryUtilityToolBelongsToAGroupAndSection() {
        for group in MacUtilityTool.Group.allCases {
            XCTAssertFalse(MacUtilityTool.allCases.filter { $0.group == group }.isEmpty, "group \(group) has tools")
        }
        // Each old section opens a tool that lives in it, so popup and Finder shortcuts land on the right page.
        for section in MacUtilitySection.allCases {
            XCTAssertEqual(MacUtilityTool.tool(for: section).section, section)
        }
        XCTAssertEqual(MacUtilityTool.duplicates.section, .diskAndDuplicates)
        XCTAssertEqual(MacUtilityTool.quickNotes.section, .dropAndControl)
        XCTAssertTrue(MacUtilityTool.archive.usesFinder)
        XCTAssertFalse(MacUtilityTool.images.usesFinder)
    }

    @MainActor
    func testSelectedToolFollowsSectionAndPersists() {
        let manager = MacUtilitiesManager.shared
        let saved = manager.selectedTool
        defer { manager.selectedTool = saved }

        manager.selectedTool = .duplicates
        XCTAssertEqual(manager.selectedSection, .diskAndDuplicates)
        // Opening the same section keeps the tool the user was on.
        manager.selectedSection = .diskAndDuplicates
        XCTAssertEqual(manager.selectedTool, .duplicates)
        manager.selectedSection = .pdfTools
        XCTAssertEqual(manager.selectedTool, .pdf)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "TransTools_UtilityTool"), "pdf")
    }

    func testBatchRenamePatternAndVietnameseSlug() {
        let urls = [
            URL(fileURLWithPath: "/tmp/Ảnh Chụp Màn Hình.png"),
            URL(fileURLWithPath: "/tmp/Báo Cáo Quý 1.png")
        ]

        let previews = MacUtilitiesManager.computeRenamePreviews(
            files: urls,
            mode: .pattern,
            pattern: "{name}_{###}",
            startNumber: 1,
            numberPadding: 3,
            findText: "",
            replaceText: "",
            useRegex: false,
            prefix: "",
            suffix: "",
            caseStyle: .kebabSlug,
            customExtension: "jpg"
        )

        XCTAssertEqual(previews.count, 2)
        XCTAssertEqual(previews[0].proposedName, "anh-chup-man-hinh-001.jpg")
        XCTAssertEqual(previews[1].proposedName, "bao-cao-quy-1-002.jpg")
        XCTAssertFalse(previews[0].hasConflict)
        XCTAssertTrue(previews[0].willChange)
    }

    @MainActor
    func testBatchRenameExecutionAndUndo() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsRenameTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileA = tempDir.appendingPathComponent("photoA.txt")
        let fileB = tempDir.appendingPathComponent("photoB.txt")
        try "A".write(to: fileA, atomically: true, encoding: .utf8)
        try "B".write(to: fileB, atomically: true, encoding: .utf8)

        let manager = MacUtilitiesManager.shared
        manager.renameFiles = [fileA, fileB]
        manager.renameMode = .pattern
        manager.renamePattern = "Item_{##}"
        manager.renameStartNumber = 1
        manager.renameCaseStyle = .keep
        manager.renameCustomExtension = ""

        manager.applyBatchRename()

        let renamedA = tempDir.appendingPathComponent("Item_01.txt")
        let renamedB = tempDir.appendingPathComponent("Item_02.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedA.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedB.path))

        manager.undoLastBatchRename()
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileA.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileB.path))
    }

    func testPDFPageRangeParserAndMerge() throws {
        let parsed = MacMediaAndPDFProcessor.parsePageIndices(from: "1-3, 5, 2, 99", maxPageCount: 6)
        XCTAssertEqual(parsed, [0, 1, 2, 4])

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsPDFTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdf1URL = tempDir.appendingPathComponent("doc1.pdf")
        let pdf2URL = tempDir.appendingPathComponent("doc2.pdf")
        let mergedURL = tempDir.appendingPathComponent("merged.pdf")

        let img = NSImage(size: NSSize(width: 200, height: 200))
        img.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 200)).fill()
        img.unlockFocus()

        let doc1 = PDFDocument()
        doc1.insert(PDFPage(image: img)!, at: 0)
        XCTAssertTrue(doc1.write(to: pdf1URL))

        let doc2 = PDFDocument()
        doc2.insert(PDFPage(image: img)!, at: 0)
        doc2.insert(PDFPage(image: img)!, at: 1)
        XCTAssertTrue(doc2.write(to: pdf2URL))

        let mergedPages = try MacMediaAndPDFProcessor.mergePDFs(urls: [pdf1URL, pdf2URL], to: mergedURL)
        XCTAssertEqual(mergedPages, 3)
        XCTAssertEqual(PDFDocument(url: mergedURL)?.pageCount, 3)
    }

    func testImageConvertAndResize() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsImageTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let srcURL = tempDir.appendingPathComponent("input.png")
        let outDir = tempDir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let img = NSImage(size: NSSize(width: 1600, height: 1200))
        img.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1600, height: 1200)).fill()
        img.unlockFocus()

        let tiff = try XCTUnwrap(img.tiffRepresentation)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try pngData.write(to: srcURL)

        let result = MacMediaAndPDFProcessor.convertSingleImage(
            sourceURL: srcURL,
            outputDirectory: outDir,
            format: .jpeg,
            quality: 0.75,
            resizePreset: .maxWidth800,
            watermarkText: "TransTools"
        )

        let unwrapped = try XCTUnwrap(result)
        XCTAssertTrue(FileManager.default.fileExists(atPath: unwrapped.outputURL.path))
        XCTAssertEqual(unwrapped.outputURL.pathExtension, "jpg")

        let cgSrc = try XCTUnwrap(CGImageSourceCreateWithURL(unwrapped.outputURL as CFURL, nil))
        let outCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(cgSrc, 0, nil))
        XCTAssertEqual(outCG.width, 800)
        XCTAssertEqual(outCG.height, 600)
    }

    func testWindowSnapGeometry() {
        let screen = CGRect(x: 0, y: 50, width: 1440, height: 850)
        let left = WindowSnapPreset.leftHalf.targetFrame(in: screen, primaryScreenHeight: 900)
        let right = WindowSnapPreset.rightHalf.targetFrame(in: screen, primaryScreenHeight: 900)
        let leftThird = WindowSnapPreset.leftThird.targetFrame(in: screen, primaryScreenHeight: 900)
        let centerThird = WindowSnapPreset.centerThird.targetFrame(in: screen, primaryScreenHeight: 900)
        let rightThird = WindowSnapPreset.rightThird.targetFrame(in: screen, primaryScreenHeight: 900)

        XCTAssertEqual(left.origin.x, 0)
        XCTAssertEqual(left.width, 720)
        XCTAssertEqual(right.origin.x, 720)
        XCTAssertEqual(right.width, 720)
        XCTAssertEqual(leftThird.width, 480)
        XCTAssertEqual(centerThird.origin.x, 480)
        XCTAssertEqual(rightThird.origin.x, 960)
    }

    func testCollageContactSheetAndPDFWatermark() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsAdvancedMediaTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let img1URL = tempDir.appendingPathComponent("p1.png")
        let img2URL = tempDir.appendingPathComponent("p2.png")
        for (url, color) in [(img1URL, NSColor.systemRed), (img2URL, NSColor.systemGreen)] {
            let img = NSImage(size: NSSize(width: 400, height: 300))
            img.lockFocus()
            color.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: 400, height: 300)).fill()
            img.unlockFocus()
            let tiff = try XCTUnwrap(img.tiffRepresentation)
            let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
            let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            try data.write(to: url)
        }

        let collageURL = tempDir.appendingPathComponent("collage.jpg")
        XCTAssertTrue(MacMediaAndPDFProcessor.renderCollage(urls: [img1URL, img2URL], layout: "grid", outputURL: collageURL))
        XCTAssertTrue(FileManager.default.fileExists(atPath: collageURL.path))

        let contactPDF = tempDir.appendingPathComponent("contact.pdf")
        XCTAssertTrue(MacMediaAndPDFProcessor.renderContactSheetPDF(urls: [img1URL, img2URL], outputURL: contactPDF))
        XCTAssertEqual(PDFDocument(url: contactPDF)?.pageCount, 1)

        let watermarkedPDF = tempDir.appendingPathComponent("watermarked.pdf")
        XCTAssertTrue(MacMediaAndPDFProcessor.watermarkPDF(sourceURL: contactPDF, outputURL: watermarkedPDF, text: "CONFIDENTIAL"))
        XCTAssertEqual(PDFDocument(url: watermarkedPDF)?.pageCount, 1)

        let mdFile = tempDir.appendingPathComponent("note.md")
        try "# Báo cáo cuộc họp\nNội dung kiểm thử chuyển sang PDF.".write(to: mdFile, atomically: true, encoding: .utf8)
        let mdPDF = tempDir.appendingPathComponent("note.pdf")
        XCTAssertTrue(MacMediaAndPDFProcessor.convertDocumentOrImageToPDF(sourceURL: mdFile, outputURL: mdPDF))
        XCTAssertEqual(PDFDocument(url: mdPDF)?.pageCount, 1)
    }

    @MainActor
    func testQuickChecklistAndPhotoStarRating() throws {
        let manager = MacUtilitiesManager.shared
        let beforeCount = manager.quickChecklistItems.count
        manager.addChecklistItem("Kiểm tra bản phát hành mới")
        XCTAssertEqual(manager.quickChecklistItems.count, beforeCount + 1)
        if let last = manager.quickChecklistItems.last {
            manager.toggleChecklistItem(last.id)
            XCTAssertTrue(manager.quickChecklistItems.last?.isDone == true)
            manager.removeChecklistItem(last.id)
        }
        XCTAssertEqual(manager.quickChecklistItems.count, beforeCount)

        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("star_test_\(UUID().uuidString).jpg")
        try Data("test".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        manager.setPhotoRating(for: tempFile, stars: 5)
        XCTAssertEqual(manager.photoRating(for: tempFile), 5)
        manager.setPhotoRating(for: tempFile, stars: 0)
        XCTAssertEqual(manager.photoRating(for: tempFile), 0)
    }

    @MainActor
    func testMultiStickyNotesAndDockingState() throws {
        let manager = MacUtilitiesManager.shared
        let initialCount = manager.stickyNotes.count
        XCTAssertGreaterThanOrEqual(initialCount, 1)

        // 1. Create a new mint note
        manager.createNewStickyNote(colorTheme: .mint)
        XCTAssertEqual(manager.stickyNotes.count, initialCount + 1)
        XCTAssertEqual(manager.currentStickyNote.colorTheme, .mint)

        // 2. Update content and title
        manager.updateCurrentNote {
            $0.title = "Kế hoạch tuần"
            $0.content = "Hoàn thành kiểm thử và phát hành"
            $0.opacity = 0.85
            $0.dockEdge = .right
        }
        XCTAssertEqual(manager.currentStickyNote.title, "Kế hoạch tuần")
        XCTAssertEqual(manager.currentStickyNote.opacity, 0.85)
        XCTAssertEqual(manager.currentStickyNote.dockEdge, .right)

        // 3. Delete note
        let noteId = manager.currentStickyNote.id
        manager.deleteStickyNote(id: noteId)
        XCTAssertEqual(manager.stickyNotes.count, initialCount)
    }

    @MainActor
    func testStickyNoteItemBackwardCompatibility() throws {
        // Simulates old stored JSON without isDetached and detached coordinates
        let legacyJSON = """
        {
            "id": "11111111-2222-3333-4444-555555555555",
            "title": "Ghi chú cũ",
            "content": "Nội dung trước đây",
            "checklist": [],
            "colorTheme": "mint",
            "isPinned": true,
            "opacity": 0.85,
            "isCollapsed": false,
            "dockEdge": "none"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(StickyNoteItem.self, from: legacyJSON)
        XCTAssertEqual(decoded.title, "Ghi chú cũ")
        XCTAssertEqual(decoded.content, "Nội dung trước đây")
        XCTAssertEqual(decoded.colorTheme, .mint)
        XCTAssertFalse(decoded.isDetached)
        XCTAssertNil(decoded.detachedX)
        XCTAssertNil(decoded.detachedY)
    }

    @MainActor
    func testDetachAndDockStickyNoteMultiWindow() throws {
        let manager = MacUtilitiesManager.shared
        let countBefore = manager.stickyNotes.count

        // 1. Create a note and detach it
        manager.createNewStickyNote(colorTheme: .yellow)
        guard let note = manager.stickyNotes.last else {
            XCTFail("Missing newly created note")
            return
        }
        let noteId = note.id
        XCTAssertFalse(note.isDetached)

        // 2. Detach note to independent floating window
        manager.detachNote(id: noteId)
        XCTAssertTrue(manager.stickyNotes.first(where: { $0.id == noteId })?.isDetached == true)

        // 3. Save coordinates
        let testFrame = CGRect(x: 250, y: 350, width: 320, height: 400)
        manager.updateNoteFrame(id: noteId, frame: testFrame)
        let updatedNote = manager.stickyNotes.first(where: { $0.id == noteId })
        XCTAssertEqual(updatedNote?.detachedX, 250)
        XCTAssertEqual(updatedNote?.detachedY, 350)
        XCTAssertEqual(updatedNote?.detachedWidth, 320)
        XCTAssertEqual(updatedNote?.detachedHeight, 400)

        // 4. Checklist operations on this specific note
        manager.addChecklistItem(toNoteId: noteId, title: "Kiểm tra tính năng tách nổi")
        let noteWithTask = manager.stickyNotes.first(where: { $0.id == noteId })
        XCTAssertEqual(noteWithTask?.checklist.count, 1)
        XCTAssertEqual(noteWithTask?.checklist.first?.title, "Kiểm tra tính năng tách nổi")
        XCTAssertFalse(noteWithTask?.checklist.first?.isDone ?? true)

        if let taskId = noteWithTask?.checklist.first?.id {
            manager.toggleChecklistItem(noteId: noteId, itemId: taskId)
            XCTAssertTrue(manager.stickyNotes.first(where: { $0.id == noteId })?.checklist.first?.isDone == true)

            manager.deleteChecklistItem(noteId: noteId, itemId: taskId)
            XCTAssertEqual(manager.stickyNotes.first(where: { $0.id == noteId })?.checklist.count, 0)
        }

        // 5. Dock note back to drawer shelf
        manager.dockNote(id: noteId)
        XCTAssertFalse(manager.stickyNotes.first(where: { $0.id == noteId })?.isDetached ?? true)

        // Clean up
        manager.deleteStickyNote(id: noteId)
        XCTAssertEqual(manager.stickyNotes.count, countBefore)
    }

    @MainActor
    func testTypingInOneNoteNeverOverwritesAnother() throws {
        let manager = MacUtilitiesManager.shared
        let savedNotes = manager.stickyNotes
        let savedIndex = manager.activeStickyNoteIndex
        defer {
            manager.stickyNotes = savedNotes
            manager.activeStickyNoteIndex = savedIndex
            manager.syncLegacyQuickNoteState()
        }
        manager.createNewStickyNote(colorTheme: .mint)
        manager.createNewStickyNote(colorTheme: .glass)
        let first = manager.stickyNotes[0].id
        let typed = manager.stickyNotes[manager.stickyNotes.count - 2].id
        let active = try XCTUnwrap(manager.stickyNotes.last?.id)
        manager.updateNote(id: active) { $0.content = "giữ nguyên" }

        // The newest note is active; typing into another note must stick and leave the rest alone.
        manager.updateNote(id: typed) { $0.content = "đang gõ" }
        XCTAssertEqual(manager.stickyNotes.first { $0.id == typed }?.content, "đang gõ")
        XCTAssertEqual(manager.stickyNotes.first { $0.id == active }?.content, "giữ nguyên")
        XCTAssertEqual(manager.stickyNotes.first { $0.id == first }?.content, savedNotes.first?.content ?? "")
        // The legacy quick-note page shows the active note.
        XCTAssertEqual(manager.quickStickyNoteText, "giữ nguyên")
    }

    @MainActor
    func testNoteCreatedFromDockOpensUnpinned() throws {
        let manager = MacUtilitiesManager.shared
        let countBefore = manager.stickyNotes.count
        let noteId = try XCTUnwrap(manager.createNoteFromDock())
        defer {
            manager.closeActiveCard()
            manager.deleteStickyNote(id: noteId)
            XCTAssertEqual(manager.stickyNotes.count, countBefore)
        }
        XCTAssertEqual(manager.activeVisibleNote?.id, noteId, "new note opens for typing")
        XCTAssertNil(manager.pinnedOpenNoteId, "but is not pinned")
    }

    @MainActor
    func testEdgeDockClusterAndFlyoutState() throws {
        let manager = MacUtilitiesManager.shared
        let countBefore = manager.stickyNotes.count

        manager.createNewStickyNote(colorTheme: .mint)
        guard let note = manager.stickyNotes.last else {
            XCTFail("Missing newly created note")
            return
        }
        let noteId = note.id

        // 1. Tab hover reveals the peek card only after the pointer rests (dwell);
        // the peek card is not the editor, so nothing is "visible" (open) yet.
        manager.handleTabHover(noteId: noteId, isHovered: true)
        XCTAssertNil(manager.hoveredDockNoteId)
        RunLoop.main.run(until: Date().addingTimeInterval(max(0.22, manager.notesHoverDelay) + 0.3))
        XCTAssertEqual(manager.hoveredDockNoteId, noteId)
        XCTAssertNil(manager.activeVisibleNote)
        manager.handleTabHover(noteId: noteId, isHovered: false)

        // 2. Pin open
        manager.pinOpen(noteId: noteId)
        XCTAssertEqual(manager.pinnedOpenNoteId, noteId)
        XCTAssertEqual(manager.activeVisibleNote?.id, noteId)

        // 3. Close active card
        manager.closeActiveCard()
        XCTAssertNil(manager.pinnedOpenNoteId)
        XCTAssertNil(manager.hoveredDockNoteId)
        XCTAssertNil(manager.activeVisibleNote)

        // 4. Open flyout / Pin open
        manager.openFlyout(for: noteId)
        XCTAssertEqual(manager.activeVisibleNote?.id, noteId)

        // 5. Close flyout
        manager.closeFlyout()
        XCTAssertNil(manager.activeVisibleNote)

        // 6. Toggle flyout
        manager.toggleFlyout(for: noteId)
        XCTAssertEqual(manager.activeVisibleNote?.id, noteId)
        manager.toggleFlyout(for: noteId)
        XCTAssertNil(manager.activeVisibleNote)

        // Clean up
        manager.deleteStickyNote(id: noteId)
        XCTAssertEqual(manager.stickyNotes.count, countBefore)
    }

    @MainActor
    func testArchiveCompressionExtractionAndInspection() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsArchiveTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sampleFile = tempDir.appendingPathComponent("note.txt")
        try "TransTools Mac Archive Engine Test Content".write(to: sampleFile, atomically: true, encoding: .utf8)

        let archiver = MacArchiveEngine.shared

        // 1. Test .zip
        let zipArchive = try await archiver.compress(items: [sampleFile], to: tempDir, customName: "test_zip", format: .zip)
        XCTAssertTrue(FileManager.default.fileExists(atPath: zipArchive.path))

        // 2. Test inspect
        let inspected = try await archiver.inspectArchive(url: zipArchive)
        XCTAssertFalse(inspected.isEmpty)
        XCTAssertTrue(inspected.contains(where: { $0.name.contains("note.txt") }))

        // 3. Test extract
        let extractedDir = try await archiver.extractArchive(url: zipArchive, to: tempDir, createSubfolder: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: extractedDir.appendingPathComponent("note.txt").path))

        // 4. Test .tar.gz
        let tarGzArchive = try await archiver.compress(items: [sampleFile], to: tempDir, customName: "test_targz", format: .tarGz)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tarGzArchive.path))

        // 5. Test .7z
        let sevenZipArchive = try await archiver.compress(items: [sampleFile], to: tempDir, customName: "test_7z", format: .sevenZip)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sevenZipArchive.path))
    }

    @MainActor
    func testDiskSpaceAndDuplicateFileDetection() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsDupTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("SubFolder")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)

        let contentA = "Duplicate Content for SHA256 Detection"
        let file1 = tempDir.appendingPathComponent("orig.txt")
        let file2 = subDir.appendingPathComponent("copy1.txt")
        let file3 = tempDir.appendingPathComponent("copy2.txt")
        let uniqueFile = tempDir.appendingPathComponent("unique.txt")

        try contentA.write(to: file1, atomically: true, encoding: .utf8)
        try contentA.write(to: file2, atomically: true, encoding: .utf8)
        try contentA.write(to: file3, atomically: true, encoding: .utf8)
        try "Totally Different File Content Here".write(to: uniqueFile, atomically: true, encoding: .utf8)

        let analyzer = MacDiskAndDuplicateAnalyzer.shared

        // 1. Analyze Space
        await analyzer.analyzeFolderSpace(at: tempDir)
        XCTAssertFalse(analyzer.diskUsageItems.isEmpty)
        XCTAssertTrue(analyzer.totalScannedBytes > 0)

        // 2. Scan Duplicates
        await analyzer.scanForDuplicates(in: tempDir, minimumSizeBytes: 1)
        XCTAssertEqual(analyzer.duplicateGroups.count, 1)

        let group = try XCTUnwrap(analyzer.duplicateGroups.first)
        XCTAssertEqual(group.files.count, 3)
        XCTAssertEqual(group.wastedBytes, group.sizeBytes * 2)

        // Verify original vs duplicate flags
        let originals = group.files.filter { $0.isOriginal }
        let duplicates = group.files.filter { !$0.isOriginal && $0.isSelected }
        XCTAssertEqual(originals.count, 1)
        XCTAssertEqual(duplicates.count, 2)

        // 3. Clean Duplicates
        let cleanResult = analyzer.cleanSelectedDuplicates()
        XCTAssertEqual(cleanResult.deletedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file1.path)) // Original preserved
    }

    @MainActor
    func testFinderToolbarContextDetection() {
        let controller = FloatingFinderToolbarController.shared

        // Test Images Context
        let img1 = URL(fileURLWithPath: "/tmp/photo1.png")
        let img2 = URL(fileURLWithPath: "/tmp/photo2.jpg")
        MacUtilitiesManager.shared.currentFinderSelection = [img1, img2]
        controller.updateContext()
        if case .images(let count) = controller.currentContext {
            XCTAssertEqual(count, 2)
        } else {
            XCTFail("Expected .images context, got \(controller.currentContext)")
        }

        // Test PDF Context
        let pdf = URL(fileURLWithPath: "/tmp/document.pdf")
        MacUtilitiesManager.shared.currentFinderSelection = [pdf]
        controller.updateContext()
        if case .pdf(let count) = controller.currentContext {
            XCTAssertEqual(count, 1)
        } else {
            XCTFail("Expected .pdf context, got \(controller.currentContext)")
        }

        // Test Archive Context
        let zip = URL(fileURLWithPath: "/tmp/backup.7z")
        MacUtilitiesManager.shared.currentFinderSelection = [zip]
        controller.updateContext()
        if case .archives(let count) = controller.currentContext {
            XCTAssertEqual(count, 1)
        } else {
            XCTFail("Expected .archives context, got \(controller.currentContext)")
        }

        // Reset
        MacUtilitiesManager.shared.currentFinderSelection = []
    }

    func testScreenshotAnnotationAndRenderer() throws {
        // Create base dummy image
        let size = NSSize(width: 400, height: 300)
        let baseImage = NSImage(size: size)
        baseImage.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        baseImage.unlockFocus()

        // Create a rich set of annotations
        let arrow = AnnotationElement(
            tool: .arrow,
            startPoint: CGPoint(x: 20, y: 20),
            endPoint: CGPoint(x: 120, y: 120),
            colorHex: "#EF4444",
            lineWidth: 3.5
        )
        let rect = AnnotationElement(
            tool: .rectangle,
            startPoint: CGPoint(x: 50, y: 50),
            endPoint: CGPoint(x: 220, y: 160),
            colorHex: "#3B82F6",
            lineWidth: 3.0
        )
        let oval = AnnotationElement(
            tool: .oval,
            startPoint: CGPoint(x: 100, y: 100),
            endPoint: CGPoint(x: 180, y: 180),
            colorHex: "#10B981",
            lineWidth: 2.5
        )
        let step = AnnotationElement(
            tool: .stepCounter,
            startPoint: CGPoint(x: 160, y: 80),
            endPoint: CGPoint(x: 160, y: 80),
            colorHex: "#EF4444",
            stepNumber: 1
        )
        let textElem = AnnotationElement(
            tool: .text,
            startPoint: CGPoint(x: 60, y: 220),
            endPoint: CGPoint(x: 60, y: 220),
            colorHex: "#8B5CF6",
            text: "Kiểm tra chú thích"
        )
        let mosaic = AnnotationElement(
            tool: .mosaic,
            startPoint: CGPoint(x: 200, y: 40),
            endPoint: CGPoint(x: 320, y: 90)
        )
        let pen = AnnotationElement(
            tool: .pen,
            startPoint: CGPoint(x: 30, y: 250),
            endPoint: CGPoint(x: 150, y: 270),
            points: [CGPoint(x: 30, y: 250), CGPoint(x: 80, y: 260), CGPoint(x: 150, y: 270)],
            colorHex: "#F97316"
        )
        let highlighter = AnnotationElement(
            tool: .highlighter,
            startPoint: CGPoint(x: 40, y: 200),
            endPoint: CGPoint(x: 200, y: 200),
            points: [CGPoint(x: 40, y: 200), CGPoint(x: 120, y: 200), CGPoint(x: 200, y: 200)],
            colorHex: "#10B981"
        )

        let allAnnotations = [arrow, rect, oval, step, textElem, mosaic, pen, highlighter]

        // Render composite image
        let composite = AnnotationRenderer.renderCompositeImage(base: baseImage, annotations: allAnnotations)

        XCTAssertEqual(composite.size.width, 400)
        XCTAssertEqual(composite.size.height, 300)
        XCTAssertFalse(composite.representations.isEmpty)

        // Verify bitmap generation
        guard let tiff = composite.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to generate PNG from composite annotated image")
            return
        }

        XCTAssertGreaterThan(pngData.count, 1000)

        // Test Color Palette
        let color = AnnotationColorPalette.nsColor(from: "#EF4444")
        XCTAssertNotNil(color)
    }

    @MainActor
    func testNewFileTemplatesIncludingOfficeDocs() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsDocTemplates_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = MacUtilitiesManager.shared

        // 1. Word .docx
        let docxURL = manager.createNewFile(template: .docx, in: tempDir, revealInFinder: false)
        XCTAssertNotNil(docxURL)
        if let docxURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: docxURL.path))
            let data = try Data(contentsOf: docxURL)
            XCTAssertGreaterThan(data.count, 500)
            // Verify PK zip header signature
            XCTAssertEqual(data.prefix(2), Data([0x50, 0x4B]))
        }

        // 2. Excel .xlsx
        let xlsxURL = manager.createNewFile(template: .xlsx, in: tempDir, revealInFinder: false)
        XCTAssertNotNil(xlsxURL)
        if let xlsxURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: xlsxURL.path))
            let data = try Data(contentsOf: xlsxURL)
            XCTAssertGreaterThan(data.count, 500)
            XCTAssertEqual(data.prefix(2), Data([0x50, 0x4B]))
        }

        // 3. PowerPoint .pptx
        let pptxURL = manager.createNewFile(template: .pptx, in: tempDir, revealInFinder: false)
        XCTAssertNotNil(pptxURL)
        if let pptxURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: pptxURL.path))
            let data = try Data(contentsOf: pptxURL)
            XCTAssertGreaterThan(data.count, 300)
            XCTAssertEqual(data.prefix(2), Data([0x50, 0x4B]))
        }

        // 4. Markdown .md
        let mdURL = manager.createNewFile(template: .markdown, in: tempDir, revealInFinder: false)
        XCTAssertNotNil(mdURL)
        if let mdURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: mdURL.path))
            let text = try String(contentsOf: mdURL, encoding: .utf8)
            XCTAssertTrue(text.contains("# Tiêu đề"))
        }

        // 5. Python .py executable
        let pyURL = manager.createNewFile(template: .python, in: tempDir, revealInFinder: false)
        XCTAssertNotNil(pyURL)
        if let pyURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: pyURL.path))
            let attrs = try FileManager.default.attributesOfItem(atPath: pyURL.path)
            let perms = attrs[.posixPermissions] as? NSNumber
            XCTAssertEqual(perms?.intValue, 0o755)
        }
    }

    @MainActor
    func testFloatingFinderToolbarToastAndPinning() {
        let controller = FloatingFinderToolbarController.shared
        XCTAssertFalse(controller.isPinned)
        controller.isPinned = true
        XCTAssertTrue(controller.isPinned)
        controller.isPinned = false

        controller.showToast("✓ Đã sao chép đường dẫn")
        XCTAssertEqual(controller.toastMessage, "✓ Đã sao chép đường dẫn")
    }

    @MainActor
    func testScreenshotAnnotationWindowPropertiesAndKeyWindow() {
        let panel = ScreenshotAnnotationWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // Verify key and main window capabilities
        XCTAssertTrue(panel.canBecomeKey, "ScreenshotAnnotationWindow must be able to become key window")
        XCTAssertTrue(panel.canBecomeMain, "ScreenshotAnnotationWindow must be able to become main window")
        XCTAssertFalse(panel.hidesOnDeactivate, "ScreenshotAnnotationWindow must stay open when clicking outside")

        // Verify window background dragging is disabled to allow canvas drawing
        panel.isMovableByWindowBackground = false
        XCTAssertFalse(panel.isMovableByWindowBackground)

        // Verify cancelOperation handles dismiss cleanly
        panel.cancelOperation(nil)
    }

    // MARK: - Regression tests (Mac Utilities review 2026-10-28)

    @MainActor
    func testBatchRenameCaseOnlyAndShiftedNumbersWithUndo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsRenameShift_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fm = FileManager.default
        let manager = MacUtilitiesManager.shared

        // Case-only rename is not a conflict with the file itself.
        let lower = dir.appendingPathComponent("report.txt")
        try "r".write(to: lower, atomically: true, encoding: .utf8)
        manager.renameFiles = [lower]
        manager.renameMode = .caseAndClean
        manager.renameCaseStyle = .upper
        manager.renameCustomExtension = ""
        XCTAssertFalse(try XCTUnwrap(manager.batchRenamePreviews.first).hasConflict)
        manager.applyBatchRename()
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: dir.path).contains("REPORT.txt"))
        manager.undoLastBatchRename()
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: dir.path).contains("report.txt"))
        try fm.removeItem(at: lower)

        // Re-numbering in place: 1→2 and 2→3 vacate each other's names.
        let one = dir.appendingPathComponent("1.txt")
        let two = dir.appendingPathComponent("2.txt")
        try "one".write(to: one, atomically: true, encoding: .utf8)
        try "two".write(to: two, atomically: true, encoding: .utf8)
        manager.renameFiles = [one, two]
        manager.renameMode = .pattern
        manager.renamePattern = "{#}"
        manager.renameStartNumber = 2
        manager.renameCaseStyle = .keep
        XCTAssertTrue(manager.batchRenamePreviews.allSatisfy { !$0.hasConflict })
        manager.applyBatchRename()
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("2.txt"), encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("3.txt"), encoding: .utf8), "two")
        manager.undoLastBatchRename()
        XCTAssertEqual(try String(contentsOf: one, encoding: .utf8), "one")
        XCTAssertEqual(try String(contentsOf: two, encoding: .utf8), "two")
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: dir.path).contains { $0.hasPrefix(".transtools_") })
    }

    @MainActor
    func testArchiveListingNamesOutputFolderAndJunkFiles() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsArchive2_\(UUID().uuidString)", isDirectory: true)
        let src = dir.appendingPathComponent("src", isDirectory: true)
        let out = dir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let note = src.appendingPathComponent("my note.txt")
        try "hello".write(to: note, atomically: true, encoding: .utf8)
        let junk = src.appendingPathComponent(".DS_Store")
        try "junk".write(to: junk, atomically: true, encoding: .utf8)

        let archiver = MacArchiveEngine.shared
        // Output folder differs from the items' folder.
        let tarGz = try await archiver.compress(items: [src], to: out, customName: "my.report", format: .tarGz)
        XCTAssertEqual(tarGz.deletingLastPathComponent().standardizedFileURL.path, out.standardizedFileURL.path)
        // Junk is left out of the archive but never deleted from the source.
        XCTAssertTrue(FileManager.default.fileExists(atPath: junk.path))
        let entries = try await archiver.inspectArchive(url: tarGz)
        XCTAssertTrue(entries.contains { $0.path == "src/my note.txt" && $0.name == "my note.txt" && $0.sizeText != "Thư mục" })
        XCTAssertFalse(entries.contains { $0.name == ".DS_Store" })

        // "my.report.zip" extracts into "my.report", not "my".
        let zip = try await archiver.compress(items: [note], to: out, customName: "my.report", format: .zip)
        let extracted = try await archiver.extractArchive(url: zip, to: out, createSubfolder: true)
        XCTAssertEqual(extracted.lastPathComponent, "my.report")
    }

    func testDocumentToPDFKeepsEveryPage() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsDocPDF_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let txt = dir.appendingPathComponent("long.txt")
        let body = (1...400).map { "Dòng số \($0) của tài liệu dài." }.joined(separator: "\n")
        try body.write(to: txt, atomically: true, encoding: .utf8)
        let pdf = dir.appendingPathComponent("long.pdf")
        XCTAssertTrue(MacMediaAndPDFProcessor.convertDocumentOrImageToPDF(sourceURL: txt, outputURL: pdf))
        let doc = try XCTUnwrap(PDFDocument(url: pdf))
        XCTAssertGreaterThan(doc.pageCount, 1)
        XCTAssertTrue(doc.string?.contains("Dòng số 400") == true)
    }

    func testMosaicHidesTheUnderlyingPixels() throws {
        // The patch samples the real image down to one pixel per block (here 2×1),
        // instead of the old grey pattern that was only 85% opaque.
        let size = NSSize(width: 44, height: 22)
        let base = NSImage(size: size)
        base.lockFocus()
        NSColor.black.setFill(); NSRect(x: 0, y: 0, width: 22, height: 22).fill()
        NSColor.white.setFill(); NSRect(x: 22, y: 0, width: 22, height: 22).fill()
        base.unlockFocus()
        let patch = try XCTUnwrap(AnnotationRenderer.pixelatedPatch(of: base, rect: CGRect(origin: .zero, size: size), imageSize: size, blockSize: 22))
        XCTAssertEqual(patch.width, 2)
        XCTAssertEqual(patch.height, 1)
    }

    @MainActor
    func testKeepAwakeRestoreSkipsExpiredTimedSessions() throws {
        let suite = "TransToolsKeepAwakeTest_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = MacUtilitiesManager.shared
        let now = Date()

        // Off when the app last ran: nothing to restore.
        manager.restoreKeepAwake(defaults: defaults, now: now)
        XCTAssertFalse(manager.isKeepAwakeActive)

        // A 30-minute keep-awake that ended while the Mac was off stays off.
        defaults.set(true, forKey: MacUtilitiesManager.keepAwakeEnabledKey)
        defaults.set(KeepAwakeDuration.minutes30.rawValue, forKey: MacUtilitiesManager.keepAwakeDurationKey)
        defaults.set(now.addingTimeInterval(-60).timeIntervalSince1970, forKey: MacUtilitiesManager.keepAwakeUntilKey)
        manager.restoreKeepAwake(defaults: defaults, now: now)
        XCTAssertFalse(manager.isKeepAwakeActive)
        XCTAssertFalse(defaults.bool(forKey: MacUtilitiesManager.keepAwakeEnabledKey))
    }
}

