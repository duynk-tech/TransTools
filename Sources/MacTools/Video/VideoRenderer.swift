import AppKit
import AVFoundation
import CoreImage

struct DemoRenderSettings {
    let project: DemoProject
    let samples: [DemoPointerSample]
    let zooms: [DemoZoom]
    let background: CIImage?
    let keptRanges: [ClosedRange<Double>]
    let overlayBadge: CIImage?
    /// Orientation of the decoded source frames. Imported phone videos store portrait
    /// footage sideways plus a `preferredTransform`, which a custom compositor must apply.
    let sourceOrientation: CGImagePropertyOrientation
    /// Cues to burn in (source time); empty when subtitles are not burned.
    let subtitles: [DemoSubtitleCue]
    let subtitleCache = DemoSubtitleImageCache()

    var size: CGSize { Self.outputSize(project) }

    static func outputSize(_ project: DemoProject) -> CGSize {
        let preset = project.edits.originalAspect ? "original" : project.edits.aspectPreset
        switch preset {
        case "9:16":
            return CGSize(width: 1080, height: 1920)
        case "1:1":
            return CGSize(width: 1080, height: 1080)
        case "4:3":
            return CGSize(width: 1440, height: 1080)
        case "original":
            let userCrop = project.edits.crop.clamped()
            let effW = max(2.0, Double(project.width) * userCrop.width)
            let effH = max(2.0, Double(project.height) * userCrop.height)
            let factor = 1920 / CGFloat(max(effW, effH, 2))
            return CGSize(
                width: max(2, floor(CGFloat(effW) * factor / 2) * 2),
                height: max(2, floor(CGFloat(effH) * factor / 2) * 2)
            )
        default:
            return CGSize(width: 1920, height: 1080)
        }
    }

    init(project: DemoProject, samples: [DemoPointerSample], folder: URL, keptRanges: [ClosedRange<Double>]? = nil, sourceOrientation: CGImagePropertyOrientation = .up) {
        self.project = project
        self.sourceOrientation = sourceOrientation
        self.samples = samples
        self.zooms = DemoMotion.merge(project.edits.zooms.filter { project.edits.automaticZoom || !$0.automatic })
        self.background = project.edits.backgroundImage.flatMap { CIImage(contentsOf: folder.appendingPathComponent($0)) }
        self.keptRanges = keptRanges ?? DemoTimeMap.keptRanges(duration: max(0.1, project.duration), edits: project.edits)
        let text = project.edits.overlayText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.overlayBadge = text.isEmpty ? nil : DemoRenderer.makeOverlayBadge(text: text, style: project.edits.overlayStyle)
        self.subtitles = project.edits.burnSubtitles ? project.edits.subtitles.sorted { $0.start < $1.start } : []
    }
}

