import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Non-destructive image settings: orientation, crop, colour, frame and output size.
/// Annotations and the crop are stored in the oriented image's point space, so rotating or
/// flipping maps them along with the pixels.
struct ImageLook: Codable, Equatable {
    /// Linear part of the orientation (a, b, c, d) in top-left (y-down) coordinates.
    var orientation: [Double] = [1, 0, 0, 1]
    /// Crop in oriented image points; nil keeps the whole image.
    var crop: CGRect?

    var filter = "none"
    var brightness = 0.0
    var contrast = 1.0
    var saturation = 1.0
    /// Kelvin shift: positive is warmer.
    var temperature = 0.0
    var sharpness = 0.0

    /// "none", "white", "black" or a gradient key from StudioLook.
    var background = "none"
    var padding = 56.0
    var cornerRadius = 12.0
    var shadow = 0.35
    var windowChrome = false
    /// "auto", "16:9", "4:3", "1:1", "9:16".
    var aspect = "auto"
    var outputScale = 1.0
    /// Photo studio: adjustments, presets, curves, colour bands, local masks, cutout.
    var photo = PhotoEdits()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = ImageLook()
        orientation = try c.decodeIfPresent([Double].self, forKey: .orientation) ?? base.orientation
        crop = try c.decodeIfPresent(CGRect.self, forKey: .crop)
        filter = try c.decodeIfPresent(String.self, forKey: .filter) ?? base.filter
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? base.brightness
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? base.contrast
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? base.saturation
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? base.temperature
        sharpness = try c.decodeIfPresent(Double.self, forKey: .sharpness) ?? base.sharpness
        background = try c.decodeIfPresent(String.self, forKey: .background) ?? base.background
        padding = try c.decodeIfPresent(Double.self, forKey: .padding) ?? base.padding
        cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? base.cornerRadius
        shadow = try c.decodeIfPresent(Double.self, forKey: .shadow) ?? base.shadow
        windowChrome = try c.decodeIfPresent(Bool.self, forKey: .windowChrome) ?? base.windowChrome
        aspect = try c.decodeIfPresent(String.self, forKey: .aspect) ?? base.aspect
        outputScale = try c.decodeIfPresent(Double.self, forKey: .outputScale) ?? base.outputScale
        photo = (try? c.decodeIfPresent(PhotoEdits.self, forKey: .photo)) ?? PhotoEdits()
    }

    var isDefault: Bool { self == ImageLook() }
    var hasColor: Bool {
        filter != "none" || abs(brightness) > 0.001 || abs(contrast - 1) > 0.001 || abs(saturation - 1) > 0.001
            || abs(temperature) > 1 || sharpness > 0.001
    }
    var hasOrientation: Bool { orientation != [1, 0, 0, 1] }

    /// Resets the colour settings of the old editor (replaced by `photo`).
    mutating func clearLegacyColor() {
        let plain = ImageLook()
        filter = plain.filter
        brightness = plain.brightness
        contrast = plain.contrast
        saturation = plain.saturation
        temperature = plain.temperature
        sharpness = plain.sharpness
    }
    var hasFrame: Bool { background != "none" || windowChrome }

    // MARK: Orientation

    static let rotateRight: [Double] = [0, 1, -1, 0]
    static let rotateLeft: [Double] = [0, -1, 1, 0]
    static let flipHorizontal: [Double] = [-1, 0, 0, 1]
    static let flipVertical: [Double] = [1, 0, 0, -1]

    /// Point mapping from the original (top-left) space into the oriented space.
    func orientationTransform(for size: CGSize) -> CGAffineTransform {
        Self.transform(orientation, for: size)
    }

    func orientedSize(_ size: CGSize) -> CGSize {
        abs(orientation[0]) > 0.5 ? size : CGSize(width: size.height, height: size.width)
    }

    /// `matrix` placed so the transformed rectangle (0, 0, size) starts at the origin.
    static func transform(_ m: [Double], for size: CGSize) -> CGAffineTransform {
        let linear = CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: 0, ty: 0)
        let bounds = CGRect(origin: .zero, size: size).applying(linear)
        return linear.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
    }

    /// The orientation after applying `step` on top of the current one.
    func oriented(by step: [Double]) -> [Double] {
        let a = CGAffineTransform(a: orientation[0], b: orientation[1], c: orientation[2], d: orientation[3], tx: 0, ty: 0)
        let b = CGAffineTransform(a: step[0], b: step[1], c: step[2], d: step[3], tx: 0, ty: 0)
        let r = a.concatenating(b)
        return [r.a, r.b, r.c, r.d].map { $0.rounded() }
    }

    static func aspectRatio(_ key: String) -> CGFloat? {
        switch key {
        case "16:9": return 16.0 / 9.0
        case "4:3": return 4.0 / 3.0
        case "1:1": return 1
        case "9:16": return 9.0 / 16.0
        default: return nil
        }
    }

    static let aspects: [(key: String, title: String)] = [("auto", "Tự động"), ("16:9", "16:9"), ("4:3", "4:3"), ("1:1", "1:1"), ("9:16", "9:16")]
}

