import SharedCore
import Foundation
import AppKit
import Vision
import NaturalLanguage
import SwiftUI
import ScreenCaptureKit

// MARK: - Screen OCR HUD Controller (Thông báo nổi trực quan khi chụp & xử lý)

@MainActor
final class ScreenOCRHUDController {
    static let shared = ScreenOCRHUDController()
    private var hudPanel: NSPanel?

    enum State {
        case prompt
        case processing
        case countdown(Int)
    }

    private init() {}

    func showPrompt() {
        show(state: .prompt)
    }

    func showProcessing() {
        show(state: .processing)
    }

    func showCountdown(_ seconds: Int) { show(state: .countdown(seconds)) }

    func hide() {
        hudPanel?.orderOut(nil)
    }

    private func show(state: State) {
        if hudPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 44),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.animationBehavior = .utilityWindow
            self.hudPanel = panel
        }

        guard let panel = hudPanel else { return }
        panel.alphaValue = 1

        let hosting = NSHostingController(rootView: ScreenOCRHUDView(state: state))
        panel.contentViewController = hosting
        let fitting = hosting.view.fittingSize
        panel.setContentSize(NSSize(width: max(fitting.width, 320), height: 44))

        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            let x = visible.midX - (panel.frame.width / 2)
            let y = visible.maxY - panel.frame.height - 24
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.orderFrontRegardless()
    }
}

struct ScreenOCRHUDView: View {
    let state: ScreenOCRHUDController.State

    var body: some View {
        HStack(spacing: 9) {
            switch state {
            case .countdown(let seconds):
                Image(systemName: "timer")
                Text("Chọn vùng sau \(seconds) giây · Hãy chuyển sang nội dung cần chụp")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Button("Hủy") { ScreenOCRService.shared.cancelCapturePreparation() }
                    .buttonStyle(.borderless).foregroundStyle(.white)
            case .prompt:
                Image(systemName: "viewfinder")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(red: 0.35, green: 0.85, blue: 0.72))
                Text("Kéo chuột chọn vùng cần dịch (Esc để hủy)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
            case .processing:
                ProgressView()
                    .controlSize(.small)
                    .colorScheme(.dark)
                Text("Đang nhận diện chữ & dịch...")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(Color(red: 0.08, green: 0.10, blue: 0.14).opacity(0.94))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.35), radius: 12, y: 5)
    }
}

// MARK: - Floating OCR Result Panel Controller (Cửa sổ nổi độc lập trên mọi Desktop)

@MainActor
final class ScreenOCRResultPanelController: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = ScreenOCRResultPanelController()
    private var window: NSPanel?
    @Published var isExpanded: Bool = false

    private override init() {
        super.init()
    }

    func show() {
        if window == nil {
            let initialWidth: CGFloat = 920
            let initialHeight: CGFloat = 580
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: initialWidth, height: initialHeight),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.minSize = NSSize(width: 740, height: 460)
            panel.maxSize = NSSize(width: 1800, height: 1200)
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.delegate = self

            panel.standardWindowButton(.zoomButton)?.isEnabled = true
            panel.standardWindowButton(.miniaturizeButton)?.isEnabled = true

            let hosting = NSHostingController(
                rootView: ScreenOCRFloatingResultView(onClose: { [weak self] in
                    self?.close()
                })
            )
            panel.contentViewController = hosting
            self.window = panel
        }

        guard let window = self.window else { return }

        if !window.isVisible {
            window.center()
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func toggleExpanded() {
        guard let window = window else { return }
        isExpanded.toggle()
        let targetSize = isExpanded ? NSSize(width: 1200, height: 740) : NSSize(width: 920, height: 580)
        var currentFrame = window.frame
        let deltaW = targetSize.width - currentFrame.width
        let deltaH = targetSize.height - currentFrame.height
        currentFrame.origin.x -= deltaW / 2
        currentFrame.origin.y -= deltaH / 2
        currentFrame.size = targetSize
        window.setFrame(currentFrame, display: true, animate: true)
    }

    func close() {
        TTSService.shared.stop()
        window?.orderOut(nil)
        ScreenOCRService.shared.showReview = false
    }

    func windowWillClose(_ notification: Notification) {
        TTSService.shared.stop()
        ScreenOCRService.shared.showReview = false
    }
}

