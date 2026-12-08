import AppKit
import CoreImage
import Vision

// MARK: - Insights

/// What the editor learns about a photo, all on the Mac: scene labels, faces, sky and tone.
struct PhotoInsights: Equatable {
    enum Scene: String, CaseIterable {
        case sky, sunset, plants, food, people, water, night, document

        var title: String {
            switch self {
            case .sky: return "Bầu trời"
            case .sunset: return "Hoàng hôn"
            case .plants: return "Cây cối"
            case .food: return "Món ăn"
            case .people: return "Người"
            case .water: return "Sông nước"
            case .night: return "Cảnh đêm"
            case .document: return "Tài liệu / chữ"
            }
        }

        /// Vision label fragments for each group (labels look like "sky", "sunset_sunrise", "foliage").
        fileprivate var fragments: [String] {
            switch self {
            case .sky: return ["sky", "cloud"]
            case .sunset: return ["sunset", "sunrise", "dusk"]
            case .plants: return ["plant", "tree", "foliage", "grass", "flower", "forest", "garden", "leaf", "jungle"]
            case .food: return ["food", "dish", "dessert", "meal", "fruit", "vegetable", "drink", "coffee", "baked", "cake"]
            case .people: return ["people", "person", "adult", "child", "portrait", "selfie", "crowd", "baby"]
            case .water: return ["water", "ocean", "sea", "beach", "lake", "river", "pool", "waterfall"]
            case .night: return ["night"]
            case .document: return ["document", "screenshot", "text", "receipt", "paper", "whiteboard", "menu", "sign"]
            }
        }
    }

    var scenes: Set<Scene> = []
    /// Face boxes, normalised with a top-left origin.
    var faces: [CGRect] = []
    /// Share of the image the sky mask covers (0…1).
    var skyFraction = 0.0
    var hasSubject = false
    var meanLuma = 0.5
    var lumaSpread = 0.2
    var shadowsClipped = 0.0
    var highlightsClipped = 0.0
    var meanSaturation = 0.3

    var hasSky: Bool { skyFraction > 0.06 }

    /// Short description for the "Nhận diện" line.
    var summary: String {
        var parts = Scene.allCases.filter { scenes.contains($0) && $0 != .people && !($0 == .sky && !hasSky) }.map(\.title)
        if hasSky, !scenes.contains(.sky) { parts.insert("Bầu trời", at: 0) }
        if !faces.isEmpty { parts.append(faces.count == 1 ? "1 khuôn mặt" : "\(faces.count) khuôn mặt") }
        else if scenes.contains(.people) { parts.append("Người") }
        if hasSubject { parts.append("Có chủ thể") }
        return parts.isEmpty ? "Ảnh thông thường" : parts.joined(separator: " · ")
    }

    /// Scene groups from Vision classification results.
    static func scenes(from labels: [(identifier: String, confidence: Float)], threshold: Float = 0.25) -> Set<Scene> {
        var found: Set<Scene> = []
        for label in labels where label.confidence >= threshold {
            let id = label.identifier.lowercased()
            for scene in Scene.allCases where scene.fragments.contains(where: { id.contains($0) }) {
                // "night_sky" is night, not a daytime sky to brighten.
                if scene == .sky, id.contains("night") { continue }
                found.insert(scene)
            }
        }
        return found
    }
}

// MARK: - Analysis

