import SwiftUI

/// The characters the floating mascot can be. Chip Chip uses the bundled illustrations; the
/// others are drawn in code (`CritterMascotView`), so they scale crisply and need no image assets.
/// The raw value is stored in the existing "MascotStyle" setting.
enum MascotSpecies: String, CaseIterable, Identifiable {
    case chipChip = "sprite"
    case glassJelly = "jelly"
    case rioParrot = "parrot"
    case pumpkin = "pumpkin"
    case ghost = "ghost"
    case rainbowCloud = "cloud"
    case hamster = "hamster"
    case owl = "owl"
    case cat = "cat"
    case fox = "fox"
    case santa = "santa"
    case christmasTree = "tree"
    case snowman = "snowman"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chipChip: "Chip Chip"
        case .glassJelly: "Sứa Kính"
        case .rioParrot: "Vẹt Rio"
        case .pumpkin: "Bí Ngô"
        case .ghost: "Ma Xinh"
        case .rainbowCloud: "Mây Cầu Vồng"
        case .hamster: "Hamster Mochi"
        case .owl: "Cú Mèo"
        case .cat: "Mèo Tam Thể"
        case .fox: "Cáo Cam"
        case .santa: "Ông Già Noel"
        case .christmasTree: "Cây Thông Noel"
        case .snowman: "Người Tuyết"
        }
    }

    /// The name used when the user has not renamed the mascot: the character's own name, as on
    /// its card ("Người Tuyết", "Ông Già Noel"), so the two never disagree.
    var defaultName: String { title }

    var tagline: String {
        switch self {
        case .chipChip: "Nhân vật gốc của Trans Tools"
        case .glassJelly: "Thân kính trong suốt, phát sáng khi nghe"
        case .rioParrot: "Vẹt đuôi dài, nói được hai thứ tiếng"
        case .pumpkin: "Bí ngô Halloween, mặt khắc sáng ánh nến"
        case .ghost: "Hồn ma nhỏ trong veo, bay lơ lửng"
        case .rainbowCloud: "Mây bông ngồi trên cầu vồng, sáng rực khi dịch"
        case .hamster: "Má phúng phính, ôm cuốn từ điển nhỏ"
        case .owl: "Đeo kính tròn, chớp mắt khi lắng nghe"
        case .cat: "Mèo tam thể đeo chuông, vẫy tay khi dịch"
        case .fox: "Cáo đuôi bông quàng khăn mint"
        case .santa: "Râu trắng bông, lắc chuông khi dịch"
        case .christmasTree: "Đèn nháy lấp lánh, ngôi sao sáng khi nghe"
        case .snowman: "Mũi cà rốt, đội mũ chóp, vẫy tay cành cây"
        }
    }

    var isDrawn: Bool { self != .chipChip }

    /// The drawn species for a "MascotStyle" value, or nil for Chip Chip and Pixel Art.
    static func drawn(_ style: String?) -> MascotSpecies? {
        guard let style, let species = MascotSpecies(rawValue: style), species.isDrawn else { return nil }
        return species
    }

    static var current: MascotSpecies {
        MascotSpecies(rawValue: UserDefaults.standard.string(forKey: "MascotStyle") ?? "") ?? .chipChip
    }
}

struct CritterPose: Equatable {
    var working = false
    var sleeping = false
    var walking = false
    var towardRight = true
    var activity: MascotIdleActivity = .auto
}

/// A drawn mascot in a square of `size` points. The ground line is at the bottom edge.
struct CritterMascotView: View {
    let species: MascotSpecies
    let size: CGFloat
    var pose = CritterPose()
    /// Animation clock from the caller, which decides the frame rate (the floating mascot
    /// animates in short bursts to save energy). Nil runs a 30 fps clock, for Settings.
    var time: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let time {
                canvas(reduceMotion ? 0 : time)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
                    canvas(reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(species.title)
    }

    private func canvas(_ t: Double) -> some View {
        Canvas { context, canvasSize in
            var ctx = context
            let scale = min(canvasSize.width, canvasSize.height) / 100
            ctx.translateBy(x: (canvasSize.width - 100 * scale) / 2, y: canvasSize.height - 100 * scale)
            ctx.scaleBy(x: scale, y: scale)
            let frame = CritterFrame(t: t, pose: pose, scale: scale)
            switch species {
            case .glassJelly: GlassJellyArt.draw(&ctx, frame)
            case .rioParrot: RioParrotArt.draw(&ctx, frame)
            case .pumpkin: PumpkinArt.draw(&ctx, frame)
            case .ghost: GhostArt.draw(&ctx, frame)
            case .rainbowCloud: RainbowCloudArt.draw(&ctx, frame)
            case .hamster: HamsterArt.draw(&ctx, frame)
            case .owl: OwlArt.draw(&ctx, frame)
            case .cat: CalicoCatArt.draw(&ctx, frame)
            case .fox: FoxArt.draw(&ctx, frame)
            case .santa: SantaArt.draw(&ctx, frame)
            case .christmasTree: ChristmasTreeArt.draw(&ctx, frame)
            case .snowman: SnowmanArt.draw(&ctx, frame)
            case .chipChip: break
            }
        }
    }
}

/// One animation frame in a 100 × 100 unit box, y down, ground at y = 100.
struct CritterFrame {
    let t: Double
    let pose: CritterPose
    /// Points per unit; blur radii are given in points, so they are multiplied by this.
    let scale: CGFloat

    var dir: CGFloat { pose.towardRight ? 1 : -1 }
    func blur(_ units: CGFloat) -> GraphicsContext.Filter { .blur(radius: max(0.3, units * scale)) }

    /// 1 while the eyes are open, dipping to 0 for a short blink every few seconds.
    func eyeOpenness(period: Double = 4.4, offset: Double = 0) -> Double {
        if pose.sleeping { return 0 }
        let phase = (t + offset).truncatingRemainder(dividingBy: period)
        let closing = period - 0.16
        guard phase > closing else { return 1 }
        return abs(cos((phase - closing) / 0.16 * .pi))
    }
}

// MARK: - Shared painting

enum CritterPaint {
    static let ink = Color(red: 0.05, green: 0.07, blue: 0.17)

    /// Fills a shape so it reads as a lit, rounded solid: a key light from the upper left,
    /// a bounce rim on the lower right and a soft gloss spot.
    static func volume(_ ctx: GraphicsContext, _ path: Path, light: Color, base: Color, shade: Color,
                       frame: CritterFrame, bounce: Color = .white.opacity(0.32), gloss: Double = 0.38) {
        let r = path.boundingRect
        ctx.fill(path, with: .radialGradient(
            Gradient(stops: [.init(color: light, location: 0), .init(color: base, location: 0.5), .init(color: shade, location: 1)]),
            center: CGPoint(x: r.minX + r.width * 0.36, y: r.minY + r.height * 0.27),
            startRadius: 0, endRadius: max(r.width, r.height) * 0.92))
        ctx.drawLayer { layer in
            layer.clip(to: path)
            layer.addFilter(frame.blur(1.3))
            layer.stroke(path, with: .linearGradient(Gradient(colors: [.clear, .clear, bounce]),
                                                     startPoint: CGPoint(x: r.minX, y: r.minY),
                                                     endPoint: CGPoint(x: r.maxX, y: r.maxY)), lineWidth: 3.2)
        }
        if gloss > 0 {
            ctx.drawLayer { layer in
                layer.clip(to: path)
                layer.addFilter(frame.blur(max(0.6, r.width * 0.05)))
                layer.fill(Path(ellipseIn: CGRect(x: r.minX + r.width * 0.18, y: r.minY + r.height * 0.09,
                                                  width: r.width * 0.36, height: r.height * 0.2)),
                           with: .color(.white.opacity(gloss)))
            }
        }
    }

