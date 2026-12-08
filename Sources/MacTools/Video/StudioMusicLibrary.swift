import SharedCore
import SwiftUI
import AVFoundation
import CryptoKit
import Combine

struct StudioMusicTrack: Identifiable, Encodable {
    let id: String
    let title: String
    let author: String
    let category: String
    let source: URL
    let download: URL
    let sha256: String
    let bytes: Int
    let duration: Double
    var fileName: String { id + "." + download.pathExtension }
    let license = "CC0 1.0"
}

struct StudioImportedMusic: Identifiable, Codable {
    let id: String
    let title: String
    let fileName: String
    let duration: Double
}

@MainActor
final class StudioMusicLibrary: ObservableObject {
    static let shared = StudioMusicLibrary()
    @Published private(set) var playingID: String?
    @Published private(set) var revision = 0
    @Published private(set) var imported: [StudioImportedMusic] = []
    private var player: AVAudioPlayer?
    private var rangeTask: Task<Void, Never>?
    let imports: URL
    let cache: URL
    init(cache: URL? = nil, imports: URL? = nil) {
        self.imports = imports ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TransTools/StudioMusic", isDirectory: true)
        self.cache = cache ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TransTools/StudioMusic", isDirectory: true)
        if let data = try? Data(contentsOf: self.imports.appendingPathComponent("index.json")),
           let items = try? JSONDecoder().decode([StudioImportedMusic].self, from: data) { imported = items }
    }
    func importedURL(_ item: StudioImportedMusic) -> URL { imports.appendingPathComponent(item.fileName) }

