import AppKit
import AVFoundation
import CoreImage
import Speech
import Vision

/// Everything the compositor needs to draw a reel frame; built once per composition and
/// only read afterwards, so it is shared across the render threads.
final class ReelRenderSettings: @unchecked Sendable {
    let project: ReelProject
    let size: CGSize
    let starts: [Double]
    let transitions: [Double]
    /// Rotation that makes each video clip's frames upright.
    let orientations: [UUID: CGImagePropertyOrientation]
    /// Decoded photos, already upright.
    let photos: [UUID: CIImage]
    let colorEdits: PhotoEdits?
    let burnTexts: Bool
    private let placementLock = NSLock()
    private var placementOverrides: [UUID: ReelClip] = [:]
    private var _bypassEffects = false
    var bypassEffects: Bool {
        get { placementLock.lock(); defer { placementLock.unlock() }; return _bypassEffects }
        set { placementLock.lock(); defer { placementLock.unlock() }; _bypassEffects = newValue }
    }
    var displayClips: [ReelClip] {
        placementLock.lock(); defer { placementLock.unlock() }
        return project.compositionClips.map { placementOverrides[$0.id] ?? $0 }
    }
    func updatePlacements(_ clips: [ReelClip]) {
        placementLock.lock(); defer { placementLock.unlock() }
        placementOverrides = Dictionary(uniqueKeysWithValues: clips.map { ($0.id, $0) })
    }
    private let textLock = NSLock()
    private var textImages: [String: CIImage] = [:]
    private let maskLock = NSLock()
    private var subjectCutouts: [UUID: CIImage?] = [:]

    init(project: ReelProject, size: CGSize, orientations: [UUID: CGImagePropertyOrientation], photos: [UUID: CIImage], burnTexts: Bool = true) {
        self.project = project
        self.size = size
        starts = project.compositionStarts
        transitions = project.compositionClips.indices.map { index in
            if project.clips.indices.contains(index) { return project.transitionLength(at: index) }
            let overlay = project.overlays[index-project.clips.count]
            guard let anchor = overlay.anchorClipID, let parent = project.clips.firstIndex(where: { $0.id == anchor }) else { return 0 }
            return project.transitionLength(at: parent)
        }
        self.orientations = orientations
        self.photos = photos
        self.burnTexts = burnTexts
        if let key = ReelColorLook.canonical(project.colorPreset), PhotoPreset.preset(key) != nil {
            var edits = PhotoEdits()
            edits.preset = key
            colorEdits = edits
        } else {
            colorEdits = nil
        }
    }

    /// Generates and caches an AI foreground subject cutout (`CIImage` with alpha) for 2.5D Parallax and Depth Text.
    func subjectCutout(for clipID: UUID, source: CIImage) -> CIImage? {
        maskLock.lock()
        if let cached = subjectCutouts[clipID] {
            maskLock.unlock()
            return cached
        }
        maskLock.unlock()

        let cutout = Self.makeSubjectCutout(from: source)
        maskLock.lock()
        subjectCutouts[clipID] = cutout
        maskLock.unlock()
        return cutout
    }

    private static func makeSubjectCutout(from source: CIImage) -> CIImage? {
        let extent = source.extent
        guard extent.width > 16, extent.height > 16 else { return nil }
        let handler = VNImageRequestHandler(ciImage: source, options: [:])
        if #available(macOS 14.0, *) {
            let fgRequest = VNGenerateForegroundInstanceMaskRequest()
            if (try? handler.perform([fgRequest])) != nil,
               let obs = fgRequest.results?.first,
               !obs.allInstances.isEmpty,
               let maskBuffer = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) {
                let maskCI = CIImage(cvPixelBuffer: maskBuffer)
                    .transformed(by: CGAffineTransform(
                        scaleX: extent.width / CGFloat(CVPixelBufferGetWidth(maskBuffer)),
                        y: extent.height / CGFloat(CVPixelBufferGetHeight(maskBuffer))
                    ))
                    .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
                let clear = CIImage.empty().cropped(to: extent)
                return source.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: clear,
                    kCIInputMaskImageKey: maskCI
                ]).cropped(to: extent)
            }
        }
        let personReq = VNGeneratePersonSegmentationRequest()
        personReq.qualityLevel = .balanced
        guard (try? handler.perform([personReq])) != nil,
              let maskBuffer = personReq.results?.first?.pixelBuffer else { return nil }
        let maskCI = CIImage(cvPixelBuffer: maskBuffer)
            .transformed(by: CGAffineTransform(
                scaleX: extent.width / CGFloat(CVPixelBufferGetWidth(maskBuffer)),
                y: extent.height / CGFloat(CVPixelBufferGetHeight(maskBuffer))
            ))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let clear = CIImage.empty().cropped(to: extent)
        return source.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: clear,
            kCIInputMaskImageKey: maskCI
        ]).cropped(to: extent)
    }

    func textImage(_ text: ReelText, time: Double) -> CIImage? {
        let effective = ReelRenderer.visibleText(for: text, time: time)
        let key = "\(effective.cacheSignature)|\(Int(size.width))"
        textLock.lock(); defer { textLock.unlock() }
        if let cached = textImages[key] { return cached }
        let image = ReelTextRenderer.image(effective, width: size.width)
        if let image {
            if textImages.count > 120 { textImages.removeAll() }
            textImages[key] = image
        }
        return image
    }
}

/// One stretch of the reel during which the same clips are on screen.
final class ReelInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    struct Layer { let clip: Int; let trackID: CMPersistentTrackID? }
    var timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let layers: [Layer]
    let settings: ReelRenderSettings

    init(timeRange: CMTimeRange, layers: [Layer], settings: ReelRenderSettings) {
        self.timeRange = timeRange
        self.layers = layers
        self.settings = settings
        requiredSourceTrackIDs = layers.compactMap(\.trackID).map { NSNumber(value: $0) }
    }
}

final class ReelVideoCompositor: NSObject, AVVideoCompositing {
    let sourcePixelBufferAttributes: [String: Any]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    let requiredPixelBufferAttributesForRenderContext: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true]
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let queue = DispatchQueue(label: "TransTools.reel.render", qos: .userInitiated)
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async {
            guard let instruction = request.videoCompositionInstruction as? ReelInstruction, let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: NSError(domain: "ReelRender", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không đọc được khung hình."])); return
            }
            let settings = instruction.settings
            var frames: [Int: CIImage] = [:]
            for layer in instruction.layers {
                guard let trackID = layer.trackID, let buffer = request.sourceFrame(byTrackID: trackID) else { continue }
                let clip = settings.project.compositionClips[layer.clip]
                frames[layer.clip] = DemoRenderer.upright(CIImage(cvPixelBuffer: buffer), orientation: settings.orientations[clip.id] ?? .up)
            }
            let image = ReelRenderer.render(time: request.compositionTime.seconds, clips: instruction.layers.map(\.clip), frames: frames, settings: settings)
            self.context.render(image, to: output, bounds: CGRect(origin: .zero, size: settings.size), colorSpace: self.colorSpace)
            request.finish(withComposedVideoFrame: output)
        }
    }
    func cancelAllPendingVideoCompositionRequests() { queue.sync {} }
}

/// Draws one reel frame: clips framed into the canvas, transitions, colour, optical FX and text.
enum ReelRenderer {
    static func render(time: Double, clips layers: [Int], frames: [Int: CIImage], settings: ReelRenderSettings) -> CIImage {
        let canvas = CGRect(origin: .zero, size: settings.size)
        let clips = settings.displayClips
        let bypass = settings.bypassEffects
        var out = CIImage(color: .black).cropped(to: canvas)
        let mainCount = settings.project.clips.count
        let activeTexts = settings.burnTexts
            ? settings.project.texts.filter { time >= $0.start && time < $0.start + $0.duration }
            : []
        let hasBehindSubjectText = !bypass && activeTexts.contains(where: \.behindSubject)
        var topSubjectOverlay: CIImage?

        func parentIndex(_ index: Int) -> Int? {
            if index < mainCount { return index }
            guard settings.project.overlays.indices.contains(index-mainCount), let anchor = settings.project.overlays[index-mainCount].anchorClipID else { return nil }
            return settings.project.clips.firstIndex { $0.id == anchor }
        }
        func order(_ index: Int) -> Double {
            if index < mainCount { return Double(index) }
            if let parent = parentIndex(index) { return Double(parent) + Double(index-mainCount+1)/Double(settings.project.overlays.count+1) }
            return Double(mainCount+index)
        }
        for index in layers.sorted(by: { order($0) < order($1) }) where clips.indices.contains(index) {
            let clip = clips[index]
            guard let source = clip.kind == .photo ? settings.photos[clip.id] : frames[index] else { continue }
            let local = time - settings.starts[index]
            let view = clip.viewport.flatMap { $0.valid ? $0 : nil } ?? ReelViewport()
            let region = CGRect(x: view.x * canvas.width, y: (1 - view.y - view.height) * canvas.height,
                                width: view.width * canvas.width, height: view.height * canvas.height)
            var layer = place(source, clip: clip, local: local, in: region.size, settings: bypass ? nil : settings)
                .cropped(to: CGRect(origin: .zero, size: region.size))
                .transformed(by: CGAffineTransform(translationX: region.minX, y: region.minY))

            // If a Depth Text ("behindSubject") is active on this main photo clip, prepare the foreground subject mask
            if hasBehindSubjectText, index < mainCount, clip.kind == .photo,
               let cutout = settings.subjectCutout(for: clip.id, source: source) {
                let fgLayer = place(cutout, clip: clip, local: local, in: region.size, settings: nil, isForegroundCutout: true)
                    .cropped(to: CGRect(origin: .zero, size: region.size))
                    .transformed(by: CGAffineTransform(translationX: region.minX, y: region.minY))
                topSubjectOverlay = fgLayer.cropped(to: canvas)
            }

            if !bypass {
                let incoming = settings.transitions[index]
                if incoming > 0, local < incoming {
                    let transition = parentIndex(index).map { settings.project.clips[$0].transition } ?? clip.transition
                    layer = transitionIn(layer, transition, progress: local / incoming, canvas: canvas)
                }
                if let parent = parentIndex(index), parent + 1 < mainCount, settings.transitions[parent + 1] > 0, time >= settings.starts[parent + 1] {
                    let progress = (time - settings.starts[parent + 1]) / settings.transitions[parent + 1]
                    layer = transitionOut(layer, settings.project.clips[parent + 1].transition, progress: progress, canvas: canvas)
                }
            }
            out = layer.cropped(to: canvas).composited(over: out)
        }
        if !bypass {
            if let edits = settings.colorEdits {
                out = PhotoProcessor.applyGlobal(edits, to: out).cropped(to: canvas)
            }
            out = applyOpticalFX(settings.project.opticalFX, to: out, time: time, canvas: canvas)
        }
        if settings.burnTexts {
            // 1. Render Depth Texts (behind subject) first
            for text in activeTexts where text.behindSubject {
                guard let image = settings.textImage(text, time: time) else { continue }
                out = overlay(image, text: text, time: time, canvas: canvas).composited(over: out)
            }
            // Composite the AI-segmented foreground subject over Depth Texts
            if let fg = topSubjectOverlay {
                let gradedFG = (!bypass && settings.colorEdits != nil)
                    ? PhotoProcessor.applyGlobal(settings.colorEdits!, to: fg).cropped(to: canvas)
                    : fg
                out = gradedFG.composited(over: out)
            }
            // 2. Render normal foreground texts on top
            for text in activeTexts where !text.behindSubject {
                guard let image = settings.textImage(text, time: time) else { continue }
                out = overlay(image, text: text, time: time, canvas: canvas).composited(over: out)
            }
        }
        return out.cropped(to: canvas)
    }

