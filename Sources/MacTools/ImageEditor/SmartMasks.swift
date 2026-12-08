import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Vision masks (subject, person) for an image, cached so sliders never wait on them.
final class SmartMaskCache: @unchecked Sendable {
    static let shared = SmartMaskCache()
    /// Recently used masks, newest last. A plain dictionary: NSCache can drop a mask at any
    /// moment, which made a cutout vanish from the preview until Vision ran again.
    private var cache: [String: CIImage] = [:]
    private var order: [String] = []
    private let limit = 8
    private let lock = NSLock()
    private var inFlight: Set<String> = []
    /// Masks Vision found nothing for, so they are not computed again.
    private var missing: Set<String> = []

    enum Kind: String { case subject, person, sky, faces, darkAreas }

    func mask(_ kind: Kind, key: String) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        let id = "\(key)-\(kind.rawValue)"
        guard let mask = cache[id] else { return nil }
        order.removeAll { $0 == id }
        order.append(id)
        return mask
    }

    /// Stores a mask (tests use it to skip Vision).
    func insert(_ mask: CIImage, _ kind: Kind, key: String) {
        lock.lock(); defer { lock.unlock() }
        let id = "\(key)-\(kind.rawValue)"
        cache[id] = mask
        order.removeAll { $0 == id }
        order.append(id)
        while order.count > limit { cache[order.removeFirst()] = nil }
    }

    func isMissing(_ kind: Kind, key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return missing.contains("\(key)-\(kind.rawValue)")
    }

    /// Computes a mask now (blocking). Used for exports and tests.
    func maskNow(_ kind: Kind, key: String, image: CGImage) -> CIImage? {
        if let cached = mask(kind, key: key) { return cached }
        guard !isMissing(kind, key: key) else { return nil }
        guard let computed = Self.compute(kind, image: image) else {
            lock.lock(); missing.insert("\(key)-\(kind.rawValue)"); lock.unlock()
            return nil
        }
        insert(computed, kind, key: key)
        return computed
    }

    /// Computes a mask in the background; `done` runs on the main actor when it is ready.
    func prepare(_ kind: Kind, key: String, image: CGImage, done: @escaping @MainActor (Bool) -> Void) {
        let id = "\(key)-\(kind.rawValue)"
        if mask(kind, key: key) != nil { Task { @MainActor in done(true) }; return }
        if isMissing(kind, key: key) { Task { @MainActor in done(false) }; return }
        lock.lock()
        let started = inFlight.insert(id).inserted
        lock.unlock()
        guard started else { return }
        Task.detached(priority: .userInitiated) {
            let result = self.maskNow(kind, key: key, image: image)
            self.finished(id)
            await MainActor.run { done(result != nil) }
        }
    }

    private func finished(_ id: String) {
        lock.lock(); defer { lock.unlock() }
        inFlight.remove(id)
    }

    /// Grey mask (white = subject) with the image's extent, or nil when nothing is found.
    static func compute(_ kind: Kind, image: CGImage) -> CIImage? {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let extent = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        switch kind {
        case .subject:
            let request = VNGenerateForegroundInstanceMaskRequest()
            guard (try? handler.perform([request])) != nil, let result = request.results?.first,
                  let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
            return scaled(CIImage(cvPixelBuffer: buffer), to: extent)
        case .darkAreas:
            return ContextShadows.analyze(image).mask
        case .sky:
            let small = ImageRenderPipeline.downscaled(image, maxSide: 320)
            return SkyMask.compute(small).flatMap { $0.fraction > 0.06 ? scaled($0.mask, to: extent) : nil }
        case .faces:
            let request = VNDetectFaceRectanglesRequest()
            guard (try? handler.perform([request])) != nil else { return nil }
            let faces = (request.results ?? []).filter { $0.confidence > 0.6 }.map {
                CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width, height: $0.boundingBox.height)
            }
            let width = CGFloat(min(400, image.width))
            let height = width * CGFloat(image.height) / CGFloat(max(image.width, 1))
            let size = CGSize(width: width, height: height)
            return FaceMask.make(faces, size: size).map { scaled($0, to: extent) }
        case .person:
            let request = VNGeneratePersonSegmentationRequest()
            request.qualityLevel = .accurate
            guard (try? handler.perform([request])) != nil, let buffer = request.results?.first?.pixelBuffer else { return nil }
            return scaled(CIImage(cvPixelBuffer: buffer), to: extent)
        }
    }

    static func scaled(_ mask: CIImage, to extent: CGRect) -> CIImage {
        guard mask.extent.width > 0, mask.extent.height > 0 else { return mask }
        let sx = extent.width / mask.extent.width, sy = extent.height / mask.extent.height
        return mask.transformed(by: CGAffineTransform(translationX: -mask.extent.minX, y: -mask.extent.minY).scaledBy(x: sx, y: sy))
            .cropped(to: extent)
    }
}

