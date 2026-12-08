import AppKit
import SharedCore
import SwiftUI

/// One set of measurements for every Settings page, so rows, groups and controls line up the
/// way they do in System Settings.
enum SettingsMetrics {
    /// Corner radius of a grouped box.
    static let groupRadius: CGFloat = 10
    /// Inner padding of a row, left and right. Dividers are inset by the same amount.
    static let rowInset: CGFloat = 14
    /// Inner padding of a row, top and bottom.
    static let rowVertical: CGFloat = 10
    /// Shortest row, a single line with a switch.
    static let rowMinHeight: CGFloat = 40
    /// Space between two groups on a page.
    static let groupSpacing: CGFloat = 24
    /// Space between a group's header and its box.
    static let headerSpacing: CGFloat = 7
    /// Widest the page column grows; wider windows keep it centred.
    static let contentMaxWidth: CGFloat = 780
    /// Width of the trailing control column (status chips, buttons) so rows line up.
    static let trailingColumn: CGFloat = 118
    /// Icon badge size inside rows.
    static let rowIcon: CGFloat = 24
}

/// Colours of the grouped boxes, adapted to the appearance.
enum SettingsPalette {
    /// The page behind the groups.
    static let page = Color(nsColor: .windowBackgroundColor)
    /// A group's fill: white on the light page, a faint lift on the dark one.
    static let groupFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.055)
            : NSColor.white
    })
    /// A group's hairline edge.
    static let groupStroke = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.09)
            : NSColor.black.withAlphaComponent(0.075)
    })
    /// A tile inside a group (character cards, key caps).
    static let insetFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.045)
            : NSColor.black.withAlphaComponent(0.035)
    })
    /// Separators between rows.
    static let separator = Color(nsColor: .separatorColor)
}

extension View {
    /// The grouped box every Settings group sits in: one fill, one hairline, no shadow.
    func settingsGroupBox(cornerRadius: CGFloat = SettingsMetrics.groupRadius) -> some View {
        background(SettingsPalette.groupFill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(SettingsPalette.groupStroke, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

/// A titled group: header above, rows in one box, an optional note below.
struct SettingsGroup<Content: View, Accessory: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content

    init(_ title: String? = nil, footer: String? = nil,
         @ViewBuilder accessory: @escaping () -> Accessory,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.footer = footer; self.accessory = accessory; self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.headerSpacing) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    accessory()
                }
                .padding(.horizontal, 2)
            }
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsGroupBox()
            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SettingsGroup where Accessory == EmptyView {
    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title, footer: footer, accessory: { EmptyView() }, content: content)
    }
}

/// Hairline between two rows of a group, inset like System Settings.
struct SettingsDivider: View {
    var leading: CGFloat = SettingsMetrics.rowInset
    var body: some View {
        Rectangle()
            .fill(SettingsPalette.separator)
            .frame(height: 1 / max(1, NSScreen.main?.backingScaleFactor ?? 2))
            .padding(.leading, leading)
            .padding(.trailing, SettingsMetrics.rowInset)
    }
}

/// The leading inset of a divider that follows a row with an icon badge.
extension SettingsDivider {
    static var afterIcon: SettingsDivider { SettingsDivider(leading: SettingsMetrics.rowInset + SettingsMetrics.rowIcon + 12) }
}

/// A rounded-square symbol tile, the style of System Settings' sidebar and rows.
struct SettingsIconBadge: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(color.gradient)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.54, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
            )
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A row: optional icon badge, title with an optional note under it, and a trailing control
/// centred on the text block.
struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var iconColor: Color = .gray
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconColor: Color = .gray,
         @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title; self.subtitle = subtitle; self.icon = icon; self.iconColor = iconColor; self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon { SettingsIconBadge(symbol: icon, color: iconColor, size: SettingsMetrics.rowIcon) }
            SettingsRowText(title: title, subtitle: subtitle)
            Spacer(minLength: 16)
            trailing()
                .fixedSize()
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .frame(maxWidth: .infinity, minHeight: SettingsMetrics.rowMinHeight, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

extension SettingsRow where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconColor: Color = .gray) {
        self.init(title, subtitle: subtitle, icon: icon, iconColor: iconColor) { EmptyView() }
    }
}