enum PhotoAnalyzer {
    /// Analyses the (oriented, preview-sized) image and caches the sky, face and subject masks
    /// under `maskKey` so regions and suggestions can use them straight away. Slow: call off the main thread.
    static func analyze(_ image: CGImage, maskKey: String) -> PhotoInsights {
        var insights = PhotoInsights()
        let small = ImageRenderPipeline.downscaled(image, maxSide: 320)
        if let pixels = Pixels(small) { tone(pixels, into: &insights) }

        let handler = VNImageRequestHandler(cgImage: ImageRenderPipeline.downscaled(image, maxSide: 1024), options: [:])
        let classify = VNClassifyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        try? handler.perform([classify, faces])
        let labels = (classify.results ?? []).map { ($0.identifier, $0.confidence) }
        insights.scenes = PhotoInsights.scenes(from: labels)
        insights.faces = (faces.results ?? []).filter { $0.confidence > 0.6 }.map {
            CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width, height: $0.boundingBox.height)
        }

        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Screenshots and documents have white bars, not skies. Grey-white "overcast" pixels
        // only count when Vision also sees a sky.
        if !insights.scenes.contains(.document),
           let sky = SkyMask.compute(small, warmSky: insights.scenes.contains(.sunset), overcast: insights.scenes.contains(.sky)) {
            insights.skyFraction = sky.fraction
            if insights.hasSky { SmartMaskCache.shared.insert(SmartMaskCache.scaled(sky.mask, to: extent), .sky, key: maskKey) }
        }
        if let faceMask = FaceMask.make(insights.faces, size: CGSize(width: small.width, height: small.height)) {
            SmartMaskCache.shared.insert(SmartMaskCache.scaled(faceMask, to: extent), .faces, key: maskKey)
        }
        insights.hasSubject = SmartMaskCache.shared.maskNow(.subject, key: maskKey, image: image) != nil
        return insights
    }

    private static func tone(_ p: Pixels, into insights: inout PhotoInsights) {
        var sum = 0.0, sumSq = 0.0, dark = 0.0, bright = 0.0, sat = 0.0
        let count = Double(p.width * p.height)
        for y in 0..<p.height {
            for x in 0..<p.width {
                let (r, g, b) = p.rgb(x, y)
                let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                sum += l; sumSq += l * l
                if l < 0.04 { dark += 1 }
                if l > 0.97 { bright += 1 }
                sat += max(r, g, b) - min(r, g, b)
            }
        }
        insights.meanLuma = sum / count
        insights.lumaSpread = sqrt(max(0, sumSq / count - insights.meanLuma * insights.meanLuma))
        insights.shadowsClipped = dark / count
        insights.highlightsClipped = bright / count
        insights.meanSaturation = sat / count
    }
}

/// 8-bit RGBA pixels of a small image, top row first.
struct Pixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        data = buffer
    }

    func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let i = (y * width + x) * 4
        return (Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
    }
}

// MARK: - Sky (estimated)

/// Apple has no sky segmentation, so the sky is estimated: sky-coloured (blue, or bright and
/// grey for overcast), smooth, towards the top, and connected to the top edge.
enum SkyMask {
    static func compute(_ image: CGImage, warmSky: Bool = false, overcast: Bool = true) -> (mask: CIImage, fraction: Double)? {
        guard let p = Pixels(image), p.width > 2, p.height > 2 else { return nil }
        let w = p.width, h = p.height
        var luma = [Double](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { let (r, g, b) = p.rgb(x, y); luma[y * w + x] = 0.2126 * r + 0.7152 * g + 0.0722 * b } }

        var score = [Double](repeating: 0, count: w * h)
        for y in 0..<h {
            let fy = Double(y) / Double(h - 1)
            let position = fy < 0.2 ? 1 : max(0, 1 - (fy - 0.2) / 0.55)
            guard position > 0 else { continue }
            for x in 0..<w {
                let (r, g, b) = p.rgb(x, y)
                let l = luma[y * w + x]
                let sat = max(r, g, b) - min(r, g, b)
                var colour = 0.0
                if b > r + 0.04, b >= g - 0.03, l > 0.3 { colour = 1 }            // blue sky
                else if overcast, l > 0.72, sat < 0.14 { colour = 0.8 }           // cloud / overcast
                else if warmSky, r > b + 0.08, l > 0.45, sat > 0.15 { colour = 0.75 } // sunset glow
                guard colour > 0 else { continue }
                // Texture (leaves, buildings) is not sky.
                var detail = 0.0
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let nx = min(max(x + dx, 0), w - 1), ny = min(max(y + dy, 0), h - 1)
                    detail += abs(l - luma[ny * w + nx])
                }
                let smooth = max(0, 1 - detail / 4 / 0.06)
                score[y * w + x] = colour * position * smooth
            }
        }