    /// Applies Cinema Optical Lens FX (Film Halation, 35mm Grain, Soft Vignette).
    static func applyOpticalFX(_ fx: ReelOpticalFX, to image: CIImage, time: Double, canvas: CGRect) -> CIImage {
        var result = image
        if fx.halation {
            result = result.applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: max(8.0, canvas.width * 0.018),
                kCIInputIntensityKey: 0.28
            ]).cropped(to: canvas)
        }
        if fx.vignette > 0.01 {
            result = result.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: fx.vignette * 1.4,
                kCIInputRadiusKey: 1.65
            ]).cropped(to: canvas)
        }
        if fx.filmGrain > 0.01, let random = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let shiftX = CGFloat((Int(time * 24) * 73) % 256)
            let shiftY = CGFloat((Int(time * 24) * 137) % 256)
            let monoGrain = random
                .transformed(by: CGAffineTransform(translationX: shiftX, y: shiftY))
                .cropped(to: canvas)
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: 0.0,
                    kCIInputContrastKey: 1.15
                ])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: fx.filmGrain * 0.08, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: fx.filmGrain * 0.08, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: fx.filmGrain * 0.08, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: fx.filmGrain * 0.14)
                ])
            result = monoGrain.composited(over: result).cropped(to: canvas)
        }
        return result
    }

    /// The clip scaled into the canvas: filled around its subject, locked to a target subject anchor
    /// (for Match-Cut "1 góc nhiều cảnh"), or animated with 5 CameraMotion presets & 2.5D Parallax depth.
    static func place(
        _ source: CIImage,
        clip: ReelClip,
        local: Double,
        in size: CGSize,
        settings: ReelRenderSettings? = nil,
        isForegroundCutout: Bool = false
    ) -> CIImage {
        let image = source.transformed(by: CGAffineTransform(translationX: -source.extent.minX, y: -source.extent.minY))
        let sw = max(image.extent.width, 1), sh = max(image.extent.height, 1)
        let baseFillScale = max(size.width / sw, size.height / sh)
        let userZoom = CGFloat(min(3.5, max(0.4, clip.zoom)))

        if clip.subjectLock {
            let subject = rawSubjectAnchor(clip: clip, sourceTime: clip.inPoint + local * clip.speed)
            let target = CGPoint(
                x: min(0.88, max(0.12, clip.targetX + clip.panX * 0.35)),
                y: min(0.88, max(0.12, clip.targetY + clip.panY * 0.35))
            )
            return lockedSubjectFrame(
                image,
                baseFillScale: baseFillScale,
                zoom: userZoom,
                subject: subject,
                target: target,
                in: size
            )
        }

        let progress = min(1, max(0, local / max(clip.outputDuration, 0.1)))
        let smoothP = Double(ease(progress))
        let focus = focusPoint(clip: clip, sourceTime: clip.inPoint + local * clip.speed)

        // Compute CameraMotion scale & tilt angle
        var motionScale: CGFloat = 1.0
        var tiltDegrees: Double = 0.0
        switch clip.cameraMotion {
        case .autoKenBurns:
            motionScale = clip.kind == .photo ? CGFloat(1.0 + 0.08 * smoothP) : 1.0
        case .zoomInParallax:
            motionScale = CGFloat(1.0 + (isForegroundCutout ? 0.14 : 0.10) * smoothP)
        case .zoomOutReveal:
            motionScale = CGFloat(1.14 - 0.13 * smoothP)
        case .pendulumTilt:
            motionScale = CGFloat(1.04 + 0.05 * smoothP)
            tiltDegrees = sin(progress * .pi) * 1.6
        case .beatPulse:
            // Rhythmic pulse every 0.48s (125 BPM feel) on top of a gentle push
            let beatPhase = (local / 0.48).truncatingRemainder(dividingBy: 1.0)
            let bump = exp(-beatPhase * 6.5) * 0.055
            motionScale = CGFloat(1.02 + 0.05 * smoothP + bump)
        }

        // 2.5D Parallax Depth separation on photos when enabled
        if !isForegroundCutout,
           clip.kind == .photo,
           clip.fit == .fill,
           (clip.parallaxDepth || clip.cameraMotion == .zoomInParallax),
           let settings,
           let cutout = settings.subjectCutout(for: clip.id, source: image) {
            let bgScale = baseFillScale * CGFloat(1.0 + 0.03 * smoothP) * userZoom
            let bgFrame = framed(image, scale: bgScale, focus: focus, in: size)
                .clampedToExtent()
                .applyingGaussianBlur(sigma: max(0.8, CGFloat(smoothP) * 2.4))
                .cropped(to: CGRect(origin: .zero, size: size))
            let fgScale = baseFillScale * CGFloat(1.02 + 0.13 * smoothP) * userZoom
            let fgFrame = framed(cutout, scale: fgScale, focus: focus, in: size)
                .cropped(to: CGRect(origin: .zero, size: size))
            return fgFrame.composited(over: bgFrame)
        }

        var filled = framed(image, scale: baseFillScale * motionScale * userZoom, focus: focus, in: size)
        if abs(tiltDegrees) > 0.05 {
            let rad = CGFloat(tiltDegrees * .pi / 180.0)
            let rot = CGAffineTransform(translationX: -size.width / 2, y: -size.height / 2)
                .concatenating(CGAffineTransform(rotationAngle: rad))
                .concatenating(CGAffineTransform(scaleX: 1.03, y: 1.03))
                .concatenating(CGAffineTransform(translationX: size.width / 2, y: size.height / 2))
            filled = filled.transformed(by: rot).cropped(to: CGRect(origin: .zero, size: size))
        }
        guard clip.fit == .fit else { return filled }
        let backdrop = blurredBackdrop(from: image, baseFillScale: baseFillScale, in: size)
        let fitted = framed(image, scale: min(size.width / sw, size.height / sh) * motionScale * userZoom, focus: CGPoint(x: 0.5, y: 0.5), in: size)
        return fitted.composited(over: backdrop)
    }

    /// Places `subject` (0…1 from top-left of `image`) at the exact `target` (0…1 from top-left of `size`)
    /// with scale `baseFillScale * zoom`, filling any exposed margin with a seamless blurred backdrop.
    static func lockedSubjectFrame(
        _ image: CIImage,
        baseFillScale: CGFloat,
        zoom: CGFloat,
        subject: CGPoint,
        target: CGPoint,
        in size: CGSize
    ) -> CIImage {
        let scale = baseFillScale * zoom
        let w = image.extent.width * scale
        let h = image.extent.height * scale
        let tx = target.x * size.width - subject.x * w
        let ty = (1 - target.y) * size.height - (1 - subject.y) * h
        let placed = image.transformed(
            by: CGAffineTransform(scaleX: scale, y: scale)
                .concatenating(CGAffineTransform(translationX: tx, y: ty))
        )
        let coversCanvas = tx <= 0.5 && (tx + w) >= (size.width - 0.5) && ty <= 0.5 && (ty + h) >= (size.height - 0.5)
        if coversCanvas {
            return placed.cropped(to: CGRect(origin: .zero, size: size))
        }
        let backdrop = blurredBackdrop(from: image, baseFillScale: baseFillScale, in: size)
        return placed.cropped(to: CGRect(origin: .zero, size: size)).composited(over: backdrop)
    }

    private static func blurredBackdrop(from image: CIImage, baseFillScale: CGFloat, in size: CGSize) -> CIImage {
        let bg = framed(image, scale: baseFillScale, focus: CGPoint(x: 0.5, y: 0.5), in: size)
        return bg.clampedToExtent()
            .applyingGaussianBlur(sigma: size.width / 28)
            .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.14, kCIInputSaturationKey: 0.92])
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// Scales the image and moves `focus` (0…1 from the top-left) as close to the centre as
    /// the image allows without showing an edge.
    static func framed(_ image: CIImage, scale: CGFloat, focus: CGPoint, in size: CGSize) -> CIImage {
        let w = image.extent.width * scale, h = image.extent.height * scale
        func offset(_ length: CGFloat, _ canvas: CGFloat, _ point: CGFloat) -> CGFloat {
            guard length > canvas else { return (canvas - length) / 2 }
            return min(0, max(canvas - length, canvas / 2 - point * length))
        }
        let x = offset(w, size.width, focus.x)
        let y = offset(h, size.height, 1 - focus.y)
        return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale).concatenating(CGAffineTransform(translationX: x, y: y)))
    }

    private static func rawSubjectAnchor(clip: ReelClip, sourceTime: Double) -> CGPoint {
        if let point = ReelFocus.point(at: sourceTime, in: clip.focusPath) { return point }
        return CGPoint(x: 0.5, y: 0.5)
    }

    /// Subject position from the analysed path (plus optional pan fine-tuning), else the manual pan.
    static func focusPoint(clip: ReelClip, sourceTime: Double) -> CGPoint {
        if clip.autoReframe, let point = ReelFocus.point(at: sourceTime, in: clip.focusPath) {
            return CGPoint(
                x: min(1, max(0, point.x + clip.panX * 0.35)),
                y: min(1, max(0, point.y + clip.panY * 0.35))
            )
        }
        return CGPoint(x: 0.5 + clip.panX / 2, y: 0.5 + clip.panY / 2)
    }

    static func ease(_ p: Double) -> CGFloat {
        let t = min(1, max(0, p))
        return CGFloat(t * t * (3 - 2 * t))
    }

    static func transitionIn(_ layer: CIImage, _ kind: ReelClip.Transition, progress: Double, canvas: CGRect) -> CIImage {
        let p = ease(progress)
        switch kind {
        case .cut:
            return layer
        case .fade:
            return faded(layer, p)
        case .dipToBlack:
            let inAlpha = max(0, min(1, (p - 0.35) / 0.65))
            return faded(layer, inAlpha)
        case .filmBurn:
            let burnIntensity = CGFloat(sin(Double(p) * .pi))
            let warmOverlay = CIImage(color: CIColor(red: 1.0, green: 0.42, blue: 0.08, alpha: burnIntensity * 0.72)).cropped(to: canvas)
            let goldOverlay = CIImage(color: CIColor(red: 1.0, green: 0.85, blue: 0.25, alpha: burnIntensity * 0.45))
                .cropped(to: CGRect(x: canvas.width * (0.2 - 0.2 * p), y: 0, width: canvas.width * 0.65, height: canvas.height))
                .clampedToExtent()
                .applyingGaussianBlur(sigma: max(4, canvas.width * 0.08))
                .cropped(to: canvas)
            let burned = goldOverlay.composited(over: warmOverlay.composited(over: scaled(layer, 1.06 - 0.06 * p, canvas: canvas)))
            return faded(burned, min(1, p * 1.45))
        case .zoom:
            return faded(scaled(layer, 1.25 - 0.25 * p, canvas: canvas), min(1, p * 1.6))
        case .zoomOut:
            return faded(scaled(layer, 0.78 + 0.22 * p, canvas: canvas), min(1, p * 1.6))
        case .slide:
            return layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: canvas.width * (1 - p), y: 0))
        case .whipPan:
            let shifted = layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: canvas.width * (1 - p), y: 0))
            let blurRadius = max(0, 28 * sin(Double(p) * .pi))
            return shifted.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: blurRadius,
                kCIInputAngleKey: 0.0
            ]).cropped(to: canvas)
        case .whipVertical:
            let shifted = layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: 0, y: -canvas.height * (1 - p)))
            let blurRadius = max(0, 28 * sin(Double(p) * .pi))
            return shifted.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: blurRadius,
                kCIInputAngleKey: Double.pi / 2
            ]).cropped(to: canvas)
        case .spin:
            let angle = (1 - p) * (.pi * 0.45)
            let transform = CGAffineTransform(translationX: -canvas.midX, y: -canvas.midY)
                .concatenating(CGAffineTransform(rotationAngle: angle))
                .concatenating(CGAffineTransform(scaleX: 1.35 - 0.35 * p, y: 1.35 - 0.35 * p))
                .concatenating(CGAffineTransform(translationX: canvas.midX, y: canvas.midY))
            let spun = layer.clampedToExtent().transformed(by: transform).cropped(to: canvas)
            return faded(spun, min(1, p * 1.7))
        case .blur:
            let blurRadius = max(0, 24 * (1 - p))
            let blurred = layer.clampedToExtent().applyingGaussianBlur(sigma: blurRadius).cropped(to: canvas)
            return faded(blurred, min(1, p * 1.3))
        case .flash:
            let flashAlpha = max(0, 1.0 - p * 1.5)
            let white = CIImage(color: .white).cropped(to: canvas)
            let flashed = faded(white, CGFloat(flashAlpha)).composited(over: layer)
            return faded(flashed, min(1, p * 2.0))
        case .glitch:
            let shift = (1 - p) * canvas.width * 0.045
            let redChannel = layer.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ]).transformed(by: CGAffineTransform(translationX: -shift, y: 0)).cropped(to: canvas)
            let cyanChannel = layer.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1, w: 0)
            ]).transformed(by: CGAffineTransform(translationX: shift, y: (1 - p) * 8)).cropped(to: canvas)
            let glitched = redChannel.applyingFilter("CIAdditionCompositing", parameters: [
                kCIInputBackgroundImageKey: cyanChannel
            ]).cropped(to: canvas)
            return faded(glitched, min(1, p * 1.8))
        case .circleIris:
            let maxR = hypot(canvas.width, canvas.height) * 0.62
            let r0 = max(1, maxR * p)
            let r1 = r0 + max(12, maxR * 0.08)
            guard let mask = CIFilter(name: "CIRadialGradient", parameters: [
                "inputCenter": CIVector(x: canvas.midX, y: canvas.midY),
                "inputRadius0": r0,
                "inputRadius1": r1,
                "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 1),
                "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            ])?.outputImage?.cropped(to: canvas) else { return faded(layer, p) }
            let clear = CIImage.empty().cropped(to: canvas)
            return layer.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: clear,
                kCIInputMaskImageKey: mask
            ]).cropped(to: canvas)
        }
    }

    static func transitionOut(_ layer: CIImage, _ kind: ReelClip.Transition, progress: Double, canvas: CGRect) -> CIImage {
        let p = ease(progress)
        switch kind {
        case .cut, .fade, .circleIris:
            return layer
        case .dipToBlack:
            let blackAlpha = min(1, p * 2.0)
            let black = CIImage(color: .black).cropped(to: canvas)
            return faded(black, blackAlpha).composited(over: layer)
        case .filmBurn:
            let warm = CIImage(color: CIColor(red: 1.0, green: 0.45, blue: 0.1, alpha: p * 0.65)).cropped(to: canvas)
            return warm.composited(over: scaled(layer, 1 + 0.08 * p, canvas: canvas))
        case .zoom:
            return scaled(layer, 1 + 0.15 * p, canvas: canvas)
        case .zoomOut:
            return scaled(layer, max(0.75, 1 - 0.22 * p), canvas: canvas)
        case .slide:
            return layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: -canvas.width * p, y: 0))
        case .whipPan:
            let shifted = layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: -canvas.width * p, y: 0))
            let blurRadius = max(0, 26 * sin(Double(p) * .pi))
            return shifted.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: blurRadius,
                kCIInputAngleKey: 0.0
            ]).cropped(to: canvas)
        case .whipVertical:
            let shifted = layer.cropped(to: canvas).transformed(by: CGAffineTransform(translationX: 0, y: canvas.height * p))
            let blurRadius = max(0, 26 * sin(Double(p) * .pi))
            return shifted.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [
                kCIInputRadiusKey: blurRadius,
                kCIInputAngleKey: Double.pi / 2
            ]).cropped(to: canvas)
        case .spin:
            let angle = -p * (.pi * 0.35)
            let transform = CGAffineTransform(translationX: -canvas.midX, y: -canvas.midY)
                .concatenating(CGAffineTransform(rotationAngle: angle))
                .concatenating(CGAffineTransform(scaleX: 1 + 0.25 * p, y: 1 + 0.25 * p))
                .concatenating(CGAffineTransform(translationX: canvas.midX, y: canvas.midY))
            return layer.clampedToExtent().transformed(by: transform).cropped(to: canvas)
        case .blur:
            let blurRadius = max(0, 20 * p)
            return layer.clampedToExtent().applyingGaussianBlur(sigma: blurRadius).cropped(to: canvas)
        case .flash:
            let flashAlpha = max(0, (p - 0.4) * 1.8)
            let white = CIImage(color: .white).cropped(to: canvas)
            return faded(white, CGFloat(flashAlpha)).composited(over: layer)
        case .glitch:
            let shift = p * canvas.width * 0.04
            return layer.transformed(by: CGAffineTransform(translationX: shift, y: 0)).cropped(to: canvas)
        }
    }

    static func faded(_ image: CIImage, _ alpha: CGFloat) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha)])
    }

    static func scaled(_ image: CIImage, _ factor: CGFloat, canvas: CGRect) -> CIImage {
        let centre = CGAffineTransform(translationX: -canvas.midX, y: -canvas.midY)
            .concatenating(CGAffineTransform(scaleX: factor, y: factor))
            .concatenating(CGAffineTransform(translationX: canvas.midX, y: canvas.midY))
        return image.cropped(to: canvas).transformed(by: centre)
    }

    struct TextAnimationState {
        var scale: CGFloat = 1
        var offsetY: CGFloat = 0
        var alpha: CGFloat = 1
    }

    /// Computes animation transform & opacity at `time` (shared by live canvas & video compositor).
    static func animationState(for text: ReelText, time: Double, canvasHeight: CGFloat) -> TextAnimationState {
        let local = max(0, time - text.start)
        let remaining = max(0, (text.start + text.duration) - time)
        let exitFade = min(1, remaining / 0.18)

        var animScale: CGFloat = 1
        var offsetY: CGFloat = 0
        var entryAlpha: Double = 1

        switch text.animation {
        case .none:
            entryAlpha = 1
        case .fade:
            entryAlpha = min(1, local / 0.25)
        case .pop:
            entryAlpha = min(1, local / 0.16)
            if local < 0.28 {
                let t = local / 0.28
                // Spring overshoot curve: 0.72 -> 1.07 -> 1.0
                if t < 0.65 {
                    let p = ease(t / 0.65)
                    animScale = 0.72 + 0.35 * p
                } else {
                    let p = ease((t - 0.65) / 0.35)
                    animScale = 1.07 - 0.07 * p
                }
            }
        case .bounce:
            entryAlpha = min(1, local / 0.15)
            if local < 0.38 {
                let p = local / 0.38
                let wave = sin(p * .pi * 2) * exp(-p * 3.2) * 0.14
                animScale = 1 + CGFloat(wave)
            }
        case .slideUp:
            let p = ease(local / 0.26)
            entryAlpha = Double(p)
            offsetY = (1 - p) * canvasHeight * 0.035
        case .typewriter, .karaokeHighlight:
            entryAlpha = min(1, local / 0.12)
        }

        let userScale = CGFloat(min(3.0, max(0.35, text.scale)))
        let alpha = CGFloat(max(0, min(entryAlpha, exitFade)))
        return TextAnimationState(scale: userScale * animScale, offsetY: offsetY, alpha: alpha)
    }

    /// Returns a copy of `text` with progressive character reveal (`.typewriter`) or active word index (`.karaokeHighlight`).
    static func visibleText(for text: ReelText, time: Double) -> ReelText {
        guard !text.text.isEmpty else { return text }
        let local = max(0, time - text.start)
        switch text.animation {
        case .typewriter:
            let typeDuration = min(1.4, max(0.35, text.duration * 0.55))
            guard local < typeDuration else { return text }
            let count = max(1, Int(ceil(Double(text.text.count) * (local / typeDuration))))
            var copy = text
            copy.text = String(text.text.prefix(count))
            return copy
        case .karaokeHighlight:
            let words = text.text.split(whereSeparator: \.isWhitespace)
            guard !words.isEmpty else { return text }
            let activeWindow = max(0.2, text.duration * 0.88)
            let progress = min(0.999, max(0, local / activeWindow))
            var copy = text
            copy.activeWordIndex = Int(progress * Double(words.count))
            return copy
        default:
            return text
        }
    }

    /// Text placed at its 2D `(x, y)` coordinates with scale, rotation and entrance/exit animation.
    static func overlay(_ image: CIImage, text: ReelText, time: Double, canvas: CGRect) -> CIImage {
        let state = animationState(for: text, time: time, canvasHeight: canvas.height)
        let scale = state.scale
        let w = image.extent.width * scale, h = image.extent.height * scale
        let centre = ReelTextGeometry.centre(x: text.x, y: text.y + Double(state.offsetY / canvas.height),
            size: CGSize(width: w, height: h), degrees: text.rotation, canvas: canvas.size)
        let centreX = centre.x
        let clampedCentreY = canvas.height - centre.y

        // Transform around the image's centre: origin -> scale -> rotate -> translate to (centreX, clampedCentreY)
        let radians = -CGFloat(text.rotation) * .pi / 180
        let toOrigin = CGAffineTransform(translationX: -image.extent.midX, y: -image.extent.midY)
        let scaled = CGAffineTransform(scaleX: scale, y: scale)
        let rotated = CGAffineTransform(rotationAngle: radians)
        let toCanvas = CGAffineTransform(translationX: centreX, y: clampedCentreY)
        let placed = image.transformed(by: toOrigin.concatenating(scaled).concatenating(rotated).concatenating(toCanvas))
        return faded(placed, state.alpha)
    }
}