    /// A glossy cartoon eye. Openness below 0.25 draws a closed, smiling lid.
    static func eye(_ ctx: GraphicsContext, at c: CGPoint, rx: CGFloat, ry: CGFloat, openness: Double,
                    frame: CritterFrame, ring: Color? = nil, look: CGFloat = 0) {
        if openness < 0.25 {
            var lid = Path()
            lid.move(to: CGPoint(x: c.x - rx, y: c.y))
            lid.addQuadCurve(to: CGPoint(x: c.x + rx, y: c.y), control: CGPoint(x: c.x, y: c.y + ry * 0.75))
            ctx.stroke(lid, with: .color(ink), style: StrokeStyle(lineWidth: max(1, rx * 0.32), lineCap: .round))
            return
        }
        let h = ry * 2 * CGFloat(openness)
        if let ring {
            let pad = rx * 0.34
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - rx - pad, y: c.y - h / 2 - pad, width: (rx + pad) * 2, height: h + pad * 2)),
                     with: .radialGradient(Gradient(colors: [ring, ring.opacity(0.75)]), center: c, startRadius: 0, endRadius: rx + pad))
        }
        let ball = CGRect(x: c.x - rx + look, y: c.y - h / 2, width: rx * 2, height: h)
        ctx.fill(Path(ellipseIn: ball), with: .linearGradient(
            Gradient(colors: [Color(red: 0.03, green: 0.04, blue: 0.12), Color(red: 0.16, green: 0.24, blue: 0.48)]),
            startPoint: CGPoint(x: c.x, y: ball.minY), endPoint: CGPoint(x: c.x, y: ball.maxY)))
        guard openness > 0.6 else { return }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - rx * 0.62 + look, y: c.y - ry * 0.68, width: rx * 0.78, height: ry * 0.62)),
                 with: .color(.white.opacity(0.96)))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x + rx * 0.18 + look, y: c.y + ry * 0.22, width: rx * 0.38, height: rx * 0.38)),
                 with: .color(.white.opacity(0.8)))
    }

    static func blush(_ ctx: GraphicsContext, at c: CGPoint, rx: CGFloat, ry: CGFloat, frame: CritterFrame, opacity: Double = 0.5) {
        ctx.drawLayer { layer in
            layer.addFilter(frame.blur(1.1))
            layer.fill(Path(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2)),
                       with: .color(Color(red: 1, green: 0.45, blue: 0.6).opacity(opacity)))
        }
    }

    static func smile(_ ctx: GraphicsContext, at c: CGPoint, width: CGFloat, color: Color = ink) {
        var mouth = Path()
        mouth.move(to: CGPoint(x: c.x - width / 2, y: c.y))
        mouth.addQuadCurve(to: CGPoint(x: c.x + width / 2, y: c.y), control: CGPoint(x: c.x, y: c.y + width * 0.6))
        ctx.stroke(mouth, with: .color(color), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
    }

    /// Small held props for the idle activities, drawn in front of the body at `p`.
    static func prop(_ ctx: GraphicsContext, for activity: MascotIdleActivity, at p: CGPoint, frame: CritterFrame) {
        switch activity {
        case .sippingTea: teaCup(ctx, at: p, frame: frame)
        case .writing: notebook(ctx, at: p, frame: frame)
        case .pickingFlowers: flower(ctx, at: p, frame: frame)
        default: break
        }
    }

    static func teaCup(_ ctx: GraphicsContext, at p: CGPoint, frame: CritterFrame) {
        let saucer = Path(ellipseIn: CGRect(x: p.x - 9, y: p.y + 6, width: 18, height: 4))
        volume(ctx, saucer, light: .white, base: Color(white: 0.9), shade: Color(white: 0.65), frame: frame, gloss: 0)
        var handle = Path()
        handle.addEllipse(in: CGRect(x: p.x + 3.5, y: p.y - 1, width: 6, height: 6))
        ctx.stroke(handle, with: .color(Color(red: 0.96, green: 0.55, blue: 0.45)), lineWidth: 1.6)
        var cup = Path()
        cup.move(to: CGPoint(x: p.x - 6.5, y: p.y - 3))
        cup.addLine(to: CGPoint(x: p.x + 6.5, y: p.y - 3))
        cup.addQuadCurve(to: CGPoint(x: p.x, y: p.y + 7.5), control: CGPoint(x: p.x + 6, y: p.y + 7.5))
        cup.addQuadCurve(to: CGPoint(x: p.x - 6.5, y: p.y - 3), control: CGPoint(x: p.x - 6, y: p.y + 7.5))
        volume(ctx, cup, light: Color(red: 1, green: 0.85, blue: 0.78), base: Color(red: 0.98, green: 0.58, blue: 0.48),
               shade: Color(red: 0.75, green: 0.3, blue: 0.3), frame: frame)
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6.5, y: p.y - 4.4, width: 13, height: 2.8)),
                 with: .color(Color(red: 0.45, green: 0.25, blue: 0.14)))
    }

    static func notebook(_ ctx: GraphicsContext, at p: CGPoint, frame: CritterFrame) {
        let cover = Path(roundedRect: CGRect(x: p.x - 10, y: p.y - 7, width: 20, height: 14), cornerRadius: 2)
        volume(ctx, cover, light: Color(red: 0.6, green: 0.95, blue: 0.9), base: Color(red: 0.2, green: 0.75, blue: 0.72),
               shade: Color(red: 0.1, green: 0.45, blue: 0.5), frame: frame, gloss: 0.2)
        ctx.fill(Path(roundedRect: CGRect(x: p.x - 8.5, y: p.y - 5.8, width: 17, height: 11.6), cornerRadius: 1.2), with: .color(.white))
        let written = 0.35 + 0.65 * abs(sin(frame.t * 0.9))
        for row in 0..<3 {
            let y = p.y - 3 + CGFloat(row) * 3
            let length = row == 2 ? 12 * written : 13
            ctx.stroke(Path { $0.move(to: CGPoint(x: p.x - 6.5, y: y)); $0.addLine(to: CGPoint(x: p.x - 6.5 + length, y: y)) },
                       with: .color(Color(red: 0.25, green: 0.45, blue: 0.85).opacity(0.75)), lineWidth: 0.8)
        }
    }

    static func flower(_ ctx: GraphicsContext, at p: CGPoint, frame: CritterFrame) {
        let sway = CGFloat(sin(frame.t * 1.4)) * 1.5
        let head = CGPoint(x: p.x + sway, y: p.y - 11)
        ctx.stroke(Path { $0.move(to: p); $0.addQuadCurve(to: head, control: CGPoint(x: p.x - 2, y: p.y - 6)) },
                   with: .color(Color(red: 0.3, green: 0.7, blue: 0.35)), lineWidth: 1.3)
        for i in 0..<6 {
            let a = Double(i) / 6 * 2 * .pi
            let c = CGPoint(x: head.x + CGFloat(cos(a)) * 3.2, y: head.y + CGFloat(sin(a)) * 3.2)
            volume(ctx, Path(ellipseIn: CGRect(x: c.x - 2.4, y: c.y - 2.4, width: 4.8, height: 4.8)),
                   light: .white, base: Color(red: 1, green: 0.72, blue: 0.85), shade: Color(red: 0.9, green: 0.4, blue: 0.62),
                   frame: frame, gloss: 0)
        }
        volume(ctx, Path(ellipseIn: CGRect(x: head.x - 2.2, y: head.y - 2.2, width: 4.4, height: 4.4)),
               light: Color(red: 1, green: 0.95, blue: 0.6), base: Color(red: 1, green: 0.78, blue: 0.2),
               shade: Color(red: 0.85, green: 0.5, blue: 0.1), frame: frame, gloss: 0.5)
    }

    /// Curved sound arcs beside a speaking mouth.
    static func soundArcs(_ ctx: GraphicsContext, from p: CGPoint, frame: CritterFrame, color: Color) {
        for i in 0..<2 {
            let phase = (frame.t * 1.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let radius = CGFloat(3 + phase * 7)
            var arc = Path()
            arc.addArc(center: p, radius: radius, startAngle: .degrees(-40), endAngle: .degrees(40), clockwise: false)
            ctx.stroke(arc, with: .color(color.opacity(0.85 * sin(phase * .pi))), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }
}

// MARK: - Sứa Kính (glass jellyfish)

enum GlassJellyArt {
    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let period = pose.sleeping ? 4.8 : (pose.working ? 1.7 : (pose.walking ? 1.5 : 2.6))
        let phase = (t / period).truncatingRemainder(dividingBy: 1)
        // Quick squeeze, slow release, like a real bell pulse.
        let squeeze = phase < 0.28 ? sin(phase / 0.28 * .pi / 2) : 0.5 + 0.5 * cos((phase - 0.28) / 0.72 * .pi)
        let c = CGFloat(squeeze)
        let cx: CGFloat = 50
        let lift = CGFloat(-2.4 * sin(2 * .pi * (phase - 0.2)) + 1.4 * sin(t * 0.7))
        let cy: CGFloat = (pose.sleeping ? 44 : 36) + lift
        let w: CGFloat = 60 * (1 - 0.07 * c)
        let h: CGFloat = 43 * (1 + 0.06 * c)
        let by = cy + h * 0.4
        let ty = by - h
        let rimRy = h * 0.11

        if pose.walking {
            ctx.translateBy(x: cx, y: by)
            ctx.rotate(by: .degrees(Double(f.dir) * 7))
            ctx.translateBy(x: -cx, y: -by)
        } else {
            ctx.translateBy(x: cx, y: by)
            ctx.rotate(by: .degrees(2 * sin(t * 0.5)))
            ctx.translateBy(x: -cx, y: -by)
        }

        // Aura, stronger and pulsing while listening.
        let auraStrength = pose.working ? 0.32 + 0.12 * sin(t * 4) : (pose.sleeping ? 0.08 : 0.16)
        ctx.fill(Path(ellipseIn: CGRect(x: cx - w * 0.85, y: cy - h * 0.8, width: w * 1.7, height: h * 1.75)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.4, green: 0.9, blue: 1).opacity(auraStrength), .clear]),
                                       center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: w * 0.85))

        drawTentacles(&ctx, f, cx: cx, by: by, w: w, rimRy: rimRy, c: c, front: false)
        drawOralArms(ctx, f, cx: cx, by: by, c: c)

        let bell = bellPath(cx: cx, by: by, ty: ty, w: w, rimRy: rimRy, t: t)
        ctx.fill(bell, with: .radialGradient(
            Gradient(stops: [
                .init(color: Color(red: 0.88, green: 0.99, blue: 1).opacity(0.93), location: 0),
                .init(color: Color(red: 0.56, green: 0.87, blue: 0.99).opacity(0.8), location: 0.38),
                .init(color: Color(red: 0.32, green: 0.62, blue: 0.98).opacity(0.74), location: 0.78),
                .init(color: Color(red: 0.42, green: 0.4, blue: 0.93).opacity(0.84), location: 1),
            ]),
            center: CGPoint(x: cx - w * 0.17, y: ty + h * 0.28), startRadius: 0, endRadius: w * 0.78))

        // Hollow underside seen through the glass.
        ctx.drawLayer { layer in
            layer.clip(to: bell)
            layer.fill(Path(ellipseIn: CGRect(x: cx - w * 0.4, y: by - h * 0.26, width: w * 0.8, height: h * 0.36)),
                       with: .radialGradient(Gradient(colors: [Color(red: 0.15, green: 0.25, blue: 0.7).opacity(0.28), .clear]),
                                             center: CGPoint(x: cx, y: by + 1), startRadius: 0, endRadius: w * 0.42))
        }

        drawGlowCore(ctx, f, cx: cx, y: ty + h * 0.34, w: w)

        // Fresnel: the glass darkens toward its edges, which gives the dome its thickness.
        ctx.drawLayer { layer in
            layer.clip(to: bell)
            layer.addFilter(f.blur(1.8))
            layer.stroke(bell, with: .color(Color(red: 0.3, green: 0.32, blue: 0.9).opacity(0.38)), lineWidth: 6)
        }

        if pose.working {
            // A band of light sweeps down the bell while it listens.
            let sweep = CGFloat((t * 0.9).truncatingRemainder(dividingBy: 1))
            let y = ty + (by - ty + rimRy) * sweep
            ctx.drawLayer { layer in
                layer.clip(to: bell)
                layer.blendMode = .plusLighter
                layer.addFilter(f.blur(2.6))
                layer.fill(Path(ellipseIn: CGRect(x: cx - w * 0.55, y: y - 3, width: w * 1.1, height: 6)),
                           with: .color(Color(red: 0.55, green: 1, blue: 0.95).opacity(0.75)))
            }
        }

        drawFace(ctx, f, cx: cx, by: by, h: h)

        // Rim light along the top and a lit rim along the bottom edge.
        ctx.stroke(bell, with: .linearGradient(Gradient(colors: [.white.opacity(0.9), .white.opacity(0.15), .white.opacity(0.55)]),
                                               startPoint: CGPoint(x: cx, y: ty), endPoint: CGPoint(x: cx, y: by + rimRy)),
                   lineWidth: 0.9)
        // Specular streak and a sharp glint.
        var streak = Path()
        streak.move(to: CGPoint(x: cx - w * 0.38, y: by - h * 0.36))
        streak.addQuadCurve(to: CGPoint(x: cx - w * 0.04, y: ty + h * 0.09), control: CGPoint(x: cx - w * 0.36, y: ty + h * 0.1))
        ctx.drawLayer { layer in
            layer.addFilter(f.blur(0.9))
            layer.stroke(streak, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: cx + w * 0.17, y: ty + h * 0.15, width: 4.6, height: 2.6)), with: .color(.white.opacity(0.92)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx + w * 0.27, y: ty + h * 0.24, width: 1.8, height: 1.8)), with: .color(.white.opacity(0.8)))

        drawTentacles(&ctx, f, cx: cx, by: by, w: w, rimRy: rimRy, c: c, front: true)
        if !pose.sleeping { drawBubbles(ctx, f, cx: cx, ty: ty) }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: cx + w * 0.42, y: by + 8), frame: f)
        }
    }

    private static func bellPath(cx: CGFloat, by: CGFloat, ty: CGFloat, w: CGFloat, rimRy: CGFloat, t: Double) -> Path {
        var bell = Path()
        let l = cx - w / 2, r = cx + w / 2, h = by - ty
        bell.move(to: CGPoint(x: l, y: by))
        bell.addCurve(to: CGPoint(x: cx, y: ty), control1: CGPoint(x: l - w * 0.02, y: by - h * 0.78), control2: CGPoint(x: cx - w * 0.37, y: ty))
        bell.addCurve(to: CGPoint(x: r, y: by), control1: CGPoint(x: cx + w * 0.37, y: ty), control2: CGPoint(x: r + w * 0.02, y: by - h * 0.78))
        // The front half of the rim, seen from slightly above, scalloped into soft lobes.
        let steps = 42
        for k in 1...steps {
            let theta = Double(k) / Double(steps) * .pi
            let lobe = abs(sin(theta * 8)) * (1.5 + 0.6 * sin(t * 3 + theta * 3))
            bell.addLine(to: CGPoint(x: cx + w / 2 * CGFloat(cos(theta)), y: by + rimRy * CGFloat(sin(theta)) + CGFloat(lobe)))
        }
        bell.closeSubpath()
        return bell
    }

    private static func drawTentacles(_ ctx: inout GraphicsContext, _ f: CritterFrame, cx: CGFloat, by: CGFloat,
                                      w: CGFloat, rimRy: CGFloat, c: CGFloat, front: Bool) {
        let count = front ? 4 : 5
        for k in 0..<count {
            let u = (Double(k) + (front ? 0.5 : 0)) / Double(front ? count : count - 1)
            let theta = .pi * (1 - u)
            let rootX = cx + w * 0.44 * CGFloat(cos(theta))
            let rootY = by + (front ? rimRy * CGFloat(sin(theta)) : -rimRy * 0.4)
            let length = (f.pose.sleeping ? 26.0 : 36.0) + 6 * sin(Double(k) * 1.7) - Double(c) * 3
            var path = Path()
            path.move(to: CGPoint(x: rootX, y: rootY))
            for j in 1...16 {
                let s = Double(j) / 16
                let sway = sin(f.t * 2.1 - s * 5.2 + Double(k) * 1.3) * 3.6 * s
                let trail = f.pose.walking ? -Double(f.dir) * 7 * pow(s, 1.4) : 0
                path.addLine(to: CGPoint(x: rootX + CGFloat(sway + trail), y: rootY + CGFloat(s * length)))
            }
            let top = front ? Color(red: 0.45, green: 0.78, blue: 1).opacity(0.9) : Color(red: 0.45, green: 0.58, blue: 1).opacity(0.6)
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [top, Color(red: 0.75, green: 0.6, blue: 1).opacity(0)]),
                                                   startPoint: CGPoint(x: rootX, y: rootY),
                                                   endPoint: CGPoint(x: rootX, y: rootY + CGFloat(length))),
                       style: StrokeStyle(lineWidth: front ? 1.4 : 1, lineCap: .round, lineJoin: .round))
        }
    }

    /// Frilly ribbons hanging from the middle, behind the bell's glass.
    private static func drawOralArms(_ ctx: GraphicsContext, _ f: CritterFrame, cx: CGFloat, by: CGFloat, c: CGFloat) {
        for i in 0..<3 {
            let baseX = cx + CGFloat(i - 1) * 5
            let length = (f.pose.sleeping ? 18.0 : 27.0) - Double(c) * 2
            var left: [CGPoint] = [], right: [CGPoint] = []
            for j in 0...14 {
                let s = Double(j) / 14
                let wobble = sin(f.t * 1.8 - s * 6 + Double(i) * 2.1) * 2.4 * s
                let trail = f.pose.walking ? -Double(f.dir) * 5 * s * s : 0
                let width = (2.6 * (1 - s) + 0.5) * (1 + 0.35 * sin(s * 18 + f.t * 2))
                let x = Double(baseX) + wobble + trail
                let y = Double(by) - 2 + s * length
                left.append(CGPoint(x: x - width, y: y))
                right.append(CGPoint(x: x + width, y: y))
            }
            var ribbon = Path()
            ribbon.addLines(left + right.reversed())
            ribbon.closeSubpath()
            ctx.fill(ribbon, with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 0.66, blue: 0.88).opacity(0.85), Color(red: 0.72, green: 0.6, blue: 1).opacity(0.08)]),
                startPoint: CGPoint(x: baseX, y: by), endPoint: CGPoint(x: baseX, y: by + CGFloat(length))))
        }
    }

    /// Four glowing petals inside the dome, brighter while listening.
    private static func drawGlowCore(_ ctx: GraphicsContext, _ f: CritterFrame, cx: CGFloat, y: CGFloat, w: CGFloat) {
        let brightness = f.pose.working ? 0.85 + 0.15 * sin(f.t * 5) : (f.pose.sleeping ? 0.35 : 0.6)
        let tint = f.pose.working ? Color(red: 0.45, green: 1, blue: 0.92) : Color(red: 1, green: 0.62, blue: 0.9)
        ctx.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.addFilter(f.blur(1.6))
            for i in 0..<4 {
                let a = Double(i) / 4 * 2 * .pi + .pi / 4 + f.t * 0.25
                let p = CGPoint(x: cx + CGFloat(cos(a)) * w * 0.13, y: y + CGFloat(sin(a)) * 3)
                layer.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 2.6, width: 8, height: 5.2)),
                           with: .color(tint.opacity(brightness * (0.75 + 0.25 * sin(a)))))
            }
        }
    }

    private static func drawFace(_ ctx: GraphicsContext, _ f: CritterFrame, cx: CGFloat, by: CGFloat, h: CGFloat) {
        let look = f.pose.walking ? f.dir * 1.8 : CGFloat(sin(f.t * 0.35)) * 0.6
        let ey = by - h * 0.3
        let open = f.eyeOpenness()
        for side: CGFloat in [-1, 1] {
            CritterPaint.eye(ctx, at: CGPoint(x: cx + side * 9.5 + look, y: ey), rx: 2.6, ry: 3.2, openness: open, frame: f)
            CritterPaint.blush(ctx, at: CGPoint(x: cx + side * 16 + look, y: ey + 4), rx: 3.6, ry: 1.8, frame: f, opacity: 0.55)
        }
        let mouth = CGPoint(x: cx + look, y: ey + 4.3)
        if f.pose.working {
            let open = CGFloat(0.9 + 0.8 * abs(sin(f.t * 7)))
            ctx.fill(Path(ellipseIn: CGRect(x: mouth.x - 1.6, y: mouth.y - 0.4, width: 3.2, height: open + 0.6)),
                     with: .color(CritterPaint.ink.opacity(0.85)))
        } else {
            CritterPaint.smile(ctx, at: mouth, width: 4.4)
        }
    }

    private static func drawBubbles(_ ctx: GraphicsContext, _ f: CritterFrame, cx: CGFloat, ty: CGFloat) {
        for i in 0..<3 {
            let life = (f.t * 0.3 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
            let x = cx + CGFloat(i == 1 ? -30 : 28 + Double(i) * 3) + CGFloat(sin(f.t * 1.2 + Double(i) * 2)) * 2
            let y = ty + 30 - CGFloat(life) * 34
            let r = CGFloat(1.1 + Double(i) * 0.45)
            let alpha = sin(life * .pi) * 0.8
            ctx.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                       with: .color(Color(red: 0.6, green: 0.9, blue: 1).opacity(alpha)), lineWidth: 0.6)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.6, width: r * 0.5, height: r * 0.5)),
                     with: .color(.white.opacity(alpha)))
        }
    }
}

// MARK: - Vẹt Rio (an original chibi scarlet macaw)

enum RioParrotArt {
    static let red = (light: Color(red: 1, green: 0.5, blue: 0.42), base: Color(red: 0.9, green: 0.14, blue: 0.2),
                      shade: Color(red: 0.5, green: 0.04, blue: 0.14))

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let hop = pose.walking ? CGFloat(abs(sin(t * 6))) * 4 : 0
        let breathe = CGFloat(1 + 0.018 * sin(t * (pose.sleeping ? 1.4 : 2.4)))
        let chatter = pose.working ? CGFloat(abs(sin(t * 9))) : 0
        let headBob = pose.working ? CGFloat(sin(t * 4.5)) * 1.2 : (pose.sleeping ? 4 : 0)
        let tilt = pose.sleeping ? -8.0 : (pose.walking ? Double(f.dir) * 6 : 7 * sin(t * 0.6))

        ctx.translateBy(x: 0, y: -hop)
        if pose.walking {
            ctx.translateBy(x: 50, y: 96); ctx.rotate(by: .degrees(Double(f.dir) * 5)); ctx.translateBy(x: -50, y: -96)
        }

