import AppKit
import CoreImage
import Security
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// "Chỉnh thông minh": understands the photo and plans a few named, switchable steps.
/// Apple Intelligence looks at the picture when it can (Private Cloud Compute first when
/// allowed, then the on-device model); otherwise the Vision analysis and rules plan it.
enum SmartEditPlanner {
    static let allowCloudKey = "SmartEditAllowCloud"

    /// `PrivateCloudComputeLanguageModel` triggers a `fatalError` inside `FoundationModels` when
    /// called without the managed `com.apple.developer.private-cloud-compute` entitlement.
    static var hasPrivateCloudComputeEntitlement: Bool {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.private-cloud-compute" as CFString, nil) != nil
    }

    /// Plans an edit for an oriented preview. `maskKey` must be the key its masks are cached under.
    /// Runs 100% on-device (Apple Intelligence Vision on Neural Engine + ProGrade Studio) for privacy.
    static func plan(image: CGImage, maskKey: String, insights: PhotoInsights, allowCloud: Bool = false) async -> SmartEditState {
        let shadows = ContextShadows.analyze(image, maskKey: maskKey, faces: insights.faces)
        if let mask = shadows.mask { SmartMaskCache.shared.insert(mask, .darkAreas, key: maskKey) }
        let measure = GradeMeasure.measure(image, faces: insights.faces)
        var rules = rulesPlan(insights: insights, shadows: shadows)
        var preferred: GradeStyle?

        #if canImport(FoundationModels)
        if #available(macOS 27.0, *) {
            if let (ai, source, providerName) = await AIPlanner.plan(
                image: image, insights: insights, shadows: shadows, measure: measure
            ) {
                rules = merge(ai: ai, source: source, providerName: providerName, rules: rules, insights: insights, shadows: shadows)
                preferred = GradeStyle(rawValue: ai.style)
            } else if let (pick, source) = await AIStylist.choose(image: image, insights: insights, allowCloud: false) {
                rules.source = source
                rules.providerName = "Studio Chuyên sâu (trên máy)"
                if !pick.description.isEmpty { rules.summary = pick.description }
                if !pick.intent.isEmpty { rules.intent = pick.intent }
                preferred = pick.style
            }
        }
        #endif
        return ProGrade.plan(image: image, maskKey: maskKey, insights: insights, shadows: shadows,
                             measure: measure, rules: rules, preferred: preferred, deepStudio: true)
    }

    // MARK: Rules (every Mac)

    static func rulesPlan(insights i: PhotoInsights, shadows s: ShadowAnalysis) -> SmartEditState {
        var state = SmartEditState()
        var steps: [SmartEditStep] = []
        let document = i.scenes.contains(.document)

        var tone = AutoEnhance.adjust(for: i)
        // A backlit subject is fixed locally below; lifting the whole photo would wash out the sky.
        if s.backlit { tone.exposure = min(tone.exposure, 0.1); tone.shadows = min(tone.shadows, 0.1) }
        if s.lowKey || i.scenes.contains(.night) { tone.exposure = min(tone.exposure, 0); tone.shadows = min(tone.shadows, 0.1) }
        if !tone.isNeutral {
            steps.append(SmartEditStep(id: "tone", title: document ? "Rõ chữ, sáng đều" : "Cân bằng sáng và màu",
                                       reason: "Theo độ sáng và màu tổng thể của ảnh", adjust: tone))
        }
        if !document {
            steps += darkAreaSteps(s, night: i.scenes.contains(.night))
            if !i.faces.isEmpty {
                var face = PhotoAdjust()
                face.exposure = max(0.08, min(0.32, ((0.54 - s.subjectLuma) * 0.6 * 100).rounded() / 100))
                face.shadows = 0.12
                face.temperature = 6
                face.clarity = -0.05
                steps.append(SmartEditStep(id: "faces", title: "Da mặt sáng và ấm", reason: "\(i.faces.count) khuôn mặt", region: .faces, adjust: face))
            }
            if i.hasSubject {
                var subj = PhotoAdjust()
                if !s.backlit, s.subjectLuma < s.backgroundLuma - 0.03 || s.subjectLuma < 0.44 {
                    subj.exposure = min(0.22, max(0.06, ((0.48 - s.subjectLuma) * 0.45 * 100).rounded() / 100))
                    subj.shadows = 0.08
                }
                subj.clarity = i.faces.isEmpty ? 0.14 : 0.06
                if !subj.isNeutral {
                    steps.append(SmartEditStep(id: "subject", title: "Tách khối chủ thể",
                                               reason: "Làm rõ chi tiết và độ nổi của chủ thể chính",
                                               region: .subject, adjust: subj))
                }
                if !s.lowKey, s.backgroundLuma > s.subjectLuma + 0.08, s.backgroundLuma > 0.55 {
                    var bg = PhotoAdjust()
                    bg.exposure = -0.10
                    bg.highlights = -0.12
                    bg.saturation = -0.06
                    steps.append(SmartEditStep(id: "bg-calm", title: "Dịu nền tôn chủ thể",
                                               reason: "Nền sáng hơn chủ thể, hạ nhẹ để tập trung ánh nhìn",
                                               region: .background, adjust: bg))
                }
            }
            if i.hasSky {
                var sky = PhotoAdjust()
                if i.scenes.contains(.sunset) { sky.temperature = 18; sky.saturation = 0.25; sky.highlights = -0.25 }
                else { sky.saturation = 0.25; sky.temperature = -14; sky.highlights = -0.3; sky.exposure = -0.1 }
                steps.append(SmartEditStep(id: "sky", title: i.scenes.contains(.sunset) ? "Hoàng hôn rực hơn" : "Trời xanh, giữ mây",
                                           reason: "Bầu trời ước lượng theo màu và vị trí", region: .sky, adjust: sky))
            }
            if let cast = s.shadowCast {
                var fix = PhotoAdjust()
                // Counter the cast: a green shadow wants magenta tint, a blue one wants warmth.
                fix.tint = min(15, max(-15, (cast[1] - (cast[0] + cast[2]) / 2) * 260))
                fix.temperature = min(15, max(-15, (cast[2] - cast[0]) * 220))
                if abs(fix.tint) > 2 || abs(fix.temperature) > 2 {
                    steps.append(SmartEditStep(id: "cast", title: "Khử ám màu vùng tối", reason: "Vùng tối bị ngả màu",
                                               region: .darkAreas, adjust: fix))
                }
            }
        }
        state.steps = steps
        state.summary = insights(i, s)
        state.intent = steps.isEmpty ? "Ảnh đã cân bằng, không cần chỉnh nhiều." : steps.map(\.title).joined(separator: ", ")
        return state
    }

    /// Dark areas, decided by what they are: light up what matters, keep depth elsewhere.
    static func darkAreaSteps(_ s: ShadowAnalysis, night: Bool) -> [SmartEditStep] {
        guard s.importantDarkFraction > 0.004 else { return [] }
        var lift = PhotoAdjust()
        let need = min(1, s.importantDarkFraction * 6 + (s.backlit ? 0.4 : 0))
        lift.exposure = (night || s.lowKey ? 0.25 : 0.55) * need + 0.1
        lift.shadows = 0.35 * need + 0.1
        lift.blacks = -0.05   // keep a true black so the lift does not look grey
        let title = s.backlit ? "Làm sáng chủ thể bị ngược sáng" : "Làm sáng vùng tối quan trọng"
        var steps = [SmartEditStep(id: "dark-lift", title: title,
                                   reason: s.backlit ? "Chủ thể tối hơn hẳn phần còn lại" : "Vùng tối nằm ở chỗ mắt nhìn vào",
                                   region: .darkAreas, adjust: lift)]
        if s.darkFraction > 0.3, s.lowKey || night {
            steps.append(SmartEditStep(id: "keep-mood", title: "Giữ nền tối cho chiều sâu", reason: "Ảnh tối có chủ đích",
                                       region: .background, adjust: { var a = PhotoAdjust(); a.blacks = -0.1; a.saturation = -0.05; return a }()))
        }
        return steps
    }

    private static func insights(_ i: PhotoInsights, _ s: ShadowAnalysis) -> String {
        var parts = [i.summary]
        if s.backlit { parts.append("chủ thể ngược sáng") }
        else if s.lowKey { parts.append("ảnh tối có chủ đích") }
        else if s.importantDarkFraction > 0.02 { parts.append("có vùng tối ở chỗ quan trọng") }
        return parts.joined(separator: " · ")
    }

    // MARK: Apple Intelligence result → steps

    /// The model's plan wins on intent and values; rules fill in what it cannot know
    /// (the context dark-area mask, colour cast), and values are clamped.
    static func merge(ai: AIPhotoPlanValues, source: SmartEditState.Source, providerName: String? = nil,
                      rules: SmartEditState, insights: PhotoInsights, shadows: ShadowAnalysis) -> SmartEditState {
        var state = SmartEditState()
        state.source = source
        state.providerName = providerName
        state.summary = ai.description.isEmpty ? rules.summary : ai.description
        state.intent = ai.intent.isEmpty ? rules.intent : ai.intent
        var steps: [SmartEditStep] = []

        var global = PhotoAdjust()
        global.exposure = clamp(ai.exposure, -0.8, 0.8); global.contrast = clamp(ai.contrast, -0.4, 0.5)
        global.highlights = clamp(ai.highlights, -0.8, 0.3); global.shadows = clamp(ai.shadows, -0.3, 0.6)
        global.whites = clamp(ai.whites, -0.5, 0.5); global.blacks = clamp(ai.blacks, -0.5, 0.5)
        global.temperature = clamp(ai.temperature, -35, 35); global.tint = clamp(ai.tint, -20, 20)
        global.vibrance = clamp(ai.vibrance, -0.3, 0.7); global.clarity = clamp(ai.clarity, 0, 0.5)
        if !global.isNeutral {
            steps.append(SmartEditStep(id: "tone", title: "Cân bằng sáng và màu", reason: state.intent, adjust: global))
        }

        // Dark areas: the model says what they mean; the context mask says where they are.
        switch ai.darkAreas {
        case "brighten": steps += darkAreaSteps(shadows, night: false)
        case "deepen":
            var deepen = PhotoAdjust(); deepen.blacks = -0.15; deepen.shadows = -0.1
            steps.append(SmartEditStep(id: "deepen", title: "Làm sâu vùng tối", reason: "Tăng chiều sâu", region: .background, adjust: deepen))
        default:
            steps += darkAreaSteps(shadows, night: true).filter { $0.id != "dark-lift" || shadows.backlit }
        }

        let available: Set<MaskKind> = {
            var kinds: Set<MaskKind> = [.darkAreas]
            if insights.hasSubject { kinds.formUnion([.subject, .background]) }
            if insights.scenes.contains(.people) || !insights.faces.isEmpty { kinds.insert(.person) }
            if !insights.faces.isEmpty { kinds.insert(.faces) }
            if insights.hasSky { kinds.insert(.sky) }
            return kinds
        }()
        for (index, region) in ai.regions.enumerated() {
            guard let kind = MaskKind(rawValue: region.region), available.contains(kind) else { continue }
            var a = PhotoAdjust()
            a.exposure = clamp(region.exposure, -0.8, 0.8); a.shadows = clamp(region.shadows, -0.4, 0.6)
            a.temperature = clamp(region.temperature, -30, 30); a.saturation = clamp(region.saturation, -0.5, 0.5)
            a.clarity = clamp(region.clarity, -0.2, 0.5)
            guard !a.isNeutral, !steps.contains(where: { $0.region == kind && kind == .darkAreas }) else { continue }
            steps.append(SmartEditStep(id: "ai-\(kind.rawValue)-\(index)", title: region.title.isEmpty ? kind.title : region.title,
                                       reason: region.reason, region: kind, adjust: a))
        }
        // Carry over measured regional steps (faces, subject, sky, shadow cast) when AI did not override that region.
        for fallback in rules.steps where fallback.region != nil && fallback.region != .darkAreas {
            if !steps.contains(where: { $0.region == fallback.region }) {
                steps.append(fallback)
            }
        }
        if let cast = rules.steps.first(where: { $0.id == "cast" }) { steps.append(cast) }
        if PhotoPreset.preset(ai.preset) != nil {
            state.preset = ai.preset
            state.presetAmount = clamp(ai.presetAmount, 0, 0.8)
        }
        state.steps = steps
        return state
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v.isFinite ? min(hi, max(lo, v)) : 0 }

    /// Builds a rich Vietnamese telemetry prompt from Vision, context shadows and colorimetric measurements.
    static func telemetrySummary(insights: PhotoInsights, shadows: ShadowAnalysis, measure m: GradeMeasure) -> String {
        var parts: [String] = [
            "Nhận diện: \(insights.summary)",
            "Phân vị độ sáng P2=\(String(format: "%.2f", m.low)), P50=\(String(format: "%.2f", m.median)), P98=\(String(format: "%.2f", m.high))",
            "Cháy sáng=\(String(format: "%.1f%%", m.clippedHigh * 100)), bệt tối=\(String(format: "%.1f%%", m.clippedLow * 100))",
            "Chủ thể sáng=\(String(format: "%.2f", shadows.subjectLuma)), nền sáng=\(String(format: "%.2f", shadows.backgroundLuma)), vùng tối=\(Int(shadows.darkFraction * 100))%"
        ]
        if shadows.backlit { parts.append("chủ thể bị ngược sáng") }
        if shadows.lowKey { parts.append("ảnh tối có chủ đích (low-key)") }
        if let skin = m.skin {
            let hue = skin.hue > 180 ? skin.hue - 360 : skin.hue
            parts.append("Da mặt: độ sáng=\(String(format: "%.2f", skin.luma)), sắc độ=\(Int(hue.rounded()))°, bão hoà=\(Int(skin.saturation * 100))%")
        }
        if let neutral = m.neutral {
            let rg = Int(((neutral.r - neutral.b) * 100).rounded())
            let gm = Int(((neutral.g - (neutral.r + neutral.b) * 0.5) * 100).rounded())
            parts.append("Tham chiếu cân bằng trắng: lệch ấm/lạnh=\(rg), lệch lục/hồng=\(gm)")
        }
        if m.noise > 0.008 { parts.append("Độ nhiễu vùng tối=\(String(format: "%.3f", m.noise))") }
        return parts.joined(separator: "; ") + "."
    }

    /// Encodes a downscaled CGImage as JPEG data for multimodal Cloud Vision requests.
    static func jpegData(from image: CGImage, maxSide: Int = 1024, quality: Double = 0.84) -> Data? {
        let small = ImageRenderPipeline.downscaled(image, maxSide: maxSide)
        let rep = NSBitmapImageRep(cgImage: small)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    // MARK: Aesthetics

    /// Scores each candidate plan at a few strengths and keeps the best-looking result.
    static func pickBest(_ candidates: [SmartEditState], image: CGImage, maskKey: String) -> SmartEditState {
        guard var first = candidates.first else { return SmartEditState() }
        guard #available(macOS 15.0, *) else { return first }
        let small = ImageRenderPipeline.downscaled(image, maxSide: 512)
        let inputCI = CIImage(cgImage: small)
        let maskSource = SmartMaskSource(key: maskKey, image: small, computeIfMissing: false)
        let space = small.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let ciContext = CIContext(options: [.cacheIntermediates: false])
        func score(_ state: SmartEditState?) -> (Double, Bool)? {
            guard let state else { return Aesthetics.score(small) }
            var photo = PhotoEdits()
            photo.smartEdit = state
            let effective = photo.effective
            var output = PhotoProcessor.applyGlobal(effective, to: inputCI)
            output = MaskRenderer.applyLocal(effective.masks, to: output, source: maskSource)
            guard let cg = ciContext.createCGImage(output, from: inputCI.extent, format: .RGBA8, colorSpace: space) else { return nil }
            return Aesthetics.score(cg)
        }
        guard let before = score(nil) else { return first }
        first.scoreBefore = before.0
        if before.1 { return first }   // screenshots and documents: aesthetics do not apply

        var best: (index: Int, strength: Double, value: Double)?
        for (index, candidate) in candidates.enumerated() where !candidate.steps.isEmpty || candidate.preset != nil {
            for strength in [0.35, 0.6, 0.85, 1.0] {
                var trial = candidate
                trial.strength = strength
                guard let value = score(trial)?.0 else { continue }
                if best == nil || value > best!.value { best = (index, strength, value) }
            }
        }
        guard let best else { return first }
        var chosen = candidates[best.index]
        if best.index != 0 {
            chosen.source = first.source
            chosen.providerName = first.providerName
            chosen.summary = first.summary.isEmpty ? chosen.summary : first.summary
        }
        chosen.scoreBefore = before.0
        if best.value >= before.0 {
            chosen.strength = best.strength
            chosen.scoreAfter = best.value
        } else {
            chosen.strength = 0.35
            chosen.scoreAfter = nil
            chosen.intent += " (ảnh gốc đã đẹp, chỉ chỉnh rất nhẹ)"
        }
        return chosen
    }
}

