import SharedCore
import SwiftUI
import AppKit
import Combine
#if canImport(Translation)
import Translation
#endif

// MARK: - Native Draggable Subtitle Window Hosting View

final class FloatingSubtitlePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class OverlayHostingView<Content: View>: NSHostingView<Content> {
    private var mouseDownLocation: NSPoint?

    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = event.locationInWindow
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window = self.window else {
            super.mouseDragged(with: event)
            return
        }
        if let start = mouseDownLocation {
            let dx = abs(event.locationInWindow.x - start.x)
            let dy = abs(event.locationInWindow.y - start.y)
            if dx > 2 || dy > 2 {
                window.performDrag(with: event)
                return
            }
        }
        super.mouseDragged(with: event)
    }
}

struct DraggableWindowArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggableNSView {
        DraggableNSView()
    }
    func updateNSView(_ nsView: DraggableNSView, context: Context) {}
}

final class DraggableNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDragged(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }
}

// MARK: - Modern Floating Subtitle View (Paced & Smooth Rolling Subtitles)

private struct SubtitleContentSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

/// Board behind the subtitles: a plain light surface with a hairline edge and a soft shadow, no
/// grid and no blur. Below 100% the surface simply fades (what is behind stays sharp); the edge
/// stays at full strength and the text gets a halo (FR-017b, T087).
private struct FullSubtitleBoardBackground: View {
    var opacity: Double = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        shape.fill(Color.white).opacity(opacity)
        .overlay(shape.strokeBorder(Color.black.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

struct FloatingSubtitleView: View {
    @ObservedObject var model: MeetingModel
    private var assistantVisible: Bool {
        get { model.subtitleAssistantVisible }
        nonmutating set { model.subtitleAssistantVisible = newValue }
    }
    @AppStorage("SubtitleQuickInputVisible") private var quickInputVisible = true
    @State private var hovered = false
    @State private var reviewing = false
    @State private var locked = false
    @State private var latestScrollRequest = UUID()
    @State private var followLatest = false
    /// Earlier sentences shown above the live one (0–2, FR-015).
    @AppStorage(SubtitleDisplayPreferences.Key.contextSentences) private var contextSentences = 1
    private var showContext: Bool { contextSentences > 0 }
    @AppStorage("SubtitleHUDMascot") private var showMascot = false

    // Appearance & Layout settings
    @AppStorage(SubtitleDisplayPreferences.Key.fontStep) private var fontStep = SubtitleDisplayPreferences.defaultFontStep
    @AppStorage(SubtitleDisplayPreferences.Key.backgroundOpacity) private var backgroundOpacity = 1.0
    @AppStorage(SubtitleDisplayPreferences.Key.hideFromScreenSharing) private var hideFromScreenSharing = false
    private var fontSize: Double {
        Double(TransToolsTypography.subtitleSize(step: SubtitleDisplayPreferences.clampFontStep(fontStep)))
    }
    private var boardOpacity: Double { SubtitleDisplayPreferences.clampOpacity(backgroundOpacity) }
    /// Secondary lines keep 4.5:1 on the board (DesignSystemTests).
    private var secondaryInk: Color { ink.opacity(TransToolsSurface.subtitleSecondaryInkOpacity) }
    // The full subtitle board follows the white paper surface used by mini tools.
    // Keep this surface white regardless of the app's current appearance.
    private let light = true
    @AppStorage("SubtitleHUDOriginal") private var showOriginal = true
    @AppStorage("SubtitleHUDSide") private var side = false

    // Pacing & Rolling configuration
    @AppStorage("SubtitleRollingMode") private var rollingMode = true
    @AppStorage("LiveTranslationPacing") private var pacingMode = "balanced"

    // Hold time & presentation pacing state
    @State private var stableCaption: Caption? = nil
    @State private var holdUntil: Date = .distantPast
    @State private var holdTask: Task<Void, Never>? = nil

    private var ink: Color { light ? .primary : .white }

    init(model: MeetingModel) {
        self.model = model
    }

    // Calculate human-friendly hold time so eyes can easily finish reading
    private func holdDurationFor(caption: Caption) -> TimeInterval {
        let textCount = max(caption.original.count, caption.vietnamese.count)
        let baseMultiplier: Double
        let minHold: Double
        let maxHold: Double

        switch pacingMode {
        case "contextual":
            baseMultiplier = 16.0
            minHold = 3.6
            maxHold = 6.0
        case "fast":
            baseMultiplier = 24.0
            minHold = 1.6
            maxHold = 3.2
        default: // balanced
            baseMultiplier = 20.0
            minHold = 2.6
            maxHold = 4.8
        }
        let calculated = Double(textCount) / baseMultiplier + 1.2
        return min(maxHold, max(minHold, calculated))
    }

    // Resolves the most appropriate completed caption to display as the main stable row
    private func updatePacedCaptions() {
        if model.captions.isEmpty {
            holdTask?.cancel()
            stableCaption = nil
            holdUntil = .distantPast
            return
        }
        guard !reviewing, !model.subtitlePinned else { holdTask?.cancel(); return }
        let candidate: Caption?
        if model.subtitleMode == .originalOnly {
            candidate = model.captions.last(where: { !$0.echoSuspected })
        } else {
            // Advance the reader only to completed translations. When ASR revises
            // the live row its old translation is detached; keep the last finished
            // sentence on screen until the replacement is ready.
            candidate = CaptionPresentationPolicy.nextIndex(in: model.captions,
                currentID: followLatest ? nil : stableCaption?.id,
                id: { $0.id }, ready: { !$0.echoSuspected && model.hasCurrentTranslation(for: $0) })
                .map { index in
                    let row = model.captions[index]
                    return row.id == stableCaption?.id && !model.hasCurrentTranslation(for: row) ? (stableCaption ?? row) : row
                }
        }

        guard let next = candidate else {
            if model.captions.isEmpty {
                stableCaption = nil
                holdUntil = .distantPast
            }
            return
        }

        if followLatest {
            holdTask?.cancel()
            stableCaption = next
            holdUntil = .distantPast
            return
        }

        // First caption
        if stableCaption == nil {
            stableCaption = next
            holdUntil = Date().addingTimeInterval(holdDurationFor(caption: next))
            return
        }

        // Same caption updated (e.g. translation just arrived or text grew)
        if stableCaption?.id == next.id {
            let wasIncomplete = (stableCaption?.vietnamese.isEmpty ?? true) && !next.vietnamese.isEmpty
            stableCaption = next
            if wasIncomplete {
                // Fresh translation arrived: guarantee reader has full hold time to digest it!
                holdUntil = Date().addingTimeInterval(holdDurationFor(caption: next))
            }
            return
        }

        // A new caption is ready to replace the current one
        let now = Date()
        if now >= holdUntil {
            // Old caption has been held long enough: smoothly advance!
            withAnimation(.easeInOut(duration: 0.22)) {
                stableCaption = next
            }
            holdUntil = now.addingTimeInterval(holdDurationFor(caption: next))
        } else {
            // Old caption is still within hold time: schedule advance when hold time elapses
            let remaining = holdUntil.timeIntervalSince(now)
            holdTask?.cancel()
            holdTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.22)) {
                    self.updatePacedCaptions()
                }
            }
        }
    }