// MARK: - Core Screen OCR Service

/// Hide existing app surfaces without changing controller preferences or drafts.
/// Alpha also keeps tracking timers from bringing a floating panel into the capture.
@MainActor
final class OCRCaptureWindowSnapshot {
    private let windows: [(NSWindow, CGFloat, Bool)]
    private weak var keyWindow: NSWindow?
    private var restored = false

    init(windows: [NSWindow]? = nil) {
        keyWindow = NSApp.keyWindow
        let resolvedWindows = windows ?? NSApp.windows
        self.windows = resolvedWindows.map { ($0, $0.alphaValue, $0.isVisible) }
        for (window, _, _) in self.windows {
            window.alphaValue = 0
            window.orderOut(nil)
        }
    }

    func restore() {
        guard !restored else { return }
        restored = true
        for (window, alpha, visible) in windows.reversed() {
            window.alphaValue = alpha
            if visible { window.orderFront(nil) } else { window.orderOut(nil) }
        }
        if let keyWindow, windows.contains(where: { $0.0 === keyWindow && $0.2 }) {
            keyWindow.makeKey()
        }
    }
}

@MainActor
final class ScreenOCRService: ObservableObject {
    static let shared = ScreenOCRService()

    @Published var showReview = false
    @Published var sourceLanguage: AppLanguage = .english
    @Published var targetLanguage: AppLanguage = .vietnamese
    @Published var notice = ""
    @Published var isCapturing: Bool = false
    @Published var lastOCRText: String = ""
    @Published var lastTranslatedText: String = ""
    @Published var isTranslating: Bool = false
    @Published var ocrDurationText: String = ""
    @Published var autoCopiedToClipboard: Bool = false

    private init() {}

    static let defaultPreparationDelay = 0
    static let preparationDelays = [0, 1, 3, 5, 10]
    @Published var preparationDelay: Int = {
        let saved = UserDefaults.standard.object(forKey: "OCRPreparationDelay") as? Int ?? defaultPreparationDelay
        return preparationDelays.contains(saved) ? saved : defaultPreparationDelay
    }() {
        didSet { UserDefaults.standard.set(preparationDelay, forKey: "OCRPreparationDelay") }
    }
    private var preparationTask: Task<Void, Never>?

    func cancelCapturePreparation() { preparationTask?.cancel() }

    func triggerScreenOCRTranslation() {
        startInteractiveScreenCaptureAndTranslate()
    }

