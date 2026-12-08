import AppKit
import CoreImage
import Vision

/// Dark areas judged in context: dark *and* important (a backlit subject, a face in shadow)
/// should come up; dark and unimportant (background, corners) is depth worth keeping.
struct ShadowAnalysis: Equatable {
    /// Darkness × importance (white = needs light), image-sized.
    var mask: CIImage?
    /// Share of the image that is dark and important (0…1).
    var importantDarkFraction = 0.0
    /// Share of the image that is dark at all.
    var darkFraction = 0.0
    /// Mean brightness of what matters and of the rest.
    var subjectLuma = 0.5
    var backgroundLuma = 0.5
    /// Average colour cast in the shadows (r, g, b offsets from grey), when noticeable.
    var shadowCast: [Double]?

    /// The subject is clearly darker than its surroundings (shot against the light).
    var backlit: Bool { subjectLuma < backgroundLuma - 0.12 && subjectLuma < 0.42 }
    /// Mostly dark on purpose: lit subject, dark surroundings.
    var lowKey: Bool { darkFraction > 0.5 && subjectLuma > 0.35 && !backlit }

    static func == (a: Self, b: Self) -> Bool {
        a.importantDarkFraction == b.importantDarkFraction && a.darkFraction == b.darkFraction
            && a.subjectLuma == b.subjectLuma && a.backgroundLuma == b.backgroundLuma && a.shadowCast == b.shadowCast
    }
}

enum ContextShadows {
    /// Full analysis of an (oriented) image: finds what matters with Vision (saliency,
    /// subject, faces), then weighs darkness by it. Reuses cached subject mask and detected
    /// faces when available to avoid duplicate Vision passes.
    static func analyze(_ image: CGImage, maskKey: String? = nil, faces: [CGRect] = []) -> ShadowAnalysis {
        let small = ImageRenderPipeline.downscaled(image, maxSide: 192)
        guard let pixels = Pixels(small) else { return ShadowAnalysis() }
        let importance = importanceMap(for: image, width: pixels.width, height: pixels.height, maskKey: maskKey, knownFaces: faces)
        var result = analyze(pixels, importance: importance)
        if let mask = result.mask {
            result.mask = SmartMaskCache.scaled(mask, to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return result
    }

    /// The decision itself, on pixels and an importance map of the same size (0…1 each).
    static func analyze(_ p: Pixels, importance: [Double]) -> ShadowAnalysis {
        let w = p.width, h = p.height, n = w * h
        guard n > 0, importance.count == n else { return ShadowAnalysis() }
        var luma = [Double](repeating: 0, count: n)
        for y in 0..<h { for x in 0..<w { let (r, g, b) = p.rgb(x, y); luma[y * w + x] = 0.2126 * r + 0.7152 * g + 0.0722 * b } }

        // "Dark" is relative to this photo: below three quarters of its median, within limits.
        let median = luma.sorted()[n / 2]
        let threshold = min(0.4, max(0.16, median * 0.75))

        var result = ShadowAnalysis()
        var mask = [Double](repeating: 0, count: n)
        var dark = 0.0, importantDark = 0.0
        var subjectSum = 0.0, subjectWeight = 0.0, backSum = 0.0, backWeight = 0.0
        var cast = [0.0, 0.0, 0.0], castCount = 0.0
        for i in 0..<n {
            // Only what actually draws the eye counts; the faint baseline is background.
            let l = luma[i], weight = max(0, (importance[i] - 0.2) / 0.8)
            subjectSum += l * weight; subjectWeight += weight
            backSum += l * (1 - weight); backWeight += 1 - weight
            let darkness = min(1, max(0, (threshold - l) / threshold * 1.6))
            if darkness > 0 {
                dark += 1
                let (r, g, b) = p.rgb(i % w, i / w)
                cast[0] += r - l; cast[1] += g - l; cast[2] += b - l; castCount += 1
            }
            mask[i] = darkness * weight
            importantDark += mask[i]
        }
        result.darkFraction = dark / Double(n)
        result.importantDarkFraction = importantDark / Double(n)
        result.subjectLuma = subjectWeight > 0.5 ? subjectSum / subjectWeight : median
        result.backgroundLuma = backWeight > 0.5 ? backSum / backWeight : median
        if castCount > Double(n) * 0.05 {
            let mean = cast.map { $0 / castCount }
            if mean.map(abs).max() ?? 0 > 0.025 { result.shadowCast = mean }
        }
        if result.importantDarkFraction > 0.004 {
            result.mask = grey(SkyMaskBlur.blur(mask, w, h, radius: 2), w, h)
        }
        return result
    }

    /// What the eye goes to: saliency, the subject and faces, as one 0…1 map.
    private static func importanceMap(for image: CGImage, width w: Int, height h: Int,
                                      maskKey: String? = nil, knownFaces: [CGRect] = []) -> [Double] {
        var map = [Double](repeating: 0.15, count: w * h)
        let cachedSubject = maskKey.flatMap { SmartMaskCache.shared.maskNow(.subject, key: $0, image: image) }
        let handler = VNImageRequestHandler(cgImage: ImageRenderPipeline.downscaled(image, maxSide: 768), options: [:])
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        let subject = VNGenerateForegroundInstanceMaskRequest()
        let faces = VNDetectFaceRectanglesRequest()
        var requests: [VNRequest] = [saliency]
        if cachedSubject == nil { requests.append(subject) }
        if knownFaces.isEmpty { requests.append(faces) }
        try? handler.perform(requests)

        func blend(_ grey: CIImage?, weight: Double) {
            guard let grey, let values = sample(grey, w, h) else { return }
            for i in 0..<map.count { map[i] = max(map[i], values[i] * weight) }
        }
        if let buffer = saliency.results?.first?.pixelBuffer { blend(CIImage(cvPixelBuffer: buffer), weight: 0.85) }
        if let cachedSubject {
            blend(cachedSubject, weight: 1)
        } else if let result = subject.results?.first,
                  let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) {
            blend(CIImage(cvPixelBuffer: buffer), weight: 1)
        }
        let boxes: [CGRect]
        if !knownFaces.isEmpty {
            boxes = knownFaces
        } else {
            boxes = (faces.results ?? []).filter { $0.confidence > 0.6 }.map {
                CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width, height: $0.boundingBox.height)
            }
        }
        blend(FaceMask.make(boxes, size: CGSize(width: w, height: h)), weight: 1)
        return map
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// A grey image resampled to w × h, top row first, 0…1.
    private static func sample(_ image: CIImage, _ w: Int, _ h: Int) -> [Double]? {
        let target = CGRect(x: 0, y: 0, width: w, height: h)
        let scaled = SmartMaskCache.scaled(image, to: target)
        guard let cg = ciContext.createCGImage(scaled, from: target), let p = Pixels(cg) else { return nil }
        var out = [Double](repeating: 0, count: w * h)
        for y in 0..<min(h, p.height) { for x in 0..<min(w, p.width) { out[y * w + x] = p.rgb(x, y).0 } }
        return out
    }

    private static func grey(_ values: [Double], _ w: Int, _ h: Int) -> CIImage? {
        var bytes = values.map { UInt8(min(255, max(0, $0 * 255))) }
        guard let provider = CGDataProvider(data: Data(bytes: &bytes, count: bytes.count) as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return CIImage(cgImage: cg)
    }
}

/// Box blur shared by the estimated masks.
enum SkyMaskBlur {
    static func blur(_ v: [Double], _ w: Int, _ h: Int, radius r: Int) -> [Double] {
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