/// Supplies Vision masks to the render pipeline: cached only (editor preview) or computed on demand (export).
struct SmartMaskSource {
    let key: String
    /// The oriented image the masks are computed from, at any resolution.
    let image: CGImage?
    let computeIfMissing: Bool

    func mask(_ kind: SmartMaskCache.Kind) -> CIImage? {
        if let cached = SmartMaskCache.shared.mask(kind, key: key) { return cached }
        guard computeIfMissing, let image else { return nil }
        return SmartMaskCache.shared.maskNow(kind, key: key, image: image)
    }
}

enum MaskRenderer {
    /// The region a local adjustment covers, as a grey image over `extent` (white = full effect).
    static func mask(for local: LocalAdjustment, extent: CGRect, source: SmartMaskSource?) -> CIImage? {
        var mask: CIImage?
        switch local.kind {
        case .subject, .background:
            mask = source?.mask(.subject).map { SmartMaskCache.scaled($0, to: extent) }
            if local.kind == .background { mask = mask?.applyingFilter("CIColorInvert") }
            mask = mask.map { feathered($0, amount: local.feather, extent: extent) }
        case .person:
            mask = source?.mask(.person).map { feathered(SmartMaskCache.scaled($0, to: extent), amount: local.feather, extent: extent) }
        case .sky, .faces, .darkAreas:
            let kind: SmartMaskCache.Kind = local.kind == .sky ? .sky : (local.kind == .faces ? .faces : .darkAreas)
            mask = source?.mask(kind).map { SmartMaskCache.scaled($0, to: extent) }
            // Brush corrections paint over the detected region.
            if let detected = mask, !local.strokes.isEmpty { mask = strokes(local.strokes, extent: extent, base: detected) }
            mask = mask.map { feathered($0, amount: local.feather, extent: extent) }
        case .linear:
            let f = CIFilter.linearGradient()
            f.point0 = ciPoint(local.start, extent)
            f.point1 = ciPoint(local.end, extent)
            f.color0 = CIColor.white
            f.color1 = CIColor.black
            mask = f.outputImage?.cropped(to: extent)
        case .radial:
            let f = CIFilter.radialGradient()
            let radius = local.radius * min(extent.width, extent.height)
            f.center = ciPoint(local.center, extent)
            f.radius0 = Float(radius * (1 - min(0.95, local.feather)))
            f.radius1 = Float(radius)
            f.color0 = CIColor.white
            f.color1 = CIColor.black
            mask = f.outputImage?.cropped(to: extent)
        case .brush:
            mask = strokes(local.strokes, extent: extent).map { feathered($0, amount: local.feather, extent: extent) }
        }
        guard var result = mask else { return nil }
        if local.invert { result = result.applyingFilter("CIColorInvert").cropped(to: extent) }
        return result
    }

