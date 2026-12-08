import SharedCore
import AppKit
import AVKit
import SwiftUI

// MARK: - Preview Render

/// Plays the reel exactly as it will be exported (texts burned in, full effects and audio mix),
/// optionally under a mock TikTok / Reels / Shorts interface.
struct ReelRenderPreviewSheet: View {
    @ObservedObject var model: ReelEditorModel
    var onUseCover: (Double) -> Void
    var onPublish: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var ready = false
    @State private var error: String?
    @State private var fullQuality = true
    @State private var loop = true
    @State private var mockPlatform: ReelExportOptions.Platform?
    @State private var time = 0.0
    @State private var duration = 0.0
    @State private var playing = false
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "play.tv.fill").foregroundStyle(TransToolsTheme.accent)
                Text("Xem thử bản Render").font(.system(size: 14, weight: .bold))
                Text(fullQuality ? "Full HD · giống file xuất" : "Nhanh · 540p")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(StudioPalette.raised, in: Capsule())
                Spacer()
                Picker("", selection: $fullQuality) {
                    Text("Full HD").tag(true)
                    Text("Nhanh").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 15)) }
                    .buttonStyle(.plain).foregroundStyle(StudioPalette.secondaryText)
                    .keyboardShortcut(.cancelAction)
            }

            HStack(alignment: .top, spacing: 14) {
                // Player
                GeometryReader { proxy in
                    let size = model.project.renderSize
                    let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
                    let frame = CGSize(width: size.width * scale, height: size.height * scale)
                    ZStack {
                        Color.black
                        VideoPlayer(player: player)
                            .disabled(true)
                        if let mockPlatform { ReelSocialMockOverlay(platform: mockPlatform, project: model.project) }
                        if !ready && error == nil {
                            VStack(spacing: 8) {
                                ProgressView().controlSize(.large)
                                Text("Đang kết xuất bản xem thử…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.8))
                            }
                        }
                        if let error {
                            Label(error, systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: 11)).foregroundStyle(.orange).padding()
                        }
                    }
                    .frame(width: frame.width, height: frame.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { togglePlay() }
                }
                .frame(minWidth: 300, maxWidth: .infinity)

                // Side tools
                VStack(alignment: .leading, spacing: 10) {
                    Text("MÔ PHỎNG GIAO DIỆN").font(.system(size: 10, weight: .bold)).foregroundStyle(StudioPalette.secondaryText)
                    VStack(spacing: 5) {
                        mockButton(nil, title: "Không phủ", icon: "rectangle")
                        ForEach(ReelExportOptions.Platform.allCases) { p in mockButton(p, title: p.title, icon: p.icon) }
                    }
                    Text("Kiểm tra chữ và chủ thể có bị nút Tim, Bình luận hay dòng mô tả che không.")
                        .font(.system(size: 10)).foregroundStyle(StudioPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider().overlay(StudioPalette.hairline)
                    Toggle("Phát lặp lại", isOn: $loop).toggleStyle(.switch).controlSize(.small)

                    Button {
                        onUseCover(time)
                        model.exportMessage = String(format: "✓ Đã chọn khung %.1f s làm ảnh bìa", time)
                    } label: {
                        Label("Chọn khung này làm ảnh bìa", systemImage: "photo.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .disabled(!ready)

                    Button {
                        player.pause()
                        onUseCover(time)
                        dismiss()
                        onPublish()
                    } label: {
                        Label("Xuất Video…", systemImage: "paperplane.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                    Spacer()
                }
                .frame(width: 210)
            }

            // Transport
            HStack(spacing: 10) {
                Button { togglePlay() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 13, weight: .bold))
                        .frame(width: 30, height: 30).background(StudioPalette.fillStrong, in: Circle())
                }
                .buttonStyle(.plain).disabled(!ready)
                .keyboardShortcut(.space, modifiers: [])
                Text(ReelEditorView.time(time)).font(.system(size: 11).monospacedDigit()).foregroundStyle(StudioPalette.secondaryText)
                Slider(value: Binding(get: { time }, set: { seek($0) }), in: 0...max(0.1, duration))
                    .controlSize(.small).disabled(!ready)
                Text(ReelEditorView.time(duration)).font(.system(size: 11).monospacedDigit()).foregroundStyle(StudioPalette.secondaryText)
            }
        }
        .padding(18)
        .transToolsSheetSize(width: 760, height: 660)
        .studioPopoverSurface()
        .task(id: fullQuality) { await build() }
        .onDisappear { teardown() }
    }

    private func mockButton(_ platform: ReelExportOptions.Platform?, title: String, icon: String) -> some View {
        let active = mockPlatform == platform
        return Button { mockPlatform = platform } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11)).frame(width: 16)
                Text(title).font(.system(size: 11, weight: active ? .bold : .medium))
                Spacer()
                if active { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
            }
            .padding(.horizontal, 8).frame(height: 26)
            .background(active ? TransToolsTheme.accent.opacity(0.25) : StudioPalette.raised, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? TransToolsTheme.accent : StudioPalette.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private func build() async {
        ready = false; error = nil
        player.pause()
        model.player.pause()
        StudioMusicLibrary.shared.stopPreview()
        let snapshot = model.project
        guard !snapshot.clips.isEmpty else { error = "Reel chưa có ảnh hoặc video."; return }
        do {
            let composition = try await ReelComposition.make(project: snapshot, scale: fullQuality ? 1 : 0.5, burnTexts: true)
            try Task.checkCancellation()
            let item = AVPlayerItem(asset: composition.asset)
            item.videoComposition = composition.video
            item.audioMix = composition.audioMix
            item.audioTimePitchAlgorithm = .spectral
            teardownObservers()
            player.replaceCurrentItem(with: item)
            duration = snapshot.duration
            installObservers(item)
            ready = true
            player.play()
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func installObservers(_ item: AVPlayerItem) {
        let p = player
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { t in
            MainActor.assumeIsolated {
                time = t.seconds.isFinite ? t.seconds : 0
                playing = p.rate != 0
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { _ in
            MainActor.assumeIsolated {
                if loop { p.seek(to: .zero); p.play() } else { playing = false }
            }
        }
    }

    private func teardownObservers() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil; endObserver = nil
    }

    private func teardown() {
        player.pause()
        teardownObservers()
        player.replaceCurrentItem(with: nil)
    }

    private func togglePlay() {
        guard ready else { return }
        if player.rate != 0 { player.pause(); playing = false }
        else {
            if time >= duration - 0.05 { player.seek(to: .zero) }
            player.play(); playing = true
        }
    }

    private func seek(_ t: Double) {
        time = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

/// Simplified TikTok / Reels / Shorts interface drawn over the preview.
struct ReelSocialMockOverlay: View {
    let platform: ReelExportOptions.Platform
    let project: ReelProject

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let unit = max(10, w / 22)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                // Top bar
                VStack {
                    HStack(spacing: unit * 0.8) {
                        Spacer()
                        Text(platform == .tiktok ? "Đang Follow   Dành cho bạn" : (platform == .shorts ? "Shorts" : "Reels"))
                            .font(.system(size: unit * 0.75, weight: .bold))
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.top, h * 0.035)
                    Spacer()
                }
                // Right action column
                VStack(spacing: unit * 1.1) {
                    Circle().fill(.white.opacity(0.9)).frame(width: unit * 2, height: unit * 2)
                        .overlay(Image(systemName: "person.fill").foregroundStyle(.gray).font(.system(size: unit)))
                    action(platform == .shorts ? "hand.thumbsup.fill" : "heart.fill", "12,4K", unit)
                    action(platform == .facebook ? "bubble.left.fill" : "ellipsis.bubble.fill", "386", unit)
                    if platform == .tiktok { action("bookmark.fill", "1.204", unit) }
                    action(platform == .shorts ? "arrowshape.turn.up.right.fill" : "paperplane.fill", "Chia sẻ", unit)
                }
                .frame(width: w * 0.15)
                .position(x: w - w * 0.085, y: h * 0.58)
                // Bottom caption
                VStack(alignment: .leading, spacing: unit * 0.35) {
                    Text("@kenh_cua_ban").font(.system(size: unit * 0.8, weight: .bold))
                    Text(captionLine).font(.system(size: unit * 0.7)).lineLimit(2)
                    HStack(spacing: 4) {
                        Image(systemName: "music.note")
                        Text(project.music?.displayTitle ?? "Âm thanh gốc").lineLimit(1)
                    }
                    .font(.system(size: unit * 0.65))
                }
                .foregroundStyle(.white)
                .frame(width: w * 0.74, alignment: .leading)
                .padding(.leading, w * 0.04)
                .padding(.bottom, h * 0.045)
            }
            .shadow(color: .black.opacity(0.5), radius: 1.5)
        }
        .allowsHitTesting(false)
    }

    private var captionLine: String {
        let cap = project.socialCaption.components(separatedBy: "\n").first ?? ""
        let base = cap.isEmpty ? project.title : cap
        let tags = project.socialHashtags.split(separator: " ").prefix(2).joined(separator: " ")
        return tags.isEmpty ? base : "\(base) \(tags)"
    }

    private func action(_ icon: String, _ label: String, _ unit: CGFloat) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.system(size: unit * 1.25, weight: .semibold))
            Text(label).font(.system(size: unit * 0.55, weight: .semibold))
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Social publish hub

struct ReelSocialPublishSheet: View {
    @ObservedObject var model: ReelEditorModel
    var onExport: (ReelExportOptions.Platform) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var platform: ReelExportOptions.Platform = .tiktok
    @State private var shareAnchor: NSView?
    @State private var copied: String?

    private var export: ReelLastExport? {
        guard let last = model.lastExport, FileManager.default.fileExists(atPath: last.video.path) else { return nil }
        return last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "paperplane.circle.fill").font(.system(size: 18)).foregroundStyle(TransToolsTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Xuất Video & Đăng Mạng Xã Hội").font(.system(size: 14, weight: .bold))
                    Text(export.map { "Video: \($0.video.lastPathComponent)" } ?? "Chưa xuất video — xuất trước khi đăng")
                        .font(.system(size: 10.5)).foregroundStyle(StudioPalette.secondaryText).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button("Đóng") { dismiss() }.buttonStyle(StudioToolbarButtonStyle()).keyboardShortcut(.cancelAction)
            }

            // Platform picker
            HStack(spacing: 6) {
                ForEach(ReelExportOptions.Platform.allCases) { p in platformChip(p) }
            }

            HStack(alignment: .top, spacing: 14) {
                // Caption & hashtags
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("CAPTION").font(.system(size: 10, weight: .bold)).foregroundStyle(StudioPalette.secondaryText)
                        Spacer()
                        Button { generate() } label: { Label("Tạo tự động", systemImage: "sparkles") }
                            .buttonStyle(StudioToolbarButtonStyle())
                            .help("Gợi ý caption & hashtag theo chủ đề Reel và nền tảng đang chọn")
                    }
                    TextEditor(text: $model.project.socialCaption)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 120)
                        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(StudioPalette.hairline))
                    Text("HASHTAG").font(.system(size: 10, weight: .bold)).foregroundStyle(StudioPalette.secondaryText)
                    TextField("#xuhuong #fyp …", text: $model.project.socialHashtags, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .lineLimit(2...4)
                        .padding(8)
                        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(StudioPalette.hairline))
                    HStack(spacing: 6) {
                        ForEach(ReelSocialAssistant.platformTags(platform), id: \.self) { tag in
                            Button(tag) { addTag(tag) }
                                .font(.system(size: 10, weight: .medium))
                                .buttonStyle(.plain)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(StudioPalette.raised, in: Capsule())
                        }
                    }
                    Button { copyPostText() } label: {
                        Label(copied == "text" ? "Đã sao chép!" : "Sao chép Caption + Hashtag", systemImage: copied == "text" ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                }
                .frame(maxWidth: .infinity)

                // Readiness checklist
                VStack(alignment: .leading, spacing: 6) {
                    Text("KIỂM TRA CHUẨN \(platform.title.uppercased())").font(.system(size: 10, weight: .bold)).foregroundStyle(StudioPalette.secondaryText)
                    ForEach(ReelSocialAssistant.readiness(for: model.project, platform: platform, caption: model.project.socialCaption)) { item in
                        readinessRow(item)
                    }
                }
                .frame(width: 270)
            }

            Divider().overlay(StudioPalette.hairline)

            // Publish actions
            if let export {
                HStack(spacing: 8) {
                    Button { publish(export) } label: {
                        Label("Đăng lên \(platform.title)", systemImage: platform.icon)
                            .font(.system(size: 12.5, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .foregroundStyle(.white)
                            .background(brand(platform), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép caption, mở Finder tại file video và mở trang tải lên \(platform.title)")

                    Button { showSharePicker(export) } label: { Label("AirDrop / Chia sẻ…", systemImage: "square.and.arrow.up") }
                        .buttonStyle(StudioToolbarButtonStyle())
                        .background(ShareAnchorView(anchor: $shareAnchor))
                    Button { NSWorkspace.shared.activateFileViewerSelecting([export.video, export.cover].filter { FileManager.default.fileExists(atPath: $0.path) }) } label: {
                        Label("Finder", systemImage: "folder")
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    Button { copyVideoFile(export) } label: {
                        Label(copied == "file" ? "Đã copy" : "Copy file", systemImage: copied == "file" ? "checkmark" : "film")
                    }
                    .buttonStyle(StudioToolbarButtonStyle())
                    .help("Copy file video để dán vào Messages, Zalo, Telegram…")
                }
                Text("Mẹo: sau khi trang tải lên mở ra, kéo file từ Finder vào trình duyệt rồi bấm ⌘V để dán caption.")
                    .font(.system(size: 10)).foregroundStyle(StudioPalette.secondaryText)
            } else {
                HStack {
                    Text("Xuất video \(platform.title) (1080×1920) trước, sau đó quay lại đây để đăng.")
                        .font(.system(size: 11.5)).foregroundStyle(StudioPalette.secondaryText)
                    Spacer()
                    Button { dismiss(); onExport(platform) } label: { Label("Xuất video…", systemImage: "square.and.arrow.up") }
                        .buttonStyle(StudioToolbarButtonStyle(prominent: true))
                        .disabled(model.project.clips.isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: 720)
        .studioPopoverSurface()
        .onAppear {
            if let p = model.lastExport?.platform { platform = p }
            if model.project.socialCaption.isEmpty && model.project.socialHashtags.isEmpty { generate() }
        }
    }

    private func brand(_ p: ReelExportOptions.Platform) -> Color {
        let c = p.brandRGB
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    private func platformChip(_ p: ReelExportOptions.Platform) -> some View {
        let active = platform == p
        return Button { platform = p } label: {
            HStack(spacing: 5) {
                Image(systemName: p.icon).font(.system(size: 11, weight: .bold))
                Text(p.title).font(.system(size: 11, weight: active ? .bold : .medium))
            }
            .padding(.horizontal, 10).frame(height: 28)
            .foregroundStyle(active ? .white : StudioPalette.text.opacity(0.85))
            .background(active ? brand(p) : StudioPalette.raised, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? Color.white.opacity(0.3) : StudioPalette.hairline, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private func readinessRow(_ item: ReelReadinessItem) -> some View {
        let (icon, tint): (String, Color) = switch item.status {
        case .ok: ("checkmark.circle.fill", .green)
        case .warning: ("exclamationmark.triangle.fill", .orange)
        case .problem: ("xmark.octagon.fill", .red)
        }
        return HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon).foregroundStyle(tint).font(.system(size: 12))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 11, weight: .semibold))
                Text(item.detail).font(.system(size: 9.5)).foregroundStyle(StudioPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                switch item.fix {
                case .aspect916:
                    Button("Chuyển sang 9:16") { model.project.aspect = "9:16" }.font(.system(size: 10, weight: .semibold)).buttonStyle(.link)
                case .safeArea:
                    Button("Tự căn chữ vào vùng an toàn") {
                        var p = model.project
                        let moved = ReelSocialAssistant.fixSafeArea(&p)
                        model.project = p
                        model.exportMessage = "✓ Đã dời \(moved) lớp chữ vào vùng an toàn"
                    }
                    .font(.system(size: 10, weight: .semibold)).buttonStyle(.link)
                case .none: EmptyView()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .background(StudioPalette.well, in: RoundedRectangle(cornerRadius: 7))
    }

    private func generate() {
        model.project.socialCaption = ReelSocialAssistant.caption(for: model.project, platform: platform)
        model.project.socialHashtags = ReelSocialAssistant.hashtags(for: model.project, platform: platform)
    }

    private func addTag(_ tag: String) {
        let current = model.project.socialHashtags
        guard !current.lowercased().contains(tag.lowercased()) else { return }
        model.project.socialHashtags = current.isEmpty ? tag : current + " " + tag
    }

    private func postText() -> String {
        ReelSocialAssistant.postText(caption: model.project.socialCaption, hashtags: model.project.socialHashtags,
                                     project: model.project, platform: platform)
    }

    private func copyPostText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(postText(), forType: .string)
        flash("text")
    }

    private func copyVideoFile(_ export: ReelLastExport) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([export.video as NSURL])
        flash("file")
    }

    private func flash(_ key: String) {
        copied = key
        Task { try? await Task.sleep(for: .seconds(1.6)); if copied == key { copied = nil } }
    }

    private func publish(_ export: ReelLastExport) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(postText(), forType: .string)
        NSWorkspace.shared.activateFileViewerSelecting([export.video])
        NSWorkspace.shared.open(platform.uploadURL)
        model.saveNow()
        model.exportMessage = "✓ Đã sao chép caption · mở \(platform.title). Kéo video vào trang tải lên và bấm ⌘V."
    }

    private func showSharePicker(_ export: ReelLastExport) {
        guard let anchor = shareAnchor else { return }
        var items: [Any] = [export.video as NSURL]
        let text = postText()
        if !text.isEmpty { items.append(text) }
        let picker = NSSharingServicePicker(items: items)
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }
}

/// Exposes an NSView behind a SwiftUI button so AppKit pickers can anchor to it.
private struct ShareAnchorView: NSViewRepresentable {
    @Binding var anchor: NSView?
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { anchor = view }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
