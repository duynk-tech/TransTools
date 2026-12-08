import SwiftUI
import AppKit

/// Shared mint, teal and navy palette; maintain contrast in macOS dark appearance.
/// Motion shared across the app so transitions feel like one product.
public enum TransToolsMotion {
    /// Small state changes: hover, toggles, chips.
    public static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.86)
    /// Panels and screens appearing or moving.
    public static let smooth = Animation.spring(response: 0.4, dampingFraction: 0.85)
    /// Cross-fades such as switching dashboard tabs.
    public static let fade = Animation.easeOut(duration: 0.16)

    public static func respecting(_ reduceMotion: Bool, _ animation: Animation) -> Animation? {
        reduceMotion ? nil : animation
    }
}

/// The three control heights used everywhere. Buttons, dropdowns and chips on one row
/// share a size so they line up.
public enum TransToolsControlSize: CaseIterable {
    /// Inside cards, list rows and the menu bar popover.
    case compact
    /// Toolbars, page headers and dropdowns (default).
    case regular
    /// The main action of a page.
    case large

    public var height: CGFloat {
        switch self {
        case .compact: return 28
        case .regular: return 32
        case .large: return 36
        }
    }
    public var cornerRadius: CGFloat {
        switch self {
        case .compact: return 7.5
        case .regular: return 9
        case .large: return 10
        }
    }
    public var horizontalPadding: CGFloat {
        switch self {
        case .compact: return 10
        case .regular: return 12
        case .large: return 15
        }
    }
    public var fontSize: CGFloat {
        switch self {
        case .compact: return 11.5
        case .regular: return 12
        case .large: return 12.5
        }
    }

    /// Nearest standard size, so legacy call sites with ad-hoc heights (24…40) render
    /// on the same three-step scale.
    public static func snapped(_ height: CGFloat) -> TransToolsControlSize {
        height <= 29 ? .compact : (height <= 34 ? .regular : .large)
    }
}

public enum TransToolsRadius {
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 12
    public static let large: CGFloat = 16
}

public enum TransToolsSpacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
}

public enum TransToolsTheme {
    public static let accent = adaptive(light: (34, 118, 104), dark: (106, 212, 188))
    public static let accentSecondary = adaptive(light: (22, 92, 118), dark: (88, 178, 214))
    public static let navy = adaptive(light: (28, 46, 74), dark: (172, 198, 226))
    public static let background = adaptive(light: (244, 247, 245), dark: (20, 26, 30))
    public static let mint = adaptive(light: (222, 237, 229), dark: (34, 54, 48))
    public static let cardSurface = adaptive(light: (255, 255, 255), dark: (30, 38, 44))
    public static let elevatedSurface = adaptive(light: (249, 252, 250), dark: (36, 46, 53))
    public static let gold = adaptive(light: (214, 152, 34), dark: (246, 194, 78))

    public static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 40 / 255, green: 132 / 255, blue: 116 / 255),
                Color(red: 28 / 255, green: 98 / 255, blue: 112 / 255)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var heroBannerGradient: LinearGradient {
        LinearGradient(
            colors: [
                accent.opacity(0.14),
                navy.opacity(0.08),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1)
        })
    }
}

