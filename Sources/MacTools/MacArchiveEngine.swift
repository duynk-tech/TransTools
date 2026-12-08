import Foundation
import AppKit

// MARK: - Archive Engine (Nén & Giải nén đa định dạng chuyên sâu .zip, .7z, .rar, .tar.gz, .xz)

public enum ArchiveFormat: String, CaseIterable, Identifiable {
    case zip = "zip"
    case sevenZip = "7z"
    case tarGz = "tar.gz"
    case tarXz = "tar.xz"
    case tar = "tar"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .zip: return "ZIP (.zip) · Phổ biến nhất"
        case .sevenZip: return "7-Zip (.7z) · Tỷ lệ nén cao"
        case .tarGz: return "TAR.GZ (.tar.gz) · Chuẩn Linux / Web"
        case .tarXz: return "TAR.XZ (.tar.xz) · Nén cực đại"
        case .tar: return "TAR (.tar) · Đóng gói không nén"
        }
    }

    public var shortTitle: String {
        switch self {
        case .zip: return "ZIP"
        case .sevenZip: return "7-Zip"
        case .tarGz: return "TAR.GZ"
        case .tarXz: return "TAR.XZ"
        case .tar: return "TAR"
        }
    }

    public var extensionName: String {
        switch self {
        case .zip: return "zip"
        case .sevenZip: return "7z"
        case .tarGz: return "tar.gz"
        case .tarXz: return "tar.xz"
        case .tar: return "tar"
        }
    }

    public var icon: String {
        switch self {
        case .zip: return "doc.zipper"
        case .sevenZip: return "shippingbox.fill"
        case .tarGz: return "archivebox.fill"
        case .tarXz: return "cube.box.fill"
        case .tar: return "tray.full.fill"
        }
    }
}

public struct ArchiveEntryItem: Identifiable, Hashable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let sizeText: String
    public let isDirectory: Bool
}

@MainActor
public final class MacArchiveEngine: ObservableObject {
    public static let shared = MacArchiveEngine()

    @Published public var isProcessing: Bool = false
    @Published public var statusMessage: String = ""
    @Published public var lastExtractedFolder: URL? {
        didSet {
            if let folder = lastExtractedFolder, folder != oldValue {
                MacUtilitiesManager.shared.recordOperation(.extract, title: "Giải nén vào \(folder.lastPathComponent)", urls: [folder])
            }
        }
    }
    @Published public var lastCreatedArchive: URL? {
        didSet {
            if let archive = lastCreatedArchive, archive != oldValue {
                MacUtilitiesManager.shared.recordOperation(.compress, title: "Nén thành \(archive.lastPathComponent)", urls: [archive])
            }
        }
    }
    @Published public var inspectedEntries: [ArchiveEntryItem] = []
    @Published public var inspectedURL: URL?

    public init() {}

    // MARK: - Supported Formats Inspection

    public static let supportedExtensions: Set<String> = [
        "zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz"
    ]

    public static func isArchiveFile(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        if name.hasSuffix(".tar.gz") || name.hasSuffix(".tar.xz") || name.hasSuffix(".tar.bz2") {
            return true
        }
        let ext = url.pathExtension.lowercased()
        return supportedExtensions.contains(ext)
    }

    // MARK: - Inspect Archive Content

