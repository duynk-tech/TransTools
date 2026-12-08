import AppKit
import AVFoundation

/// Export settings for a reel. Reels, TikTok and Shorts all take 1080×1920; the platform
/// only changes the file name and the safe area shown in the editor.
struct ReelExportOptions: Equatable {
    enum Platform: String, CaseIterable, Identifiable {
        case tiktok, facebook, reels, shorts
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tiktok: "TikTok"
            case .facebook: "Facebook Reels"
            case .reels: "Instagram Reels"
            case .shorts: "YouTube Shorts"
            }
        }
        var icon: String {
            switch self {
            case .tiktok: "music.note"
            case .facebook: "f.circle.fill"
            case .reels: "camera.circle.fill"
            case .shorts: "play.rectangle.fill"
            }
        }
        /// Brand colour (sRGB) used for publish cards.
        var brandRGB: (Double, Double, Double) {
            switch self {
            case .tiktok: (0.996, 0.173, 0.333)
            case .facebook: (0.094, 0.467, 0.949)
            case .reels: (0.835, 0.161, 0.463)
            case .shorts: (1.0, 0.0, 0.0)
            }
        }
        /// Longest video each platform accepts as a short-form reel.
        var maxDuration: Double {
            switch self {
            case .tiktok: 600
            case .facebook: 90
            case .reels: 90
            case .shorts: 60
            }
        }
        /// Length that tends to perform best.
        var idealRange: ClosedRange<Double> {
            switch self {
            case .tiktok: 15...60
            case .facebook, .reels: 15...90
            case .shorts: 15...60
            }
        }
        /// Official upload page.
        var uploadURL: URL {
            switch self {
            case .tiktok: URL(string: "https://www.tiktok.com/tiktokstudio/upload")!
            case .facebook: URL(string: "https://www.facebook.com/reels/create")!
            case .reels: URL(string: "https://www.instagram.com/")!
            case .shorts: URL(string: "https://studio.youtube.com/")!
            }
        }
    }

    var platform: Platform = .tiktok
    var frameRate = 30
    var hevc = false
    /// Off: the reel keeps only the clips' own sound, ready for a trending sound in TikTok.
    var includeMusic = true
    /// Seconds into the reel used for the cover image saved next to the video.
    var coverTime = 0.0
    /// Optional headline burned onto the exported `.cover.jpg` thumbnail.
    var coverTitle = ""

    var codec: AVVideoCodecType { hevc ? .hevc : .h264 }

    /// Bits per second for 1080×1920; HEVC needs about 60% for the same quality.
    var bitRate: Int {
        let h264 = frameRate >= 60 ? 20_000_000 : 14_000_000
        return hevc ? h264 * 6 / 10 : h264
    }
}

enum ReelExporter {
    /// Writes the reel as MP4 and a JPEG cover beside it; returns the video's URL.
    static func export(_ project: ReelProject, options: ReelExportOptions, to destination: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let composition = try await ReelComposition.make(project: project, includeMusic: options.includeMusic)
        composition.video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(options.frameRate))
        _ = try await ReelExportTransaction.write(to: destination) { temporary in
            try await DemoExporter.export(asset: composition.asset, video: composition.video, audioMix: composition.audioMix, to: temporary,
                                          codec: options.codec, bitRate: options.bitRate, frameRate: options.frameRate, progress: progress)
        }
        let effectiveTitle = options.coverTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? project.coverTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            : options.coverTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cover = try? await coverImage(destination, at: options.coverTime, coverTitle: effectiveTitle) {
            try? cover.write(to: coverURL(for: destination), options: .atomic)
        }
        return destination
    }

    static func coverURL(for video: URL) -> URL {
        video.deletingPathExtension().appendingPathExtension("cover.jpg")
    }

    static func coverImage(_ video: URL, at seconds: Double, coverTitle: String = "") async throws -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        var cgImage = try await generator.image(at: CMTime(seconds: max(0, seconds), preferredTimescale: 600)).image
        let trimmed = coverTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
            let bannerText = ReelText(text: trimmed, style: "hook", x: 0.5, y: 0.5, scale: 1.15, fontDesign: .condensed)
            if let badgeCG = ReelTextRenderer.cgImage(bannerText, width: w),
               let ctx = CGContext(
                   data: nil,
                   width: Int(w),
                   height: Int(h),
                   bitsPerComponent: 8,
                   bytesPerRow: 0,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
                let bw = CGFloat(badgeCG.width), bh = CGFloat(badgeCG.height)
                let bx = (w - bw) / 2
                let by = (h - bh) * 0.42
                ctx.draw(badgeCG, in: CGRect(x: bx, y: by, width: bw, height: bh))
                if let composed = ctx.makeImage() {
                    cgImage = composed
                }
            }
        }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [.compressionFactor: 0.92])
    }

    /// "Tên reel - TikTok.mp4", made safe for a file name.
    static func fileName(for project: ReelProject, options: ReelExportOptions) -> String {
        let title = project.title.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        return "\(title.isEmpty ? "Reel" : title) - \(options.platform.title).mp4"
    }
}

