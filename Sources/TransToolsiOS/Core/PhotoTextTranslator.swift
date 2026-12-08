import CoreGraphics
import Foundation
import ImageIO
import Translation
import Vision

/// One piece of text found in a photo (a line, or a few wrapped lines of one sentence).
struct PhotoTextBlock: Identifiable, Hashable, Sendable {
    var id = UUID()
    var text: String
    /// Normalized rectangle in the upright image, origin at the top left.
    var box: CGRect
    /// How many recognised lines were merged into this block.
    var lineCount = 1
    /// The language it is translated from; nil keeps it as it is (prices, Vietnamese, symbols).
    var language: ConversationLanguage?
    var translation: String?

    /// What to show over the photo.
    var display: String { translation ?? text }
    var isTranslated: Bool { translation != nil && translation != text }
}

/// Reads text in photos and translates it into Vietnamese, all on the device:
/// Vision for the text, a per-line language guess, `OfflineTranslator` in batches.
enum PhotoTextReader {
    /// Loads the recognition models (the first read of a language can take many seconds),
    /// using a small image with a word in each language.
    static func prewarm() async {
        let width = 240, height = 80
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return }
        for hint in [ConversationLanguage.japanese, .chinese, .english] {
            _ = try? await read(image, hint: hint)
        }
    }

    /// Accurate text recognition (≈0.3–1 s on an iPhone photo). `hint` goes first in the
    /// recogniser's language list, which matters for Japanese vs Chinese.
    static func read(_ image: CGImage, orientation: CGImagePropertyOrientation = .up,
                     hint: ConversationLanguage? = nil) async throws -> [PhotoTextBlock] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        var languages: [ConversationLanguage] = [.japanese, .chinese, .english]
        if let hint, let index = languages.firstIndex(of: hint) { languages.insert(languages.remove(at: index), at: 0) }
        request.recognitionLanguages = languages.map { Locale.Language(identifier: $0.visionCode) }
        let observations = try await request.perform(on: image, orientation: orientation)
        let lines: [PhotoTextBlock] = observations.compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let r = observation.boundingBox.cgRect   // normalized, origin bottom-left
            return PhotoTextBlock(text: text, box: CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height))
        }
        return assignLanguages(mergeWrappedLines(lines))
    }

    /// Translates every block that has a language, one batch per language. Pairs whose
    /// pack is missing are returned so the screen can offer the download.
    static func translate(_ blocks: [PhotoTextBlock], with translator: OfflineTranslator) async -> (blocks: [PhotoTextBlock], missing: [LanguagePair]) {
        var result = blocks
        var missing: [LanguagePair] = []
        // Lone sign words have no context ("出口" alone comes out as "export"): use the glossary.
        for index in result.indices {
            if let language = result[index].language, let known = TravelSignGlossary.lookup(result[index].text, language: language) {
                result[index].translation = known
            }
        }
        for language in [ConversationLanguage.english, .japanese, .chinese] {
            let indices = result.indices.filter { result[$0].language == language && result[$0].translation == nil }
            guard !indices.isEmpty else { continue }
            let pair = LanguagePair(source: language, target: .vietnamese)
            do {
                let translated = try await translator.translate(batch: indices.map { result[$0].text }, pair: pair)
                for (index, text) in zip(indices, translated) where !text.isEmpty { result[index].translation = text }
            } catch {
                missing.append(pair)
            }
        }
        return (result, missing)
    }

    // MARK: - Language of each line

    /// Kana means Japanese; Han characters alone are Japanese when the photo has kana
    /// elsewhere (a menu's kanji-only dish names), Chinese otherwise; Latin text is English
    /// unless it is spelled like Vietnamese. Lines without letters (prices) stay as they are.
    static func assignLanguages(_ blocks: [PhotoTextBlock]) -> [PhotoTextBlock] {
        let pageHasKana = blocks.contains { Script.of($0.text).kana > 0 }
        return blocks.map { block in
            var block = block
            block.language = language(of: block.text, pageHasKana: pageHasKana)
            return block
        }
    }

    static func language(of text: String, pageHasKana: Bool) -> ConversationLanguage? {
        let script = Script.of(text)
        if script.kana > 0 { return .japanese }
        if script.han > 0 { return pageHasKana ? .japanese : .chinese }
        guard script.latin >= 2 else { return nil }
        if script.vietnameseMarks > 0, VietnameseText.spellingEvidence(text) > 0.5 { return nil }
        return .english
    }

    // MARK: - Wrapped lines

    /// Joins an English sentence that wraps onto the next line (the next line starts in
    /// lower case right under it), so it is translated as one sentence. Menus keep one
    /// block per line.
    static func mergeWrappedLines(_ lines: [PhotoTextBlock]) -> [PhotoTextBlock] {
        let sorted = lines.sorted { $0.box.minY < $1.box.minY }
        var blocks: [PhotoTextBlock] = []
        var used = Set<Int>()
        for i in sorted.indices where !used.contains(i) {
            var block = sorted[i]
            var lastLine = sorted[i].box
            used.insert(i)
            while let next = sorted.indices.first(where: { j in
                !used.contains(j) && continues(block.text, from: lastLine, next: sorted[j])
            }) {
                used.insert(next)
                block.text += " " + sorted[next].text
                block.box = block.box.union(sorted[next].box)
                block.lineCount += 1
                lastLine = sorted[next].box
            }
            blocks.append(block)
        }
        return blocks
    }

    private static func continues(_ text: String, from line: CGRect, next: PhotoTextBlock) -> Bool {
        guard let first = next.text.first, first.isLowercase, first.isLetter,
              let last = text.last, !".!?:;".contains(last) else { return false }
        let height = line.height
        let gap = next.box.minY - line.maxY
        guard gap > -height * 0.3, gap < height * 0.8 else { return false }
        guard next.box.height > height * 0.7, next.box.height < height * 1.4 else { return false }
        let overlap = min(line.maxX, next.box.maxX) - max(line.minX, next.box.minX)
        return overlap > min(line.width, next.box.width) * 0.5
    }

    /// Letter counts by script.
    struct Script {
        var kana = 0, han = 0, latin = 0, vietnameseMarks = 0

        static func of(_ text: String) -> Script {
            var script = Script()
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: script.kana += 1
                case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF: script.han += 1
                case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF:
                    script.latin += 1
                    if (0x1EA0...0x1EF9).contains(scalar.value) || "ăâđêôơưĂÂĐÊÔƠƯ".unicodeScalars.contains(scalar) {
                        script.vietnameseMarks += 1
                    }
                default: break
                }
            }
            return script
        }
    }
}