        // Tail feathers behind, resting on the ground.
        for (i, dx) in [-4.5, 0, 4.5].enumerated() {
            var feather = ctx
            feather.translateBy(x: 50 + dx, y: 80)
            feather.rotate(by: .degrees(dx * 3 + sin(t * 1.3 + Double(i)) * 2))
            let path = Path(ellipseIn: CGRect(x: -2.8, y: 0, width: 5.6, height: 19))
            let blue = i != 1
            CritterPaint.volume(feather, path,
                                light: blue ? Color(red: 0.5, green: 0.75, blue: 1) : red.light,
                                base: blue ? Color(red: 0.12, green: 0.4, blue: 0.95) : red.base,
                                shade: blue ? Color(red: 0.05, green: 0.15, blue: 0.5) : red.shade, frame: f, gloss: 0.2)
        }

        // Feet.
        for side: CGFloat in [-1, 1] {
            let lift = pose.walking ? CGFloat(max(0, sin(t * 6 + (side > 0 ? .pi : 0)))) * 2 : 0
            let foot = CGPoint(x: 50 + side * 6.5, y: 95 - lift)
            for toe: CGFloat in [-1, 1] {
                let path = Path(ellipseIn: CGRect(x: foot.x + toe * 2.2 - 2.2, y: foot.y - 1.6, width: 4.4, height: 3.2))
                CritterPaint.volume(ctx, path, light: Color(red: 0.85, green: 0.78, blue: 0.8), base: Color(red: 0.58, green: 0.52, blue: 0.56),
                                    shade: Color(red: 0.32, green: 0.28, blue: 0.32), frame: f, gloss: 0)
            }
        }

        // Wings, folded at the sides; they ruffle now and then.
        let ruffle = pose.sleeping ? 0 : max(0, sin(t * 0.9)) > 0.97 ? sin(t * 30) * 6 : 0
        for side: CGFloat in [-1, 1] {
            var wing = ctx
            wing.translateBy(x: 50 + side * 15, y: 60)
            wing.rotate(by: .degrees(Double(side) * (14 + ruffle + Double(chatter) * 4)))
            let path = Path(ellipseIn: CGRect(x: -7.5, y: -4, width: 15, height: 33))
            wing.fill(path, with: .linearGradient(Gradient(stops: [
                .init(color: Color(red: 1, green: 0.84, blue: 0.2), location: 0),
                .init(color: Color(red: 0.98, green: 0.62, blue: 0.12), location: 0.25),
                .init(color: Color(red: 0.25, green: 0.72, blue: 0.4), location: 0.5),
                .init(color: Color(red: 0.12, green: 0.42, blue: 0.95), location: 0.75),
                .init(color: Color(red: 0.06, green: 0.18, blue: 0.6), location: 1),
            ]), startPoint: CGPoint(x: 0, y: -4), endPoint: CGPoint(x: 0, y: 29)))
            wing.drawLayer { layer in
                layer.clip(to: path)
                layer.addFilter(f.blur(1.4))
                layer.stroke(path, with: .color(Color(red: 0.05, green: 0.1, blue: 0.35).opacity(0.45)), lineWidth: 3)
            }
            for row in 0..<3 {
                let y = CGFloat(15 + row * 4)
                wing.stroke(Path { $0.move(to: CGPoint(x: -5, y: y)); $0.addQuadCurve(to: CGPoint(x: 5, y: y), control: CGPoint(x: 0, y: y + 3)) },
                            with: .color(.white.opacity(0.35)), lineWidth: 0.7)
            }
        }

        // Body and belly.
        let body = Path(ellipseIn: CGRect(x: 50 - 17 * breathe, y: 50, width: 34 * breathe, height: 43))
        CritterPaint.volume(ctx, body, light: red.light, base: red.base, shade: red.shade, frame: f)
        for row in 0..<3 {
            for col in -1...1 where !(row == 2 && col != 0) {
                let p = CGPoint(x: 50 + CGFloat(col) * 6, y: 66 + CGFloat(row) * 6)
                ctx.stroke(Path { $0.move(to: CGPoint(x: p.x - 2.6, y: p.y)); $0.addQuadCurve(to: CGPoint(x: p.x + 2.6, y: p.y), control: CGPoint(x: p.x, y: p.y + 2.4)) },
                           with: .color(.white.opacity(0.22)), lineWidth: 0.8)
            }
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 74), frame: f)
        }

        // Head.
        var head = ctx
        head.translateBy(x: 50, y: 42 + headBob)
        head.rotate(by: .degrees(tilt))
        head.translateBy(x: -50, y: -42)
        let look = pose.walking ? f.dir * 2.2 : 0
        for (i, dx) in [-4.0, 0, 4].enumerated() {
            var crest = head
            crest.translateBy(x: 50 + dx, y: 26)
            crest.rotate(by: .degrees(dx * 6 + sin(t * 2 + Double(i)) * 3))
            CritterPaint.volume(crest, Path(ellipseIn: CGRect(x: -2.6, y: -9, width: 5.2, height: 11)),
                                light: Color(red: 1, green: 0.62, blue: 0.4), base: Color(red: 0.95, green: 0.25, blue: 0.2),
                                shade: red.shade, frame: f, gloss: 0.2)
        }
        CritterPaint.volume(head, Path(ellipseIn: CGRect(x: 31, y: 23, width: 38, height: 37)),
                            light: red.light, base: red.base, shade: red.shade, frame: f, gloss: 0.42)
        // White face patches with fine feather lines.
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 8.6 + look, y: 41)
            CritterPaint.volume(head, Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7.6, width: 14, height: 15.6)),
                                light: .white, base: Color(white: 0.96), shade: Color(red: 0.86, green: 0.84, blue: 0.9),
                                frame: f, bounce: .clear, gloss: 0)
            for line in 0..<3 {
                let y = c.y + 2.5 + CGFloat(line) * 1.6
                head.stroke(Path { $0.move(to: CGPoint(x: c.x + side * 1, y: y)); $0.addLine(to: CGPoint(x: c.x + side * 4.6, y: y + 0.4)) },
                            with: .color(Color(red: 0.75, green: 0.3, blue: 0.35).opacity(0.5)), lineWidth: 0.5)
            }
            CritterPaint.eye(head, at: CGPoint(x: c.x, y: c.y - 1.2), rx: 2.9, ry: 3.3, openness: f.eyeOpenness(offset: 1.3),
                             frame: f, ring: Color(red: 1, green: 0.86, blue: 0.45), look: look * 0.3)
        }
        // Beak: ivory upper hook over a dark lower beak that opens while it talks.
        let beakX = 50 + look
        var lower = Path()
        lower.move(to: CGPoint(x: beakX - 3.6, y: 48))
        lower.addQuadCurve(to: CGPoint(x: beakX + 3.6, y: 48), control: CGPoint(x: beakX, y: 54 + chatter * 3.5))
        lower.closeSubpath()
        head.fill(lower, with: .linearGradient(Gradient(colors: [Color(white: 0.3), Color(white: 0.08)]),
                                               startPoint: CGPoint(x: beakX, y: 48), endPoint: CGPoint(x: beakX, y: 56)))
        var upper = Path()
        upper.move(to: CGPoint(x: beakX - 5, y: 44.5))
        upper.addQuadCurve(to: CGPoint(x: beakX + 5, y: 44.5), control: CGPoint(x: beakX, y: 41.5))
        upper.addQuadCurve(to: CGPoint(x: beakX + 0.6, y: 55 - chatter), control: CGPoint(x: beakX + 5.6, y: 51))
        upper.addQuadCurve(to: CGPoint(x: beakX - 5, y: 44.5), control: CGPoint(x: beakX - 4.6, y: 49))
        CritterPaint.volume(head, upper, light: .white, base: Color(red: 0.93, green: 0.9, blue: 0.82),
                            shade: Color(red: 0.5, green: 0.48, blue: 0.45), frame: f, gloss: 0.7)
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 62, y: 48 + headBob), frame: f, color: Color(red: 0.98, green: 0.62, blue: 0.12))
        }
    }
}

// MARK: - Bí Ngô (a Halloween jack-o'-lantern lit from inside)

enum PumpkinArt {
    static let rind = (light: Color(red: 1, green: 0.8, blue: 0.42), base: Color(red: 0.98, green: 0.52, blue: 0.12),
                       shade: Color(red: 0.66, green: 0.22, blue: 0.04))
    static let carve = Color(red: 0.42, green: 0.13, blue: 0.02)

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let hop = pose.walking ? CGFloat(abs(sin(t * 6))) * 5 : 0
        let land = pose.walking ? CGFloat(max(0, 1 - abs(sin(t * 6)) * 4)) : 0
        let breathe = CGFloat(0.012 * sin(t * (pose.sleeping ? 1.2 : 2.2)))
        let sx = 1 + breathe + land * 0.05, sy = 1 - breathe - land * 0.06
        ctx.translateBy(x: 50, y: 95 - hop)
        ctx.scaleBy(x: sx, y: sy)
        if pose.walking { ctx.rotate(by: .degrees(Double(f.dir) * 5)) }
        ctx.translateBy(x: -50, y: -95)

        // Candle light behind the carving: steady flicker, brighter while it listens.
        let flicker = 0.86 + 0.14 * sin(t * 13) * sin(t * 7.3)
        let light = pose.sleeping ? 0.35 : (pose.working ? min(1, flicker + 0.15) : flicker * 0.85)
        if !pose.sleeping {
            ctx.fill(Path(ellipseIn: CGRect(x: 6, y: 30, width: 88, height: 72)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.62, blue: 0.15).opacity(0.28 * light), .clear]),
                                           center: CGPoint(x: 50, y: 68), startRadius: 0, endRadius: 46))
        }

        // Stem, a curly vine and a leaf.
        var stem = ctx
        stem.translateBy(x: 50, y: 46)
        stem.rotate(by: .degrees(12 + sin(t * 1.1) * 2))
        CritterPaint.volume(stem, Path(roundedRect: CGRect(x: -3, y: -11, width: 6, height: 13), cornerRadius: 2.5),
                            light: Color(red: 0.75, green: 0.8, blue: 0.4), base: Color(red: 0.42, green: 0.5, blue: 0.16),
                            shade: Color(red: 0.2, green: 0.25, blue: 0.06), frame: f, gloss: 0.3)
        var vine = Path()
        vine.move(to: CGPoint(x: 52, y: 44))
        vine.addCurve(to: CGPoint(x: 62, y: 38), control1: CGPoint(x: 58, y: 48), control2: CGPoint(x: 64, y: 44))
        vine.addCurve(to: CGPoint(x: 58, y: 37), control1: CGPoint(x: 61, y: 34), control2: CGPoint(x: 57, y: 34))
        ctx.stroke(vine, with: .color(Color(red: 0.35, green: 0.6, blue: 0.22)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        var leaf = ctx
        leaf.translateBy(x: 45, y: 43)
        leaf.rotate(by: .degrees(-30 + sin(t * 1.6) * 6))
        var leafPath = Path()
        leafPath.move(to: .zero)
        leafPath.addQuadCurve(to: CGPoint(x: -13, y: -3), control: CGPoint(x: -6, y: -9))
        leafPath.addQuadCurve(to: .zero, control: CGPoint(x: -7, y: 4))
        CritterPaint.volume(leaf, leafPath, light: Color(red: 0.7, green: 0.92, blue: 0.45), base: Color(red: 0.32, green: 0.68, blue: 0.25),
                            shade: Color(red: 0.12, green: 0.38, blue: 0.12), frame: f, gloss: 0.3)

        // Five ribbed lobes, outer ones first so the middle sits in front.
        for (dx, width, dim) in [(-21.0, 28.0, 0.82), (21, 28, 0.82), (-10.5, 31, 0.92), (10.5, 31, 0.92), (0, 32, 1)] {
            let lobe = Path(ellipseIn: CGRect(x: 50 + dx - width / 2, y: 45, width: width, height: 50))
            CritterPaint.volume(ctx, lobe, light: rind.light, base: rind.base.opacity(1), shade: rind.shade, frame: f,
                                gloss: dim == 1 ? 0.45 : 0.25)
            if dim < 1 {
                ctx.fill(lobe, with: .color(.black.opacity((1 - dim) * 0.6)))
            }
        }

        // Carved face, glowing from the candle inside.
        let glow = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [Color(red: 1, green: 1, blue: 0.9), Color(red: 1, green: 0.95, blue: 0.55), Color(red: 1, green: 0.8, blue: 0.25)]),
            center: CGPoint(x: 50, y: 68), startRadius: 0, endRadius: 24)
        let look = pose.walking ? f.dir * 2 : CGFloat(sin(t * 0.4)) * 0.6
        var carving = Path()
        let talk = pose.working ? CGFloat(abs(sin(t * 8))) * 2.5 : 0
        let mouthDepth: CGFloat = pose.sleeping ? 2.5 : 6 + talk
        carving.move(to: CGPoint(x: 42 + look, y: 72))
        carving.addQuadCurve(to: CGPoint(x: 58 + look, y: 72), control: CGPoint(x: 50 + look, y: 74.5))
        carving.addQuadCurve(to: CGPoint(x: 42 + look, y: 72), control: CGPoint(x: 50 + look, y: 72 + mouthDepth * 1.6))
        // Dark hollow and a crisp carved rim, then the candle light at the flicker's strength.
        ctx.fill(carving, with: .color(carve))
        ctx.drawLayer { layer in
            layer.opacity = light
            layer.fill(carving, with: glow)
        }
        ctx.stroke(carving, with: .color(carve), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        if !pose.sleeping {
            // One snaggle tooth left in the smile.
            ctx.fill(Path(roundedRect: CGRect(x: 51.5 + look, y: 72.8, width: 3, height: 2.8), cornerRadius: 0.7),
                     with: .color(rind.base))
            ctx.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.addFilter(f.blur(2.4))
                layer.fill(carving, with: .color(Color(red: 1, green: 0.85, blue: 0.4).opacity(0.9 * light)))
            }
        }
        // Big glossy cartoon eyes above the glowing smile.
        for side: CGFloat in [-1, 1] {
            CritterPaint.eye(ctx, at: CGPoint(x: 50 + side * 10.5 + look, y: 62), rx: 4.8, ry: 5.8,
                             openness: f.eyeOpenness(offset: 0.7), frame: f, look: look * 0.3)
            CritterPaint.blush(ctx, at: CGPoint(x: 50 + side * 16.5 + look, y: 70), rx: 3.8, ry: 2, frame: f, opacity: 0.55)
        }

        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 80, y: 68), frame: f, color: Color(red: 1, green: 0.62, blue: 0.12))
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 82, y: 86), frame: f)
        }
    }
}

// MARK: - Ma Xinh (a small see-through ghost)

enum GhostArt {
    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let float = CGFloat(sin(t * (pose.sleeping ? 0.9 : 1.6))) * 3
        let lower: CGFloat = pose.sleeping ? 8 : 0
        ctx.translateBy(x: 0, y: float + lower - 4)
        ctx.translateBy(x: 50, y: 60)
        ctx.rotate(by: .degrees(pose.walking ? Double(f.dir) * 9 : sin(t * 0.8) * 3))
        ctx.translateBy(x: -50, y: -60)