/// Shared action controls: 36pt default height, with mint secondary and teal primary actions.
public struct TransToolsActionButtonStyle: ButtonStyle {
    public var prominent = false
    public var tint: Color = TransToolsTheme.accent
    /// Any height is snapped to the standard scale (28 / 32 / 36).
    public var height: CGFloat = TransToolsControlSize.regular.height
    public init(prominent: Bool = false, tint: Color = TransToolsTheme.accent, height: CGFloat = TransToolsControlSize.regular.height) {
        self.prominent = prominent
        self.tint = tint
        self.height = height
    }
    @Environment(\.isEnabled) private var enabled
    public func makeBody(configuration: Configuration) -> some View {
        Action(configuration: configuration, prominent: prominent, tint: tint, size: .snapped(height), enabled: enabled)
    }
    private struct Action: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        let tint: Color
        let size: TransToolsControlSize
        let enabled: Bool
        @State private var hovered = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private var height: CGFloat { size.height }
        private var color: Color { configuration.role == .destructive ? .red : tint }
        private var cornerRadius: CGFloat { size.cornerRadius }
        private var horizontalPadding: CGFloat { size.horizontalPadding }
        private var backgroundFill: AnyShapeStyle {
            if prominent {
                if configuration.role == .destructive {
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [Color.red, Color(red: 0.82, green: 0.14, blue: 0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                } else if tint == TransToolsTheme.accent {
                    // The house green, unchanged.
                    return AnyShapeStyle(
                        LinearGradient(
                            colors: [
                                hovered ? Color(red: 46 / 255, green: 138 / 255, blue: 122 / 255) : Color(red: 40 / 255, green: 124 / 255, blue: 109 / 255),
                                Color(red: 28 / 255, green: 96 / 255, blue: 92 / 255)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                } else {
                    // Other tints (red cut, gold…) were silently drawn green before.
                    return AnyShapeStyle(
                        LinearGradient(colors: [tint.opacity(hovered ? 1 : 0.94), tint.opacity(0.78)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                }
            } else {
                return AnyShapeStyle(
                    hovered ? Color.secondary.opacity(0.12) : Color.secondary.opacity(0.06)
                )
            }
        }
        var body: some View {
            configuration.label
                .font(.system(size: size.fontSize, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .lineLimit(1)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .foregroundStyle(prominent ? Color.white : (configuration.role == .destructive ? Color.red : Color.primary))
                .background(
                    backgroundFill,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            // Filled buttons keep the same faint edge on hover: a brighter
                            // ring read as an outline around the button.
                            prominent
                                ? Color.white.opacity(0.14)
                                : Color.secondary.opacity(hovered ? 0.22 : 0.10),
                            lineWidth: 0.8
                        )
                        .allowsHitTesting(false)
                )
                .shadow(
                    color: prominent ? color.opacity(hovered ? 0.28 : 0.16) : .clear,
                    radius: hovered ? 8 : 4,
                    y: hovered ? 3 : 1.5
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
                .opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
                .textSelection(.disabled)
                .transToolsButtonCursor()
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

/// Reusable luxury badge pill for status, counts, or metadata across studio views.
public struct TransToolsStudioBadge: View {
    public let title: String
    public var icon: String? = nil
    public var tint: Color = TransToolsTheme.accent
    public var prominent: Bool = false
    /// Set in toolbars so the chip matches the buttons beside it.
    public var size: TransToolsControlSize? = nil

    public init(title: String, icon: String? = nil, tint: Color = TransToolsTheme.accent, prominent: Bool = false, size: TransToolsControlSize? = nil) {
        self.title = title; self.icon = icon; self.tint = tint; self.prominent = prominent; self.size = size
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
            }
            Text(title)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
        }
        .padding(.horizontal, size == nil ? 9 : 11)
        .padding(.vertical, size == nil ? 4 : 0)
        .frame(height: size?.height)
        .foregroundStyle(prominent ? Color.white : tint)
        .background(
            prominent ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.12)),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(prominent ? Color.white.opacity(0.22) : tint.opacity(0.26), lineWidth: 1)
        )
    }
}

/// Reusable section header with a gradient icon badge, title, subtitle, and optional trailing content.
public struct TransToolsSectionHeader<Trailing: View>: View {
    public let title: String
    public var subtitle: String? = nil
    public let icon: String
    public var tint: Color = TransToolsTheme.accent
    @ViewBuilder public var trailing: () -> Trailing

    public init(
        title: String,
        subtitle: String? = nil,
        icon: String,
        tint: Color = TransToolsTheme.accent,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.tint = tint
        self.trailing = trailing
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.20), tint.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(tint.opacity(0.28), lineWidth: 1)
                    )
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            trailing()
        }
    }
}

/// Compact luxury stat tile for dashboards.
public struct TransToolsMetricTile: View {
    public let label: String
    public let value: String
    public let icon: String
    public var tint: Color = TransToolsTheme.accent

    public init(label: String, value: String, icon: String, tint: Color = TransToolsTheme.accent) {
        self.label = label; self.value = value; self.icon = icon; self.tint = tint
    }

    public var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.18), lineWidth: 1)
        )
    }
}

public extension View {
    func transToolsPanel() -> some View {
        self.background(
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.05),
                                Color.clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            TransToolsTheme.accent.opacity(0.24),
                            Color.primary.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(0.04), radius: 10, y: 3)
    }

