import SwiftUI
import SharedCore

/// Transparent desktop orbit around the mascot: colourful feature chips, grouped by colour
/// with a gap between groups, and a caption above the mascot's head for the hovered chip.
/// Near a screen edge the chips fan out into the screen instead (`MascotWheelLayout`).
/// The hide-mascot button sits apart, under or beside the mascot. Animates only while
/// opening, closing or hovering.
struct MascotFeatureWheel: View {
    @ObservedObject var model: MeetingModel
    @Binding var isPresented: Bool
    var layout: MascotWheelLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Bool
    @State private var hoveredFeature: Int?

    init(model: MeetingModel, isPresented: Binding<Bool>, layout: MascotWheelLayout, startsExpanded: Bool = false) {
        self.model = model
        self._isPresented = isPresented
        self.layout = layout
        self._expanded = State(initialValue: startsExpanded)
    }

    private let chipSize = MascotWheelLayout.chipSize

    private enum WheelItemKind {
        case meeting
        case overlay
        case ocr
        case clipboardTranslate
        case miniTool(MascotMiniTool)
        case meetingPanel
        case settings
        case power
    }

    private struct WheelItem {
        let title: String
        let hint: String
        let icon: String
        /// Top-leading → bottom-trailing gradient of the chip.
        let colors: [Color]
        let kind: WheelItemKind
    }

    /// Item counts of the groups, in ring order: meeting, translation, learning, system.
    static let groups = [3, 4, 3, 1]

    /// Clockwise from the top, one colour family per group.
    private var items: [WheelItem] {
        [
            // Họp: mint and teal.
            WheelItem(
                title: model.running ? "Dừng cuộc họp" : "Cuộc họp",
                hint: model.running ? "Dừng và lưu bản ghi" : "Ghi âm & dịch trực tiếp",
                icon: model.running ? "stop.fill" : "waveform",
                colors: model.running ? [Self.rgb(0.98, 0.42, 0.40), Self.rgb(0.86, 0.18, 0.26)] : [Self.rgb(0.30, 0.82, 0.66), Self.rgb(0.10, 0.56, 0.48)],
                kind: .meeting
            ),
            WheelItem(title: "Bảng cuộc họp", hint: model.running ? "Đang nghe · xem phụ đề" : "Mở bảng dưới thanh menu", icon: "rectangle.on.rectangle",
                      colors: [Self.rgb(0.26, 0.76, 0.76), Self.rgb(0.08, 0.50, 0.56)], kind: .meetingPanel),
            WheelItem(title: "Phụ đề", hint: "Bật / tắt phụ đề nổi", icon: "captions.bubble.fill",
                      colors: [Self.rgb(0.40, 0.84, 0.56), Self.rgb(0.14, 0.58, 0.38)], kind: .overlay),
            // Dịch: sky to indigo.
            WheelItem(title: "Chụp & Dịch", hint: "Quét OCR vùng màn hình", icon: "text.viewfinder",
                      colors: [Self.rgb(0.22, 0.72, 0.98), Self.rgb(0.10, 0.48, 0.88)], kind: .ocr),
            WheelItem(title: "Dịch Clipboard", hint: "Dịch ngay nội dung vừa copy", icon: "doc.on.clipboard.fill",
                      colors: [Self.rgb(0.38, 0.62, 1.0), Self.rgb(0.18, 0.38, 0.92)], kind: .clipboardTranslate),
            WheelItem(title: "Dịch nhanh", hint: "Gõ & dịch ngay cạnh mascot", icon: "character.bubble.fill",
                      colors: [Self.rgb(0.30, 0.80, 0.96), Self.rgb(0.08, 0.56, 0.80)], kind: .miniTool(.translation)),
            WheelItem(title: "Đọc văn bản", hint: "Đọc to bằng giọng AI", icon: "speaker.wave.2.fill",
                      colors: [Self.rgb(0.50, 0.54, 1.0), Self.rgb(0.30, 0.30, 0.88)], kind: .miniTool(.reader)),
            // Học: warm coral, orange and amber.
            WheelItem(title: "Trò chuyện", hint: "Hội thoại song ngữ", icon: "bubble.left.and.bubble.right.fill",
                      colors: [Self.rgb(1.0, 0.50, 0.70), Self.rgb(0.88, 0.26, 0.54)], kind: .miniTool(.conversation)),
            WheelItem(title: "Học ngôn ngữ", hint: "Ôn thẻ đến hạn", icon: "graduationcap.fill",
                      colors: [Self.rgb(0.98, 0.58, 0.38), Self.rgb(0.88, 0.36, 0.20)], kind: .miniTool(.learning)),
            WheelItem(title: "Sổ tay", hint: "Bản ghi các cuộc họp", icon: "book.closed.fill",
                      colors: [Self.rgb(1.0, 0.72, 0.30), Self.rgb(0.94, 0.50, 0.14)], kind: .miniTool(.notebook)),
            // Hệ thống.
            WheelItem(title: "Cài đặt", hint: "Mở cửa sổ Cài đặt", icon: "gearshape.fill",
                      colors: [Self.rgb(0.50, 0.56, 0.64), Self.rgb(0.30, 0.36, 0.44)], kind: .settings),
        ]
    }