// MARK: - Social publishing

/// The video most recently exported from a reel.
struct ReelLastExport: Equatable {
    var video: URL
    var platform: ReelExportOptions.Platform
    var cover: URL { ReelExporter.coverURL(for: video) }
}

/// One line of the social readiness checklist.
struct ReelReadinessItem: Identifiable, Equatable {
    enum Status: Equatable { case ok, warning, problem }
    enum Fix: Equatable { case none, aspect916, safeArea }
    var id: String
    var title: String
    var detail: String
    var status: Status
    var fix: Fix = .none
}

/// Captions, hashtags and readiness checks for TikTok, Facebook, Instagram and YouTube.
enum ReelSocialAssistant {
    enum Topic: String, CaseIterable {
        case family, kids, birthday, travel, food, nature, cinema, trend, general
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .lowercased()
    }

    /// Guesses the theme from the reel title and AI summary.
    static func topic(for project: ReelProject) -> Topic {
        let text = normalize("\(project.title) \(project.aiSummary ?? "") \(project.coverTitle)")
        let rules: [(Topic, [String])] = [
            (.birthday, ["sinh nhat", "birthday", "ky niem", "anniversary"]),
            (.kids, ["be ", "be yeu", "con ", "kid", "baby", "tre em", "em be"]),
            (.family, ["gia dinh", "family", "tiec", "party", "ngoai troi", "ong ba", "bo me"]),
            (.travel, ["du lich", "travel", "phuot", "bien", "nui", "trip", "kham pha"]),
            (.food, ["am thuc", "mon an", "food", "cafe", "ca phe", "quan", "an uong"]),
            (.nature, ["thien nhien", "vuon", "cay", "hoa", "nature", "chill"]),
            (.cinema, ["dien anh", "cinema", "film", "cinematic", "hoang hon"]),
            (.trend, ["trend", "xu huong", "beat", "tiktok", "neon", "glitch"])
        ]
        for (topic, keys) in rules where keys.contains(where: { text.contains($0) }) { return topic }
        return .general
    }

    private static func topicTags(_ topic: Topic) -> [String] {
        switch topic {
        case .family: ["#giadinh", "#kyniem", "#khoanhkhacdep", "#family"]
        case .kids: ["#beyeu", "#concung", "#tuoitho", "#kidsmoment"]
        case .birthday: ["#sinhnhat", "#happybirthday", "#kyniem", "#party"]
        case .travel: ["#dulich", "#travel", "#vietnam", "#khampha"]
        case .food: ["#amthuc", "#ancungtiktok", "#foodie", "#cafe"]
        case .nature: ["#thiennhien", "#chualanh", "#chill", "#nature"]
        case .cinema: ["#cinematic", "#dienanh", "#film", "#aesthetic"]
        case .trend: ["#trend", "#beatsync", "#edit", "#viral"]
        case .general: ["#khoanhkhac", "#vlog", "#daily", "#memories"]
        }
    }

