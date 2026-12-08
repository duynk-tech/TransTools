import AppKit
import Foundation
import SharedCore

/// Developer timing of the "Chụp & Dịch" path after the selection is made: launched with
/// `TRANS_TOOLS_OCR_PROBE=<file>`, the app shows a window with known text, then runs the real
/// capture, Vision OCR and translation code on that region a few times and writes one line per
/// stage to that file. Needs Screen Recording permission. Does nothing without the variable.
@MainActor
enum OCRProbe {
    private static let samples: [(label: String, text: String, from: AppLanguage, to: AppLanguage)] = [
        ("EN->VI", """
        Apple Intelligence is the personal intelligence system that puts powerful generative models right at the core of your Mac.
        It helps you write, express yourself, and get things done effortlessly, while protecting your privacy at every step.
        Meeting notes are saved automatically and can be exported to Markdown or shared with your team in one click.

        Settings > Privacy & Security > Screen Recording must be enabled for Trans Tools to capture the screen.
        """, .english, .vietnamese),
        ("VI->EN", """
        Trans Tools là ứng dụng thanh menu giúp dịch trực tiếp giữa tiếng Anh và tiếng Việt ngay trên máy Mac của bạn.
        Bạn có thể chụp một vùng màn hình, nhận dạng chữ và xem bản dịch chỉ trong tích tắc mà không cần kết nối mạng.
        Ghi chú cuộc họp được lưu tự động và có thể xuất ra định dạng Markdown hoặc chia sẻ với đồng nghiệp.

        Hãy bật quyền Ghi màn hình trong Cài đặt hệ thống để ứng dụng hoạt động đúng cách.
        """, .vietnamese, .english),
    ]

    static func runIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["TRANS_TOOLS_OCR_PROBE"], !path.isEmpty else { return }
        Task { @MainActor in
            var lines: [String] = []
            func ms(_ start: Date) -> Int { Int(Date().timeIntervalSince(start) * 1000) }
            // "before": the old path, nothing warmed. "after": warm-up as the capture flow does,
            // then 1.5 s for the user to pick a region (the default 1 s countdown comes on top).
            let after = ProcessInfo.processInfo.environment["TRANS_TOOLS_OCR_PROBE_MODE"] == "after"
            try? await Task.sleep(for: .seconds(3))
            if after {
                ScreenOCRService.warmUpPipeline(preferredLang: .english)
                try? await Task.sleep(for: .seconds(1.5))
            }
            lines.append("mode \(after ? "after (warm-up + chunked)" : "before (no warm-up, whole text)")")
            for sample in samples {
                let panel = showSample(sample.text)
                try? await Task.sleep(for: .milliseconds(500))
                guard let selection = selection(for: panel) else { panel.close(); continue }
                for run in 1...3 {
                    let prefix = "\(sample.label) run\(run)"
                    var start = Date()
                    guard let image = try? await ScreenRegionCapture.image(for: selection) else {
                        lines.append("\(prefix) capture FAILED (Screen Recording permission?)")
                        break
                    }
                    lines.append("\(prefix) capture \(ms(start)) ms \(image.width)x\(image.height)px")
                    start = Date()
                    let (text, _) = await ScreenOCRService.shared.performVisionOCR(cgImage: image, preferredLang: sample.from)
                    lines.append("\(prefix) vision \(ms(start)) ms chars=\(text.count) exact=\(normalized(text) == normalized(sample.text))")
                    for chunked in [after] {
                        start = Date()
                        var firstChunk: Int?
                        var output = ""
                        do {
                            output = try await ScreenOCRService.streamTranslation(text, from: sample.from, to: sample.to, chunked: chunked) { partial in
                                if firstChunk == nil, !partial.isEmpty { firstChunk = ms(start) }
                            }.text
                        } catch {
                            output = "error \(error.localizedDescription)"
                        }
                        let label = chunked ? "translate chunked" : "translate whole  "
                        lines.append("\(prefix) \(label) first=\(firstChunk.map(String.init) ?? "-") ms total=\(ms(start)) ms \(output.prefix(40).replacingOccurrences(of: "\n", with: " "))")
                    }
                }
                panel.close()
            }
            try? lines.joined(separator: "\n").appending("\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func showSample(_ text: String) -> NSPanel {
        let font = NSFont.systemFont(ofSize: 13)
        let width: CGFloat = 600
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let bounds = attributed.boundingRect(with: CGSize(width: width - 24, height: 10_000), options: [.usesLineFragmentOrigin])
        let size = CGSize(width: width, height: ceil(bounds.height) + 24)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.backgroundColor = .white
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.textColor = .black
        field.frame = NSRect(x: 12, y: 12, width: width - 24, height: size.height - 24)
        panel.contentView?.addSubview(field)
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2))
        }
        panel.orderFrontRegardless()
        return panel
    }

    /// The panel's frame in global top-left points, the space `ScreenSelection` uses.
    private static func selection(for panel: NSPanel) -> ScreenSelection? {
        guard let screen = panel.screen ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let primary = NSScreen.screens.first else { return nil }
        let frame = panel.frame
        let rect = CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        return ScreenSelection(displayID: number.uint32Value, rect: rect.integral)
    }
}
