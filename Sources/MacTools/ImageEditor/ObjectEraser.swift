import SharedCore
import AppKit
import CoreImage
import OnnxRuntimeBindings

// MARK: - Model file

/// The LaMa inpainting model (Apache-2.0, ~208MB), downloaded on demand and checked by SHA-256.
@MainActor
final class EraserModelStore: ObservableObject {
    static let shared = EraserModelStore()

    enum State: Equatable {
        case notInstalled, downloading(Double), ready, failed(String)
    }

    @Published private(set) var state: State = .notInstalled

    nonisolated static let artifact = ModelArtifact(
        path: "lama_fp32.onnx",
        source: .huggingFace(repository: "Carve/LaMa-ONNX", revision: "c3c0c9e468934d62e79c329e35d82dd09ff8c444", path: "lama_fp32.onnx"),
        bytes: 208_044_816,
        sha256: "1faef5301d78db7dda502fe59966957ec4b79dd64e16f03ed96913c7a4eb68d6")

    nonisolated static var modelURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools/Models/lama/lama_fp32.onnx")
    }

    nonisolated static var isInstalled: Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: modelURL.path)[.size] as? NSNumber)?.int64Value
        return size == artifact.bytes
    }

    var isReady: Bool { state == .ready }

    private init() {
        state = Self.isInstalled ? .ready : .notInstalled
    }

    func download() {
        if case .downloading = state { return }
        state = .downloading(0)
        Task {
            do {
                try await ModelDownloadManager.shared.fetch(Self.artifact, destination: Self.modelURL) { progress in
                    Task { @MainActor in
                        if case .downloading = EraserModelStore.shared.state { EraserModelStore.shared.state = .downloading(progress) }
                    }
                }
                state = .ready
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

// MARK: - LaMa on ONNX Runtime

/// LaMa takes a 512×512 RGB image (0…1) and a 512×512 mask (1 = fill) and returns the
/// filled image. One session is kept and runs are serialised.
final class LaMaInpainter: @unchecked Sendable {
    static let shared = LaMaInpainter()
    static let side = 512

    private let lock = NSLock()
    private var env: ORTEnv?
    private var session: ORTSession?
    private var inputNames: [String] = []
    private var outputName = "output"
    /// Whether the model returns 0…255 (the usual export) rather than 0…1.
    private var outputIs255: Bool?

    private func ready(_ url: URL) throws -> ORTSession {
        if let session { return session }
        let env = try ORTEnv(loggingLevel: .warning)
        let options = try ORTSessionOptions()
        try options.setIntraOpNumThreads(Int32(min(8, max(2, ProcessInfo.processInfo.activeProcessorCount - 2))))
        try options.setGraphOptimizationLevel(.all)
        let session = try ORTSession(env: env, modelPath: url.path, sessionOptions: options)
        inputNames = try session.inputNames()
        outputName = try session.outputNames().first ?? "output"
        self.env = env
        self.session = session
        return session
    }

    /// Input and output names, for checks and tests.
    func describe(modelURL: URL) throws -> (inputs: [String], outputs: [String]) {
        lock.lock(); defer { lock.unlock() }
        let session = try ready(modelURL)
        return (try session.inputNames(), try session.outputNames())
    }

    /// Fills `mask` (512×512, 255 = fill) in `image` (512×512).
    func inpaint(image: CGImage, mask: [UInt8], modelURL: URL = EraserModelStore.modelURL) throws -> CGImage {
        lock.lock(); defer { lock.unlock() }
        let side = Self.side
        let session = try ready(modelURL)
        guard let pixels = RGBAImage(image, width: side, height: side), mask.count == side * side else { throw ModelManagerError.invalidArtifact }

        var rgb = [Float](repeating: 0, count: 3 * side * side)
        var hole = [Float](repeating: 0, count: side * side)
        for i in 0..<(side * side) {
            rgb[i] = Float(pixels.data[i * 4]) / 255
            rgb[side * side + i] = Float(pixels.data[i * 4 + 1]) / 255
            rgb[2 * side * side + i] = Float(pixels.data[i * 4 + 2]) / 255
            hole[i] = mask[i] > 127 ? 1 : 0
        }
        let imageValue = try ORTValue(tensorData: NSMutableData(bytes: rgb, length: rgb.count * MemoryLayout<Float>.size),
                                      elementType: .float, shape: [1, 3, NSNumber(value: side), NSNumber(value: side)])
        let maskValue = try ORTValue(tensorData: NSMutableData(bytes: hole, length: hole.count * MemoryLayout<Float>.size),
                                     elementType: .float, shape: [1, 1, NSNumber(value: side), NSNumber(value: side)])
        let imageName = inputNames.first { $0.lowercased().contains("image") } ?? inputNames.first ?? "image"
        let maskName = inputNames.first { $0.lowercased().contains("mask") } ?? inputNames.last ?? "mask"
        let outputs = try session.run(withInputs: [imageName: imageValue, maskName: maskValue], outputNames: [outputName], runOptions: nil)
        guard let output = outputs[outputName] else { throw ModelManagerError.invalidArtifact }
        let data = try output.tensorData() as Data
        let values: [Float] = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        guard values.count >= 3 * side * side else { throw ModelManagerError.invalidArtifact }
        if outputIs255 == nil { outputIs255 = (values.max() ?? 0) > 2 }
        let scale: Float = outputIs255 == true ? 1 : 255

        var out = [UInt8](repeating: 255, count: side * side * 4)
        for i in 0..<(side * side) {
            out[i * 4] = UInt8(max(0, min(255, values[i] * scale)))
            out[i * 4 + 1] = UInt8(max(0, min(255, values[side * side + i] * scale)))
            out[i * 4 + 2] = UInt8(max(0, min(255, values[2 * side * side + i] * scale)))
        }
        guard let result = RGBAImage(width: side, height: side, data: out).cgImage else { throw ModelManagerError.invalidArtifact }
        return result
    }
}

// MARK: - Region handling (no model needed)

/// 8-bit RGBA pixels, top row first.
struct RGBAImage {
    let width: Int
    let height: Int
    var data: [UInt8]

    init(width: Int, height: Int, data: [UInt8]) {
        self.width = width; self.height = height; self.data = data
    }

    /// Draws `image` into a `width × height` bitmap (resizing it).
    init?(_ image: CGImage, width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        self.width = width; self.height = height; data = buffer
    }

    var cgImage: CGImage? {
        var bytes = data
        guard let provider = CGDataProvider(data: Data(bytes: &bytes, count: bytes.count) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A grey mask (0…255, 255 = erase), top row first.
struct EraseMask: Equatable {
    let width: Int
    let height: Int
    var values: [UInt8]

    /// Pixel bounds of the marked area (top-left origin), or nil when empty.
    var bounds: CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where values[y * width + x] > 127 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// The mask resampled to `w × h` (nearest, then thresholded).
    func resized(_ w: Int, _ h: Int, from rect: CGRect) -> EraseMask {
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let sy = min(height - 1, max(0, Int(rect.minY + (CGFloat(y) + 0.5) * rect.height / CGFloat(h))))
            for x in 0..<w {
                let sx = min(width - 1, max(0, Int(rect.minX + (CGFloat(x) + 0.5) * rect.width / CGFloat(w))))
                out[y * w + x] = values[sy * width + sx] > 127 ? 255 : 0
            }
        }
        return EraseMask(width: w, height: h, values: out)
    }

    /// Grown by `radius` pixels, so the fill also covers the object's soft edge.
    func dilated(_ radius: Int) -> EraseMask {
        guard radius > 0 else { return self }
        var out = values
        for y in 0..<height {
            for x in 0..<width where values[y * width + x] > 127 {
                for dy in -radius...radius {
                    let ny = y + dy
                    guard ny >= 0, ny < height else { continue }
                    for dx in -radius...radius {
                        let nx = x + dx
                        guard nx >= 0, nx < width, dx * dx + dy * dy <= radius * radius else { continue }
                        out[ny * width + nx] = 255
                    }
                }
            }
        }
        return EraseMask(width: width, height: height, values: out)
    }

    /// 0…1 weights with a feathered edge, for blending the fill in.
    func feathered(_ radius: Int) -> [Float] {
        var weights = values.map { Float($0) / 255 }
        guard radius > 0 else { return weights }
        for _ in 0..<2 {
            var next = weights
            for y in 0..<height {
                for x in 0..<width {
                    var sum: Float = 0, n: Float = 0
                    for dy in -radius...radius { for dx in -radius...radius {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                        sum += weights[ny * width + nx]; n += 1
                    } }
                    next[y * width + x] = sum / n
                }
            }
            weights = next
        }
        // Keep the marked area fully replaced; only the outside edge fades.
        for i in 0..<weights.count where values[i] > 127 { weights[i] = 1 }
        return weights
    }
}

enum ObjectEraser {
    /// A patch to lay over the original: the filled pixels of `rect` (pixel space, top-left origin).
    struct Patch {
        let rect: CGRect
        let image: CGImage
    }

    /// The square around the mask that gives the model context: about 2.5× the object,
    /// at least 256px, kept inside the image.
    static func contextRect(around bounds: CGRect, imageWidth: Int, imageHeight: Int) -> CGRect {
        let side = min(CGFloat(max(imageWidth, imageHeight)), max(256, max(bounds.width, bounds.height) * 2.5))
        let w = min(side, CGFloat(imageWidth)), h = min(side, CGFloat(imageHeight))
        var x = bounds.midX - w / 2, y = bounds.midY - h / 2
        x = min(max(0, x), CGFloat(imageWidth) - w)
        y = min(max(0, y), CGFloat(imageHeight) - h)
        return CGRect(x: x.rounded(.down), y: y.rounded(.down), width: w.rounded(.down), height: h.rounded(.down))
    }

    /// Erases `mask` (same size as `image`) and returns the patch for its context rect.
    /// `fill` gets a square crop and its mask at the model size and returns the filled crop.
    static func erase(image: CGImage, mask: EraseMask, modelSide: Int = LaMaInpainter.side,
                      fill: (CGImage, EraseMask) throws -> CGImage) throws -> Patch? {
        guard mask.width == image.width, mask.height == image.height, let bounds = mask.bounds else { return nil }
        let rect = contextRect(around: bounds, imageWidth: image.width, imageHeight: image.height)
        guard let crop = image.cropping(to: rect), let cropModel = RGBAImage(crop, width: modelSide, height: modelSide)?.cgImage else { return nil }
        let modelMask = mask.resized(modelSide, modelSide, from: rect).dilated(max(2, modelSide / 128))
        let filled = try fill(cropModel, modelMask)

        // Back to the crop's size and blended through a soft mask, so no seam shows.
        let w = Int(rect.width), h = Int(rect.height)
        guard let original = RGBAImage(crop, width: w, height: h), let result = RGBAImage(filled, width: w, height: h) else { return nil }
        let local = mask.resized(w, h, from: rect).dilated(max(2, w / 160))
        let weights = local.feathered(max(1, w / 200))
        var out = original.data
        for i in 0..<(w * h) {
            let a = weights[i]
            guard a > 0 else { continue }
            for c in 0..<3 {
                out[i * 4 + c] = UInt8(Float(original.data[i * 4 + c]) * (1 - a) + Float(result.data[i * 4 + c]) * a)
            }
            out[i * 4 + 3] = 255
        }
        guard let patch = RGBAImage(width: w, height: h, data: out).cgImage else { return nil }
        return Patch(rect: rect, image: patch)
    }

    /// Without the model: fills the hole from its edges inward (good for dust, thin wires, dots).
    static func quickFill(_ image: CGImage, _ mask: EraseMask) -> CGImage {
        guard var px = RGBAImage(image, width: mask.width, height: mask.height) else { return image }
        let w = mask.width, h = mask.height
        var known = mask.values.map { $0 <= 127 }
        var remaining = known.filter { !$0 }.count
        var guardRounds = max(w, h)
        while remaining > 0, guardRounds > 0 {
            guardRounds -= 1
            var updates: [(Int, [Int])] = []
            for y in 0..<h {
                for x in 0..<w where !known[y * w + x] {
                    var sum = [0, 0, 0], n = 0
                    for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)] {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, nx < w, ny >= 0, ny < h, known[ny * w + nx] else { continue }
                        let j = (ny * w + nx) * 4
                        sum[0] += Int(px.data[j]); sum[1] += Int(px.data[j + 1]); sum[2] += Int(px.data[j + 2]); n += 1
                    }
                    if n > 0 { updates.append((y * w + x, sum.map { $0 / n })) }
                }
            }
            if updates.isEmpty { break }
            for (i, color) in updates {
                px.data[i * 4] = UInt8(color[0]); px.data[i * 4 + 1] = UInt8(color[1]); px.data[i * 4 + 2] = UInt8(color[2])
                px.data[i * 4 + 3] = 255
                known[i] = true
            }
            remaining -= updates.count
        }
        return px.cgImage ?? image
    }
}

// MARK: - Patch files

/// Where removal patches are stored: `Screenshots/<photo id>/erasures/<layer id>.png` for
/// library photos, a temporary folder otherwise (and under tests).
enum ErasePatchStore {
    private static let cache = NSCache<NSString, CGImage>()

    static func folder(for key: String) -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let library = support.appendingPathComponent("TransTools/Screenshots/\(key)", isDirectory: true)
        if !AppDataGuard.isRunningTests, UUID(uuidString: key) != nil, FileManager.default.fileExists(atPath: library.path) {
            return library.appendingPathComponent("erasures", isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("TransToolsErasures/\(key)", isDirectory: true)
    }

    static func url(key: String, layer: UUID) -> URL {
        folder(for: key).appendingPathComponent("\(layer.uuidString).png")
    }

    static func save(_ image: CGImage, key: String, layer: UUID) throws {
        let url = url(key: key, layer: layer)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        cache.setObject(image, forKey: url.path as NSString)
    }

    static func load(key: String, layer: UUID) -> CGImage? {
        let url = url(key: key, layer: layer)
        if let cached = cache.object(forKey: url.path as NSString) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache.setObject(image, forKey: url.path as NSString)
        return image
    }

    /// The image with every enabled patch laid over it (any resolution of the same oriented photo).
    static func apply(_ layers: [EraseLayer], to image: CGImage, key: String?, orientation: [Double]) -> CGImage {
        let active = layers.filter { $0.enabled && $0.orientation == orientation }
        guard let key, !active.isEmpty else { return image }
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for layer in active {
            guard let patch = load(key: key, layer: layer.id), layer.baseWidth > 0 else { continue }
            let s = CGFloat(w) / CGFloat(layer.baseWidth)
            let r = CGRect(x: layer.rect.minX * s, y: layer.rect.minY * s, width: layer.rect.width * s, height: layer.rect.height * s)
            // Pixel rows run top-down in the layer; CoreGraphics draws bottom-up.
            ctx.draw(patch, in: CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height))
        }
        return ctx.makeImage() ?? image
    }
}
