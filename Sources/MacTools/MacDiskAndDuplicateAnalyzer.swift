import Foundation
import AppKit
import CryptoKit

// MARK: - Disk Space & Duplicate File Analyzer (Phân tích dung lượng & Quét file trùng lặp)

public struct DiskUsageEntry: Identifiable, Hashable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let url: URL
    public let sizeBytes: Int64
    public let formattedSize: String
    public let fractionOfTotal: Double
    public let isDirectory: Bool
    public let childCount: Int

    public var colorTint: String {
        if sizeBytes > 5 * 1024 * 1024 * 1024 { return "red" } // > 5 GB
        if sizeBytes > 1 * 1024 * 1024 * 1024 { return "orange" } // > 1 GB
        if sizeBytes > 200 * 1024 * 1024 { return "yellow" } // > 200 MB
        return "teal"
    }
}

public struct DuplicateFileItem: Identifiable, Hashable {
    public var id: String { path }
    public let url: URL
    public let path: String
    public let name: String
    public let sizeBytes: Int64
    public let formattedSize: String
    public let modifiedDate: Date
    public var isOriginal: Bool
    public var isSelected: Bool
}

public struct DuplicateGroup: Identifiable, Hashable {
    public var id: String { hash }
    public let hash: String
    public let sizeBytes: Int64
    public let formattedSize: String
    public var files: [DuplicateFileItem]

    public var wastedBytes: Int64 {
        let duplicatesCount = max(0, files.count - 1)
        return Int64(duplicatesCount) * sizeBytes
    }

    public var formattedWastedSize: String {
        ByteCountFormatter.string(fromByteCount: wastedBytes, countStyle: .file)
    }
}

@MainActor
public final class MacDiskAndDuplicateAnalyzer: ObservableObject {
    public static let shared = MacDiskAndDuplicateAnalyzer()

    // Space Analysis State
    @Published public var isAnalyzingSpace: Bool = false
    @Published public var spaceScanProgress: Double = 0.0
    @Published public var currentAnalyzedFolder: URL?
    @Published public var diskUsageItems: [DiskUsageEntry] = []
    @Published public var totalScannedBytes: Int64 = 0

    // Duplicate Finder State
    @Published public var isScanningDuplicates: Bool = false
    @Published public var duplicateScanProgressText: String = ""
    @Published public var duplicateGroups: [DuplicateGroup] = []
    @Published public var totalWastedDuplicateBytes: Int64 = 0
    @Published public var statusMessage: String = ""

    // Undo Stack for cleanups
    public private(set) var lastRecycledDuplicates: [URL] = []

    public init() {}

    // MARK: - 1. Disk & Folder Space Analysis

