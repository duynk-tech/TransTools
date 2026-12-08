import SwiftUI

/// One colour per feature, so the sidebar, menu bar and settings read at a glance
/// (System Settings style) instead of everything in the brand green.
public enum FeatureColor: CaseIterable {
    case meeting, translate, reader, notebook, learning, chat, record, videoEdit, reel, photos, utilities, settings, brand
    case orange, indigo, yellow, mint

    /// Top and bottom of the tile gradient (sRGB 0…255).
    private var stops: ((Double, Double, Double), (Double, Double, Double)) {
        switch self {
        case .meeting: return ((255, 112, 88), (232, 66, 62))
        case .translate: return ((84, 160, 255), (37, 99, 235))
        case .reader: return ((178, 128, 255), (122, 76, 228))
        case .notebook: return ((255, 190, 76), (214, 112, 10))
        case .learning: return ((92, 214, 142), (36, 160, 88))
        case .chat: return ((242, 116, 206), (194, 70, 178))
        case .record: return ((255, 96, 96), (210, 38, 56))
        case .videoEdit: return ((255, 112, 164), (222, 48, 118))
        case .reel: return ((255, 150, 72), (236, 72, 96))
        case .photos: return ((70, 208, 216), (16, 146, 168))
        case .utilities: return ((124, 146, 172), (76, 94, 120))
        case .settings: return ((156, 162, 172), (102, 108, 122))
        case .brand: return ((78, 196, 166), (32, 118, 104))
        case .orange: return ((255, 160, 70), (226, 100, 16))
        case .indigo: return ((120, 128, 255), (74, 76, 220))
        case .yellow: return ((255, 206, 84), (200, 128, 0))
        case .mint: return ((92, 216, 188), (22, 150, 126))
        }
    }

    private static func color(_ c: (Double, Double, Double), dim: Double = 1) -> Color {
        Color(.sRGB, red: c.0 / 255 * dim, green: c.1 / 255 * dim, blue: c.2 / 255 * dim)
    }

    /// The tile gradient; a touch deeper in dark mode so white glyphs keep their contrast.
    public func gradient(dark: Bool = false) -> LinearGradient {
        let dim = dark ? 0.9 : 1
        return LinearGradient(colors: [Self.color(stops.0, dim: dim), Self.color(stops.1, dim: dim)], startPoint: .top, endPoint: .bottom)
    }

    /// Mid colour, for badges, rings and text that belong to this feature.
    public var tint: Color {
        let (a, b) = stops
        return Self.color(((a.0 + b.0) / 2, (a.1 + b.1) / 2, (a.2 + b.2) / 2))
    }

    /// Relative luminance of the darkest stop (for the white-glyph contrast check).
    public var darkStopLuminance: Double {
        func linear(_ v: Double) -> Double { let c = v / 255; return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let (_, b) = stops
        return 0.2126 * linear(b.0) + 0.7152 * linear(b.1) + 0.0722 * linear(b.2)
    }
}

/// Feature icon: a white SF Symbol on a rounded colour tile.
public struct FeatureIcon: View {
    public let symbol: String
    public let color: FeatureColor
    public var size: CGFloat = 24
    public init(symbol: String, color: FeatureColor, size: CGFloat = 24) {
        self.symbol = symbol
        self.color = color
        self.size = size
    }
    @Environment(\.colorScheme) private var colorScheme

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: Color.black.opacity(0.18), radius: 0.5, y: 0.5)
            .frame(width: size, height: size)
            .background(color.gradient(dark: colorScheme == .dark),
                        in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.28), lineWidth: 0.5)
            )
            .accessibilityHidden(true)
    }
}

extension FeatureColor {
    /// Colour of each dashboard tab (MeetingModel.selectedDashboardTab).
    public static func forTab(_ tab: Int) -> FeatureColor {
        switch tab {
        case 0: return .meeting
        case 1: return .notebook
        case 2: return .translate
        case 3: return .learning
        case 4: return .settings
        case 5: return .chat
        case 6: return .reader
        case 7: return .utilities
        case 8: return .record
        case 9: return .videoEdit
        case 10: return .photos
        case 11: return .reel
        case 12: return .orange
        default: return .brand
        }
    }
}
