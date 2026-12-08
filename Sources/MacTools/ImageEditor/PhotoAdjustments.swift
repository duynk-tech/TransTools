import SharedCore
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

// MARK: - Model

extension KeyedDecodingContainer {
    /// Decodes a value or falls back, so saved edits from older versions always open.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

/// Global photo adjustments. Every value is 0 when neutral.
struct PhotoAdjust: Codable, Equatable {
    /// Stops, -3…3.
    var exposure = 0.0
    /// The rest are -1…1 unless noted.
    var contrast = 0.0
    var highlights = 0.0
    var shadows = 0.0
    var whites = 0.0
    var blacks = 0.0
    /// -100 (cooler) … 100 (warmer).
    var temperature = 0.0
    /// -100 (green) … 100 (magenta).
    var tint = 0.0
    var vibrance = 0.0
    var saturation = 0.0
    /// 0…1.
    var clarity = 0.0
    var sharpness = 0.0
    var noiseReduction = 0.0
    var vignette = 0.0
    var grain = 0.0

    init() {}

    enum CodingKeys: String, CodingKey {
        case exposure, contrast, highlights, shadows, whites, blacks, temperature, tint, vibrance, saturation
        case clarity, sharpness, noiseReduction, vignette, grain
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = c.value(.exposure, 0); contrast = c.value(.contrast, 0); highlights = c.value(.highlights, 0)
        shadows = c.value(.shadows, 0); whites = c.value(.whites, 0); blacks = c.value(.blacks, 0)
        temperature = c.value(.temperature, 0); tint = c.value(.tint, 0); vibrance = c.value(.vibrance, 0)
        saturation = c.value(.saturation, 0); clarity = c.value(.clarity, 0); sharpness = c.value(.sharpness, 0)
        noiseReduction = c.value(.noiseReduction, 0); vignette = c.value(.vignette, 0); grain = c.value(.grain, 0)
    }

    var isNeutral: Bool { self == PhotoAdjust() }

    static let fields: [WritableKeyPath<PhotoAdjust, Double>] = [
        \.exposure, \.contrast, \.highlights, \.shadows, \.whites, \.blacks, \.temperature, \.tint,
        \.vibrance, \.saturation, \.clarity, \.sharpness, \.noiseReduction, \.vignette, \.grain
    ]

    /// This plus `other` scaled, each value kept in its slider's range.
    func adding(_ other: PhotoAdjust, scale: Double = 1) -> PhotoAdjust {
        var out = self
        for key in Self.fields {
            let limit: ClosedRange<Double> = key == \.exposure ? -3...3 : (key == \.temperature || key == \.tint ? -100...100 : -1...1)
            out[keyPath: key] = min(limit.upperBound, max(limit.lowerBound, self[keyPath: key] + other[keyPath: key] * scale))
        }
        return out
    }
}

/// Tone curves as output levels at inputs 0, ¼, ½, ¾, 1 (0…1), for all channels and each one.
struct ToneCurves: Codable, Equatable {
    static let identity = [0, 0.25, 0.5, 0.75, 1.0]
    var rgb = identity
    var red = identity
    var green = identity
    var blue = identity

    init() {}
    enum CodingKeys: String, CodingKey { case rgb, red, green, blue }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rgb = c.value(.rgb, Self.identity); red = c.value(.red, Self.identity)
        green = c.value(.green, Self.identity); blue = c.value(.blue, Self.identity)
    }

    var isIdentity: Bool { self == ToneCurves() }

    /// This plus `other`'s change from the identity, scaled, each level kept in 0…1.
    func adding(_ other: ToneCurves, scale: Double) -> ToneCurves {
        func add(_ a: [Double], _ b: [Double]) -> [Double] {
            guard a.count == Self.identity.count, b.count == Self.identity.count else { return a }
            return a.indices.map { min(1, max(0, a[$0] + (b[$0] - Self.identity[$0]) * scale)) }
        }
        var out = self
        out.rgb = add(rgb, other.rgb); out.red = add(red, other.red)
        out.green = add(green, other.green); out.blue = add(blue, other.blue)
        return out
    }
}