/// Smoothed subject position along a clip.
enum ReelFocus {
    static func point(at time: Double, in path: [ReelFocusPoint]) -> CGPoint? {
        guard let first = path.first, let last = path.last else { return nil }
        if time <= first.time { return CGPoint(x: first.x, y: first.y) }
        if time >= last.time { return CGPoint(x: last.x, y: last.y) }
        guard let upper = path.firstIndex(where: { $0.time >= time }), upper > 0 else { return CGPoint(x: last.x, y: last.y) }
        let a = path[upper - 1], b = path[upper]
        let t = (time - a.time) / max(b.time - a.time, 0.001)
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

/// Studio-grade text, badge, SF Symbol & PNG sticker renderer modeled after TikTok and CapCut Desktop.
enum ReelTextRenderer {
    static func image(_ text: ReelText, width: CGFloat) -> CIImage? {
        guard let cg = cgImage(text, width: width) else { return nil }
        return CIImage(cgImage: cg)
    }

    static func nsImage(_ text: ReelText, width: CGFloat) -> NSImage? {
        guard let cg = cgImage(text, width: width) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func cgImage(_ text: ReelText, width: CGFloat) -> CGImage? {
        let content = text.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasSticker = text.stickerPath != nil && !(text.stickerPath?.isEmpty ?? true)
        let hasIcon = text.iconSymbol != nil && !(text.iconSymbol?.isEmpty ?? true)
        guard !content.isEmpty || hasSticker || hasIcon else { return nil }

        let unit = max(0.15, width / 1080)

        // 1. Standalone Image Sticker (or Image Sticker + Caption)
        if let stickerURL = text.stickerURL, let stickerImg = loadStickerCGImage(stickerURL, maxSide: 360 * unit) {
            return renderStickerLayer(sticker: stickerImg, text: text, content: content, unit: unit, maxWidth: width * 0.84)
        }

        // 2. Standalone Vector Icon / Emoji Sticker (when text is empty)
        if content.isEmpty, let symbol = text.iconSymbol, !symbol.isEmpty {
            return renderStandaloneSymbol(symbol, text: text, unit: unit)
        }

        // 3. Styled Text + Optional Leading Icon/Emoji Badge
        return renderStyledText(text, content: content, unit: unit, maxWidth: width * 0.84)
    }

    // MARK: - Color & Font Helpers

    static func parseHex(_ hex: String?) -> NSColor? {
        guard let hex else { return nil }
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    static func isLightColor(_ color: NSColor) -> Bool {
        guard let c = color.usingColorSpace(.sRGB) else { return false }
        let lum = 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent
        return lum > 0.65
    }

    static func makeFont(design: ReelFontDesign, size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        switch design {
        case .system:
            return base
        case .rounded:
            if let desc = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: desc, size: size) { return f }
            return base
        case .serif:
            if let desc = base.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: desc, size: size) { return f }
            return NSFont(name: "Georgia-Bold", size: size) ?? base
        case .monospaced:
            return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        case .condensed:
            return NSFont(name: "DINCondensed-Bold", size: size * 1.12)
                ?? NSFont(name: "ArialNarrow-Bold", size: size * 1.06)
                ?? NSFont(name: "Impact", size: size * 1.05)
                ?? NSFont.systemFont(ofSize: size, weight: .black)
        }
    }

    // MARK: - Styled Text & Multi-line Wrapped Box Rendering

    private struct ResolvedStyle {
        var fontSize: CGFloat
        var weight: NSFont.Weight
        var fgColor: NSColor
        var bgColor: NSColor
        var bgStyle: ReelBackgroundStyle
        var strokeColor: NSColor
        var strokePt: CGFloat
        var shadowBlur: CGFloat
        var shadowOffset: CGSize
        var shadowColor: NSColor
        var hard3DShadow: Bool = false
        var neonGlowColor: NSColor?
        var letterSpacing: CGFloat = 0
    }

    private static func resolveStyle(for text: ReelText, unit: CGFloat) -> ResolvedStyle {
        let template = text.template
        let customFG = parseHex(text.textColorHex)
        let customBG = parseHex(text.bgColorHex)
        let strokeScale = CGFloat(min(2.0, max(0.0, text.strokeWidth)))

        var resolved: ResolvedStyle
        switch template {
        case .hook:
            let fg = customFG ?? .white
            let stroke = isLightColor(fg) ? NSColor.black : NSColor.white
            resolved = ResolvedStyle(
                fontSize: 76 * unit,
                weight: .heavy,
                fgColor: fg,
                bgColor: customBG ?? NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 0.78),
                bgStyle: .none,
                strokeColor: stroke,
                strokePt: 6.0 * unit * strokeScale,
                shadowBlur: 14 * unit,
                shadowOffset: CGSize(width: 0, height: -4 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.80)
            )
        case .tiktok:
            let bg = customBG ?? NSColor(srgbRed: 0.996, green: 0.173, blue: 0.333, alpha: 0.95) // TikTok Red #FE2C55
            let fg = customFG ?? (isLightColor(bg) ? NSColor(srgbRed: 0.07, green: 0.07, blue: 0.09, alpha: 1) : .white)
            resolved = ResolvedStyle(
                fontSize: 56 * unit,
                weight: .bold,
                fgColor: fg,
                bgColor: bg.withAlphaComponent(0.94),
                bgStyle: .wrappedBox,
                strokeColor: .clear,
                strokePt: 0,
                shadowBlur: 10 * unit,
                shadowOffset: CGSize(width: 0, height: -3 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.38)
            )
        case .label:
            let bg = customBG ?? NSColor(srgbRed: 1.0, green: 0.839, blue: 0.039, alpha: 0.96) // Vibrant Gold #FFD60A
            let fg = customFG ?? (isLightColor(bg) ? NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1) : .white)
            resolved = ResolvedStyle(
                fontSize: 48 * unit,
                weight: .bold,
                fgColor: fg,
                bgColor: bg,
                bgStyle: .pill,
                strokeColor: .clear,
                strokePt: 0,
                shadowBlur: 12 * unit,
                shadowOffset: CGSize(width: 0, height: -4 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.45)
            )
        case .caption:
            let bg = customBG?.withAlphaComponent(0.76) ?? NSColor(srgbRed: 0.06, green: 0.07, blue: 0.09, alpha: 0.72)
            let fg = customFG ?? .white
            resolved = ResolvedStyle(
                fontSize: 52 * unit,
                weight: .semibold,
                fgColor: fg,
                bgColor: bg,
                bgStyle: .glass,
                strokeColor: .clear,
                strokePt: 0,
                shadowBlur: 12 * unit,
                shadowOffset: CGSize(width: 0, height: -3 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.45)
            )
        case .neon:
            let glow = customBG ?? customFG ?? NSColor(srgbRed: 0.145, green: 0.957, blue: 0.933, alpha: 1) // TikTok Cyan #25F4EE
            resolved = ResolvedStyle(
                fontSize: 68 * unit,
                weight: .heavy,
                fgColor: .white,
                bgColor: glow.withAlphaComponent(0.22),
                bgStyle: .none,
                strokeColor: glow,
                strokePt: 3.2 * unit * max(0.5, strokeScale),
                shadowBlur: 24 * unit,
                shadowOffset: .zero,
                shadowColor: glow,
                neonGlowColor: glow
            )
        case .pop3d:
            let fg = customFG ?? NSColor(srgbRed: 1.0, green: 0.839, blue: 0.039, alpha: 1) // #FFD60A
            let shadowCol = customBG ?? NSColor(srgbRed: 0.996, green: 0.173, blue: 0.333, alpha: 1)
            resolved = ResolvedStyle(
                fontSize: 70 * unit,
                weight: .black,
                fgColor: fg,
                bgColor: shadowCol,
                bgStyle: .none,
                strokeColor: .black,
                strokePt: 5.5 * unit * max(0.5, strokeScale),
                shadowBlur: 0,
                shadowOffset: CGSize(width: 6 * unit, height: -6 * unit),
                shadowColor: shadowCol,
                hard3DShadow: true
            )
        case .cinema:
            let fg = customFG ?? NSColor(srgbRed: 1.0, green: 0.86, blue: 0.28, alpha: 1)
            resolved = ResolvedStyle(
                fontSize: 50 * unit,
                weight: .semibold,
                fgColor: fg,
                bgColor: customBG ?? NSColor.black.withAlphaComponent(0.65),
                bgStyle: .none,
                strokeColor: NSColor.black.withAlphaComponent(0.92),
                strokePt: 3.6 * unit * strokeScale,
                shadowBlur: 10 * unit,
                shadowOffset: CGSize(width: 0, height: -3 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.85),
                letterSpacing: 0.8 * unit
            )
        case .minimal:
            let fg = customFG ?? .white
            resolved = ResolvedStyle(
                fontSize: 50 * unit,
                weight: .medium,
                fgColor: fg,
                bgColor: customBG ?? NSColor.black.withAlphaComponent(0.58),
                bgStyle: .none,
                strokeColor: NSColor.black.withAlphaComponent(0.5),
                strokePt: 1.5 * unit * (strokeScale > 1.1 ? strokeScale : 0),
                shadowBlur: 12 * unit,
                shadowOffset: CGSize(width: 0, height: -2 * unit),
                shadowColor: NSColor.black.withAlphaComponent(0.68),
                letterSpacing: 2.0 * unit
            )
        }

        if text.bgStyle != .templateDefault {
            resolved.bgStyle = text.bgStyle
            if resolved.bgStyle != .none && resolved.strokePt > 2.5 * unit {
                resolved.strokePt = 0
            }
        }
        return resolved
    }