        let auraColor = pose.working ? Color(red: 0.5, green: 1, blue: 0.9) : Color(red: 0.75, green: 0.7, blue: 1)
        let aura = pose.working ? 0.38 + 0.12 * sin(t * 4) : (pose.sleeping ? 0.1 : 0.22)
        ctx.fill(Path(ellipseIn: CGRect(x: 14, y: 14, width: 72, height: 82)),
                 with: .radialGradient(Gradient(colors: [auraColor.opacity(aura), .clear]),
                                       center: CGPoint(x: 50, y: 52), startRadius: 0, endRadius: 40))

        // Body: a round head flowing into a hem that ripples like cloth.
        var body = Path()
        body.move(to: CGPoint(x: 28, y: 46))
        body.addCurve(to: CGPoint(x: 50, y: 20), control1: CGPoint(x: 28, y: 30), control2: CGPoint(x: 38, y: 20))
        body.addCurve(to: CGPoint(x: 72, y: 46), control1: CGPoint(x: 62, y: 20), control2: CGPoint(x: 72, y: 30))
        let trail = pose.walking ? -Double(f.dir) * 6 : 0
        body.addCurve(to: CGPoint(x: 74 + CGFloat(trail * 0.6), y: 84), control1: CGPoint(x: 72, y: 62), control2: CGPoint(x: 75, y: 74))
        let waves = 4
        for i in 0..<waves {
            let x0 = 74 - Double(i) * 48 / Double(waves), x1 = 74 - Double(i + 1) * 48 / Double(waves)
            let lift = 3.5 + 1.5 * sin(t * 3 + Double(i) * 1.4)
            body.addQuadCurve(to: CGPoint(x: x1 + trail * (0.6 - Double(i + 1) * 0.1), y: 84),
                              control: CGPoint(x: (x0 + x1) / 2 + trail * 0.4, y: 84 + (i % 2 == 0 ? lift : -lift * 0.6)))
        }
        body.addCurve(to: CGPoint(x: 28, y: 46), control1: CGPoint(x: 25, y: 74), control2: CGPoint(x: 28, y: 62))
        body.closeSubpath()

        ctx.fill(body, with: .radialGradient(
            Gradient(stops: [
                .init(color: Color.white.opacity(0.98), location: 0),
                .init(color: Color(red: 0.95, green: 0.95, blue: 1).opacity(0.94), location: 0.45),
                .init(color: Color(red: 0.8, green: 0.78, blue: 0.98).opacity(0.86), location: 0.85),
                .init(color: Color(red: 0.66, green: 0.62, blue: 0.95).opacity(0.78), location: 1),
            ]),
            center: CGPoint(x: 43, y: 32), startRadius: 0, endRadius: 58))
        ctx.drawLayer { layer in
            layer.clip(to: body)
            layer.addFilter(f.blur(2))
            layer.stroke(body, with: .color(Color(red: 0.55, green: 0.5, blue: 0.95).opacity(0.38)), lineWidth: 6)
        }
        ctx.drawLayer { layer in
            layer.clip(to: body)
            layer.addFilter(f.blur(1.6))
            layer.fill(Path(ellipseIn: CGRect(x: 34, y: 23, width: 13, height: 7)), with: .color(.white.opacity(0.9)))
        }
        ctx.stroke(body, with: .linearGradient(Gradient(colors: [.white.opacity(0.9), .white.opacity(0.2)]),
                                               startPoint: CGPoint(x: 50, y: 20), endPoint: CGPoint(x: 50, y: 88)), lineWidth: 0.8)

        // Little arms, waving while it talks.
        for side: CGFloat in [-1, 1] {
            var arm = ctx
            arm.translateBy(x: 50 + side * 22, y: 56)
            let wave = pose.working && side > 0 ? -50 + sin(t * 6) * 18 : Double(side) * (28 + sin(t * 1.8 + Double(side)) * 6)
            arm.rotate(by: .degrees(wave))
            let armPath = Path(ellipseIn: CGRect(x: -3.4, y: -1, width: 6.8, height: 11))
            arm.fill(armPath, with: .linearGradient(Gradient(colors: [.white.opacity(0.96), Color(red: 0.78, green: 0.76, blue: 0.98).opacity(0.85)]),
                                                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 10)))
        }

        let look = pose.walking ? f.dir * 2.4 : CGFloat(sin(t * 0.45)) * 0.8
        for side: CGFloat in [-1, 1] {
            CritterPaint.eye(ctx, at: CGPoint(x: 50 + side * 8 + look, y: 43), rx: 3.4, ry: 4.4,
                             openness: f.eyeOpenness(offset: 3.1), frame: f, look: look * 0.3)
            CritterPaint.blush(ctx, at: CGPoint(x: 50 + side * 14 + look, y: 49.5), rx: 3.4, ry: 1.9, frame: f, opacity: 0.55)
        }
        let mouth = CGPoint(x: 50 + look, y: 50.5)
        if pose.working {
            let open = CGFloat(1.2 + 1.2 * abs(sin(t * 7)))
            ctx.fill(Path(ellipseIn: CGRect(x: mouth.x - 2, y: mouth.y - 0.6, width: 4, height: open + 1)),
                     with: .color(CritterPaint.ink.opacity(0.85)))
        } else if pose.sleeping {
            ctx.fill(Path(ellipseIn: CGRect(x: mouth.x - 1.2, y: mouth.y, width: 2.4, height: 1.6)), with: .color(CritterPaint.ink.opacity(0.6)))
        } else {
            CritterPaint.smile(ctx, at: mouth, width: 4.6)
        }

        // Twinkling sparkles around it.
        if !pose.sleeping {
            for i in 0..<3 {
                let phase = (t * 0.5 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
                let p = CGPoint(x: [20.0, 82, 78][i], y: [30.0, 26, 66][i])
                let r = CGFloat(1.2 + 1.6 * sin(phase * .pi))
                var star = Path()
                star.move(to: CGPoint(x: p.x, y: p.y - r * 1.6))
                star.addQuadCurve(to: CGPoint(x: p.x + r * 1.6, y: p.y), control: p)
                star.addQuadCurve(to: CGPoint(x: p.x, y: p.y + r * 1.6), control: p)
                star.addQuadCurve(to: CGPoint(x: p.x - r * 1.6, y: p.y), control: p)
                star.addQuadCurve(to: CGPoint(x: p.x, y: p.y - r * 1.6), control: p)
                ctx.fill(star, with: .color(auraColor.opacity(0.9 * sin(phase * .pi))))
            }
        }
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 66, y: 50), frame: f, color: Color(red: 0.35, green: 0.8, blue: 0.75))
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 78, y: 68), frame: f)
        }
    }
}

// MARK: - Mây Cầu Vồng (a fluffy cloud sitting on a rainbow)

enum RainbowCloudArt {
    static let bands: [Color] = [
        Color(red: 1, green: 0.42, blue: 0.45), Color(red: 1, green: 0.68, blue: 0.3), Color(red: 1, green: 0.9, blue: 0.35),
        Color(red: 0.45, green: 0.88, blue: 0.5), Color(red: 0.35, green: 0.7, blue: 1), Color(red: 0.68, green: 0.52, blue: 1),
    ]

    /// One rainbow band: up from the ground, over the cloud and back down.
    static func arch(radius: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 50 - radius, y: 97))
        path.addLine(to: CGPoint(x: 50 - radius, y: 72))
        path.addArc(center: CGPoint(x: 50, y: 72), radius: radius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        path.addLine(to: CGPoint(x: 50 + radius, y: 97))
        return path
    }

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let float = CGFloat(sin(t * 1.3)) * 2.4
        ctx.translateBy(x: 0, y: float + (pose.sleeping ? 6 : 0))
        if pose.walking {
            ctx.translateBy(x: 50, y: 70); ctx.rotate(by: .degrees(Double(f.dir) * 6)); ctx.translateBy(x: -50, y: -70)
        }

        // The rainbow: faint while idle, it sweeps in bright while the cloud translates.
        if !pose.sleeping {
            let reveal = pose.working ? min(1, 0.35 + (t * 0.6).truncatingRemainder(dividingBy: 1.3)) : 1
            let strength = pose.working ? 1 : 0.82
            for (i, color) in bands.enumerated() {
                ctx.stroke(arch(radius: CGFloat(39 - Double(i) * 3.6)).trimmedPath(from: 0, to: reveal),
                           with: .color(color.opacity(strength)), style: StrokeStyle(lineWidth: 3.9, lineCap: .butt))
            }
            if pose.working {
                ctx.drawLayer { layer in
                    layer.blendMode = .plusLighter
                    layer.addFilter(f.blur(3))
                    layer.stroke(arch(radius: 30).trimmedPath(from: 0, to: reveal), with: .color(.white.opacity(0.35)), lineWidth: 20)
                }
            }
        }

        // Fluffy body built from overlapping puffs.
        let breathe = CGFloat(1 + 0.02 * sin(t * 2))
        var cloud = Path()
        for (x, y, r) in [(35.0, 60.0, 14.0), (50, 51, 18), (65, 59, 14), (25, 69, 10), (75, 69, 10), (42, 71, 12), (58, 71, 12)] {
            let rr = CGFloat(r) * breathe
            cloud.addEllipse(in: CGRect(x: CGFloat(x) - rr, y: CGFloat(y) - rr, width: rr * 2, height: rr * 2))
        }
        cloud.addRoundedRect(in: CGRect(x: 25, y: 62, width: 50, height: 17), cornerSize: CGSize(width: 8, height: 8))
        let tint = pose.sleeping ? Color(red: 0.8, green: 0.83, blue: 0.9) : Color(red: 0.86, green: 0.92, blue: 1)
        CritterPaint.volume(ctx, cloud, light: .white, base: Color(red: 0.97, green: 0.98, blue: 1), shade: tint,
                            frame: f, bounce: Color(red: 0.75, green: 0.85, blue: 1).opacity(0.7), gloss: 0.5)
        ctx.drawLayer { layer in
            layer.clip(to: cloud)
            layer.addFilter(f.blur(2.5))
            layer.fill(Path(ellipseIn: CGRect(x: 22, y: 70, width: 56, height: 14)), with: .color(Color(red: 0.6, green: 0.7, blue: 0.95).opacity(0.35)))
        }

        let look = pose.walking ? f.dir * 2.2 : CGFloat(sin(t * 0.4)) * 0.8
        for side: CGFloat in [-1, 1] {
            CritterPaint.eye(ctx, at: CGPoint(x: 50 + side * 8 + look, y: 61), rx: 3.4, ry: 4.2,
                             openness: f.eyeOpenness(offset: 1.9), frame: f, look: look * 0.3)
            CritterPaint.blush(ctx, at: CGPoint(x: 50 + side * 14.5 + look, y: 67), rx: 3.6, ry: 2, frame: f, opacity: 0.55)
        }
        let mouth = CGPoint(x: 50 + look, y: 67.5)
        if pose.working {
            let open = CGFloat(1 + abs(sin(t * 7)))
            ctx.fill(Path(ellipseIn: CGRect(x: mouth.x - 2, y: mouth.y - 0.5, width: 4, height: open + 1)), with: .color(CritterPaint.ink.opacity(0.85)))
        } else {
            CritterPaint.smile(ctx, at: mouth, width: 4.4)
        }
        if pose.working {
            for i in 0..<3 {
                let phase = (t * 0.7 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1)
                let p = CGPoint(x: [18.0, 82, 50][i], y: [52.0, 50, 30][i] - CGFloat(phase) * 6)
                let r = CGFloat(1 + 1.4 * sin(phase * .pi))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                         with: .color(bands[i * 2].opacity(sin(phase * .pi))))
            }
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 80, y: 82), frame: f)
        }
    }
}

// MARK: - Hamster Mochi (a round hamster with puffy cheeks and a tiny dictionary)

enum HamsterArt {
    static let fur = (light: Color(red: 1, green: 0.88, blue: 0.66), base: Color(red: 0.97, green: 0.7, blue: 0.38),
                      shade: Color(red: 0.7, green: 0.4, blue: 0.18))
    static let cream = (light: Color.white, base: Color(red: 1, green: 0.97, blue: 0.92), shade: Color(red: 0.9, green: 0.82, blue: 0.74))
    static let pink = (light: Color(red: 1, green: 0.85, blue: 0.88), base: Color(red: 1, green: 0.66, blue: 0.72),
                       shade: Color(red: 0.85, green: 0.42, blue: 0.5))

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let waddle = pose.walking ? sin(t * 8) : 0
        let breathe = CGFloat(1 + 0.022 * sin(t * (pose.sleeping ? 1.2 : 2.8)))
        ctx.translateBy(x: 50, y: 96)
        ctx.rotate(by: .degrees(waddle * 6 + (pose.sleeping ? -4 : 0)))
        ctx.scaleBy(x: breathe, y: 2 - breathe)
        ctx.translateBy(x: -50, y: -96)