    func transToolsLuxuryCard(emphasized: Bool = false, cornerRadius: CGFloat = 16, tint: Color = TransToolsTheme.accent) -> some View {
        self.background(
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                if emphasized {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(0.10),
                                    TransToolsTheme.navy.opacity(0.04),
                                    Color.clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            emphasized ? tint.opacity(0.38) : tint.opacity(0.20),
                            Color.primary.opacity(0.07)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: emphasized ? 1.2 : 1
                )
        )
        .shadow(color: Color.black.opacity(emphasized ? 0.07 : 0.035), radius: emphasized ? 14 : 8, y: emphasized ? 5 : 2)
    }
}

/// Reset an inherited I-beam when moving directly from a text field to a
/// custom SwiftUI button. Continuous hover also handles movement over labels.
private struct TransToolsButtonCursor: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View {
        content.onContinuousHover { phase in
            switch phase {
            case .active: (enabled ? NSCursor.pointingHand : NSCursor.arrow).set()
            case .ended: NSCursor.arrow.set()
            }
        }
    }
}

public extension View {
    func transToolsButtonCursor() -> some View {
        modifier(TransToolsButtonCursor())
    }

    /// Wraps a TextField in a uniform Studio control container matching button heights.
    func transToolsControlBox(height: CGFloat = TransToolsLayout.control, horizontalPadding: CGFloat = 10) -> some View {
        self
            .controlSize(.regular)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: height <= 28 ? 7.5 : 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: height <= 28 ? 7.5 : 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
    }
}

/// Idle clips run for two seconds in each twenty-second cycle. The remaining
/// interval retains the last frame instead of waking SwiftUI eight times a second.
public struct MascotAnimationSchedule: TimelineSchedule {
    public let interval: TimeInterval
    public init(interval: TimeInterval) { self.interval = interval }
    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        AnySequence {
            var next = startDate
            return AnyIterator<Date> {
                let date = next
                if interval > 0 {
                    next = date.addingTimeInterval(interval)
                } else {
                    let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 20)
                    next = date.addingTimeInterval(phase < 2 - 0.000001 ? min(1.0 / 12, 2 - phase) : max(0.001, 20 - phase))
                }
                return date
            }
        }
    }
}

public typealias SettingsActionButtonStyle = TransToolsActionButtonStyle