    private static func renderStyledText(_ text: ReelText, content: String, unit: CGFloat, maxWidth: CGFloat) -> CGImage? {
        let style = resolveStyle(for: text, unit: unit)
        let font = makeFont(design: text.fontDesign, size: style.fontSize, weight: style.weight)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = switch text.alignment {
        case .leading: .left
        case .center: .center
        case .trailing: .right
        }
        paragraph.lineSpacing = 4 * unit

        // Check if there is a leading icon (either Emoji or SF Symbol)
        var displayString = content
        var symbolImage: NSImage?
        if let sym = text.iconSymbol, !sym.isEmpty {
            if let sf = makeSymbolImage(sym, pointSize: style.fontSize * 0.88, fallbackColor: style.fgColor) {
                symbolImage = sf
            } else {
                displayString = "\(sym) \(content)"
            }
        }

        var baseAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: style.fgColor,
            .paragraphStyle: paragraph
        ]
        if style.letterSpacing > 0 {
            baseAttrs[.kern] = style.letterSpacing
        }

        let iconGap: CGFloat = symbolImage != nil ? (14 * unit) : 0
        let iconWidth: CGFloat = symbolImage.map { $0.size.width } ?? 0
        let iconHeight: CGFloat = symbolImage.map { $0.size.height } ?? 0
        let textMaxWidth = max(120 * unit, maxWidth - iconWidth - iconGap)