        // Feet.
        for side: CGFloat in [-1, 1] {
            let lift = CGFloat(max(0, Double(side) * waddle)) * 2
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 50 + side * 12 - 5, y: 91 - lift, width: 10, height: 6)),
                                light: pink.light, base: pink.base, shade: pink.shade, frame: f, gloss: 0.3)
        }
        // Ears behind the head.
        for side: CGFloat in [-1, 1] {
            let wiggle = sin(t * 0.9 + Double(side)) > 0.95 ? sin(t * 30) * 1.2 : 0
            let c = CGPoint(x: 50 + side * 17, y: 45 + CGFloat(wiggle))
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: c.x - 7.5, y: c.y - 7.5, width: 15, height: 15)),
                                light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.2)
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: c.x - 4.2, y: c.y - 4.2, width: 8.4, height: 8.4)),
                                light: pink.light, base: pink.base, shade: pink.shade, frame: f, bounce: .clear, gloss: 0)
        }
        // One round body: golden back, cream front.
        let body = Path(ellipseIn: CGRect(x: 22, y: 40, width: 56, height: 56))
        CritterPaint.volume(ctx, body, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.45)
        ctx.drawLayer { layer in
            layer.clip(to: body)
            CritterPaint.volume(layer, Path(ellipseIn: CGRect(x: 27, y: 58, width: 46, height: 44)),
                                light: cream.light, base: cream.base, shade: cream.shade, frame: f, bounce: .clear, gloss: 0.2)
            layer.addFilter(f.blur(1))
            layer.fill(Path(ellipseIn: CGRect(x: 47, y: 42, width: 6, height: 12)), with: .color(fur.shade.opacity(0.35)))
        }

        let look = pose.walking ? f.dir * 2 : CGFloat(sin(t * 0.45)) * 0.8
        // Puffy cheeks, fuller while it munches on words.
        let munch = pose.working ? CGFloat(abs(sin(t * 6))) * 1.2 : 0
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 15 + look, y: 67)
            let r = 8.5 + munch
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.8, width: r * 2, height: r * 1.6)),
                                light: .white, base: cream.base, shade: cream.shade, frame: f, bounce: .clear, gloss: 0.35)
            CritterPaint.blush(ctx, at: CGPoint(x: c.x + side * 1.5, y: c.y + 0.5), rx: 4.4, ry: 2.6, frame: f, opacity: 0.6)
            CritterPaint.eye(ctx, at: CGPoint(x: 50 + side * 9 + look, y: 58), rx: 3.4, ry: 4, openness: f.eyeOpenness(offset: 0.4),
                             frame: f, look: look * 0.3)
            for w in 0..<2 {
                let y = 66 + CGFloat(w) * 2.4
                ctx.stroke(Path { $0.move(to: CGPoint(x: 50 + side * 6 + look, y: y)); $0.addLine(to: CGPoint(x: 50 + side * 13 + look, y: y - 1 + CGFloat(w) * 2)) },
                           with: .color(fur.shade.opacity(0.45)), style: StrokeStyle(lineWidth: 0.5, lineCap: .round))
            }
        }
        CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 48 + look, y: 63, width: 4, height: 3)),
                            light: pink.light, base: pink.base, shade: pink.shade, frame: f, gloss: 0.6)
        var mouth = Path()
        mouth.move(to: CGPoint(x: 50 + look, y: 66))
        mouth.addQuadCurve(to: CGPoint(x: 47.6 + look, y: 67.2), control: CGPoint(x: 49.4 + look, y: 67.8))
        mouth.move(to: CGPoint(x: 50 + look, y: 66))
        mouth.addQuadCurve(to: CGPoint(x: 52.4 + look, y: 67.2), control: CGPoint(x: 50.6 + look, y: 67.8))
        ctx.stroke(mouth, with: .color(CritterPaint.ink.opacity(0.8)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        ctx.fill(Path(roundedRect: CGRect(x: 49 + look, y: 66.6, width: 2, height: 1.8), cornerRadius: 0.4), with: .color(.white))

        // Tiny paws holding a seed, or the little dictionary while it translates.
        if pose.working {
            book(ctx, at: CGPoint(x: 50, y: 81), frame: f)
        } else if !pose.sleeping && pose.activity == .auto {
            var seed = Path()
            seed.move(to: CGPoint(x: 50, y: 74))
            seed.addQuadCurve(to: CGPoint(x: 50, y: 83), control: CGPoint(x: 54.5, y: 78))
            seed.addQuadCurve(to: CGPoint(x: 50, y: 74), control: CGPoint(x: 45.5, y: 78))
            CritterPaint.volume(ctx, seed, light: Color(white: 0.55), base: Color(white: 0.25), shade: Color(white: 0.1), frame: f, gloss: 0.5)
            ctx.stroke(Path { $0.move(to: CGPoint(x: 50, y: 75.5)); $0.addLine(to: CGPoint(x: 50, y: 81.5)) }, with: .color(.white.opacity(0.7)), lineWidth: 0.6)
        }
        for side: CGFloat in [-1, 1] {
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 50 + side * 5 - 3, y: 77, width: 6, height: 5)),
                                light: pink.light, base: pink.base, shade: pink.shade, frame: f, gloss: 0.3)
        }
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 76, y: 60), frame: f, color: fur.shade)
        }
        if !pose.working && !pose.sleeping && pose.activity != .auto {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 80), frame: f)
        }
    }

    /// An open pocket dictionary whose page turns now and then.
    static func book(_ ctx: GraphicsContext, at p: CGPoint, frame: CritterFrame) {
        CritterPaint.volume(ctx, Path(roundedRect: CGRect(x: p.x - 11, y: p.y - 5, width: 22, height: 12), cornerRadius: 2),
                            light: Color(red: 0.6, green: 0.8, blue: 1), base: Color(red: 0.3, green: 0.52, blue: 0.95),
                            shade: Color(red: 0.12, green: 0.25, blue: 0.6), frame: frame, gloss: 0.2)
        for side: CGFloat in [-1, 1] {
            ctx.fill(Path(roundedRect: CGRect(x: p.x + (side < 0 ? -10 : 0.6), y: p.y - 4, width: 9.4, height: 10), cornerRadius: 1), with: .color(.white))
            for row in 0..<3 {
                let y = p.y - 1.6 + CGFloat(row) * 2.4
                ctx.stroke(Path { $0.move(to: CGPoint(x: p.x + side * 2.4, y: y)); $0.addLine(to: CGPoint(x: p.x + side * 8, y: y)) },
                           with: .color(Color(red: 0.3, green: 0.45, blue: 0.8).opacity(0.6)), lineWidth: 0.6)
            }
        }
        let turn = (frame.t * 0.8).truncatingRemainder(dividingBy: 1)
        if turn < 0.4 {
            let width = CGFloat(cos(turn / 0.4 * .pi)) * 9.4
            ctx.fill(Path(roundedRect: CGRect(x: min(p.x, p.x + width), y: p.y - 4.4, width: abs(width), height: 10), cornerRadius: 1),
                     with: .color(Color(red: 0.95, green: 0.96, blue: 1)))
        }
    }
}

// MARK: - Cú Mèo (a scholarly owl in round glasses)

enum OwlArt {
    static let plume = (light: Color(red: 0.82, green: 0.66, blue: 0.52), base: Color(red: 0.56, green: 0.38, blue: 0.26),
                        shade: Color(red: 0.28, green: 0.16, blue: 0.1))
    static let cream = (light: Color.white, base: Color(red: 1, green: 0.94, blue: 0.84), shade: Color(red: 0.86, green: 0.74, blue: 0.6))
    static let gold = Color(red: 0.95, green: 0.72, blue: 0.25)

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let hop = pose.walking ? CGFloat(abs(sin(t * 6))) * 3 : 0
        let breathe = CGFloat(1 + 0.018 * sin(t * (pose.sleeping ? 1.2 : 2.4)))
        ctx.translateBy(x: 0, y: -hop)
        if pose.walking {
            ctx.translateBy(x: 50, y: 96); ctx.rotate(by: .degrees(Double(f.dir) * 5)); ctx.translateBy(x: -50, y: -96)
        }

        // Feet.
        for side: CGFloat in [-1, 1] {
            for toe in -1...1 {
                let x = 50 + side * 7 + CGFloat(toe) * 2.4
                CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: x - 1.6, y: 92, width: 3.2, height: 5)),
                                    light: Color(red: 1, green: 0.8, blue: 0.4), base: Color(red: 0.95, green: 0.58, blue: 0.15),
                                    shade: Color(red: 0.6, green: 0.3, blue: 0.05), frame: f, gloss: 0)
            }
        }
        // Body with a cream chest marked by small chevrons.
        let body = Path(ellipseIn: CGRect(x: 50 - 23 * breathe, y: 48, width: 46 * breathe, height: 48))
        CritterPaint.volume(ctx, body, light: plume.light, base: plume.base, shade: plume.shade, frame: f)
        CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 36, y: 60, width: 28, height: 32)),
                            light: cream.light, base: cream.base, shade: cream.shade, frame: f, bounce: .clear, gloss: 0.2)
        for row in 0..<3 {
            for col in -1...1 where !(row == 2 && col != 0) {
                let p = CGPoint(x: 50 + CGFloat(col) * 6, y: 68 + CGFloat(row) * 6)
                ctx.stroke(Path { $0.move(to: CGPoint(x: p.x - 2, y: p.y)); $0.addLine(to: CGPoint(x: p.x, y: p.y + 1.6)); $0.addLine(to: CGPoint(x: p.x + 2, y: p.y)) },
                           with: .color(plume.base.opacity(0.55)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
            }
        }
        // Folded wings, lifting a little while it listens.
        for side: CGFloat in [-1, 1] {
            var wing = ctx
            wing.translateBy(x: 50 + side * 21, y: 58)
            let lift = pose.working ? sin(t * 5) * 6 : sin(t * 1.4 + Double(side)) * 2
            wing.rotate(by: .degrees(Double(side) * (10 + lift)))
            let path = Path(ellipseIn: CGRect(x: -6.5, y: 0, width: 13, height: 32))
            CritterPaint.volume(wing, path, light: plume.base, base: Color(red: 0.42, green: 0.27, blue: 0.18), shade: plume.shade,
                                frame: f, gloss: 0.15)
            for row in 0..<3 {
                let y = CGFloat(16 + row * 5)
                wing.stroke(Path { $0.move(to: CGPoint(x: -4, y: y)); $0.addQuadCurve(to: CGPoint(x: 4, y: y), control: CGPoint(x: 0, y: y + 3)) },
                            with: .color(plume.light.opacity(0.4)), lineWidth: 0.7)
            }
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 78), frame: f)
        }

        // Head, turning slowly left and right while it listens.
        let swivel = pose.working ? sin(t * 1.2) : (pose.walking ? Double(f.dir) * 0.6 : sin(t * 0.3) * 0.3)
        let look = CGFloat(swivel) * 3
        var head = ctx
        head.translateBy(x: 50, y: 50)
        head.rotate(by: .degrees(swivel * 5 + (pose.sleeping ? -7 : 0)))
        head.translateBy(x: -50, y: -50)
        for side: CGFloat in [-1, 1] {
            var tuft = Path()
            tuft.move(to: CGPoint(x: 50 + side * 13, y: 26))
            tuft.addQuadCurve(to: CGPoint(x: 50 + side * 22, y: 14), control: CGPoint(x: 50 + side * 15, y: 18))
            tuft.addQuadCurve(to: CGPoint(x: 50 + side * 23, y: 30), control: CGPoint(x: 50 + side * 24, y: 22))
            tuft.closeSubpath()
            CritterPaint.volume(head, tuft, light: plume.light, base: plume.base, shade: plume.shade, frame: f, gloss: 0.2)
        }
        let skull = Path(ellipseIn: CGRect(x: 25, y: 22, width: 50, height: 40))
        CritterPaint.volume(head, skull, light: plume.light, base: plume.base, shade: plume.shade, frame: f, gloss: 0.4)
        // Heart-shaped face disc.
        var disc = Path()
        disc.addEllipse(in: CGRect(x: 29 + look, y: 30, width: 22, height: 24))
        disc.addEllipse(in: CGRect(x: 49 + look, y: 30, width: 22, height: 24))
        CritterPaint.volume(head, disc, light: .white, base: cream.base, shade: cream.shade, frame: f, bounce: .clear, gloss: 0.2)
        // A slow, deliberate blink while it listens.
        let open = pose.working ? f.eyeOpenness(period: 2.6) : f.eyeOpenness(offset: 1.1)
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 10 + look, y: 42)
            CritterPaint.eye(head, at: c, rx: 4.6, ry: 5, openness: open, frame: f, ring: Color(red: 1, green: 0.78, blue: 0.3), look: look * 0.3)
            head.stroke(Path(ellipseIn: CGRect(x: c.x - 8.4, y: c.y - 8.4, width: 16.8, height: 16.8)),
                        with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.55), gold, Color(red: 0.6, green: 0.4, blue: 0.08)]),
                                              startPoint: CGPoint(x: c.x - 8, y: c.y - 8), endPoint: CGPoint(x: c.x + 8, y: c.y + 8)),
                        lineWidth: 1.5)
            head.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 7, width: 5, height: 2.6)), with: .color(.white.opacity(0.5)))
            CritterPaint.blush(head, at: CGPoint(x: c.x + side * 4, y: c.y + 9.5), rx: 3, ry: 1.6, frame: f, opacity: 0.45)
        }
        head.stroke(Path { $0.move(to: CGPoint(x: 46.6 + look, y: 40.5)); $0.addQuadCurve(to: CGPoint(x: 53.4 + look, y: 40.5), control: CGPoint(x: 50 + look, y: 38.5)) },
                    with: .color(gold), lineWidth: 1.3)
        var beak = Path()
        beak.move(to: CGPoint(x: 47.5 + look, y: 47))
        beak.addLine(to: CGPoint(x: 52.5 + look, y: 47))
        beak.addQuadCurve(to: CGPoint(x: 50 + look, y: 53 + (pose.working ? CGFloat(abs(sin(t * 7))) : 0)), control: CGPoint(x: 52 + look, y: 50))
        beak.addQuadCurve(to: CGPoint(x: 47.5 + look, y: 47), control: CGPoint(x: 48 + look, y: 50))
        CritterPaint.volume(head, beak, light: Color(red: 1, green: 0.86, blue: 0.5), base: Color(red: 0.98, green: 0.62, blue: 0.18),
                            shade: Color(red: 0.62, green: 0.32, blue: 0.05), frame: f, gloss: 0.6)
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 77, y: 42), frame: f, color: gold)
        }
    }
}

// MARK: - Mèo Tam Thể (a calico cat with a bell collar)

enum CalicoCatArt {
    static let white = (light: Color.white, base: Color(red: 0.98, green: 0.96, blue: 0.93), shade: Color(red: 0.78, green: 0.74, blue: 0.72))
    static let ginger = Color(red: 0.97, green: 0.62, blue: 0.28)
    static let ink = Color(red: 0.22, green: 0.2, blue: 0.22)
    static let pink = (light: Color(red: 1, green: 0.86, blue: 0.88), base: Color(red: 1, green: 0.62, blue: 0.7),
                       shade: Color(red: 0.82, green: 0.38, blue: 0.48))
    static let mint = (light: Color(red: 0.78, green: 1, blue: 0.95), base: Color(red: 0.3, green: 0.84, blue: 0.76),
                       shade: Color(red: 0.08, green: 0.48, blue: 0.48))

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let step = pose.walking ? sin(t * 7) : 0
        let bounce = pose.walking ? CGFloat(abs(step)) * 2 : 0
        let breathe = CGFloat(1 + 0.02 * sin(t * (pose.sleeping ? 1.3 : 2.5)))
        let look = pose.walking ? f.dir * 2.4 : CGFloat(sin(t * 0.4)) * 0.8
        ctx.translateBy(x: 0, y: -bounce)

        // Tail curling up the right side; its tip flicks.
        let flick = pose.sleeping ? 0 : sin(t * (pose.working ? 6 : 2.2)) * (pose.working ? 5 : 3)
        var tail = Path()
        tail.move(to: CGPoint(x: 60, y: 90))
        tail.addCurve(to: CGPoint(x: 76 + CGFloat(flick) * 0.6, y: 56), control1: CGPoint(x: 84, y: 90), control2: CGPoint(x: 84, y: 66))
        tail.addQuadCurve(to: CGPoint(x: 70 + CGFloat(flick), y: 50), control: CGPoint(x: 74 + CGFloat(flick), y: 50))
        ctx.stroke(tail, with: .linearGradient(Gradient(colors: [white.base, ginger, ink]),
                                               startPoint: CGPoint(x: 60, y: 90), endPoint: CGPoint(x: 72, y: 50)),
                   style: StrokeStyle(lineWidth: 6.5, lineCap: .round, lineJoin: .round))

        // Body and chest.
        let body = Path(ellipseIn: CGRect(x: 50 - 18 * breathe, y: 57, width: 36 * breathe, height: 38))
        CritterPaint.volume(ctx, body, light: white.light, base: white.base, shade: white.shade, frame: f)
        ctx.drawLayer { layer in
            layer.clip(to: body)
            layer.addFilter(f.blur(0.8))
            layer.fill(Path(ellipseIn: CGRect(x: 56, y: 60, width: 18, height: 22)), with: .color(ginger.opacity(0.9)))
            layer.fill(Path(ellipseIn: CGRect(x: 27, y: 72, width: 12, height: 14)), with: .color(ink.opacity(0.85)))
        }