enum Aesthetics {
    /// Overall score (-1…1) and whether Vision sees a utility image (screenshot, document).
    static func score(_ image: CGImage) -> (Double, Bool)? {
        guard #available(macOS 15.0, *) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let result = request.results?.first else { return nil }
        return (Double(result.overallScore), result.isUtility)
    }
}

/// The model's answer in plain values, so the merge works without FoundationModels.
struct AIPhotoPlanValues {
    struct Region { var region: String; var title: String; var reason: String
        var exposure = 0.0, shadows = 0.0, temperature = 0.0, saturation = 0.0, clarity = 0.0 }
    var description = ""
    var intent = ""
    var style = "natural"
    var darkAreas = "keepMood"
    var exposure = 0.0, contrast = 0.0, highlights = 0.0, shadows = 0.0
    var whites = 0.0, blacks = 0.0
    var temperature = 0.0, tint = 0.0, vibrance = 0.0, clarity = 0.0
    var regions: [Region] = []
    var preset = "none"
    var presetAmount = 0.0
}

#if canImport(FoundationModels)
/// Flat on purpose: the on-device model fails on nested lists and fractional range guides,
/// so ranges are described in words and the app clamps every value.
@available(macOS 27.0, *)
@Generable
struct AIPhotoPlan {
    @Guide(description: "Mô tả bức ảnh bằng tiếng Việt trong một câu ngắn: chủ đề, ánh sáng, không khí.")
    var description: String
    @Guide(description: "Mục tiêu chỉnh ảnh bằng tiếng Việt, ngắn gọn, ví dụ: làm sáng khuôn mặt, giữ trời rực, ấm hơn.")
    var intent: String
    @Guide(description: "Phong cách màu hợp nhất: natural (tự nhiên), clean (trong trẻo, tươi sáng), cinematic (điện ảnh, chiều sâu), warm (ấm áp, nắng vàng).",
           .anyOf(["natural", "clean", "cinematic", "warm"]))
    var style: String
    @Guide(description: "Vùng tối nên làm gì theo ngữ cảnh: brighten nếu chủ thể hoặc khuôn mặt bị tối, keepMood nếu tối có chủ đích (đêm, low-key), deepen nếu cần thêm chiều sâu.",
           .anyOf(["brighten", "keepMood", "deepen"]))
    var darkAreas: String
    @Guide(description: "Phơi sáng toàn ảnh, từ -0.8 đến 0.8, thường gần 0") var exposure: Double
    @Guide(description: "Tương phản, từ -0.4 đến 0.5") var contrast: Double
    @Guide(description: "Vùng sáng, từ -0.8 đến 0.3; âm để cứu chi tiết bị cháy") var highlights: Double
    @Guide(description: "Vùng tối toàn ảnh, từ -0.3 đến 0.6") var shadows: Double
    @Guide(description: "Điểm trắng, từ -0.4 đến 0.4; 0 nếu đã cân bằng") var whites: Double
    @Guide(description: "Điểm đen, từ -0.4 đến 0.3; âm nhẹ để tăng độ sâu") var blacks: Double
    @Guide(description: "Nhiệt độ màu, từ -35 (lạnh) đến 35 (ấm)") var temperature: Double
    @Guide(description: "Độ lệch màu lục/hồng (tint), từ -20 đến 20") var tint: Double
    @Guide(description: "Vibrance (độ rực màu tự nhiên), từ -0.3 đến 0.7") var vibrance: Double
    @Guide(description: "Độ rõ chi tiết khối (clarity), từ 0 đến 0.4") var clarity: Double
    @Guide(description: "Làm sáng riêng chủ thể chính, từ -0.5 đến 0.8; 0 nếu không cần") var subjectExposure: Double
    @Guide(description: "Làm sáng riêng khuôn mặt, từ 0 đến 0.6; 0 nếu không có người") var faceExposure: Double
    @Guide(description: "Làm trời xanh đậm và giữ mây, từ 0 đến 1; 0 nếu không có trời") var skyBoost: Double
    @Guide(description: "Làm dịu và tối nền để nổi chủ thể, từ 0 đến 1") var backgroundDim: Double
}