        // Layout using TextKit to get exact per-line rects for TikTok wrapped boxes and accurate multi-line bounds
        let mutableAttr = NSMutableAttributedString(string: displayString, attributes: baseAttrs)
        var activeWordRange: NSRange?
        let highlightColor = NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 1.0) // #FFD60A Gold
        if let activeIdx = text.activeWordIndex {
            // Find word ranges in `content` (offset by any leading emoji prefix in `displayString`)
            let prefixOffset = (displayString as NSString).length - (content as NSString).length
            let nsContent = content as NSString
            var wordRanges: [NSRange] = []
            nsContent.enumerateSubstrings(in: NSRange(location: 0, length: nsContent.length), options: [.byWords]) { _, subRange, _, _ in
                wordRanges.append(NSRange(location: subRange.location + max(0, prefixOffset), length: subRange.length))
            }
            if wordRanges.indices.contains(activeIdx) {
                let targetRange = wordRanges[activeIdx]
                activeWordRange = targetRange
                mutableAttr.addAttribute(.foregroundColor, value: highlightColor, range: targetRange)
            }
        }
        let attrString = mutableAttr
        let storage = NSTextStorage(attributedString: attrString)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: textMaxWidth, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)
        layoutManager.ensureLayout(for: container)

        let usedRect = layoutManager.usedRect(for: container)
        var activeWordRect: CGRect?
        if let activeWordRange {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: activeWordRange, actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            if rect.width > 1 && rect.height > 1 {
                activeWordRect = rect
            }
        }
        var lineRects: [CGRect] = []
        layoutManager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: layoutManager.numberOfGlyphs)) { _, used, _, _, _ in
            if used.width > 1 {
                lineRects.append(used)
            }
        }

        let hasBox = style.bgStyle != .none
        let effectInset = max(style.shadowBlur * 2, abs(style.strokePt))
        let padX = max((hasBox ? 32 : 24) * unit, effectInset + 8 * unit)
        let padY = max((hasBox ? 20 : 18) * unit, effectInset + 8 * unit)
        let contentWidth = ceil(usedRect.width + iconWidth + iconGap)
        let contentHeight = ceil(max(usedRect.height, iconHeight))
        let box = CGSize(width: max(8, contentWidth + padX * 2), height: max(8, contentHeight + padY * 2))

        guard let context = CGContext(
            data: nil,
            width: Int(box.width),
            height: Int(box.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Use a flipped graphics context so TextKit line coordinates (top-down) match directly
        context.translateBy(x: 0, y: box.height)
        context.scaleBy(x: 1, y: -1)
        let graphics = NSGraphicsContext(cgContext: context, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics

        let textOriginX = padX + iconWidth + iconGap
        let textOriginY = padY + (contentHeight - usedRect.height) / 2

        // 1. Draw Background Box / Pill / Glass / TikTok Wrapped Box
        if style.bgStyle != .none {
            context.saveGState()
            if style.shadowBlur > 0 {
                context.setShadow(
                    offset: CGSize(width: style.shadowOffset.width, height: style.shadowOffset.height),
                    blur: style.shadowBlur,
                    color: style.shadowColor.cgColor
                )
            }

            switch style.bgStyle {
            case .wrappedBox:
                style.bgColor.setFill()
                let linePadX = 22 * unit
                let linePadY = 10 * unit
                let radius = 16 * unit
                for (idx, line) in lineRects.enumerated() {
                    let minX = (idx == 0 ? padX - linePadX * 0.45 : textOriginX + line.minX - usedRect.minX - linePadX)
                    let maxX = textOriginX + line.maxX - usedRect.minX + linePadX
                    let rect = CGRect(
                        x: max(4 * unit, minX),
                        y: textOriginY + line.minY - usedRect.minY - linePadY,
                        width: min(box.width - 8 * unit, maxX - max(4 * unit, minX)),
                        height: line.height + linePadY * 2
                    )
                    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                }
            case .pill:
                style.bgColor.setFill()
                let bgRect = CGRect(x: 6 * unit, y: 6 * unit, width: box.width - 12 * unit, height: box.height - 12 * unit)
                let radius = min(bgRect.height / 2, 34 * unit)
                let path = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)
                path.fill()
            case .glass, .templateDefault:
                style.bgColor.setFill()
                let bgRect = CGRect(x: 6 * unit, y: 6 * unit, width: box.width - 12 * unit, height: box.height - 12 * unit)
                let radius = 22 * unit
                let path = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)
                path.fill()
                context.restoreGState()
                context.saveGState()
                NSColor.white.withAlphaComponent(0.26).setStroke()
                path.lineWidth = max(1.0, 2.0 * unit)
                path.stroke()
            case .none:
                break
            }
            context.restoreGState()
        }

        // 1b. Draw Active Word Highlight Pill for Karaoke captions
        if let wordRect = activeWordRect {
            context.saveGState()
            let pillRect = CGRect(
                x: textOriginX + wordRect.minX - usedRect.minX - 10 * unit,
                y: textOriginY + wordRect.minY - usedRect.minY - 4 * unit,
                width: wordRect.width + 20 * unit,
                height: wordRect.height + 8 * unit
            )
            NSColor(srgbRed: 0.996, green: 0.173, blue: 0.333, alpha: 0.88).setFill()
            NSBezierPath(roundedRect: pillRect, xRadius: 12 * unit, yRadius: 12 * unit).fill()
            context.restoreGState()
        }

        // 2. Draw Leading SF Symbol Icon if present
        if let symbolImage {
            let iconRect = CGRect(
                x: padX,
                y: padY + (contentHeight - iconHeight) / 2,
                width: iconWidth,
                height: iconHeight
            )
            context.saveGState()
            if style.bgStyle == .none && style.shadowBlur > 0 {
                context.setShadow(offset: style.shadowOffset, blur: style.shadowBlur, color: style.shadowColor.cgColor)
            }
            symbolImage.draw(in: iconRect)
            context.restoreGState()
        }

        // TextKit measures centre/trailing text in the full wrapping container. Its
        // used origin must be removed when drawing into the tightly fitted bitmap.
        let drawRect = CGRect(x: textOriginX - usedRect.minX, y: textOriginY - usedRect.minY,
                              width: textMaxWidth, height: usedRect.height + 8 * unit)

        // 3. Draw Neon Outer Glow or Hard 3D Block Shadow
        if let neon = style.neonGlowColor {
            for blurRadius in [26 * unit, 12 * unit] {
                context.saveGState()
                context.setShadow(offset: .zero, blur: blurRadius, color: neon.cgColor)
                var glowAttrs = baseAttrs
                glowAttrs[.foregroundColor] = neon
                NSAttributedString(string: displayString, attributes: glowAttrs)
                    .draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
                context.restoreGState()
            }
        } else if style.hard3DShadow {
            var blockAttrs = baseAttrs
            blockAttrs[.foregroundColor] = style.shadowColor
            blockAttrs[.strokeColor] = NSColor.black
            blockAttrs[.strokeWidth] = style.strokePt
            let offsetRect = drawRect.offsetBy(dx: 6 * unit, dy: 6 * unit)
            NSAttributedString(string: displayString, attributes: blockAttrs)
                .draw(with: offsetRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        }

        // 4. Draw Crisp Stroke Pass (behind fill so stroke never eats into letterforms)
        if style.strokePt > 0.2 {
            context.saveGState()
            if style.bgStyle == .none && !style.hard3DShadow && style.neonGlowColor == nil && style.shadowBlur > 0 {
                context.setShadow(offset: style.shadowOffset, blur: style.shadowBlur, color: style.shadowColor.cgColor)
            }
            var strokeAttrs = baseAttrs
            strokeAttrs[.strokeColor] = style.strokeColor
            strokeAttrs[.strokeWidth] = style.strokePt
            strokeAttrs[.foregroundColor] = style.strokeColor
            NSAttributedString(string: displayString, attributes: strokeAttrs)
                .draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
            context.restoreGState()
        }

        // 5. Draw Foreground Fill Pass
        context.saveGState()
        if style.bgStyle == .none && style.strokePt <= 0.2 && style.shadowBlur > 0 {
            context.setShadow(offset: style.shadowOffset, blur: style.shadowBlur, color: style.shadowColor.cgColor)
        }
        attrString.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        context.restoreGState()

        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    // MARK: - SF Symbol & Standalone Sticker Rendering

    static func makeSymbolImage(_ symbol: String, pointSize: CGFloat, fallbackColor: NSColor = .white) -> NSImage? {
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) else { return nil }
        let sizeConfig = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .bold, scale: .large)
        let multiConfig = NSImage.SymbolConfiguration.preferringMulticolor()
        let combined = sizeConfig.applying(multiConfig)
        return base.withSymbolConfiguration(combined) ?? base.withSymbolConfiguration(sizeConfig)
    }

    private static func renderStandaloneSymbol(_ symbol: String, text: ReelText, unit: CGFloat) -> CGImage? {
        let pointSize = 156 * unit
        let pad = 28 * unit
        if let sfImage = makeSymbolImage(symbol, pointSize: pointSize) {
            let box = CGSize(width: ceil(sfImage.size.width + pad * 2), height: ceil(sfImage.size.height + pad * 2))
            guard let context = CGContext(
                data: nil,
                width: max(8, Int(box.width)),
                height: max(8, Int(box.height)),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            let graphics = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            context.setShadow(offset: CGSize(width: 0, height: -5 * unit), blur: 16 * unit, color: NSColor.black.withAlphaComponent(0.55).cgColor)
            sfImage.draw(in: CGRect(x: pad, y: pad, width: sfImage.size.width, height: sfImage.size.height))
            NSGraphicsContext.restoreGraphicsState()
            return context.makeImage()
        } else {
            // Emoji sticker
            var emojiText = text
            emojiText.text = symbol
            emojiText.bgStyle = .none
            emojiText.strokeWidth = 0
            return renderStyledText(emojiText, content: symbol, unit: unit * 1.8, maxWidth: 600 * unit)
        }
    }

    private static func loadStickerCGImage(_ url: URL, maxSide: CGFloat) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, Int(maxSide))
        ] as CFDictionary)
    }

    private static func renderStickerLayer(sticker: CGImage, text: ReelText, content: String, unit: CGFloat, maxWidth: CGFloat) -> CGImage? {
        let pad = 24 * unit
        let sw = CGFloat(sticker.width), sh = CGFloat(sticker.height)
        let captionCG = content.isEmpty ? nil : renderStyledText(text, content: content, unit: unit * 0.85, maxWidth: maxWidth)
        let cw = CGFloat(captionCG?.width ?? 0), ch = CGFloat(captionCG?.height ?? 0)
        let gap: CGFloat = captionCG != nil ? (10 * unit) : 0

        let boxW = ceil(max(sw + pad * 2, cw))
        let boxH = ceil(sh + pad * 2 + ch + gap)
        guard let context = CGContext(
            data: nil,
            width: max(8, Int(boxW)),
            height: max(8, Int(boxH)),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let stickerX = (boxW - sw) / 2
        let stickerY = ch + gap + pad
        let stickerRect = CGRect(x: stickerX, y: stickerY, width: sw, height: sh)

        // Draw die-cut white sticker outline + drop shadow
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -5 * unit), blur: 16 * unit, color: NSColor.black.withAlphaComponent(0.55).cgColor)
        if text.stickerOutline {
            let outlineStep = max(2, 5 * unit)
            for angle in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 4) {
                let dx = CGFloat(cos(angle)) * outlineStep
                let dy = CGFloat(sin(angle)) * outlineStep
                context.saveGState()
                context.clip(to: stickerRect.offsetBy(dx: dx, dy: dy), mask: sticker)
                context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96))
                context.fill(stickerRect.offsetBy(dx: dx, dy: dy))
                context.restoreGState()
            }
        }
        context.draw(sticker, in: stickerRect)
        context.restoreGState()

        if let captionCG {
            let capRect = CGRect(x: (boxW - cw) / 2, y: pad * 0.4, width: cw, height: ch)
            context.draw(captionCG, in: capRect)
        }
        return context.makeImage()
    }
}