    private var powerItem: WheelItem {
        WheelItem(title: "Tạm biệt \(MascotIdentity.name)", hint: "Ẩn mascot, app chạy nền", icon: "power",
                  colors: [Self.rgb(0.96, 0.96, 0.97), Self.rgb(0.86, 0.87, 0.89)], kind: .power)
    }

    /// `hoveredFeature` value of the hide-mascot button.
    private var powerIndex: Int { items.count }

    /// The start/stop chip and the Meeting-panel chip both show the "listening" dot.
    private func showsLiveDot(_ item: WheelItem) -> Bool {
        guard model.running else { return false }
        switch item.kind {
        case .meeting, .meetingPanel: return true
        default: return false
        }
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var body: some View {
        let list = items
        ZStack {
            ForEach(list.indices, id: \.self) { index in
                chip(list[index], index: index)
            }
            powerButton
            caption(list)
        }
        .frame(width: layout.canvasSize, height: layout.canvasSize)
        // Esc closes the wheel (contracts/shell-ui.md §7).
        .onExitCommand { close() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vòng công cụ \(MascotIdentity.name)")
        .task {
            guard !expanded else { return }
            // Let AppKit finish resizing the panel before animating the chips out.
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) { expanded = true }
        }
    }

    // MARK: - Layers

    /// Title and hint of the hovered chip, above the mascot's head. Kept narrow so it
    /// fits inside the inner ring without touching it.
    @ViewBuilder
    private func caption(_ list: [WheelItem]) -> some View {
        let entry: WheelItem? = hoveredFeature.flatMap { index in
            index == powerIndex ? powerItem : (list.indices.contains(index) ? list[index] : nil)
        }
        ZStack {
            if let entry {
                VStack(spacing: 1) {
                    Text(entry.title)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(TransToolsSurface.glassText.color)
                    Text(entry.hint)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(TransToolsSurface.glassSecondaryText.color)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 112)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(GlassPanelBackground(cornerRadius: 15))
                .id(entry.title)
                .transition(.opacity.combined(with: .offset(y: 4)))
            }
        }
        .offset(y: -47)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: hoveredFeature)
        .allowsHitTesting(false)
    }

    // MARK: - Chips

    private func hover(_ index: Int) -> (HoverPhase) -> Void {
        { phase in
            switch phase {
            case .active:
                if hoveredFeature != index { hoveredFeature = index }
            case .ended:
                if hoveredFeature == index { hoveredFeature = nil }
            }
        }
    }

