import AppKit
import AVFoundation
import CoreImage
import Vision

/// Individual clip visual semantics extracted via Apple Vision on macOS.
struct ReelClipVisualFeatures: Equatable {
    var clipId: UUID
    var path: String
    var facesCount: Int = 0
    var humanCount: Int = 0
    var hasChildOrBaby: Bool = false
    var hasGroupOrFamily: Bool = false
    var primarySubjectBox: CGRect? = nil
    var normalizedSubjectHeight: Double? = nil

    // Semantic category confidence scores (0.0 … 1.0)
    var kidsScore: Double = 0
    var familyPartyScore: Double = 0
    var birthdayScore: Double = 0
    var foodScore: Double = 0
    var natureScore: Double = 0
    var travelScore: Double = 0
    var sunsetScore: Double = 0
    var nightScore: Double = 0
    var fashionScore: Double = 0
    var aestheticScore: Double = 0.5
    var detectedLabels: [String] = []

    init(clipId: UUID = UUID(), path: String) {
        self.clipId = clipId
        self.path = path
    }
}

/// Collective Apple Intelligence visual understanding of the imported media in a Reel.
struct ReelVisualProjectProfile: Equatable {
    var summaryDescription: String = ""
    var detectedThemes: [String] = []
    var rankedTemplates: [(template: ReelPhotoTemplate, reason: String, score: Double)] = []
    var suggestedMusicVibe: String = "Vlog"
    var clipFeatures: [ReelClipVisualFeatures] = []

    var topSuggestedTemplates: [ReelPhotoTemplate] {
        rankedTemplates.map(\.template)
    }

    func reason(for template: ReelPhotoTemplate) -> String? {
        rankedTemplates.first(where: { $0.template == template })?.reason
    }

    static func == (lhs: ReelVisualProjectProfile, rhs: ReelVisualProjectProfile) -> Bool {
        lhs.summaryDescription == rhs.summaryDescription &&
        lhs.suggestedMusicVibe == rhs.suggestedMusicVibe &&
        lhs.topSuggestedTemplates == rhs.topSuggestedTemplates
    }
}

/// Apple Intelligence visual engine for smart template recommendation and media scene recognition.
final class ReelVisionIntelligence: @unchecked Sendable {
    static let shared = ReelVisionIntelligence()

    private var featureCache: [String: ReelClipVisualFeatures] = [:]
    private let cacheLock = NSLock()

    private init() {}

    // MARK: - Vocabulary Taxonomies for Vision Classification

    private static let foodKeywords = [
        "food", "dish", "meal", "cuisine", "dessert", "snack", "baked", "bread",
        "coffee", "tea", "drink", "beverage", "cafe", "restaurant", "dining",
        "fruit", "vegetable", "plate", "bowl", "meat", "soup", "noodle", "breakfast", "lunch", "dinner"
    ]

    private static let natureKeywords = [
        "plant", "tree", "flower", "garden", "foliage", "grass", "forest", "leaf",
        "nature", "greenery", "botanical", "field", "park", "woodland", "flora", "jungle", "rural", "farm"
    ]

    private static let travelKeywords = [
        "travel", "tourism", "vacation", "trip", "beach", "ocean", "sea", "mountain",
        "landscape", "coast", "lake", "waterfall", "river", "landmark", "monument",
        "resort", "swimming_pool", "airplane", "road", "highway", "scenic", "tourist", "bridge", "harbor"
    ]

    private static let sunsetKeywords = [
        "sunset", "sunrise", "dusk", "dawn", "twilight", "sunlight", "golden_hour", "afterglow", "horizon"
    ]

    private static let kidsKeywords = [
        "baby", "infant", "toddler", "child", "kid", "boy", "girl", "kindergarten",
        "playpen", "crib", "youth", "childhood", "daughter", "son"
    ]

    private static let birthdayKeywords = [
        "birthday", "cake", "candle", "balloon", "gift", "confetti", "party_popper",
        "celebration", "anniversary", "festival", "carnival"
    ]

    private static let nightKeywords = [
        "night", "neon", "club", "concert", "stage", "illumination", "skyline",
        "lighting", "darkness", "street_light", "lantern"
    ]