/// Shared by AVPlayer preview and frame-by-frame MP4 export.
enum DemoRenderer {
    /// Maps a track's `preferredTransform` to the rotation that makes its frames upright.
    static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch (transform.a.rounded(), transform.b.rounded(), transform.c.rounded(), transform.d.rounded()) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        default: return .up
        }
    }

    /// Source frame turned upright, with its extent moved back to the origin.
    static func upright(_ image: CIImage, orientation: CGImagePropertyOrientation) -> CIImage {
        guard orientation != .up else { return image }
        let rotated = image.oriented(orientation)
        return rotated.transformed(by: CGAffineTransform(translationX: -rotated.extent.minX, y: -rotated.extent.minY))
    }

    static func render(_ source: CIImage, time: Double, settings: DemoRenderSettings) -> CIImage {
        let output = CGRect(origin: .zero, size: settings.size)
        let edits = settings.project.edits
        let background = makeBackground(edits: edits, settings: settings, output: output)

        let userCrop = edits.crop.clamped()
        let uRect = CGRect(x: userCrop.x, y: userCrop.y, width: userCrop.width, height: userCrop.height)
        let zRect = settings.project.bakedCursor ? CGRect(x: 0, y: 0, width: 1, height: 1) : DemoMotion.crop(at: time, zooms: settings.zooms)
        let normalized = CGRect(
            x: uRect.minX + zRect.minX * uRect.width,
            y: uRect.minY + zRect.minY * uRect.height,
            width: max(0.05, zRect.width * uRect.width),
            height: max(0.05, zRect.height * uRect.height)
        )

        let extent = source.extent
        let crop = CGRect(
            x: extent.minX + normalized.minX * extent.width,
            y: extent.minY + (1 - normalized.maxY) * extent.height,
            width: normalized.width * extent.width,
            height: normalized.height * extent.height
        )
        // "none": the video fills the frame edge to edge, without padding, corners or shadow.
        let plain = edits.background == "none"
        let padding = plain ? 0 : min(edits.padding, min(output.width, output.height) / 4)
        let available = output.insetBy(dx: padding, dy: padding)
        let scale = min(available.width / max(1, crop.width), available.height / max(1, crop.height))
        let frame = CGRect(
            x: available.midX - crop.width * scale / 2,
            y: available.midY - crop.height * scale / 2,
            width: crop.width * scale,
            height: crop.height * scale
        )
        var content = source.cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: frame.minX, y: frame.minY))
            .cropped(to: frame)

        // Apply Studio Color Grading & Filter Presets
        content = applyColorGrading(to: content, edits: edits, frame: frame)

        if !settings.project.bakedCursor, let pointer = DemoMotion.pointer(at: time, samples: settings.samples) {
            let x = frame.minX + (pointer.x - normalized.minX) / normalized.width * frame.width
            let y = frame.maxY - (pointer.y - normalized.minY) / normalized.height * frame.height
            if frame.contains(CGPoint(x: x, y: y)) {
                if edits.clickHighlight, let click = recentClick(time: time, samples: settings.samples), time - click.time < 0.45 {
                    let progress = max(0, (time - click.time) / 0.45)
                    let radius = 12 + progress * 18
                    let cx = frame.minX + (click.x - normalized.minX) / normalized.width * frame.width
                    let cy = frame.maxY - (click.y - normalized.minY) / normalized.height * frame.height
                    let circle = CIFilter(name: "CIRadialGradient", parameters: [
                        "inputCenter": CIVector(x: cx, y: cy),
                        "inputRadius0": radius - 3,
                        "inputRadius1": radius,
                        "inputColor0": CIColor(red: 0.2, green: 0.7, blue: 0.55, alpha: 0.35 * (1 - progress)),
                        "inputColor1": CIColor.clear
                    ])!.outputImage!.cropped(to: frame)
                    content = circle.composited(over: content)
                }
                let cursor = cursorImage
                    .transformed(by: CGAffineTransform(scaleX: edits.cursorScale, y: edits.cursorScale))
                    .transformed(by: CGAffineTransform(translationX: x, y: y - 29 * edits.cursorScale))
                content = cursor.composited(over: content).cropped(to: frame)
            }
        }
        let radius = plain ? 0 : min(edits.cornerRadius, min(frame.width, frame.height) / 2)

        // Optional Drop Shadow behind the video frame when padding > 4
        var baseLayer = background
        if padding > 4 && edits.shadowOpacity > 0.01 {
            let shadowFrame = frame.offsetBy(dx: 0, dy: -min(16, padding * 0.28)).insetBy(dx: -4, dy: -4)
            if let shadowRect = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
                "inputExtent": CIVector(cgRect: shadowFrame),
                "inputRadius": radius + 4,
                "inputColor": CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(min(0.85, edits.shadowOpacity)))
            ])?.outputImage {
                let blurredShadow = shadowRect
                    .applyingGaussianBlur(sigma: min(22, max(4, padding * 0.35)))
                    .cropped(to: output)
                baseLayer = blurredShadow.composited(over: baseLayer).cropped(to: output)
            }
        }

        // Optional Subtle Outer Border around the video card
        if padding > 2 && edits.borderOpacity > 0.01 {
            let borderExtent = frame.insetBy(dx: -2.0, dy: -2.0)
            if let borderRect = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
                "inputExtent": CIVector(cgRect: borderExtent),
                "inputRadius": radius + 2,
                "inputColor": CIColor(red: 1, green: 1, blue: 1, alpha: CGFloat(min(0.85, edits.borderOpacity)))
            ])?.outputImage {
                baseLayer = borderRect.composited(over: baseLayer).cropped(to: output)
            }
        }

        let mask = CIFilter(name: "CIRoundedRectangleGenerator", parameters: [
            "inputExtent": CIVector(cgRect: frame),
            "inputRadius": radius,
            "inputColor": CIColor.white
        ])!.outputImage!
        var composed = content.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: baseLayer,
            kCIInputMaskImageKey: mask
        ]).cropped(to: output)

        if let badge = settings.overlayBadge {
            let bSize = badge.extent.size
            let margin: CGFloat = 28
            let origin: CGPoint
            switch edits.overlayPosition {
            case "top":
                origin = CGPoint(x: (output.width - bSize.width) / 2, y: output.height - bSize.height - margin)
            case "topRight":
                origin = CGPoint(x: output.width - bSize.width - margin, y: output.height - bSize.height - margin)
            case "bottomLeft":
                origin = CGPoint(x: margin, y: margin)
            default:
                origin = CGPoint(x: (output.width - bSize.width) / 2, y: margin)
            }
            let placed = badge.transformed(by: CGAffineTransform(translationX: origin.x - badge.extent.minX, y: origin.y - badge.extent.minY))
            composed = placed.composited(over: composed).cropped(to: output)
        }
        var result = overlaySubtitle(on: composed, time: time, settings: settings, output: output)

        // Optional video Fade In / Fade Out to black
        if edits.fadeInDuration > 0.02 || edits.fadeOutDuration > 0.02 {
            let compTime = DemoTimeMap.compositionTime(forSourceTime: time, keptRanges: settings.keptRanges, speed: edits.playbackSpeed)
            let totalOut = DemoTimeMap.outputDuration(duration: max(0.1, settings.project.duration), edits: edits)
            var blackAlpha = 0.0
            if edits.fadeInDuration > 0.02, compTime < edits.fadeInDuration {
                blackAlpha = max(blackAlpha, 1.0 - max(0, min(1, compTime / edits.fadeInDuration)))
            }
            if edits.fadeOutDuration > 0.02, totalOut - compTime < edits.fadeOutDuration {
                let rem = max(0, totalOut - compTime)
                blackAlpha = max(blackAlpha, 1.0 - max(0, min(1, rem / edits.fadeOutDuration)))
            }
            if blackAlpha > 0.01 {
                let blackOverlay = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(min(1.0, blackAlpha))))
                    .cropped(to: output)
                result = blackOverlay.composited(over: result).cropped(to: output)
            }
        }
        return result
    }

    private static func makeBackground(edits: DemoEdits, settings: DemoRenderSettings, output: CGRect) -> CIImage {
        if edits.background == "image", let image = settings.background {
            return aspectFill(image, in: output)
        }
        if edits.background == "none" {
            return CIImage(color: .black).cropped(to: output)
        }
        if edits.background == "white" {
            return CIImage(color: CIColor(red: 0.97, green: 0.98, blue: 0.97)).cropped(to: output)
        }
        return StudioLook.gradient(edits.background, output: output)
    }

    private static func applyColorGrading(to image: CIImage, edits: DemoEdits, frame: CGRect) -> CIImage {
        var graded = StudioLook.graded(
            image,
            filter: edits.colorFilter,
            brightness: edits.brightness,
            contrast: edits.contrast,
            saturation: edits.saturation,
            frame: frame
        )
        if edits.sharpness > 0.01 {
            graded = graded.applyingFilter("CISharpenLuminance", parameters: [
                kCIInputSharpnessKey: edits.sharpness * 1.1
            ]).cropped(to: frame)
        }
        if edits.vignette > 0.01 {
            graded = graded.applyingFilter("CIVignette", parameters: [
                kCIInputIntensityKey: edits.vignette * 1.6,
                kCIInputRadiusKey: 1.5
            ]).cropped(to: frame)
        }
        return graded
    }

    static func makeOverlayBadge(text: String, style: String = "pill") -> CIImage? {
        let font = NSFont.systemFont(ofSize: 24, weight: .semibold)
        let textColor: NSColor = style == "glass" ? NSColor(calibratedWhite: 0.12, alpha: 0.95) : .white
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor
        ]
        let attrString = NSAttributedString(string: text, attributes: attributes)
        let textSize = attrString.size()
        let padX: CGFloat = 22
        let padY: CGFloat = 10
        let width = Int(ceil(textSize.width + padX * 2))
        let height = Int(ceil(textSize.height + padY * 2))
        guard width > 4, height > 4 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let cornerRadius: CGFloat = style == "minimal" ? 10 : CGFloat(height) / 2
        let path = CGPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        switch style {
        case "glass":
            ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 0.97, alpha: 0.86))
        case "accent":
            ctx.setFillColor(CGColor(red: 0.15, green: 0.48, blue: 0.42, alpha: 0.92))
        case "minimal":
            ctx.setFillColor(CGColor(red: 0.06, green: 0.08, blue: 0.10, alpha: 0.58))
        default: // "pill"
            ctx.setFillColor(CGColor(red: 0.08, green: 0.14, blue: 0.12, alpha: 0.80))
        }
        ctx.addPath(path)
        ctx.fillPath()

        let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext
        attrString.draw(at: CGPoint(x: padX, y: padY))
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = ctx.makeImage() else { return nil }
        return CIImage(cgImage: cgImage)
    }
    private static func aspectFill(_ source: CIImage, in rect: CGRect) -> CIImage {
        let factor = max(rect.width/source.extent.width, rect.height/source.extent.height)
        let image = source.transformed(by: CGAffineTransform(translationX: -source.extent.minX, y: -source.extent.minY)).transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        return image.transformed(by: CGAffineTransform(translationX: rect.midX-image.extent.midX, y: rect.midY-image.extent.midY)).cropped(to: rect)
    }
    private static func recentClick(time: Double, samples: [DemoPointerSample]) -> DemoPointerSample? {
        // Search only the short visible pulse interval, not the whole recording.
        var low = 0, high = samples.count
        while low < high { let mid = (low+high)/2; if samples[mid].time <= time { low = mid+1 } else { high = mid } }
        var index = low - 1
        while index >= 0, time - samples[index].time < 0.45 { if samples[index].click && samples[index].inside { return samples[index] }; index -= 1 }
        return nil
    }
    private static let cursorImage: CIImage = {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data: nil, width: 24, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.move(to: CGPoint(x: 1, y: 29)); context.addLine(to: CGPoint(x: 2, y: 4)); context.addLine(to: CGPoint(x: 8, y: 10)); context.addLine(to: CGPoint(x: 13, y: 1)); context.addLine(to: CGPoint(x: 18, y: 4)); context.addLine(to: CGPoint(x: 13, y: 13)); context.addLine(to: CGPoint(x: 23, y: 13)); context.closePath()
        context.setFillColor(CGColor(gray: 0.12, alpha: 1)); context.setStrokeColor(CGColor(gray: 1, alpha: 1)); context.setLineWidth(1.5); context.drawPath(using: .fillStroke)
        return CIImage(cgImage: context.makeImage()!)
    }()
}