        // Front legs and white paws; one paw waves while it talks.
        for side: CGFloat in [-1, 1] {
            let waving = pose.working && side > 0
            let lift = CGFloat(max(0, Double(side) * step)) * 3
            let x = 50 + side * 7.5
            if waving {
                var arm = ctx
                arm.translateBy(x: x, y: 74)
                arm.rotate(by: .degrees(-150 + sin(t * 7) * 16))
                CritterPaint.volume(arm, Path(roundedRect: CGRect(x: -4, y: 0, width: 8, height: 15), cornerRadius: 4),
                                    light: white.light, base: white.base, shade: white.shade, frame: f, gloss: 0.2)
                CritterPaint.volume(arm, Path(ellipseIn: CGRect(x: -4.6, y: 12, width: 9.2, height: 7)),
                                    light: white.light, base: white.base, shade: white.shade, frame: f, gloss: 0.3)
                arm.fill(Path(ellipseIn: CGRect(x: -2, y: 14.4, width: 4, height: 3)), with: .color(pink.base))
            } else {
                CritterPaint.volume(ctx, Path(roundedRect: CGRect(x: x - 4.4, y: 78 - lift, width: 8.8, height: 15), cornerRadius: 4.4),
                                    light: white.light, base: white.base, shade: white.shade, frame: f, gloss: 0.15)
                CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: x - 5.4, y: 90.5 - lift, width: 10.8, height: 6)),
                                    light: white.light, base: white.base, shade: white.shade, frame: f, gloss: 0.3)
                for toe: CGFloat in [-1.6, 1.6] {
                    ctx.stroke(Path { $0.move(to: CGPoint(x: x + toe, y: 92 - lift)); $0.addLine(to: CGPoint(x: x + toe, y: 94.5 - lift)) },
                               with: .color(white.shade), style: StrokeStyle(lineWidth: 0.6, lineCap: .round))
                }
            }
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 80), frame: f)
        }

        var head = ctx
        head.translateBy(x: 50, y: 58)
        head.rotate(by: .degrees(pose.sleeping ? 8 : (pose.working ? sin(t * 2.2) * 5 : sin(t * 0.6) * 3)))
        head.translateBy(x: -50, y: pose.sleeping ? -54 : -58)

        // Ears: ginger on the left, black on the right, pink inside; they swivel now and then.
        for side: CGFloat in [-1, 1] {
            var ear = head
            ear.translateBy(x: 50 + side * 14, y: 30)
            let swivel = sin(t * 0.7 + Double(side)) > 0.95 ? sin(t * 35) * 6 : 0
            ear.rotate(by: .degrees(Double(side) * (14 + swivel + (pose.sleeping ? 16 : 0))))
            var outer = Path()
            outer.move(to: CGPoint(x: -8.5, y: 5))
            outer.addQuadCurve(to: CGPoint(x: 0, y: -12), control: CGPoint(x: -6, y: -6))
            outer.addQuadCurve(to: CGPoint(x: 8.5, y: 5), control: CGPoint(x: 6, y: -6))
            outer.closeSubpath()
            let tone = side < 0 ? ginger : ink
            CritterPaint.volume(ear, outer, light: tone.opacity(0.75), base: tone, shade: tone.opacity(0.85), frame: f, gloss: 0.25)
            var inner = Path()
            inner.move(to: CGPoint(x: -4.6, y: 4))
            inner.addQuadCurve(to: CGPoint(x: 0, y: -6.5), control: CGPoint(x: -3, y: -2))
            inner.addQuadCurve(to: CGPoint(x: 4.6, y: 4), control: CGPoint(x: 3, y: -2))
            inner.closeSubpath()
            ear.fill(inner, with: .color(pink.base))
        }
        // Head with calico patches over each ear.
        let skull = Path(ellipseIn: CGRect(x: 25, y: 24, width: 50, height: 38))
        CritterPaint.volume(head, skull, light: white.light, base: white.base, shade: white.shade, frame: f, gloss: 0.45)
        head.drawLayer { layer in
            layer.clip(to: skull)
            layer.addFilter(f.blur(0.7))
            layer.fill(Path(ellipseIn: CGRect(x: 20, y: 18, width: 26, height: 24)), with: .color(ginger))
            layer.fill(Path(ellipseIn: CGRect(x: 56, y: 17, width: 24, height: 22)), with: .color(ink.opacity(0.92)))
            layer.addFilter(f.blur(1.6))
            layer.fill(Path(ellipseIn: CGRect(x: 32, y: 26, width: 18, height: 6)), with: .color(.white.opacity(0.4)))
        }

        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 10 + look, y: 43)
            CritterPaint.eye(head, at: c, rx: 3.7, ry: 4.3, openness: f.eyeOpenness(offset: 2.6), frame: f,
                             ring: Color(red: 0.62, green: 0.86, blue: 0.38), look: look * 0.3)
            CritterPaint.blush(head, at: CGPoint(x: c.x + side * 4.6, y: c.y + 7), rx: 3.4, ry: 1.8, frame: f, opacity: 0.5)
            for w in 0..<3 {
                let y = 50 + CGFloat(w) * 1.8
                head.stroke(Path { $0.move(to: CGPoint(x: 50 + side * 8 + look, y: y)); $0.addLine(to: CGPoint(x: 50 + side * 20 + look, y: y - 2 + CGFloat(w) * 2)) },
                            with: .color(Color(white: 0.55).opacity(0.7)), style: StrokeStyle(lineWidth: 0.45, lineCap: .round))
            }
        }
        let mx = 50 + look
        var nose = Path()
        nose.move(to: CGPoint(x: mx - 2, y: 48.5))
        nose.addLine(to: CGPoint(x: mx + 2, y: 48.5))
        nose.addQuadCurve(to: CGPoint(x: mx - 2, y: 48.5), control: CGPoint(x: mx, y: 52))
        CritterPaint.volume(head, nose, light: pink.light, base: pink.base, shade: pink.shade, frame: f, gloss: 0.6)
        var mouth = Path()
        mouth.move(to: CGPoint(x: mx, y: 50.5))
        mouth.addQuadCurve(to: CGPoint(x: mx - 3.2, y: 52), control: CGPoint(x: mx - 1.2, y: 53))
        mouth.move(to: CGPoint(x: mx, y: 50.5))
        mouth.addQuadCurve(to: CGPoint(x: mx + 3.2, y: 52), control: CGPoint(x: mx + 1.2, y: 53))
        if pose.working {
            let open = CGFloat(1 + abs(sin(t * 7)) * 1.6)
            head.fill(Path(ellipseIn: CGRect(x: mx - 1.6, y: 51.6, width: 3.2, height: open)), with: .color(pink.shade))
        }
        head.stroke(mouth, with: .color(CritterPaint.ink.opacity(0.8)), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))

        // Mint collar with a gold bell that swings.
        var collar = Path()
        collar.move(to: CGPoint(x: 37, y: 59))
        collar.addQuadCurve(to: CGPoint(x: 63, y: 59), control: CGPoint(x: 50, y: 64))
        head.stroke(collar, with: .linearGradient(Gradient(colors: [mint.light, mint.base, mint.shade]),
                                                  startPoint: CGPoint(x: 37, y: 58), endPoint: CGPoint(x: 63, y: 62)),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
        var bell = head
        bell.translateBy(x: 50, y: 61.5)
        bell.rotate(by: .degrees(pose.sleeping ? 0 : sin(t * (pose.working ? 9 : 3)) * 12))
        CritterPaint.volume(bell, Path(ellipseIn: CGRect(x: -2.6, y: 0, width: 5.2, height: 5.2)),
                            light: Color(red: 1, green: 0.95, blue: 0.6), base: Color(red: 0.98, green: 0.76, blue: 0.2),
                            shade: Color(red: 0.62, green: 0.4, blue: 0.05), frame: f, gloss: 0.8)
        bell.stroke(Path { $0.move(to: CGPoint(x: -1.6, y: 3)); $0.addLine(to: CGPoint(x: 1.6, y: 3)) },
                    with: .color(Color(red: 0.5, green: 0.32, blue: 0.05)), lineWidth: 0.5)
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 23, y: 46), frame: f, color: mint.shade)
        }
    }
}

// MARK: - Cáo Cam (a fox with a big fluffy tail and a mint scarf)

enum FoxArt {
    static let fur = (light: Color(red: 1, green: 0.78, blue: 0.5), base: Color(red: 0.96, green: 0.5, blue: 0.17),
                      shade: Color(red: 0.62, green: 0.24, blue: 0.06))
    static let white = (light: Color.white, base: Color(red: 1, green: 0.97, blue: 0.93), shade: Color(red: 0.86, green: 0.8, blue: 0.74))
    static let sock = (light: Color(red: 0.55, green: 0.4, blue: 0.32), base: Color(red: 0.3, green: 0.19, blue: 0.13),
                       shade: Color(red: 0.12, green: 0.07, blue: 0.05))
    static let mint = CalicoCatArt.mint

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let step = pose.walking ? sin(t * 7) : 0
        let bounce = pose.walking ? CGFloat(abs(step)) * 2 : 0
        let breathe = CGFloat(1 + 0.02 * sin(t * (pose.sleeping ? 1.3 : 2.5)))
        let look = pose.walking ? f.dir * 2.4 : CGFloat(sin(t * 0.4)) * 0.8
        ctx.translateBy(x: 0, y: -bounce)

        // Big bushy tail with a white tip, swishing.
        var tail = ctx
        tail.translateBy(x: 60, y: 90)
        tail.rotate(by: .degrees(pose.sleeping ? 4 : sin(t * (pose.working ? 5 : 1.8)) * (pose.working ? 9 : 5)))
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: -4, y: 2))
        tailPath.addCurve(to: CGPoint(x: 24, y: -36), control1: CGPoint(x: 18, y: 4), control2: CGPoint(x: 30, y: -18))
        tailPath.addCurve(to: CGPoint(x: 2, y: -6), control1: CGPoint(x: 18, y: -30), control2: CGPoint(x: 6, y: -24))
        tailPath.closeSubpath()
        CritterPaint.volume(tail, tailPath, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.3)
        tail.drawLayer { layer in
            layer.clip(to: tailPath)
            layer.addFilter(f.blur(0.8))
            layer.fill(Path(ellipseIn: CGRect(x: 14, y: -42, width: 18, height: 15)), with: .color(white.base))
        }

        // Body with a white chest.
        let body = Path(ellipseIn: CGRect(x: 50 - 17 * breathe, y: 57, width: 34 * breathe, height: 38))
        CritterPaint.volume(ctx, body, light: fur.light, base: fur.base, shade: fur.shade, frame: f)
        var chest = Path()
        chest.move(to: CGPoint(x: 41, y: 60))
        chest.addQuadCurve(to: CGPoint(x: 50, y: 86), control: CGPoint(x: 40, y: 78))
        chest.addQuadCurve(to: CGPoint(x: 59, y: 60), control: CGPoint(x: 60, y: 78))
        chest.closeSubpath()
        CritterPaint.volume(ctx, chest, light: white.light, base: white.base, shade: white.shade, frame: f, bounce: .clear, gloss: 0.2)

        // Front legs with dark socks.
        for side: CGFloat in [-1, 1] {
            let lift = CGFloat(max(0, Double(side) * step)) * 3
            let x = 50 + side * 7
            let leg = Path(roundedRect: CGRect(x: x - 4, y: 77 - lift, width: 8, height: 17), cornerRadius: 4)
            CritterPaint.volume(ctx, leg, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.15)
            ctx.drawLayer { layer in
                layer.clip(to: leg)
                CritterPaint.volume(layer, Path(CGRect(x: x - 5, y: 86 - lift, width: 10, height: 10)),
                                    light: sock.light, base: sock.base, shade: sock.shade, frame: f, gloss: 0)
            }
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: x - 5, y: 91 - lift, width: 10, height: 5.6)),
                                light: sock.light, base: sock.base, shade: sock.shade, frame: f, gloss: 0.4)
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 80), frame: f)
        }

        var head = ctx
        head.translateBy(x: 50, y: 58)
        head.rotate(by: .degrees(pose.sleeping ? 8 : (pose.working ? sin(t * 2) * 5 : sin(t * 0.55) * 3)))
        head.translateBy(x: -50, y: pose.sleeping ? -54 : -58)

        // Tall ears with dark tips and pale insides; they perk up while it listens.
        for side: CGFloat in [-1, 1] {
            var ear = head
            ear.translateBy(x: 50 + side * 12.5, y: 30)
            let perk = pose.working ? -6.0 : 0
            ear.rotate(by: .degrees(Double(side) * (16 + perk + (pose.sleeping ? 14 : 0) + sin(t * 1.1 + Double(side)) * 2)))
            var outer = Path()
            outer.move(to: CGPoint(x: -8, y: 5))
            outer.addQuadCurve(to: CGPoint(x: 0, y: -17), control: CGPoint(x: -6, y: -8))
            outer.addQuadCurve(to: CGPoint(x: 8, y: 5), control: CGPoint(x: 6, y: -8))
            outer.closeSubpath()
            CritterPaint.volume(ear, outer, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.25)
            ear.drawLayer { layer in
                layer.clip(to: outer)
                layer.fill(Path(CGRect(x: -9, y: -18, width: 18, height: 7)), with: .color(sock.base))
            }
            var inner = Path()
            inner.move(to: CGPoint(x: -4.2, y: 4))
            inner.addQuadCurve(to: CGPoint(x: 0, y: -9), control: CGPoint(x: -3, y: -3))
            inner.addQuadCurve(to: CGPoint(x: 4.2, y: 4), control: CGPoint(x: 3, y: -3))
            inner.closeSubpath()
            ear.fill(inner, with: .color(white.base))
        }
        // Head with cheek tufts and a white lower face.
        var skull = Path()
        skull.addEllipse(in: CGRect(x: 28, y: 25, width: 44, height: 34))
        for side: CGFloat in [-1, 1] {
            // Wind both tufts the same way as the skull, or the mirrored one cancels out under
            // the non-zero fill rule and leaves a hole in the cheek.
            var points = [CGPoint(x: 50 + side * 18, y: 40), CGPoint(x: 50 + side * 25.5, y: 50), CGPoint(x: 50 + side * 14, y: 55)]
            if side < 0 { points.reverse() }
            skull.addLines(points)
            skull.closeSubpath()
        }
        CritterPaint.volume(head, skull, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.45)
        head.drawLayer { layer in
            layer.clip(to: skull)
            for side: CGFloat in [-1, 1] {
                layer.fill(Path(ellipseIn: CGRect(x: 50 + side * 9 - 10 + look * 0.5, y: 44, width: 20, height: 18)), with: .color(white.base))
            }
        }
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 9.5 + look, y: 41)
            CritterPaint.eye(head, at: c, rx: 3.3, ry: 3.9, openness: f.eyeOpenness(offset: 3.4), frame: f,
                             ring: Color(red: 1, green: 0.72, blue: 0.3), look: look * 0.3)
            CritterPaint.blush(head, at: CGPoint(x: c.x + side * 4.4, y: c.y + 7.5), rx: 3.2, ry: 1.7, frame: f, opacity: 0.5)
        }
        let mx = 50 + look
        CritterPaint.volume(head, Path(roundedRect: CGRect(x: mx - 3.4, y: 48, width: 6.8, height: 4.4), cornerRadius: 2.2),
                            light: Color(white: 0.5), base: Color(white: 0.1), shade: .black, frame: f, gloss: 0.8)
        var mouth = Path()
        mouth.move(to: CGPoint(x: mx, y: 52.4))
        mouth.addQuadCurve(to: CGPoint(x: mx - 3, y: 54), control: CGPoint(x: mx - 1, y: 55))
        mouth.move(to: CGPoint(x: mx, y: 52.4))
        mouth.addQuadCurve(to: CGPoint(x: mx + 3, y: 54), control: CGPoint(x: mx + 1, y: 55))
        if pose.working {
            let open = CGFloat(1 + abs(sin(t * 7)) * 1.6)
            head.fill(Path(ellipseIn: CGRect(x: mx - 1.6, y: 53.4, width: 3.2, height: open)), with: .color(Color(red: 0.85, green: 0.35, blue: 0.4)))
        }
        head.stroke(mouth, with: .color(CritterPaint.ink.opacity(0.8)), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))

        // Mint scarf with a tail that flutters.
        var scarf = Path()
        scarf.move(to: CGPoint(x: 36, y: 58))
        scarf.addQuadCurve(to: CGPoint(x: 64, y: 58), control: CGPoint(x: 50, y: 66))
        scarf.addLine(to: CGPoint(x: 63, y: 62.5))
        scarf.addQuadCurve(to: CGPoint(x: 37, y: 62.5), control: CGPoint(x: 50, y: 70))
        scarf.closeSubpath()
        CritterPaint.volume(head, scarf, light: mint.light, base: mint.base, shade: mint.shade, frame: f, gloss: 0.3)
        var flap = head
        flap.translateBy(x: 57, y: 63)
        flap.rotate(by: .degrees(-12 + sin(t * (pose.walking ? 8 : 2)) * 6))
        CritterPaint.volume(flap, Path(roundedRect: CGRect(x: -2.6, y: 0, width: 5.6, height: 12), cornerRadius: 1.6),
                            light: mint.light, base: mint.base, shade: mint.shade, frame: f, gloss: 0.2)
        for y in [9.0, 10.8] {
            flap.stroke(Path { $0.move(to: CGPoint(x: -2.4, y: y)); $0.addLine(to: CGPoint(x: 2.8, y: y)) }, with: .color(.white.opacity(0.7)), lineWidth: 0.6)
        }
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 26, y: 44), frame: f, color: fur.base)
        }
    }
}

