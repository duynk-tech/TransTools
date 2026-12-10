import SharedCore
import SwiftUI
import Combine

@MainActor final class MascotQuickSubtitleController {
    private weak var model: MeetingModel?
    private var panel: NSPanel?
    private var subscriptions = Set<AnyCancellable>()
    private var geometryObservers: [NSObjectProtocol] = []
    private var dismissed = false
    private var manuallyOpened = false
    private var suspendedForMascotMenu = false
    private var orbitResumeWorkItem: DispatchWorkItem?
    var isVisible: Bool { panel?.isVisible == true }

    func showCompact() {
        PopupPresentation.beginAction()
        guard let model else { return }
        model.miniTools.hide()
        manuallyOpened = true; dismissed = false
        model.hideOverlay()
        model.showFloatingMascot()
        // A selection from the orbit arrives before AppKit finishes resizing
        // the mascot window. Keep the subtitle hidden until the settled-layout
        // work item scheduled when the orbit closes has run.
        guard !suspendedForMascotMenu else { return }
        orbitResumeWorkItem?.cancel(); orbitResumeWorkItem = nil
        refresh()
    }
    func hideCompact() {
        orbitResumeWorkItem?.cancel(); orbitResumeWorkItem = nil
        suspendedForMascotMenu = false
        manuallyOpened = false; dismissed = true; hidePanel()
    }
    func suspendForMascotMenu() {
        orbitResumeWorkItem?.cancel(); orbitResumeWorkItem = nil
        suspendedForMascotMenu = true
        hidePanel()
    }
    func resumeAfterMascotMenu() {
        orbitResumeWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.suspendedForMascotMenu else { return }
            self.suspendedForMascotMenu = false
            self.refresh()
        }
        orbitResumeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
    }
    private func hidePanel() {
        if let panel { panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
    }
    private let content = MascotQuickSubtitleContent()

    func connect(_ model: MeetingModel) {
        guard self.model == nil else { return }
        self.model = model
        // Keep the mascot subtitle in step with the main HUD. A throttle here
        // added avoidable lag after caption or translation updates arrived.
        model.$captions.receive(on: RunLoop.main)
            .sink { [weak self] rows in self?.updateCaption(rows) }.store(in: &subscriptions)
        Publishers.MergeMany(model.$running.map { _ in () }.eraseToAnyPublisher(),
                            model.$busy.map { _ in () }.eraseToAnyPublisher(),
                            model.$isOverlayVisible.map { _ in () }.eraseToAnyPublisher(),
                            model.$isFloatingMascotVisible.map { _ in () }.eraseToAnyPublisher(),
                            model.$subtitleMode.map { _ in () }.eraseToAnyPublisher())
            .receive(on: RunLoop.main).sink { [weak self] in self?.refresh() }.store(in: &subscriptions)
        model.$running.dropFirst().sink { [weak self] running in if running { self?.dismissed = false; self?.content.caption = nil } }.store(in: &subscriptions)
        for notification in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
            geometryObservers.append(NotificationCenter.default.addObserver(forName: notification, object: nil, queue: .main) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.isVisible, let window = event.object as? NSWindow,
                          window === self.model?.mascotWindow else { return }
                    self.position()
                }
            })
        }
    }

    private func updateCaption(_ rows: [Caption]) {
        guard let model else { return }
        // Microphone captions judged to be speaker echo stay in the record only (FR-009b).
        guard let row = rows.last(where: { !$0.echoSuspected && !$0.original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            content.caption = nil; content.translationPending = false; refresh(); return
        }
        if content.caption?.id != row.id { content.caption = row }
        else if content.caption != row { content.caption = row }
        content.translationPending = model.running && model.subtitleMode != .originalOnly
            && !model.hasCurrentTranslation(for: row)
        refresh()
    }

    func refresh() {
        guard let model else { return }
        let enabled = UserDefaults.standard.object(forKey: "MascotQuickSubtitleEnabled") as? Bool ?? true
        guard !suspendedForMascotMenu, (enabled || manuallyOpened), !dismissed, (model.running || manuallyOpened), !model.isOverlayVisible,
              model.isFloatingMascotVisible, model.mascotWindow?.isVisible == true else {
            hidePanel()
            return
        }
        if content.running != model.running { content.running = model.running }
        let starting = model.busy && !model.running
        if content.starting != starting { content.starting = starting }
        if content.mode != model.subtitleMode { content.mode = model.subtitleMode }
        if let row = content.caption {
            content.translationPending = model.running && model.subtitleMode != .originalOnly
                && !model.hasCurrentTranslation(for: row)
        }
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: MascotSubtitlePlacement.height),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.title = "Phụ đề nhanh trên mascot"
            window.identifier = NSUserInterfaceItemIdentifier("mascot-quick-subtitle")
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isOpaque = false; window.backgroundColor = .clear
            window.hasShadow = false; window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: MascotQuickSubtitleView(content: content, model: model,
                open: { [weak model] in model?.showOverlay() },
                stop: { [weak model] in Task {
                    guard let model else { return }
                    if model.running { await model.stop() } else { await model.startFromMascot() }
                } },
                hide: { [weak self] in self?.hideCompact() }))
            panel = window
        }
        if let panel, let mascot = model.mascotWindow, panel.parent !== mascot {
            panel.parent?.removeChildWindow(panel)
            mascot.addChildWindow(panel, ordered: .above)
        }
        position()
        if panel?.isVisible != true { panel?.orderFrontRegardless() }
    }

    private func position() {
        guard let panel, let mascot = model?.mascotWindow else { return }
        let placement = MascotSubtitlePlacement.resolve(
            mascotFrame: mascot.frame, headBounds: model?.mascotHeadBounds,
            screen: mascot.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? mascot.frame)
        let frame = placement.frame
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }
}