/// The reel as an AVFoundation composition, for the preview player and the exporter.
struct ReelComposition {
    let asset: AVMutableComposition
    let video: AVMutableVideoComposition
    let audioMix: AVMutableAudioMix?
    let settings: ReelRenderSettings

    /// `scale` < 1 renders a smaller preview; `includeMusic` false leaves the music out
    /// (for adding a trending sound inside TikTok); `burnTexts` false lets the interactive
    /// editor canvas draw texts at 60fps without rebuilding the player item.
    static func make(project: ReelProject, scale: CGFloat = 1, includeMusic: Bool = true, burnTexts: Bool = true) async throws -> Self {
        guard !project.clips.isEmpty else { throw error("Thêm ít nhất một video hoặc ảnh.") }
        let starts = project.compositionStarts
        let allClips = project.compositionClips
        let composition = AVMutableComposition()
        let videoTracks = (0..<allClips.count).compactMap { _ in composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) }
        let audioTracks = (0..<allClips.count).compactMap { _ in composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
        guard videoTracks.count == allClips.count, audioTracks.count == allClips.count else { throw error("Không tạo được dự án video.") }
        let audioParameters = audioTracks.map { AVMutableAudioMixInputParameters(track: $0) }
        var usedAudio = Set<Int>()
        var orientations: [UUID: CGImagePropertyOrientation] = [:]
        var photos: [UUID: CIImage] = [:]
        var ranges: [CMTimeRange] = []
        var layerTrack: [CMPersistentTrackID?] = []
        let size = CGSize(width: (project.renderSize.width * scale).rounded(.down) / 2 * 2, height: (project.renderSize.height * scale).rounded(.down) / 2 * 2)

        for (index, clip) in allClips.enumerated() {
            try Task.checkCancellation()
            let lane = index
            let start = time(starts[index])
            let output = time(clip.outputDuration)
            ranges.append(CMTimeRange(start: start, duration: output))
            let track = videoTracks[lane]
            switch clip.kind {
            case .photo:
                let photo = loadPhoto(clip.url, longest: max(size.width, size.height) * 1.2) ?? placeholderSlate(for: clip, size: size)
                photos[clip.id] = photo
                // A black stand-in keeps the track (and the composition) as long as the photo.
                let blank = AVURLAsset(url: try await ReelBlank.url())
                guard let blankTrack = try await blank.loadTracks(withMediaType: .video).first else { throw error("Không tạo được khung nền.") }
                let blankRange = CMTimeRange(start: .zero, duration: min(try await blankTrack.load(.timeRange).duration, output))
                try track.insertTimeRange(blankRange, of: blankTrack, at: start)
                track.scaleTimeRange(CMTimeRange(start: start, duration: blankRange.duration), toDuration: output)
                layerTrack.append(nil)
            case .video:
                let asset = AVURLAsset(url: clip.url)
                guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw error("\(clip.url.lastPathComponent) không có hình.") }
                let available = try await source.load(.timeRange)
                let wanted = CMTimeRange(start: time(clip.inPoint), end: time(clip.outPoint))
                let range = CMTimeRangeGetIntersection(wanted, otherRange: available)
                guard range.duration.seconds > 0.05 else { throw error("Đoạn cắt của \(clip.url.lastPathComponent) nằm ngoài video.") }
                orientations[clip.id] = DemoRenderer.orientation(for: try await source.load(.preferredTransform))
                try track.insertTimeRange(range, of: source, at: start)
                track.scaleTimeRange(CMTimeRange(start: start, duration: range.duration), toDuration: output)
                layerTrack.append(track.trackID)

                if !clip.muted, clip.volume > 0.001, let sound = try await asset.loadTracks(withMediaType: .audio).first {
                    let soundRange = CMTimeRangeGetIntersection(range, otherRange: try await sound.load(.timeRange))
                    if soundRange.duration.seconds > 0.05 {
                        let at = start + (soundRange.start - range.start)
                        try audioTracks[lane].insertTimeRange(soundRange, of: sound, at: at)
                        let scaled = CMTime(seconds: soundRange.duration.seconds / max(clip.speed, 0.1), preferredTimescale: 600)
                        audioTracks[lane].scaleTimeRange(CMTimeRange(start: at, duration: soundRange.duration), toDuration: scaled)
                        usedAudio.insert(lane)
                        rampClipAudio(audioParameters[lane], project: project, index: index, start: starts[index])
                    }
                }
            }
        }
        for lane in allClips.indices where !usedAudio.contains(lane) { composition.removeTrack(audioTracks[lane]) }
        var mix = usedAudio.sorted().map { audioParameters[$0] }