public struct TransToolsPanelQuickActionButtonStyle: ButtonStyle {
    public var height: CGFloat = TransToolsLayout.compact
    public var prominent: Bool = false
    public var tint: Color = TransToolsTheme.accent
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(height: CGFloat = TransToolsLayout.compact, prominent: Bool = false, tint: Color = TransToolsTheme.accent) {
        self.height = TransToolsControlSize.snapped(height).height
        self.prominent = prominent
        self.tint = tint
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .font(.system(size: height <= 26 ? 11 : 11.5, weight: prominent ? .semibold : .medium))
            .foregroundStyle(
                prominent
                    ? Color.white
                    : (configuration.role == .destructive ? Color.red : Color(red: 0.18, green: 0.22, blue: 0.28))
            )
            .padding(.horizontal, height <= 26 ? 6 : 8)
            .frame(minWidth: 28, minHeight: max(28, height))
            .background(
                RoundedRectangle(cornerRadius: height <= 26 ? 6 : 7.5, style: .continuous)
                    .fill(
                        prominent
                            ? AnyShapeStyle(LinearGradient(colors: [tint, tint.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            : AnyShapeStyle(Color.black.opacity(configuration.isPressed ? 0.08 : (hovered ? 0.06 : 0.038)))
                    )
            )
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .onHover { hovered = $0 }
    }
}

// MARK: - Shared UI guideline tokens (docs/design/ui-guidelines.md, research.md R9)

/// An sRGB colour in 0…255, kept as numbers so contrast can be tested.
public struct TransToolsRGB: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public static let white = TransToolsRGB(255, 255, 255)
    public static let black = TransToolsRGB(0, 0, 0)

    /// This colour drawn at `alpha` over `background`.
    public func over(_ background: TransToolsRGB, alpha: Double) -> TransToolsRGB {
        let a = min(1, max(0, alpha))
        return TransToolsRGB(red * a + background.red * (1 - a),
                             green * a + background.green * (1 - a),
                             blue * a + background.blue * (1 - a))
    }
}

/// A token with one value per appearance.
public struct TransToolsAdaptiveColor: Equatable, Sendable {
    public let light: TransToolsRGB
    public let dark: TransToolsRGB

    public init(light: TransToolsRGB, dark: TransToolsRGB) {
        self.light = light
        self.dark = dark
    }

    public var color: Color {
        let light = light, dark = dark
        return Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.red / 255, green: rgb.green / 255, blue: rgb.blue / 255, alpha: 1)
        })
    }
}

/// WCAG 2.x contrast (FR-018, SC-007).
public enum ContrastChecker {
    public static let minimumTextRatio = 4.5