@available(macOS 27.0, *)
enum AIPlanner {
    static func plan(image: CGImage, insights: PhotoInsights, shadows: ShadowAnalysis,
                     measure: GradeMeasure) async -> (plan: AIPhotoPlanValues, source: SmartEditState.Source, providerName: String?)? {
        let device = SystemLanguageModel.default
        guard case .available = device.availability else { return nil }
        let picture = ImageRenderPipeline.downscaled(image, maxSide: 1024)
        let facts = SmartEditPlanner.telemetrySummary(insights: insights, shadows: shadows, measure: measure)
        let instructions = """
        Bạn là chuyên gia chỉnh màu ảnh (Colorist & Retoucher) chuyên nghiệp. \
        Nhìn bức ảnh thật và dữ kiện đo quang học (P2, P50, P98, cân bằng trắng, độ sáng da mặt, chủ thể/nền), \
        hãy đề xuất chỉnh tinh tế, tự nhiên, có chiều sâu, không quá tay. \
        Mọi giá trị mặc định là 0; chỉ đổi giá trị nào thật sự cần cho chính bức ảnh này. \
        Chỉ đổi nhiệt độ màu và tint khi ảnh bị ám màu hoặc cần tôn không khí. \
        Ảnh đêm hoặc tối có chủ đích thì không nâng sáng toàn ảnh. \
        Giữ màu da mặt tự nhiên và hồng hào vừa phải. Ảnh chụp màn hình hoặc tài liệu thì chỉ chỉnh rất nhẹ.
        """
        let studioLabel = "Studio Chuyên sâu (trên máy)"
        let options = GenerationOptions(temperature: 0.15)
        if device.capabilities.contains(.vision) {
            do {
                let session = LanguageModelSession(model: device, instructions: instructions)
                let response = try await session.respond(generating: AIPhotoPlan.self, options: options) {
                    facts
                    Attachment(picture)
                }
                return (values(response.content), .device, studioLabel)
            } catch {}
        }
        do {
            let session = LanguageModelSession(model: device, instructions: instructions)
            let response = try await session.respond(to: facts, generating: AIPhotoPlan.self, options: options)
            return (values(response.content), .device, studioLabel)
        } catch {}
        return nil
    }