final class DemoVideoInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    var timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let trackID: CMPersistentTrackID
    let settings: DemoRenderSettings
    init(trackID: CMPersistentTrackID, duration: CMTime, settings: DemoRenderSettings) {
        self.trackID = trackID; self.settings = settings
        self.timeRange = CMTimeRange(start: .zero, duration: duration)
        requiredSourceTrackIDs = [NSNumber(value: trackID)]
    }
}
final class DemoVideoCompositor: NSObject, AVVideoCompositing {
    let sourcePixelBufferAttributes: [String: Any]? = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    let requiredPixelBufferAttributesForRenderContext: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true]
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let queue = DispatchQueue(label: "TransTools.demo.render", qos: .userInitiated)
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async {
            guard let instruction = request.videoCompositionInstruction as? DemoVideoInstruction,
                  let source = request.sourceFrame(byTrackID: instruction.trackID), let output = request.renderContext.newPixelBuffer() else {
                request.finish(with: NSError(domain: "DemoRender", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không đọc được khung hình."])); return
            }
            let sourceTime = DemoTimeMap.sourceTime(
                forCompositionTime: request.compositionTime.seconds,
                keptRanges: instruction.settings.keptRanges,
                speed: instruction.settings.project.edits.playbackSpeed
            )
            let frame = DemoRenderer.upright(CIImage(cvPixelBuffer: source), orientation: instruction.settings.sourceOrientation)
            let image = DemoRenderer.render(frame, time: sourceTime, settings: instruction.settings)
            self.context.render(image, to: output, bounds: CGRect(origin: .zero, size: instruction.settings.size), colorSpace: CGColorSpaceCreateDeviceRGB())
            request.finish(withComposedVideoFrame: output)
        }
    }
    func cancelAllPendingVideoCompositionRequests() { queue.sync {} }
}

