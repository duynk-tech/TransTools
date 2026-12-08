import AppKit
import SwiftUI
import SharedCore

/// The Meeting panel under the menu bar icon (FR-014, FR-022b, contracts/meeting-ui.md §1–2,
/// contracts/shell-ui.md §2): status, the two streams and Start/Stop, warnings, the live
/// transcript, the meeting footer and the tool strip. The meeting keeps running when it closes.
/// Where the panel's arrow points: the status item's centre, from the panel's leading edge.
/// Set by `MenuBarManager.placePanel()`; nil centres it.
@MainActor
final class MenuBarPanelArrow: ObservableObject {
    static let shared = MenuBarPanelArrow()
    @Published var x: CGFloat?
}

struct MenuBarMeetingPanelView: View {
    @ObservedObject var model: MeetingModel
    var onClose: () -> Void
    @ObservedObject private var arrow = MenuBarPanelArrow.shared
    @State private var pinned = MenuBarPanelPreferences().pinned
    @State private var copied = false

    static let width: CGFloat = 420
    /// Space between the menu bar and the arrow's tip.
    static let menuBarGap: CGFloat = 3
    private var transcriptHeight: CGFloat { model.captions.isEmpty ? 120 : 300 }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, TransToolsSpacing.l)
                .padding(.top, TransToolsSpacing.m)
                .padding(.bottom, TransToolsSpacing.s)

            if !model.warning.isEmpty {
                MeetingWarningBar(model: model)
            }

            streams
                .padding(.horizontal, TransToolsSpacing.l)
                .padding(.top, model.warning.isEmpty ? TransToolsSpacing.xs : TransToolsSpacing.m)
                .padding(.bottom, TransToolsSpacing.m)

            PanelHairline()
            // The transcript gives way first when the screen is short, so the footer and the
            // tool strip always keep their margins.
            MenuBarTranscriptView(model: model)
                .frame(minHeight: 96, idealHeight: transcriptHeight, maxHeight: transcriptHeight)
            PanelHairline()

            footer
                .padding(.horizontal, TransToolsSpacing.l)
                .padding(.vertical, TransToolsSpacing.s)

            PanelHairline()
            MenuBarToolStrip(model: model, onClose: onClose)
                .padding(.horizontal, TransToolsSpacing.s)
                .padding(.top, TransToolsSpacing.s)
                .padding(.bottom, TransToolsSpacing.m)
        }
        .frame(width: Self.width)
        // Room for the arrow that points up at the menu bar icon.
        .padding(.top, ArrowPanelShape.arrowHeight)
        .glassPanelStyle(cornerRadius: 14, arrowX: arrow.x ?? Self.width / 2)
        .tint(TransToolsTheme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bảng Cuộc họp")
        .alert("Thông báo dữ liệu", isPresented: Binding(get: { model.storageError != nil },
                                                          set: { if !$0 { model.storageError = nil } })) {
            Button("Đóng", role: .cancel) { model.storageError = nil }
        } message: { Text(model.storageError ?? "") }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: TransToolsSpacing.s) {
            FeatureIcon(symbol: "waveform", color: .meeting, size: 30)
                .overlay(alignment: .bottomTrailing) {
                    if model.running {
                        // Live dot: the meeting is listening.
                        Circle()
                            .fill(TransToolsStatusColor.listening.color)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                            .offset(x: 3, y: 3)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(model.running ? "Đang dịch" : "Cuộc họp")
                    .font(TransToolsTypography.headline.font)
                    .lineLimit(1)
                Text(model.subtitleEngineLabel)
                    .font(TransToolsTypography.caption.font)
                    .foregroundStyle(.glassSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .layoutPriority(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: TransToolsSpacing.xs)
            HeaderControls(model: model, pinned: $pinned)
        }
    }

    // MARK: Streams and the primary action

    /// Source, languages and Start on one row of same-height controls; the speakers card;
    /// then how captions show and the headphone reading, as matching dropdowns.
    private var streams: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                AudioSourceSelectorMenu(model: model)
                LanguagePairSelectorMenu(model: model)
                Spacer(minLength: 8)
                startStopButton
            }
            .menuStyle(TransToolsDropdownMenuStyle(size: .compact))

            if model.running {
                MeetingStreamStatusBar(model: model)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .meetingPanelCard()
            } else {
                MeetingStreamSetupView(model: model, compact: true)
            }

            HStack(spacing: 6) {
                SubtitleModeSelectorMenu(model: model)
                EarphoneTTSControlMenu(model: model)
                Spacer(minLength: 8)
                MeetingFilteredCaptionsToggle(model: model)
                    .controlSize(.small)
            }
            .menuStyle(TransToolsDropdownMenuStyle(size: .compact))
        }
    }

    private var startStopButton: some View {
        Button {
            Task { if model.running { await model.stop() } else { await model.start() } }
        } label: {
            Label(model.running ? "Dừng" : "Bắt đầu", systemImage: model.running ? "stop.fill" : "play.fill")
                .labelStyle(.titleAndIcon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minWidth: 96)
                .frame(height: TransToolsControlSize.compact.height)
                .background((model.running ? TransToolsSurface.stopActionFill : TransToolsSurface.primaryActionFill).color,
                            in: RoundedRectangle(cornerRadius: TransToolsControlSize.compact.cornerRadius, style: .continuous))
                .opacity(model.busy ? 0.45 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        .keyboardShortcut(.defaultAction)
        .help(model.running ? "Dừng cuộc họp và lưu vào Sổ tay (⌘⇧R)" : "Bắt đầu cuộc họp với các luồng đã chọn (⌘⇧R)")
        .accessibilityLabel(model.running ? "Dừng cuộc họp" : "Bắt đầu cuộc họp")
    }

    // MARK: Footer

    /// The count (and the input meter during a meeting) on the left; on the right Clear, Copy,
    /// Export and Save, all the same height as the controls above.
    private var footer: some View {
        HStack(spacing: 6) {
            HStack(spacing: TransToolsSpacing.s) {
                if model.running {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let hasSignal = model.lastAudio.map { context.date.timeIntervalSince($0) < 3 } ?? false
                        HStack(spacing: TransToolsSpacing.xs) {
                            IsolatedAudioMeterView(meter: model.audioMeter)
                            Text(hasSignal ? "Đang thu" : "Chờ âm thanh")
                                .lineLimit(1)
                        }
                        .foregroundStyle(hasSignal ? TransToolsStatusColor.listening.color : .glassSecondary)
                    }
                }
                Text("\(model.captions.count) câu")
                    .foregroundStyle(.glassSecondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .font(.system(size: 11.5))
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if !model.captions.isEmpty && !model.running {
                    Button("Xóa", role: .destructive) { model.clearCaptions() }
                        .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                        .help("Xóa các câu trong bảng (không xóa Sổ tay)")
                }
                Button {
                    guard model.copyTranscript() else { return }
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                } label: {
                    // Icon only: the footer is full while a meeting runs; the tick confirms the copy.
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(copied ? TransToolsStatusColor.listening.color : Color.primary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 14)
                }
                .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                .accessibilityLabel(copied ? "Đã chép bản ghi" : "Sao chép bản ghi")
                .disabled(model.captions.isEmpty)
                .help("Chép bản ghi song ngữ vào clipboard, kể cả khi đang họp")
                Menu {
                    Button("Word (.docx)") { model.exportCurrentDocx() }
                    Button("Văn bản (.txt)") { model.export(srt: false) }
                    Button("Phụ đề (.srt)") { model.export(srt: true) }
                } label: {
                    PanelChipLabel(title: "Xuất", symbol: "square.and.arrow.up")
                }
                .menuStyle(TransToolsDropdownMenuStyle(size: .compact))
                .disabled(model.captions.isEmpty || model.running)
                .help("Xuất biên bản song ngữ")
                Button { model.saveCurrentSession() } label: {
                    Label("Lưu vào Sổ tay", systemImage: "book.closed")
                        .labelStyle(.titleAndIcon)
                }
                // The main step once a meeting has ended, so it is the filled button then.
                .buttonStyle(TransToolsActionButtonStyle(prominent: !model.captions.isEmpty && !model.running,
                                                         height: TransToolsControlSize.compact.height))
                .disabled(model.captions.isEmpty)
                .help("Lưu toàn bộ hội thoại vào Sổ tay")
            }
            .fixedSize()
        }
    }
}

/// The live transcript: the latest `MenuBarPanelPreferences.transcriptRowLimit` captions,
/// following new ones unless the user has scrolled up.
private struct MenuBarTranscriptView: View {
    @ObservedObject var model: MeetingModel
    @State private var followLive = true

    var body: some View {
        if model.captions.isEmpty {
            ContentUnavailableView {
                Label(model.running ? "Đang nghe" : "Sẵn sàng dịch", systemImage: "waveform")
            } description: {
                Text(model.running
                     ? (model.hasReceivedAudio ? "Câu sẽ hiện khi có người nói." : "Chưa có âm thanh từ nguồn đã chọn.")
                     : "Chọn nguồn âm thanh rồi bấm Bắt đầu (⌘⇧R).")
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if model.captions.count > MenuBarPanelPreferences.transcriptRowLimit {
                            Text("Đang hiện \(MenuBarPanelPreferences.transcriptRowLimit) câu gần nhất; đầy đủ trong Sổ tay.")
                                .font(TransToolsTypography.caption.font)
                                .foregroundStyle(.glassSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, TransToolsSpacing.xs)
                        }
                        ForEach(MenuBarPanelPreferences.visibleTranscript(model.visibleLiveCaptions)) { row in
                            let pair = model.languages(for: row)
                            CaptionCardView(
                                caption: row,
                                roleLabel: model.showsStreamLabels ? row.streamRole?.label : nil,
                                isLive: model.isLiveCaption(row.id) && model.running,
                                mode: model.subtitleMode,
                                sourceLanguage: pair.source,
                                targetLanguage: pair.target,
                                translationEngineLabel: model.subtitleEngineLabel
                            )
                            .equatable()
                            .id(row.id)
                            PanelHairline().padding(.horizontal, TransToolsSpacing.l)
                        }
                        Color.clear.frame(height: 1).id("PANEL_BOTTOM")
                    }
                }
                .modifier(FollowLiveTracker(followLive: $followLive))
                .onAppear { proxy.scrollTo("PANEL_BOTTOM", anchor: .bottom) }
                .onChange(of: model.captions.count) { _, _ in
                    guard followLive else { return }
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("PANEL_BOTTOM", anchor: .bottom) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !followLive {
                        Button {
                            followLive = true
                            proxy.scrollTo("PANEL_BOTTOM", anchor: .bottom)
                        } label: {
                            Label("Câu mới nhất", systemImage: "arrow.down")
                        }
                        .controlSize(.small)
                        .padding(TransToolsSpacing.s)
                    }
                }
            }
        }
    }
}