        // Keep only regions connected to the top edge (a blue shirt is not sky).
        var keep = [Bool](repeating: false, count: w * h)
        var stack: [Int] = []
        for x in 0..<w where score[x] > 0.35 { keep[x] = true; stack.append(x) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                let j = ny * w + nx
                if !keep[j], score[j] > 0.3 { keep[j] = true; stack.append(j) }
            }
        }

        var mask = [Double](repeating: 0, count: w * h)
        var covered = 0
        for i in 0..<(w * h) where keep[i] { mask[i] = 1; covered += 1 }
        guard covered > 0 else { return nil }
        mask = boxBlur(boxBlur(mask, w, h, radius: 2), w, h, radius: 2)

        var bytes = mask.map { UInt8(min(255, max(0, $0 * 255))) }
        guard let provider = CGDataProvider(data: Data(bytes: &bytes, count: bytes.count) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (CIImage(cgImage: cg), Double(covered) / Double(w * h))
    }

    private static func boxBlur(_ v: [Double], _ w: Int, _ h: Int, radius r: Int) -> [Double] {
        var out = v
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0.0, n = 0.0
                for dy in -r...r { for dx in -r...r {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                    sum += v[ny * w + nx]; n += 1
                } }
                out[y * w + x] = sum / n
            }
        }
        return out
    }
}

// MARK: - Faces

enum FaceMask {
    /// Soft ellipses over each face (a little larger, to take in the forehead and chin).
    static func make(_ faces: [CGRect], size: CGSize) -> CIImage? {
        guard !faces.isEmpty else { return nil }
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 1, alpha: 1)
        for face in faces {
            let box = CGRect(x: face.minX * size.width, y: (1 - face.maxY) * size.height,
                             width: face.width * size.width, height: face.height * size.height)
            ctx.fillEllipse(in: box.insetBy(dx: -box.width * 0.18, dy: -box.height * 0.28))
        }
        guard let cg = ctx.makeImage() else { return nil }
        let blur = Double(max(w, h)) / 60
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        return CIImage(cgImage: cg).clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: extent)
    }
}

// MARK: - Auto enhance

enum AutoEnhance {
    /// Slider values that fix exposure, clipping and dull colour: visible and editable afterwards.
    static func adjust(for i: PhotoInsights) -> PhotoAdjust {
        var a = PhotoAdjust()
        let document = i.scenes.contains(.document)
        let night = i.scenes.contains(.night)

        let target = night ? 0.32 : 0.48
        let gap = target - i.meanLuma
        if abs(gap) > 0.04 { a.exposure = min(1.0, max(-0.6, gap * (document ? 1.2 : 2.2))) }
        if i.shadowsClipped > 0.03 { a.shadows = min(0.5, i.shadowsClipped * 5) }
        if i.meanLuma < 0.35 { a.shadows = max(a.shadows, 0.25) }
        if i.highlightsClipped > 0.02 { a.highlights = -min(0.6, i.highlightsClipped * 6) }
        if i.lumaSpread < 0.16 { a.contrast = 0.12 }

        if document {
            a.contrast = max(a.contrast, 0.12)
            a.sharpness = 0.3
            return rounded(a)
        }
        let portrait = !i.faces.isEmpty
        if i.meanSaturation < 0.28 { a.vibrance = portrait ? 0.15 : 0.3 }
        if i.scenes.contains(.sunset) { a.vibrance += 0.12 }
        if i.scenes.contains(.food) { a.temperature = 12; a.vibrance = max(a.vibrance, 0.2) }
        if !portrait { a.clarity = 0.12 }
        a.sharpness = 0.15
        return rounded(a)
    }

    private static func rounded(_ a: PhotoAdjust) -> PhotoAdjust {
        var r = a
        func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        r.exposure = round2(a.exposure); r.shadows = round2(a.shadows); r.highlights = round2(a.highlights)
        r.vibrance = round2(a.vibrance); r.contrast = round2(a.contrast)
        return r
    }
}

// MARK: - Suggestions

/// A one-click improvement offered for what the photo contains.
struct SmartSuggestion: Identifiable {
    let id: String
    let title: String
    let icon: String
    let help: String
    /// Mask-based suggestions are undone by removing that region.
    let maskName: String?
    let apply: (inout PhotoEdits) -> Void

    func isApplied(_ photo: PhotoEdits) -> Bool {
        if id == "blur-background" { return photo.cutout.enabled && photo.cutout.background == .blur }
        if let maskName { return photo.masks.contains { $0.name == maskName } }
        return photo.appliedSuggestions.contains(id)
    }