struct DemoComposition {
    let asset: AVMutableComposition
    let video: AVMutableVideoComposition
    let audioMix: AVMutableAudioMix?

    static func make(project: DemoProject, samples: [DemoPointerSample], folder: URL) async throws -> Self {
        let source = AVURLAsset(url: folder.appendingPathComponent("source.mp4"))
        guard let sourceTrack = try await source.loadTracks(withMediaType: .video).first else { throw error("Bản ghi chưa có hình để mở.") }
        // The video track can end before the container (audio running longer). Segments
        // past its end would leave the compositor without frames and fail the export.
        let videoRange = try await sourceTrack.load(.timeRange)
        let sourceDuration = min(try await source.load(.duration).seconds, videoRange.end.seconds)
        let orientation = DemoRenderer.orientation(for: try await sourceTrack.load(.preferredTransform))
        let keptRanges = DemoTimeMap.keptRanges(duration: sourceDuration, edits: project.edits)
        guard !keptRanges.isEmpty else { throw error("Điểm kết thúc phải sau điểm bắt đầu.") }

        let composition = AVMutableComposition()
        let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!

        var insertCursor = CMTime.zero
        for segment in keptRanges {
            let range = CMTimeRange(
                start: CMTime(seconds: segment.lowerBound, preferredTimescale: 600),
                end: CMTime(seconds: segment.upperBound, preferredTimescale: 600)
            )
            try track.insertTimeRange(range, of: sourceTrack, at: insertCursor)
            insertCursor = insertCursor + range.duration
        }

        let unscaledDuration = insertCursor
        let speed = min(2.0, max(0.5, project.edits.playbackSpeed))
        let finalDuration: CMTime
        if abs(speed - 1.0) > 0.01 {
            finalDuration = CMTime(seconds: max(0.05, unscaledDuration.seconds / speed), preferredTimescale: 600)
            track.scaleTimeRange(CMTimeRange(start: .zero, duration: unscaledDuration), toDuration: finalDuration)
        } else {
            finalDuration = unscaledDuration
        }

        var mixParameters: [AVMutableAudioMixInputParameters] = []

        // 1. System Audio Tracks
        let sysAudioTracks = try await source.loadTracks(withMediaType: .audio)
        if project.edits.systemAudioVolume > 0.001 {
            for audio in sysAudioTracks {
                if let compAudio = try await addSegmentedAudio(audio, to: composition, keptRanges: keptRanges, unscaledDuration: unscaledDuration, finalDuration: finalDuration, speed: speed) {
                    let param = AVMutableAudioMixInputParameters(track: compAudio)
                    param.setVolume(Float(min(1.5, max(0, project.edits.systemAudioVolume))), at: .zero)
                    mixParameters.append(param)
                }
            }
        }

        // 2. Microphone Audio Tracks
        if project.hasMicrophone && project.edits.microphoneVolume > 0.001 {
            let microphoneURL = folder.appendingPathComponent("microphone.m4a")
            if FileManager.default.fileExists(atPath: microphoneURL.path) {
                let microphone = AVURLAsset(url: microphoneURL)
                for audio in try await microphone.loadTracks(withMediaType: .audio) {
                    if let compAudio = try await addSegmentedAudio(audio, to: composition, keptRanges: keptRanges, unscaledDuration: unscaledDuration, finalDuration: finalDuration, speed: speed) {
                        let param = AVMutableAudioMixInputParameters(track: compAudio)
                        param.setVolume(Float(min(1.5, max(0, project.edits.microphoneVolume))), at: .zero)
                        mixParameters.append(param)
                    }
                }
            }
        }

        // 3. Background Music (BGM) Track
        if let bgmName = project.edits.bgmFileName, !bgmName.isEmpty, project.edits.bgmVolume > 0.001 {
            let bgmURL = folder.appendingPathComponent(bgmName)
            if FileManager.default.fileExists(atPath: bgmURL.path) {
                let bgmAsset = AVURLAsset(url: bgmURL)
                if let bgmSourceTrack = try? await bgmAsset.loadTracks(withMediaType: .audio).first,
                   let bgmCompTrack = try? await addBackgroundMusic(
                       bgmSourceTrack,
                       to: composition,
                       targetDuration: finalDuration,
                       startOffset: project.edits.bgmStartOffset,
                       loop: project.edits.bgmLoop
                   ) {
                    let param = AVMutableAudioMixInputParameters(track: bgmCompTrack)
                    let targetVol = Float(min(1.5, max(0, project.edits.bgmVolume)))
                    let totalSec = finalDuration.seconds
                    if project.edits.bgmFadeInOut && totalSec >= 0.8 {
                        let fadeInSec = min(1.0, totalSec * 0.25)
                        let fadeOutSec = min(1.2, totalSec * 0.25)
                        param.setVolumeRamp(
                            fromStartVolume: 0.0,
                            toEndVolume: targetVol,
                            timeRange: CMTimeRange(start: .zero, duration: CMTime(seconds: fadeInSec, preferredTimescale: 600))
                        )
                        param.setVolumeRamp(
                            fromStartVolume: targetVol,
                            toEndVolume: 0.0,
                            timeRange: CMTimeRange(
                                start: CMTime(seconds: max(fadeInSec, totalSec - fadeOutSec), preferredTimescale: 600),
                                duration: CMTime(seconds: fadeOutSec, preferredTimescale: 600)
                            )
                        )
                    } else {
                        param.setVolume(targetVol, at: .zero)
                    }
                    mixParameters.append(param)
                }
            }
        }

        let audioMix: AVMutableAudioMix?
        if !mixParameters.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = mixParameters
            audioMix = mix
        } else {
            audioMix = nil
        }

