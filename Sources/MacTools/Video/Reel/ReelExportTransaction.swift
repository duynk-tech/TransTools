import Foundation

/// Write beside the destination, commit only a complete result, preserve an existing export on error/cancel.
enum ReelExportTransaction {
    static func write(to destination: URL, writer: (URL) async throws -> Void) async throws -> URL {
        let temporary = destination.deletingLastPathComponent().appendingPathComponent(".reel-" + UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Task.checkCancellation()
        try await writer(temporary)
        try Task.checkCancellation()
        let attributes = try FileManager.default.attributesOfItem(atPath: temporary.path)
        guard (attributes[.size] as? NSNumber)?.int64Value ?? 0 > 0 else {
            throw NSError(domain:"ReelExport",code:1,userInfo:[NSLocalizedDescriptionKey:"Bản xuất chưa có dữ liệu. Tệp cũ vẫn được giữ."])
        }
        if FileManager.default.fileExists(atPath: destination.path) { _ = try FileManager.default.replaceItemAt(destination,withItemAt:temporary) }
        else { try FileManager.default.moveItem(at:temporary,to:destination) }
        return destination
    }
}

enum ReelSaveState: Equatable {
    case saved, changed, saving, failed(String)
    var message: String {
        switch self {
        case .saved: "Đã lưu"
        case .changed: "Có thay đổi chưa lưu"
        case .saving: "Đang lưu…"
        case .failed(let reason): "Chưa lưu được: " + reason
        }
    }
    var icon: String {
        switch self { case .saved: "checkmark.circle"; case .changed: "clock"; case .saving: "arrow.clockwise"; case .failed: "exclamationmark.triangle" }
    }
    var hasError: Bool { if case .failed = self { return true }; return false }
}