/// Hue, saturation and lightness change for one colour band, each -1…1.
struct HSLBand: Codable, Equatable {
    var hue = 0.0
    var saturation = 0.0
    var lightness = 0.0
    var isNeutral: Bool { hue == 0 && saturation == 0 && lightness == 0 }

    func adding(_ other: HSLBand, scale: Double) -> HSLBand {
        func clamp(_ v: Double) -> Double { min(1, max(-1, v)) }
        return HSLBand(hue: clamp(hue + other.hue * scale), saturation: clamp(saturation + other.saturation * scale),
                       lightness: clamp(lightness + other.lightness * scale))
    }
}

enum HSLColor: Int, CaseIterable, Identifiable {
    case red, orange, yellow, green, aqua, blue, purple, magenta
    var id: Int { rawValue }
    /// Band centre in degrees.
    var hue: Double { [0, 30, 60, 120, 180, 225, 275, 320][rawValue] }
    var title: String { ["Đỏ", "Cam", "Vàng", "Lục", "Xanh ngọc", "Lam", "Tím", "Hồng"][rawValue] }
}

/// What a local adjustment applies to.
enum MaskKind: String, Codable, CaseIterable, Identifiable {
    case subject, background, person, sky, faces, darkAreas, brush, linear, radial
    var id: String { rawValue }
    var title: String {
        switch self {
        case .subject: return "Chủ thể"
        case .background: return "Nền"
        case .person: return "Người"
        case .sky: return "Bầu trời"
        case .faces: return "Khuôn mặt"
        case .darkAreas: return "Vùng tối cần sáng"
        case .brush: return "Cọ"
        case .linear: return "Dải chuyển"
        case .radial: return "Vùng tròn"
        }
    }
    var icon: String {
        switch self {
        case .subject: return "person.crop.rectangle"
        case .background: return "rectangle.dashed"
        case .person: return "figure.stand"
        case .sky: return "cloud.sun"
        case .faces: return "face.smiling"
        case .darkAreas: return "circle.lefthalf.striped.horizontal"
        case .brush: return "paintbrush.pointed"
        case .linear: return "square.bottomhalf.filled"
        case .radial: return "circle.dashed"
        }
    }
    /// Detected by Vision rather than drawn.
    var isSmart: Bool { [.subject, .background, .person, .sky, .faces, .darkAreas].contains(self) }
    /// Detected regions that can be corrected with the brush.
    var acceptsBrush: Bool { [.brush, .sky, .faces, .darkAreas].contains(self) }
}

/// A painted stroke in normalised image coordinates (0…1, top-left origin).
struct BrushStroke: Codable, Equatable {
    var points: [CGPoint]
    /// Radius as a fraction of the image width.
    var radius: Double
    var erase = false
}

/// Adjustments limited to a region.
struct LocalAdjustment: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var kind: MaskKind
    var enabled = true
    var invert = false
    /// 0…1 softness of the edge.
    var feather = 0.3
    /// Linear gradient from `start` (full effect) to `end` (none); normalised top-left.
    var start = CGPoint(x: 0.5, y: 0.0)
    var end = CGPoint(x: 0.5, y: 0.5)
    /// Radial centre and radius (fraction of the shorter side).
    var center = CGPoint(x: 0.5, y: 0.5)
    var radius = 0.3
    var strokes: [BrushStroke] = []
    var adjust = PhotoAdjust()

    init(kind: MaskKind) {
        self.kind = kind
        name = kind.title
    }

    enum CodingKeys: String, CodingKey { case id, name, kind, enabled, invert, feather, start, end, center, radius, strokes, adjust }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID()); kind = c.value(.kind, .radial); name = c.value(.name, kind.title)
        enabled = c.value(.enabled, true); invert = c.value(.invert, false); feather = c.value(.feather, 0.3)
        start = c.value(.start, CGPoint(x: 0.5, y: 0)); end = c.value(.end, CGPoint(x: 0.5, y: 0.5))
        center = c.value(.center, CGPoint(x: 0.5, y: 0.5)); radius = c.value(.radius, 0.3)
        strokes = c.value(.strokes, []); adjust = c.value(.adjust, PhotoAdjust())
    }
}