        let total = ranges.map(\.end).max() ?? .zero
        var speechRegions: [ClosedRange<Double>] = []
        if includeMusic && (project.music?.duckUnderSpeech == true || project.voiceovers.contains { $0.role == .music && $0.audio.duckUnderSpeech }) {
            for voice in project.voiceovers where voice.role == .voiceover && !voice.audio.muted && voice.audio.volume > 0.001 {
                let length = (voice.audio.endOffset ?? project.duration) - voice.audio.startOffset
                if length > 0 { speechRegions.append(voice.start...(voice.start+length)) }
            }
            for (index, clip) in allClips.enumerated() where SFSpeechRecognizer.authorizationStatus() == .authorized && clip.kind == .video && !clip.muted && clip.volume > 0.001 {
                var audio = ReelMusic(path: clip.previewSource?.path ?? clip.path, bookmark: clip.previewSource?.bookmark ?? clip.bookmark, title: "Lời nói")
                audio.startOffset = clip.previewSource?.input ?? clip.inPoint; audio.endOffset = clip.previewSource?.output ?? clip.outPoint
                let insight = await ReelAutoDirector.cachedAudio(audio) ?? ReelAudioInsight()
                try Task.checkCancellation()
                for cue in insight.speechCues {
                    speechRegions.append((starts[index]+cue.start/max(clip.speed,0.1))...(starts[index]+cue.end/max(clip.speed,0.1)))
                }
            }
        }
        if includeMusic, let music = project.music, !music.muted, music.volume > 0.001,
           let parameters = try await addMusic(music, to: composition, duration: total, duckRegions: music.duckUnderSpeech ? speechRegions : []) {
            mix.append(parameters)
        }

        for voice in project.voiceovers where !voice.audio.muted && (voice.role == .voiceover || includeMusic) {
            if let parameters = try await addMusic(voice.audio, to: composition, duration: total, timelineStart: voice.start, duckRegions: voice.role == .music && voice.audio.duckUnderSpeech ? speechRegions : []) { mix.append(parameters) }
        }
        if includeMusic, project.enableTransitionSFX, let sfxParams = try? await ReelSoundFXGenerator.attachTransitionSFX(for: project, to: composition, duration: total) {
            mix.append(sfxParams)
        }
        let settings = ReelRenderSettings(project: project, size: size, orientations: orientations, photos: photos, burnTexts: burnTexts)
        let video = AVMutableVideoComposition()
        video.customVideoCompositorClass = ReelVideoCompositor.self
        video.renderSize = size
        let fps = Int32(project.exportFrameRate == 60 ? 60 : 30)
        video.frameDuration = CMTime(value: 1, timescale: fps)
        video.instructions = instructions(ranges: ranges, tracks: layerTrack, total: total, settings: settings)
        let audioMix: AVMutableAudioMix? = mix.isEmpty ? nil : {
            let m = AVMutableAudioMix(); m.inputParameters = mix; return m
        }()
        return Self(asset: composition, video: video, audioMix: audioMix, settings: settings)
    }

    /// Splits the reel at every clip edge; each piece lists the clips on screen.
    static func instructions(ranges: [CMTimeRange], tracks: [CMPersistentTrackID?], total: CMTime, settings: ReelRenderSettings) -> [ReelInstruction] {
        var edges = Set<CMTime>([.zero, total])
        for range in ranges { edges.insert(range.start); edges.insert(range.end) }
        let sorted = edges.filter { $0 >= .zero && $0 <= total }.sorted()
        var result: [ReelInstruction] = []
        for (from, to) in zip(sorted, sorted.dropFirst()) where to > from {
            let layers = ranges.indices.filter { ranges[$0].start <= from && ranges[$0].end > from }
                .map { ReelInstruction.Layer(clip: $0, trackID: tracks[$0]) }
            result.append(ReelInstruction(timeRange: CMTimeRange(start: from, end: to), layers: layers, settings: settings))
        }
        return result
    }

    /// Clip sound fades across its transitions so cuts don't click.
    private static func rampClipAudio(_ parameters: AVMutableAudioMixInputParameters, project: ReelProject, index: Int, start: Double) {
        let clip = project.compositionClips[index]
        let volume = Float(min(1.5, max(0, clip.volume)))
        let fadeIn = project.transitionLength(at: index)
        if fadeIn > 0 {
            parameters.setVolumeRamp(fromStartVolume: 0, toEndVolume: volume, timeRange: CMTimeRange(start: time(start), duration: time(fadeIn)))
        } else {
            parameters.setVolume(volume, at: time(start))
        }
        let fadeOut = project.transitionLength(at: index + 1)
        if fadeOut > 0 {
            let end = start + clip.outputDuration
            parameters.setVolumeRamp(fromStartVolume: volume, toEndVolume: 0, timeRange: CMTimeRange(start: time(end - fadeOut), duration: time(fadeOut)))
        }
    }

    /// The song from its start offset, looped to the reel's length, with a soft start and end.
    private static func addMusic(_ music: ReelMusic, to composition: AVMutableComposition, duration: CMTime, timelineStart: Double = 0, duckRegions: [ClosedRange<Double>] = []) async throws -> AVMutableAudioMixInputParameters? {
        let asset = AVURLAsset(url: music.url)
        guard let source = try await asset.loadTracks(withMediaType: .audio).first,
              let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        let available = try await source.load(.timeRange)
        let length = available.duration.seconds
        guard length > 0.1 else { composition.removeTrack(track); return nil }
        let begin = min(max(0, timelineStart), duration.seconds)
        var cursor = time(begin)
        let sourceEnd = min(length, max(music.startOffset + 0.02, music.endOffset ?? length))
        let firstOffset = min(max(0, music.startOffset), sourceEnd - 0.02)
        var offset = firstOffset
        while cursor < duration {
            let slice = min((duration - cursor).seconds, sourceEnd - offset)
            guard slice > 0.02 else { break }
            try track.insertTimeRange(CMTimeRange(start: available.start + time(offset), duration: time(slice)), of: source, at: cursor)
            cursor = cursor + time(slice)
            if !music.loops { break }
            offset = firstOffset
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        let volume = Float(min(1.5, max(0, music.volume)))
        let seconds = max(0, cursor.seconds - begin)
        let regions = ReelAudioEnvelope.merged(duckRegions)
        var points = [begin, cursor.seconds]
        if music.fade { points += [begin + min(0.6, seconds*0.1), cursor.seconds-min(1.5, seconds*0.2)] }
        for region in regions { points += [region.lowerBound-0.15, region.lowerBound, region.upperBound, region.upperBound+0.2] }
        let sorted = Set(points.map { min(cursor.seconds, max(begin, $0)) }).sorted()
        for (a,b) in zip(sorted, sorted.dropFirst()) where b > a {
            parameters.setVolumeRamp(fromStartVolume: volume * Float(ReelAudioEnvelope.gain(at: a, start: begin, end: cursor.seconds, fade: music.fade, regions: regions)),
                                     toEndVolume: volume * Float(ReelAudioEnvelope.gain(at: b, start: begin, end: cursor.seconds, fade: music.fade, regions: regions)),
                                     timeRange: CMTimeRange(start: time(a), duration: time(b-a)))
        }
        return parameters
    }

    /// A photo decoded once, upright and no larger than the reel needs, with multi-tier resilient fallback.
    static func loadPhoto(_ url: URL, longest: CGFloat) -> CIImage? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let targetSize = max(64, Int(longest))

        // Tier 1: Fast downsampled thumbnail via CGImageSource from URL
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: targetSize
            ] as CFDictionary) {
                return CIImage(cgImage: image)
            }
            // Tier 1b: Full image from source if thumbnail creation failed
            if let fullImage = CGImageSourceCreateImageAtIndex(source, 0, [
                kCGImageSourceShouldAllowFloat: true
            ] as CFDictionary) {
                let ci = CIImage(cgImage: fullImage)
                return downscaleIfNeeded(ci, longest: longest)
            }
        }

        // Tier 2: Read data directly into memory (bypasses URL file descriptor or sandbox quirks)
        if let data = try? Data(contentsOf: url),
           let source = CGImageSourceCreateWithData(data as CFData, nil) {
            if let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: targetSize
            ] as CFDictionary) {
                return CIImage(cgImage: image)
            }
            if let fullImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                let ci = CIImage(cgImage: fullImage)
                return downscaleIfNeeded(ci, longest: longest)
            }
        }

        // Tier 3: CoreImage direct decode (handles HEIC, RAW, HDR with native transforms)
        if let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) {
            return downscaleIfNeeded(ci, longest: longest)
        }

        // Tier 4: AppKit NSImage fallback
        if let nsImage = NSImage(contentsOf: url) ?? NSImage(contentsOfFile: url.path),
           let cg = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let ci = CIImage(cgImage: cg)
            return downscaleIfNeeded(ci, longest: longest)
        }

        return nil
    }

    static func placeholderSlate(for clip: ReelClip, size: CGSize) -> CIImage {
        let canvas = CGRect(origin: .zero, size: size)
        return CIImage(color: CIColor(red: 0.16, green: 0.18, blue: 0.20, alpha: 1.0)).cropped(to: canvas)
    }

    private static func downscaleIfNeeded(_ image: CIImage, longest: CGFloat) -> CIImage {
        let maxDim = max(image.extent.width, image.extent.height)
        guard longest > 0, maxDim > longest else { return image }
        let scale = longest / maxDim
        return image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    }

    static func time(_ seconds: Double) -> CMTime { CMTime(seconds: max(0, seconds), preferredTimescale: 600) }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "ReelComposition", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// A short black video that stands in for photos on the composition's video track.
