import SharedCore
import AppKit
import Foundation

/// A real file operation the user did with the app (status messages are not activity).
enum MacOperationKind: String, Codable, CaseIterable, Identifiable {
    case rename, organize, group, createFile, compress, extract, image, pdf, media, duplicates, screenshotExport

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rename: return "Đổi tên"
        case .organize: return "Phân loại"
        case .group: return "Gom thư mục"
        case .createFile: return "Tạo file"
        case .compress: return "Nén"
        case .extract: return "Giải nén"
        case .image: return "Xử lý ảnh"
        case .pdf: return "PDF"
        case .media: return "Video & Audio"
        case .duplicates: return "Dọn file trùng"
        case .screenshotExport: return "Xuất ảnh chụp"
        }
    }

    var icon: String {
        switch self {
        case .rename: return "character.cursor.ibeam"
        case .organize: return "wand.and.stars"
        case .group: return "folder.badge.plus"
        case .createFile: return "doc.badge.plus"
        case .compress: return "doc.zipper"
        case .extract: return "shippingbox.and.arrow.backward"
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .media: return "film"
        case .duplicates: return "doc.on.doc"
        case .screenshotExport: return "square.and.arrow.down"
        }
    }

    var color: FeatureColor {
        switch self {
        case .rename: return .translate
        case .organize, .group: return .mint
        case .createFile: return .indigo
        case .compress, .extract: return .indigo
        case .image: return .reader
        case .pdf: return .record
        case .media: return .videoEdit
        case .duplicates: return .orange
        case .screenshotExport: return .photos
        }
    }

    /// Operations the app can put back, through the undo stacks it already keeps.
    var isUndoable: Bool { self == .rename || self == .organize || self == .group }
}

struct MacOperationRecord: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: MacOperationKind
    var title: String
    var date = Date()
    /// Number of files involved.
    var count: Int
    /// Results to open or reveal (the archive, the output folder, the renamed files…).
    var paths: [String]
    var undone = false

    var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }
    /// Results that still exist on disk.
    var existingURLs: [URL] { urls.filter { FileManager.default.fileExists(atPath: $0.path) } }
}

/// Activity kept in a file: at most 200 records and none older than 30 days.
struct ActivityLogStore {
    static let maxRecords = 200
    static let maxAge: TimeInterval = 30 * 86_400

    let url: URL

    init(url: URL = ActivityLogStore.defaultURL) {
        self.url = url
    }

    /// The user's activity file; under XCTest a throwaway file, so tests never add to it.
    static var defaultURL: URL {
        if AppDataGuard.isRunningTests {
            return FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsTestActivity-\(ProcessInfo.processInfo.processIdentifier).json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools/Activity/activity.json")
    }

    func load(now: Date = Date()) -> [MacOperationRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let records = try? decoder.decode([MacOperationRecord].self, from: data) else { return [] }
        return Self.pruned(records, now: now)
    }

    func save(_ records: [MacOperationRecord]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(records) { try? data.write(to: url, options: .atomic) }
    }

    static func pruned(_ records: [MacOperationRecord], now: Date = Date()) -> [MacOperationRecord] {
        Array(records.filter { now.timeIntervalSince($0.date) <= maxAge }.prefix(maxRecords))
    }
}

extension MacUtilitiesManager {
    /// Adds a finished file operation to "Hoạt động gần đây".
    func recordOperation(_ kind: MacOperationKind, title: String, urls: [URL], count: Int? = nil) {
        guard !urls.isEmpty || (count ?? 0) > 0 else { return }
        let record = MacOperationRecord(kind: kind, title: title, count: count ?? urls.count, paths: urls.map(\.path))
        activity = ActivityLogStore.pruned([record] + activity)
        activityStore.save(activity)
    }

    /// Only the latest rename, and the latest organise/group, can still be undone: those are
    /// the moves the app remembers.
    func canUndo(_ record: MacOperationRecord) -> Bool {
        guard record.kind.isUndoable, !record.undone else { return false }
        switch record.kind {
        case .rename:
            return !lastRenameUndoStack.isEmpty && activity.first(where: { $0.kind == .rename })?.id == record.id
        case .organize, .group:
            return !lastOrganizeUndoStack.isEmpty
                && activity.first(where: { $0.kind == .organize || $0.kind == .group })?.id == record.id
        default:
            return false
        }
    }

    func undo(_ record: MacOperationRecord) {
        guard canUndo(record) else { return }
        if record.kind == .rename { undoLastBatchRename() } else { undoLastOrganize() }
        if let index = activity.firstIndex(where: { $0.id == record.id }) {
            activity[index].undone = true
            activityStore.save(activity)
        }
    }

    func reveal(_ record: MacOperationRecord) {
        let existing = record.existingURLs
        guard !existing.isEmpty else {
            notify("Không còn tìm thấy file của thao tác này (có thể đã bị di chuyển hoặc xoá).", isError: true)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(Array(existing.prefix(50)))
    }

    var activityTodayCount: Int { activity.filter { Calendar.current.isDateInToday($0.date) }.count }

    /// Asks first; clears only the list, never the files.
    func confirmClearActivity() {
        let alert = NSAlert()
        alert.messageText = "Xoá lịch sử hoạt động?"
        alert.informativeText = "Chỉ xoá danh sách hoạt động. Các file bạn đã tạo hoặc chỉnh vẫn giữ nguyên."
        alert.addButton(withTitle: "Xoá lịch sử")
        alert.addButton(withTitle: "Huỷ")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        activity = []
        activityStore.save(activity)
    }
}