    nonisolated static func isOpaqueHashOrGeneratedName(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        // 64-character SHA256 hex digest
        if trimmed.count == 64 && trimmed.allSatisfy({ $0.isHexDigit }) { return true }
        // Standard 36-character UUID string or with file extension
        let stem = (trimmed as NSString).deletingPathExtension
        if UUID(uuidString: trimmed) != nil || UUID(uuidString: stem) != nil { return true }
        // Internal generated filenames like music-<UUID>, voice-<UUID>, bgm-<UUID>
        let lower = trimmed.lowercased()
        for prefix in ["music-", "voice-", "bgm-"] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count))
            let restStem = (rest as NSString).deletingPathExtension
            if UUID(uuidString: rest) != nil || UUID(uuidString: restStem) != nil { return true }
        }
        return false
    }

    nonisolated static func cleanDisplayFileName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading 36-char UUID + "-" prefix added when copying media to project folder
        if name.count > 37 {
            let prefix = String(name.prefix(36))
            let sepIdx = name.index(name.startIndex, offsetBy: 36)
            if name[sepIdx] == "-", UUID(uuidString: prefix) != nil {
                name = String(name.dropFirst(37))
            }
        }
        return name.isEmpty ? raw : name
    }

    func resolvedTitle(for sourceURL: URL, explicitTitle: String? = nil) -> String {
        if let explicitTitle {
            let trimmed = explicitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !Self.isOpaqueHashOrGeneratedName(trimmed) {
                return Self.cleanDisplayFileName(trimmed)
            }
        }
        if let track = StudioMusicCatalog.tracks.first(where: {
            localURL($0).standardizedFileURL == sourceURL.standardizedFileURL || $0.fileName == sourceURL.lastPathComponent
        }) {
            return track.title
        }
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        if let item = imported.first(where: {
            importedURL($0).standardizedFileURL == sourceURL.standardizedFileURL
            || $0.fileName == sourceURL.lastPathComponent
            || $0.id.caseInsensitiveCompare(stem) == .orderedSame
        }), !Self.isOpaqueHashOrGeneratedName(item.title) {
            return Self.cleanDisplayFileName(item.title)
        }
        let cleaned = Self.cleanDisplayFileName(stem)
        return cleaned.isEmpty ? "Nhạc nền" : cleaned
    }

    @discardableResult
    func importFile(_ url: URL, title: String? = nil) throws -> URL {
        // Catalogue downloads already have a managed library entry.
        if StudioMusicCatalog.tracks.contains(where: { localURL($0).standardizedFileURL == url.standardizedFileURL }) { return url }
        if let item = imported.first(where: { importedURL($0).standardizedFileURL == url.standardizedFileURL }) { return importedURL(item) }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if StudioMusicCatalog.tracks.contains(where: { Self.validates(data, track: $0) }) { return url }
        let id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let preferredTitle = resolvedTitle(for: url, explicitTitle: title)
        if let existingIndex = imported.firstIndex(where: { $0.id == id }) {
            if Self.isOpaqueHashOrGeneratedName(imported[existingIndex].title) && !Self.isOpaqueHashOrGeneratedName(preferredTitle) {
                imported[existingIndex] = StudioImportedMusic(
                    id: id,
                    title: preferredTitle,
                    fileName: imported[existingIndex].fileName,
                    duration: imported[existingIndex].duration
                )
                try? JSONEncoder().encode(imported).write(to: imports.appendingPathComponent("index.json"), options: .atomic)
            }
            return importedURL(imported[existingIndex])
        }
        let audio = try AVAudioPlayer(contentsOf: url)
        let item = StudioImportedMusic(id: id, title: preferredTitle,
                                       fileName: id + "." + url.pathExtension, duration: audio.duration)
        try FileManager.default.createDirectory(at: imports, withIntermediateDirectories: true)
        let destination = importedURL(item)
        try data.write(to: destination, options: .atomic)
        let updated = imported + [item]
        try JSONEncoder().encode(updated).write(to: imports.appendingPathComponent("index.json"), options: .atomic)
        imported = updated
        return destination
    }
    func previewImported(_ item: StudioImportedMusic) throws {
        stopPreview()
        player = try AVAudioPlayer(contentsOf: importedURL(item))
        player?.play(); playingID = item.id
    }
    nonisolated static func writeProvenance(source: URL, destination: URL) throws {
        guard let track = StudioMusicCatalog.tracks.first(where: { $0.fileName == source.lastPathComponent }),
              let data = try? Data(contentsOf: source), validates(data, track: track) else { return }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(track).write(to: destination.appendingPathExtension("source.json"), options: .atomic)
    }
    func localURL(_ track: StudioMusicTrack) -> URL { cache.appendingPathComponent(track.fileName) }
    func isDownloaded(_ track: StudioMusicTrack) -> Bool { FileManager.default.fileExists(atPath: localURL(track).path) }
    nonisolated static func validates(_ data: Data, track: StudioMusicTrack) -> Bool {
        data.count == track.bytes && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == track.sha256
    }
    func download(_ track: StudioMusicTrack) async throws -> URL {
        let destination = localURL(track)
        if let existing = try? Data(contentsOf: destination), Self.validates(existing, track: track) { return destination }
        let (data, response) = try await URLSession.shared.data(from: track.download)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200, Self.validates(data, track: track) else {
            throw NSError(domain: "StudioMusic", code: 1, userInfo: [NSLocalizedDescriptionKey: "Tệp tải về không khớp bản nhạc đã kiểm tra. Vui lòng thử lại sau."])
        }
        let temporary = try writeTemporary(data, track: track)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard try await AVURLAsset(url: temporary).load(.isPlayable) else {
            throw NSError(domain: "StudioMusic", code: 2, userInfo: [NSLocalizedDescriptionKey: "Định dạng nhạc chưa phát được trên máy này."])
        }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        revision += 1
        return destination
    }
    private func writeTemporary(_ data: Data, track: StudioMusicTrack) throws -> URL {
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let url = cache.appendingPathComponent("verify-" + UUID().uuidString + "-" + track.fileName)
        try data.write(to: url, options: .atomic)
        return url
    }
    func preview(_ track: StudioMusicTrack, url: URL) throws {
        stopPreview()
        player = try AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay(); player?.play(); playingID = track.id
    }
    func previewRange(url: URL, start: Double, end: Double) throws {
        stopPreview()
        let audio = try AVAudioPlayer(contentsOf: url)
        let range = ReelTimelineEngine.audioRange(start: start, end: end, sourceLength: audio.duration)
        audio.currentTime = range.lowerBound; player = audio; playingID = "range"; audio.play()
        rangeTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(range.upperBound-range.lowerBound)) } catch { return }
            guard let self, self.player === audio else { return }; self.stopPreview()
        }
    }
    func stopPreview() { rangeTask?.cancel(); rangeTask = nil; player?.stop(); player = nil; playingID = nil }
}