/// Background removal and replacement.
struct CutoutSettings: Codable, Equatable {
    enum Background: String, Codable, CaseIterable, Identifiable {
        case transparent, color, blur, gradient
        var id: String { rawValue }
        var title: String {
            switch self {
            case .transparent: return "Trong suốt"
            case .color: return "Màu"
            case .blur: return "Làm mờ"
            case .gradient: return "Gradient"
            }
        }
    }

    var enabled = false
    var background: Background = .transparent
    var colorHex = "#FFFFFF"
    /// 0…1 blur strength for the portrait look.
    var blur = 0.5
    var gradient = "mint"
    var shadow = false
    /// 0…1 edge softness.
    var feather = 0.15
    /// -1 (shrink) … 1 (grow) the subject edge.
    var expand = 0.0
    /// Hand corrections: add to the subject, or erase from it.
    var strokes: [BrushStroke] = []

    init() {}
    enum CodingKeys: String, CodingKey { case enabled, background, colorHex, blur, gradient, shadow, feather, expand, strokes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.value(.enabled, false); background = c.value(.background, .transparent); colorHex = c.value(.colorHex, "#FFFFFF")
        blur = c.value(.blur, 0.5); gradient = c.value(.gradient, "mint"); shadow = c.value(.shadow, false)
        feather = c.value(.feather, 0.15); expand = c.value(.expand, 0); strokes = c.value(.strokes, [])
    }
}

/// Everything the photo studio adds on top of the screenshot editor.
struct PhotoEdits: Codable, Equatable {
    var adjust = PhotoAdjust()
    var curves = ToneCurves()
    var hsl = Array(repeating: HSLBand(), count: HSLColor.allCases.count)
    /// Built-in look and how strongly it is applied (0…1).
    var preset: String?
    var presetAmount = 1.0
    var masks: [LocalAdjustment] = []
    var cutout = CutoutSettings()
    /// "Tự động nâng cấp" filled `adjust`; pressing it again clears it.
    var autoEnhanced = false
    /// One-shot smart suggestions already applied (mask ones are tracked by their region).
    var appliedSuggestions: [String] = []
    /// "Chỉnh thông minh": steps planned from the photo, applied on top of the sliders.
    var smartEdit: SmartEditState?
    /// Objects removed, oldest first; each is a patch laid over the oriented photo before colour.
    var erasures: [EraseLayer] = []

    init() {}
    enum CodingKeys: String, CodingKey { case adjust, curves, hsl, preset, presetAmount, masks, cutout, autoEnhanced, appliedSuggestions, smartEdit, erasures }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        adjust = c.value(.adjust, PhotoAdjust()); curves = c.value(.curves, ToneCurves())
        let bands: [HSLBand] = c.value(.hsl, [])
        hsl = bands.count == HSLColor.allCases.count ? bands : Array(repeating: HSLBand(), count: HSLColor.allCases.count)
        preset = c.value(.preset, nil as String?); presetAmount = c.value(.presetAmount, 1.0)
        masks = c.value(.masks, []); cutout = c.value(.cutout, CutoutSettings())
        autoEnhanced = c.value(.autoEnhanced, false); appliedSuggestions = c.value(.appliedSuggestions, [])
        smartEdit = c.value(.smartEdit, nil as SmartEditState?)
        erasures = c.value(.erasures, [])
    }

    /// What is rendered: the sliders and regions plus the enabled smart steps at their strength.
    var effective: PhotoEdits {
        guard let smart = smartEdit, smart.strength > 0.001 else { return self }
        var out = self
        out.smartEdit = nil
        for step in smart.steps where step.enabled {
            if let kind = step.region {
                var local = LocalAdjustment(kind: kind)
                local.id = step.regionID
                local.name = step.title
                local.feather = kind == .darkAreas ? 0.2 : 0.35
                local.adjust = PhotoAdjust().adding(step.adjust, scale: smart.strength)
                out.masks.append(local)
            } else {
                out.adjust = out.adjust.adding(step.adjust, scale: smart.strength)
                if let bands = step.hsl, bands.count == out.hsl.count {
                    for i in out.hsl.indices { out.hsl[i] = out.hsl[i].adding(bands[i], scale: smart.strength) }
                }
                // The user's own curves win; otherwise the steps' curve changes add up.
                if let curves = step.curves, self.curves.isIdentity {
                    out.curves = out.curves.adding(curves, scale: smart.strength)
                }
            }
        }
        if let preset = smart.preset, out.preset == nil {
            out.preset = preset
            out.presetAmount = smart.presetAmount * smart.strength
        }
        return out
    }

    var isDefault: Bool { self == PhotoEdits() }
    var hasLUT: Bool { !curves.isIdentity || hsl.contains { !$0.isNeutral } }
    var needsSubjectMask: Bool { cutout.enabled || masks.contains { $0.enabled && ($0.kind == .subject || $0.kind == .background) } }
    var needsPersonMask: Bool { masks.contains { $0.enabled && $0.kind == .person } }
    var needsSkyMask: Bool { masks.contains { $0.enabled && $0.kind == .sky } }
    var needsFaceMask: Bool { masks.contains { $0.enabled && $0.kind == .faces } }
    var needsDarkAreasMask: Bool { masks.contains { $0.enabled && $0.kind == .darkAreas } }
}