    public func inspectArchive(url: URL) async throws -> [ArchiveEntryItem] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "MacArchiveEngine", code: 404, userInfo: [NSLocalizedDescriptionKey: "File nén không tồn tại."])
        }

        isProcessing = true
        statusMessage = "Đang đọc nội dung \(url.lastPathComponent)…"
        defer { isProcessing = false }

        let ext = url.pathExtension.lowercased()
        let result = ext == "zip"
            ? try await Self.runTool("/usr/bin/unzip", ["-l", url.path])
            : try await Self.runTool("/usr/bin/tar", ["-tvf", url.path])
        guard result.status == 0 else {
            statusMessage = "Không đọc được \(url.lastPathComponent): \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))"
            throw NSError(domain: "MacArchiveEngine", code: Int(result.status), userInfo: [NSLocalizedDescriptionKey: statusMessage])
        }
        let lines = result.output.components(separatedBy: .newlines)

        var items: [ArchiveEntryItem] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("Archive:") || trimmed.hasPrefix("Length") || trimmed.hasPrefix("----") || trimmed.hasPrefix("Total") {
                continue
            }

            let parts = trimmed.split(whereSeparator: { $0.isWhitespace })

            let path: String
            let sizeStr: String
            let isDir: Bool

            if ext == "zip" {
                // unzip -l: "<size> <date> <time> <name>"
                guard parts.count >= 4 else { continue }
                sizeStr = String(parts[0])
                path = parts.dropFirst(3).joined(separator: " ")
                isDir = path.hasSuffix("/")
            } else {
                // bsdtar -tv: "<mode> <links> <owner> <group> <size> <mon> <day> <time|year> <name>"
                guard parts.count >= 9 else { continue }
                sizeStr = String(parts[4])
                path = parts.dropFirst(8).joined(separator: " ")
                isDir = trimmed.hasPrefix("d") || path.hasSuffix("/")
            }

            guard !path.isEmpty else { continue }
            let fileName = URL(fileURLWithPath: path).lastPathComponent
            let sizeNum = Int64(sizeStr) ?? 0
            let formattedSize = isDir ? "Thư mục" : ByteCountFormatter.string(fromByteCount: sizeNum, countStyle: .file)

            items.append(ArchiveEntryItem(
                path: path,
                name: fileName.isEmpty ? path : fileName,
                sizeText: formattedSize,
                isDirectory: isDir
            ))
        }

        self.inspectedURL = url
        self.inspectedEntries = Array(items.prefix(300))
        self.statusMessage = "Đã tải \(items.count) mục trong file nén."
        return items
    }

    // MARK: - Extract Archive

    public func extractArchive(url: URL, to destinationFolder: URL? = nil, createSubfolder: Bool = true) async throws -> URL {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "MacArchiveEngine", code: 404, userInfo: [NSLocalizedDescriptionKey: "File không tồn tại."])
        }

        isProcessing = true
        statusMessage = "Đang giải nén \(url.lastPathComponent)…"
        defer { isProcessing = false }

        let parentDir = destinationFolder ?? url.deletingLastPathComponent()
        // Only ".tar.gz"-style names carry a second extension worth stripping.
        let stripped = url.deletingPathExtension()
        let baseName = (stripped.pathExtension.lowercased() == "tar" ? stripped.deletingPathExtension() : stripped).lastPathComponent

        let targetDir: URL
        if createSubfolder {
            var dest = parentDir.appendingPathComponent(baseName)
            var counter = 1
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = parentDir.appendingPathComponent("\(baseName)_\(counter)")
                counter += 1
            }
            try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
            targetDir = dest
        } else {
            targetDir = parentDir
        }

        let result = try await Self.runTool("/usr/bin/tar", ["-xf", url.path, "-C", targetDir.path])
        if result.status != 0 {
            let errStr = result.output.isEmpty ? "Lỗi giải nén mã \(result.status)" : result.output
            statusMessage = "Giải nén thất bại: \(errStr.trimmingCharacters(in: .whitespacesAndNewlines))"
            throw NSError(domain: "MacArchiveEngine", code: Int(result.status), userInfo: [NSLocalizedDescriptionKey: errStr])
        }

        self.lastExtractedFolder = targetDir
        self.statusMessage = "Đã giải nén thành công vào: \(targetDir.lastPathComponent)"
        if NSClassFromString("XCTestCase") == nil {
            NSWorkspace.shared.activateFileViewerSelecting([targetDir])
        }
        return targetDir
    }

    // MARK: - Compress Files & Folders

    public func compress(items: [URL], to outputFolder: URL? = nil, customName: String? = nil, format: ArchiveFormat = .zip, cleanJunk: Bool = true) async throws -> URL {
        guard !items.isEmpty else {
            throw NSError(domain: "MacArchiveEngine", code: 400, userInfo: [NSLocalizedDescriptionKey: "Chưa chọn file hoặc thư mục để nén."])
        }

        isProcessing = true
        statusMessage = "Đang nén \(items.count) mục sang định dạng \(format.shortTitle)…"
        defer { isProcessing = false }

        let parentDir = outputFolder ?? items[0].deletingLastPathComponent()
        let defaultName: String
        if items.count == 1 {
            defaultName = items[0].deletingPathExtension().lastPathComponent
        } else {
            defaultName = "Archive_\(Date().formatted(.iso8601.year().month().day()))"
        }

        let safeName = (customName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? defaultName
        var finalArchiveURL = parentDir.appendingPathComponent("\(safeName).\(format.extensionName)")
        var counter = 1
        while FileManager.default.fileExists(atPath: finalArchiveURL.path) {
            finalArchiveURL = parentDir.appendingPathComponent("\(safeName)_\(counter).\(format.extensionName)")
            counter += 1
        }

        // Leave junk files (.DS_Store, AppleDouble "._*", __MACOSX) out of the archive
        // instead of deleting them from the user's folders.
        var args: [String]
        switch format {
        case .zip: args = ["-a", "-cf", finalArchiveURL.path]
        case .sevenZip: args = ["--format", "7zip", "-cf", finalArchiveURL.path]
        case .tarGz: args = ["-czf", finalArchiveURL.path]
        case .tarXz: args = ["-cJf", finalArchiveURL.path]
        case .tar: args = ["-cf", finalArchiveURL.path]
        }
        if cleanJunk {
            args += ["--no-mac-metadata", "--exclude", ".DS_Store", "--exclude", "Thumbs.db", "--exclude", "._*", "--exclude", "__MACOSX"]
        }
        // Each item is added relative to its own folder, so items from different
        // folders (or a custom output folder) resolve correctly.
        for item in items {
            args += ["-C", item.deletingLastPathComponent().path, item.lastPathComponent]
        }

        let result = try await Self.runTool("/usr/bin/tar", args)
        if result.status != 0 {
            try? FileManager.default.removeItem(at: finalArchiveURL)
            let errStr = result.output.isEmpty ? "Lỗi tạo file nén mã \(result.status)" : result.output
            statusMessage = "Nén thất bại: \(errStr.trimmingCharacters(in: .whitespacesAndNewlines))"
            throw NSError(domain: "MacArchiveEngine", code: Int(result.status), userInfo: [NSLocalizedDescriptionKey: errStr])
        }

        self.lastCreatedArchive = finalArchiveURL
        self.statusMessage = "Đã tạo file nén: \(finalArchiveURL.lastPathComponent)"
        if NSClassFromString("XCTestCase") == nil {
            NSWorkspace.shared.activateFileViewerSelecting([finalArchiveURL])
        }
        return finalArchiveURL
    }

    /// Runs a command-line tool off the main thread. Output is drained before waiting,
    /// so a chatty tool can never fill the pipe and deadlock.
    private nonisolated static func runTool(_ executable: String, _ arguments: [String]) async throws -> (status: Int32, output: String) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                let pipe = Pipe()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.standardOutput = pipe
                proc.standardError = pipe
                do {
                    try proc.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                continuation.resume(returning: (proc.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