    /// Mở overlay chọn vùng, chụp vùng đó rồi nhận diện chữ (OCR) và dịch.
    func startInteractiveScreenCaptureAndTranslate(mode: RegionPickerMode = .area) {
        guard !isCapturing, !ScreenRegionPicker.shared.isActive else { return }
        isCapturing = true
        Self.warmUpPipeline(preferredLang: sourceLanguage)
        // Đóng panel Menu Bar để không che màn hình
        MenuBarManager.shared.closePanel()
        let snapshot = OCRCaptureWindowSnapshot()

        let delay = Self.preparationDelays.contains(preparationDelay) ? preparationDelay : Self.defaultPreparationDelay
        preparationTask = Task { @MainActor in
            defer {
                ScreenOCRHUDController.shared.hide()
                snapshot.restore(); self.isCapturing = false; self.preparationTask = nil
            }
            for remaining in stride(from: delay, to: 0, by: -1) {
                ScreenOCRHUDController.shared.showCountdown(remaining)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            ScreenOCRHUDController.shared.hide()
            // No pause needed here: the picker skips Trans Tools' own windows when it lists
            // them, and nothing is captured until the user has finished selecting.
            guard let selection = await ScreenRegionPicker.shared.pick(intent: .ocr, mode: mode) else {
                self.isCapturing = false
                return
            }
            do {
                let cgImage = try await ScreenRegionCapture.image(for: selection)
                snapshot.restore()
                NSSound(named: "camera")?.play()
                ScreenOCRHUDController.shared.showProcessing()
                let (recognizedText, duration) = await self.performVisionOCR(cgImage: cgImage, preferredLang: self.sourceLanguage)
                self.handleRecognizedText(recognizedText, duration: duration)
            } catch {
                snapshot.restore()
                ScreenOCRHUDController.shared.hide()
                self.lastOCRText = ""
                self.lastTranslatedText = ""
                self.notice = "Không chụp được màn hình. Hãy kiểm tra quyền Ghi màn hình (Screen Recording)."
                self.showReview = true
                self.isCapturing = false
                ScreenOCRResultPanelController.shared.show()
            }
        }
    }

    /// Sử dụng Apple Vision framework với bộ ngôn ngữ mục tiêu tối ưu, tốc độ < 80ms trên Apple Silicon
    nonisolated func performVisionOCR(cgImage: CGImage, preferredLang: AppLanguage) async -> (text: String, duration: TimeInterval) {
        let startTime = Date()
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil, let observations = req.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: ("", Date().timeIntervalSince(startTime)))
                    return
                }