// MARK: - Presets

struct PhotoPreset: Identifiable {
    let key: String
    let title: String
    var adjust = PhotoAdjust()
    /// Optional Core Image photo effect applied first.
    var effect: String?
    var id: String { key }

    static let all: [PhotoPreset] = {
        func make(_ key: String, _ title: String, effect: String? = nil, _ tweak: (inout PhotoAdjust) -> Void = { _ in }) -> PhotoPreset {
            var adjust = PhotoAdjust()
            tweak(&adjust)
            return PhotoPreset(key: key, title: title, adjust: adjust, effect: effect)
        }
        return [
            make("warmFilm", "Phim ấm") { $0.temperature = 28; $0.contrast = 0.15; $0.blacks = 0.35; $0.grain = 0.25; $0.saturation = -0.08 },
            make("coolFilm", "Phim lạnh") { $0.temperature = -26; $0.tint = -6; $0.contrast = 0.12; $0.blacks = 0.3; $0.grain = 0.2 },
            make("portrait", "Chân dung mềm") { $0.exposure = 0.15; $0.contrast = -0.12; $0.highlights = -0.35; $0.temperature = 10; $0.clarity = 0 },
            make("vivid", "Phong cảnh rực") { $0.vibrance = 0.55; $0.contrast = 0.2; $0.clarity = 0.4; $0.highlights = -0.3 },
            make("golden", "Giờ vàng") { $0.temperature = 42; $0.tint = 10; $0.exposure = 0.1; $0.vibrance = 0.2 },
            make("bright", "Tươi sáng") { $0.exposure = 0.3; $0.shadows = 0.3; $0.vibrance = 0.3 },
            make("cinematic", "Điện ảnh") { $0.temperature = -10; $0.contrast = 0.28; $0.saturation = -0.15; $0.highlights = -0.2; $0.vignette = 0.3 },
            make("moody", "Trầm") { $0.exposure = -0.3; $0.contrast = 0.2; $0.saturation = -0.3; $0.vignette = 0.5 },
            make("matte", "Mờ lì") { $0.blacks = 0.45; $0.contrast = -0.1; $0.saturation = -0.1 },
            make("bw", "Đen trắng") { $0.saturation = -1; $0.contrast = 0.35 },
            make("noir", "Noir", effect: "CIPhotoEffectNoir"),
            make("tonal", "Đen trắng dịu", effect: "CIPhotoEffectTonal"),
            make("chrome", "Chrome", effect: "CIPhotoEffectChrome"),
            make("fade", "Phai màu", effect: "CIPhotoEffectFade"),
            make("instant", "Polaroid", effect: "CIPhotoEffectInstant"),
            make("vintage", "Cổ điển", effect: "CIPhotoEffectTransfer") { $0.blacks = 0.2; $0.grain = 0.3 }
        ]
    }()

    static func preset(_ key: String?) -> PhotoPreset? { all.first { $0.key == key } }
}

