import AppKit
import CoreGraphics
import Foundation

/// Camera-translation check for the iPhone app: draws a menu, a sign and a notice, then
/// runs the app's PhotoTextReader (Vision + offline Translation) on each image.
@main
struct CameraTranslateCheck {
    struct Sample {
        let name: String
        let lines: [(String, CGFloat)]          // text, font size
        let expectLanguage: [String: ConversationLanguage?]
        let expectWords: [String]                // must appear in the Vietnamese output
        var hint: ConversationLanguage? = nil
        var expectMergedLines = 0
    }

    static let samples: [Sample] = [
        Sample(name: "ja-menu",
               lines: [("本日のおすすめ", 64), ("ラーメン 900円", 52), ("餃子 450円", 52), ("生ビール 600円", 52), ("お会計はレジでお願いします", 40)],
               expectLanguage: ["餃子": .japanese, "ラーメン": .japanese], expectWords: ["bia", "thanh toán"], hint: .japanese),
        Sample(name: "zh-sign",
               lines: [("出口", 80), ("禁止吸烟", 64), ("请勿触摸展品", 52), ("营业时间 9:00-18:00", 44)],
               expectLanguage: ["出口": .chinese, "禁止吸烟": .chinese], expectWords: ["hút thuốc", "lối ra"]),
        Sample(name: "en-notice",
               lines: [("Please keep your belongings with you at", 40), ("all times while on the platform.", 40), ("Exit B", 64), ("Tickets $12.50", 52)],
               expectLanguage: ["Exit B": .english], expectWords: ["vé", "đồ"], expectMergedLines: 2),
    ]

    static func main() async {
        let translator = OfflineTranslator()
        var failures = 0
        for sample in samples {
            let image = render(sample.lines)
            let started = Date()
            do {
                let blocks = try await PhotoTextReader.read(image, hint: sample.hint)
                let readTime = Date().timeIntervalSince(started)
                let (translated, missing) = await PhotoTextReader.translate(blocks, with: translator)
                let total = Date().timeIntervalSince(started)
                print("== \(sample.name): \(blocks.count) blocks · read \(String(format: "%.2f", readTime))s · all \(String(format: "%.2f", total))s")
                for block in translated {
                    print("   [\(block.language?.shortCode ?? "--")] \(block.text)  →  \(block.translation ?? "—")\(block.lineCount > 1 ? "  (\(block.lineCount) lines)" : "")")
                }
                var problems: [String] = missing.map { "missing pack \($0.label)" }
                for (text, language) in sample.expectLanguage {
                    guard let block = translated.first(where: { $0.text.contains(text) }) else { problems.append("not read: \(text)"); continue }
                    if block.language != language { problems.append("\(text) read as \(block.language?.shortCode ?? "none")") }
                }
                let output = translated.compactMap(\.translation).joined(separator: " ").lowercased()
                for word in sample.expectWords where !output.contains(word) { problems.append("no “\(word)” in translation") }
                if sample.expectMergedLines > 0, !translated.contains(where: { $0.lineCount == sample.expectMergedLines }) {
                    problems.append("wrapped sentence not merged")
                }
                if problems.isEmpty { print("   PASS") } else { failures += 1; print("   FAIL · " + problems.joined(separator: " · ")) }
            } catch {
                failures += 1
                print("== \(sample.name): FAIL \(error)")
            }
        }
        exit(failures == 0 ? 0 : 1)
    }

    /// Dark text on a light, slightly tilted card, like a photo of a menu.
    static func render(_ lines: [(String, CGFloat)]) -> CGImage {
        let size = NSSize(width: 1200, height: 900)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.93, green: 0.9, blue: 0.84, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        let transform = NSAffineTransform()
        transform.translateX(by: 600, yBy: 450)
        transform.rotate(byDegrees: 2)
        transform.translateX(by: -600, yBy: -450)
        transform.concat()
        var y = size.height - 120
        for (text, fontSize) in lines {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1),
            ]
            NSAttributedString(string: text, attributes: attributes).draw(at: NSPoint(x: 90, y: y))
            y -= fontSize * 1.55 + 18
        }
        image.unlockFocus()
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    }
}