                let boxes = observations.compactMap { obs -> OCRTextBox? in
                    guard let text = obs.topCandidates(1).first?.string else { return nil }
                    return OCRTextBox(text: text, boundingBox: obs.boundingBox)
                }
                let joined = Self.assembleLayoutText(from: boxes)
                let duration = Date().timeIntervalSince(startTime)
                continuation.resume(returning: (joined, duration))
            }

            Self.configure(request, preferredLang: preferredLang)

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: ("", Date().timeIntervalSince(startTime)))
            }
        }
    }

    /// `.accurate` stays: `.fast` drops most Vietnamese diacritics. Vision runs in ~70 ms on a
    /// typical selection once its models are loaded; translation is where the time goes.
    nonisolated private static func configure(_ request: VNRecognizeTextRequest, preferredLang: AppLanguage) {
        request.recognitionLevel = .accurate
        // Tối ưu danh sách ngôn ngữ trọng tâm để tăng tốc xử lý gấp 10 lần
        var targetLangs: [String] = ["vi-VN", "en-US"]
        let prefLocale = preferredLang.speechLocale
        if !targetLangs.contains(prefLocale) {
            targetLangs.append(prefLocale)
        }
        let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US", "vi-VN"]
        request.recognitionLanguages = targetLangs.filter { supported.contains($0) }
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
    }

    private static var lastTranslationWarmUp: Date?

    /// Runs while the countdown and region picker are on screen. Captures are occasional, so
    /// the first one after launch or a quiet spell is the usual case, and there each stage paid
    /// its own start-up: ScreenCaptureKit ~100 ms, Vision ~180 ms, Apple Translate ~1 s.
    static func warmUpPipeline(preferredLang: AppLanguage) {
        warmUpVision(preferredLang: preferredLang)
        Task.detached(priority: .utility) {
            _ = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        // A tiny translation each way loads the models; the real text is not known yet.
        if let last = lastTranslationWarmUp, Date().timeIntervalSince(last) < 30 { return }
        lastTranslationWarmUp = Date()
        if #available(macOS 15.0, *) {
            Task { @MainActor in
                _ = try? await AppleNativeTranslator.translate("Hello.", from: .english, to: .vietnamese)
                _ = try? await AppleNativeTranslator.translate("Xin chào.", from: .vietnamese, to: .english)
            }
        }
    }

    /// Loads Vision's text models in the background while the user is still choosing a region,
    /// so the first recognition after launch (or after the system evicted the models) does not
    /// pay for loading them.
    nonisolated static func warmUpVision(preferredLang: AppLanguage) {
        Task.detached(priority: .utility) {
            guard let image = warmUpImage() else { return }
            let request = VNRecognizeTextRequest()
            configure(request, preferredLang: preferredLang)
            try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        }
    }

    /// A small image with real text: a blank one would let Vision skip the recognizer.
    nonisolated private static func warmUpImage() -> CGImage? {
        let width = 220, height = 48
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
        let text = NSAttributedString(string: "Xin chào OCR", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ])
        context.textPosition = CGPoint(x: 10, y: 14)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()
    }

    func handleRecognizedText(_ text: String, duration: TimeInterval) {
        ScreenOCRHUDController.shared.hide()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            isCapturing = false
            AppHostBridge.notify("Không nhận diện được chữ nào trong vùng vừa chọn.", isError: false)
            return
        }

        self.lastOCRText = cleaned
        self.lastTranslatedText = ""
        self.ocrDurationText = String(format: "%.2fs", duration)
        self.autoCopiedToClipboard = false

        // Tự động đoán ngôn ngữ nguồn
        let detected = Self.detectLanguage(cleaned) ?? .english
        self.sourceLanguage = detected
        self.targetLanguage = (detected == .vietnamese ? .english : .vietnamese)
        self.notice = "⚡️ Đã nhận diện trong \(ocrDurationText). Đang dịch trực tiếp…"
        self.isCapturing = false
        self.showReview = true

        // Hiển thị ngay cửa sổ nổi kết quả
        ScreenOCRResultPanelController.shared.show()

        // Tự động dịch tức thì mà không cần người dùng bấm nút
        Task {
            await self.translateReviewedText()
        }
    }

    struct OCRTextBox: Sendable {
        let text: String
        let boundingBox: CGRect
    }

    /// Groups Vision normalized observations into reading-order lines and paragraphs.
    nonisolated static func assembleLayoutText(from boxes: [OCRTextBox]) -> String {
        let cleaned = boxes.compactMap { box -> OCRTextBox? in
            let text = box.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return OCRTextBox(text: text, boundingBox: box.boundingBox)
        }
        guard !cleaned.isEmpty else { return "" }

        let topSorted = cleaned.sorted { lhs, rhs in
            let deltaY = rhs.boundingBox.midY - lhs.boundingBox.midY
            let threshold = min(max(lhs.boundingBox.height, 0.008), max(rhs.boundingBox.height, 0.008)) * 0.5
            if abs(deltaY) > threshold { return lhs.boundingBox.midY > rhs.boundingBox.midY }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        var rows: [[OCRTextBox]] = []
        for box in topSorted {
            if var lastRow = rows.last, let anchor = lastRow.first {
                let rowHeight = max(0.01, lastRow.map(\.boundingBox.height).reduce(0, +) / CGFloat(lastRow.count))
                let sameRowTolerance = max(rowHeight, box.boundingBox.height) * 0.55
                if abs(anchor.boundingBox.midY - box.boundingBox.midY) <= sameRowTolerance {
                    lastRow.append(box)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([box])
        }

        let sortedRows = rows.map { row in
            row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        }
        let heights = cleaned.map { max(0.008, $0.boundingBox.height) }.sorted()
        let medianHeight = heights[heights.count / 2]

        var output = ""
        var prevMinY: CGFloat?
        for row in sortedRows {
            let lineText = row.map(\.text).joined(separator: " ")
            let rowMaxY = row.map(\.boundingBox.maxY).max() ?? 0
            let rowMinY = row.map(\.boundingBox.minY).min() ?? 0
            if let prevMinY {
                let verticalGap = prevMinY - rowMaxY
                output += verticalGap > medianHeight * 0.85 ? "\n\n" : "\n"
            }
            output += lineText
            prevMinY = rowMinY
        }
        return output
    }

    nonisolated static func detectLanguage(_ text: String) -> AppLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let code = recognizer.dominantLanguage?.rawValue else { return nil }
        switch code {
        case "en": return .english
        case "vi": return .vietnamese
        case "ja": return .japanese
        case "zh-Hans", "zh-Hant", "zh": return .chinese
        case "ko": return .korean
        case "fr": return .french
        case "de": return .german
        case "it": return .italian
        default: return nil
        }
    }

    private var translationTask: Task<Void, Never>?
    private var translationGeneration = 0

    func translateReviewedText() async {
        let text = lastOCRText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // A newer capture or a language swap replaces the translation in flight, so a stale
        // result can never land on top of the new text.
        translationTask?.cancel()
        translationGeneration += 1
        let generation = translationGeneration
        let task = Task { @MainActor in await self.runTranslation(text, generation: generation) }
        translationTask = task
        await task.value
    }

    private func runTranslation(_ text: String, generation: Int) async {
        func isCurrent() -> Bool { generation == translationGeneration && !Task.isCancelled }
        isTranslating = true
        notice = "Đang dịch…"
        lastTranslatedText = ""

        defer {
            if generation == translationGeneration {
                isTranslating = false
                translationTask = nil
            }
        }

        let source = sourceLanguage
        let target = targetLanguage

        if source == target {
            lastTranslatedText = text
            notice = "Hai ngôn ngữ giống nhau."
            copyToClipboard(text)
            return
        }

        var translated = ""
        do {
            let result = try await Self.streamTranslation(text, from: source, to: target) { partial in
                // Show each translated piece as soon as it is ready.
                guard isCurrent() else { return }
                self.lastTranslatedText = partial
                self.notice = "Đang dịch tiếp…"
            }
            guard isCurrent() else { return }
            translated = result.text
            notice = result.notice
        } catch {
            guard isCurrent() else { return }
            notice = "Chưa dịch được. Kiểm tra kết nối mạng và thử lại."
        }

        if !translated.isEmpty {
            lastTranslatedText = translated
            TranslationHistory.shared.record(source: text, translation: translated, from: source, to: target, origin: .ocr)
            copyToClipboard(translated)
            autoCopiedToClipboard = true
            AppHostBridge.notify("Đã dịch OCR (\(target.shortName)): \(translated.prefix(35))...", isError: false)
        }
    }

    /// Translates OCR text: Apple on-device Translate, then the AI router, then Google.
    ///
    /// Apple's translator works through one request at a time and its cost grows with the
    /// length of the text, so a full screen of text takes seconds. With `chunked`, the text is
    /// sent in sentence-safe pieces (see `translationChunks`) and `onPartial` gets the text
    /// translated so far after each one, so the first lines show in a fraction of the time.
    static func streamTranslation(
        _ text: String,
        from source: AppLanguage,
        to target: AppLanguage,
        chunked: Bool = true,
        onPartial: (String) -> Void
    ) async throws -> (text: String, notice: String) {
        let appleNotice = "Đã dịch bằng Translate · Trên thiết bị ⚡️"
        // 1. Thử Apple Native On-Device Translator (macOS 15+)
        if #available(macOS 15.0, *) {
            let chunks = chunked ? translationChunks(text) : [TranslationChunk(text: text, separator: "")]
            var output = ""
            var done = 0
            for chunk in chunks {
                try Task.checkCancellation()
                guard let piece = try? await AppleNativeTranslator.translate(chunk.text, from: source, to: target) else { break }
                output += piece
                done += 1
                if done < chunks.count {
                    onPartial(output)
                    output += chunk.separator
                }
            }
            try Task.checkCancellation()
            if done == chunks.count {
                onPartial(output)
                return (output, appleNotice)
            }
            if done > 0 {
                // Apple stopped part-way: finish the rest with the next engine.
                let rest = chunks[done...].map { $0.text + $0.separator }.joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let tail = try await fallbackTranslation(rest, from: source, to: target)
                output += tail.text
                onPartial(output)
                return (output, tail.notice)
            }
        }
        let result = try await fallbackTranslation(text, from: source, to: target)
        onPartial(result.text)
        return result
    }

    private static func fallbackTranslation(
        _ text: String,
        from source: AppLanguage,
        to target: AppLanguage
    ) async throws -> (text: String, notice: String) {
        // 2. Thử mô hình AI qua AIRouter hợp nhất
        if AIRouter.isAnyModelReady,
           let result = try? await AITranslator.translateWithRouter(
               text,
               from: source,
               to: target,
               domain: MeetingModel.shared?.domainSpecialty ?? .daily,
               task: .quick
           ) {
            return (result, "Đã dịch bằng \(AIRouter.activeDescription(for: .quick)) ✨")
        }
        // 3. Dự phòng Google Translate miễn phí
        let result = try await AITranslator.freeTranslate(text, from: source, to: target)
        return (result, "Đã dịch bằng Google Translate 🌐")
    }

    struct TranslationChunk: Equatable, Sendable {
        let text: String
        /// What follows this piece in the original: "\n", "\n\n" or "" for the last one.
        let separator: String
    }

    /// Splits OCR text into pieces that each end at a sentence end or a paragraph break, so
    /// no sentence is cut in two and each piece translates as well as it would in the whole
    /// text. A run of lines with no sentence end (a menu, a list) is cut at a line break once
    /// it reaches `maxLength` characters.
    nonisolated static func translationChunks(_ text: String, maxLength: Int = 320) -> [TranslationChunk] {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        var chunks: [TranslationChunk] = []
        var current: [String] = []
        var blankLines = 0

        func flush() {
            guard !current.isEmpty else { return }
            chunks.append(TranslationChunk(text: current.joined(separator: "\n"), separator: ""))
            current = []
        }
        func setSeparatorOfLast(_ separator: String) {
            guard let last = chunks.popLast() else { return }
            chunks.append(TranslationChunk(text: last.text, separator: separator))
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                blankLines += 1
                continue
            }
            if blankLines > 0 {
                flush()
                setSeparatorOfLast("\n\n")
                blankLines = 0
            } else if current.isEmpty {
                setSeparatorOfLast("\n")
            }
            current.append(line)
            let length = current.reduce(0) { $0 + $1.count + 1 }
            if endsSentence(line) || length >= maxLength {
                flush()
            }
        }
        flush()
        return chunks
    }

    nonisolated private static func endsSentence(_ line: String) -> Bool {
        let closers: Set<Character> = ["\"", "'", "”", "’", ")", "]", "»"]
        var trimmed = Substring(line)
        while let last = trimmed.last, closers.contains(last) { trimmed = trimmed.dropLast() }
        guard let last = trimmed.last else { return false }
        return [".", "!", "?", "…", "。", "！", "？"].contains(last)
    }

    func swapLanguages() {
        let temp = sourceLanguage
        sourceLanguage = targetLanguage
        targetLanguage = temp
        Task {
            await translateReviewedText()
        }
    }

    func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func speakText(_ text: String, language: AppLanguage) {
        TTSService.shared.speak(text: text, language: language)
    }
}

