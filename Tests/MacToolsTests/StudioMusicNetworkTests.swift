import XCTest
import AVFoundation
@testable import MacTools
@testable import SharedCore

final class StudioMusicNetworkTests: XCTestCase {
    @MainActor func testImportedMusicPersistsAndDeduplicates() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("sample.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        buffer.frameLength = 4800
        let file = try AVAudioFile(forWriting: source, settings: format.settings)
        try file.write(from: buffer)
        let root = folder.appendingPathComponent("library")
        let library = StudioMusicLibrary(imports: root)
        let managed = try library.importFile(source, title: "Bài của tôi")
        XCTAssertNotEqual(managed, source)
        XCTAssertEqual(try library.importFile(source), managed)
        XCTAssertEqual(library.imported.count, 1)
        try FileManager.default.removeItem(at: source)
        let reopened = StudioMusicLibrary(imports: root)
        XCTAssertEqual(reopened.imported.first?.title, "Bài của tôi")
        XCTAssertTrue(FileManager.default.fileExists(atPath: managed.path))
    }
    @MainActor func testVerifiedDownloadsOfflineReuseAndProjectOwnership() async throws {
        guard ProcessInfo.processInfo.environment["TRANS_TOOLS_TEST_MUSIC_NETWORK"] == "1" else {
            throw XCTSkip("Opt-in source verification; no network required in ordinary unit runs")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = StudioMusicLibrary(cache: folder.appendingPathComponent("cache"))
        let store = ReelStore(root: folder.appendingPathComponent("projects"))
        let model = ReelEditorModel(project: ReelProject(), store: store)
        for track in StudioMusicCatalog.tracks {
            let url = try await library.download(track)
            XCTAssertTrue(StudioMusicLibrary.validates(try Data(contentsOf: url), track: track))
            let reused = try await library.download(track)
            XCTAssertEqual(reused, url, "Cached verified audio needs no fresh request")
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            XCTAssertEqual(duration, track.duration, accuracy: 0.1)
            model.setMusic(url, title: track.title)
            let chosen = try XCTUnwrap(model.project.music?.url)
            XCTAssertNotEqual(chosen, url)
            try FileManager.default.removeItem(at: url)
            XCTAssertTrue(FileManager.default.fileExists(atPath: chosen.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: chosen.appendingPathExtension("source.json").path))
        }
    }
}