    static func platformTags(_ platform: ReelExportOptions.Platform) -> [String] {
        switch platform {
        case .tiktok: ["#xuhuong", "#fyp", "#tiktokvietnam", "#capcut"]
        case .facebook: ["#ReelsVN", "#FacebookReels", "#XuHuong"]
        case .reels: ["#instareels", "#reelsvietnam", "#reelsinstagram"]
        case .shorts: ["#Shorts", "#YouTubeShorts", "#VlogVietNam"]
        }
    }

    /// Topic hashtags followed by the platform's discovery tags (no duplicates).
    static func hashtags(for project: ReelProject, platform: ReelExportOptions.Platform) -> String {
        var seen = Set<String>()
        return (topicTags(topic(for: project)) + platformTags(platform))
            .filter { seen.insert($0.lowercased()).inserted }
            .joined(separator: " ")
    }

    static func caption(for project: ReelProject, platform: ReelExportOptions.Platform) -> String {
        let title = project.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let hook: String
        let body: String
        switch topic(for: project) {
        case .family: hook = "Những khoảnh khắc bình dị mà quý giá nhất 💛"; body = "Cả nhà quây quần, tiếng cười rộn ràng — lưu lại để mai này xem lại."
        case .kids: hook = "Thiên thần nhỏ của nhà mình 🥰"; body = "Mỗi ngày con lớn thêm một chút, mỗi khoảnh khắc đều đáng nhớ."
        case .birthday: hook = "Một tuổi mới thật rực rỡ 🎉"; body = "Cảm ơn mọi người đã cùng chung vui trong ngày đặc biệt này."
        case .travel: hook = "Đi để thấy thế giới rộng lớn ✈️"; body = "Hành trình đáng nhớ — bạn đã từng đến đây chưa?"
        case .food: hook = "Ngon tới mức phải quay lại ngay 🍜"; body = "Lưu lại để lần sau ghé nhé!"
        case .nature: hook = "Chậm lại một chút giữa thiên nhiên 🌿"; body = "Không khí trong lành, lòng nhẹ tênh."
        case .cinema: hook = "Mỗi khung hình là một thước phim 🎬"; body = "Màu phim, ánh sáng và cảm xúc."
        case .trend: hook = "Bắt nhịp ngay — xem đến cuối nhé 🔥"; body = "Edit theo nhịp nhạc, bạn thích đoạn nào nhất?"
        case .general: hook = "Khoảnh khắc đáng nhớ ✨"; body = "Ghi lại những điều nhỏ bé làm nên một ngày đẹp."
        }
        var lines = [hook]
        if !title.isEmpty, title != "Reel mới", !title.hasPrefix("Reel ") { lines.append(title) }
        lines.append(body)
        switch platform {
        case .tiktok, .reels: lines.append("👉 Follow để xem thêm nhiều khoảnh khắc nữa!")
        case .facebook: lines.append("👍 Thích và chia sẻ nếu bạn thấy vui nhé!")
        case .shorts: lines.append("🔔 Đăng ký kênh để xem thêm!")
        }
        return lines.joined(separator: "\n")
    }