    private func chip(_ item: WheelItem, index: Int) -> some View {
        let hovered = hoveredFeature == index
        let target = layout.chipOffsets.indices.contains(index) ? layout.chipOffsets[index] : .zero
        let theta = atan2(Double(target.y), Double(target.x))
        let radius = hypot(Double(target.x), Double(target.y))
        // Chips spin out along the orbit from a slightly earlier angle.
        let sweep = expanded || reduceMotion ? 0 : -0.6
        let distance = expanded ? radius : radius * 0.3
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return Button { select(item) } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: item.icon)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Color.white)
                    .symbolEffect(.bounce, options: .speed(1.4), value: !reduceMotion && hovered)
                    .frame(width: chipSize, height: chipSize)
                if showsLiveDot(item) {
                    // Live indicator: the meeting is recording.
                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                        .padding(6)
                }
            }
            .background(shape.fill(LinearGradient(colors: item.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            // Glossy top highlight, stronger on hover.
            .overlay(
                shape.fill(LinearGradient(colors: [Color.white.opacity(hovered ? 0.38 : 0.24), Color.white.opacity(0)],
                                          startPoint: .top, endPoint: .center))
                    .allowsHitTesting(false)
            )
            .overlay(shape.strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
            .shadow(color: item.colors[1].opacity(hovered ? 0.42 : 0.2), radius: hovered ? 10 : 4, y: hovered ? 5 : 2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(width: chipSize, height: chipSize)
        .accessibilityLabel(item.title)
        .accessibilityHint(index == 0 && model.running ? "Dừng cuộc họp và lưu bản ghi" : item.hint)
        .onContinuousHover(perform: hover(index))
        .scaleEffect(hovered && !reduceMotion ? 1.13 : 1)
        .offset(y: hovered && !reduceMotion ? -3 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.66), value: hovered)
        .zIndex(hovered ? 1 : 0)
        .scaleEffect(expanded ? 1 : 0.35)
        .rotationEffect(.degrees(expanded || reduceMotion ? 0 : -25))
        .offset(x: cos(theta + sweep) * distance, y: sin(theta + sweep) * distance)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion ? nil : (expanded
            ? .spring(response: 0.24, dampingFraction: 0.78).delay(Double(index) * 0.015)
            : .easeIn(duration: 0.09)), value: expanded)
    }

    /// Small, quiet hide-mascot button apart from the ring.
    private var powerButton: some View {
        let hovered = hoveredFeature == powerIndex
        let size = MascotWheelLayout.powerSize
        return Button { select(powerItem) } label: {
            Image(systemName: "power")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Self.rgb(0.90, 0.24, 0.28))
                .frame(width: size, height: size)
                .background(Circle().fill(LinearGradient(colors: powerItem.colors, startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 0.8))
                .shadow(color: .black.opacity(hovered ? 0.34 : 0.18), radius: hovered ? 6 : 3, y: hovered ? 3 : 1.5)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: size, height: size)
        .help("Tạm biệt \(MascotIdentity.name) · Ẩn mascot, app vẫn chạy nền")
        .accessibilityLabel(powerItem.title)
        .accessibilityHint(powerItem.hint)
        .onContinuousHover(perform: hover(powerIndex))
        .scaleEffect(hovered && !reduceMotion ? 1.12 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.66), value: hovered)
        .scaleEffect(expanded ? 1 : 0.5)
        .offset(x: layout.powerOffset.x, y: layout.powerOffset.y)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion ? nil : (expanded
            ? .spring(response: 0.24, dampingFraction: 0.8).delay(0.12)
            : .easeIn(duration: 0.09)), value: expanded)
    }

    // MARK: - Actions

    private func close(then action: (() -> Void)? = nil) {
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.09)) { expanded = false }
        Task { @MainActor in
            isPresented = false
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 16 : 35))
            action?()
        }
    }

    private func select(_ item: WheelItem) {
        if case .power = item.kind {
            close { model.hideFloatingMascot() }
            return
        }
        close {
            switch item.kind {
            case .meeting:
                Task {
                    if model.running { await model.stop() }
                    else { await model.startFromMascot() }
                }
            case .overlay:
                model.toggleOverlay()
            case .ocr:
                ScreenOCRService.shared.startInteractiveScreenCaptureAndTranslate()
            case .clipboardTranslate:
                model.miniTools.showClipboardTranslation(model: model)
            case .miniTool(let tool):
                PanelRouter.open(.tool(tool), from: .mascot)
            case .meetingPanel:
                PanelRouter.open(.meeting)
            case .settings:
                PanelRouter.open(.settings())
            case .power:
                break
            }
        }
    }
}

/// One continuous outline keeps the arrow attached without a seam through its base.
struct MascotTooltipBubble: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> some InsettableShape { insetted(by: amount) }

    func insetted(by amount: CGFloat) -> MascotTooltipBubble {
        var shape = self
        shape.insetAmount += amount
        return shape
    }

    func tailTip(in inputRect: CGRect) -> CGPoint {
        let rect = inputRect.insetBy(dx: insetAmount, dy: insetAmount)
        return CGPoint(x: rect.midX, y: rect.maxY)
    }

    func path(in inputRect: CGRect) -> Path {
        let rect = inputRect.insetBy(dx: insetAmount, dy: insetAmount)
        let r: CGFloat = 9
        let bottom = rect.maxY - 6
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: bottom - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: bottom), control: CGPoint(x: rect.maxX, y: bottom))
        path.addLine(to: CGPoint(x: rect.midX + 5, y: bottom))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX - 5, y: bottom))
        path.addLine(to: CGPoint(x: rect.minX + r, y: bottom))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: bottom - r), control: CGPoint(x: rect.minX, y: bottom))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