/// Where the image, the optional window bar and the padding go in the framed output (points).
struct ImageFrameLayout: Equatable {
    var canvas: CGSize
    var chrome: CGRect?
    var image: CGRect

    static let chromeHeight: CGFloat = 28

    init(imageSize: CGSize, look: ImageLook) {
        guard look.hasFrame else {
            canvas = imageSize
            chrome = nil
            image = CGRect(origin: .zero, size: imageSize)
            return
        }
        let chromeHeight = look.windowChrome ? Self.chromeHeight : 0
        let content = CGSize(width: imageSize.width, height: imageSize.height + chromeHeight)
        let pad = CGFloat(look.padding)
        var size = CGSize(width: content.width + pad * 2, height: content.height + pad * 2)
        if let ratio = ImageLook.aspectRatio(look.aspect) {
            if size.width / size.height < ratio { size.width = size.height * ratio } else { size.height = size.width / ratio }
        }
        let origin = CGPoint(x: (size.width - content.width) / 2, y: (size.height - content.height) / 2)
        canvas = size
        chrome = chromeHeight > 0 ? CGRect(origin: origin, size: CGSize(width: content.width, height: chromeHeight)) : nil
        image = CGRect(origin: CGPoint(x: origin.x, y: origin.y + chromeHeight), size: imageSize)
    }
}

