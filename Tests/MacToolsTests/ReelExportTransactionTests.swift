import XCTest
@testable import MacTools
@testable import SharedCore

final class ReelExportTransactionTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at:folder) }
    func testFailurePreservesPreviousExportAndRemovesTemporary() async throws {
        let destination = folder.appendingPathComponent("video.mp4"), old = Data("previous export".utf8)
        try old.write(to:destination)
        do {
            _ = try await ReelExportTransaction.write(to:destination) { temporary in
                try Data("incomplete".utf8).write(to:temporary)
                throw NSError(domain:"Test",code:1)
            }
            XCTFail("Expected failure")
        } catch {}
        XCTAssertEqual(try Data(contentsOf:destination),old)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath:folder.path),["video.mp4"])
    }
    func testSuccessfulCommitReplacesOnlyAtTheEnd() async throws {
        let destination = folder.appendingPathComponent("video.mp4")
        try Data("old".utf8).write(to:destination)
        _ = try await ReelExportTransaction.write(to:destination) { temporary in
            XCTAssertEqual(try Data(contentsOf:destination),Data("old".utf8))
            try Data("completed".utf8).write(to:temporary)
        }
        XCTAssertEqual(try Data(contentsOf:destination),Data("completed".utf8))
    }
    func testCancellationKeepsPreviousExport() async throws {
        let destination = folder.appendingPathComponent("video.mp4")
        try Data("old".utf8).write(to:destination)
        let task = Task {
            try await ReelExportTransaction.write(to:destination) { temporary in
                try Data("partial".utf8).write(to:temporary)
                try await Task.sleep(for:.seconds(5))
            }
        }
        try await Task.sleep(for:.milliseconds(50)); task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch is CancellationError {} catch { XCTFail("Unexpected error: \(error)") }
        XCTAssertEqual(try Data(contentsOf:destination),Data("old".utf8))
    }
    func testEmptyOutputIsNotCommitted() async throws {
        let destination = folder.appendingPathComponent("video.mp4")
        try Data("old".utf8).write(to:destination)
        do {
            _ = try await ReelExportTransaction.write(to:destination) { try Data().write(to:$0) }
            XCTFail("Expected invalid export")
        } catch {}
        XCTAssertEqual(try Data(contentsOf:destination),Data("old".utf8))
    }
    @MainActor func testSaveFailureRetainsEditsAndRetrySucceeds() throws {
        let blocked = folder.appendingPathComponent("blocked")
        try Data("not a directory".utf8).write(to:blocked)
        var project = ReelProject(); project.title = "Chưa được lưu"
        let model = ReelEditorModel(project:project,store:ReelStore(root:blocked))
        model.saveNow(); XCTAssertTrue(model.saveState.hasError)
        XCTAssertEqual(model.project.title,project.title)
        try FileManager.default.removeItem(at:blocked)
        model.saveNow(); XCTAssertEqual(model.saveState,.saved)
        XCTAssertEqual(ReelStore(root:blocked).load().first?.title,project.title)
        model.stopBackgroundEditing()
        let secondBlocked = folder.appendingPathComponent("library-blocked")
        try Data("not a directory".utf8).write(to:secondBlocked)
        let library = ReelLibrary(store:ReelStore(root:secondBlocked))
        _ = library.create(); library.close()
        XCTAssertNotNil(library.open,"Closing must not discard an unsaved project after a write error")
        try FileManager.default.removeItem(at:secondBlocked)
        library.close(); XCTAssertNil(library.open)
    }
}