/// Title and note of a row.
struct SettingsRowText: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row with a switch.
struct SettingsToggleRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    var iconColor: Color = .gray
    @Binding var isOn: Bool

    init(_ title: String, subtitle: String? = nil, icon: String? = nil, iconColor: Color = .gray, isOn: Binding<Bool>) {
        self.title = title; self.subtitle = subtitle; self.icon = icon; self.iconColor = iconColor; self._isOn = isOn
    }

    var body: some View {
        SettingsRow(title, subtitle: subtitle, icon: icon, iconColor: iconColor) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

/// A selectable row in a one-of-many list (translation engines): the whole row is the button,
/// with a hover wash and a checkmark on the chosen one.
struct SettingsChoiceRow: View {
    let title: String
    var subtitle: String?
    let icon: String
    let iconColor: Color
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SettingsIconBadge(symbol: icon, color: iconColor, size: SettingsMetrics.rowIcon)
                SettingsRowText(title: title, subtitle: subtitle)
                Spacer(minLength: 12)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(isSelected ? AnyShapeStyle(TransToolsTheme.accent) : AnyShapeStyle(Color.secondary.opacity(0.45)))
                    .frame(width: 20)
            }
            .padding(.horizontal, SettingsMetrics.rowInset)
            .padding(.vertical, SettingsMetrics.rowVertical)
            .frame(maxWidth: .infinity, minHeight: SettingsMetrics.rowMinHeight + 4, alignment: .leading)
            .background(hovered ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textSelection(.disabled)
        .transToolsButtonCursor()
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A keyboard shortcut drawn as key caps: "Option + D / T" → ⌥ D / T.
struct SettingsKeyCaps: View {
    let shortcut: String
    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                if part == "/" {
                    Text("/").font(.system(size: 11)).foregroundStyle(.tertiary)
                } else {
                    Text(part)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .frame(minWidth: 20, minHeight: 20)
                        .padding(.horizontal, part.count > 1 ? 5 : 0)
                        .background(SettingsPalette.insetFill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(SettingsPalette.groupStroke, lineWidth: 1))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut)
    }

    private var parts: [String] {
        shortcut.split(separator: " ").map(String.init).filter { $0 != "+" }.map { token in
            switch token.lowercased() {
            case "option": return "⌥"
            case "command", "cmd": return "⌘"
            case "control", "ctrl": return "⌃"
            case "shift": return "⇧"
            default: return token
            }
        }
    }
}

/// A status chip for granted / ready states.
struct SettingsStatusLabel: View {
    let title: String
    var symbol = "checkmark.circle.fill"
    var color: Color = .green
    var body: some View {
        Label {
            Text(title).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .font(.system(size: 12, weight: .medium))
        .labelStyle(.titleAndIcon)
    }
}

/// A small button in the sidebar footer: icon and text in the secondary colour, a soft wash on hover.
struct SettingsSidebarFooterButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovered ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(hovered ? Color.primary.opacity(0.06) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .transToolsButtonCursor()
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

/// One character choice: a single tile with the live preview, name and tagline. The chosen
/// one carries the accent edge and a check; others lift on hover.
struct SettingsMascotCard<Preview: View>: View {
    let title: String
    let tagline: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var preview: () -> Preview
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                preview()
                    .frame(height: 84)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(tagline)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .padding(.horizontal, 6)
            }
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? TransToolsTheme.accent : Color.clear, lineWidth: 2)
            )
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, TransToolsTheme.accent)
                        .padding(7)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .textSelection(.disabled)
        .transToolsButtonCursor()
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered)
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .accessibilityLabel("\(title), \(tagline)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var fill: Color {
        if isSelected { return TransToolsTheme.accent.opacity(0.10) }
        return hovered ? Color.primary.opacity(0.07) : SettingsPalette.insetFill
    }
}