struct MascotSubtitlePlacement {
    let frame: CGRect
    let arrowBelow: Bool
    let arrowX: CGFloat

    /// Room for the header plus about two lines of original and two to three of translation,
    /// so a long sentence is not cut off (the text also scrolls to its newest part).
    static let height: CGFloat = 160

    static func resolve(mascotFrame: CGRect, headBounds: CGRect?, screen: CGRect) -> Self {
        let width = min(480, max(240, screen.width - 16)), height = Self.height
        let headX = mascotFrame.minX + (headBounds?.midX ?? mascotFrame.width / 2)
        let headY = headBounds.map { mascotFrame.maxY - $0.minY } ?? (mascotFrame.minY + 84)
        let feetY = headBounds.map { mascotFrame.maxY - $0.maxY } ?? mascotFrame.minY
        let above = headY + 4
        let below = above + height > screen.maxY - 8
        let y = below ? feetY - height - 4 : above
        let preferredX = headX - width / 2
        let safeMinX = screen.minX + 8
        let safeMaxX = screen.maxX - width - 8
        let arrowAlignedMinX = max(safeMinX, headX - (width - 24))
        let arrowAlignedMaxX = min(safeMaxX, headX - 24)
        let frameX = arrowAlignedMinX <= arrowAlignedMaxX
            ? min(max(preferredX, arrowAlignedMinX), arrowAlignedMaxX)
            : max(safeMinX, min(preferredX, safeMaxX))
        let frame = CGRect(x: frameX,
                           y: max(screen.minY + 8, min(y, screen.maxY - height - 8)), width: width, height: height)
        return Self(frame: frame, arrowBelow: !below, arrowX: headX - frame.minX)
    }
}

@MainActor final class MascotQuickSubtitleContent: ObservableObject {
    @Published var running = false
    @Published var starting = false
    @Published var caption: Caption?
    @Published var translationPending = false
    @Published var mode: SubtitleDisplayMode = .bilingual
}

