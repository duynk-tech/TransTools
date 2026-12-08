import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor public final class DashboardAppearance: ObservableObject {
    public static let shared = DashboardAppearance()
    @Published public var mode: String { didSet { UserDefaults.standard.set(mode, forKey: "DashboardBackgroundMode") } }
    @Published public private(set) var image: NSImage?
    @Published public var error: String?
    private var imageURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools/Appearance/background.jpg")
    }
    private init() {
        mode = UserDefaults.standard.string(forKey: "DashboardBackgroundMode") ?? "auto"
        image = NSImage(contentsOf: imageURL)
        if mode == "photo", image == nil { mode = "auto" }
    }
    public func choosePhoto() {
        let panel = NSOpenPanel()
        StudioFilePicker.configure(
            panel,
            allowedTypes: [.image],
            allowsMultiple: false,
            message: "Chọn ảnh làm hình nền",
            prompt: "Chọn ảnh",
            preferredFolder: .pictures
        )
        guard panel.runModal() == .OK, let url = panel.url else { return }
        StudioFilePicker.rememberDirectory(from: [url])
        do {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2560
                  ] as CFDictionary),
                  let data = NSBitmapImageRep(cgImage: thumbnail).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try FileManager.default.createDirectory(at: imageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: imageURL, options: .atomic)
            image = NSImage(cgImage: thumbnail, size: .zero)
            mode = "photo"
        } catch { self.error = "Không mở được ảnh. Hãy chọn ảnh JPG, PNG hoặc HEIC khác." }
    }
    public func removePhoto() {
        do {
            if FileManager.default.fileExists(atPath: imageURL.path) {
                _ = try FileManager.default.trashItem(at: imageURL, resultingItemURL: nil)
            }
            image = nil; mode = "auto"
        } catch { self.error = "Chưa gỡ được ảnh nền. Bạn thử lại nhé." }
    }
}

public struct DashboardBackground: View {
    @ObservedObject private var appearance = DashboardAppearance.shared
    public init() {}
    public var body: some View {
        GeometryReader { geometry in
            if appearance.mode == "photo", let image = appearance.image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    .overlay(Color.white.opacity(0.68))
            } else if appearance.mode == "mint" {
                TransToolsTheme.background
            } else {
                MeetingGardenBackground(timeOfDay: appearance.mode)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

public struct DashboardAppearanceMenu: View {
    @ObservedObject private var appearance = DashboardAppearance.shared
    public init() {}
    public var body: some View {
        Menu {
            ForEach([("auto", "Thiên nhiên theo giờ"), ("morning", "Buổi sáng"), ("noon", "Buổi trưa"), ("afternoon", "Buổi chiều"), ("night", "Buổi tối"), ("mint", "Mint đơn giản")], id: \.0) { mode, title in
                Button { appearance.mode = mode } label: {
                    if appearance.mode == mode { Label(title, systemImage: "checkmark") }
                    else { Text(title) }
                }
            }
            Divider()
            Button("Chọn ảnh từ máy…") { appearance.choosePhoto() }
            if appearance.image != nil {
                Button("Dùng ảnh đã chọn") { appearance.mode = "photo" }
                Button("Gỡ ảnh nền", role: .destructive) { appearance.removePhoto() }
            }
        } label: {
            Image(systemName: "photo.on.rectangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TransToolsTheme.accent)
                .frame(width: 30, height: 30)
                .background(TransToolsTheme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TransToolsTheme.accent.opacity(0.24), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Giao diện")
        .help("Chọn hoạt cảnh hoặc ảnh nền cho các tab")
        .alert("Ảnh nền", isPresented: Binding(get: { appearance.error != nil }, set: { if !$0 { appearance.error = nil } })) {
            Button("Đóng", role: .cancel) { appearance.error = nil }
        } message: { Text(appearance.error ?? "") }
    }
}