    /// Text placed on the clipboard for a platform: caption + hashtags (YouTube: title line with #Shorts first).
    static func postText(caption: String, hashtags: String, project: ReelProject, platform: ReelExportOptions.Platform) -> String {
        let cap = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        var tags = hashtags.trimmingCharacters(in: .whitespacesAndNewlines)
        if platform == .shorts, !tags.lowercased().contains("#shorts") { tags = "#Shorts " + tags }
        if platform == .shorts {
            let rawTitle = project.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (rawTitle.isEmpty ? (cap.components(separatedBy: "\n").first ?? "Reel") : rawTitle)
            return "\(String(title.prefix(90))) #Shorts\n\n\(cap)\n\n\(tags)"
        }
        return [cap, tags].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Whether a text's centre falls under the TikTok / Reels interface (status bar, right buttons, bottom caption).
    static func isInUnsafeZone(_ text: ReelText) -> Bool {
        text.y > 0.80 || text.y < 0.08 || (text.x > 0.83 && text.y > 0.32)
    }

    /// Moves every text that sits under the platform UI back into the safe area.
    static func fixSafeArea(_ project: inout ReelProject) -> Int {
        var moved = 0
        for i in project.texts.indices where !project.texts[i].locked && isInUnsafeZone(project.texts[i]) {
            project.texts[i].y = min(0.76, max(0.12, project.texts[i].y))
            if project.texts[i].x > 0.80 { project.texts[i].x = 0.72 }
            moved += 1
        }
        return moved
    }

    static func readiness(for project: ReelProject, platform: ReelExportOptions.Platform, caption: String) -> [ReelReadinessItem] {
        var items: [ReelReadinessItem] = []
        let size = project.renderSize
        items.append(project.aspect == "9:16"
            ? ReelReadinessItem(id: "aspect", title: "Khổ dọc 9:16", detail: "\(Int(size.width))×\(Int(size.height)) chuẩn \(platform.title)", status: .ok)
            : ReelReadinessItem(id: "aspect", title: "Khổ hình \(project.aspect)", detail: "\(platform.title) hiển thị tốt nhất ở 9:16", status: .warning, fix: .aspect916))

        let d = project.duration
        let durationText = String(format: "%.0f s", d)
        if d <= 0.1 {
            items.append(ReelReadinessItem(id: "duration", title: "Chưa có nội dung", detail: "Thêm ảnh hoặc video vào Reel", status: .problem))
        } else if d > platform.maxDuration {
            items.append(ReelReadinessItem(id: "duration", title: "Thời lượng \(durationText)", detail: "Vượt giới hạn \(Int(platform.maxDuration)) s của \(platform.title)", status: .problem))
        } else if platform.idealRange.contains(d) {
            items.append(ReelReadinessItem(id: "duration", title: "Thời lượng \(durationText)", detail: "Nằm trong khoảng lý tưởng \(Int(platform.idealRange.lowerBound))–\(Int(platform.idealRange.upperBound)) s", status: .ok))
        } else {
            items.append(ReelReadinessItem(id: "duration", title: "Thời lượng \(durationText)", detail: "Hợp lệ; lý tưởng \(Int(platform.idealRange.lowerBound))–\(Int(platform.idealRange.upperBound)) s", status: .warning))
        }

        let unsafe = project.texts.filter(isInUnsafeZone).count
        items.append(unsafe == 0
            ? ReelReadinessItem(id: "safe", title: "Vùng an toàn chữ", detail: "Không có chữ bị nút hoặc mô tả che", status: .ok)
            : ReelReadinessItem(id: "safe", title: "\(unsafe) lớp chữ dễ bị che", detail: "Nằm dưới nút Tim/Bình luận hoặc dòng mô tả", status: .warning, fix: .safeArea))

        items.append(project.music != nil || project.voiceovers.contains { $0.role == .music }
            ? ReelReadinessItem(id: "music", title: "Có nhạc nền", detail: "Có thể tắt nhạc khi xuất để dùng âm thanh thịnh hành", status: .ok)
            : ReelReadinessItem(id: "music", title: "Chưa có nhạc nền", detail: "Nên thêm nhạc hoặc chọn âm thanh trên ứng dụng", status: .warning))

        items.append(caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ReelReadinessItem(id: "caption", title: "Chưa có caption", detail: "Bấm “Tạo tự động” để gợi ý caption & hashtag", status: .warning)
            : ReelReadinessItem(id: "caption", title: "Caption sẵn sàng", detail: "\(caption.count) ký tự", status: .ok))
        return items
    }
}