// MARK: - Ông Già Noel (Santa)

enum SantaArt {
    static let coat = (light: Color(red: 1, green: 0.52, blue: 0.48), base: Color(red: 0.86, green: 0.14, blue: 0.17),
                       shade: Color(red: 0.46, green: 0.03, blue: 0.08))
    static let fur = (light: Color.white, base: Color(red: 0.97, green: 0.97, blue: 0.99), shade: Color(red: 0.74, green: 0.79, blue: 0.88))
    static let skin = (light: Color(red: 1, green: 0.91, blue: 0.84), base: Color(red: 0.98, green: 0.79, blue: 0.68),
                       shade: Color(red: 0.84, green: 0.57, blue: 0.47))
    static let leather = (light: Color(white: 0.45), base: Color(white: 0.14), shade: Color(white: 0.02))
    static let gold = (light: Color(red: 1, green: 0.96, blue: 0.64), base: Color(red: 0.98, green: 0.76, blue: 0.2),
                       shade: Color(red: 0.7, green: 0.44, blue: 0.08))
    static let mitten = (light: Color(red: 0.55, green: 0.9, blue: 0.6), base: Color(red: 0.13, green: 0.6, blue: 0.34),
                         shade: Color(red: 0.04, green: 0.32, blue: 0.16))

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let step = pose.walking ? sin(t * 7) : 0
        let bounce = pose.walking ? CGFloat(abs(step)) * 2 : 0
        let breathe = CGFloat(1 + 0.025 * sin(t * (pose.sleeping ? 1.3 : 2.4)))
        let look = pose.walking ? f.dir * 2 : CGFloat(sin(t * 0.45)) * 0.7
        ctx.translateBy(x: 0, y: -bounce)

        // Boots.
        for side: CGFloat in [-1, 1] {
            let lift = CGFloat(max(0, Double(side) * step)) * 3
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 50 + side * 12 - 8, y: 90.5 - lift, width: 16, height: 9.5)),
                                light: leather.light, base: leather.base, shade: leather.shade, frame: f, gloss: 0.5)
        }

        // Round red coat: white trim, a white front stripe, black belt and gold buckle.
        let body = Path(ellipseIn: CGRect(x: 50 - 24 * breathe, y: 52, width: 48 * breathe, height: 43))
        CritterPaint.volume(ctx, body, light: coat.light, base: coat.base, shade: coat.shade, frame: f)
        ctx.drawLayer { layer in
            layer.clip(to: body)
            CritterPaint.volume(layer, Path(CGRect(x: 46.5, y: 50, width: 7, height: 40)),
                                light: fur.light, base: fur.base, shade: fur.shade, frame: f, bounce: .clear, gloss: 0)
            CritterPaint.volume(layer, Path(CGRect(x: 20, y: 86, width: 60, height: 12)),
                                light: fur.light, base: fur.base, shade: fur.shade, frame: f, bounce: .clear, gloss: 0.2)
            CritterPaint.volume(layer, Path(CGRect(x: 20, y: 72.5, width: 60, height: 6.5)),
                                light: leather.light, base: leather.base, shade: leather.shade, frame: f, bounce: .clear, gloss: 0.3)
        }
        let buckle = Path(roundedRect: CGRect(x: 44, y: 71.2, width: 12, height: 9), cornerRadius: 1.8)
        CritterPaint.volume(ctx, buckle, light: gold.light, base: gold.base, shade: gold.shade, frame: f, gloss: 0.6)
        ctx.fill(Path(roundedRect: CGRect(x: 47, y: 73.6, width: 6, height: 4.2), cornerRadius: 0.8), with: .color(leather.base))

        // Arms: resting at the sides; the right one rings a little bell while listening.
        for side: CGFloat in [-1, 1] {
            let ringing = pose.working && side > 0
            let degrees = ringing ? -(148 + sin(t * 9) * 12) : Double(-side * (pose.sleeping ? 10 : 16))
            var arm = ctx
            arm.translateBy(x: 50 + side * 20, y: 60)
            arm.rotate(by: .degrees(degrees))
            CritterPaint.volume(arm, Path(roundedRect: CGRect(x: -5, y: -1, width: 10, height: 19), cornerRadius: 5),
                                light: coat.light, base: coat.base, shade: coat.shade, frame: f, gloss: 0.2)
            CritterPaint.volume(arm, Path(roundedRect: CGRect(x: -5.8, y: 14, width: 11.6, height: 5.2), cornerRadius: 2.6),
                                light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.2)
            CritterPaint.volume(arm, Path(ellipseIn: CGRect(x: -4.8, y: 18, width: 9.6, height: 8.4)),
                                light: mitten.light, base: mitten.base, shade: mitten.shade, frame: f, gloss: 0.4)
            if ringing {
                let a = degrees * .pi / 180
                let hand = CGPoint(x: 50 + side * 20 - 24 * CGFloat(sin(a)), y: 60 + 24 * CGFloat(cos(a)))
                var bell = ctx
                bell.translateBy(x: hand.x, y: hand.y - 2)
                bell.rotate(by: .degrees(sin(t * 9 + 1) * 22))
                var shape = Path()
                shape.move(to: CGPoint(x: -5, y: 8))
                shape.addQuadCurve(to: CGPoint(x: -3.2, y: 1.5), control: CGPoint(x: -4.6, y: 4.4))
                shape.addQuadCurve(to: CGPoint(x: 3.2, y: 1.5), control: CGPoint(x: 0, y: -2.6))
                shape.addQuadCurve(to: CGPoint(x: 5, y: 8), control: CGPoint(x: 4.6, y: 4.4))
                shape.closeSubpath()
                CritterPaint.volume(bell, shape, light: gold.light, base: gold.base, shade: gold.shade, frame: f, gloss: 0.6)
                bell.fill(Path(ellipseIn: CGRect(x: -1.6, y: 7, width: 3.2, height: 3.2)), with: .color(gold.shade))
            }
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 84), frame: f)
        }

        var head = ctx
        head.translateBy(x: 50, y: 58)
        head.rotate(by: .degrees(pose.sleeping ? 7 : (pose.working ? sin(t * 2) * 4 : sin(t * 0.55) * 2.5)))
        head.translateBy(x: -50, y: pose.sleeping ? -55 : -58)

        // Face, then the fluffy beard and moustache over the chin.
        CritterPaint.volume(head, Path(ellipseIn: CGRect(x: 36, y: 27, width: 28, height: 28)),
                            light: skin.light, base: skin.base, shade: skin.shade, frame: f, gloss: 0.3)
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 5.6 + look, y: 40.5)
            CritterPaint.eye(head, at: c, rx: 2.5, ry: 3.1, openness: f.eyeOpenness(offset: 2.2), frame: f, look: look * 0.3)
            CritterPaint.blush(head, at: CGPoint(x: 50 + side * 10.5, y: 45), rx: 3.2, ry: 2, frame: f, opacity: 0.6)
            var brow = Path()
            brow.move(to: CGPoint(x: c.x - side * 2.8, y: 37))
            brow.addQuadCurve(to: CGPoint(x: c.x + side * 3, y: 36.4), control: CGPoint(x: c.x, y: 35.2))
            head.stroke(brow, with: .color(.white), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
        var beard = Path()
        for (x, y, r) in [(36.5, 48.0, 7.0), (41.5, 55.5, 8.5), (50, 59, 9.5), (58.5, 55.5, 8.5), (63.5, 48, 7), (50, 52.5, 8)] as [(CGFloat, CGFloat, CGFloat)] {
            beard.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        CritterPaint.volume(head, beard, light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.3)
        if pose.working {
            let open = CGFloat(1.4 + abs(sin(t * 7)) * 1.8)
            head.fill(Path(ellipseIn: CGRect(x: 47.6, y: 51.2, width: 4.8, height: open)), with: .color(Color(red: 0.6, green: 0.12, blue: 0.16)))
        }
        for side: CGFloat in [-1, 1] {
            var stache = head
            stache.translateBy(x: 50 + side * 4.4, y: 49)
            stache.rotate(by: .degrees(Double(side) * -10))
            CritterPaint.volume(stache, Path(ellipseIn: CGRect(x: -5, y: -2.7, width: 10, height: 5.4)),
                                light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.3)
        }
        CritterPaint.volume(head, Path(ellipseIn: CGRect(x: 47, y: 43.2, width: 6, height: 5.4)),
                            light: Color(red: 1, green: 0.78, blue: 0.74), base: Color(red: 0.95, green: 0.52, blue: 0.5),
                            shade: Color(red: 0.74, green: 0.3, blue: 0.32), frame: f, gloss: 0.7)

        // Floppy hat with a bobbing pom-pom.
        let flop = CGFloat(sin(t * 1.6)) * 1.5
        let tip = CGPoint(x: 72 + flop, y: pose.sleeping ? 36 : 23 + flop * 0.6)
        var hat = Path()
        hat.move(to: CGPoint(x: 35.5, y: 33))
        hat.addQuadCurve(to: tip, control: CGPoint(x: 44, y: 6))
        hat.addQuadCurve(to: CGPoint(x: 64.5, y: 33), control: CGPoint(x: 62, y: 19))
        hat.closeSubpath()
        CritterPaint.volume(head, hat, light: coat.light, base: coat.base, shade: coat.shade, frame: f, gloss: 0.3)
        CritterPaint.volume(head, Path(roundedRect: CGRect(x: 33, y: 28.5, width: 34, height: 7.5), cornerRadius: 3.75),
                            light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.3)
        CritterPaint.volume(head, Path(ellipseIn: CGRect(x: tip.x - 4.4, y: tip.y - 4.4, width: 8.8, height: 8.8)),
                            light: fur.light, base: fur.base, shade: fur.shade, frame: f, gloss: 0.4)
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 27, y: 48), frame: f, color: coat.base)
        }
    }
}

// MARK: - Cây Thông Noel (Christmas tree)

enum ChristmasTreeArt {
    static let leaf = (light: Color(red: 0.56, green: 0.92, blue: 0.52), base: Color(red: 0.12, green: 0.6, blue: 0.3),
                       shade: Color(red: 0.03, green: 0.3, blue: 0.16))
    static let pot = (light: Color(red: 1, green: 0.55, blue: 0.5), base: Color(red: 0.84, green: 0.16, blue: 0.2),
                      shade: Color(red: 0.46, green: 0.04, blue: 0.08))
    static let gold = SantaArt.gold
    static let bulbs: [Color] = [Color(red: 1, green: 0.85, blue: 0.3), Color(red: 1, green: 0.35, blue: 0.4),
                                 Color(red: 0.4, green: 0.75, blue: 1), Color(red: 0.75, green: 1, blue: 0.5)]

    /// A rounded tier with a scalloped hem.
    static func tier(top: CGFloat, base: CGFloat, half: CGFloat) -> Path {
        var p = Path()
        let mid = top + (base - top) * 0.55
        p.move(to: CGPoint(x: 50, y: top))
        p.addQuadCurve(to: CGPoint(x: 50 - half, y: base), control: CGPoint(x: 50 - half * 0.42, y: mid))
        let scallops = 4
        let width = 2 * half / CGFloat(scallops)
        for i in 0..<scallops {
            let x0 = 50 - half + CGFloat(i) * width
            p.addQuadCurve(to: CGPoint(x: x0 + width, y: base), control: CGPoint(x: x0 + width / 2, y: base + 5))
        }
        p.addQuadCurve(to: CGPoint(x: 50, y: top), control: CGPoint(x: 50 + half * 0.42, y: mid))
        p.closeSubpath()
        return p
    }