enum ImageRenderPipeline {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let softwareContext = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])

    static func renderCGImage(_ output: CIImage, extent: CGRect, colorSpace: CGColorSpace? = nil) -> CGImage? {
        if let colorSpace,
           let rendered = context.createCGImage(output, from: extent, format: .RGBA8, colorSpace: colorSpace) {
            return rendered
        }
        if let rendered = context.createCGImage(output, from: extent) {
            return rendered
        }
        if let colorSpace,
           let rendered = softwareContext.createCGImage(output, from: extent, format: .RGBA8, colorSpace: colorSpace) {
            return rendered
        }
        return softwareContext.createCGImage(output, from: extent)
    }

    /// The original rotated/flipped and colour graded: the surface annotations sit on.
    /// - Parameters:
    ///   - maskKey: identifies the image for cached Vision masks (it includes the orientation).
    ///   - computeMasks: compute missing Vision masks now (exports) instead of skipping them (live preview).
    static func base(original: CGImage, pointSize: CGSize, look: ImageLook, maskKey: String? = nil, computeMasks: Bool = true) -> NSImage {
        var image = original
        if look.hasOrientation, let oriented = orient(original, look: look) { image = oriented }
        // Removed objects come before any colour work, so every later step sees the cleaned photo.
        if !look.photo.erasures.isEmpty {
            image = ErasePatchStore.apply(look.photo.erasures, to: image, key: maskKey, orientation: look.orientation)
        }
        if look.hasColor || !look.photo.isDefault {
            let input = CIImage(cgImage: image)
            var output = input
            if look.hasColor {
                output = StudioLook.graded(output, filter: look.filter, brightness: look.brightness, contrast: look.contrast,
                                           saturation: look.saturation, temperature: look.temperature,
                                           sharpness: look.sharpness, frame: input.extent)
            }
            if !look.photo.isDefault {
                let source = SmartMaskSource(key: "\(maskKey ?? UUID().uuidString)-\(look.orientation)", image: image, computeIfMissing: computeMasks)
                let photo = look.photo.effective
                output = PhotoProcessor.applyGlobal(photo, to: output)
                output = MaskRenderer.applyLocal(photo.masks, to: output, source: source)
                output = MaskRenderer.applyCutout(photo.cutout, to: output, source: source)
            }
            // Keep the original's colour space (sRGB or Display P3) instead of the context's device RGB.
            let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
            if let rendered = renderCGImage(output, extent: input.extent, colorSpace: space) { image = rendered }
        }
        return NSImage(cgImage: image, size: look.orientedSize(pointSize))
    }

    /// The oriented original (no colour work): what Vision masks are computed from.
    static func oriented(_ original: CGImage, look: ImageLook) -> CGImage {
        look.hasOrientation ? (orient(original, look: look) ?? original) : original
    }

    /// The oriented original with removals applied: what a new removal starts from.
    static func cleaned(_ original: CGImage, look: ImageLook, maskKey: String?) -> CGImage {
        ErasePatchStore.apply(look.photo.erasures, to: oriented(original, look: look), key: maskKey, orientation: look.orientation)
    }

    /// A copy whose longer side is at most `maxSide` pixels (the original when already smaller).
    static func downscaled(_ image: CGImage, maxSide: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxSide else { return image }
        return resize(image, by: Double(maxSide) / Double(longest)) ?? image
    }

    /// A local adjustment's region as a translucent red layer over the oriented image.
    static func maskOverlay(_ local: LocalAdjustment, original: CGImage, pointSize: CGSize, look: ImageLook, maskKey: String) -> NSImage? {
        let oriented = oriented(original, look: look)
        let extent = CGRect(x: 0, y: 0, width: oriented.width, height: oriented.height)
        let source = SmartMaskSource(key: "\(maskKey)-\(look.orientation)", image: oriented, computeIfMissing: false)
        guard let mask = MaskRenderer.mask(for: local, extent: extent, source: source) else { return nil }
        let red = CIImage(color: CIColor(red: 1, green: 0.15, blue: 0.2, alpha: 0.5)).cropped(to: extent)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = red
        blend.backgroundImage = CIImage.empty().cropped(to: extent)
        blend.maskImage = mask
        guard let output = blend.outputImage, let cg = renderCGImage(output, extent: extent) else { return nil }
        return NSImage(cgImage: cg, size: look.orientedSize(pointSize))
    }

    /// Everything applied: orientation, colour, annotations, crop, frame and output size.
    static func render(original: CGImage, pointSize: CGSize, edits: ScreenshotEdits, maskKey: String? = nil) -> CGImage? {
        let look = edits.look
        let base = base(original: original, pointSize: pointSize, look: look, maskKey: maskKey)
        let annotated = edits.annotations.isEmpty ? base : AnnotationRenderer.renderCompositeImage(base: base, annotations: edits.annotations)
        guard var image = annotated.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = base.size
        let pixelsPerPoint = CGFloat(image.width) / max(size.width, 1)
        var imageSize = size
        if let crop = look.crop?.intersection(CGRect(origin: .zero, size: size)), crop.width >= 1, crop.height >= 1 {
            // Pixel rows run top-down like the annotation space.
            let pixels = CGRect(x: crop.minX * pixelsPerPoint, y: crop.minY * pixelsPerPoint,
                                width: crop.width * pixelsPerPoint, height: crop.height * pixelsPerPoint).integral
            if let cropped = image.cropping(to: pixels) {
                image = cropped
                imageSize = crop.size
            }
        }
        if look.hasFrame, let framed = frame(image, imageSize: imageSize, pixelsPerPoint: pixelsPerPoint, look: look) {
            image = framed
        }
        if abs(look.outputScale - 1) > 0.001, let scaled = resize(image, by: look.outputScale) {
            image = scaled
        }
        return image
    }

    /// Output size in pixels for the current settings (shown in the inspector).
    static func outputPixelSize(pointSize: CGSize, pixelsPerPoint: CGFloat, look: ImageLook) -> CGSize {
        let oriented = look.orientedSize(pointSize)
        let cropped = look.crop?.intersection(CGRect(origin: .zero, size: oriented)).size ?? oriented
        let canvas = ImageFrameLayout(imageSize: cropped, look: look).canvas
        return CGSize(width: (canvas.width * pixelsPerPoint * look.outputScale).rounded(),
                      height: (canvas.height * pixelsPerPoint * look.outputScale).rounded())
    }

    // MARK: Steps

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func orient(_ image: CGImage, look: ImageLook) -> CGImage? {
        let pixelSize = CGSize(width: image.width, height: image.height)
        let outSize = look.orientedSize(pixelSize)
        guard let ctx = bitmap(width: Int(outSize.width), height: Int(outSize.height)) else { return nil }
        // Work in top-left coordinates, the same space the transform is defined in.
        ctx.translateBy(x: 0, y: outSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.concatenate(look.orientationTransform(for: pixelSize))
        // Draw the image upright in the top-left space.
        ctx.translateBy(x: 0, y: pixelSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: pixelSize))
        return ctx.makeImage()
    }

    private static func frame(_ image: CGImage, imageSize: CGSize, pixelsPerPoint s: CGFloat, look: ImageLook) -> CGImage? {
        let layout = ImageFrameLayout(imageSize: imageSize, look: look)
        let width = Int((layout.canvas.width * s).rounded()), height = Int((layout.canvas.height * s).rounded())
        guard let ctx = bitmap(width: width, height: height) else { return nil }
        let canvas = CGRect(x: 0, y: 0, width: width, height: height)
        // Layout rectangles are top-left based; CoreGraphics is bottom-left.
        func flipped(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * s, y: CGFloat(height) - r.maxY * s, width: r.width * s, height: r.height * s)
        }

        switch look.background {
        case "none":
            break
        case "white":
            ctx.setFillColor(NSColor(srgbRed: 0.97, green: 0.98, blue: 0.97, alpha: 1).cgColor)
            ctx.fill(canvas)
        case "black":
            ctx.setFillColor(NSColor(srgbRed: 0.06, green: 0.07, blue: 0.08, alpha: 1).cgColor)
            ctx.fill(canvas)
        default:
            let (start, end) = StudioLook.nsColors(look.background)
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                         colors: [start.cgColor, end.cgColor] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: canvas.maxX, y: canvas.maxY), options: [])
            }
        }

        let contentRect = flipped(layout.chrome.map { $0.union(layout.image) } ?? layout.image)
        let radius = min(CGFloat(look.cornerRadius) * s, min(contentRect.width, contentRect.height) / 2)
        let contentPath = CGPath(roundedRect: contentRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        if look.shadow > 0.01 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -14 * s), blur: 40 * s,
                          color: NSColor(white: 0, alpha: CGFloat(min(0.9, look.shadow))).cgColor)
            ctx.addPath(contentPath)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(contentPath)
        ctx.clip()
        if let chrome = layout.chrome {
            let bar = flipped(chrome)
            ctx.setFillColor(NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1).cgColor)
            ctx.fill(bar)
            let dots: [NSColor] = [NSColor(srgbRed: 1, green: 0.37, blue: 0.34, alpha: 1),
                                   NSColor(srgbRed: 1, green: 0.74, blue: 0.18, alpha: 1),
                                   NSColor(srgbRed: 0.16, green: 0.79, blue: 0.25, alpha: 1)]
            for (index, color) in dots.enumerated() {
                let d = 12 * s
                let x = bar.minX + (14 + CGFloat(index) * 20) * s
                ctx.setFillColor(color.cgColor)
                ctx.fillEllipse(in: CGRect(x: x, y: bar.midY - d / 2, width: d, height: d))
            }
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: flipped(layout.image))
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private static func resize(_ image: CGImage, by scale: Double) -> CGImage? {
        let width = Int((Double(image.width) * scale).rounded()), height = Int((Double(image.height) * scale).rounded())
        guard let ctx = bitmap(width: width, height: height) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}

extension AnnotationElement {
    /// The object moved into the image's new orientation (`transform` maps old to new points).
    /// Text keeps reading left to right: its centre moves, not its corner.
    func mapped(by transform: CGAffineTransform) -> AnnotationElement {
        var copy = self
        if tool == .text {
            let rect = AnnotationRenderer.textLayout(self).text
            let center = CGPoint(x: rect.midX, y: rect.midY).applying(transform)
            copy.startPoint = CGPoint(x: center.x - rect.width / 2, y: center.y - rect.height / 2)
            copy.endPoint = copy.startPoint
            return copy
        }
        copy.startPoint = startPoint.applying(transform)
        copy.endPoint = endPoint.applying(transform)
        copy.points = points.map { $0.applying(transform) }
        return copy
    }
}