struct StudioMusicLibrarySheet: View {
    var initialCategory = "Tất cả"
    let onChoose: (URL, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = StudioMusicLibrary.shared
    @State private var search = ""
    @State private var category = "Tất cả"
    @State private var task: Task<Void, Never>?
    @State private var busyID: String?
    @State private var error: String?
    private var tracks: [StudioMusicTrack] {
        StudioMusicCatalog.tracks.filter { (category == "Tất cả" || $0.category == category) && (search.isEmpty || ($0.title + " " + $0.author).localizedCaseInsensitiveContains(search)) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("Kho nhạc").font(.title3.bold())
                Spacer()
                Button("Nhập từ máy", action: importMusic)
                Button("Đóng") { dismiss() }
            }
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StudioPalette.secondaryText)
                    TextField("Tìm bài hoặc tác giả…", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioPalette.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))

                Menu {
                    ForEach(["Tất cả", "Nhạc của tôi", "Piano", "Thư giãn", "Sôi động"], id: \.self) { cat in
                        Button(cat) { category = cat }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Nhóm: \(category)")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(StudioPalette.secondaryText)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(library.imported.filter { (category == "Tất cả" || category == "Nhạc của tôi") && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.headline).lineLimit(2)
                                Text("Nhạc của tôi · \(Int(item.duration)) giây").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(library.playingID == item.id ? "Dừng" : "Nghe thử") {
                                do { if library.playingID == item.id { library.stopPreview() } else { try library.previewImported(item) } }
                                catch { self.error = error.localizedDescription }
                            }
                            Button("Thêm vào video") { library.stopPreview(); onChoose(library.importedURL(item), item.title); dismiss() }
                        }
                        .padding(12)
                        .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
                    }
                    ForEach(tracks) { track in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.title).font(.headline)
                                    Text("\(track.author) · \(track.category) · \(Int(track.duration)) giây").font(.caption).foregroundStyle(StudioPalette.secondaryText)
                                    HStack { Text(track.license).font(.caption); Link("Nguồn & giấy phép", destination: track.source).font(.caption) }
                                }
                                Spacer()
                                if busyID == track.id { ProgressView().controlSize(.small); Button("Hủy") { task?.cancel() } }
                                else {
                                    Button(library.playingID == track.id ? "Dừng" : "Nghe thử") { run(track, choose: false) }
                                    Button(library.isDownloaded(track) ? "Thêm vào video" : "Tải & thêm") { run(track, choose: true) }
                                }
                            }
                        }.disabled(busyID != nil && busyID != track.id)
                        .padding(12)
                        .background(StudioPalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(StudioPalette.hairline, lineWidth: 1))
                    }
                    if tracks.isEmpty && library.imported.isEmpty { Text("Không tìm thấy bài phù hợp.").foregroundStyle(StudioPalette.secondaryText).padding() }
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Text("Nhạc CC0 đã tải dùng được offline. Bài được chọn sẽ được lưu cùng dự án.").font(.caption).foregroundStyle(StudioPalette.secondaryText)
        }
        .buttonStyle(StudioToolbarButtonStyle())
        .padding(TransToolsLayout.page).transToolsSheetSize(width: 720, height: 520)
        .studioPopoverSurface(background: StudioPalette.background)
        .onAppear { category = initialCategory }
        .onDisappear { task?.cancel(); library.stopPreview() }
    }
    private func importMusic() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.audio],
            allowsMultiple: true,
            message: "Chọn file âm thanh nhạc để nhập vào thư viện",
            prompt: "Nhập nhạc",
            preferredFolder: .downloads
        )
        guard panel.runModal() == .OK else { return }
        StudioFilePicker.rememberDirectory(from: panel.urls)
        do { for url in panel.urls { _ = try library.importFile(url) } }
        catch { self.error = "Không nhập được nhạc: \(error.localizedDescription)" }
    }
    private func run(_ track: StudioMusicTrack, choose: Bool) {
        if !choose && library.playingID == track.id { library.stopPreview(); return }
        task?.cancel(); library.stopPreview(); busyID = track.id; error = nil
        task = Task { @MainActor in
            defer { if busyID == track.id { busyID = nil } }
            do {
                let url = try await library.download(track)
                try Task.checkCancellation()
                if choose { library.stopPreview(); onChoose(url, track.title); dismiss() }
                else { try library.preview(track, url: url) }
            } catch is CancellationError {} catch {
                if !Task.isCancelled { self.error = "Chưa tải được nhạc: \(error.localizedDescription)" }
            }
        }
    }
}