    static func star(center c: CGPoint, outer: CGFloat, inner: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let r = i.isMultiple(of: 2) ? outer : inner
            let a = -Double.pi / 2 + Double(i) * .pi / 5
            let point = CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
            if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let hop = pose.walking ? CGFloat(abs(sin(t * 7))) * 3 : 0
        let look = pose.walking ? f.dir * 2 : CGFloat(sin(t * 0.45)) * 0.7
        let glow = pose.sleeping ? 0.2 : (pose.working ? 0.95 : 0.6)
        let twinkleSpeed = pose.working ? 6.0 : 2.0

        // Pot and trunk stay on the ground; the tree hops and sways above them.
        CritterPaint.volume(ctx, Path(CGRect(x: 45.5, y: 80, width: 9, height: 8)),
                            light: Color(red: 0.7, green: 0.48, blue: 0.3), base: Color(red: 0.48, green: 0.3, blue: 0.16),
                            shade: Color(red: 0.26, green: 0.14, blue: 0.06), frame: f, gloss: 0)
        var potPath = Path()
        potPath.move(to: CGPoint(x: 37.5, y: 87))
        potPath.addLine(to: CGPoint(x: 62.5, y: 87))
        potPath.addLine(to: CGPoint(x: 59.5, y: 98))
        potPath.addQuadCurve(to: CGPoint(x: 40.5, y: 98), control: CGPoint(x: 50, y: 100.5))
        potPath.closeSubpath()
        CritterPaint.volume(ctx, potPath, light: pot.light, base: pot.base, shade: pot.shade, frame: f, gloss: 0.3)
        CritterPaint.volume(ctx, Path(roundedRect: CGRect(x: 35, y: 84, width: 30, height: 5.5), cornerRadius: 2.2),
                            light: gold.light, base: gold.base, shade: gold.shade, frame: f, gloss: 0.5)
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 74, y: 90), frame: f)
        }

        var tree = ctx
        tree.translateBy(x: 50, y: 86 - hop)
        tree.rotate(by: .degrees(pose.walking ? Double(f.dir) * 4 : sin(t * 1.2) * 2))
        tree.translateBy(x: -50, y: -86)

        let bottom = tier(top: 40, base: 82, half: 31)
        let middle = tier(top: 25, base: 63, half: 25)
        let top = tier(top: 12, base: 44, half: 18)
        for (path, gloss) in [(bottom, 0.25), (middle, 0.3), (top, 0.35)] {
            CritterPaint.volume(tree, path, light: leaf.light, base: leaf.base, shade: leaf.shade, frame: f, gloss: gloss)
        }

        // Gold garlands draped over the upper tiers.
        for (path, from, to, sag) in [(middle, CGPoint(x: 30, y: 50), CGPoint(x: 70, y: 55), CGFloat(60)),
                                      (top, CGPoint(x: 37, y: 31), CGPoint(x: 63, y: 35), CGFloat(40))] {
            tree.drawLayer { layer in
                layer.clip(to: path)
                var garland = Path()
                garland.move(to: from)
                garland.addQuadCurve(to: to, control: CGPoint(x: 50, y: sag))
                layer.stroke(garland, with: .color(gold.shade.opacity(0.5)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                layer.stroke(garland, with: .color(gold.base), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [2.2, 1.2]))
            }
        }

        // Baubles around the face.
        let baubles: [(CGFloat, CGFloat, Color, Color)] = [
            (37, 57, Color(red: 1, green: 0.45, blue: 0.48), Color(red: 0.75, green: 0.08, blue: 0.16)),
            (61, 46, gold.base, gold.shade),
            (45, 37, Color(red: 0.45, green: 0.72, blue: 1), Color(red: 0.12, green: 0.32, blue: 0.82)),
            (26.5, 79, gold.base, gold.shade),
            (73.5, 79, Color(red: 1, green: 0.55, blue: 0.82), Color(red: 0.78, green: 0.2, blue: 0.5)),
            (56, 24, Color(red: 1, green: 0.45, blue: 0.48), Color(red: 0.75, green: 0.08, blue: 0.16)),
        ]
        for (x, y, base, shade) in baubles {
            CritterPaint.volume(tree, Path(ellipseIn: CGRect(x: x - 3.2, y: y - 3.2, width: 6.4, height: 6.4)),
                                light: .white, base: base, shade: shade, frame: f, gloss: 0.7)
        }

        // Twinkling lights along the hems.
        let lights: [CGPoint] = [
            CGPoint(x: 24, y: 70), CGPoint(x: 31, y: 84), CGPoint(x: 69, y: 84), CGPoint(x: 76, y: 70),
            CGPoint(x: 29, y: 63), CGPoint(x: 41, y: 66), CGPoint(x: 59, y: 66), CGPoint(x: 71, y: 63),
            CGPoint(x: 34, y: 44), CGPoint(x: 66, y: 44), CGPoint(x: 52, y: 47), CGPoint(x: 40, y: 27),
        ]
        for (i, p) in lights.enumerated() {
            let color = bulbs[i % bulbs.count]
            let on = (pose.sleeping ? 0.25 : 0.35) + (pose.sleeping ? 0.15 : 0.65) * (0.5 + 0.5 * sin(t * twinkleSpeed + Double(i) * 1.7))
            tree.drawLayer { layer in
                layer.addFilter(f.blur(1.4))
                layer.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(color.opacity(on * 0.8)))
            }
            tree.fill(Path(ellipseIn: CGRect(x: p.x - 1.4, y: p.y - 1.4, width: 2.8, height: 2.8)), with: .color(color.opacity(0.45 + on * 0.55)))
        }

        // Glowing star on top.
        var crown = tree
        crown.translateBy(x: 50, y: 11)
        crown.rotate(by: .degrees(sin(t * 1.3) * 6))
        crown.drawLayer { layer in
            layer.addFilter(f.blur(3))
            layer.fill(Path(ellipseIn: CGRect(x: -10, y: -10, width: 20, height: 20)), with: .color(gold.light.opacity(glow)))
        }
        CritterPaint.volume(crown, star(center: .zero, outer: 8, inner: 3.6),
                            light: gold.light, base: gold.base, shade: gold.shade, frame: f, gloss: 0.6)

        // Face on the lowest tier.
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 6 + look, y: 72.5)
            CritterPaint.eye(tree, at: c, rx: 2.8, ry: 3.4, openness: f.eyeOpenness(offset: 1.1), frame: f, look: look * 0.3)
            CritterPaint.blush(tree, at: CGPoint(x: c.x + side * 4.6, y: 77), rx: 2.8, ry: 1.6, frame: f, opacity: 0.6)
        }
        if pose.working {
            let open = CGFloat(1.2 + abs(sin(t * 7)) * 1.8)
            tree.fill(Path(ellipseIn: CGRect(x: 48 + look, y: 77, width: 4, height: open)), with: .color(Color(red: 0.55, green: 0.1, blue: 0.16)))
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 82, y: 66), frame: f, color: gold.base)
        } else {
            CritterPaint.smile(tree, at: CGPoint(x: 50 + look, y: 77.5), width: 4.6)
        }
    }
}

// MARK: - Người Tuyết (snowman)

enum SnowmanArt {
    static let snow = (light: Color.white, base: Color(red: 0.95, green: 0.97, blue: 1), shade: Color(red: 0.62, green: 0.72, blue: 0.88))
    static let coal = (light: Color(white: 0.5), base: Color(red: 0.13, green: 0.14, blue: 0.19), shade: Color.black)
    static let carrot = (light: Color(red: 1, green: 0.8, blue: 0.48), base: Color(red: 0.98, green: 0.52, blue: 0.14),
                         shade: Color(red: 0.72, green: 0.28, blue: 0.05))
    static let scarf = SantaArt.coat
    static let stick = Color(red: 0.45, green: 0.28, blue: 0.16)
    static let flake = Color(red: 0.55, green: 0.75, blue: 1)

    static func draw(_ ctx: inout GraphicsContext, _ f: CritterFrame) {
        let pose = f.pose
        let t = f.t
        let hop = pose.walking ? CGFloat(abs(sin(t * 7))) * 2.5 : 0
        let breathe = CGFloat(1 + 0.02 * sin(t * (pose.sleeping ? 1.3 : 2.2)))
        let look = pose.walking ? f.dir * 2 : CGFloat(sin(t * 0.45)) * 0.7

        // A few snowflakes drifting behind.
        for i in 0..<5 {
            let fall = (t * 6 + Double(i) * 23).truncatingRemainder(dividingBy: 90)
            let p = CGPoint(x: CGFloat([14, 84, 22, 78, 90][i]) + CGFloat(sin(t + Double(i))) * 2, y: CGFloat(8 + fall))
            var star = Path()
            for k in 0..<3 {
                let a = Double(k) * .pi / 3
                star.move(to: CGPoint(x: p.x - CGFloat(cos(a)) * 2, y: p.y - CGFloat(sin(a)) * 2))
                star.addLine(to: CGPoint(x: p.x + CGFloat(cos(a)) * 2, y: p.y + CGFloat(sin(a)) * 2))
            }
            ctx.stroke(star, with: .color(flake.opacity(0.8)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
        }
        ctx.translateBy(x: 0, y: -hop)

        // Stick arms tucked into the body; the right one waves while listening.
        for side: CGFloat in [-1, 1] {
            var arm = ctx
            arm.translateBy(x: 50 + side * 21, y: 72)
            let wave = pose.working && side > 0 ? 30 + sin(t * 8) * 16 : (pose.sleeping ? 12 : sin(t * 1.1 + Double(side)) * 3)
            arm.rotate(by: .degrees(Double(side) * -wave))
            var branch = Path()
            branch.move(to: .zero)
            branch.addLine(to: CGPoint(x: side * 17, y: -12))
            branch.move(to: CGPoint(x: side * 11, y: -7.8))
            branch.addLine(to: CGPoint(x: side * 13.5, y: -14))
            branch.move(to: CGPoint(x: side * 15, y: -10.6))
            branch.addLine(to: CGPoint(x: side * 20, y: -11))
            arm.stroke(branch, with: .color(stick), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }

        // Body snowball with coal buttons.
        let body = Path(ellipseIn: CGRect(x: 50 - 25 * breathe, y: 60, width: 50 * breathe, height: 40))
        CritterPaint.volume(ctx, body, light: snow.light, base: snow.base, shade: snow.shade, frame: f,
                            bounce: Color(red: 0.7, green: 0.85, blue: 1).opacity(0.6))
        for y: CGFloat in [71, 79.5, 88] {
            CritterPaint.volume(ctx, Path(ellipseIn: CGRect(x: 48, y: y - 2, width: 4, height: 4)),
                                light: coal.light, base: coal.base, shade: coal.shade, frame: f, gloss: 0.6)
        }
        if !pose.working && !pose.sleeping {
            CritterPaint.prop(ctx, for: pose.activity, at: CGPoint(x: 50, y: 84), frame: f)
        }

        var head = ctx
        head.translateBy(x: 50, y: 62)
        head.rotate(by: .degrees(pose.sleeping ? 8 : (pose.working ? sin(t * 2) * 5 : sin(t * 0.55) * 3)))
        head.translateBy(x: -50, y: pose.sleeping ? -60 : -62)

        CritterPaint.volume(head, Path(ellipseIn: CGRect(x: 32, y: 27, width: 36, height: 35)),
                            light: snow.light, base: snow.base, shade: snow.shade, frame: f,
                            bounce: Color(red: 0.7, green: 0.85, blue: 1).opacity(0.6), gloss: 0.45)
        for side: CGFloat in [-1, 1] {
            let c = CGPoint(x: 50 + side * 6.5 + look, y: 41.5)
            CritterPaint.eye(head, at: c, rx: 2.8, ry: 3.4, openness: f.eyeOpenness(offset: 0.7), frame: f, look: look * 0.3)
            CritterPaint.blush(head, at: CGPoint(x: 50 + side * 11, y: 48), rx: 3.2, ry: 1.8, frame: f, opacity: 0.6)
        }
        // Carrot nose, pointing the way it walks.
        let noseDir: CGFloat = pose.walking ? f.dir : 1
        var nose = Path()
        nose.move(to: CGPoint(x: 50 + look, y: 45))
        nose.addLine(to: CGPoint(x: 50 + look + noseDir * 12, y: 48.6))
        nose.addLine(to: CGPoint(x: 50 + look, y: 49.4))
        nose.closeSubpath()
        CritterPaint.volume(head, nose, light: carrot.light, base: carrot.base, shade: carrot.shade, frame: f, gloss: 0.4)
        for k in [3.5, 6.5] as [CGFloat] {
            head.stroke(Path { $0.move(to: CGPoint(x: 50 + look + noseDir * k, y: 45.9)); $0.addLine(to: CGPoint(x: 50 + look + noseDir * (k + 0.6), y: 47.6)) },
                        with: .color(carrot.shade.opacity(0.7)), lineWidth: 0.5)
        }
        if pose.working {
            let open = CGFloat(1.4 + abs(sin(t * 7)) * 1.8)
            head.fill(Path(ellipseIn: CGRect(x: 47.6 + look, y: 52.4, width: 4.8, height: open)), with: .color(coal.base))
        } else {
            for k in -2...2 {
                let x = 50 + look + CGFloat(k) * 2.5
                let y = 53 + (4 - CGFloat(k * k)) * 0.38
                head.fill(Path(ellipseIn: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)), with: .color(coal.base))
            }
        }

        // Striped scarf with a hanging end.
        var wrap = Path()
        wrap.move(to: CGPoint(x: 34, y: 57))
        wrap.addQuadCurve(to: CGPoint(x: 66, y: 57), control: CGPoint(x: 50, y: 64))
        wrap.addLine(to: CGPoint(x: 65, y: 62.5))
        wrap.addQuadCurve(to: CGPoint(x: 35, y: 62.5), control: CGPoint(x: 50, y: 70))
        wrap.closeSubpath()
        var tail = ctx
        tail.translateBy(x: 39, y: 62)
        tail.rotate(by: .degrees(10 + sin(t * (pose.walking ? 8 : 2)) * 6))
        let end = Path(roundedRect: CGRect(x: -3, y: 0, width: 6.4, height: 14), cornerRadius: 1.8)
        CritterPaint.volume(tail, end, light: scarf.light, base: scarf.base, shade: scarf.shade, frame: f, gloss: 0.2)
        tail.drawLayer { layer in
            layer.clip(to: end)
            for y: CGFloat in [3.5, 8] { layer.fill(Path(CGRect(x: -3, y: y, width: 6.4, height: 2)), with: .color(.white.opacity(0.9))) }
        }
        CritterPaint.volume(head, wrap, light: scarf.light, base: scarf.base, shade: scarf.shade, frame: f, gloss: 0.3)
        head.drawLayer { layer in
            layer.clip(to: wrap)
            for x: CGFloat in [41, 50, 59] {
                layer.fill(Path(CGRect(x: x - 1.2, y: 54, width: 2.4, height: 18)), with: .color(.white.opacity(0.85)))
            }
        }

        // Tilted top hat with a red band and holly.
        var hat = head
        hat.translateBy(x: 50, y: 29.5)
        hat.rotate(by: .degrees(pose.sleeping ? -16 : -8 + sin(t * 0.9) * 2))
        CritterPaint.volume(hat, Path(ellipseIn: CGRect(x: -17, y: -2.6, width: 34, height: 5.2)),
                            light: coal.light, base: coal.base, shade: coal.shade, frame: f, gloss: 0.3)
        let crown = Path(roundedRect: CGRect(x: -11, y: -19, width: 22, height: 19), cornerRadius: 2.5)
        CritterPaint.volume(hat, crown, light: coal.light, base: coal.base, shade: coal.shade, frame: f, gloss: 0.35)
        hat.drawLayer { layer in
            layer.clip(to: crown)
            layer.fill(Path(CGRect(x: -11, y: -6, width: 22, height: 4)), with: .color(scarf.base))
        }
        for (dx, angle) in [(5.0, -30.0), (9.0, 25.0)] as [(CGFloat, Double)] {
            var holly = hat
            holly.translateBy(x: dx, y: -4)
            holly.rotate(by: .degrees(angle))
            holly.fill(Path(ellipseIn: CGRect(x: -3.2, y: -1.4, width: 6.4, height: 2.8)), with: .color(Color(red: 0.12, green: 0.6, blue: 0.3)))
        }
        for (dx, dy) in [(6.4, -4.6), (7.8, -3.0)] as [(CGFloat, CGFloat)] {
            hat.fill(Path(ellipseIn: CGRect(x: dx - 1.3, y: dy - 1.3, width: 2.6, height: 2.6)), with: .color(Color(red: 0.92, green: 0.12, blue: 0.2)))
        }
        if pose.working {
            CritterPaint.soundArcs(ctx, from: CGPoint(x: 72, y: 50), frame: f, color: flake)
        }
    }
}
