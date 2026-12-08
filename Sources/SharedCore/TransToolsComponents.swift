import SwiftUI

/// Text that is still arriving from a model, with a soft blinking caret while it streams.
public struct StreamingText: View {
    public let text: String
    public var isStreaming: Bool
    public var font: Font = .system(size: 13)
    public init(text: String, isStreaming: Bool, font: Font = .system(size: 13)) {
        self.text = text; self.isStreaming = isStreaming; self.font = font
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var caretVisible = true

    public var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 1) {
            if text.isEmpty && isStreaming {
                TypingDots()
            } else {
                Text(LocalizedStringKey(text))
                    .font(font)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isStreaming && !text.isEmpty {
                RoundedRectangle(cornerRadius: 1)
                    .fill(TransToolsTheme.accent)
                    .frame(width: 2, height: 14)
                    .opacity(caretVisible ? 1 : 0.15)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { caretVisible = false }
                    }
            }
        }
        .animation(TransToolsMotion.respecting(reduceMotion, .easeOut(duration: 0.12)), value: text)
    }
}

/// Three pulsing dots for "the model is thinking" before any text arrives.
public struct TypingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false
    public init() {}

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(TransToolsTheme.accent.opacity(0.75))
                    .frame(width: 6, height: 6)
                    .scaleEffect(phase ? 1 : 0.55)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.5).repeatForever().delay(Double(index) * 0.15), value: phase)
            }
        }
        .frame(height: 16)
        .onAppear { phase = true }
        .accessibilityLabel("Đang trả lời")
    }
}

/// Placeholder lines with a light sweep while content loads.
public struct SkeletonLines: View {
    public var count = 3
    public init(count: Int = 3) { self.count = count }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.secondary.opacity(0.13))
                    .frame(height: 11)
                    .frame(maxWidth: index == count - 1 ? 220 : .infinity, alignment: .leading)
            }
        }
        .overlay {
            GeometryReader { proxy in
                LinearGradient(colors: [.clear, Color.white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: proxy.size.width * 0.4)
                    .offset(x: sweep ? proxy.size.width : -proxy.size.width * 0.4)
            }
            .mask(VStack(alignment: .leading, spacing: 9) {
                ForEach(0..<count, id: \.self) { _ in RoundedRectangle(cornerRadius: 4).frame(height: 11) }
            })
            .allowsHitTesting(false)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { sweep = true }
        }
        .accessibilityLabel("Đang tải")
    }
}

/// Centered icon, title, message and an optional action for empty screens.
public struct TransToolsEmptyState: View {
    public let icon: String
    public let title: String
    public var message: String = ""
    public var actionTitle: String?
    public var color: FeatureColor?
    public var action: (() -> Void)?

    public init(icon: String, title: String, message: String = "", actionTitle: String? = nil, color: FeatureColor? = nil, action: (() -> Void)? = nil) {
        self.icon = icon; self.title = title; self.message = message; self.actionTitle = actionTitle; self.color = color; self.action = action
    }

    public var body: some View {
        VStack(spacing: TransToolsSpacing.s) {
            if let color {
                FeatureIcon(symbol: icon, color: color, size: 52)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(TransToolsTheme.accent)
                    .frame(width: 56, height: 56)
                    .background(TransToolsTheme.accent.opacity(0.10), in: Circle())
            }
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: 30))
                    .padding(.top, TransToolsSpacing.xs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}

// MARK: - Standard controls (one look for every toolbar)

/// Text dropdowns: same height, font, border and hover as the secondary button, with a chevron.
/// The label is drawn by SwiftUI (not the system popup), so fonts and spacing match the buttons
/// beside it and the whole control, chevron included, opens the menu.
public struct TransToolsDropdownMenuStyle: MenuStyle {
    public var size: TransToolsControlSize = .regular
    /// Stretch to the available width (form rows) instead of hugging the label.
    public var fill = false
    public init(size: TransToolsControlSize = .regular, fill: Bool = false) {
        self.size = size; self.fill = fill
    }

    public func makeBody(configuration: Configuration) -> some View {
        Menu(configuration)
            .menuStyle(.button)
            .buttonStyle(TransToolsDropdownButtonStyle(size: size, fill: fill))
            .menuIndicator(.hidden)
            .fixedSize(horizontal: !fill, vertical: true)
    }
}

/// The look of a dropdown's closed state (used by `TransToolsDropdownMenuStyle`).
public struct TransToolsDropdownButtonStyle: ButtonStyle {
    public var size: TransToolsControlSize = .regular
    public var fill = false

    /// Also for a plain button that opens a popover, so it matches the dropdowns beside it.
    public init(size: TransToolsControlSize = .regular, fill: Bool = false) {
        self.size = size; self.fill = fill
    }

    public func makeBody(configuration: Configuration) -> some View {
        Dropdown(configuration: configuration, size: size, fill: fill)
    }

    private struct Dropdown: View {
        let configuration: ButtonStyleConfiguration
        let size: TransToolsControlSize
        let fill: Bool
        @State private var hovered = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            HStack(spacing: 6) {
                configuration.label
                    .lineLimit(1)
                if fill { Spacer(minLength: 4) }
                Image(systemName: "chevron.down")
                    .font(.system(size: size == .compact ? 8 : 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: size.fontSize, weight: .semibold))
            .foregroundStyle(Color.primary)
            .symbolRenderingMode(.monochrome)
            .padding(.leading, size.horizontalPadding)
            .padding(.trailing, size.horizontalPadding - 2)
            .frame(height: size.height)
            .background(Color.secondary.opacity(hovered || configuration.isPressed ? 0.12 : 0.06),
                        in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(hovered ? 0.22 : 0.10), lineWidth: 0.8)
                    .allowsHitTesting(false)
            )
            .contentShape(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
            .opacity(enabled ? 1 : 0.45)
            .transToolsButtonCursor()
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.14), value: hovered)
        }
    }
}