enum ReelBlank {
    private static let lock = NSLock()

    static func url() async throws -> URL {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("TransTools", isDirectory: true)
        let url = folder.appendingPathComponent("reel-blank-v1.mp4")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temp = folder.appendingPathComponent("reel-blank-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: temp, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? NSError(domain: "ReelBlank", code: 1) }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer else { throw NSError(domain: "ReelBlank", code: 2) }
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 0, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        for frame in 0..<20 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 20, timescale: 10))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? NSError(domain: "ReelBlank", code: 3) }
        try place(temp, at: url)
        return url
    }

    private static func place(_ temp: URL, at url: URL) throws {
        lock.lock(); defer { lock.unlock() }
        if !FileManager.default.fileExists(atPath: url.path) { try FileManager.default.moveItem(at: temp, to: url) } else { try? FileManager.default.removeItem(at: temp) }
    }
}

/// Synthesizes subtle, studio-grade transition sound effects (Soft Whoosh, Camera Shutter, Glitch Zap, Sub-Drop)
/// directly in memory as 44.1kHz mono WAV clips so transitions feel tactile without requiring external audio files.
enum ReelSoundFXGenerator {
    enum Kind: String {
        case softWhoosh, fastWhip, cameraShutter, glitchZap, subDrop
    }

    private static let lock = NSLock()

    static func kind(for transition: ReelClip.Transition) -> Kind? {
        switch transition {
        case .cut, .fade, .blur:
            return nil
        case .zoom, .zoomOut, .slide, .circleIris:
            return .softWhoosh
        case .whipPan, .whipVertical, .spin:
            return .fastWhip
        case .flash, .filmBurn:
            return .cameraShutter
        case .glitch:
            return .glitchZap
        case .dipToBlack:
            return .subDrop
        }
    }

    static func attachTransitionSFX(
        for project: ReelProject,
        to composition: AVMutableComposition,
        duration: CMTime
    ) async throws -> AVMutableAudioMixInputParameters? {
        guard project.clips.count >= 2 else { return nil }
        let starts = project.clipStarts
        var cues: [(time: Double, kind: Kind)] = []
        for idx in project.clips.indices where idx > 0 {
            let tr = project.clips[idx].transition
            guard let sfx = kind(for: tr) else { continue }
            let cueTime = max(0, starts[idx])
            if cueTime + 0.08 < duration.seconds {
                cues.append((cueTime, sfx))
            }
        }
        guard !cues.isEmpty,
              let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return nil
        }

        var inserted = false
        for cue in cues {
            let wavURL = try url(for: cue.kind)
            let asset = AVURLAsset(url: wavURL)
            guard let source = try? await asset.loadTracks(withMediaType: .audio).first,
                  let available = try? await source.load(.timeRange) else { continue }
            let at = CMTime(seconds: cue.time, preferredTimescale: 600)
            let len = min(available.duration, duration - at)
            if len.seconds > 0.02 {
                try? track.insertTimeRange(CMTimeRange(start: .zero, duration: len), of: source, at: at)
                inserted = true
            }
        }
        guard inserted else {
            composition.removeTrack(track)
            return nil
        }
        let params = AVMutableAudioMixInputParameters(track: track)
        params.setVolume(0.32, at: .zero)
        return params
    }

    static func url(for kind: Kind) throws -> URL {
        lock.lock(); defer { lock.unlock() }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TransTools", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent("reel-sfx-\(kind.rawValue)-v1.wav")
        if FileManager.default.fileExists(atPath: fileURL.path) { return fileURL }

        let sampleRate = 44_100
        let durationSeconds: Double = switch kind {
        case .cameraShutter, .glitchZap: 0.18
        case .fastWhip: 0.24
        case .softWhoosh, .subDrop: 0.32
        }
        let sampleCount = Int(Double(sampleRate) * durationSeconds)
        var samples = [Int16](repeating: 0, count: sampleCount)
        var rngState: UInt64 = 0x9E37_79B9_7F4A_7C15

        func nextWhiteNoise() -> Double {
            rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
            let u = Double((rngState >> 32) & 0xFFFF) / 65535.0
            return u * 2.0 - 1.0
        }

        var lpState = 0.0
        for i in 0..<sampleCount {
            let t = Double(i) / Double(sampleRate)
            let p = t / durationSeconds
            let signal: Double
            switch kind {
            case .softWhoosh:
                let env = sin(p * .pi)
                let cutoff = 0.04 + 0.14 * sin(p * .pi)
                lpState += cutoff * (nextWhiteNoise() - lpState)
                let sub = sin(2.0 * .pi * (85.0 + 90.0 * p) * t) * 0.35
                signal = (lpState * 0.75 + sub) * env * 0.55
            case .fastWhip:
                let env = pow(sin(p * .pi), 1.4)
                let cutoff = 0.08 + 0.28 * p
                lpState += cutoff * (nextWhiteNoise() - lpState)
                let sweep = sin(2.0 * .pi * (120.0 + 260.0 * p * p) * t) * 0.4
                signal = (lpState * 0.8 + sweep) * env * 0.65
            case .cameraShutter:
                let click1 = t < 0.035 ? exp(-t * 110.0) * (nextWhiteNoise() * 0.7 + sin(2 * .pi * 1200 * t) * 0.4) : 0
                let dt = max(0, t - 0.055)
                let click2 = t >= 0.055 ? exp(-dt * 95.0) * (nextWhiteNoise() * 0.6 + sin(2 * .pi * 880 * dt) * 0.45) : 0
                signal = (click1 + click2) * 0.65
            case .glitchZap:
                let env = exp(-p * 4.5)
                let bit = sin(2.0 * .pi * (420.0 + Double((i / 180) % 5) * 190.0) * t)
                signal = (bit * 0.6 + nextWhiteNoise() * 0.3) * env * 0.45
            case .subDrop:
                let env = exp(-p * 3.8)
                let freq = 110.0 * exp(-p * 1.1) + 38.0
                signal = sin(2.0 * .pi * freq * t) * env * 0.65
            }
            let clamped = max(-0.98, min(0.98, signal))
            samples[i] = Int16(clamped * 32767.0)
        }

        let data = makeWAVData(samples: samples, sampleRate: UInt32(sampleRate))
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }

    private static func makeWAVData(samples: [Int16], sampleRate: UInt32) -> Data {
        let dataSize = UInt32(samples.count * 2)
        let fileSize = 36 + dataSize
        var header = Data()
        header.append(contentsOf: "RIFF".utf8)
        header.append(withUnsafeBytes(of: fileSize.littleEndian) { Data($0) })
        header.append(contentsOf: "WAVE".utf8)
        header.append(contentsOf: "fmt ".utf8)
        header.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) }) // PCM
        header.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) }) // Mono
        header.append(withUnsafeBytes(of: sampleRate.littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: (sampleRate * 2).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: UInt16(2).littleEndian) { Data($0) })
        header.append(withUnsafeBytes(of: UInt16(16).littleEndian) { Data($0) })
        header.append(contentsOf: "data".utf8)
        header.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        samples.withUnsafeBytes { raw in
            header.append(contentsOf: raw)
        }
        return header
    }
}