    private static let fashionKeywords = [
        "fashion", "model", "portrait", "clothing", "apparel", "dress", "costume",
        "beauty", "cosmetics", "glamour", "studio", "makeup"
    ]

    // Vision can synchronously wait for its own workers. Keep those waits off
    // Swift's cooperative executor and bound inference concurrency.
    private static let inferenceQueue = DispatchQueue(label: "TransTools.Reel.Vision", qos: .utility)

    // MARK: - Single Clip Analysis

    func analyze(clip: ReelClip) async -> ReelClipVisualFeatures {
        let key = clip.path
        cacheLock.lock()
        if let cached = featureCache[key] {
            cacheLock.unlock()
            var copy = cached
            copy.clipId = clip.id
            return copy
        }
        cacheLock.unlock()

        var features = ReelClipVisualFeatures(clipId: clip.id, path: clip.path)

        guard let image = await extractAnalysisFrame(from: clip) else {
            return features
        }

        let classifyReq = VNClassifyImageRequest()
        let facesReq = VNDetectFaceRectanglesRequest()
        let humanReq = VNDetectHumanRectanglesRequest()
        humanReq.upperBodyOnly = false
        let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            Self.inferenceQueue.async {
                autoreleasepool { try? handler.perform([classifyReq, facesReq, humanReq, saliencyReq]) }
                continuation.resume()
            }
        }

        let faceBoxes = (facesReq.results ?? []).filter { $0.confidence > 0.40 }.map(\.boundingBox)
        let humanBoxes = (humanReq.results ?? []).filter { $0.confidence > 0.40 }.map(\.boundingBox)
        features.facesCount = faceBoxes.count
        features.humanCount = humanBoxes.count