private struct MascotQuickSubtitleView: View {
    @ObservedObject var content: MascotQuickSubtitleContent
    @ObservedObject var model: MeetingModel
    let open: () -> Void
    let stop: () -> Void
    let hide: () -> Void
    @State private var hovered = false
    private static let bottomID = "quick-subtitle-bottom"
    private var ink: Color { TransToolsSurface.glassText.color }
    private var secondaryInk: Color { TransToolsSurface.glassSecondaryText.color }
    private let mintInk = TransToolsTheme.accent
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                FeatureIcon(symbol: "captions.bubble", color: .meeting, size: 20)
                    .overlay(alignment: .bottomTrailing) {
                        if content.running {
                            Circle().fill(TransToolsStatusColor.listening.color).frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Color.white, lineWidth: 1.2))
                                .offset(x: 2, y: 2)
                        }
                    }
                    .help(content.starting ? "Đang kết nối…" : (content.running ? "Phụ đề nhanh · Đang nghe" : "Phụ đề nhanh"))
                QuickSubtitleLanguageChip(model: model, ink: ink, secondaryInk: secondaryInk)
                QuickSubtitleModePicker(model: model, ink: ink, secondaryInk: secondaryInk)
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    Button(action: stop) { Image(systemName: content.running ? "stop.fill" : "play.fill").frame(width: 26, height: 26) }
                        .buttonStyle(MiniToolHUDIconButtonStyle(light: true))
                        .disabled(content.starting)
                        .help(content.running ? "Dừng cuộc họp và lưu bản ghi" : "Bắt đầu cuộc họp")
                    Button(action: open) { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 26, height: 26) }
                        .buttonStyle(MiniToolHUDIconButtonStyle(light: true)).help("Mở phụ đề đầy đủ")
                    Button(action: hide) { Image(systemName: "xmark").frame(width: 26, height: 26) }
                        .buttonStyle(MiniToolHUDIconButtonStyle(light: true, close: true))
                        .help("Ẩn thanh phụ đề trong phiên này").accessibilityLabel("Ẩn phụ đề nhanh")
                }
            }
            .frame(height: 28)
            .padding(.leading, 14).padding(.trailing, 10)
            .padding(.top, 8).padding(.bottom, 8)
            PanelHairline()
            if let row = content.caption {
                ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 4) {
                        if content.mode != .translationOnly {
                            Text(row.original).font(.system(size: content.mode == .bilingual ? 13 : 15, weight: content.mode == .bilingual ? .regular : .semibold))
                                .foregroundStyle(content.mode == .bilingual ? secondaryInk : ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if content.mode != .originalOnly {
                            if row.vietnamese.isEmpty {
                                Text(content.running ? "Đang dịch…" : "Chưa có bản dịch")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(secondaryInk)
                            } else {
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(row.vietnamese)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if content.translationPending {
                                        ProgressView().controlSize(.mini).scaleEffect(0.65)
                                            .help("Đang cập nhật bản dịch")
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .contentShape(Rectangle()).onTapGesture(perform: open)
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .scrollIndicators(.visible)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // A long sentence keeps growing at its end: follow it so the newest words stay in view.
                .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                .onChange(of: row) { _, _ in
                    DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                }
                }
            } else {
                Text(content.starting ? "Đang kết nối nguồn âm thanh…" : (content.running ? "Đang chờ lời nói…" : "Bấm Bắt đầu để hiện phụ đề"))
                    .font(.system(size: 13)).foregroundStyle(secondaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.vertical, 9)
            }
        }
        .background { GlassPanelBackground(cornerRadius: 16) }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .buttonStyle(.plain)
        .foregroundStyle(ink, secondaryInk, TransToolsSurface.glassTertiaryText.color)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .contextMenu { contextActions }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Phụ đề nhanh trên mascot")
        .enableAppleTranslationSession(
            // Keep Apple's native session mounted while this mini HUD is idle.
            // Mascot-started meetings hide the dashboard, so waiting until
            // `running` becomes true can make the first live captions pay the
            // TranslationSession setup cost on the critical path.
            when: model.provider == .apple,
            source: model.sourceLanguage,
            target: model.targetLanguage
        )
    }
}

private extension MascotQuickSubtitleView {
    /// Right-click: copy the current sentence without opening the full board.
    @ViewBuilder var contextActions: some View {
        if let row = content.caption {
            if !row.vietnamese.isEmpty {
                Button("Sao chép bản dịch") { Self.copy(row.vietnamese) }
            }
            Button("Sao chép câu gốc") { Self.copy(row.original) }
            if !row.vietnamese.isEmpty {
                Button("Sao chép cả hai") { Self.copy(row.original + "\n" + row.vietnamese) }
            }
            Divider()
        }
        Button("Mở phụ đề đầy đủ", action: open)
        Button("Ẩn phụ đề nhanh", action: hide)
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        PanelAnnouncer.announce("Đã chép")
    }
}

/// Which way the quick subtitle translates: a click swaps the pair, a right click picks either
/// language. While only the transcript shows it names the spoken language alone.
struct QuickSubtitleLanguageChip: View {
    @ObservedObject var model: MeetingModel
    var ink: Color
    var secondaryInk: Color

    var body: some View {
        Button {
            if model.subtitleMode != .originalOnly { swap() }
        } label: {
            HStack(spacing: 4) {
                Text(model.sourceLanguage.shortName)
                if model.subtitleMode != .originalOnly {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(secondaryInk)
                    Text(model.targetLanguage.shortName)
                }
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(ink.opacity(0.08)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .contextMenu {
            Button("Đổi chiều  \(model.targetLanguage.shortName) → \(model.sourceLanguage.shortName)") { swap() }
                .disabled(model.subtitleMode == .originalOnly)
            Divider()
            Picker("Ngôn ngữ nói", selection: Binding(
                get: { model.sourceLanguage },
                set: { lang in
                    guard model.sourceLanguage != lang else { return }
                    model.sourceLanguage = lang
                    restartIfRunning()
                })) {
                ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.displayName)").tag($0) }
            }
            if model.subtitleMode != .originalOnly {
                Picker("Dịch sang", selection: $model.targetLanguage) {
                    ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.displayName)").tag($0) }
                }
            }
        }
        .help(model.subtitleMode == .originalOnly
              ? "Ngôn ngữ nói. Bấm phải để chọn"
              : "Bấm để đổi chiều dịch, bấm phải để chọn ngôn ngữ")
        .accessibilityLabel("Ngôn ngữ \(model.sourceLanguage.displayName) sang \(model.targetLanguage.displayName)")
    }

    private func swap() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.swapLanguages() }
        restartIfRunning()
    }

    private func restartIfRunning() {
        if model.running { Task { await model.restartSpeechRecognition() } }
    }
}

