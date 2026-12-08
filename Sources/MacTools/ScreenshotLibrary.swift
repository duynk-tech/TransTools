import SharedCore
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// Non-destructive edits saved next to the original capture. Later phases add crop,
/// colour and background settings; every field decodes with a default so older items open.
struct ScreenshotEdits: Codable, Equatable {
    var annotations: [AnnotationElement] = []
    var look = ImageLook()

    init(annotations: [AnnotationElement] = [], look: ImageLook = ImageLook()) {
        self.annotations = annotations
        self.look = look
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        annotations = try c.decodeIfPresent([AnnotationElement].self, forKey: .annotations) ?? []
        look = try c.decodeIfPresent(ImageLook.self, forKey: .look) ?? ImageLook()
    }

    var isEmpty: Bool { annotations.isEmpty && look.isDefault }
}

struct ScreenshotItem: Codable, Identifiable, Equatable {
    var schemaVersion = 1
    var id = UUID()
    var createdAt = Date()
    var title: String
    var pixelWidth: Int
    var pixelHeight: Int
    /// Size in points, so a Retina capture opens at its on-screen size.
    var pointWidth: Double
    var pointHeight: Double
    var isFavorite = false
    var ocrText: String?
    var edits = ScreenshotEdits()
    var trashedAt: Date?
    var source: Source = .capture

    /// Where the image came from: a screen capture or a photo the user imported.
    enum Source: String, Codable { case capture, imported }

    var pointSize: CGSize { CGSize(width: pointWidth, height: pointHeight) }
    var isEdited: Bool { !edits.isEmpty }
    var dimensionText: String { "\(pixelWidth)×\(pixelHeight)" }

    init(title: String, pixelWidth: Int, pixelHeight: Int, pointSize: CGSize) {
        self.title = title
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointSize.width
        self.pointHeight = pointSize.height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Ảnh chụp"
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 0
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 0
        pointWidth = try c.decodeIfPresent(Double.self, forKey: .pointWidth) ?? Double(pixelWidth)
        pointHeight = try c.decodeIfPresent(Double.self, forKey: .pointHeight) ?? Double(pixelHeight)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        ocrText = try c.decodeIfPresent(String.self, forKey: .ocrText)
        edits = try c.decodeIfPresent(ScreenshotEdits.self, forKey: .edits) ?? ScreenshotEdits()
        trashedAt = try c.decodeIfPresent(Date.self, forKey: .trashedAt)
        source = (try? c.decodeIfPresent(Source.self, forKey: .source)) ?? .capture
    }

    static func defaultTitle(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "'Ảnh chụp' dd-MM-yyyy 'lúc' HH.mm.ss"
        return formatter.string(from: date)
    }
}

// MARK: - Store

/// One folder per capture: the untouched original, a small thumbnail and the item's JSON.
struct ScreenshotStore {
    let root: URL

