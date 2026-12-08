import SwiftUI
import UIKit

/// Trans Tools colours (same mint/teal palette as the Mac app's `TransToolsTheme`).
enum VoiceTheme {
    static let accent = adaptive(light: (34, 118, 104), dark: (106, 212, 188))
    static let accentDeep = adaptive(light: (22, 92, 98), dark: (64, 170, 150))
    static let background = adaptive(light: (244, 247, 245), dark: (16, 21, 24))
    static let card = adaptive(light: (255, 255, 255), dark: (28, 36, 41))
    static let mint = adaptive(light: (222, 237, 229), dark: (34, 54, 48))
    static let ink = adaptive(light: (24, 36, 44), dark: (234, 242, 240))
    static let secondaryInk = adaptive(light: (94, 108, 116), dark: (150, 166, 170))
    static let live = adaptive(light: (222, 74, 72), dark: (255, 112, 104))
    static let warning = adaptive(light: (196, 120, 20), dark: (246, 194, 78))

    static var micGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 46 / 255, green: 140 / 255, blue: 122 / 255),
                                Color(red: 24 / 255, green: 94 / 255, blue: 100 / 255)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var liveGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 240 / 255, green: 96 / 255, blue: 88 / 255),
                                Color(red: 200 / 255, green: 52 / 255, blue: 70 / 255)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1)
        })
    }
}

struct CardBackground: ViewModifier {
    var highlighted = false
    /// Mint card for my own lines in two-way mode.
    var tinted = false
    func body(content: Content) -> some View {
        content
            .background(tinted ? VoiceTheme.mint : VoiceTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(highlighted ? VoiceTheme.accent.opacity(0.55) : Color.primary.opacity(0.06),
                                  lineWidth: highlighted ? 1.5 : 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 10, y: 4)
    }
}

extension View {
    func voiceCard(highlighted: Bool = false, tinted: Bool = false) -> some View {
        modifier(CardBackground(highlighted: highlighted, tinted: tinted))
    }
}
