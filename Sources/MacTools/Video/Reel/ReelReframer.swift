import AVFoundation
import CoreImage
import Vision

/// Finds where the subject is in a clip so a 9:16 frame cut from a wide video follows it,
/// and aligns subjects across multiple photos at the exact same height and frame position ("1 góc nhiều cảnh").
enum ReelReframer {
    /// Samples per second of source video.
    static let sampleRate = 2.0

    enum SubjectKind: Equatable {
        case face
        case human
        case salient
    }

    struct SubjectDetection: Equatable {
        let kind: SubjectKind
        /// Anchor point (0…1 from top-left): eye-line for faces, head/chest for humans, centre for objects.
        let anchor: CGPoint
        /// Normalised height (0…1 of image height) in equivalent scale so faces/bodies/objects can be matched.
        let normalizedHeight: Double
        /// Raw bounding box in Vision coordinates (0…1 from bottom-left).
        let rawBox: CGRect
    }

    static func focusPath(for clip: ReelClip) async -> [ReelFocusPoint] {
        switch clip.kind {
        case .photo:
            guard let image = ReelComposition.loadPhoto(clip.url, longest: 640),
                  let cg = CIContext().createCGImage(image, from: image.extent),
                  let det = detectSubject(in: cg) else { return [] }
            return [ReelFocusPoint(time: 0, x: det.anchor.x, y: det.anchor.y, subjectHeight: det.normalizedHeight)]
        case .video:
            let asset = AVURLAsset(url: clip.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 640, height: 640)
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 10)
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 10)
            let step = max(1 / sampleRate, max(0, clip.outPoint-clip.inPoint) / 120)
            var raw: [ReelFocusPoint] = []
            var t = clip.inPoint
            while t <= clip.outPoint + 0.001 {
                if Task.isCancelled { return [] }
                if let frame = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image,
                   let det = detectSubject(in: frame) {
                    raw.append(ReelFocusPoint(time: t, x: det.anchor.x, y: det.anchor.y, subjectHeight: det.normalizedHeight))
                }
                t += step
            }
            return smooth(raw)
        }
    }

    /// Subject centre, 0…1 from the top-left.
    static func subject(in image: CGImage) -> CGPoint? {
        detectSubject(in: image)?.anchor
    }

    /// Detects the primary face, human body, or salient subject along with its anchor point and normalized height.
    static func detectSubject(in image: CGImage) -> SubjectDetection? {
        let faces = VNDetectFaceRectanglesRequest()
        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform([faces, people, saliency])

        let faceBoxes = (faces.results ?? []).filter { $0.confidence > 0.45 }.map(\.boundingBox)
        let humanBoxes = (people.results ?? []).filter { $0.confidence > 0.45 }.map(\.boundingBox)

        // 1. Primary Face: anchor right at the eye-line (56% up the face box) and measure face height.
        if let bestFace = faceBoxes.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            let eyeYBottomUp = bestFace.minY + bestFace.height * 0.56
            let anchor = CGPoint(x: bestFace.midX, y: 1.0 - eyeYBottomUp)
            return SubjectDetection(
                kind: .face,
                anchor: anchor,
                normalizedHeight: Double(bestFace.height),
                rawBox: bestFace
            )
        }

        // 2. Human Body (when face isn't directly detected): anchor at head/upper-chest level (~18% down from top of body)
        // and convert body height to equivalent head/face scale (~0.22 of body height) so face & body photos match seamlessly.
        if let bestHuman = humanBoxes.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            let headYBottomUp = bestHuman.maxY - bestHuman.height * 0.18
            let anchor = CGPoint(x: bestHuman.midX, y: 1.0 - headYBottomUp)
            return SubjectDetection(
                kind: .human,
                anchor: anchor,
                normalizedHeight: Double(bestHuman.height * 0.22),
                rawBox: bestHuman
            )
        }

        // 3. Salient Object / Pet / Product: anchor at centre and measure object height.
        if let salient = saliency.results?.first?.salientObjects?.max(by: {
            $0.confidence * Float($0.boundingBox.width * $0.boundingBox.height) < $1.confidence * Float($1.boundingBox.width * $1.boundingBox.height)
        }) {
            let box = salient.boundingBox
            let anchor = CGPoint(x: box.midX, y: 1.0 - box.midY)
            return SubjectDetection(
                kind: .salient,
                anchor: anchor,
                normalizedHeight: Double(box.height * 0.35),
                rawBox: box
            )
        }
        return nil
    }

    /// Steady camera: a moving average, then a cap on how fast the frame may pan.
    static func smooth(_ points: [ReelFocusPoint], window: Int = 2, maxSpeed: Double = 0.35) -> [ReelFocusPoint] {
        guard points.count > 1 else { return points }
        var averaged: [ReelFocusPoint] = []
        for index in points.indices {
            let range = max(0, index - window)...min(points.count - 1, index + window)
            let slice = points[range]
            let heights = slice.compactMap(\.subjectHeight)
            let avgHeight = heights.isEmpty ? nil : heights.reduce(0, +) / Double(heights.count)
            averaged.append(ReelFocusPoint(time: points[index].time,
                                           x: slice.map(\.x).reduce(0, +) / Double(slice.count),
                                           y: slice.map(\.y).reduce(0, +) / Double(slice.count),
                                           subjectHeight: avgHeight))
        }
        var result = [averaged[0]]
        for point in averaged.dropFirst() {
            let previous = result[result.count - 1]
            let limit = maxSpeed * max(point.time - previous.time, 0.01)
            func step(_ from: Double, _ to: Double) -> Double { from + min(limit, max(-limit, to - from)) }
            result.append(ReelFocusPoint(time: point.time,
                                         x: step(previous.x, point.x),
                                         y: step(previous.y, point.y),
                                         subjectHeight: point.subjectHeight ?? previous.subjectHeight))
        }
        return result
    }

    /// Aligns all clips in `project` so that the detected person/subject in every photo appears at the
    /// exact same canvas coordinate `(targetX, targetY)` and normalized to the same height (`zoom`),
    /// with optional fast match-cut pacing ("xuất hiện 1 góc nhiều cảnh").
    static func alignSubjects(
        in project: ReelProject,
        pace: ReelMatchCutPace = .fast,
        beatStep: Double? = nil
    ) async -> (project: ReelProject, alignedCount: Int) {
        guard !project.clips.isEmpty else { return (project, 0) }
        var out = project
        let canvasSize = project.renderSize
        let context = CIContext(options: [.cacheIntermediates: false])

        struct ClipSubjectMetric {
            let index: Int
            let detection: SubjectDetection
            /// Subject height relative to the 9:16 canvas height when the image is fill-scaled at zoom = 1.0.
            let canvasSubjectHeight: Double
        }

        var metrics: [ClipSubjectMetric] = []
        for (index, clip) in out.clips.enumerated() {
            if Task.isCancelled { break }
            var cgFrame: CGImage?
            switch clip.kind {
            case .photo:
                if let ci = ReelComposition.loadPhoto(clip.url, longest: 720) {
                    cgFrame = context.createCGImage(ci, from: ci.extent)
                }
            case .video:
                let asset = AVURLAsset(url: clip.url)
                let gen = AVAssetImageGenerator(asset: asset)
                gen.appliesPreferredTrackTransform = true
                gen.maximumSize = CGSize(width: 640, height: 640)
                cgFrame = try? await gen.image(at: CMTime(seconds: clip.inPoint, preferredTimescale: 600)).image
            }

            guard let cg = cgFrame, let det = detectSubject(in: cg) else { continue }
            let sw = max(CGFloat(cg.width), 1), sh = max(CGFloat(cg.height), 1)
            let baseScale = max(canvasSize.width / sw, canvasSize.height / sh)
            let filledHeightRatio = Double((sh * baseScale) / max(canvasSize.height, 1))
            let canvasSubjHeight = max(0.025, det.normalizedHeight * filledHeightRatio)
            metrics.append(ClipSubjectMetric(index: index, detection: det, canvasSubjectHeight: canvasSubjHeight))
        }

        let peopleCount = metrics.filter { $0.detection.kind == .face || $0.detection.kind == .human }.count
        let targetY: Double = peopleCount * 2 >= max(1, metrics.count) ? 0.38 : 0.46
        let targetX: Double = 0.50

        // Choose reference subject height at the 65th percentile so wider shots zoom IN to match medium-close shots.
        let sortedHeights = metrics.map(\.canvasSubjectHeight).sorted()
        let referenceHeight: Double = {
            guard !sortedHeights.isEmpty else { return 0.16 }
            let idx = min(sortedHeights.count - 1, Int(Double(sortedHeights.count - 1) * 0.65))
            return sortedHeights[idx]
        }()

        let metricByIndex = Dictionary(uniqueKeysWithValues: metrics.map { ($0.index, $0) })
        let stepSeconds: Double? = switch pace {
        case .flash, .fast, .medium:
            pace.seconds
        case .beatSync:
            if let beatStep, beatStep > 0.12 {
                // Subdivide slow beats so match-cut stays energetic (0.22s … 0.42s per photo)
                beatStep > 0.52 ? max(0.22, beatStep / 2.0) : min(0.45, max(0.20, beatStep))
            } else {
                0.30
            }
        case .keepDuration:
            nil
        }

        for index in out.clips.indices {
            var clip = out.clips[index]
            clip.fit = .fill
            clip.autoReframe = true
            clip.subjectLock = true
            clip.targetX = targetX
            clip.targetY = targetY
            clip.panX = 0
            clip.panY = 0
            clip.transition = .cut

            if let m = metricByIndex[index] {
                let rawZoom = referenceHeight / max(0.025, m.canvasSubjectHeight)
                clip.zoom = (min(2.35, max(0.75, rawZoom)) * 100).rounded() / 100
                clip.focusPath = [
                    ReelFocusPoint(
                        time: clip.inPoint,
                        x: m.detection.anchor.x,
                        y: m.detection.anchor.y,
                        subjectHeight: m.detection.normalizedHeight
                    )
                ]
            } else if let first = clip.focusPath.first {
                // Keep a single stationary point so the photo does not drift during match-cut.
                clip.focusPath = [ReelFocusPoint(time: clip.inPoint, x: first.x, y: first.y, subjectHeight: first.subjectHeight)]
                clip.zoom = 1.0
            }

            if let stepSeconds {
                if clip.kind == .photo {
                    clip.inPoint = 0
                    clip.outPoint = stepSeconds
                } else {
                    clip.outPoint = max(clip.inPoint + 0.25, clip.inPoint + stepSeconds * max(clip.speed, 0.1))
                }
            }
            out.clips[index] = clip
        }

        return (out, metrics.count)
    }
}