/// A picker that looks like every other dropdown in the app (instead of the system popup).
public struct TransToolsMenuPicker<Value: Hashable>: View {
    public let title: String
    @Binding public var selection: Value
    public let options: [Value]
    public let label: (Value) -> String
    public var icon: String?
    public var size: TransToolsControlSize = .regular

    public init(title: String, selection: Binding<Value>, options: [Value], label: @escaping (Value) -> String, icon: String? = nil, size: TransToolsControlSize = .regular) {
        self.title = title; self._selection = selection; self.options = options; self.label = label; self.icon = icon; self.size = size
    }

    public var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    if option == selection { Label(label(option), systemImage: "checkmark") } else { Text(label(option)) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(label(selection)).lineLimit(1)
            }
        }
        .menuStyle(TransToolsDropdownMenuStyle(size: size))
        .accessibilityLabel(title)
        .help(title)
    }
}

/// A Picker's options in the standard dropdown, for pickers whose options are written out
/// as tagged views. `current` is the text shown while it is closed.
public struct TransToolsPickerMenu<Value: Hashable, Options: View>: View {
    public let title: String
    @Binding public var selection: Value
    public let current: String
    public var icon: String?
    public var size: TransToolsControlSize = .regular
    public var fill = false
    @ViewBuilder public let options: () -> Options

    public init(title: String, selection: Binding<Value>, current: String, icon: String? = nil, size: TransToolsControlSize = .regular, fill: Bool = false, @ViewBuilder options: @escaping () -> Options) {
        self.title = title; self._selection = selection; self.current = current; self.icon = icon; self.size = size; self.fill = fill; self.options = options
    }

    public var body: some View {
        Menu {
            Picker(title, selection: $selection) { options() }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(current).lineLimit(1)
            }
        }
        .menuStyle(TransToolsDropdownMenuStyle(size: size, fill: fill))
        .accessibilityLabel("\(title): \(current)")
        .help(title)
    }
}

/// Primary action with a chevron for variants, in one bordered control.
public struct TransToolsSplitButton<MenuContent: View>: View {
    public let title: String
    public var icon: String?
    public var busy = false
    public var size: TransToolsControlSize = .regular
    public let action: () -> Void
    @ViewBuilder public let menu: () -> MenuContent
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled

    public init(title: String, icon: String? = nil, busy: Bool = false, size: TransToolsControlSize = .regular, action: @escaping () -> Void, @ViewBuilder menu: @escaping () -> MenuContent) {
        self.title = title; self.icon = icon; self.busy = busy; self.size = size; self.action = action; self.menu = menu
    }

    public var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 5) {
                    if busy { ProgressView().controlSize(.small) } else if let icon { Image(systemName: icon) }
                    Text(title).lineLimit(1)
                }
                .font(.system(size: size.fontSize, weight: .semibold))
                .padding(.leading, size.horizontalPadding)
                .padding(.trailing, 6)
                .frame(height: size.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Rectangle().fill(Color.secondary.opacity(0.18)).frame(width: 1, height: size.height - 12)
            Menu { menu() } label: {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 26, height: size.height)
        }
        .foregroundStyle(TransToolsTheme.accent)
        .background(Color.secondary.opacity(hovered ? 0.12 : 0.06),
                    in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                .strokeBorder(Color.secondary.opacity(hovered ? 0.22 : 0.10), lineWidth: 0.8)
                .allowsHitTesting(false)
        )
        .fixedSize()
        .opacity(enabled ? 1 : 0.45)
        .onHover { hovered = $0 }
    }
}

/// The standard page toolbar: a card whose controls wrap and stay vertically centred.
public struct TransToolsToolbar<Content: View>: View {
    public var emphasized = true
    @ViewBuilder public let content: () -> Content

    public init(emphasized: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.emphasized = emphasized; self.content = content
    }

    public var body: some View {
        TransToolsFlowLayout(spacing: TransToolsSpacing.s) { content() }
            .padding(TransToolsSpacing.m)
            .transToolsLuxuryCard(emphasized: emphasized, cornerRadius: 14)
    }
}

/// Segmented choice with the same height, border and accent as the other controls.
public struct TransToolsSegmented<Value: Hashable>: View {
    @Binding public var selection: Value
    public let options: [(value: Value, title: String)]
    public var size: TransToolsControlSize = .regular

    public init(selection: Binding<Value>, options: [(value: Value, title: String)], size: TransToolsControlSize = .regular) {
        self._selection = selection; self.options = options; self.size = size
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let selected = option.value == selection
                Button {
                    withAnimation(TransToolsMotion.snappy) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: size.fontSize, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(height: size.height - 6)
                        .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.85))
                        .background(selected ? AnyShapeStyle(TransToolsTheme.accentGradient) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: size.cornerRadius - 2, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: size.height)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
            .strokeBorder(Color.secondary.opacity(0.10), lineWidth: 0.8))
        .fixedSize()
    }
}

/// Search box matching the control height.
public struct TransToolsSearchField: View {
    public let placeholder: String
    @Binding public var text: String
    public var width: CGFloat = 220
    public var size: TransToolsControlSize = .regular

    public init(placeholder: String, text: Binding<String>, width: CGFloat = 220, size: TransToolsControlSize = .regular) {
        self.placeholder = placeholder; self._text = text; self.width = width; self.size = size
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: size.fontSize))
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Xoá tìm kiếm")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, height: size.height)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.85),
                    in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
            .strokeBorder(Color.secondary.opacity(0.14), lineWidth: 0.8))
    }
}
