import AppKit
import CoreImage
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What a retoucher measures before touching a photo: levels, a neutral reference, skin,
/// foliage, sky and noise. Values are 0…1 sRGB unless noted.
struct GradeMeasure: Equatable {
    /// Luma at the 0.5th, 2nd, 50th, 98th and 99.5th percentiles.
    var lowEnd = 0.0, low = 0.0, median = 0.5, high = 1.0, highEnd = 1.0
    /// Share of pixels at pure white / pure black.
    var clippedHigh = 0.0, clippedLow = 0.0
    /// Average colour of near-grey and near-white pixels, when there are enough of them.
    var neutral: RGB?
    var neutralShare = 0.0
    /// Average skin colour inside the face boxes.
    var skin: RGB?
    /// Shares of the photo that are foliage green and clear blue.
    var foliage = 0.0, blue = 0.0
    /// Average fine-grain deviation in flat dark areas (higher is noisier).
    var noise = 0.0
    var meanSaturation = 0.3
    /// Share of very saturated pixels.
    var oversaturated = 0.0

    struct RGB: Equatable {
        var r: Double, g: Double, b: Double
        /// Hue in degrees and HSV saturation.
        var hue: Double { GradeMeasure.hue(r, g, b) }
        var saturation: Double { let m = max(r, g, b); return m > 0 ? (m - min(r, g, b)) / m : 0 }
        /// How far from grey (0 = neutral).
        var chroma: Double { max(r, g, b) - min(r, g, b) }
        /// Rec. 709 relative luminance (0…1).
        var luma: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    }

    static func hue(_ r: Double, _ g: Double, _ b: Double) -> Double {
        let maxV = max(r, g, b), minV = min(r, g, b), d = maxV - minV
        guard d > 0.0001 else { return 0 }
        var h: Double
        if maxV == r { h = (g - b) / d } else if maxV == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }

    static func measure(_ image: CGImage, faces: [CGRect]) -> GradeMeasure {
        var m = GradeMeasure()
        guard let p = Pixels(ImageRenderPipeline.downscaled(image, maxSide: 384)) else { return m }
        let w = p.width, h = p.height, totalPixels = w * h, count = Double(totalPixels)
        guard totalPixels > 0 else { return m }
        var lumas = [Double](repeating: 0, count: totalPixels)
        var hist = [Int](repeating: 0, count: 1024)
        var clippedHi = 0, clippedLo = 0
        var neutralSum = (0.0, 0.0, 0.0), neutralCount = 0.0
        var p6Sum = (0.0, 0.0, 0.0), p6Count = 0.0
        var foliage = 0.0, blue = 0.0, sat = 0.0, oversat = 0.0
        for y in 0..<h {
            for x in 0..<w {
                let (r, g, b) = p.rgb(x, y)
                let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                lumas[y * w + x] = l
                let bin = min(1023, max(0, Int(l * 1023.0 + 0.5)))
                hist[bin] += 1
                if l > 0.985 { clippedHi += 1 }
                if l < 0.01 { clippedLo += 1 }
                let maxV = max(r, g, b), s = maxV > 0 ? (maxV - min(r, g, b)) / maxV : 0
                sat += s
                if s > 0.9, l > 0.1 { oversat += 1 }
                // Near-grey mid tones and near-white highlights: the white-balance reference.
                if (0.2...0.95).contains(l), maxV - min(r, g, b) < 0.1 + l * 0.06 {
                    neutralSum.0 += r; neutralSum.1 += g; neutralSum.2 += b; neutralCount += 1
                }
                // Shades-of-Grey (Minkowski p=6) illuminant accumulator on non-clipped mid/high pixels.
                if (0.12...0.94).contains(l), s < 0.65 {
                    let r2 = r * r, g2 = g * g, b2 = b * b
                    p6Sum.0 += r2 * r2 * r2; p6Sum.1 += g2 * g2 * g2; p6Sum.2 += b2 * b2 * b2
                    p6Count += 1
                }
                if s > 0.2, l > 0.08 {
                    let hue = Self.hue(r, g, b)
                    if (65...160).contains(hue) { foliage += 1 }
                    if (190...240).contains(hue), y < h * 2 / 3 { blue += 1 }
                }
            }
        }
        func percentile(_ q: Double) -> Double {
            let target = min(totalPixels - 1, max(0, Int(q * Double(totalPixels - 1))))
            var acc = 0
            for bin in 0..<1024 {
                acc += hist[bin]
                if acc > target { return Double(bin) / 1023.0 }
            }
            return 1.0
        }
        m.lowEnd = percentile(0.005); m.low = percentile(0.02); m.median = percentile(0.5)
        m.high = percentile(0.98); m.highEnd = percentile(0.995)
        m.clippedHigh = Double(clippedHi) / count
        m.clippedLow = Double(clippedLo) / count
        m.neutralShare = neutralCount / count
        if m.neutralShare > 0.015 {
            m.neutral = RGB(r: neutralSum.0 / neutralCount, g: neutralSum.1 / neutralCount, b: neutralSum.2 / neutralCount)
        } else if p6Count > count * 0.08 {
            let rEst = pow(p6Sum.0 / p6Count, 1.0 / 6.0)
            let gEst = pow(p6Sum.1 / p6Count, 1.0 / 6.0)
            let bEst = pow(p6Sum.2 / p6Count, 1.0 / 6.0)
            if max(rEst, gEst, bEst) - min(rEst, gEst, bEst) < 0.22 {
                m.neutral = RGB(r: rEst, g: gEst, b: bEst)
                m.neutralShare = 0.01
            }
        }
        m.foliage = foliage / count
        m.blue = blue / count
        m.meanSaturation = sat / count
        m.oversaturated = oversat / count
        m.skin = skin(p, faces: faces)
        m.noise = noise(lumas, w, h)
        return m
    }