/// Song ngữ, only the translation, or only the transcript (no translating at all).
struct QuickSubtitleModePicker: View {
    @ObservedObject var model: MeetingModel
    var ink: Color
    var secondaryInk: Color
    @Namespace private var selection

    static let modes: [(SubtitleDisplayMode, String, String)] = [
        (.bilingual, "Song ngữ", "Câu gốc và bản dịch"),
        (.translationOnly, "Bản dịch", "Chỉ bản dịch"),
        (.originalOnly, "Chép lời", "Chỉ chép lời nói, không dịch"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.modes, id: \.0) { mode, title, hint in
                let selected = model.subtitleMode == mode
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { model.subtitleMode = mode }
                } label: {
                    Text(title)
                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.white : secondaryInk)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background {
                            if selected {
                                Capsule().fill(TransToolsTheme.accent)
                                    .matchedGeometryEffect(id: "mode", in: selection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(hint)
                .accessibilityLabel("Chế độ \(title)")
                .accessibilityHint(hint)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(1)
        .background(Capsule().fill(ink.opacity(0.08)))
        .fixedSize()
    }
}

struct MascotSubtitleBubble: InsettableShape {
    var arrowX: CGFloat
    let arrowBelow: Bool
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> some InsettableShape { insetted(by: amount) }

    func insetted(by amount: CGFloat) -> MascotSubtitleBubble {
        var shape = self
        shape.insetAmount += amount
        shape.arrowX = max(0, shape.arrowX - amount)
        return shape
    }

    func tailTip(in inputRect: CGRect) -> CGPoint {
        let rect = inputRect.insetBy(dx: insetAmount, dy: insetAmount)
        let x = rect.minX + min(max(arrowX, 24), rect.width - 24)
        return CGPoint(x: x, y: arrowBelow ? rect.maxY : rect.minY)
    }

    func path(in rect: CGRect) -> Path {
        let rect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let r: CGFloat = 12, bodyBottom = rect.maxY - 10
        let left = rect.minX, right = rect.maxX, top = rect.minY
        let x = rect.minX + min(max(arrowX, 24), rect.width - 24)
        var p = Path()
        p.move(to: CGPoint(x: left + r, y: top))
        p.addLine(to: CGPoint(x: right - r, y: top))
        p.addQuadCurve(to: CGPoint(x: right, y: top + r), control: CGPoint(x: right, y: top))
        p.addLine(to: CGPoint(x: right, y: bodyBottom - r))
        p.addQuadCurve(to: CGPoint(x: right - r, y: bodyBottom), control: CGPoint(x: right, y: bodyBottom))
        p.addLine(to: CGPoint(x: x + 9, y: bodyBottom))
        p.addLine(to: CGPoint(x: x, y: rect.maxY))
        p.addLine(to: CGPoint(x: x - 9, y: bodyBottom))
        p.addLine(to: CGPoint(x: left + r, y: bodyBottom))
        p.addQuadCurve(to: CGPoint(x: left, y: bodyBottom - r), control: CGPoint(x: left, y: bodyBottom))
        p.addLine(to: CGPoint(x: left, y: top + r))
        p.addQuadCurve(to: CGPoint(x: left + r, y: top), control: CGPoint(x: left, y: top))
        p.closeSubpath()
        return arrowBelow ? p : p.applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rect.minY + rect.maxY))
    }
}