extension ConversationLanguage {
    /// Language code for Vision's text recogniser.
    var visionCode: String {
        switch self {
        case .english: "en-US"
        case .japanese: "ja-JP"
        case .chinese: "zh-Hans"
        case .vietnamese: "vi-VN"
        }
    }
}

extension OfflineTranslator {
    /// Translates many short texts with one request (much faster than one by one).
    func translate(batch texts: [String], pair: LanguagePair) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        guard pair.source != pair.target else { return texts }
        let session = try await session(for: pair)
        let requests = texts.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        let responses = try await session.translations(from: requests)
        var result = Array(repeating: "", count: texts.count)
        for response in responses {
            if let id = response.clientIdentifier, let index = Int(id), result.indices.contains(index) {
                result[index] = response.targetText
            }
        }
        return result
    }
}

/// Fixed Vietnamese for common one-word travel signs, which the translator gets wrong
/// without context. Matched on the whole line (spaces ignored).
enum TravelSignGlossary {
    static func lookup(_ text: String, language: ConversationLanguage) -> String? {
        let key = text.filter { !$0.isWhitespace }
        switch language {
        case .japanese: return japanese[key]
        case .chinese: return chinese[key]
        default: return nil
        }
    }

    private static let japanese: [String: String] = [
        "出口": "Lối ra", "入口": "Lối vào", "非常口": "Lối thoát hiểm", "改札": "Cửa soát vé", "改札口": "Cửa soát vé",
        "お手洗い": "Nhà vệ sinh", "手洗い": "Nhà vệ sinh", "トイレ": "Nhà vệ sinh", "化粧室": "Nhà vệ sinh",
        "男": "Nam", "女": "Nữ", "男性": "Nam", "女性": "Nữ", "禁煙": "Cấm hút thuốc", "喫煙所": "Khu hút thuốc",
        "営業中": "Đang mở cửa", "準備中": "Chưa mở cửa", "本日休業": "Hôm nay nghỉ", "定休日": "Ngày nghỉ cố định",
        "押": "Đẩy", "押す": "Đẩy", "引": "Kéo", "引く": "Kéo", "駅": "Ga", "乗り場": "Chỗ lên xe",
        "のりば": "Chỗ lên xe", "切符売り場": "Quầy bán vé", "きっぷうりば": "Quầy bán vé", "両替": "Đổi tiền",
        "税込": "Đã gồm thuế", "税抜": "Chưa gồm thuế", "会計": "Thanh toán", "お会計": "Thanh toán",
        "精算機": "Máy bù tiền vé", "立入禁止": "Cấm vào", "危険": "Nguy hiểm", "案内所": "Quầy thông tin",
        "観光案内所": "Quầy thông tin du lịch", "薬局": "Hiệu thuốc", "病院": "Bệnh viện", "交番": "Đồn cảnh sát",
        "コインロッカー": "Tủ khoá gửi đồ", "エレベーター": "Thang máy", "エスカレーター": "Thang cuốn", "階段": "Cầu thang",
        "売り切れ": "Hết hàng", "無料": "Miễn phí", "空車": "Taxi trống", "満車": "Hết chỗ đỗ", "駐車場": "Bãi đỗ xe",
    ]