    /// Average of skin-like pixels in the middle of each face box.
    private static func skin(_ p: Pixels, faces: [CGRect]) -> RGB? {
        var sum = (0.0, 0.0, 0.0), n = 0.0
        for face in faces {
            let inner = face.insetBy(dx: face.width * 0.2, dy: face.height * 0.15)
            let x0 = max(0, Int(inner.minX * Double(p.width))), x1 = min(p.width, Int(inner.maxX * Double(p.width)))
            let y0 = max(0, Int(inner.minY * Double(p.height))), y1 = min(p.height, Int(inner.maxY * Double(p.height)))
            guard x1 > x0, y1 > y0 else { continue }
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let (r, g, b) = p.rgb(x, y)
                    // Skin is red ≥ green ≥ blue-ish and neither black nor blown out.
                    guard r > 0.15, r < 0.98, r >= g * 0.95, g >= b * 0.85 else { continue }
                    sum.0 += r; sum.1 += g; sum.2 += b; n += 1
                }
            }
        }
        return n > 20 ? RGB(r: sum.0 / n, g: sum.1 / n, b: sum.2 / n) : nil
    }

    /// Grain left after a 3×3 blur, averaged over flat darker areas (where noise shows).
    private static func noise(_ l: [Double], _ w: Int, _ h: Int) -> Double {
        guard w > 4, h > 4 else { return 0 }
        var total = 0.0, n = 0.0
        for y in stride(from: 1, to: h - 1, by: 2) {
            for x in stride(from: 1, to: w - 1, by: 2) {
                let c = l[y * w + x]
                guard c < 0.45 else { continue }
                var mean = 0.0, lo = 1.0, hi = 0.0
                for dy in -1...1 { for dx in -1...1 { let v = l[(y + dy) * w + x + dx]; mean += v; lo = min(lo, v); hi = max(hi, v) } }
                mean /= 9
                guard hi - lo < 0.12 else { continue }   // an edge, not grain
                total += abs(c - mean); n += 1
            }
        }
        return n > 50 ? total / n : 0
    }
}

/// A finished look, applied after the corrections.
enum GradeStyle: String, CaseIterable, Identifiable {
    case natural, clean, cinematic, warm
    var id: String { rawValue }

    var title: String {
        switch self {
        case .natural: return "Tự nhiên"
        case .clean: return "Trong trẻo"
        case .cinematic: return "Điện ảnh"
        case .warm: return "Ấm áp"
        }
    }

    var shortTitle: String {
        switch self {
        case .natural: return "Gốc"
        case .clean: return "Trong"
        case .cinematic: return "Phim"
        case .warm: return "Ấm"
        }
    }

    var icon: String {
        switch self {
        case .natural: return "leaf.fill"
        case .clean: return "sparkles"
        case .cinematic: return "film"
        case .warm: return "sun.max.fill"
        }
    }