    /// Toggles a mask or cut-out suggestion; global ones apply once (undo with ⌘Z).
    func toggle(_ photo: inout PhotoEdits) {
        if isApplied(photo) {
            if id == "blur-background" { photo.cutout.enabled = false; return }
            if let maskName { photo.masks.removeAll { $0.name == maskName }; return }
            return
        }
        apply(&photo)
        if maskName == nil, id != "blur-background" { photo.appliedSuggestions.append(id) }
    }

    static func region(_ kind: MaskKind, _ name: String, feather: Double = 0.3, _ tweak: (inout PhotoAdjust) -> Void) -> LocalAdjustment {
        var local = LocalAdjustment(kind: kind)
        local.name = name
        local.feather = feather
        tweak(&local.adjust)
        return local
    }

    static func suggestions(for i: PhotoInsights) -> [SmartSuggestion] {
        var list: [SmartSuggestion] = []
        if i.hasSky, !i.scenes.contains(.sunset) {
            list.append(.init(id: "sky-blue", title: "Trời xanh", icon: "cloud.sun", help: "Vùng Bầu trời: đậm và xanh hơn, giữ chi tiết mây",
                              maskName: "Trời xanh hơn") {
                $0.masks.append(region(.sky, "Trời xanh hơn") { a in
                    a.saturation = 0.3; a.temperature = -18; a.highlights = -0.35; a.exposure = -0.15; a.vibrance = 0.2 })
            })
        }
        if i.hasSky, i.scenes.contains(.sunset) {
            list.append(.init(id: "sunset", title: "Hoàng hôn", icon: "sun.horizon", help: "Vùng Bầu trời: ấm và rực hơn",
                              maskName: "Hoàng hôn rực") {
                $0.masks.append(region(.sky, "Hoàng hôn rực") { a in a.temperature = 22; a.saturation = 0.3; a.highlights = -0.25 })
            })
        }
        if !i.faces.isEmpty {
            list.append(.init(id: "faces", title: "Sáng mặt", icon: "face.smiling", help: "Làm sáng khuôn mặt: vùng mặt sáng, ấm và mịn hơn",
                              maskName: "Làm sáng khuôn mặt") {
                $0.masks.append(region(.faces, "Làm sáng khuôn mặt", feather: 0.4) { a in a.exposure = 0.35; a.shadows = 0.25; a.clarity = 0 })
            })
        }
        if i.hasSubject {
            list.append(.init(id: "blur-background", title: "Mờ nền", icon: "camera.aperture", help: "Làm mờ nền: giữ chủ thể, xoá phông như ảnh chân dung",
                              maskName: nil) {
                $0.cutout.enabled = true; $0.cutout.background = .blur; $0.cutout.blur = 0.6; $0.cutout.feather = 0.25
            })
            list.append(.init(id: "pop-subject", title: "Nổi chủ thể", icon: "sparkles", help: "Làm nổi chủ thể: chủ thể sáng rõ hơn, nền dịu xuống",
                              maskName: "Làm nổi chủ thể") {
                $0.masks.append(region(.subject, "Làm nổi chủ thể") { a in a.exposure = 0.25; a.clarity = 0.3 })
                $0.masks.append(region(.background, "Làm nổi chủ thể · nền") { a in a.exposure = -0.3; a.saturation = -0.2 })
            })
        }
        if i.scenes.contains(.plants) {
            list.append(.init(id: "plants", title: "Cây tươi", icon: "leaf", help: "Cây lá tươi: tăng màu xanh lá và vàng", maskName: nil) {
                $0.hsl[HSLColor.green.rawValue].saturation += 0.25
                $0.hsl[HSLColor.green.rawValue].lightness += 0.1
                $0.hsl[HSLColor.yellow.rawValue].saturation += 0.15
            })
        }
        if i.scenes.contains(.food) {
            list.append(.init(id: "food", title: "Tươi món", icon: "fork.knife", help: "Món ăn ngon mắt: ấm hơn, màu tươi và rõ nét", maskName: nil) {
                $0.adjust.temperature += 12; $0.adjust.vibrance += 0.25; $0.adjust.clarity += 0.15
            })
        }
        if i.scenes.contains(.document) {
            list.append(.init(id: "document", title: "Rõ chữ", icon: "doc.text.magnifyingglass", help: "Tăng tương phản và độ nét cho chữ", maskName: nil) {
                $0.adjust.contrast += 0.2; $0.adjust.sharpness = max($0.adjust.sharpness, 0.45)
            })
        }
        return list
    }
}