// MARK: - Modern Floating Screen OCR Result View

struct ScreenOCRFloatingResultView: View {
    @ObservedObject private var service = ScreenOCRService.shared
    @ObservedObject private var panel = ScreenOCRResultPanelController.shared
    @State private var justCopiedOriginal = false
    @State private var justCopiedTranslation = false
    @State private var justCopiedBilingual = false
    @State private var justSavedVocab = false
    var onClose: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            // Header: Title + Language Switcher + Expand/Compact + Close
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [TransToolsTheme.accent, Color(red: 0.08, green: 0.44, blue: 0.40)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: "viewfinder")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text("Chụp & Dịch OCR")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        if !service.ocrDurationText.isEmpty {
                            HStack(spacing: 3) {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 8.5))
                                Text(service.ocrDurationText)
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.green.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.green)
                        }
                    }
                    Text("Nhận diện & dịch trực tiếp trên mọi cửa sổ màn hình")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.glassSecondary)
                }

                Spacer()

                // Language Selector Strip
                HStack(spacing: 6) {
                    TransToolsPickerMenu(title: "Ngôn ngữ gốc", selection: $service.sourceLanguage,
                                         current: service.sourceLanguage.displayName, size: .compact) {
                        ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                    }

                    Button {
                        service.swapLanguages()
                    } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(TransToolsTheme.accent)
                            .frame(width: 28, height: 28)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help("Đổi chiều ngôn ngữ dịch")

                    TransToolsPickerMenu(title: "Ngôn ngữ đích", selection: $service.targetLanguage,
                                         current: service.targetLanguage.displayName, size: .compact) {
                        ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
                    }
                }
                .disabled(service.isTranslating)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

                // Panel Dimension Toggle (Chuẩn 920x580 / Mở rộng 1200x740)
                Button {
                    panel.toggleExpanded()
                } label: {
                    Image(systemName: panel.isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.glassSecondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help(panel.isExpanded ? "Thu nhỏ về kích thước chuẩn (920x580)" : "Mở rộng kích thước bảng (1200x740)")

                // Close Button
                Button {
                    onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.glassSecondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Đóng cửa sổ (Esc)")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))

            Divider()

            // 2-Column Split: Original vs Translation
            HStack(spacing: 14) {
                // Left Column: Original OCR Text
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Văn bản nhận diện (\(service.lastOCRText.count) ký tự)", systemImage: "doc.text")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.glassSecondary)
                        Spacer()
                        if !service.lastOCRText.isEmpty {
                            Button {
                                service.speakText(service.lastOCRText, language: service.sourceLanguage)
                            } label: {
                                Image(systemName: "speaker.wave.2")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.glassSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Nghe phát âm văn bản gốc")

                            Button {
                                service.copyToClipboard(service.lastOCRText)
                                justCopiedOriginal = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                                    justCopiedOriginal = false
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: justCopiedOriginal ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 11.5))
                                    if justCopiedOriginal {
                                        Text("Đã chép")
                                            .font(.system(size: 10, weight: .medium))
                                    }
                                }
                                .foregroundStyle(justCopiedOriginal ? Color.green : .glassSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Sao chép văn bản gốc")
                        }
                    }

                    TextEditor(text: $service.lastOCRText)
                        .font(.system(size: 13, weight: .regular))
                        .lineSpacing(3.5)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Color(nsColor: .textBackgroundColor))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                        )
                }

                // Right Column: Translated Text
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Bản dịch (\(service.lastTranslatedText.count) ký tự)", systemImage: "character.bubble")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(TransToolsTheme.accent)
                        Spacer()
                        if !service.lastTranslatedText.isEmpty {
                            Button {
                                service.speakText(service.lastTranslatedText, language: service.targetLanguage)
                            } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(TransToolsTheme.accent)
                            }
                            .buttonStyle(.plain)
                            .help("Nghe đọc bản dịch")

                            Button {
                                service.copyToClipboard(service.lastTranslatedText)
                                justCopiedTranslation = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                                    justCopiedTranslation = false
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: justCopiedTranslation ? "checkmark" : "doc.on.doc.fill")
                                        .font(.system(size: 11.5))
                                    if justCopiedTranslation {
                                        Text("Đã chép")
                                            .font(.system(size: 10, weight: .medium))
                                    }
                                }
                                .foregroundStyle(TransToolsTheme.accent)
                            }
                            .buttonStyle(.plain)
                            .help("Sao chép bản dịch")
                        }
                    }

                    ZStack(alignment: .topLeading) {
                        if service.isTranslating && service.lastTranslatedText.isEmpty {
                            VStack(spacing: 10) {
                                ProgressView()
                                    .controlSize(.regular)
                                Text("Đang dịch thông minh…")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.glassSecondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(service.lastTranslatedText.isEmpty ? "Chưa có bản dịch." : service.lastTranslatedText)
                                        .font(.system(size: 13.5, weight: .regular))
                                        .lineSpacing(4)
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(14)
                                    if service.isTranslating {
                                        // Pieces stream in; show that more is coming.
                                        ProgressView()
                                            .controlSize(.small)
                                            .padding(.horizontal, 14)
                                    }
                                }
                                .padding(.bottom, 32)
                            }
                        }
                    }
                    .background(TransToolsTheme.accent.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(TransToolsTheme.accent.opacity(0.22), lineWidth: 1)
                    )
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Footer: Status Message & Balanced Actions
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    if service.autoCopiedToClipboard {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.green)
                        Text("Đã tự động sao chép bản dịch vào Clipboard")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.green)
                    } else if !service.notice.isEmpty {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(.glassSecondary)
                        Text(service.notice)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.glassSecondary)
                    } else {
                        Text("Sẵn sàng")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.glassSecondary)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)

                Spacer()

                // Action Buttons (Balanced, never wrap)
                Button {
                    service.triggerScreenOCRTranslation()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 12))
                        Text("Chụp vùng khác")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .help("Chụp lại vùng màn hình khác")

                if !service.lastTranslatedText.isEmpty {
                    Button {
                        let bilingual = "\(service.lastOCRText)\n---\n\(service.lastTranslatedText)"
                        service.copyToClipboard(bilingual)
                        justCopiedBilingual = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            justCopiedBilingual = false
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: justCopiedBilingual ? "checkmark" : "rectangle.split.2x1")
                                .font(.system(size: 11.5))
                            Text(justCopiedBilingual ? "Đã chép song ngữ" : "Chép song ngữ")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép cả bản gốc và bản dịch")

                    Button {
                        let word = service.lastOCRText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let meaning = service.lastTranslatedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !word.isEmpty, !meaning.isEmpty else { return }
                        VocabularyManager.shared.add(
                            word: String(word.prefix(240)),
                            meaning: String(meaning.prefix(400)),
                            sourceApp: "OCR Màn hình",
                            language: service.sourceLanguage.rawValue
                        )
                        justSavedVocab = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            justSavedVocab = false
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: justSavedVocab ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 11.5))
                            Text(justSavedVocab ? "Đã lưu" : "Lưu từ vựng")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .help("Lưu vào Sổ từ vựng để ôn tập SRS")

                    Button {
                        service.copyToClipboard(service.lastTranslatedText)
                        service.autoCopiedToClipboard = true
                        justCopiedTranslation = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            justCopiedTranslation = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: justCopiedTranslation ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                            Text(justCopiedTranslation ? "Đã sao chép!" : "Sao chép bản dịch")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(TransToolsTheme.accent)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(TransToolsTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 7.5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7.5)
                                .strokeBorder(TransToolsTheme.accent.opacity(0.28), lineWidth: 0.8)
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép bản dịch vào Clipboard")
                }

                Button {
                    Task {
                        await service.translateReviewedText()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5))
                        Text(service.isTranslating ? "Đang dịch…" : "Dịch lại")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .disabled(service.isTranslating || service.lastOCRText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Dịch lại nội dung với ngôn ngữ đã chọn")

                Button {
                    onClose?()
                } label: {
                    Text("Đóng")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7.5))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .help("Đóng cửa sổ (Esc)")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
        }
        .frame(minWidth: 780, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand {
            onClose?()
        }
    }
}

// Giữ lại ScreenOCRReviewView để tương thích nếu cần
struct ScreenOCRReviewView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScreenOCRFloatingResultView(onClose: {
            dismiss()
        })
        .frame(minWidth: 860, idealWidth: 920, minHeight: 520, idealHeight: 580)
    }
}