    // Caption currently in-flight (being spoken or being translated)
    private var liveIncomingCaption: Caption? {
        // Speaker echo on the microphone stream is never shown live (FR-009b).
        guard let latest = model.captions.last(where: { !$0.echoSuspected }) else { return nil }
        guard let stable = stableCaption else { return nil }
        // ASR often revises the same live row ID. Surface its changing source as
        // the secondary line without replacing the reader's completed sentence.
        if latest.id != stable.id || latest.original != stable.original {
            return latest
        }
        return nil
    }

    private func closeAssistant() {
        assistantVisible = false
        model.setSubtitleAssistantExpanded(false)
    }

    public var body: some View {
        GeometryReader { geometry in
            let mascotVisible = showMascot && geometry.size.width >= 560
            let wide = geometry.size.width >= 880
            HStack(spacing: 0) {
              HStack(spacing: 0) {
                if mascotVisible {
                    MiniAvatarView(size: 76, style: model.mascotStyle,
                        isWorking: model.running, isHovered: false, activity: .writing, time: 0)
                        .accessibilityLabel(MascotIdentity.name)
                        .frame(width: 88)
                    Rectangle().fill(TransToolsTheme.accent.opacity(0.35)).frame(width: 1)
                }
                VStack(spacing: 0) {
                    if assistantVisible && !wide {
                        HStack {
                            Button("Phụ đề") { assistantVisible = false; model.setSubtitleAssistantExpanded(false) }
                            Text("Gợi ý").font(.caption.bold())
                            Spacer()
                            Button {
                                Task { if model.running { await model.stop() } else { await model.start() } }
                            } label: { Image(systemName: model.running ? "pause.fill" : "play.fill").frame(width: 28, height: 28) }
                            .disabled(model.busy).help(model.running ? "Dừng thu và lưu cuộc họp" : "Bắt đầu cuộc họp")
                            Button { model.hideOverlay() } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }.help("Ẩn phụ đề nổi")
                        }.padding(8)
                        MeetingAssistBoard(model: model, embedded: true, isShown: model.isOverlayVisible, onClose: { closeAssistant() })
                    } else {
                        subtitleContent
                            .modifier(SubtitleHaloModifier(active: SubtitleTextHalo.isNeeded(backgroundOpacity: boardOpacity)))
                    }
                    Divider().overlay(TransToolsTheme.accent.opacity(0.25))
                    if quickInputVisible { SubtitleQuickComposer(model: model, store: model.subtitleQuick) }
                }
              }.frame(maxWidth: .infinity, maxHeight: .infinity)
              if assistantVisible && wide {
                Rectangle().fill(TransToolsTheme.accent.opacity(0.4)).frame(width: 1)
                MeetingAssistBoard(model: model, embedded: true, isShown: model.isOverlayVisible, onClose: { closeAssistant() })
                    .environment(\.colorScheme, light ? .light : .dark)
                    .frame(width: 340)
              }
            }
            .environment(\.colorScheme, light ? .light : .dark)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background { FullSubtitleBoardBackground(opacity: boardOpacity) }
            .onAppear { model.setMascotInSubtitleHUD(mascotVisible && model.isOverlayVisible) }
            .onChange(of: hideFromScreenSharing) { _, hidden in model.setSubtitleHiddenFromScreenSharing(hidden) }
            .onChange(of: mascotVisible) { _, value in
                model.setMascotInSubtitleHUD(value && model.isOverlayVisible)
            }
            .onChange(of: model.isOverlayVisible) { _, value in
                model.setMascotInSubtitleHUD(mascotVisible && value)
            }
            .onChange(of: model.meetingAssistantInSeparateWindow) { _, value in
                if value { closeAssistant() }
            }
        }
        .onDisappear { model.setMascotInSubtitleHUD(false) }
    }

    /// FR-016: one compact row per stream — listening dot, provider, on-device or online,
    /// and a warning when the stream has a problem or translations run late.
    private var subtitleStatusRow: some View {
        HStack(spacing: TransToolsSpacing.s) {
            ForEach(model.showsStreamLabels ? [MeetingStreamRole.partner, .me] : [model.primaryRole], id: \.self) { role in
                if let status = model.streamStatus(role) {
                    let slow = model.latencyWarnings[role]?.isShown == true
                    HStack(spacing: TransToolsSpacing.xs) {
                        Circle().fill(status.state.statusColor.color).frame(width: 6, height: 6)
                        if model.showsStreamLabels { Text(role.label).fontWeight(.semibold) }
                        Text(status.translatesOnDevice ? "Trên máy" : "Trực tuyến")
                        if status.state.issue != nil || slow {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(TransToolsStatusColor.warning.color)
                        }
                        if slow, let delay = status.recentDelay {
                            Text(String(format: "Trễ %.1f s", delay))
                                .foregroundStyle(TransToolsStatusColor.warning.color)
                        }
                    }
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(secondaryInk)
                    .help(statusHelp(status, slow: slow))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(statusHelp(status, slow: slow))
                }
            }
        }
    }

    private func statusHelp(_ status: MeetingModel.StreamStatus, slow: Bool) -> String {
        var parts = ["\(status.role.label): \(status.state.title)", status.providerName,
                     status.translatesOnDevice ? "dịch trên máy" : "dịch trực tuyến"]
        if let issue = status.state.issue { parts.append(issue.message) }
        if slow, let delay = status.recentDelay { parts.append(String(format: "bản dịch đang trễ khoảng %.1f giây", delay)) }
        return parts.joined(separator: " · ")
    }

    private var subtitleContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top Toolbar: Live / Review indicator, Pacing badge & Controls
            TransToolsFlowLayout(spacing: 8) {
                Label(
                    reviewing ? "Xem lại" : (model.running ? "Theo dõi cuộc họp" : (model.captions.isEmpty ? "Chưa bắt đầu" : "Đã dừng")),
                    systemImage: reviewing ? "clock.arrow.circlepath" : (model.running ? "waveform" : "stop.circle")
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(light ? TransToolsTheme.accent : Color(red: 0.65, green: 0.88, blue: 0.79))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(TransToolsTheme.accent.opacity(light ? 0.10 : 0.25), in: Capsule())

                if model.running { subtitleStatusRow }

                if model.subtitlePinned && !reviewing {
                    Button {
                        model.subtitlePinned = false
                        followLatest = true
                        updatePacedCaptions()
                    } label: {
                        Label("Về trực tiếp", systemImage: "arrow.down.to.line")
                            .font(TransToolsTypography.caption.font.weight(.semibold))
                    }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                    .help("Bỏ ghim và trở lại câu mới nhất (⌘⇧L)")
                }

                if !reviewing && model.running {
                    Text(followLatest ? "Câu mới nhất" : pacingBadgeTitle)
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TransToolsTheme.accent.opacity(0.14))
                        .foregroundStyle(TransToolsTheme.accent)
                        .clipShape(Capsule())
                }


                Button {
                    Task {
                        if model.running { await model.stop() }
                        else { await model.start() }
                    }
                } label: {
                    Label(model.running ? "Dừng" : "Bắt đầu", systemImage: model.running ? "stop.fill" : "play.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .foregroundStyle(light ? TransToolsTheme.accent : Color(red: 0.65, green: 0.88, blue: 0.79))
                        .background(TransToolsTheme.accent.opacity(light ? 0.10 : 0.25), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(TransToolsTheme.accent.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .disabled(model.busy)

                .help(model.running ? "Dừng thu âm và dịch cuộc họp" : "Bắt đầu cuộc họp mới với nguồn đang chọn")

                HStack(spacing: 10) {
                    Button {
                        reviewing.toggle()
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .help(reviewing ? "Trở lại phụ đề trực tiếp" : "Xem lại 30 câu gần nhất; cuộc họp vẫn tiếp tục thu")
                    .accessibilityLabel(reviewing ? "Trở lại phụ đề trực tiếp" : "Xem lại các câu gần nhất")

                    Button {
                        model.subtitlePinned.toggle()
                        if !model.subtitlePinned { updatePacedCaptions() }
                    } label: {
                        Image(systemName: model.subtitlePinned ? "pin.fill" : "pin").frame(width: 28, height: 28)
                    }
                    .help(model.subtitlePinned ? "Bỏ ghim phụ đề (⌘⇧L)" : "Ghim câu đang xem; vẫn tiếp tục thu và dịch (⌘⇧L)")
                    .accessibilityLabel("Ghim phụ đề")
                    .accessibilityValue(model.subtitlePinned ? "đang ghim" : "không ghim")

                    Button {
                        if !assistantVisible { model.closeSeparateMeetingAssistant() }
                        assistantVisible.toggle()
                        model.setSubtitleAssistantExpanded(assistantVisible)
                    } label: {
                        AIActivitySymbol(store: model.meetingAssistantDraft, size: 14)
                            .frame(width: 28, height: 28)
                            .background(assistantVisible ? TransToolsTheme.accent.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    }
                    .help(assistantVisible ? "Thu gọn trợ lý cuộc họp" : "Mở trợ lý ngay trong phụ đề")
                    .accessibilityLabel(assistantVisible ? "Thu gọn trợ lý cuộc họp" : "Mở trợ lý cuộc họp")

                    Button {
                        quickInputVisible.toggle()
                        if quickInputVisible { model.ensureSubtitleComposerSpace() }
                    } label: { Image(systemName: "keyboard").frame(width: 28, height: 28) }
                    .help(quickInputVisible ? "Ẩn ô nhập nhanh" : "Mở ô nhập nhanh")
                    .accessibilityLabel(quickInputVisible ? "Ẩn ô nhập nhanh" : "Mở ô nhập nhanh")

                    // Settings & Pacing menu
                    Menu {
                        Section("Nhịp độ hiển thị") {
                            Button {
                                setPacing("contextual")
                            } label: {
                                HStack {
                                    Text("Thong thả (Khuyên dùng)")
                                    if pacingMode == "contextual" { Image(systemName: "checkmark") }
                                }
                            }
                            Button {
                                setPacing("balanced")
                            } label: {
                                HStack {
                                    Text("Cân bằng (Mặc định)")
                                    if pacingMode == "balanced" { Image(systemName: "checkmark") }
                                }
                            }
                            Button {
                                setPacing("fast")
                            } label: {
                                HStack {
                                    Text("Nhanh (Bám sát)")
                                    if pacingMode == "fast" { Image(systemName: "checkmark") }
                                }
                            }
                        }

                        Section("Ngôn ngữ") {
                            Picker("Tiếng gốc", selection: $model.sourceLanguage) { ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) } }
                            Picker("Bản dịch", selection: $model.targetLanguage) { ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) } }
                            Picker("Hiển thị", selection: $model.subtitleMode) {
                                Text("Song ngữ").tag(SubtitleDisplayMode.bilingual)
                                Text("Tiếng gốc").tag(SubtitleDisplayMode.originalOnly)
                                Text("Bản dịch").tag(SubtitleDisplayMode.translationOnly)
                            }
                        }
                        Section("Bố cục & Hiển thị") {
                            Toggle("Mascot trong phụ đề", isOn: $showMascot)
                            Toggle("Hiện câu tiếp theo", isOn: $rollingMode)
                            Picker("Câu ngữ cảnh phía trên", selection: $contextSentences) {
                                Text("Không").tag(0)
                                Text("1 câu").tag(1)
                                Text("2 câu").tag(2)
                            }
                            Toggle("Hiện tiếng gốc", isOn: $showOriginal)
                            Label("Nền trắng như mini tool", systemImage: "sun.max.fill")
                            Button(side ? "Chuyển thành dải ngang" : "Chuyển thành khung bên cạnh") {
                                side.toggle()
                                model.resizeSubtitleHUD(side: side)
                            }
                            Button("Đặt phía trên màn hình") { model.positionOverlay(atTop: true) }
                            Button("Đặt phía dưới màn hình") { model.positionOverlay(atTop: false) }
                            Button(locked ? "Mở khóa vị trí" : "Khóa vị trí kéo thả") {
                                locked.toggle()
                                model.lockSubtitleHUD(locked)
                            }
                        }

                        Section("Cỡ chữ phụ đề") {
                            Picker("Cỡ chữ", selection: $fontStep) {
                                ForEach(Array(SubtitleDisplayPreferences.fontStepRange), id: \.self) { step in
                                    Text("\(Int(TransToolsTypography.subtitleSize(step: step))) pt").tag(step)
                                }
                            }
                        }
                        Section("Nền phụ đề") {
                            Picker("Độ đậm nền", selection: $backgroundOpacity) {
                                ForEach([1.0, 0.8, 0.6, 0.4], id: \.self) { value in
                                    Text("\(Int(value * 100))%").tag(value)
                                }
                            }
                        }
                        Section("Riêng tư & dịch") {
                            Toggle("Ẩn phụ đề khỏi chia sẻ màn hình", isOn: $hideFromScreenSharing)
                            Toggle("Dịch sớm câu đang nói", isOn: $model.earlyTranslation)
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(light ? TransToolsTheme.accent : Color(red: 0.55, green: 0.90, blue: 0.80))
                            .frame(width: 28, height: 28)
                            .background(TransToolsTheme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .menuStyle(.borderlessButton)
                    .tint(TransToolsTheme.accent)
                    .environment(\.colorScheme, light ? .light : .dark)
                    .fixedSize()
                    .help("Cài đặt nhịp độ, cỡ chữ và vị trí")
                    .accessibilityLabel("Cài đặt phụ đề")

                    Button { model.showMainWindowFromSubtitles() } label: { Image(systemName: "rectangle.on.rectangle") }
                        .help("Mở bảng Cuộc họp (⌥M)")
                        .accessibilityLabel("Mở bảng Cuộc họp")
                    Button { model.hideOverlay() } label: { Image(systemName: "xmark") }
                        .help("Ẩn phụ đề nổi (⌘⇧T)")
                        .accessibilityLabel("Ẩn phụ đề nổi")
                }
                .font(.system(size: 12))
                .buttonStyle(.plain)
                .foregroundStyle(ink.opacity(0.85))

            }
            .frame(height: 28)

            Divider().overlay(TransToolsTheme.accent.opacity(0.15))

            if reviewing {
                // REVIEW MODE: 30 past captions with comfortable manual scrolling
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(model.captions.suffix(30))) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                if showOriginal || row.vietnamese.isEmpty {
                                    Text(row.original)
                                        .font(.system(size: max(12, fontSize - 3)))
                                        .foregroundStyle(ink.opacity(0.65))
                                }
                                if !row.vietnamese.isEmpty {
                                    Text(row.vietnamese)
                                        .font(.system(size: fontSize, weight: .medium))
                                        .foregroundStyle(ink)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Divider().overlay(TransToolsTheme.accent.opacity(0.15))
                        }
                    }
                    .textSelection(.enabled)
                }
            } else {
                // PACED LIVE SUBTITLES
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if let stable = stableCaption {
                            if showContext, let index = model.captions.firstIndex(where: { $0.id == stable.id }), index > 0 {
                                let previousRows = Array(model.captions[..<index].reversed().lazy
                                    .filter { !$0.echoSuspected }.prefix(SubtitleDisplayPreferences.clampContext(contextSentences)).reversed())
                                ForEach(previousRows) { previous in
                                    HStack(alignment: .firstTextBaseline, spacing: TransToolsSpacing.s) {
                                        if model.showsStreamLabels, let role = previous.streamRole {
                                            MeetingStreamLabel(role: role, compact: true)
                                        }
                                        Text(model.subtitleMode == .originalOnly || previous.vietnamese.isEmpty ? previous.original : previous.vietnamese)
                                            .font(.system(size: max(11, fontSize - 4)))
                                            .foregroundStyle(secondaryInk)
                                            .lineSpacing(3)
                                    }
                                }
                                if !previousRows.isEmpty { Divider().overlay(TransToolsTheme.accent.opacity(0.15)) }
                            }
                            // Primary Stable Sentence (Strictly paired original & translation)
                            VStack(alignment: .leading, spacing: 4) {
                                if model.showsStreamLabels, let role = stable.streamRole {
                                    MeetingStreamLabel(role: role, compact: true)
                                }
                                if showOriginal && model.subtitleMode != .translationOnly && model.subtitleMode != .originalOnly && !stable.original.isEmpty {
                                    Text(stable.original)
                                        .font(.system(size: max(12, fontSize - 3.5)))
                                        .foregroundStyle(secondaryInk)
                                        .lineSpacing(2)
                                }

                                if model.subtitleMode == .originalOnly {
                                    Text(stable.original)
                                        .font(.system(size: fontSize, weight: .medium))
                                        .foregroundStyle(ink)
                                        .lineSpacing(4)
                                } else if !stable.vietnamese.isEmpty {
                                    Text(stable.vietnamese)
                                        .font(.system(size: fontSize, weight: .medium))
                                        .foregroundStyle(ink)
                                        .lineSpacing(4)
                                } else {
                                    // Pending translation for first sentence
                                    HStack(spacing: 6) {
                                        Text(stable.original)
                                            .font(.system(size: fontSize, weight: .medium))
                                            .foregroundStyle(ink)
                                        ProgressView()
                                            .controlSize(.mini)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)

                            // Secondary Live Row: Next incoming sentence (Rolling mode)
                            if rollingMode, let live = liveIncomingCaption {
                                Divider()
                                    .overlay(TransToolsTheme.accent.opacity(0.20))
                                    .padding(.vertical, 1)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(TransToolsTheme.accent)
                                            .frame(width: 5, height: 5)
                                        Text("Tiếp theo:")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(TransToolsTheme.accent)
                                        if model.showsStreamLabels, let role = live.streamRole {
                                            MeetingStreamLabel(role: role, compact: true)
                                        }
                                        Spacer()
                                    }

                                    if showOriginal && !live.original.isEmpty {
                                        Text(live.original)
                                            .font(.system(size: max(11, fontSize - 4.5)))
                                            .foregroundStyle(ink.opacity(0.70))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }

                                    if !live.vietnamese.isEmpty {
                                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                                            Text(live.vietnamese)
                                                .font(.system(size: max(13, fontSize - 2), weight: .medium))
                                                .foregroundStyle(TransToolsTheme.accent)
                                                .fixedSize(horizontal: false, vertical: true)
                                            if !model.hasCurrentTranslation(for: live) {
                                                ProgressView().controlSize(.mini).scaleEffect(0.65)
                                                    .help("Đang cập nhật bản dịch")
                                            }
                                        }
                                        .fixedSize(horizontal: false, vertical: true)
                                    } else {
                                        Text("Đang dịch…")
                                            .font(.system(size: 10, weight: .regular))
                                            .foregroundStyle(secondaryInk)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .transition(.opacity)
                            }
                        } else {
                            // Empty state
                            HStack(spacing: 8) {
                                if model.running {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text("Đang lắng nghe cuộc họp…")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(ink.opacity(0.70))
                                } else {
                                    Image(systemName: "captions.bubble")
                                        .font(.system(size: 16))
                                        .foregroundStyle(TransToolsTheme.accent)
                                    Text("Phụ đề sẽ hiển thị khi cuộc họp bắt đầu")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(ink.opacity(0.65))
                                }
                            }
                            .padding(.vertical, 8)
                        }
                        Color.clear.frame(height: 1).id("HUD_LATEST_CAPTION")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(GeometryReader { content in
                        Color.clear.preference(key: SubtitleContentSizeKey.self, value: content.size)
                    })
                }
                .onPreferenceChange(SubtitleContentSizeKey.self) { _ in
                    // Text wrapping and late translations change the document height
                    // after the caption update. Follow the measured layout, not a timer.
                    guard !reviewing else { return }
                    DispatchQueue.main.async {
                        proxy.scrollTo("HUD_LATEST_CAPTION", anchor: .bottom)
                    }
                }
                .background(GeometryReader { viewport in
                    Color.clear.onChange(of: viewport.size) { _, _ in
                        latestScrollRequest = UUID()
                    }
                })
                .onAppear { latestScrollRequest = UUID() }
                .task(id: latestScrollRequest) {
                    // scrollTo during onChange can see the previous AppKit layout.
                    // Cancel outdated requests and wait one layout pass for new text height.
                    do { try await Task.sleep(for: .milliseconds(30)) }
                    catch { return }
                    guard !Task.isCancelled, !reviewing else { return }
                    proxy.scrollTo("HUD_LATEST_CAPTION", anchor: .bottom)
                }
                .onChange(of: stableCaption) { _, _ in
                    latestScrollRequest = UUID()
                }
                .onChange(of: liveIncomingCaption) { _, _ in
                    latestScrollRequest = UUID()
                }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        .onHover { hovered = $0 }
        .animation(nil, value: hovered)
        .padding(4)
        .enableAppleTranslationSession(source: model.sourceLanguage, target: model.targetLanguage)
        .onAppear {
            setPacing(pacingMode)
            updatePacedCaptions()
        }
        .onChange(of: model.captions) { _, _ in
            // Translations can finish for a row before the latest live row.
            updatePacedCaptions()
        }
        .onChange(of: reviewing) { _, value in
            if value { holdTask?.cancel() }
            else { returnToLive() }
        }
        .onDisappear { holdTask?.cancel() }

    }

    private func returnToLive() {
        reviewing = false
        followLatest = true
        holdTask?.cancel()
        stableCaption = nil
        holdUntil = .distantPast
        updatePacedCaptions()
        latestScrollRequest = UUID()
    }

    private var pacingBadgeTitle: String {
        switch pacingMode {
        case "contextual": return "Nhịp thong thả 🌱"
        case "fast": return "Nhịp nhanh ⚡️"
        default: return "Nhịp cân bằng ⚖️"
        }
    }

    private func setPacing(_ mode: String) {
        followLatest = false
        pacingMode = mode
        switch mode {
        case "contextual":
            model.liveTranslationPacing = .contextual
        case "fast":
            model.liveTranslationPacing = .fast
        default:
            model.liveTranslationPacing = .balanced
        }
    }
}

// Backward-compatibility alias
typealias OverlayView = FloatingSubtitleView

/// Draws an outline in the board colour around subtitle text when the board is translucent,
/// so text keeps 4.5:1 over any desktop (FR-018, `SubtitleTextHalo`).
private struct SubtitleHaloModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content
                .shadow(color: .white, radius: 0, x: 1, y: 0)
                .shadow(color: .white, radius: 0, x: -1, y: 0)
                .shadow(color: .white, radius: 0, x: 0, y: 1)
                .shadow(color: .white, radius: 0, x: 0, y: -1)
                .shadow(color: .white, radius: 1.5)
        } else {
            content
        }
    }
}