/// A look the user saved: adjustments, curves and colour bands.
struct UserPhotoPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var adjust: PhotoAdjust
    var curves: ToneCurves
    var hsl: [HSLBand]
}

/// User presets in `Application Support/TransTools/Presets.json` (included in backups).
enum UserPresetStore {
    static var url: URL {
        if AppDataGuard.isRunningTests {
            return FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsTestPresets-\(ProcessInfo.processInfo.processIdentifier).json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("TransTools/Presets.json")
    }

    static func load() -> [UserPhotoPreset] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([UserPhotoPreset].self, from: data)) ?? []
    }

    static func save(_ presets: [UserPhotoPreset]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(presets) { try? data.write(to: url, options: .atomic) }
    }
}

// MARK: - Processing

enum PhotoProcessor {
    /// Global adjustments on a Core Image image (extent unchanged).
    static func apply(_ a: PhotoAdjust, to image: CIImage) -> CIImage {
        guard !a.isNeutral else { return image }
        let extent = image.extent
        var out = image
        if abs(a.exposure) > 0.001 {
            let f = CIFilter.exposureAdjust(); f.inputImage = out; f.ev = Float(a.exposure); out = f.outputImage ?? out
        }
        if abs(a.temperature) > 0.01 || abs(a.tint) > 0.01 {
            let f = CIFilter.temperatureAndTint(); f.inputImage = out
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: 6500 - a.temperature * 25, y: a.tint * 0.5)
            out = f.outputImage ?? out
        }
        if abs(a.highlights) > 0.001 || abs(a.shadows) > 0.001 {
            let f = CIFilter.highlightShadowAdjust(); f.inputImage = out
            f.highlightAmount = Float(1 + min(0, a.highlights))
            f.shadowAmount = Float(a.shadows)
            out = f.outputImage ?? out
        }
        if abs(a.whites) > 0.001 || abs(a.blacks) > 0.001 || a.highlights > 0.001 {
            let f = CIFilter.toneCurve(); f.inputImage = out
            let low = a.blacks >= 0 ? CGPoint(x: 0, y: a.blacks * 0.12) : CGPoint(x: -a.blacks * 0.12, y: 0)
            let high = a.whites >= 0 ? CGPoint(x: 1 - a.whites * 0.12, y: 1) : CGPoint(x: 1, y: 1 + a.whites * 0.12)
            f.point0 = low
            f.point1 = CGPoint(x: 0.25, y: 0.25)
            f.point2 = CGPoint(x: 0.5, y: 0.5)
            f.point3 = CGPoint(x: 0.75, y: 0.75 + max(0, a.highlights) * 0.08)
            f.point4 = high
            out = f.outputImage ?? out
        }
        if abs(a.contrast) > 0.001 || abs(a.saturation) > 0.001 {
            let f = CIFilter.colorControls(); f.inputImage = out
            f.contrast = Float(1 + a.contrast * 0.5)
            f.saturation = Float(max(0, 1 + a.saturation))
            f.brightness = 0
            out = f.outputImage ?? out
        }
        if abs(a.vibrance) > 0.001 {
            let f = CIFilter.vibrance(); f.inputImage = out; f.amount = Float(a.vibrance); out = f.outputImage ?? out
        }
        if a.noiseReduction > 0.001 {
            let f = CIFilter.noiseReduction(); f.inputImage = out
            f.noiseLevel = Float(0.04 * a.noiseReduction); f.sharpness = 0.4
            out = f.outputImage ?? out
        }
        if a.clarity > 0.001 {
            let f = CIFilter.unsharpMask(); f.inputImage = out
            f.radius = Float(max(extent.width, extent.height) / 60); f.intensity = Float(a.clarity * 0.7)
            out = f.outputImage ?? out
        }
        if a.sharpness > 0.001 {
            let f = CIFilter.sharpenLuminance(); f.inputImage = out; f.sharpness = Float(a.sharpness * 1.2); out = f.outputImage ?? out
        }
        if a.vignette > 0.001 {
            let f = CIFilter.vignetteEffect(); f.inputImage = out
            f.center = CGPoint(x: extent.midX, y: extent.midY)
            f.radius = Float(max(extent.width, extent.height) * 0.62)
            f.intensity = Float(a.vignette)
            f.falloff = 0.5
            out = f.outputImage ?? out
        }
        if a.grain > 0.001, let noise = CIFilter.randomGenerator().outputImage {
            // Grey, low-contrast noise mixed in with soft light.
            let grey = noise.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputGVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputBVector": CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: a.grain * 0.5)
            ]).cropped(to: extent)
            out = grey.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: out])
        }
        return out.cropped(to: extent)
    }

    /// Preset, global adjustments, curves and colour bands.
    static func applyGlobal(_ photo: PhotoEdits, to image: CIImage) -> CIImage {
        var out = image
        if let preset = PhotoPreset.preset(photo.preset), photo.presetAmount > 0.001 {
            var styled = out
            if let effect = preset.effect, let f = CIFilter(name: effect) {
                f.setValue(styled, forKey: kCIInputImageKey)
                styled = f.outputImage?.cropped(to: out.extent) ?? styled
            }
            styled = apply(preset.adjust, to: styled)
            if photo.presetAmount >= 0.999 {
                out = styled
            } else {
                let blend = CIFilter.dissolveTransition()
                blend.inputImage = out
                blend.targetImage = styled
                blend.time = Float(photo.presetAmount)
                out = blend.outputImage?.cropped(to: out.extent) ?? styled
            }
        }
        out = apply(photo.adjust, to: out)
        if photo.hasLUT, let cube = ColorCube.make(curves: photo.curves, hsl: photo.hsl) {
            let f = CIFilter.colorCubeWithColorSpace()
            f.inputImage = out
            f.cubeDimension = Float(ColorCube.size)
            f.cubeData = cube
            f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
            out = f.outputImage?.cropped(to: out.extent) ?? out
        }
        return out
    }
}