    private static let chinese: [String: String] = [
        "出口": "Lối ra", "入口": "Lối vào", "安全出口": "Lối thoát hiểm", "紧急出口": "Lối thoát hiểm", "緊急出口": "Lối thoát hiểm",
        "洗手间": "Nhà vệ sinh", "洗手間": "Nhà vệ sinh", "厕所": "Nhà vệ sinh", "廁所": "Nhà vệ sinh", "卫生间": "Nhà vệ sinh",
        "衛生間": "Nhà vệ sinh", "男": "Nam", "女": "Nữ", "推": "Đẩy", "拉": "Kéo", "禁止吸烟": "Cấm hút thuốc",
        "禁止吸煙": "Cấm hút thuốc", "请勿吸烟": "Vui lòng không hút thuốc", "營業中": "Đang mở cửa", "营业中": "Đang mở cửa",
        "售票处": "Quầy bán vé", "售票處": "Quầy bán vé", "地铁": "Tàu điện ngầm", "地鐵": "Tàu điện ngầm",
        "换乘": "Chuyển tuyến", "轉乘": "Chuyển tuyến", "收银台": "Quầy thu ngân", "收銀台": "Quầy thu ngân",
        "小心地滑": "Cẩn thận sàn trơn", "免费": "Miễn phí", "免費": "Miễn phí", "服务台": "Quầy dịch vụ",
        "服務台": "Quầy dịch vụ", "药店": "Hiệu thuốc", "藥局": "Hiệu thuốc", "医院": "Bệnh viện", "醫院": "Bệnh viện",
        "派出所": "Đồn cảnh sát", "停车场": "Bãi đỗ xe", "停車場": "Bãi đỗ xe", "电梯": "Thang máy", "電梯": "Thang máy",
        "楼梯": "Cầu thang", "樓梯": "Cầu thang", "禁止入内": "Cấm vào", "闲人免进": "Không phận sự miễn vào",
    ]
}