        let settings = DemoRenderSettings(project: project, samples: samples, folder: folder, keptRanges: keptRanges, sourceOrientation: orientation)
        let video = AVMutableVideoComposition()
        video.customVideoCompositorClass = DemoVideoCompositor.self
        video.renderSize = settings.size
        video.frameDuration = CMTime(value: 1, timescale: 30)
        video.instructions = [DemoVideoInstruction(trackID: track.trackID, duration: finalDuration, settings: settings)]
        return Self(asset: composition, video: video, audioMix: audioMix)
    }

    private static func addSegmentedAudio(
        _ audio: AVAssetTrack,
        to composition: AVMutableComposition,
        keptRanges: [ClosedRange<Double>],
        unscaledDuration: CMTime,
        finalDuration: CMTime,
        speed: Double
    ) async throws -> AVMutableCompositionTrack? {
        let available = try await audio.load(.timeRange)
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        var cursor = CMTime.zero
        var insertedAny = false
        for segment in keptRanges {
            let segRange = CMTimeRange(
                start: CMTime(seconds: segment.lowerBound, preferredTimescale: 600),
                end: CMTime(seconds: segment.upperBound, preferredTimescale: 600)
            )
            let overlap = CMTimeRangeGetIntersection(segRange, otherRange: available)
            if overlap.duration.seconds > 0.01 {
                let offsetInSegment = overlap.start - segRange.start
                try track.insertTimeRange(overlap, of: audio, at: cursor + offsetInSegment)
                insertedAny = true
            }
            cursor = cursor + segRange.duration
        }
        guard insertedAny else {
            composition.removeTrack(track)
            return nil
        }
        if abs(speed - 1.0) > 0.01 {
            track.scaleTimeRange(CMTimeRange(start: .zero, duration: unscaledDuration), toDuration: finalDuration)
        }
        return track
    }

    private static func addBackgroundMusic(
        _ bgmTrack: AVAssetTrack,
        to composition: AVMutableComposition,
        targetDuration: CMTime,
        startOffset: Double,
        loop: Bool
    ) async throws -> AVMutableCompositionTrack? {
        let available = try await bgmTrack.load(.timeRange)
        let totalBgmSeconds = available.duration.seconds
        guard totalBgmSeconds > 0.05,
              let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }

        let safeOffset = min(max(0, startOffset), max(0, totalBgmSeconds - 0.05))
        var destinationCursor = CMTime.zero
        var firstPass = true

        while destinationCursor < targetDuration {
            let remaining = (targetDuration - destinationCursor).seconds
            guard remaining > 0.02 else { break }
            let passStart = firstPass ? safeOffset : 0.0
            firstPass = false
            let availableFromStart = max(0, totalBgmSeconds - passStart)
            guard availableFromStart > 0.02 else { break }
            let sliceSeconds = min(remaining, availableFromStart)
            let sliceRange = CMTimeRange(
                start: CMTime(seconds: passStart, preferredTimescale: 600),
                duration: CMTime(seconds: sliceSeconds, preferredTimescale: 600)
            )
            try track.insertTimeRange(sliceRange, of: bgmTrack, at: destinationCursor)
            destinationCursor = destinationCursor + sliceRange.duration
            if !loop { break }
        }
        return track
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "DemoComposition", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

