import SwiftUI

/// A light seasonal animation behind the conversation (snow, falling leaves…).
enum AmbientEffect: String, CaseIterable, Identifiable {
    case auto, snow, leaves, sakura, fireflies, off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: "Theo mùa"
        case .snow: "Tuyết rơi"
        case .leaves: "Lá rơi"
        case .sakura: "Hoa anh đào"
        case .fireflies: "Đom đóm"
        case .off: "Tắt"
        }
    }

    var icon: String {
        switch self {
        case .auto: "calendar"
        case .snow: "snowflake"
        case .leaves: "leaf.fill"
        case .sakura: "camera.macro"
        case .fireflies: "sparkles"
        case .off: "nosign"
        }
    }

    /// "Theo mùa" becomes the season's effect (northern-hemisphere seasons).
    func resolved(on date: Date = .now) -> AmbientEffect {
        guard self == .auto else { return self }
        switch Calendar.current.component(.month, from: date) {
        case 12, 1, 2: return .snow
        case 3, 4, 5: return .sakura
        case 6, 7, 8: return .fireflies
        default: return .leaves
        }
    }
}

/// Draws the effect with one `Canvas` at 24 fps. Every particle's position is a pure function
/// of time and its index, so there is no per-frame state to update. Off with Reduce Motion
/// and in Low Power Mode; it never takes touches.
struct AmbientEffectLayer: View {
    let effect: AmbientEffect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let kind = effect.resolved()
        Group {
            if kind != .off, !reduceMotion, !lowPower {
                TimelineView(.animation(minimumInterval: 1.0 / 24)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                    Canvas { graphics, size in
                        Self.draw(kind, in: graphics, size: size, t: t, dark: colorScheme == .dark)
                    }
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    static func draw(_ kind: AmbientEffect, in graphics: GraphicsContext, size: CGSize, t: Double, dark: Bool) {
        switch kind {
        case .snow: snow(graphics, size, t, dark)
        case .leaves: tumbling(graphics, size, t, count: 14, sizes: 9...16, speeds: 28...52, shape: leaf, palette: leafColors, veins: true)
        case .sakura: tumbling(graphics, size, t, count: 22, sizes: 5...9, speeds: 22...42, shape: petal, palette: petalColors, veins: false)
        case .fireflies: fireflies(graphics, size, t, dark)
        case .auto, .off: break
        }
    }

    // MARK: - Snow

    private static func snow(_ g: GraphicsContext, _ size: CGSize, _ t: Double, _ dark: Bool) {
        let color = dark ? Color.white : Color(red: 0.6, green: 0.72, blue: 0.85)
        for i in 0..<48 {
            let depth = 0.3 + 0.7 * random(i, 1)
            let radius = 1.2 + 3.2 * depth
            let p = fallingPoint(i, size, t, speed: 18 + 46 * depth, sway: 10 + 22 * random(i, 4), margin: 12)
            let opacity = 0.3 + 0.55 * depth
            if radius > 3.4 {
                // Big flakes: six thin arms, turning slowly.
                var flake = g
                flake.translateBy(x: p.x, y: p.y)
                flake.rotate(by: .radians(t * (0.4 + random(i, 6)) + random(i, 7) * 6))
                var arms = Path()
                for k in 0..<3 {
                    let a = Double(k) * .pi / 3
                    let dx = cos(a) * radius * 1.3, dy = sin(a) * radius * 1.3
                    arms.move(to: CGPoint(x: -dx, y: -dy))
                    arms.addLine(to: CGPoint(x: dx, y: dy))
                }
                flake.stroke(arms, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                flake.fill(Path(ellipseIn: CGRect(x: -1.2, y: -1.2, width: 2.4, height: 2.4)), with: .color(color.opacity(opacity)))
            } else {
                g.fill(Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)),
                       with: .color(color.opacity(opacity)))
            }
        }
    }

    // MARK: - Leaves and petals

    private static let leafColors: [Color] = [
        Color(red: 0.93, green: 0.55, blue: 0.18), Color(red: 0.84, green: 0.3, blue: 0.18),
        Color(red: 0.95, green: 0.74, blue: 0.24), Color(red: 0.68, green: 0.4, blue: 0.18),
    ]
    private static let petalColors: [Color] = [
        Color(red: 1, green: 0.76, blue: 0.83), Color(red: 0.98, green: 0.62, blue: 0.74), Color(red: 1, green: 0.86, blue: 0.9),
    ]

    /// Unit leaf, pointing up, about 2 × 2.
    private static let leaf: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: -1))
        p.addQuadCurve(to: CGPoint(x: 0, y: 1), control: CGPoint(x: 0.95, y: -0.1))
        p.addQuadCurve(to: CGPoint(x: 0, y: -1), control: CGPoint(x: -0.95, y: -0.1))
        return p
    }()

    /// Unit cherry-blossom petal with the notch at the top.
    private static let petal: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 1))
        p.addQuadCurve(to: CGPoint(x: 0.22, y: -1), control: CGPoint(x: 1.05, y: 0.15))
        p.addLine(to: CGPoint(x: 0, y: -0.72))
        p.addLine(to: CGPoint(x: -0.22, y: -1))
        p.addQuadCurve(to: CGPoint(x: 0, y: 1), control: CGPoint(x: -1.05, y: 0.15))
        return p
    }()

    private static func tumbling(_ g: GraphicsContext, _ size: CGSize, _ t: Double, count: Int,
                                 sizes: ClosedRange<Double>, speeds: ClosedRange<Double>,
                                 shape: Path, palette: [Color], veins: Bool) {
        for i in 0..<count {
            let depth = random(i, 1)
            let scale = sizes.lowerBound + (sizes.upperBound - sizes.lowerBound) * depth
            let speed = speeds.lowerBound + (speeds.upperBound - speeds.lowerBound) * depth
            let p = fallingPoint(i, size, t, speed: speed, sway: 24 + 40 * random(i, 4), margin: 24)
            let spin = t * (0.6 + 1.2 * random(i, 6)) * (random(i, 8) > 0.5 ? 1 : -1) + random(i, 7) * 6
            // Turning over: the width shrinks and grows like a card flipping in the wind.
            let flip = cos(t * (0.8 + random(i, 9)) + random(i, 10) * 6)
            let color = palette[Int(random(i, 11) * Double(palette.count)) % palette.count]
            var piece = g
            piece.opacity = 0.55 + 0.4 * depth
            piece.translateBy(x: p.x, y: p.y)
            piece.rotate(by: .radians(spin))
            piece.scaleBy(x: max(0.12, abs(flip)) * scale, y: scale)
            piece.fill(shape, with: .color(flip < 0 ? color.opacity(0.8) : color))
            if veins {
                var rib = Path()
                rib.move(to: CGPoint(x: 0, y: -0.85))
                rib.addLine(to: CGPoint(x: 0, y: 1.25))
                piece.stroke(rib, with: .color(.black.opacity(0.18)), lineWidth: 0.12)
            }
        }
    }

    // MARK: - Fireflies

    private static func fireflies(_ g: GraphicsContext, _ size: CGSize, _ t: Double, _ dark: Bool) {
        let glow = dark ? Color(red: 0.85, green: 1, blue: 0.45) : Color(red: 0.6, green: 0.68, blue: 0.02)
        for i in 0..<18 {
            let x = random(i, 2) * size.width + sin(t * (0.2 + 0.3 * random(i, 3)) + random(i, 4) * 6) * 46
            let y = random(i, 5) * size.height + cos(t * (0.15 + 0.25 * random(i, 6)) + random(i, 7) * 6) * 38
            let pulse = pow(max(0, sin(t * (0.9 + random(i, 8)) + random(i, 9) * 6)), 2)
            guard pulse > 0.02 else { continue }
            let r = 7 + 5 * random(i, 10)
            g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                   with: .radialGradient(Gradient(colors: [glow.opacity((dark ? 0.55 : 0.75) * pulse), glow.opacity(0)]),
                                         center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
            g.fill(Path(ellipseIn: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)),
                   with: .color(glow.opacity(0.4 + 0.6 * pulse)))
        }
    }

    // MARK: - Helpers

    /// Falls from above the top edge to below the bottom edge, then starts again; sways sideways.
    private static func fallingPoint(_ i: Int, _ size: CGSize, _ t: Double, speed: Double, sway: Double, margin: Double) -> CGPoint {
        let span = size.height + margin * 2
        let y = (random(i, 2) * span + t * speed).truncatingRemainder(dividingBy: span) - margin
        let x = random(i, 3) * size.width + sin(t * (0.5 + 0.7 * random(i, 5)) + random(i, 12) * 6) * sway
        return CGPoint(x: x, y: y)
    }

    /// Stable pseudo-random number in 0..<1 for particle `i`, property `k` (SplitMix64).
    private static func random(_ i: Int, _ k: Int) -> Double {
        var z = UInt64(bitPattern: Int64(i &* 7919 &+ k &* 104_729)) &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}