    private static func values(_ p: AIPhotoPlan) -> AIPhotoPlanValues {
        var v = AIPhotoPlanValues()
        v.description = p.description; v.intent = p.intent; v.style = p.style; v.darkAreas = p.darkAreas
        v.exposure = p.exposure; v.contrast = p.contrast; v.highlights = p.highlights; v.shadows = p.shadows
        v.whites = p.whites; v.blacks = p.blacks
        v.temperature = p.temperature; v.tint = p.tint; v.vibrance = p.vibrance; v.clarity = p.clarity
        if abs(p.subjectExposure) > 0.03 {
            v.regions.append(.init(region: "subject", title: p.subjectExposure > 0 ? "Làm sáng chủ thể" : "Dịu chủ thể",
                                   reason: "Theo Apple Intelligence", exposure: p.subjectExposure, clarity: 0.15))
        }
        if p.faceExposure > 0.03 {
            v.regions.append(.init(region: "faces", title: "Làm sáng khuôn mặt", reason: "Theo Apple Intelligence",
                                   exposure: p.faceExposure, temperature: 6))
        }
        if p.skyBoost > 0.05 {
            v.regions.append(.init(region: "sky", title: "Trời xanh, giữ mây", reason: "Theo Apple Intelligence",
                                   exposure: -0.15 * p.skyBoost, temperature: -16 * p.skyBoost, saturation: 0.3 * p.skyBoost))
        }
        if p.backgroundDim > 0.05 {
            v.regions.append(.init(region: "background", title: "Dịu nền cho nổi chủ thể", reason: "Theo Apple Intelligence",
                                   exposure: -0.35 * p.backgroundDim, saturation: -0.2 * p.backgroundDim))
        }
        return v
    }
}
#endif