    public static func relativeLuminance(_ rgb: TransToolsRGB) -> Double {
        func channel(_ value: Double) -> Double {
            let c = value / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(rgb.red) + 0.7152 * channel(rgb.green) + 0.0722 * channel(rgb.blue)
    }

    public static func ratio(_ first: TransToolsRGB, _ second: TransToolsRGB) -> Double {
        let a = relativeLuminance(first), b = relativeLuminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    public static func passes(_ text: TransToolsRGB, on background: TransToolsRGB) -> Bool {
        ratio(text, background) >= minimumTextRatio
    }
}

/// Semantic colours for meeting status and the two speaker streams. Every value reaches 4.5:1
/// as text on the card and window surfaces, and on its own 14% tint (DesignSystemTests).
public enum TransToolsStatusColor: CaseIterable, Sendable {
    case listening, paused, onDevice, online, warning, error, streamPartner, streamMe

    public var tokens: TransToolsAdaptiveColor {
        switch self {
        case .listening: return .init(light: .init(18, 112, 52), dark: .init(110, 214, 140))
        case .paused: return .init(light: .init(88, 96, 104), dark: .init(170, 178, 186))
        case .onDevice: return .init(light: .init(20, 108, 96), dark: .init(106, 212, 188))
        case .online: return .init(light: .init(28, 92, 170), dark: .init(128, 180, 240))
        case .warning: return .init(light: .init(140, 84, 0), dark: .init(246, 194, 78))
        case .error: return .init(light: .init(180, 30, 36), dark: .init(255, 138, 128))
        case .streamPartner: return .init(light: .init(0, 108, 116), dark: .init(96, 206, 214))
        case .streamMe: return .init(light: .init(70, 76, 170), dark: .init(176, 182, 255))
        }
    }

    public var color: Color { tokens.color }

    /// Opacity of the tinted capsule behind a status or stream label.
    public static let tintOpacity = 0.14
}

/// Surfaces the meeting screen and subtitles draw text on.
public enum TransToolsSurface {
    public static let light: [TransToolsRGB] = [.white, .init(244, 247, 245), .init(249, 252, 250)]
    public static let dark: [TransToolsRGB] = [.init(30, 38, 44), .init(20, 26, 30), .init(36, 46, 53)]
    /// The floating subtitle board is always white paper.
    public static let subtitleBoard = TransToolsRGB.white
    /// Subtitle text ink on the board.
    public static let subtitleInk = TransToolsRGB(20, 24, 28)
    /// Lowest ink opacity for secondary subtitle lines (context, original under translation).
    public static let subtitleSecondaryInkOpacity = 0.65
    /// Fill behind the white label of the toolbar's primary action (Bắt đầu). One value for both
    /// appearances: the dark-mode accent is too light for white text.
    public static let primaryActionFill = TransToolsAdaptiveColor(light: .init(34, 118, 104), dark: .init(34, 118, 104))
    /// The same action while it stops something (Dừng).
    public static let stopActionFill = TransToolsAdaptiveColor(light: .init(180, 30, 36), dark: .init(180, 30, 36))

    // MARK: Frosted glass panels (FR-017b, research R15)

    /// Tint laid over the system material of menu bar, tool and mascot panels. The material
    /// depends on the wallpaper, so contrast is guaranteed by this layer alone: text tokens below
    /// reach 4.5:1 over the tint composited on pure white and on pure black.
    public static let glassTint = TransToolsAdaptiveColor(light: .init(250, 251, 250), dark: .init(26, 30, 34))
    /// Lowest opacity of `glassTint`, per appearance.
    public static let glassTintOpacityLight = 0.74
    public static let glassTintOpacityDark = 0.80
    /// With "Increase contrast" on, the tint is nearly opaque.
    public static let glassTintOpacityIncreasedContrast = 0.94
    /// Tint opacity for the current accessibility settings.
    public static func glassTintOpacity(dark: Bool, increasedContrast: Bool, reduceTransparency: Bool) -> Double {
        if reduceTransparency { return 1 }
        if increasedContrast { return glassTintOpacityIncreasedContrast }
        return dark ? glassTintOpacityDark : glassTintOpacityLight
    }
    /// Text drawn on glass panels (macOS 27 legibility: near black / near white).
    public static let glassText = TransToolsAdaptiveColor(light: .init(12, 14, 17), dark: .init(246, 247, 248))
    /// Secondary lines on glass panels (hints, timestamps, originals under translations).
    public static let glassSecondaryText = TransToolsAdaptiveColor(light: .init(48, 53, 59), dark: .init(208, 213, 218))
    /// Tertiary lines on glass panels (placeholders such as "Đang dịch…"); still 4.5:1.
    public static let glassTertiaryText = TransToolsAdaptiveColor(light: .init(66, 72, 78), dark: .init(184, 190, 196))

    /// The darkest (light mode) or lightest (dark mode) colour the tint can show over any desktop.
    public static func glassWorstCase(dark: Bool) -> TransToolsRGB {
        dark ? glassTint.dark.over(.white, alpha: glassTintOpacityDark)
             : glassTint.light.over(.black, alpha: glassTintOpacityLight)
    }
}

/// Type scale built on system text styles, so it follows the user's text size (FR-018).
public enum TransToolsTypography: CaseIterable, Sendable {
    /// Status chips, timestamps.
    case caption
    /// Secondary lines, helper text.
    case footnote
    /// Captions in the meeting list, body copy.
    case body
    /// Card titles, stream names.
    case headline
    /// Screen titles.
    case title

    public var font: Font {
        switch self {
        case .caption: return .caption
        case .footnote: return .footnote
        case .body: return .body
        case .headline: return .headline
        case .title: return .title3.weight(.semibold)
        }
    }

    /// Floating subtitle sizes in points for the five font steps (FR-015).
    public static let subtitleSizes: [CGFloat] = [15, 18, 21, 24, 28]

    public static func subtitleSize(step: Int) -> CGFloat {
        subtitleSizes[min(subtitleSizes.count - 1, max(0, step))]
    }
}
