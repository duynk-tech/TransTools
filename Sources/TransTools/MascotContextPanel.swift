import AppKit
import SwiftUI
import SharedCore

/// The mascot's right-click menu: a glass panel in the style of Control Center. Choices
/// (menu style, idle activity) are tiles and chips whose selected one is filled with the
/// accent colour, so nothing needs a checkmark; switches are round toggles that light up.
struct MascotContextPanel: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject private var conversation = ConversationController.shared
    @AppStorage(MascotMenuStyle.defaultsKey) private var menuStyle: MascotMenuStyle = .ring
    @AppStorage("MascotQuickSubtitleEnabled") private var quickSubtitle = true
    @State private var snowfall = SnowfallOverlay.shared.isEnabled
    @State private var hoveredRow: String?
    var dismiss: () -> Void

    static let width: CGFloat = 340
    private var accent: Color { TransToolsTheme.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if conversation.active { conversationCard }
            section("Menu khi bấm \(MascotIdentity.name)") { styleGrid }
            section("Hoạt cảnh khi rảnh") { activityChips }
            toggles
            if quickSubtitle { quickSubtitleRow }
            section("Tiện ích") { actions }
            footer
        }
        .padding(14)
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Menu \(MascotIdentity.name)")
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(LinearGradient(colors: [accent.opacity(0.9), accent.opacity(0.6)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(MascotIdentity.name)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                dismiss()
                model.showAboutSheet = true
                PanelRouter.open(.settings())
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cài đặt Trans Tools")
            .help("Cài đặt & giới thiệu Trans Tools")
        }
    }

    private var statusText: String {
        if conversation.active { return conversation.waiting ? "AI đang trả lời…" : "Đang trò chuyện AI" }
        return model.running ? "Đang ghi chép cuộc họp" : "Sẵn sàng hỗ trợ bạn"
    }

    private var statusColor: Color {
        conversation.active || model.running ? .red : .green
    }

    private var conversationCard: some View {
        HStack(spacing: 8) {
            pillButton("Mở trò chuyện", icon: "bubble.left.and.bubble.right.fill", tint: accent) {
                dismiss()
                PanelRouter.open(.tool(.conversation, expanded: true), from: .mascot)
            }
            pillButton("Dừng", icon: "stop.fill", tint: .red) { conversation.stop() }
        }
    }

    // MARK: Sections

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            content()
        }
    }

    private var styleGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(MascotMenuStyle.allCases) { style in
                let selected = menuStyle == style
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { menuStyle = style }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: style.symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(height: 18)
                        Text(style.title)
                            .font(.system(size: 10, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(tile(selected: selected, id: "style.\(style.rawValue)"))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(style.detail)
                .accessibilityLabel("Kiểu menu \(style.title)")
                .accessibilityHint(style.detail)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { hoveredRow = $0 ? "style.\(style.rawValue)" : (hoveredRow == "style.\(style.rawValue)" ? nil : hoveredRow) }
            }
        }
    }

    private var activityChips: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(MascotIdleActivity.allCases) { activity in
                let selected = model.mascotIdleActivity == activity
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { model.mascotIdleActivity = activity }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: activity.icon).font(.system(size: 10.5, weight: .semibold))
                        Text(activity.shortTitle)
                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: 28)
                    .background(
                        Capsule().fill(selected
                            ? AnyShapeStyle(LinearGradient(colors: [accent, accent.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(Color.primary.opacity(hoveredRow == "act.\(activity.rawValue)" ? 0.1 : 0.05)))
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(activity.title)
                .accessibilityLabel("Hoạt cảnh \(activity.shortTitle)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { hoveredRow = $0 ? "act.\(activity.rawValue)" : (hoveredRow == "act.\(activity.rawValue)" ? nil : hoveredRow) }
            }
        }
    }

    private var toggles: some View {
        HStack(spacing: 6) {
            toggleTile("Dịch", icon: model.running ? "stop.fill" : "play.fill", on: model.running, tint: .red) {
                Task { if model.running { await model.stop() } else { await model.start() } }
            }
            toggleTile("Phụ đề nổi", icon: "pip", on: model.isOverlayVisible, tint: .blue) { model.toggleOverlay() }
            toggleTile("Phụ đề nhanh", icon: "captions.bubble.fill", on: quickSubtitle, tint: .purple) {
                quickSubtitle.toggle()
                model.mascotQuickSubtitle.refresh()
            }
            toggleTile("Tuyết rơi", icon: "snowflake", on: snowfall, tint: .cyan) {
                SnowfallOverlay.shared.isEnabled.toggle()
                snowfall = SnowfallOverlay.shared.isEnabled
            }
        }
    }

    /// The quick subtitle's language pair and what it shows, beside its switch.
    private var quickSubtitleRow: some View {
        HStack(spacing: 8) {
            QuickSubtitleLanguageChip(model: model, ink: .primary, secondaryInk: .secondary)
            Spacer(minLength: 0)
            QuickSubtitleModePicker(model: model, ink: .primary, secondaryInk: .secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private var actions: some View {
        VStack(spacing: 1) {
            actionRow("Bảng cuộc họp", icon: "rectangle.topthird.inset.filled", colors: [.teal, .green], shortcut: "⌥M") {
                PanelRouter.open(.meeting)
            }
            actionRow("Dịch từ bôi đen", icon: "character.bubble.fill", colors: [.blue, .cyan], shortcut: "⌥D") {
                Task { await GlobalHotkeyManager.shared.triggerSelectionTranslation() }
            }
            actionRow("Chụp & Dịch màn hình", icon: "text.viewfinder", colors: [.indigo, .blue], shortcut: "⌥S") {
                ScreenOCRService.shared.triggerScreenOCRTranslation()
            }
            actionRow("Dịch Việt → Anh", icon: "arrow.left.arrow.right", colors: [.cyan, .blue], shortcut: "⌥E") {
                Task { await GlobalHotkeyManager.shared.triggerVietnameseToEnglish() }
            }
            actionRow("Sửa & làm mượt", icon: "wand.and.stars", colors: [.purple, .pink], shortcut: "⌥F") {
                Task { await WritingAssistantCoordinator.shared.trigger(polish: true) }
            }
            actionRow("Kiểm tra bài viết", icon: "pencil.and.scribble", colors: [.green, .mint], shortcut: "⌥G") {
                Task { await WritingAssistantCoordinator.shared.trigger() }
            }
            actionRow("Lịch sử dịch", icon: "clock.arrow.circlepath", colors: [.indigo, .purple], shortcut: nil) {
                CommandPaletteController.shared.open()
            }
            actionRow("Ôn một từ ngay", icon: "graduationcap.fill", colors: [.orange, .pink], shortcut: nil) {
                MascotWordQuizController.shared.show()
            }
            actionRow("Sổ từ vựng & Flashcards", icon: "book.closed.fill", colors: [.orange, .yellow], shortcut: nil) {
                model.selectedNotebookTab = 1
                PanelRouter.open(.tool(.notebook, expanded: true), from: .mascot)
            }
            actionRow("Đưa về góc thuận tiện", icon: "arrow.down.right.and.arrow.up.left", colors: [.gray, .secondary], shortcut: nil) {
                model.snapMascotToConvenientPosition()
            }
        }
    }

    private var footer: some View {
        Button {
            dismiss()
            model.hideFloatingMascot()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "power").font(.system(size: 11, weight: .bold))
                Text("Tạm biệt \(MascotIdentity.name)").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(hoveredRow == "bye" ? Color.white : Color.red)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.red.opacity(hoveredRow == "bye" ? 0.85 : 0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredRow = $0 ? "bye" : (hoveredRow == "bye" ? nil : hoveredRow) }
        .animation(.easeOut(duration: 0.12), value: hoveredRow)
    }

    // MARK: Pieces

    private func tile(selected: Bool, id: String) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(selected
                ? AnyShapeStyle(LinearGradient(colors: [accent, accent.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing))
                : AnyShapeStyle(Color.primary.opacity(hoveredRow == id ? 0.1 : 0.05)))
            .shadow(color: selected ? accent.opacity(0.35) : .clear, radius: 5, y: 2)
    }

    private func toggleTile(_ title: String, icon: String, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? Color.white : Color.primary.opacity(0.75))
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 34, height: 34)
                .shadow(color: on ? tint.opacity(0.4) : .clear, radius: 5, y: 2)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: on)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "Đang bật" : "Đang tắt")
        .accessibilityAddTraits(.isToggle)
    }

    private func actionRow(_ title: String, icon: String, colors: [Color], shortcut: String?, action: @escaping () -> Void) -> some View {
        let id = "row.\(title)"
        let hovered = hoveredRow == id
        return Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundStyle(hovered ? Color.white : Color.primary)
                Spacer(minLength: 4)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(hovered ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovered ? accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredRow = $0 ? id : (hoveredRow == id ? nil : hoveredRow) }
    }

    private func pillButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(Capsule().fill(tint.gradient))
        }
        .buttonStyle(.plain)
    }
}

/// Catches a right click (or a control-click) on the view it backs and reports it,
/// swallowing the event so no system menu appears; other clicks pass through.
struct RightClickCatcher: NSViewRepresentable {
    var onRightClick: () -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.onRightClick = onRightClick }

    static func dismantleNSView(_ view: CatcherView, coordinator: ()) { view.stop() }

    final class CatcherView: NSView {
        var onRightClick: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                let isRight = event.type == .rightMouseDown
                    || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
                guard isRight else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(point) else { return event }
                self.onRightClick?()
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        deinit { stop() }
    }
}