enum DemoExporter {
    static func export(_ composition: DemoComposition, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await export(asset: composition.asset, video: composition.video, audioMix: composition.audioMix, to: destination, progress: progress)
    }

    /// Frame-by-frame MP4 export of any composition with a custom video compositor.
    static func export(asset: AVComposition, video videoComposition: AVVideoComposition, audioMix: AVAudioMix?, to destination: URL,
                       codec: AVVideoCodecType = .h264, bitRate: Int = 12_000_000, frameRate: Int = 30,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        let worker = Task.detached(priority: .userInitiated) {
            let reader = try AVAssetReader(asset: asset)
            let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            let video = AVAssetReaderVideoCompositionOutput(videoTracks: videoTracks, videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            video.videoComposition = videoComposition
            video.alwaysCopiesSampleData = false
            reader.add(video)
            let size = videoComposition.renderSize
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: codec, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height), AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitRate, AVVideoExpectedSourceFrameRateKey: frameRate]])
            writer.add(videoInput)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(video, videoInput)]
            if !tracks.isEmpty {
                let audio = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2])
                audio.audioTimePitchAlgorithm = .spectral
                if let customMix = audioMix {
                    audio.audioMix = customMix
                } else {
                    let mix = AVMutableAudioMix()
                    mix.inputParameters = tracks.map { track in let p = AVMutableAudioMixInputParameters(track: track); p.setVolume(tracks.count > 1 ? 0.65 : 1, at: .zero); return p }
                    audio.audioMix = mix
                }
                reader.add(audio)
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
                writer.add(input); pairs.append((audio, input))
            }
            do {
                guard writer.startWriting(), reader.startReading() else { throw writer.error ?? reader.error ?? failure() }
                writer.startSession(atSourceTime: .zero)
                var finished = Set<Int>()
                let duration = try await asset.load(.duration).seconds
                while finished.count < pairs.count {
                    try Task.checkCancellation()
                    guard writer.status == .writing, reader.status != .failed else { throw writer.error ?? reader.error ?? failure() }
                    var advanced = false
                    for (index, pair) in pairs.enumerated() where !finished.contains(index) && pair.1.isReadyForMoreMediaData {
                        if let sample = pair.0.copyNextSampleBuffer() {
                            guard pair.1.append(sample) else { throw writer.error ?? failure() }
                            if index == 0 { progress(min(1, sample.presentationTimeStamp.seconds / max(duration, 0.001))) }
                        } else { pair.1.markAsFinished(); finished.insert(index) }
                        advanced = true
                    }
                    if !advanced { try await Task.sleep(for: .milliseconds(2)) }
                }
                guard reader.status == .completed else { throw reader.error ?? failure() }
                await writer.finishWriting()
                guard writer.status == .completed else { throw writer.error ?? failure() }
            } catch {
                reader.cancelReading(); writer.cancelWriting(); try? FileManager.default.removeItem(at: destination); throw error
            }
        }
        try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
    private static func failure() -> NSError { NSError(domain: "DemoExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Chưa xuất được video. Dự án vẫn được giữ nguyên."]) }
}