/// A 3D colour lookup table from tone curves and HSL bands, cached by its settings.
enum ColorCube {
    static let size = 32
    private static let cache = NSCache<NSString, NSData>()

    static func make(curves: ToneCurves, hsl: [HSLBand]) -> Data? {
        let key = "\(curves)-\(hsl)" as NSString
        if let cached = cache.object(forKey: key) { return cached as Data }
        let n = size
        var data = [Float](repeating: 0, count: n * n * n * 4)
        let rgb = Curve(curves.rgb), red = Curve(curves.red), green = Curve(curves.green), blue = Curve(curves.blue)
        let bandsActive = hsl.contains { !$0.isNeutral }
        var index = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    var cr = red.value(rgb.value(Double(r) / Double(n - 1)))
                    var cg = green.value(rgb.value(Double(g) / Double(n - 1)))
                    var cb = blue.value(rgb.value(Double(b) / Double(n - 1)))
                    if bandsActive { (cr, cg, cb) = applyBands(hsl, r: cr, g: cg, b: cb) }
                    data[index] = Float(cr); data[index + 1] = Float(cg); data[index + 2] = Float(cb); data[index + 3] = 1
                    index += 4
                }
            }
        }
        let result = data.withUnsafeBufferPointer { Data(buffer: $0) }
        cache.setObject(result as NSData, forKey: key)
        return result
    }

    /// Monotone-ish interpolation through five evenly spaced points.
    struct Curve {
        let ys: [Double]
        init(_ ys: [Double]) { self.ys = ys.count == 5 ? ys : ToneCurves.identity }
        var isIdentity: Bool { ys == ToneCurves.identity }
        func value(_ x: Double) -> Double {
            guard !isIdentity else { return x }
            let t = min(max(x, 0), 1) * 4
            let i = min(3, Int(t))
            let f = t - Double(i)
            // Catmull-Rom between points i and i+1, clamped at the ends.
            let p0 = ys[max(0, i - 1)], p1 = ys[i], p2 = ys[i + 1], p3 = ys[min(4, i + 2)]
            let v = 0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (-p0 + 3 * p1 - 3 * p2 + p3) * f * f * f)
            return min(max(v, 0), 1)
        }
    }

    static func applyBands(_ bands: [HSLBand], r: Double, g: Double, b: Double) -> (Double, Double, Double) {
        var (h, s, l) = rgbToHSL(r, g, b)
        guard s > 0.0001 else { return (r, g, b) }
        var dh = 0.0, ds = 0.0, dl = 0.0
        for color in HSLColor.allCases {
            let band = bands[color.rawValue]
            guard !band.isNeutral else { continue }
            var distance = abs(h - color.hue)
            distance = min(distance, 360 - distance)
            let weight = max(0, 1 - distance / 45)
            guard weight > 0 else { continue }
            dh += band.hue * 30 * weight
            ds += band.saturation * weight
            dl += band.lightness * 0.25 * weight * s
        }
        h = (h + dh).truncatingRemainder(dividingBy: 360)
        if h < 0 { h += 360 }
        s = min(max(s * (1 + ds), 0), 1)
        l = min(max(l + dl, 0), 1)
        return hslToRGB(h, s, l)
    }

    static func rgbToHSL(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let maxV = max(r, g, b), minV = min(r, g, b)
        let l = (maxV + minV) / 2
        guard maxV != minV else { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        if maxV == r { h = (g - b) / d + (g < b ? 6 : 0) } else if maxV == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        return (h, s, l)
    }

    static func hslToRGB(_ h: Double, _ s: Double, _ l: Double) -> (Double, Double, Double) {
        guard s > 0 else { return (l, l, l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 0.5 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        let hk = h / 360
        return (channel(hk + 1.0 / 3), channel(hk), channel(hk - 1.0 / 3))
    }
}

// MARK: - Smart edit

/// One step of a smart edit, shown as a switch in the editor.
struct SmartEditStep: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    /// Why, in the user's words ("mặt bị tối do ngược sáng").
    var reason: String = ""
    var enabled = true
    /// nil for the whole photo, otherwise the detected region it applies to.
    var region: MaskKind?
    var adjust = PhotoAdjust()
    /// Colour bands and tone curves (whole-photo steps only), scaled by the strength like `adjust`.
    var hsl: [HSLBand]?
    var curves: ToneCurves?

    /// Stable region id, so the same step always maps to the same rendered region.
    var regionID: UUID {
        var hasher = Hasher()
        hasher.combine(id)
        let seed = UInt64(bitPattern: Int64(hasher.finalize()))
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 { bytes[i] = UInt8(truncatingIfNeeded: seed >> (UInt64(i) * 8)); bytes[15 - i] = bytes[i] ^ 0x5A }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// The result of "Chỉnh thông minh": what the photo is, what to do and how strongly.
struct SmartEditState: Codable, Equatable {
    enum Source: String, Codable { case cloud, device, vision }
    var source: Source = .vision
    var providerName: String?
    var summary = ""
    var intent = ""
    var steps: [SmartEditStep] = []
    var preset: String?
    var presetAmount = 0.0
    /// 0…1, scales every step.
    var strength = 1.0
    var scoreBefore: Double?
    var scoreAfter: Double?
    /// The look this plan was graded in (`GradeStyle`), and the other looks tried, to switch to.
    var style: String?
    var alternatives: [SmartEditState]?

    var sourceTitle: String {
        switch source {
        case .cloud:
            if let providerName, !providerName.isEmpty { return "Cloud AI · \(providerName)" }
            return "Apple Intelligence · Studio"
        case .device:
            if let providerName, !providerName.isEmpty { return "Apple Intelligence · \(providerName)" }
            return "Apple Intelligence · trên máy"
        case .vision:
            return "Phân tích trên máy"
        }
    }
}

// MARK: - Object removal

/// One removal ("Xoá vật thể"). The filled pixels live in a PNG next to the photo, so the
/// original is never touched and the model never runs again when the photo reopens.
struct EraseLayer: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var enabled = true
    /// Patch area in the oriented original's pixels (top-left origin).
    var rect: CGRect
    /// Width of the oriented original the patch was made for (previews scale from it).
    var baseWidth: Int
    /// Orientation it was made for; after a rotation the patch is not shown (but kept).
    var orientation: [Double]
    /// LaMa or the quick fill.
    var usedModel = true
}