/// On macOS 15+ the transcript stops following when the user scrolls away from the bottom.
private struct FollowLiveTracker: ViewModifier {
    @Binding var followLive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY < 48
            } action: { _, atBottom in
                followLive = atBottom
            }
        } else {
            content
        }
    }
}

/// Right side of the panel header: the three switches, then pin, Settings and Quit
/// (contracts/shell-ui.md §2). Switches show their state with a tinted fill and an
/// accessibility value, never colour alone.
private struct HeaderControls: View {
    @ObservedObject var model: MeetingModel
    @Binding var pinned: Bool

    var body: some View {
        HStack(spacing: 2) {
            toggle("captions.bubble", isOn: model.isOverlayVisible, label: "Phụ đề nổi", help: "Hiện hoặc ẩn phụ đề nổi (⌘⇧T)") {
                model.toggleOverlay()
            }
            toggle("sparkles", isOn: model.isFloatingMascotVisible, label: MascotIdentity.name, help: "Hiện hoặc ẩn \(MascotIdentity.name)") {
                model.toggleFloatingMascot()
            }
            toggle("leaf", isOn: model.isEcoModeEnabled, label: "Eco", help: "Chế độ tiết kiệm CPU và RAM") {
                model.toggleEcoMode()
            }
            Divider().frame(height: 16).padding(.horizontal, 3)
            toggle("pin", isOn: pinned, label: pinned ? "Bỏ ghim bảng" : "Ghim bảng",
                   help: pinned ? "Bỏ ghim: bảng tự đóng khi bấm ra ngoài" : "Ghim bảng để đặt cạnh Zoom/Meet") {
                pinned.toggle()
                MenuBarPanelPreferences().pinned = pinned
            }
            plain("gearshape", label: "Cài đặt", help: "Cài đặt (⌘,)") { PanelRouter.open(.settings()) }
            plain("power", label: "Thoát Trans Tools", help: "Thoát Trans Tools (⌘Q)") { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ icon: String, isOn: Bool, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isOn && icon != "sparkles" ? icon + ".fill" : icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? TransToolsTheme.accent : .glassSecondary)
                .frame(width: 26, height: 26)
                .background(isOn ? TransToolsTheme.accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "Đang bật" : "Đang tắt")
    }

    private func plain(_ icon: String, label: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.glassSecondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(label)
    }
}

/// The bottom row of the menu bar panel (contracts/shell-ui.md §2): the five tools as the
/// coloured feature tiles of the former sidebar, sharing the full width so labels never clip.
struct MenuBarToolStrip: View {
    @ObservedObject var model: MeetingModel
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            tool(.translation, title: "Dịch nhanh")
            tool(.notebook, title: "Sổ tay", badge: model.sessions.count)
            tool(.learning, title: "Học", badge: LanguageLearningManager.shared.dueTodayCount)
            tool(.conversation, title: "Trò chuyện")
            tool(.reader, title: "Đọc")
        }
        .buttonStyle(ToolTileButtonStyle())
    }

    private func tool(_ kind: ToolKind, title: String, badge: Int = 0) -> some View {
        Button {
            PanelRouter.open(.tool(kind), from: .menuBar)
        } label: {
            VStack(spacing: 4) {
                FeatureIcon(symbol: kind.icon, color: .forTab(kind.rawValue), size: 30)
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : "\(badge)")
                                .font(.system(size: 9, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minWidth: 15, minHeight: 15)
                                .background(Color(nsColor: .systemRed), in: Capsule())
                                .overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1))
                                .fixedSize()
                                .offset(x: 7, y: -6)
                        }
                    }
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .help(kind.title)
        .accessibilityLabel(badge > 0 ? "\(kind.title), \(badge)" : kind.title)
    }
}

/// Hover and press feedback for the tool tiles.
private struct ToolTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ToolTile(configuration: configuration)
    }

    private struct ToolTile: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.10 : hovered ? 0.06 : 0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: configuration.isPressed)
                .onHover { hovered = $0 }
        }
    }
}