    init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TransTools/Screenshots", isDirectory: true)) {
        self.root = root
    }

    func folder(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func originalURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("original.png") }
    func thumbnailURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("thumb.jpg") }
    private func itemURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("item.json") }

    /// Writes a new capture and returns its item.
    func add(_ image: CGImage, pointSize: CGSize, title: String = ScreenshotItem.defaultTitle()) throws -> ScreenshotItem {
        let item = ScreenshotItem(title: title, pixelWidth: image.width, pixelHeight: image.height, pointSize: pointSize)
        try FileManager.default.createDirectory(at: folder(item.id), withIntermediateDirectories: true)
        try Self.write(image, to: originalURL(item.id), type: .png)
        try writeThumbnail(image, for: item.id)
        try save(item)
        return item
    }

    func save(_ item: ScreenshotItem) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(item).write(to: itemURL(item.id), options: .atomic)
    }

    func items() -> [ScreenshotItem] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { url in
            guard let data = try? Data(contentsOf: url.appendingPathComponent("item.json")),
                  let item = try? decoder.decode(ScreenshotItem.self, from: data) else { return nil }
            return item
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    /// Permanently removes a capture. Only used after the user confirms emptying the app's trash.
    func remove(_ id: UUID) throws {
        try FileManager.default.removeItem(at: folder(id))
    }

    func original(_ id: UUID) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(originalURL(id) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func writeThumbnail(_ image: CGImage, for id: UUID) throws {
        try Self.write(Self.downscaled(image, maxPixel: 520) ?? image, to: thumbnailURL(id), type: .jpeg, quality: 0.82)
    }

    func bytesOnDisk(_ id: UUID) -> Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(id), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double = 1) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func downscaled(_ image: CGImage, maxPixel: Int) -> CGImage? {
        let scale = min(1, Double(maxPixel) / Double(max(image.width, image.height)))
        guard scale < 1 else { return image }
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}

// MARK: - Library

@MainActor
final class ScreenshotLibrary: ObservableObject {
    static let shared = ScreenshotLibrary()

    enum Filter: String, CaseIterable { case all = "Tất cả", favorites = "★ Yêu thích", edited = "Đã chỉnh" }
    enum SourceFilter: String, CaseIterable { case all = "Mọi nguồn", captures = "Chụp màn hình", imported = "Ảnh nhập" }

    @Published private(set) var items: [ScreenshotItem] = []
    @Published var searchText = ""
    @Published var filter: Filter = .all
    @Published var sourceFilter: SourceFilter = .all
    /// The image open in the editor inside the Ảnh page, if any.
    @Published private(set) var editing: EditingSession?

    struct EditingSession: Equatable {
        let item: ScreenshotItem
        let image: NSImage
        static func == (a: Self, b: Self) -> Bool { a.item.id == b.item.id }
    }

    /// Opens a capture in the editor inside the Ảnh page.
    func beginEditing(_ item: ScreenshotItem) {
        guard editing?.item.id != item.id, let image = baseImage(item) else { return }
        editing = EditingSession(item: item, image: image)
    }

    func endEditing() {
        editing = nil
    }
    @Published var selection: Set<UUID> = []
    /// Items moved to the app's trash by the last action, for "Hoàn tác".
    @Published private(set) var lastTrashed: [UUID] = []

    let store: ScreenshotStore
    /// Off in tests, so no Vision work keeps running after a test ends.
    private let recognizesText: Bool
    private let thumbnails = NSCache<NSUUID, NSImage>()
    private var loaded = false

    init(store: ScreenshotStore = ScreenshotStore(), recognizesText: Bool = true) {
        self.store = store
        self.recognizesText = recognizesText
    }

    func loadIfNeeded() {
        guard !loaded else { return }
        reload()
    }

    func reload() {
        loaded = true
        items = store.items()
    }

    // MARK: Queries

    var activeItems: [ScreenshotItem] { items.filter { $0.trashedAt == nil } }
    var trashedItems: [ScreenshotItem] { items.filter { $0.trashedAt != nil } }

    /// Active items matching the filter and the search (title or recognised text).
    var visibleItems: [ScreenshotItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return activeItems.filter { item in
            switch filter {
            case .all: break
            case .favorites: guard item.isFavorite else { return false }
            case .edited: guard item.isEdited else { return false }
            }
            switch sourceFilter {
            case .all: break
            case .captures: guard item.source == .capture else { return false }
            case .imported: guard item.source == .imported else { return false }
            }
            guard !query.isEmpty else { return true }
            return item.title.localizedCaseInsensitiveContains(query)
                || (item.ocrText?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    /// Visible items grouped by day, newest first.
    var sections: [(title: String, items: [ScreenshotItem])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: visibleItems) { calendar.startOfDay(for: $0.createdAt) }
        return groups.keys.sorted(by: >).map { day in
            (Self.dayTitle(day, calendar: calendar), groups[day] ?? [])
        }
    }

    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "HÔM NAY" }
        if calendar.isDateInYesterday(day) { return "HÔM QUA" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "vi_VN")
        formatter.dateFormat = "EEEE, dd/MM/yyyy"
        return formatter.string(from: day).uppercased()
    }

    var totalBytes: Int64 { activeItems.reduce(0) { $0 + store.bytesOnDisk($1.id) } }

    func item(_ id: UUID) -> ScreenshotItem? { items.first { $0.id == id } }

    func thumbnail(for id: UUID) -> NSImage? {
        if let cached = thumbnails.object(forKey: id as NSUUID) { return cached }
        guard let image = NSImage(contentsOf: store.thumbnailURL(id)) else { return nil }
        thumbnails.setObject(image, forKey: id as NSUUID)
        return image
    }

    // MARK: Adding

    /// Saves a capture and starts text recognition in the background.
    @discardableResult
    func add(_ image: CGImage, pointSize: CGSize) -> ScreenshotItem? {
        loadIfNeeded()
        guard let item = try? store.add(image, pointSize: pointSize) else { return nil }
        items.insert(item, at: 0)
        recognizeText(for: item.id, image: image)
        return item
    }

    /// Imports a photo or image file (RAW included, via ImageIO), upright as its EXIF says.
    func importImage(at url: URL) -> ScreenshotItem? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return importImage(source, title: url.deletingPathExtension().lastPathComponent)
    }

    /// Decode and persist large photos away from the UI thread. Publish only complete items.
    func importImageInBackground(at url: URL) async -> ScreenshotItem? {
        loadIfNeeded()
        let store = store
        let result = await Task.detached(priority: .userInitiated) { () -> ScreenshotItem? in
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            return autoreleasepool {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let (image, size) = Self.upright(source) else { return nil }
                do {
                    var item = try store.add(image, pointSize: size, title: url.deletingPathExtension().lastPathComponent)
                    item.source = .imported
                    try store.save(item)
                    return item
                } catch { return nil }
            }
        }.value
        guard let item = result else { return nil }
        items.insert(item, at: 0)
        if recognizesText {
            // OCR needs only a bounded image, not a second full-resolution decode on the UI thread.
            if let thumbnail = thumbnail(for: item.id)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                recognizeText(for: item.id, image: thumbnail)
            }
        }
        return item
    }

    func importImageInBackground(data: Data, title: String) async -> ScreenshotItem? {
        loadIfNeeded()
        let store = store
        let result = await Task.detached(priority: .userInitiated) { () -> ScreenshotItem? in
            autoreleasepool {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let (image, size) = Self.upright(source) else { return nil }
                do {
                    var item = try store.add(image, pointSize: size, title: title)
                    item.source = .imported
                    try store.save(item)
                    return item
                } catch { return nil }
            }
        }.value
        guard let item = result else { return nil }
        items.insert(item, at: 0)
        if recognizesText, let image = thumbnail(for: item.id)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            recognizeText(for: item.id, image: image)
        }
        return item
    }

    /// Imports image data, such as a photo picked from the Photos app.
    func importImage(data: Data, title: String) -> ScreenshotItem? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return importImage(source, title: title)
    }

    private func importImage(_ source: CGImageSource, title: String) -> ScreenshotItem? {
        guard let (image, pointSize) = Self.upright(source), var item = add(image, pointSize: pointSize) else { return nil }
        item.title = title
        item.source = .imported
        update(item)
        return item
    }

    /// The first image with its EXIF orientation applied, and its size in points (from its DPI).
    nonisolated static func upright(_ source: CGImageSource) -> (CGImage, CGSize)? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0, height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1)]
        guard let image = (width > 0 ? CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) : nil)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let dpi = properties[kCGImagePropertyDPIWidth] as? Double ?? 72
        let scale = dpi > 72 ? 72 / dpi : 1
        return (image, CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale))
    }

    /// Applies a photo change (a preset) to several images; thumbnails re-render in the background.
    func applyPhotoEdits(to ids: Set<UUID>, _ change: (inout PhotoEdits) -> Void) {
        var changed: [ScreenshotItem] = []
        for id in ids {
            guard var item = item(id) else { continue }
            change(&item.edits.look.photo)
            update(item)
            changed.append(item)
        }
        let store = store
        for item in changed {
            Task.detached(priority: .utility) {
                guard let original = store.original(item.id) else { return }
                let small = ImageRenderPipeline.downscaled(original, maxSide: 1400)
                guard let rendered = ImageRenderPipeline.render(original: small, pointSize: item.pointSize, edits: item.edits, maskKey: item.id.uuidString) else { return }
                await MainActor.run {
                    try? self.store.writeThumbnail(rendered, for: item.id)
                    self.thumbnails.removeObject(forKey: item.id as NSUUID)
                    self.objectWillChange.send()
                }
            }
        }
    }

    private func recognizeText(for id: UUID, image: CGImage) {
        guard recognizesText else { return }
        Task.detached(priority: .utility) {
            let text = await VisionOCRHelper.recognizeText(cgImage: image).text
            await MainActor.run {
                guard var item = self.item(id) else { return }
                item.ocrText = text
                self.update(item)
            }
        }
    }

    // MARK: Editing

    func update(_ item: ScreenshotItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index] = item
        try? store.save(item)
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var item = item(id) else { return }
        item.title = trimmed
        update(item)
    }

    func toggleFavorite(_ ids: Set<UUID>) {
        let makeFavorite = ids.contains { item($0)?.isFavorite == false }
        for id in ids {
            guard var item = item(id) else { continue }
            item.isFavorite = makeFavorite
            update(item)
        }
    }

    /// Saves the editor's edits and refreshes the thumbnail from the rendered result.
    func saveEdits(_ id: UUID, edits: ScreenshotEdits, rendered: CGImage? = nil) {
        guard var item = item(id) else { return }
        item.edits = edits
        update(item)
        if let source = rendered ?? renderedImage(item) {
            try? store.writeThumbnail(source, for: id)
            thumbnails.removeObject(forKey: id as NSUUID)
            objectWillChange.send()
        }
    }

    func duplicate(_ id: UUID) {
        guard let original = item(id), let image = store.original(id),
              var copy = add(image, pointSize: original.pointSize) else { return }
        copy.title = original.title + " (bản sao)"
        copy.edits = original.edits
        copy.ocrText = original.ocrText
        update(copy)
        if let rendered = renderedImage(copy) { try? store.writeThumbnail(rendered, for: copy.id) }
    }

    // MARK: Rendering & sharing

    func baseImage(_ item: ScreenshotItem) -> NSImage? {
        guard let cg = store.original(item.id) else { return nil }
        return NSImage(cgImage: cg, size: item.pointSize)
    }

    /// The capture with its edits applied, at full resolution.
    func renderedImage(_ item: ScreenshotItem) -> CGImage? {
        guard let original = store.original(item.id) else { return nil }
        guard item.isEdited else { return original }
        return ImageRenderPipeline.render(original: original, pointSize: item.pointSize, edits: item.edits, maskKey: item.id.uuidString)
    }

    /// Point size of the rendered capture (for pasteboard images and pins).
    func renderedPointSize(_ item: ScreenshotItem, image: CGImage) -> CGSize {
        let pixelsPerPoint = CGFloat(item.pixelWidth) / max(CGFloat(item.pointWidth), 1)
        return CGSize(width: CGFloat(image.width) / pixelsPerPoint, height: CGFloat(image.height) / pixelsPerPoint)
    }

    /// A PNG of the edited capture in a temporary folder, for drag and drop and sharing.
    /// The edited capture as a file in the preferred format, in a temporary folder, for drag
    /// and drop and sharing.
    func exportFile(_ item: ScreenshotItem, format: ScreenshotFormat = ScreenshotPreferences.format) -> URL? {
        guard let image = renderedImage(item) else { return nil }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("TransToolsScreenshots", isDirectory: true)
            .appendingPathComponent(item.id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(Self.fileName(item.title)).appendingPathExtension(format.fileExtension)
        do {
            try ScreenshotExporter.write(image, pointSize: renderedPointSize(item, image: image), to: url, format: format)
            return url
        } catch { return nil }
    }

    /// Writes the capture into the quick-save folder without asking, never overwriting.
    @discardableResult
    func quickSave(_ item: ScreenshotItem, format: ScreenshotFormat = ScreenshotPreferences.format) -> URL? {
        guard let image = renderedImage(item) else { return nil }
        let url = ScreenshotExporter.uniqueURL(in: ScreenshotPreferences.exportFolder, name: item.title, format: format)
        do {
            try ScreenshotExporter.write(image, pointSize: renderedPointSize(item, image: image), to: url, format: format)
            MacUtilitiesManager.shared.recordOperation(.screenshotExport, title: "Lưu \(url.lastPathComponent)", urls: [url])
            return url
        } catch {
            MacUtilitiesManager.shared.notify("Không lưu được ảnh: \(error.localizedDescription)", isError: true)
            return nil
        }
    }

    /// Asks for a folder, then writes every chosen capture there in the preferred format.
    func exportItems(_ ids: Set<UUID>) {
        let chosen = activeItems.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.title = "Chọn thư mục để xuất \(chosen.count) ảnh"
        panel.prompt = "Xuất vào đây"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = ScreenshotPreferences.exportFolder
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let format = ScreenshotPreferences.format
        var written: [URL] = []
        for item in chosen {
            guard let image = renderedImage(item) else { continue }
            let url = ScreenshotExporter.uniqueURL(in: folder, name: item.title, format: format)
            if (try? ScreenshotExporter.write(image, pointSize: renderedPointSize(item, image: image), to: url, format: format)) != nil {
                written.append(url)
            }
        }
        MacUtilitiesManager.shared.recordOperation(.screenshotExport, title: "Xuất \(written.count) ảnh \(format.title) vào \(folder.lastPathComponent)",
                                                   urls: written)
        MacUtilitiesManager.shared.notify("Đã xuất \(written.count) ảnh \(format.title) vào \(folder.lastPathComponent).")
        if !written.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(written) }
    }

    func share(_ ids: Set<UUID>) {
        let urls = activeItems.filter { ids.contains($0.id) }.compactMap { exportFile($0) }
        ScreenshotExporter.share(urls)
    }

    /// The editor's latest edits, in memory right away so drag, share and copy never use a
    /// stale version while the disk save is still debounced.
    func stage(_ id: UUID, edits: ScreenshotEdits) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].edits != edits else { return }
        items[index].edits = edits
    }

    nonisolated static func fileName(_ title: String) -> String {
        let cleaned = title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        return cleaned.isEmpty ? "Ảnh chụp" : cleaned
    }

    func copyToPasteboard(_ item: ScreenshotItem) {
        guard let image = renderedImage(item) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: renderedPointSize(item, image: image))])
    }

    @discardableResult
    func saveAs(_ item: ScreenshotItem) -> URL? {
        guard let image = renderedImage(item),
              let url = ScreenshotExporter.saveWithPanel(image, pointSize: renderedPointSize(item, image: image), name: item.title) else { return nil }
        MacUtilitiesManager.shared.recordOperation(.screenshotExport, title: "Lưu \(url.lastPathComponent)", urls: [url])
        return url
    }

    func revealInFinder(_ item: ScreenshotItem) {
        NSWorkspace.shared.activateFileViewerSelecting([store.originalURL(item.id)])
    }

    func pin(_ item: ScreenshotItem) {
        guard let image = renderedImage(item) else { return }
        PinnedScreenshotPanelController.shared.pin(image: NSImage(cgImage: image, size: renderedPointSize(item, image: image)))
    }

    // MARK: Trash

    /// Moves items to the app's trash; they stay on disk until the trash is emptied.
    func moveToTrash(_ ids: Set<UUID>) {
        let now = Date()
        var moved: [UUID] = []
        for id in ids {
            guard var item = item(id), item.trashedAt == nil else { continue }
            item.trashedAt = now
            update(item)
            moved.append(id)
        }
        lastTrashed = moved
        selection.subtract(ids)
    }

    func undoTrash() {
        restore(Set(lastTrashed))
        lastTrashed = []
    }

    func restore(_ ids: Set<UUID>) {
        for id in ids {
            guard var item = item(id) else { continue }
            item.trashedAt = nil
            update(item)
        }
    }

    /// Captures older than `days` that are not favourites.
    func itemsOlder(thanDays days: Int, now: Date = Date()) -> [ScreenshotItem] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return activeItems.filter { !$0.isFavorite && $0.createdAt < cutoff }
    }

    /// With automatic cleanup on, offers (at most once a day) to move captures older than the
    /// chosen age to the trash. It always asks; nothing is removed silently.
    func promptAutoCleanupIfNeeded(now: Date = Date()) {
        let days = ScreenshotPreferences.retentionDays
        guard days > 0, !itemsOlder(thanDays: days, now: now).isEmpty else { return }
        let today = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        guard UserDefaults.standard.double(forKey: ScreenshotPreferences.lastCleanupPromptKey) < today else { return }
        UserDefaults.standard.set(today, forKey: ScreenshotPreferences.lastCleanupPromptKey)
        confirmCleanup(olderThanDays: days)
    }

    /// Asks first, then moves old captures (never favourites) to the app's trash.
    func confirmCleanup(olderThanDays days: Int) {
        let old = itemsOlder(thanDays: days)
        guard !old.isEmpty else {
            MacUtilitiesManager.shared.notify("Không có ảnh nào cũ hơn \(days) ngày.")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Chuyển \(old.count) ảnh cũ hơn \(days) ngày vào Thùng rác?"
        alert.informativeText = "Ảnh ★ yêu thích được giữ lại. Bạn vẫn khôi phục được từ Thùng rác của thư viện."
        alert.addButton(withTitle: "Chuyển vào Thùng rác")
        alert.addButton(withTitle: "Huỷ")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        moveToTrash(Set(old.map(\.id)))
    }

    /// Permanently deletes everything in the app's trash after confirmation.
    func confirmEmptyTrash() {
        let trashed = trashedItems
        guard !trashed.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Xoá vĩnh viễn \(trashed.count) ảnh trong Thùng rác?"
        alert.informativeText = "Không thể hoàn tác."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Xoá vĩnh viễn")
        alert.addButton(withTitle: "Huỷ")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for item in trashed {
            try? store.remove(item.id)
            thumbnails.removeObject(forKey: item.id as NSUUID)
        }
        items.removeAll { $0.trashedAt != nil }
        lastTrashed = []
    }
}