        // Estimate subject bounding box and normalized height
        if let bestFace = faceBoxes.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            features.primarySubjectBox = bestFace
            features.normalizedSubjectHeight = Double(bestFace.height)
        } else if let bestHuman = humanBoxes.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            features.primarySubjectBox = bestHuman
            features.normalizedSubjectHeight = Double(bestHuman.height * 0.22)
        } else if let salient = saliencyReq.results?.first?.salientObjects?.max(by: { $0.confidence < $1.confidence }) {
            features.primarySubjectBox = salient.boundingBox
            features.normalizedSubjectHeight = Double(salient.boundingBox.height)
        }

        let classification = (classifyReq.results ?? [])
        features.detectedLabels = classification.prefix(20).map { $0.identifier.lowercased() }

        // Evaluate semantic category scores based on label confidences
        for item in classification {
            let label = item.identifier.lowercased()
            let conf = Double(item.confidence)
            guard conf > 0.10 else { continue }

            if Self.foodKeywords.contains(where: { label.contains($0) }) {
                features.foodScore = max(features.foodScore, conf)
            }
            if Self.natureKeywords.contains(where: { label.contains($0) }) {
                features.natureScore = max(features.natureScore, conf)
            }
            if Self.travelKeywords.contains(where: { label.contains($0) }) {
                features.travelScore = max(features.travelScore, conf)
            }
            if Self.sunsetKeywords.contains(where: { label.contains($0) }) {
                features.sunsetScore = max(features.sunsetScore, conf)
            }
            if Self.kidsKeywords.contains(where: { label.contains($0) }) {
                features.kidsScore = max(features.kidsScore, conf)
            }
            if Self.birthdayKeywords.contains(where: { label.contains($0) }) {
                features.birthdayScore = max(features.birthdayScore, conf)
            }
            if Self.nightKeywords.contains(where: { label.contains($0) }) {
                features.nightScore = max(features.nightScore, conf)
            }
            if Self.fashionKeywords.contains(where: { label.contains($0) }) {
                features.fashionScore = max(features.fashionScore, conf)
            }
        }

        // Additional heuristic boosts from facial & human detection
        if features.facesCount >= 2 || features.humanCount >= 2 {
            features.hasGroupOrFamily = true
            features.familyPartyScore = max(features.familyPartyScore, 0.70)
        }
        if features.facesCount == 1 && features.humanCount <= 1 {
            features.fashionScore = max(features.fashionScore, 0.50)
        }
        if features.kidsScore > 0.35 || (features.facesCount == 1 && features.normalizedSubjectHeight ?? 0 < 0.20) {
            features.hasChildOrBaby = true
        }

        cacheLock.lock()
        featureCache[key] = features
        cacheLock.unlock()

        return features
    }

    private func extractAnalysisFrame(from clip: ReelClip) async -> CGImage? {
        switch clip.kind {
        case .photo:
            guard let ci = ReelComposition.loadPhoto(clip.url, longest: 512) else { return nil }
            return CIContext().createCGImage(ci, from: ci.extent)
        case .video:
            let asset = AVURLAsset(url: clip.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 512, height: 512)
            generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 5)
            generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 5)
            let sampleTime = CMTime(seconds: min(clip.inPoint + 0.5, clip.outPoint), preferredTimescale: 600)
            return try? await generator.image(at: sampleTime).image
        }
    }

    // MARK: - Full Project Visual Profile & Smart Template Ranking

    func analyzeProject(clips: [ReelClip], title: String = "") async -> ReelVisualProjectProfile {
        guard !clips.isEmpty else {
            return ReelVisualProjectProfile(
                summaryDescription: "Chưa có ảnh/video",
                detectedThemes: [],
                rankedTemplates: ReelPhotoTemplate.allCases.map { ($0, $0.description, 0.5) },
                suggestedMusicVibe: "Vlog",
                clipFeatures: []
            )
        }

        // Run per-clip vision analysis in parallel
        var featuresList: [ReelClipVisualFeatures] = []
        await withTaskGroup(of: ReelClipVisualFeatures.self) { group in
            for clip in clips {
                group.addTask { await self.analyze(clip: clip) }
            }
            for await feat in group {
                featuresList.append(feat)
            }
        }

        let photoCount = clips.filter { $0.kind == .photo }.count
        let videoCount = clips.filter { $0.kind == .video }.count

        return buildProfile(featuresList: featuresList, clipCount: clips.count, photoCount: photoCount, videoCount: videoCount, title: title)
    }

    func buildProfile(featuresList: [ReelClipVisualFeatures], clipCount: Int = 0, photoCount: Int = 0, videoCount: Int = 0, title: String = "") -> ReelVisualProjectProfile {
        let effectiveCount = max(1, max(clipCount, featuresList.count))
        let effectivePhotos = max(photoCount, featuresList.count - videoCount)
        let count = max(1, Double(featuresList.count))
        let avgKids = featuresList.map(\.kidsScore).reduce(0, +) / count
        let avgFamily = featuresList.map(\.familyPartyScore).reduce(0, +) / count
        let avgBirthday = featuresList.map(\.birthdayScore).reduce(0, +) / count
        let avgFood = featuresList.map(\.foodScore).reduce(0, +) / count
        let avgNature = featuresList.map(\.natureScore).reduce(0, +) / count
        let avgTravel = featuresList.map(\.travelScore).reduce(0, +) / count
        let avgSunset = featuresList.map(\.sunsetScore).reduce(0, +) / count
        let avgNight = featuresList.map(\.nightScore).reduce(0, +) / count
        let avgFashion = featuresList.map(\.fashionScore).reduce(0, +) / count

        let maxKids = featuresList.map(\.kidsScore).max() ?? 0
        let maxFamily = featuresList.map(\.familyPartyScore).max() ?? 0
        let maxBirthday = featuresList.map(\.birthdayScore).max() ?? 0
        let maxFood = featuresList.map(\.foodScore).max() ?? 0
        let maxNature = featuresList.map(\.natureScore).max() ?? 0
        let maxTravel = featuresList.map(\.travelScore).max() ?? 0
        let maxSunset = featuresList.map(\.sunsetScore).max() ?? 0
        let maxNight = featuresList.map(\.nightScore).max() ?? 0

        // Check for cross-photo subject alignment (Candidate for Match-Cut)
        let subjectHeights = featuresList.compactMap(\.normalizedSubjectHeight)
        let hasConsistentSubject: Bool
        if subjectHeights.count >= 2 {
            let avgH = subjectHeights.reduce(0, +) / Double(subjectHeights.count)
            let maxDeviation = subjectHeights.map { abs($0 - avgH) }.max() ?? 1.0
            hasConsistentSubject = maxDeviation < 0.12 && avgH >= 0.10
        } else {
            hasConsistentSubject = false
        }

        // Build human-friendly Apple Intelligence summary tags
        var summaryParts: [String] = []
        if maxKids > 0.35 || avgKids > 0.20 { summaryParts.append("Bé yêu & trẻ em") }
        if maxFamily > 0.40 || avgFamily > 0.25 { summaryParts.append("Sum họp gia đình") }
        if maxBirthday > 0.30 { summaryParts.append("Sinh nhật & kỷ niệm") }
        if maxNature > 0.30 || avgNature > 0.18 { summaryParts.append("Sân vườn & thiên nhiên") }
        if maxFood > 0.30 || avgFood > 0.18 { summaryParts.append("Món ăn & quán cafe") }
        if maxSunset > 0.25 { summaryParts.append("Hoàng hôn & cảnh ấm") }
        if maxTravel > 0.30 || avgTravel > 0.18 { summaryParts.append("Du lịch & cảnh đẹp") }
        if maxNight > 0.35 { summaryParts.append("Cảnh đêm & ánh sáng") }
        if hasConsistentSubject { summaryParts.append("1 góc chủ thể nhất quán") }

        let summaryText: String
        if summaryParts.isEmpty {
            summaryText = effectivePhotos > 0 && videoCount > 0
                ? "\(effectivePhotos) ảnh & \(videoCount) video đa dạng"
                : (effectivePhotos > 0 ? "\(effectivePhotos) khoảnh khắc ảnh" : "\(videoCount) đoạn video")
        } else {
            summaryText = summaryParts.prefix(3).joined(separator: ", ")
        }

        // Score each of the 20 templates based on vision intelligence
        var scored: [(template: ReelPhotoTemplate, reason: String, score: Double)] = []

        func addScore(_ template: ReelPhotoTemplate, score: Double, reason: String) {
            scored.append((template, reason, min(1.0, max(0.0, score))))
        }

        // 1. Kids & Childhood
        let kidsFinal = maxKids * 0.7 + avgKids * 0.3
        addScore(.kidsMoment, score: kidsFinal + 0.20, reason: "Apple Intelligence phát hiện có bé nhỏ & khoảnh khắc tuổi thơ")

        // 2. Family & Outdoor Party
        let familyFinal = max(maxFamily * 0.6 + avgFamily * 0.4, (maxNature > 0.3 && maxFamily > 0.2) ? 0.75 : 0.0)
        addScore(.familyParty, score: familyFinal + 0.22, reason: "Phù hợp tiệc sum họp ngoài trời & nhiều khuôn mặt")

        // 3. Birthday Celebration
        let bdayFinal = maxBirthday * 0.8 + avgBirthday * 0.2
        addScore(.birthdayCelebration, score: bdayFinal + 0.15, reason: "Nhận diện bánh kem, nến & không khí kỷ niệm")

        // 4. Photo Dump
        let dumpBonus = effectiveCount >= 5 ? 0.45 : (effectiveCount >= 3 ? 0.25 : 0.10)
        addScore(.photoDump, score: dumpBonus + (maxFamily + maxNature) * 0.2, reason: "Tối ưu lưu giữ trọn vẹn chuỗi \(effectiveCount) khoảnh khắc")

        // 5. Nature & Garden
        let natureFinal = maxNature * 0.7 + avgNature * 0.3
        addScore(.natureChill, score: natureFinal + 0.22, reason: "Phát hiện cây cối, sân vườn & không gian thiên nhiên chữa lành")

        // 6. Food & Cafe Chill
        let foodFinal = maxFood * 0.75 + avgFood * 0.25
        addScore(.foodCafe, score: foodFinal + 0.25, reason: "Nhận diện món ăn, đồ uống & góc quán cafe thư giãn")

        // 7. Travel & Journey
        let travelFinal = maxTravel * 0.7 + avgTravel * 0.3
        addScore(.travel, score: travelFinal + 0.20, reason: "Nhận diện phong cảnh, bãi biển & hành trình du lịch")

        // 8. Golden Hour Sunset
        let sunsetFinal = maxSunset * 0.8 + avgSunset * 0.2
        addScore(.goldenHour, score: sunsetFinal + 0.20, reason: "Nhận diện ánh nắng hoàng hôn ấm áp & bầu trời chiều")

        // 9. Cyber Neon & Night
        let nightFinal = maxNight * 0.8 + avgNight * 0.2
        addScore(.cyberNeon, score: nightFinal + 0.15, reason: "Nhận diện ánh đèn đêm thành phố & màu sắc rực rỡ")

        // 10. Match-Cut (1 Góc - Nhiều Cảnh)
        let matchCutScore = hasConsistentSubject ? 0.92 : (featuresList.filter { $0.facesCount == 1 }.count >= 2 ? 0.65 : 0.25)
        addScore(.matchCut, score: matchCutScore, reason: "Phát hiện chủ thể nhất quán, khoá góc cắt chuyển liên hoàn")

        // 11. Split-Grid Collage
        let gridScore = effectiveCount >= 4 ? 0.72 : (effectiveCount >= 2 ? 0.50 : 0.20)
        addScore(.splitGrid, score: gridScore, reason: "Ghép đa khung hình ảnh động sáng tạo và đồng điệu")

        // 12. Before / After
        let beforeAfterScore = (effectiveCount >= 2 && effectiveCount <= 4) ? 0.68 : 0.22
        addScore(.beforeAfter, score: beforeAfterScore, reason: "Phù hợp biến hình so sánh trước - sau ấn tượng")

        // 13. Magazine Editorial
        let magScore = max(avgFashion * 0.8, (featuresList.filter { $0.facesCount == 1 }.count >= 1 ? 0.58 : 0.25))
        addScore(.magazineEditorial, score: magScore, reason: "Bố cục tạp chí thời trang sang trọng cho ảnh chân dung")

        // 14. Cinematic
        let cineScore = max(sunsetFinal, travelFinal) * 0.6 + (videoCount > 0 ? 0.35 : 0.25)
        addScore(.cinematic, score: cineScore, reason: "Góc lia điện ảnh có chiều sâu và cảm xúc lắng đọng")

        // 15. Beat Sync & Trending
        let trendScore = (videoCount > 0 ? 0.60 : 0.40) + (effectiveCount >= 4 ? 0.20 : 0.10)
        addScore(.beatSync, score: trendScore, reason: "Cắt dựng giật theo nhịp beat sôi động, chuẩn trend")
        addScore(.velocityBounce, score: trendScore - 0.05, reason: "Nhún nhịp tăng giảm tốc độ theo bass nhạc")
        addScore(.glitchFlash, score: (maxNight > 0.3 ? 0.70 : 0.45), reason: "Hiệu ứng chớp giật kỹ thuật số hút mắt")
        addScore(.zoomPunch, score: trendScore - 0.04, reason: "Phóng tâm vút dồn dập theo cao trào")
        addScore(.storyVlog, score: (avgFood > 0.2 || avgTravel > 0.2 ? 0.72 : 0.52), reason: "Nhịp kể chuyện tự nhiên, nhẹ nhàng phong cách Vlog")
        addScore(.retroVintage, score: (avgSunset > 0.2 || effectiveCount >= 3 ? 0.65 : 0.45), reason: "Màu film hoài cổ và hạt phim ấm cúng")

        // Sort descending by AI score
        scored.sort { $0.score > $1.score }

        // Determine suggested music vibe
        let musicVibe: String
        if maxNature > 0.3 || maxSunset > 0.3 {
            musicVibe = "Thư giãn"
        } else if maxKids > 0.3 || maxFamily > 0.35 {
            musicVibe = "Vlog"
        } else if maxNight > 0.3 || videoCount >= 2 {
            musicVibe = "Sôi động"
        } else if maxFood > 0.3 {
            musicVibe = "Vlog"
        } else {
            musicVibe = "Thư giãn"
        }

        return ReelVisualProjectProfile(
            summaryDescription: summaryText,
            detectedThemes: summaryParts,
            rankedTemplates: scored,
            suggestedMusicVibe: musicVibe,
            clipFeatures: featuresList
        )
    }

    /// Clear cache when needed.
    func clearCache() {
        cacheLock.lock()
        featureCache.removeAll()
        cacheLock.unlock()
    }
}