    var hint: String {
        switch self {
        case .natural: return "Chỉ sửa sáng, màu, da, chi tiết như thật"
        case .clean: return "Sáng, thoáng, màu tươi nhẹ"
        case .cinematic: return "Tương phản sâu, vùng tối ngả xanh, da ấm"
        case .warm: return "Nắng vàng, mềm, hơi phai"
        }
    }
}

/// "Chỉnh thông minh" the way a retoucher works: correct from measurements (white balance,
/// levels, contrast curve, skin, greens, sky, noise, detail), then grade in a few looks, render
/// each small, score them and keep the best. Apple Intelligence only names the photo and
/// says which look suits it; every number comes from the measurements.
enum ProGrade {
    // MARK: Corrections

    /// Temperature and tint that make the neutral reference grey and keep skin at a natural
    /// hue, or nil when the photo is already balanced.
    static func whiteBalance(_ m: GradeMeasure, warmScene: Bool) -> (temperature: Double, tint: Double)? {
        guard m.neutral != nil || m.skin != nil else { return nil }
        func cost(_ t: Double, _ n: Double) -> Double {
            var a = PhotoAdjust(); a.temperature = t; a.tint = n
            var c = 0.0
            if let neutral = m.neutral, let out = corrected(neutral, a) {
                c += hypot(out.r - out.g, out.b - out.g) / max(out.g, 0.05)
            }
            if let skin = m.skin, let out = corrected(skin, a) {
                // Healthy skin sits around 15–30°; beyond that it reads red or yellow-green.
                let hue = out.hue > 180 ? out.hue - 360 : out.hue
                c += max(0, abs(hue - 22) - 8) / 60 * (m.neutral == nil ? 1 : 0.5)
            }
            return c + (abs(t) / 400 + abs(n) / 400)   // prefer the smallest change that works
        }
        var best = (t: 0.0, n: 0.0, c: cost(0, 0))
        let start = best.c
        for t in stride(from: -48.0, through: 48, by: 8) {
            for n in stride(from: -24.0, through: 24, by: 6) {
                let c = cost(t, n)
                if c < best.c { best = (t, n, c) }
            }
        }
        let coarse = best
        for t in stride(from: coarse.t - 6, through: coarse.t + 6, by: 2) {
            for n in stride(from: coarse.n - 4, through: coarse.n + 4, by: 2) {
                let c = cost(t, n)
                if c < best.c { best = (t, n, c) }
            }
        }
        guard start - best.c > 0.02 else { return nil }
        // Sunsets, candle light and night scenes are warm on purpose: correct only part of it.
        let keep = warmScene ? 0.35 : 0.85
        let t = (best.t * keep).rounded(), n = (best.n * keep).rounded()
        return abs(t) < 3 && abs(n) < 3 ? nil : (t, n)
    }

