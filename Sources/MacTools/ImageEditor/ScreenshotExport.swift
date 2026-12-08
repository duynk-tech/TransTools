import SharedCore
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum ScreenshotFormat: String, CaseIterable, Identifiable {
    case png, jpeg, heic, pdf

    var id: String { rawValue }
    var title: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPG"
        case .heic: return "HEIC"
        case .pdf: return "PDF"
        }
    }
    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
    var type: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .pdf: return .pdf
        }
    }
    var isLossy: Bool { self == .jpeg || self == .heic }
    var hint: String {
        switch self {
        case .png: return "Sắc nét, giữ nền trong suốt"
        case .jpeg: return "Nhẹ, hợp gửi qua chat"
        case .heic: return "Nhẹ nhất, hợp lưu trữ trên Apple"
        case .pdf: return "Một trang PDF đúng kích thước ảnh"
        }
    }
}

/// Export choices remembered between sessions.
enum ScreenshotPreferences {
    static let formatKey = "TransTools_ScreenshotFormat"
    static let qualityKey = "TransTools_ScreenshotQuality"
    static let folderKey = "TransTools_ScreenshotExportFolder"
    static let retentionKey = "TransTools_ScreenshotRetentionDays"
    static let lastCleanupPromptKey = "TransTools_ScreenshotCleanupPromptDay"

    static var format: ScreenshotFormat {
        get { ScreenshotFormat(rawValue: UserDefaults.standard.string(forKey: formatKey) ?? "") ?? .png }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: formatKey) }
    }

    /// JPG/HEIC quality 0…1.
    static var quality: Double {
        get { (UserDefaults.standard.object(forKey: qualityKey) as? Double) ?? 0.85 }
        set { UserDefaults.standard.set(newValue, forKey: qualityKey) }
    }

    /// Folder for quick saves (Desktop by default).
    static var exportFolder: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: folderKey), FileManager.default.fileExists(atPath: path) {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        }
        set { UserDefaults.standard.set(newValue.path, forKey: folderKey) }
    }

    /// Days after which the library offers to clean up; 0 means never.
    static var retentionDays: Int {
        get { UserDefaults.standard.integer(forKey: retentionKey) }
        set { UserDefaults.standard.set(newValue, forKey: retentionKey) }
    }
}

enum ScreenshotExporter {
    /// Encoded file data. Raster formats carry their DPI so a Retina capture opens at its
    /// on-screen size; PDF pages are sized in points.
    static func data(_ image: CGImage, pointSize: CGSize, format: ScreenshotFormat, quality: Double = ScreenshotPreferences.quality) -> Data? {
        if format == .pdf { return pdfData(image, pointSize: pointSize) }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, format.type.identifier as CFString, 1, nil) else { return nil }
        let dpi = 72 * CGFloat(image.width) / max(pointSize.width, 1)
        var properties: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if format.isLossy { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private static func pdfData(_ image: CGImage, pointSize: CGSize) -> Data? {
        let output = NSMutableData()
        var box = CGRect(origin: .zero, size: pointSize)
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        context.beginPDFPage(nil)
        context.interpolationQuality = .high
        context.draw(image, in: box)
        context.endPDFPage()
        context.closePDF()
        return output as Data
    }

    static func write(_ image: CGImage, pointSize: CGSize, to url: URL, format: ScreenshotFormat,
                      quality: Double = ScreenshotPreferences.quality) throws {
        guard let data = data(image, pointSize: pointSize, format: format, quality: quality) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }

    /// `name.ext` in `folder`, or "name 2.ext", "name 3.ext"… so nothing is overwritten.
    static func uniqueURL(in folder: URL, name: String, format: ScreenshotFormat) -> URL {
        let base = ScreenshotLibrary.fileName(name)
        var url = folder.appendingPathComponent(base).appendingPathExtension(format.fileExtension)
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(counter)").appendingPathExtension(format.fileExtension)
            counter += 1
        }
        return url
    }

    /// Save panel with a format and quality picker. Returns the written file.
    @MainActor
    static func saveWithPanel(_ image: CGImage, pointSize: CGSize, name: String) -> URL? {
        let panel = NSSavePanel()
        let model = SaveAccessoryModel()
        panel.title = "Lưu ảnh"
        panel.directoryURL = ScreenshotPreferences.exportFolder
        panel.allowedContentTypes = [model.format.type]
        panel.nameFieldStringValue = ScreenshotLibrary.fileName(name) + "." + model.format.fileExtension
        panel.canCreateDirectories = true
        let accessory = NSHostingView(rootView: SaveAccessoryView(model: model) { format in
            panel.allowedContentTypes = [format.type]
            let stem = (panel.nameFieldStringValue as NSString).deletingPathExtension
            panel.nameFieldStringValue = stem + "." + format.fileExtension
        })
        accessory.frame = NSRect(x: 0, y: 0, width: 420, height: model.format.isLossy ? 86 : 52)
        model.onLayoutChange = { lossy in accessory.setFrameSize(NSSize(width: 420, height: lossy ? 86 : 52)) }
        panel.accessoryView = accessory
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        ScreenshotPreferences.format = model.format
        ScreenshotPreferences.quality = model.quality
        do {
            try write(image, pointSize: pointSize, to: url, format: model.format, quality: model.quality)
            return url
        } catch {
            MacUtilitiesManager.shared.notify("Không lưu được ảnh: \(error.localizedDescription)", isError: true)
            return nil
        }
    }

    /// macOS share menu for files, shown at the pointer in the key window.
    @MainActor
    static func share(_ urls: [URL]) {
        guard !urls.isEmpty, let view = NSApp.keyWindow?.contentView else { return }
        let picker = NSSharingServicePicker(items: urls)
        let point = view.convert(NSApp.keyWindow?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        picker.show(relativeTo: NSRect(origin: point, size: CGSize(width: 1, height: 1)), of: view, preferredEdge: .minY)
    }
}

final class SaveAccessoryModel: ObservableObject {
    @Published var format = ScreenshotPreferences.format
    @Published var quality = ScreenshotPreferences.quality
    var onLayoutChange: ((Bool) -> Void)?
}

private struct SaveAccessoryView: View {
    @ObservedObject var model: SaveAccessoryModel
    var onFormatChange: (ScreenshotFormat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Định dạng:")
                TransToolsPickerMenu(title: "Định dạng", selection: $model.format, current: model.format.title, size: .compact) {
                    ForEach(ScreenshotFormat.allCases) { Text($0.title).tag($0) }
                }
                Text(model.format.hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if model.format.isLossy {
                HStack {
                    Text("Chất lượng:")
                    Slider(value: $model.quality, in: 0.4...1)
                        .frame(width: 180)
                    Text("\(Int(model.quality * 100))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: model.format) { _, format in
            onFormatChange(format)
            model.onLayoutChange?(format.isLossy)
        }
    }
}
