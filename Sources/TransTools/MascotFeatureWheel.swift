import SwiftUI
import SharedCore

/// The mascot's tools, opened by clicking it, in the style picked in Settings
/// (`MascotMenuStyle`): a ring of round chips, a "D" column of labelled pills, one glass card
/// with group headings, or a Dock-like fan of icons. Tools are grouped by colour; the hovered
/// tool's hint shows above the mascot. Animates only while opening, closing or hovering.
struct MascotFeatureWheel: View {
    @ObservedObject var model: MeetingModel
    @Binding var isPresented: Bool
    var geometry: MascotMenuGeometry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Bool
    @State private var hoveredFeature: Int?
    @State private var keyMonitor: Any?

    init(model: MeetingModel, isPresented: Binding<Bool>, geometry: MascotMenuGeometry, startsExpanded: Bool = false) {
        self.model = model
        self._isPresented = isPresented
        self.geometry = geometry
        self._expanded = State(initialValue: startsExpanded)
    }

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
        var shortcut: String? = nil
    }

    /// Item counts of the groups, top to bottom: meeting, translation, learning, system.
    static let groups = [3, 4, 3, 1]

    /// Top to bottom, one colour family per group.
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
                      colors: [Self.rgb(0.26, 0.76, 0.76), Self.rgb(0.08, 0.50, 0.56)], kind: .meetingPanel, shortcut: "⌥M"),
            WheelItem(title: "Phụ đề", hint: "Bật / tắt phụ đề nổi", icon: "captions.bubble.fill",
                      colors: [Self.rgb(0.40, 0.84, 0.56), Self.rgb(0.14, 0.58, 0.38)], kind: .overlay),
            // Dịch: sky to indigo.
            WheelItem(title: "Chụp & Dịch", hint: "Quét OCR vùng màn hình", icon: "text.viewfinder",
                      colors: [Self.rgb(0.22, 0.72, 0.98), Self.rgb(0.10, 0.48, 0.88)], kind: .ocr, shortcut: "⌥S"),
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
            switch geometry.style {
            case .ring, .letterD, .halfMoon:
                if let chips = geometry.chips {
                    ForEach(list.indices, id: \.self) { index in ringChip(list[index], index: index, layout: chips) }
                    powerButton(at: chips.powerOffset)
                }
                caption(list)
            case .fan:
                if let fan = geometry.fan {
                    ForEach(list.indices, id: \.self) { index in fanItem(list[index], index: index, layout: fan) }
                    powerButton(at: fan.powerOffset)
                }
            case .card:
                if let card = geometry.card { cardMenu(list, layout: card) }
            case .grid:
                if let panel = geometry.panel { gridMenu(list, layout: panel) }
            case .dock:
                if let panel = geometry.panel { dockBar(list, layout: panel) }
            }
        }
        .frame(width: geometry.canvasSize, height: geometry.canvasSize)
        // Esc closes the wheel (contracts/shell-ui.md §7).
        .onExitCommand { close() }
        .onAppear { startKeyboard() }
        .onDisappear { stopKeyboard() }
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

    /// A round chip (styles `.ring`, `.letterD`, `.halfMoon`).
    private func ringChip(_ item: WheelItem, index: Int, layout: MascotWheelLayout) -> some View {
        let chipSize = MascotWheelLayout.chipSize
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

    /// Small, quiet hide-mascot button apart from the tools.
    private func powerButton(at offset: CGPoint) -> some View {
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
        .offset(x: offset.x, y: offset.y)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion ? nil : (expanded
            ? .spring(response: 0.24, dampingFraction: 0.8).delay(0.12)
            : .easeIn(duration: 0.09)), value: expanded)
    }

    // MARK: - Fan

    /// A rounded icon on the fan with its name in a glass label on the outer side (style `.fan`).
    @ViewBuilder
    private func fanItem(_ item: WheelItem, index: Int, layout: MascotFanLayout) -> some View {
        let hovered = hoveredFeature == index
        let target = layout.iconOffsets.indices.contains(index) ? layout.iconOffsets[index] : .zero
        let size = MascotFanLayout.iconSize
        let side: CGFloat = layout.opensRight ? 1 : -1
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let progress: CGFloat = expanded || reduceMotion ? 1 : 0.15
        let appear: Animation? = reduceMotion ? nil : (expanded
            ? .spring(response: 0.32, dampingFraction: 0.78).delay(Double(index) * 0.02)
            : .easeIn(duration: 0.09))

        Button { select(item) } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: item.icon)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .symbolEffect(.bounce, options: .speed(1.4), value: !reduceMotion && hovered)
                    .frame(width: size, height: size)
                if showsLiveDot(item) {
                    Circle().fill(Color.white).frame(width: 6, height: 6)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                        .padding(4)
                }
            }
            .background(shape.fill(LinearGradient(colors: item.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center))
                .allowsHitTesting(false))
            .overlay(shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8))
            .shadow(color: .black.opacity(hovered ? 0.28 : 0.16), radius: hovered ? 8 : 4, y: hovered ? 4 : 2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(width: size, height: size)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.hint)
        .help(item.hint)
        .onContinuousHover(perform: hover(index))
        .scaleEffect(hovered && !reduceMotion ? 1.14 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.66), value: hovered)
        .zIndex(hovered ? 2 : 1)
        .scaleEffect(expanded ? 1 : 0.4)
        .offset(x: target.x * progress, y: target.y * progress)
        .opacity(expanded ? 1 : 0)
        .animation(appear, value: expanded)

        Button { select(item) } label: {
            Text(item.title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(hovered ? Color.white : TransToolsSurface.glassText.color)
                .lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 4.5)
                .background {
                    ZStack {
                        GlassPanelBackground(cornerRadius: 11)
                        Capsule(style: .continuous).fill(item.colors[1]).opacity(hovered ? 1 : 0)
                    }
                }
                .fixedSize()
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(width: MascotFanLayout.labelWidth, alignment: layout.opensRight ? .leading : .trailing)
        .accessibilityHidden(true)
        .onContinuousHover(perform: hover(index))
        .zIndex(hovered ? 2 : 1)
        .offset(x: (target.x + side * (size / 2 + MascotFanLayout.labelGap + MascotFanLayout.labelWidth / 2)) * progress,
                y: target.y * progress)
        .opacity(expanded ? 1 : 0)
        .animation(appear, value: expanded)
    }

    // MARK: - Grid and Dock

    /// The list plus the hide button, as the grid and Dock show it.
    private func withPower(_ list: [WheelItem]) -> [(item: WheelItem, index: Int)] {
        list.enumerated().map { ($0.element, $0.offset) } + [(powerItem, powerIndex)]
    }

    private func roundedIcon(_ item: WheelItem, size: CGFloat, hovered: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        let isPower: Bool = { if case .power = item.kind { return true }; return false }()
        return ZStack(alignment: .topTrailing) {
            Image(systemName: item.icon)
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(isPower ? Self.rgb(0.90, 0.24, 0.28) : Color.white)
                .symbolEffect(.bounce, options: .speed(1.4), value: !reduceMotion && hovered)
                .frame(width: size, height: size)
            if showsLiveDot(item) {
                Circle().fill(Color.white).frame(width: 6, height: 6)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .padding(4)
            }
        }
        .background(shape.fill(LinearGradient(colors: item.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(shape.fill(LinearGradient(colors: [Color.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center))
            .allowsHitTesting(false))
        .overlay(shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 0.8))
        .shadow(color: .black.opacity(hovered ? 0.26 : 0.12), radius: hovered ? 6 : 2.5, y: hovered ? 3 : 1)
    }

    /// A glass card of icons with their names, four to a row (style `.grid`).
    private func gridMenu(_ list: [WheelItem], layout: MascotPanelLayout) -> some View {
        let entries = withPower(list)
        let cell = MascotPanelLayout.gridCell
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell.width), spacing: 0), count: layout.columns), spacing: 0) {
            ForEach(entries.indices, id: \.self) { i in
                let entry = entries[i]
                let hovered = hoveredFeature == entry.index
                Button { select(entry.item) } label: {
                    VStack(spacing: 5) {
                        roundedIcon(entry.item, size: 38, hovered: hovered)
                            .scaleEffect(hovered && !reduceMotion ? 1.1 : 1)
                        Text(entry.index == powerIndex ? "Ẩn" : entry.item.title)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(TransToolsSurface.glassText.color)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: cell.width - 6)
                    }
                    .frame(width: cell.width, height: cell.height)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TransToolsSurface.glassText.color.opacity(hovered ? 0.08 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(entry.item.hint)
                .accessibilityLabel(entry.item.title)
                .onContinuousHover(perform: hover(entry.index))
                .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.66), value: hovered)
                .opacity(expanded ? 1 : 0)
                .scaleEffect(expanded ? 1 : 0.7)
                .animation(reduceMotion ? nil : (expanded
                    ? .spring(response: 0.3, dampingFraction: 0.78).delay(Double(i) * 0.012)
                    : .easeIn(duration: 0.09)), value: expanded)
            }
        }
        .padding(MascotPanelLayout.gridPadding)
        .frame(width: layout.size.width, height: layout.size.height)
        .background(GlassPanelBackground(cornerRadius: 20))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        .scaleEffect(expanded ? 1 : 0.92, anchor: layout.opensRight ? .leading : .trailing)
        .opacity(expanded ? 1 : 0)
        .offset(x: layout.offset.x, y: layout.offset.y)
        .animation(reduceMotion ? nil : (expanded ? .spring(response: 0.28, dampingFraction: 0.86) : .easeIn(duration: 0.09)),
                   value: expanded)
    }

    /// A glass bar of icons, the hovered one magnified with its name over it (style `.dock`).
    private func dockBar(_ list: [WheelItem], layout: MascotPanelLayout) -> some View {
        let entries = withPower(list)
        let icon = MascotPanelLayout.dockIcon
        return HStack(spacing: MascotPanelLayout.dockSpacing) {
            ForEach(entries.indices, id: \.self) { i in
                let entry = entries[i]
                let hovered = hoveredFeature == entry.index
                let near = hoveredFeature.map { abs(($0 == powerIndex ? entries.count - 1 : $0) - i) == 1 } ?? false
                if entry.index == powerIndex {
                    Rectangle().fill(TransToolsSurface.glassText.color.opacity(0.15)).frame(width: 1, height: icon * 0.7)
                }
                Button { select(entry.item) } label: {
                    roundedIcon(entry.item, size: icon, hovered: hovered)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.item.title)
                .accessibilityHint(entry.item.hint)
                .onContinuousHover(perform: hover(entry.index))
                .overlay(alignment: .top) {
                    if hovered {
                        Text(entry.item.title)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(TransToolsSurface.glassText.color)
                            .fixedSize()
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(GlassPanelBackground(cornerRadius: 10))
                            .offset(y: -34)
                            .transition(.opacity)
                            .allowsHitTesting(false)
                    }
                }
                .scaleEffect(reduceMotion ? 1 : (hovered ? 1.28 : (near ? 1.1 : 1)), anchor: .bottom)
                .zIndex(hovered ? 2 : (near ? 1 : 0))
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.7), value: hoveredFeature)
                .offset(y: expanded || reduceMotion ? 0 : 14)
                .opacity(expanded ? 1 : 0)
                .animation(reduceMotion ? nil : (expanded
                    ? .spring(response: 0.3, dampingFraction: 0.75).delay(Double(i) * 0.018)
                    : .easeIn(duration: 0.09)), value: expanded)
            }
        }
        .padding(MascotPanelLayout.dockPadding)
        .frame(width: layout.size.width, height: layout.size.height)
        .background(GlassPanelBackground(cornerRadius: 18))
        .shadow(color: .black.opacity(0.16), radius: 16, y: 6)
        .opacity(expanded ? 1 : 0)
        .scaleEffect(expanded ? 1 : 0.94, anchor: layout.below ? .top : .bottom)
        .offset(x: layout.offset.x, y: layout.offset.y)
        .animation(reduceMotion ? nil : (expanded ? .spring(response: 0.28, dampingFraction: 0.86) : .easeIn(duration: 0.09)),
                   value: expanded)
    }

    // MARK: - Card

    private static let groupTitles = ["Cuộc họp", "Dịch", "Học"]

    /// One glass card: a heading per group, a row per tool, settings and hide in the footer
    /// (style `.card`).
    private func cardMenu(_ list: [WheelItem], layout: MascotCardLayout) -> some View {
        var sections: [(title: String, indices: [Int])] = []
        var start = 0
        for (g, count) in Self.groups.enumerated() {
            sections.append((g < Self.groupTitles.count ? Self.groupTitles[g] : "", Array(start..<min(start + count, list.count))))
            start += count
        }
        let footer = sections.popLast()?.indices ?? []

        return VStack(alignment: .leading, spacing: 0) {
            ForEach(sections.indices, id: \.self) { s in
                Text(sections[s].title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(TransToolsSurface.glassSecondaryText.color)
                    .padding(.horizontal, 10)
                    .frame(height: MascotCardLayout.headerHeight, alignment: .bottomLeading)
                    .padding(.bottom, 0)
                ForEach(sections[s].indices, id: \.self) { index in cardRow(list[index], index: index) }
            }
            Rectangle().fill(TransToolsSurface.glassText.color.opacity(0.1)).frame(height: 1).padding(.horizontal, 6).padding(.top, 6)
            HStack(spacing: 4) {
                ForEach(footer, id: \.self) { index in footerButton(list[index], index: index) }
                Spacer(minLength: 0)
                footerButton(powerItem, index: powerIndex)
            }
            .frame(height: MascotCardLayout.footerHeight - 7)
        }
        .padding(MascotCardLayout.padding)
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .background(GlassPanelBackground(cornerRadius: 16))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
        .scaleEffect(expanded ? 1 : 0.9, anchor: layout.opensRight ? .leading : .trailing)
        .opacity(expanded ? 1 : 0)
        .offset(x: layout.offset.x + (expanded || reduceMotion ? 0 : (layout.opensRight ? -14 : 14)), y: layout.offset.y)
        .animation(reduceMotion ? nil : (expanded ? .spring(response: 0.28, dampingFraction: 0.86) : .easeIn(duration: 0.09)),
                   value: expanded)
    }

    private func cardRow(_ item: WheelItem, index: Int) -> some View {
        let hovered = hoveredFeature == index
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button { select(item) } label: {
            HStack(spacing: 9) {
                ZStack {
                    shape.fill(LinearGradient(colors: item.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: item.icon)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color.white)
                }
                .frame(width: 22, height: 22)
                .overlay(shape.strokeBorder(Color.white.opacity(hovered ? 0.5 : 0.2), lineWidth: 0.6))
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(hovered ? Color.white : TransToolsSurface.glassText.color)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if showsLiveDot(item) {
                    Circle().fill(hovered ? Color.white : Self.rgb(0.95, 0.30, 0.32)).frame(width: 7, height: 7)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                } else if let shortcut = item.shortcut {
                    Text(shortcut)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(hovered ? Color.white.opacity(0.85) : TransToolsSurface.glassSecondaryText.color)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: MascotCardLayout.rowHeight)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(item.colors[1]).opacity(hovered ? 1 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.hint)
        .accessibilityLabel(item.title)
        .accessibilityHint(item.hint)
        .onContinuousHover(perform: hover(index))
    }

    private func footerButton(_ item: WheelItem, index: Int) -> some View {
        let hovered = hoveredFeature == index
        let isPower: Bool = { if case .power = item.kind { return true }; return false }()
        return Button { select(item) } label: {
            HStack(spacing: 5) {
                Image(systemName: item.icon).font(.system(size: 11, weight: .semibold))
                Text(isPower ? "Ẩn \(MascotIdentity.name)" : item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(isPower && hovered ? Self.rgb(0.90, 0.24, 0.28) : TransToolsSurface.glassSecondaryText.color)
            .padding(.horizontal, 8).frame(height: 26)
            .background(Capsule().fill(TransToolsSurface.glassText.color.opacity(hovered ? 0.1 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(item.hint)
        .accessibilityLabel(item.title)
        .onContinuousHover(perform: hover(index))
    }

    // MARK: - Keyboard

    /// Arrow keys move the highlight (a row at a time in the grid), Return or Space opens the
    /// highlighted tool, Esc closes. The mascot panel takes key only while the menu is open.
    private func startKeyboard() {
        guard keyMonitor == nil, let panel = model.mascotWindow as? MascotPanel else { return }
        panel.takesKeyboard = true
        panel.makeKey()
        let list = items
        let count = list.count + 1  // tools plus the hide button
        let rowStep = geometry.style == .grid ? (geometry.panel?.columns ?? 4) : 1
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window === panel else { return event }
            let current = hoveredFeature ?? -1
            func move(_ step: Int) {
                let start = current < 0 ? (step > 0 ? -1 : 0) : current
                hoveredFeature = ((start + step) % count + count) % count
            }
            switch event.keyCode {
            case 53: close(); return nil                                    // Esc
            case 123: move(-1); return nil                                  // ←
            case 124: move(1); return nil                                   // →
            case 126: move(-rowStep); return nil                            // ↑
            case 125: move(rowStep); return nil                             // ↓
            case 36, 76, 49:                                                // Return, Enter, Space
                guard let index = hoveredFeature else { move(1); return nil }
                select(index == powerIndex ? powerItem : list[index])
                return nil
            default: return event
            }
        }
    }

    private func stopKeyboard() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let panel = model.mascotWindow as? MascotPanel {
            panel.takesKeyboard = false
            if panel.isKeyWindow { panel.resignKey() }
        }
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