    /// One colour through the app's own temperature/tint filter.
    static func corrected(_ c: GradeMeasure.RGB, _ a: PhotoAdjust) -> GradeMeasure.RGB? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let input = CIImage(color: CIColor(red: c.r, green: c.g, blue: c.b, alpha: 1, colorSpace: space)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        let out = PhotoProcessor.apply(a, to: input)
        var px = [Float](repeating: 0, count: 4)
        context.render(out, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: space)
        return GradeMeasure.RGB(r: Double(px[0]), g: Double(px[1]), b: Double(px[2]))
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Black and white points (and highlight recovery) from the histogram.
    static func levels(_ m: GradeMeasure, lowKey: Bool) -> PhotoAdjust? {
        var a = PhotoAdjust()
        // The darkest tones should reach near black; a grey floor looks flat.
        if m.lowEnd > 0.05 { a.blacks = -min(0.8, (m.lowEnd - 0.02) / 0.12) }
        // Highlights that stop short of white look dull, unless the photo is dark on purpose.
        if !lowKey, m.highEnd < 0.9, m.clippedHigh < 0.002 { a.whites = min(0.7, (0.97 - m.highEnd) / 0.12) }
        if m.clippedHigh > 0.004 { a.highlights = -min(0.6, 0.15 + m.clippedHigh * 12) }
        if m.clippedLow > 0.03, !lowKey { a.shadows = min(0.3, m.clippedLow * 3) }
        a.blacks = (a.blacks * 100).rounded() / 100; a.whites = (a.whites * 100).rounded() / 100
        a.highlights = (a.highlights * 100).rounded() / 100; a.shadows = (a.shadows * 100).rounded() / 100
        return a.isNeutral ? nil : a
    }

    /// A gentle S-curve, stronger for flat photos, protecting highlights when near clipping
    /// and lifting midtones on underexposed non-low-key frames.
    static func contrastCurve(_ m: GradeMeasure, lowKey: Bool = false, extra: Double = 0) -> ToneCurves {
        let spread = m.high - m.low
        let d = min(0.06, max(0.01, (0.75 - spread) * 0.12)) + extra
        let hiLift = m.clippedHigh > 0.005 ? d * 0.40 : (m.high > 0.93 ? d * 0.65 : d)
        let midLift = (!lowKey && m.median < 0.44) ? min(0.035, (0.45 - m.median) * 0.18) : 0
        var c = ToneCurves()
        c.rgb = [0, 0.25 - d + midLift * 0.5, 0.5 + midLift, 0.75 + hiLift, 1]
        return c
    }

    private static func bands(_ change: [HSLColor: HSLBand]) -> [HSLBand] {
        HSLColor.allCases.map { change[$0] ?? HSLBand() }
    }

    // MARK: Plan

    /// Steps shared by every look: the corrections a retoucher always makes.
    static func corrections(_ m: GradeMeasure, insights i: PhotoInsights, shadows s: ShadowAnalysis) -> [SmartEditStep] {
        var steps: [SmartEditStep] = []
        let night = i.scenes.contains(.night), lowKey = s.lowKey || night
        let warmScene = i.scenes.contains(.sunset) || night || i.scenes.contains(.food)

        if let wb = whiteBalance(m, warmScene: warmScene) {
            var a = PhotoAdjust(); a.temperature = wb.temperature; a.tint = wb.tint
            let by = m.neutral != nil ? (m.skin != nil ? "vùng xám và màu da" : "vùng xám trung tính") : "màu da"
            steps.append(SmartEditStep(id: "wb", title: "Cân bằng trắng", reason: "Theo \(by)", adjust: a))
        }
        if let levels = levels(m, lowKey: lowKey) {
            steps.append(SmartEditStep(id: "levels", title: "Điểm đen, điểm trắng", reason: levels.highlights < 0 ? "Cứu chi tiết vùng cháy sáng" : "Theo biểu đồ sáng", adjust: levels))
        }
        steps.append(SmartEditStep(id: "curve", title: "Đường cong tương phản", reason: "Chữ S nhẹ cho khối và chiều sâu", curves: contrastCurve(m, lowKey: lowKey)))

        if let skin = m.skin {
            var orange = HSLBand(), red = HSLBand()
            if skin.saturation > 0.55 { orange.saturation = -0.15; red.saturation = -0.1 }
            else if skin.saturation < 0.22 { orange.saturation = 0.1 }
            // Lift skin lightness adaptively based on actual measured face skin luminance.
            orange.lightness = skin.luma < 0.42 ? 0.12 : (skin.luma > 0.68 ? 0.02 : 0.07)
            let hue = skin.hue > 180 ? skin.hue - 360 : skin.hue
            if hue < 14 { orange.hue = 0.15; red.hue = 0.1 }       // too pink/red → towards golden
            steps.append(SmartEditStep(id: "skin", title: "Màu da tự nhiên", reason: "Đo trên \(i.faces.count) khuôn mặt",
                                       hsl: bands([.orange: orange, .red: red])))
        }
        if m.foliage > 0.06 {
            steps.append(SmartEditStep(id: "greens", title: "Lá cây dịu, có chiều sâu", reason: "Cây xanh chiếm \(Int(m.foliage * 100))% ảnh",
                                       hsl: bands([.green: HSLBand(hue: -0.1, saturation: -0.1, lightness: 0.05),
                                                   .yellow: HSLBand(hue: 0, saturation: -0.05, lightness: 0.05)])))
        }
        if m.blue > 0.06, !i.hasSky || m.blue > 0.15 {
            steps.append(SmartEditStep(id: "blues", title: "Xanh trời, nước sâu hơn", reason: "Mảng xanh lam chiếm \(Int(m.blue * 100))%",
                                       hsl: bands([.blue: HSLBand(hue: 0, saturation: 0.1, lightness: -0.12),
                                                   .aqua: HSLBand(hue: 0, saturation: 0.05, lightness: -0.05)])))
        }
        if i.scenes.contains(.food), m.skin == nil {
            var foodAdjust = PhotoAdjust(); foodAdjust.vibrance = 0.12
            steps.append(SmartEditStep(id: "food", title: "Màu món ăn tươi ngon", reason: "Tôn sắc ấm và độ tương phản món ăn",
                                       adjust: foodAdjust,
                                       hsl: bands([.orange: HSLBand(hue: 0, saturation: 0.12, lightness: 0.04),
                                                   .red: HSLBand(hue: 0.03, saturation: 0.10, lightness: 0.03),
                                                   .yellow: HSLBand(hue: -0.04, saturation: 0.08, lightness: 0.03)])))
        } else if i.scenes.contains(.sunset) {
            steps.append(SmartEditStep(id: "sunset", title: "Giữ rực ánh hoàng hôn", reason: "Làm giàu dải màu cam, vàng và tím chiều tà",
                                       hsl: bands([.orange: HSLBand(hue: -0.03, saturation: 0.14, lightness: 0.02),
                                                   .yellow: HSLBand(hue: -0.06, saturation: 0.10, lightness: 0),
                                                   .magenta: HSLBand(hue: 0, saturation: 0.08, lightness: 0)])))
        }
        var detail = PhotoAdjust()
        let noisy = m.noise > 0.012 || (night && m.noise > 0.006)
        if noisy { detail.noiseReduction = min(0.7, 0.2 + m.noise * 25) }
        detail.sharpness = noisy ? 0.12 : (i.faces.isEmpty ? 0.25 : 0.15)
        if i.faces.isEmpty, !noisy { detail.clarity = 0.12 }
        steps.append(SmartEditStep(id: "detail", title: noisy ? "Giảm nhiễu, làm nét nhẹ" : "Làm nét chi tiết",
                                   reason: noisy ? "Ảnh có hạt nhiễu ở vùng tối" : (i.faces.isEmpty ? "Tăng khối cho chi tiết" : "Nét vừa phải để giữ da mịn"),
                                   adjust: detail))
        return steps
    }

    /// The look itself, as one switchable step.
    static func styleStep(_ style: GradeStyle, measure m: GradeMeasure, portrait: Bool) -> SmartEditStep? {
        var a = PhotoAdjust()
        var curves = ToneCurves()
        var change: [HSLColor: HSLBand] = [:]
        switch style {
        case .natural:
            return nil
        case .clean:
            a.exposure = m.median < 0.45 ? 0.15 : 0.05; a.highlights = -0.15; a.contrast = -0.05
            a.vibrance = 0.18; a.temperature = -3
            curves.rgb = [0.0, 0.27, 0.52, 0.76, 1]
            change[.blue] = HSLBand(hue: 0, saturation: 0.08, lightness: 0)
        case .cinematic:
            a.saturation = -0.08; a.vignette = 0.18
            curves.rgb = [0.03, 0.22, 0.5, 0.78, 0.98]
            // Teal shadows, warm highlights.
            curves.red = [0, 0.235, 0.5, 0.765, 1]
            curves.blue = [0.05, 0.27, 0.5, 0.73, 0.96]
            change[.green] = HSLBand(hue: 0.15, saturation: -0.25, lightness: -0.05)
            change[.orange] = HSLBand(hue: 0, saturation: portrait ? 0.05 : 0.1, lightness: 0)
            change[.aqua] = HSLBand(hue: 0, saturation: 0.1, lightness: 0)
        case .warm:
            a.temperature = 12; a.tint = 3; a.vibrance = 0.08; a.highlights = -0.1
            curves.rgb = [0.035, 0.26, 0.5, 0.75, 0.98]
            change[.orange] = HSLBand(hue: 0, saturation: 0.1, lightness: 0.03)
            change[.yellow] = HSLBand(hue: -0.05, saturation: 0.08, lightness: 0)
            change[.blue] = HSLBand(hue: 0, saturation: -0.12, lightness: 0)
        }
        return SmartEditStep(id: "style", title: "Phong cách \(style.title)", reason: style.hint, adjust: a,
                             hsl: bands(change), curves: curves)
    }

    /// Plans corrections plus every look, keeps the best-scoring one and the rest to switch to.
    static func plan(image: CGImage, maskKey: String, insights: PhotoInsights, shadows: ShadowAnalysis,
                     measure precomputed: GradeMeasure? = nil, rules: SmartEditState,
                     preferred: GradeStyle?, deepStudio: Bool = false) -> SmartEditState {
        let measure = precomputed ?? GradeMeasure.measure(image, faces: insights.faces)
        let base = merged(rules: rules, corrections: corrections(measure, insights: insights, shadows: shadows))
        let document = insights.scenes.contains(.document)
        let styles: [GradeStyle] = document ? [.natural] : GradeStyle.allCases
        let candidates: [SmartEditState] = styles.map { style in
            var state = base
            state.style = style.rawValue
            if let step = styleStep(style, measure: measure, portrait: !insights.faces.isEmpty) { state.steps.append(step) }
            return state
        }
        return choose(candidates, image: image, maskKey: maskKey, faces: insights.faces, preferred: preferred, deepStudio: deepStudio)
    }

    /// The rules' region steps (dark areas, faces, sky, cast) with the measured corrections; the
    /// rules' global tone keeps exposure, contrast, vibrance, and any AI-specified highlights/blacks/whites/clarity.
    static func merged(rules: SmartEditState, corrections: [SmartEditStep]) -> SmartEditState {
        var state = rules
        var steps: [SmartEditStep] = []
        let wbAdjust = corrections.first(where: { $0.id == "wb" })?.adjust
        let levelsAdjust = corrections.first(where: { $0.id == "levels" })?.adjust
        let detailAdjust = corrections.first(where: { $0.id == "detail" })?.adjust
        let fromAI = rules.source != .vision
        for var step in rules.steps {
            if step.id == "tone" {
                var keep = PhotoAdjust()
                keep.exposure = step.adjust.exposure; keep.contrast = step.adjust.contrast; keep.vibrance = step.adjust.vibrance
                keep.shadows = step.adjust.shadows
                if fromAI {
                    if levelsAdjust == nil || abs(levelsAdjust?.highlights ?? 0) < 0.02 { keep.highlights = step.adjust.highlights }
                    if levelsAdjust == nil || abs(levelsAdjust?.whites ?? 0) < 0.02 { keep.whites = step.adjust.whites }
                    if levelsAdjust == nil || abs(levelsAdjust?.blacks ?? 0) < 0.02 { keep.blacks = step.adjust.blacks }
                    if wbAdjust == nil { keep.temperature = step.adjust.temperature; keep.tint = step.adjust.tint }
                    if detailAdjust == nil || (detailAdjust?.clarity ?? 0) < 0.01 { keep.clarity = step.adjust.clarity }
                }
                guard !keep.isNeutral else { continue }
                step.adjust = keep
                step.title = "Phơi sáng tổng thể"
            } else if step.id == "cast", let wb = wbAdjust {
                // Keep local shadow cast correction only when it differs noticeably from global WB.
                var residual = step.adjust
                residual.temperature = (step.adjust.temperature - wb.temperature * 0.7).rounded()
                residual.tint = (step.adjust.tint - wb.tint * 0.7).rounded()
                guard abs(residual.temperature) >= 4 || abs(residual.tint) >= 4 else { continue }
                step.adjust = residual
            } else if step.id == "faces", let skin = corrections.first(where: { $0.id == "skin" }),
                      let orange = skin.hsl?.first(where: { $0.lightness > 0 }) {
                // Avoid double-lifting bright faces when skin HSL already adds lightness.
                step.adjust.exposure = max(0.05, step.adjust.exposure - orange.lightness * 0.5)
            }
            steps.append(step)
        }
        state.steps = corrections.filter { $0.id == "wb" } + steps + corrections.filter { $0.id != "wb" }
        if rules.source == .vision || rules.intent.isEmpty {
            state.intent = state.steps.map(\.title).joined(separator: ", ")
        }
        return state
    }

    // MARK: Choosing

    /// Renders each look small using direct CIImage + cached masks, ranks all looks, then fine-tunes
    /// strength and skin/subject harmony on the winning look.
    static func choose(_ candidates: [SmartEditState], image: CGImage, maskKey: String, faces: [CGRect],
                       preferred: GradeStyle?, deepStudio: Bool = false) -> SmartEditState {
        guard !candidates.isEmpty else { return SmartEditState() }
        let small = ImageRenderPipeline.downscaled(image, maxSide: 512)
        let inputCI = CIImage(cgImage: small)
        let maskSource = SmartMaskSource(key: maskKey, image: small, computeIfMissing: false)
        let space = small.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        func render(_ state: SmartEditState?) -> CGImage? {
            var photo = PhotoEdits()
            photo.smartEdit = state
            let effective = photo.effective
            var output = PhotoProcessor.applyGlobal(effective, to: inputCI)
            output = MaskRenderer.applyLocal(effective.masks, to: output, source: maskSource)
            return context.createCGImage(output, from: inputCI.extent, format: .RGBA8, colorSpace: space)
        }
        let original = GradeMeasure.measure(small, faces: faces)
        let aestheticBefore = Aesthetics.score(small)
        let utility = aestheticBefore?.1 ?? false

        func evaluate(_ state: SmartEditState) -> (score: Double, measure: GradeMeasure)? {
            guard let rendered = render(state) else { return nil }
            let after = GradeMeasure.measure(rendered, faces: faces)
            var value = Aesthetics.score(rendered)?.0 ?? 0
            value += qualityBonus(before: original, after: after)
            value -= faults(before: original, after: after)
            if let preferred, state.style == preferred.rawValue { value += 0.045 }
            return (value, after)
        }

        let baseStrength = utility ? 0.6 : 0.8
        var results: [SmartEditState] = candidates.map { candidate in
            var result = candidate
            result.strength = baseStrength
            result.scoreAfter = evaluate(result)?.score
            return result
        }
        if !utility, let topIndex = results.indices.max(by: { (results[$0].scoreAfter ?? -9) < (results[$1].scoreAfter ?? -9) }) {
            var winner = results[topIndex]
            var best = (strength: winner.strength, value: winner.scoreAfter ?? -9, measure: original)
            let trialStrengths = deepStudio ? [0.45, 0.62, 0.72, 0.92, 1.0] : [0.55, 1.0]
            for strength in trialStrengths {
                var trial = winner
                trial.strength = strength
                if let eval = evaluate(trial), eval.score > best.value {
                    best = (strength, eval.score, eval.measure)
                }
            }
            winner.strength = best.strength
            winner.scoreAfter = best.value

            // Studio skin & subject harmony micro-pass: if faces after grading are still dim or too hot,
            // nudge the regional face/subject step and keep if it improves the composite quality score.
            if deepStudio, let skin = best.measure.skin, (skin.luma < 0.47 || skin.luma > 0.69),
               let stepIdx = winner.steps.firstIndex(where: { $0.region == .faces || $0.region == .subject }) {
                var refined = winner
                let delta = skin.luma < 0.47 ? min(0.16, (0.52 - skin.luma) * 0.55) : max(-0.14, (0.64 - skin.luma) * 0.5)
                refined.steps[stepIdx].adjust.exposure = max(-0.4, min(0.55, refined.steps[stepIdx].adjust.exposure + delta))
                if let eval = evaluate(refined), eval.score >= best.value - 0.002 {
                    winner = refined
                    winner.scoreAfter = max(best.value, eval.score)
                }
            }
            results[topIndex] = winner
        }
        let before = aestheticBefore?.0
        let ranked = results.sorted { ($0.scoreAfter ?? -9) > ($1.scoreAfter ?? -9) }
        var chosen = ranked[0]
        chosen.scoreBefore = before
        if let before, let after = chosen.scoreAfter, after < before - 0.02 {
            chosen.strength = 0.35
            chosen.intent += " (ảnh gốc đã đẹp, chỉ chỉnh rất nhẹ)"
        }
        chosen.alternatives = results.map { var alt = $0; alt.scoreBefore = before; return alt }
        return chosen
    }

    /// Technical faults a look adds: blown highlights, crushed shadows, garish colour, odd skin.
    static func faults(before: GradeMeasure, after: GradeMeasure) -> Double {
        var penalty = max(0, after.clippedHigh - before.clippedHigh) * 4
        penalty += max(0, after.clippedLow - before.clippedLow - 0.01) * 2
        penalty += max(0, after.oversaturated - before.oversaturated) * 2
        if let skin = after.skin {
            let hue = skin.hue > 180 ? skin.hue - 360 : skin.hue
            penalty += max(0, abs(hue - 22) - 10) / 60 * 0.3
            penalty += max(0, skin.saturation - 0.6) * 0.5
        }
        return penalty
    }

    /// Rewards healthy dynamic range expansion, balanced midtone placement, natural skin luminance and colour richness.
    static func qualityBonus(before: GradeMeasure, after: GradeMeasure) -> Double {
        var bonus = 0.0
        let spreadBefore = before.high - before.low
        let spreadAfter = after.high - after.low
        if spreadBefore < 0.72, spreadAfter > spreadBefore {
            bonus += min(0.03, (spreadAfter - spreadBefore) * 0.15)
        }
        if before.median > 0.18, abs(after.median - 0.5) < abs(before.median - 0.5) {
            bonus += min(0.02, (abs(before.median - 0.5) - abs(after.median - 0.5)) * 0.12)
        }
        if let skinBefore = before.skin, let skinAfter = after.skin {
            // Healthy portrait skin sits comfortably around 0.50–0.62 luma and 18–26° hue.
            let distBefore = abs(skinBefore.luma - 0.55)
            let distAfter = abs(skinAfter.luma - 0.55)
            if distAfter < distBefore {
                bonus += min(0.025, (distBefore - distAfter) * 0.18)
            }
        }
        if before.meanSaturation < 0.34, after.meanSaturation > before.meanSaturation, after.oversaturated <= before.oversaturated + 0.005 {
            bonus += min(0.015, (after.meanSaturation - before.meanSaturation) * 0.12)
        }
        return bonus
    }
}

/// The values the model is asked for, without FoundationModels types.
struct AIStyleChoice {
    var description = ""
    var intent = ""
    var style: GradeStyle?
}

#if canImport(FoundationModels)
/// Flat on purpose (see `AIPhotoPlan`): the model names the photo and picks a look; no numbers.
@available(macOS 27.0, *)
@Generable
struct AIStylePick {
    @Guide(description: "Mô tả bức ảnh bằng tiếng Việt trong một câu ngắn: chủ đề, ánh sáng, không khí.")
    var description: String
    @Guide(description: "Ý đồ chỉnh ảnh bằng tiếng Việt, ngắn gọn, như một người chỉnh ảnh chuyên nghiệp, ví dụ: giữ không khí chiều tà, làm nổi khuôn mặt.")
    var intent: String
    @Guide(description: "Phong cách hợp nhất: natural (tự nhiên, như thật), clean (sáng, trong, tươi), cinematic (điện ảnh, tương phản, xanh–cam), warm (ấm, nắng, mềm).",
           .anyOf(["natural", "clean", "cinematic", "warm"]))
    var style: String
}

@available(macOS 27.0, *)
enum AIStylist {
    static func choose(image: CGImage, insights: PhotoInsights, allowCloud: Bool = false) async -> (AIStyleChoice, SmartEditState.Source)? {
        let device = SystemLanguageModel.default
        guard case .available = device.availability else { return nil }
        let picture = ImageRenderPipeline.downscaled(image, maxSide: 1024)
        let instructions = """
        Bạn là người chỉnh màu ảnh chuyên nghiệp. Nhìn ảnh, nói ngắn gọn ảnh là gì và nên theo phong cách nào. \
        Ảnh chân dung, món ăn, ảnh gia đình thường hợp natural hoặc warm; phong cảnh trời trong hợp clean; \
        ảnh đường phố, đêm, có chiều sâu hợp cinematic.
        """
        if device.capabilities.contains(.vision) {
            do {
                let session = LanguageModelSession(model: device, instructions: instructions)
                let response = try await session.respond(generating: AIStylePick.self) {
                    "Dữ kiện đo được: \(insights.summary)."
                    Attachment(picture)
                }
                let pick = response.content
                return (AIStyleChoice(description: pick.description, intent: pick.intent, style: GradeStyle(rawValue: pick.style)), .device)
            } catch {}
        }
        do {
            let session = LanguageModelSession(model: device, instructions: instructions)
            let response = try await session.respond(to: "Dữ kiện đo được từ ảnh: \(insights.summary).", generating: AIStylePick.self)
            let pick = response.content
            return (AIStyleChoice(description: pick.description, intent: pick.intent, style: GradeStyle(rawValue: pick.style)), .device)
        } catch {}
        return nil
    }
}
#endif