    public func analyzeFolderSpace(at folder: URL) async {
        guard !isAnalyzingSpace else { return }
        isAnalyzingSpace = true
        currentAnalyzedFolder = folder
        diskUsageItems = []
        totalScannedBytes = 0
        statusMessage = "Đang quét dung lượng '\(folder.lastPathComponent)'…"

        let fileManager = FileManager.default

        let entries = await Task.detached(priority: .userInitiated) { () -> [DiskUsageEntry] in
            guard let contents = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: [.skipsHiddenFiles]) else {
                return []
            }

            var results: [(url: URL, size: Int64, isDir: Bool, count: Int)] = []
            var totalSum: Int64 = 0

            for item in contents {
                var isDir: ObjCBool = false
                if fileManager.fileExists(atPath: item.path, isDirectory: &isDir) {
                    let size: Int64
                    let count: Int
                    if isDir.boolValue {
                        let calc = Self.calculateFolderSizeFast(folder: item)
                        size = calc.size
                        count = calc.count
                    } else {
                        let attrs = try? fileManager.attributesOfItem(atPath: item.path)
                        size = (attrs?[.size] as? Int64) ?? 0
                        count = 1
                    }
                    totalSum += size
                    results.append((url: item, size: size, isDir: isDir.boolValue, count: count))
                }
            }

            // Sort largest to smallest
            results.sort { $0.size > $1.size }
            let safeTotal = max(1, totalSum)

            return results.map { item in
                DiskUsageEntry(
                    name: item.url.lastPathComponent,
                    path: item.url.path,
                    url: item.url,
                    sizeBytes: item.size,
                    formattedSize: ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file),
                    fractionOfTotal: Double(item.size) / Double(safeTotal),
                    isDirectory: item.isDir,
                    childCount: item.count
                )
            }
        }.value

        self.diskUsageItems = entries
        self.totalScannedBytes = entries.reduce(0) { $0 + $1.sizeBytes }
        self.isAnalyzingSpace = false
        self.statusMessage = "Đã phân tích \(entries.count) mục trong '\(folder.lastPathComponent)' (Tổng: \(ByteCountFormatter.string(fromByteCount: totalScannedBytes, countStyle: .file)))"
    }

    private nonisolated static func calculateFolderSizeFast(folder: URL) -> (size: Int64, count: Int) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return (0, 0) }

        var totalSize: Int64 = 0
        var totalCount: Int = 0

        for case let fileURL as URL in enumerator {
            if let resourceValues = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               resourceValues.isRegularFile == true,
               let size = resourceValues.fileSize {
                totalSize += Int64(size)
                totalCount += 1
            }
        }
        return (totalSize, totalCount)
    }

    // MARK: - 2. Duplicate Files Scanning (2-Stage Fast SHA-256)

    public func scanForDuplicates(in folder: URL, minimumSizeBytes: Int64 = 1024) async {
        guard !isScanningDuplicates else { return }
        isScanningDuplicates = true
        duplicateGroups = []
        totalWastedDuplicateBytes = 0
        statusMessage = "Đang quét danh sách file trong '\(folder.lastPathComponent)'…"

        let groups = await Task.detached(priority: .userInitiated) { () -> [DuplicateGroup] in
            let fm = FileManager.default
            guard let enumerator = fm.enumerator(
                at: folder,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return [] }

            // Stage 1: Group by file size
            var sizeBuckets: [Int64: [URL]] = [:]
            for case let fileURL as URL in enumerator {
                if let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                   vals.isRegularFile == true,
                   let size = vals.fileSize,
                   Int64(size) >= minimumSizeBytes {
                    sizeBuckets[Int64(size), default: []].append(fileURL)
                }
            }

            // Filter only candidates with >= 2 files of the same size
            let candidates = sizeBuckets.filter { $0.value.count >= 2 }
            guard !candidates.isEmpty else { return [] }

            // Stage 2: SHA-256 Hash Matching
            var hashBuckets: [String: [URL]] = [:]
            for (size, urls) in candidates {
                for url in urls {
                    if let fileHash = Self.computeSHA256(for: url) {
                        hashBuckets["\(size)_\(fileHash)", default: []].append(url)
                    }
                }
            }

            // Stage 3: Build duplicate groups
            var resultGroups: [DuplicateGroup] = []
            for (compositeHash, urls) in hashBuckets where urls.count >= 2 {
                let parts = compositeHash.split(separator: "_")
                let size = Int64(parts.first ?? "0") ?? 0
                let rawHash = String(parts.dropFirst().joined(separator: "_"))

                // Sort urls by modification date (oldest first is treated as original)
                let items: [DuplicateFileItem] = urls.compactMap { u in
                    let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
                    return DuplicateFileItem(
                        url: u,
                        path: u.path,
                        name: u.lastPathComponent,
                        sizeBytes: size,
                        formattedSize: ByteCountFormatter.string(fromByteCount: size, countStyle: .file),
                        modifiedDate: date,
                        isOriginal: false,
                        isSelected: false
                    )
                }.sorted { $0.modifiedDate < $1.modifiedDate }

                // Mark first item as original, all others as duplicate & selected by default
                var adjustedItems = items
                if !adjustedItems.isEmpty {
                    adjustedItems[0].isOriginal = true
                    for i in 1..<adjustedItems.count {
                        adjustedItems[i].isSelected = true
                    }
                }

                resultGroups.append(DuplicateGroup(
                    hash: rawHash,
                    sizeBytes: size,
                    formattedSize: ByteCountFormatter.string(fromByteCount: size, countStyle: .file),
                    files: adjustedItems
                ))
            }

            // Sort groups by wasted size descending
            resultGroups.sort { $0.wastedBytes > $1.wastedBytes }
            return resultGroups
        }.value

        self.duplicateGroups = groups
        self.totalWastedDuplicateBytes = groups.reduce(0) { $0 + $1.wastedBytes }
        self.isScanningDuplicates = false

        if groups.isEmpty {
            self.statusMessage = "Tuyệt vời! Không phát hiện file trùng lặp nào trong '\(folder.lastPathComponent)'."
        } else {
            let totalDupFiles = groups.reduce(0) { $0 + ($1.files.count - 1) }
            self.statusMessage = "Đã tìm thấy \(groups.count) nhóm trùng lặp (\(totalDupFiles) file bản sao, lãng phí \(ByteCountFormatter.string(fromByteCount: totalWastedDuplicateBytes, countStyle: .file)))"
        }
    }

    private nonisolated static func computeSHA256(for fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }

        var hasher = SHA256()
        let bufferSize = 1024 * 1024 // 1 MB chunk
        while true {
            let data = handle.readData(ofLength: bufferSize)
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 3. Clean Selected Duplicates Safely to Trash

    public func cleanSelectedDuplicates() -> (deletedCount: Int, freedBytes: Int64) {
        var toRecycle: [(url: URL, size: Int64)] = []
        var freedBytes: Int64 = 0

        for g in duplicateGroups {
            for f in g.files where !f.isOriginal && f.isSelected {
                toRecycle.append((f.url, f.sizeBytes))
            }
        }

        guard !toRecycle.isEmpty else {
            statusMessage = "Chưa có file bản sao nào được chọn để dọn dẹp."
            return (0, 0)
        }

        var successCount = 0
        var recycledURLs: [URL] = []
        var trashURLs: [URL] = []
        var failedCount = 0

        // Only ever move to the Trash. A volume without a Trash (network share, some
        // external disks) keeps its files rather than losing them permanently.
        for item in toRecycle {
            do {
                var inTrash: NSURL?
                try FileManager.default.trashItem(at: item.url, resultingItemURL: &inTrash)
                recycledURLs.append(item.url)
                if let inTrash { trashURLs.append(inTrash as URL) }
                freedBytes += item.size
                successCount += 1
            } catch {
                failedCount += 1
                print("Failed to move \(item.url.path) to Trash: \(error)")
            }
        }

        self.lastRecycledDuplicates = recycledURLs

        // Remove deleted items from local list
        var updatedGroups: [DuplicateGroup] = []
        for var g in duplicateGroups {
            g.files.removeAll { f in recycledURLs.contains(f.url) }
            if g.files.count >= 2 {
                updatedGroups.append(g)
            }
        }
        self.duplicateGroups = updatedGroups
        self.totalWastedDuplicateBytes = updatedGroups.reduce(0) { $0 + $1.wastedBytes }

        let freedStr = ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)
        if successCount > 0 {
            MacUtilitiesManager.shared.recordOperation(.duplicates, title: "Chuyển \(successCount) bản sao vào Thùng rác (\(freedStr))",
                                                       urls: trashURLs, count: successCount)
        }
        self.statusMessage = "Đã dọn dẹp an toàn \(successCount) file bản sao vào Thùng rác (Giải phóng \(freedStr))."
            + (failedCount > 0 ? " \(failedCount) file không chuyển được vào Thùng rác nên được giữ nguyên." : "")
        return (successCount, freedBytes)
    }

    public func selectAllDuplicates(keepOriginals: Bool = true) {
        for gIndex in duplicateGroups.indices {
            for fIndex in duplicateGroups[gIndex].files.indices {
                if duplicateGroups[gIndex].files[fIndex].isOriginal {
                    duplicateGroups[gIndex].files[fIndex].isSelected = false
                } else {
                    duplicateGroups[gIndex].files[fIndex].isSelected = true
                }
            }
        }
    }

    public func deselectAll() {
        for gIndex in duplicateGroups.indices {
            for fIndex in duplicateGroups[gIndex].files.indices {
                duplicateGroups[gIndex].files[fIndex].isSelected = false
            }
        }
    }
}