    /// Painted strokes as a grey mask: white where painted, black where erased.
    static func strokes(_ strokes: [BrushStroke], extent: CGRect, base: CIImage? = nil) -> CIImage? {
        let width = Int(extent.width), height = Int(extent.height)
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if let base, let cg = CIContext().createCGImage(base, from: extent) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for stroke in strokes {
            ctx.setStrokeColor(gray: stroke.erase ? 0 : 1, alpha: 1)
            ctx.setLineWidth(CGFloat(stroke.radius) * CGFloat(width) * 2)
            let points = stroke.points.map { CGPoint(x: $0.x * CGFloat(width), y: (1 - $0.y) * CGFloat(height)) }
            guard let first = points.first else { continue }
            ctx.move(to: first)
            if points.count == 1 { ctx.addLine(to: first) }
            for point in points.dropFirst() { ctx.addLine(to: point) }
            ctx.strokePath()
        }
        guard let image = ctx.makeImage() else { return nil }
        return CIImage(cgImage: image).transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    }

    static func feathered(_ mask: CIImage, amount: Double, extent: CGRect) -> CIImage {
        guard amount > 0.01 else { return mask.cropped(to: extent) }
        return mask.clampedToExtent().applyingGaussianBlur(sigma: amount * Double(max(extent.width, extent.height)) / 80).cropped(to: extent)
    }

    static func ciPoint(_ normalised: CGPoint, _ extent: CGRect) -> CGPoint {
        CGPoint(x: extent.minX + normalised.x * extent.width, y: extent.minY + (1 - normalised.y) * extent.height)
    }

    /// Local adjustments, each blended in through its mask.
    static func applyLocal(_ masks: [LocalAdjustment], to image: CIImage, source: SmartMaskSource?) -> CIImage {
        var out = image
        for local in masks where local.enabled && !local.adjust.isNeutral {
            guard let mask = mask(for: local, extent: image.extent, source: source) else { continue }
            let adjusted = PhotoProcessor.apply(local.adjust, to: out)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = adjusted
            blend.backgroundImage = out
            blend.maskImage = mask
            out = blend.outputImage?.cropped(to: image.extent) ?? out
        }
        return out
    }

    /// The subject over a new background (or transparency).
    static func applyCutout(_ cutout: CutoutSettings, to image: CIImage, source: SmartMaskSource?) -> CIImage {
        guard cutout.enabled, let raw = source?.mask(.subject) else { return image }
        let extent = image.extent
        var mask = SmartMaskCache.scaled(raw, to: extent)
        if abs(cutout.expand) > 0.01 {
            let radius = abs(cutout.expand) * Double(max(extent.width, extent.height)) / 150
            mask = mask.applyingFilter(cutout.expand > 0 ? "CIMorphologyMaximum" : "CIMorphologyMinimum", parameters: ["inputRadius": radius])
                .cropped(to: extent)
        }
        if !cutout.strokes.isEmpty, let corrected = strokes(cutout.strokes, extent: extent, base: mask) { mask = corrected }
        mask = feathered(mask, amount: cutout.feather * 0.5, extent: extent)

        var background: CIImage
        switch cutout.background {
        case .transparent:
            background = CIImage(color: .clear).cropped(to: extent)
        case .color:
            background = CIImage(color: CIColor(color: AnnotationColorPalette.nsColor(from: cutout.colorHex)) ?? .white).cropped(to: extent)
        case .blur:
            background = image.clampedToExtent().applyingGaussianBlur(sigma: 4 + cutout.blur * Double(max(extent.width, extent.height)) / 40).cropped(to: extent)
        case .gradient:
            background = StudioLook.gradient(cutout.gradient, output: extent)
        }
        if cutout.shadow {
            let offset = Double(max(extent.width, extent.height)) / 120
            let shadow = mask.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0.38, y: 0, z: 0, w: 0)
            ]).applyingGaussianBlur(sigma: offset * 1.5).transformed(by: CGAffineTransform(translationX: 0, y: -offset)).cropped(to: extent)
            background = shadow.composited(over: background)
        }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = image
        blend.backgroundImage = background
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? image
    }
}
