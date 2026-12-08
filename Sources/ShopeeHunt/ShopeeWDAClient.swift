import CoreGraphics
import CoreText
import Foundation
import ImageIO
import ShopeeCore
import Vision

// MARK: - WebDriverAgent HTTP client (off the main actor, self-healing session)

/// Thin WDA client. All calls run on this actor, never on the main thread.
/// - Session-scoped calls transparently recreate the session once when WDA answers `invalid session id`
///   (WDA restarted, iPhone relocked, Xcode re-ran the runner), instead of failing every tap silently.
/// - The tap route is auto-detected once (`/wda/tap`, legacy `/wda/tap/0`, W3C actions) and remembered.
actor WDAClient {
    struct Response {
        let status: Int
        let json: [String: Any]?

        var value: Any? { json?["value"] }
        var errorName: String? { (value as? [String: Any])?["error"] as? String }
        var ok: Bool { (200...299).contains(status) && errorName == nil }
    }

    private enum TapRoute { case unknown, wdaTap, wdaTapLegacy, w3cActions }

    private(set) var baseURL: String = "http://127.0.0.1:8100"
    private var sessionID: String?
    private var windowSize: CGSize?
    private var tapRoute: TapRoute = .unknown
    private var dragUsesW3C = false

    private let http: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 3
        cfg.timeoutIntervalForResource = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    func setBaseURL(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty, s != baseURL else { return }
        baseURL = s
        resetSession()
    }

    func resetSession() {
        sessionID = nil
        windowSize = nil
        tapRoute = .unknown
    }

    var cachedWindowSize: CGSize? { windowSize }

    // MARK: Raw requests

    private func raw(_ method: String, _ path: String, body: [String: Any]? = nil, timeout: TimeInterval = 2.5) async -> Response? {
        guard let url = URL(string: baseURL + path) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        guard let (data, resp) = try? await http.data(for: req), let httpResp = resp as? HTTPURLResponse else { return nil }
        return Response(status: httpResp.statusCode, json: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }

    func status(timeout: TimeInterval = 1.5) async -> Bool {
        await raw("GET", "/status", timeout: timeout)?.status == 200
    }

    func ensureSession() async -> String? {
        if let sessionID { return sessionID }
        let caps: [String: Any] = [
            "capabilities": [
                "alwaysMatch": [
                    "shouldWaitForQuiescence": false,
                    "waitForIdleTimeout": 0,
                    "shouldUseCompactResponses": true
                ]
            ]
        ]
        guard let r = await raw("POST", "/session", body: caps, timeout: 10), r.status == 200 else { return nil }
        let sid = (r.json?["sessionId"] as? String) ?? ((r.value as? [String: Any])?["sessionId"] as? String)
        sessionID = sid
        return sid
    }

    /// Session-scoped request with one automatic session recreation.
    func sessionRequest(_ method: String, _ subpath: String, body: [String: Any]? = nil, timeout: TimeInterval = 2.5) async -> Response? {
        for _ in 0..<2 {
            guard let sid = await ensureSession() else { return nil }
            guard let r = await raw(method, "/session/\(sid)\(subpath)", body: body, timeout: timeout) else { return nil }
            if r.errorName == "invalid session id" {
                resetSession()
                continue
            }
            return r
        }
        return nil
    }

    private static func isUnsupportedRoute(_ r: Response) -> Bool {
        let e = r.errorName ?? ""
        return e == "unknown command" || e == "unknown method" || e == "unsupported operation" || r.status == 405
            || (r.status == 404 && e != "no such element")
    }

    // MARK: Device geometry

    func resolvedWindowSize() async -> CGSize {
        if let windowSize { return windowSize }
        if let r = await sessionRequest("GET", "/window/size"),
           let v = r.value as? [String: Any],
           let w = (v["width"] as? NSNumber)?.doubleValue,
           let h = (v["height"] as? NSNumber)?.doubleValue, w > 0, h > 0 {
            let size = CGSize(width: w, height: h)
            windowSize = size
            return size
        }
        return CGSize(width: 428, height: 926) // iPhone 14 Plus logical size fallback
    }

    // MARK: Gestures

    /// Taps a normalized (0...1, top-left origin) point. Never retries on another route after a timeout,
    /// because the first tap may already have been delivered (a double tap on "Đặt hàng" must be impossible).
    @discardableResult
    func tap(normalized p: CGPoint) async -> Bool {
        let size = await resolvedWindowSize()
        let x = (size.width * p.x).rounded()
        let y = (size.height * p.y).rounded()
        let routes: [TapRoute] = tapRoute == .unknown ? [.wdaTap, .wdaTapLegacy, .w3cActions] : [tapRoute]
        for route in routes {
            let r: Response?
            switch route {
            case .wdaTap: r = await sessionRequest("POST", "/wda/tap", body: ["x": x, "y": y])
            case .wdaTapLegacy: r = await sessionRequest("POST", "/wda/tap/0", body: ["x": x, "y": y])
            case .w3cActions: r = await sessionRequest("POST", "/actions", body: Self.w3cTap(x: x, y: y))
            case .unknown: continue
            }
            guard let r else { return false }
            if r.ok {
                tapRoute = route
                return true
            }
            if !Self.isUnsupportedRoute(r) { return false }
        }
        return false
    }

    @discardableResult
    func drag(from a: CGPoint, to b: CGPoint, duration: Double) async -> Bool {
        let size = await resolvedWindowSize()
        let fx = (size.width * a.x).rounded(), fy = (size.height * a.y).rounded()
        let tx = (size.width * b.x).rounded(), ty = (size.height * b.y).rounded()
        if !dragUsesW3C {
            let r = await sessionRequest("POST", "/wda/dragfromtoforduration", body: [
                "fromX": fx, "fromY": fy, "toX": tx, "toY": ty, "duration": duration
            ])
            if let r, r.ok { return true }
            guard let r, Self.isUnsupportedRoute(r) else { return false }
            dragUsesW3C = true
        }
        let ms = Int(duration * 1000)
        let body: [String: Any] = [
            "actions": [[
                "type": "pointer", "id": "finger1", "parameters": ["pointerType": "touch"],
                "actions": [
                    ["type": "pointerMove", "duration": 0, "x": fx, "y": fy],
                    ["type": "pointerDown", "button": 0],
                    ["type": "pointerMove", "duration": ms, "x": tx, "y": ty],
                    ["type": "pointerUp", "button": 0]
                ]
            ]]
        ]
        return await sessionRequest("POST", "/actions", body: body)?.ok ?? false
    }

    private static func w3cTap(x: Double, y: Double) -> [String: Any] {
        [
            "actions": [[
                "type": "pointer", "id": "finger1", "parameters": ["pointerType": "touch"],
                "actions": [
                    ["type": "pointerMove", "duration": 0, "x": x, "y": y],
                    ["type": "pointerDown", "button": 0],
                    ["type": "pause", "duration": 30],
                    ["type": "pointerUp", "button": 0]
                ]
            ]]
        ]
    }

    // MARK: App / device control

    func openURL(_ url: String) async -> Bool {
        await sessionRequest("POST", "/url", body: ["url": url], timeout: 6)?.ok ?? false
    }

    /// Speeds up WDA: no idle waits, faster element lookups, light MJPEG frames for the fast loop.
    func applySpeedSettings() async {
        _ = await sessionRequest("POST", "/appium/settings", body: [
            "settings": [
                "useFirstMatch": true,
                "waitForIdleTimeout": 0,
                "animationCoolOffTimeout": 0,
                // Measured on iPhone 14 Plus over Wi-Fi: 50% / q30 ≈ 4-6 fps (bandwidth-bound), and fast OCR
                // still classifies screens and finds the buy CTA in ~25 ms; accurate OCR stays readable.
                "mjpegServerFramerate": 30,
                "mjpegScalingFactor": 50,
                "mjpegServerScreenshotQuality": 30,
                "screenshotQuality": 1
            ]
        ])
    }

    func isLocked() async -> Bool? {
        guard let r = await raw("GET", "/wda/locked") else { return nil }
        return (r.value as? NSNumber)?.boolValue
    }

    /// Only succeeds when the iPhone has no passcode prompt (WDA cannot type the passcode).
    func unlock() async -> Bool {
        await raw("POST", "/wda/unlock", timeout: 5)?.ok ?? false
    }

    func screenshotPNG(timeout: TimeInterval = 3) async -> Data? {
        guard let r = await raw("GET", "/screenshot", timeout: timeout),
              let b64 = r.value as? String else { return nil }
        return Data(base64Encoded: b64)
    }

    /// Finds elements through the accessibility tree (exact labels, no OCR). Returns normalized rects.
    func findElementRects(predicate: String, limit: Int = 3, timeout: TimeInterval = 0.8) async -> [CGRect] {
        guard let r = await sessionRequest("POST", "/elements", body: ["using": "predicate string", "value": predicate], timeout: timeout),
              r.ok, let list = r.value as? [[String: Any]] else { return [] }
        let size = await resolvedWindowSize()
        var rects: [CGRect] = []
        for item in list.prefix(limit) {
            guard let id = (item["ELEMENT"] as? String) ?? (item["element-6066-11e4-a52e-4f735466cecf"] as? String),
                  let rr = await sessionRequest("GET", "/element/\(id)/rect", timeout: timeout),
                  let v = rr.value as? [String: Any],
                  let x = (v["x"] as? NSNumber)?.doubleValue,
                  let y = (v["y"] as? NSNumber)?.doubleValue,
                  let w = (v["width"] as? NSNumber)?.doubleValue,
                  let h = (v["height"] as? NSNumber)?.doubleValue, w > 0, h > 0 else { continue }
            let n = CGRect(x: x / size.width, y: y / size.height, width: w / size.width, height: h / size.height)
            // Ignore off-screen / hidden elements.
            if n.midX > 0, n.midX < 1, n.midY > 0, n.midY < 1 { rects.append(n) }
        }
        return rects
    }
}

// MARK: - MJPEG frame stream (WDA :9100)

/// Keeps the newest decoded frame of WDA's MJPEG stream. Much cheaper than `/screenshot`
/// (PNG + base64, ~200-500 ms) for the fast navigation loop.
final class MJPEGFrameStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var latest: CGImage?
    private var latestUptime: TimeInterval = 0
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private(set) var url: URL?
    private let delegateQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()

    private static let soi = Data([0xFF, 0xD8])
    private static let eoi = Data([0xFF, 0xD9])

    /// True when a frame arrived during the last 1.5 s.
    var isLive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return latestUptime > 0 && ProcessInfo.processInfo.systemUptime - latestUptime < 1.5
    }

    func start(url: URL) {
        if self.url == url, task?.state == .running { return }
        stop()
        self.url = url
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let s = URLSession(configuration: cfg, delegate: self, delegateQueue: delegateQueue)
        session = s
        let t = s.dataTask(with: url)
        task = t
        t.resume()
    }

    func stop() {
        task?.cancel()
        session?.invalidateAndCancel()
        task = nil
        session = nil
        lock.lock()
        buffer.removeAll()
        latest = nil
        latestUptime = 0
        lock.unlock()
    }

    /// Returns the first frame received strictly after `uptime`, or nil on timeout.
    func frame(after uptime: TimeInterval, timeout: TimeInterval) async -> (image: CGImage, uptime: TimeInterval)? {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline, !Task.isCancelled {
            if let f = latestFrame(after: uptime) { return f }
            try? await Task.sleep(nanoseconds: 8_000_000)
        }
        return nil
    }

    private func latestFrame(after uptime: TimeInterval) -> (image: CGImage, uptime: TimeInterval)? {
        lock.lock()
        defer { lock.unlock() }
        guard latestUptime > uptime, let img = latest else { return nil }
        return (img, latestUptime)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var newestJPEG: Data?
        lock.lock()
        buffer.append(data)
        while let s = buffer.range(of: Self.soi),
              let e = buffer.range(of: Self.eoi, in: s.upperBound..<buffer.endIndex) {
            newestJPEG = buffer.subdata(in: s.lowerBound..<e.upperBound)
            buffer = buffer.subdata(in: e.upperBound..<buffer.endIndex)
        }
        if buffer.count > 4_000_000 { buffer.removeAll() }
        lock.unlock()

        guard let jpeg = newestJPEG,
              let src = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        latest = img
        latestUptime = now
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        latestUptime = 0
        lock.unlock()
    }
}

// MARK: - Vision OCR (background, optional crop)

enum ShopeeVisionOCR {
    /// Recognizes text off the main thread. `crop` is a normalized top-left-origin region; returned boxes
    /// are always expressed in full-screen normalized coordinates.
    static func recognize(_ image: CGImage, accurate: Bool, crop: CGRect? = nil) async -> [ScreenTextBox] {
        await Task.detached(priority: .userInitiated) {
            recognizeSync(image, accurate: accurate, crop: crop)
        }.value
    }

    /// Loads the Vietnamese accurate-recognition model once (measured ~25-33 s cold on first use vs ~0.2 s warm).
    /// The image must contain real text: Vision only loads the recognizer when it detects text regions.
    static func warmUp() async {
        await Task.detached(priority: .utility) {
            let w = 900, h = 200
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let font = CTFontCreateWithName("Helvetica" as CFString, 44, nil)
            for (i, line) in ["Tổng cộng 325.999đ  Đặt hàng", "Phân loại: Cửa trên  Mua với voucher"].enumerated() {
                let attr = NSAttributedString(string: line, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
                ])
                ctx.textPosition = CGPoint(x: 24, y: CGFloat(h) - 70 - CGFloat(i) * 80)
                CTLineDraw(CTLineCreateWithAttributedString(attr), ctx)
            }
            guard let img = ctx.makeImage() else { return }
            _ = recognizeSync(img, accurate: false, crop: nil)
            _ = recognizeSync(img, accurate: true, crop: nil)
        }.value
    }

    /// Reads the small number inside a "− N +" stepper, which full-screen OCR tends to drop.
    /// `plus` is the OCR box of the "+" glyph; returns the quantity or nil.
    static func readStepperValue(_ image: CGImage, plus: ScreenTextBox) -> Int? {
        // Include the "−" and "+" glyphs: Vision reads the digit in context but drops it when cropped alone.
        let minX = max(0, plus.frame.minX - 0.17)
        let region = CGRect(x: minX, y: plus.center.y - 0.018, width: min(1, plus.frame.maxX + 0.01) - minX, height: 0.036)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let px = CGRect(x: region.minX * w, y: region.minY * h, width: region.width * w, height: region.height * h).integral
        guard let cropped = image.cropping(to: px) else { return nil }
        // Upscale 3× on a white canvas: Vision ignores isolated tiny digits otherwise.
        let sw = cropped.width * 3, sh = cropped.height * 3
        guard let ctx = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let big = ctx.makeImage() else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0
        try? VNImageRequestHandler(cgImage: big, options: [:]).perform([request])
        let digits = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .compactMap { text -> Int? in
                let d = text.filter(\.isNumber)
                return d.count >= 1 && d.count <= 2 ? Int(d) : nil
            }
        guard digits.count == 1, let n = digits.first, n > 0 else { return nil }
        return n
    }

    static func recognizeSync(_ image: CGImage, accurate: Bool, crop: CGRect?) -> [ScreenTextBox] {
        var source = image
        var roi = CGRect(x: 0, y: 0, width: 1, height: 1)
        if let crop {
            let w = CGFloat(image.width), h = CGFloat(image.height)
            let px = CGRect(x: crop.minX * w, y: crop.minY * h, width: crop.width * w, height: crop.height * h).integral
            if let cropped = image.cropping(to: px) {
                source = cropped
                roi = CGRect(x: px.minX / w, y: px.minY / h, width: px.width / w, height: px.height / h)
            }
        }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = accurate
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let preferred = ["vi-VN", "en-US"].filter { supported.contains($0) }
        request.recognitionLanguages = preferred.isEmpty ? ["en-US"] : preferred

        let handler = VNImageRequestHandler(cgImage: source, options: [:])
        try? handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { obs in
            guard let best = obs.topCandidates(1).first else { return nil }
            let b = obs.boundingBox // bottom-left origin, relative to `source`
            let local = CGRect(x: b.minX, y: 1.0 - b.maxY, width: b.width, height: b.height)
            let full = CGRect(
                x: roi.minX + local.minX * roi.width,
                y: roi.minY + local.minY * roi.height,
                width: local.width * roi.width,
                height: local.height * roi.height
            )
            return ScreenTextBox(text: best.string, frame: full)
        }
    }
}

// MARK: - Pixel probe (facts OCR cannot read: radio ticks, switches, selected chips)

/// Shopee marks selection with its accent colour (#EE4D2D-ish): the filled ✓ radio of the chosen payment
/// option, an "on" switch, and the red text/border of a selected variant chip.
struct ShopeePixelProbe {
    let width: Int
    let height: Int
    private let pixels: [UInt8] // RGBA

    init?(_ image: CGImage) {
        let w = image.width, h = image.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        pixels = buf
    }

    private func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) {
        let i = (y * width + x) * 4
        return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
    }

    func isAccent(_ x: Int, _ y: Int) -> Bool {
        let (r, g, b) = rgb(x, y)
        // Covers Shopee orange (#EE4D2D) and the darker red of selected chips / ticks (#C00020…#D0011B).
        return r > 140 && g < 120 && b < 120 && r - g > 70 && r - b > 60
    }

    func isSwitchGreen(_ x: Int, _ y: Int) -> Bool {
        let (r, g, b) = rgb(x, y)
        return g > 150 && r < 130 && b < 140 && g - r > 50
    }

    /// Fraction of accent pixels inside a normalized rect.
    func accentRatio(in rect: CGRect) -> Double {
        let x0 = max(0, Int(rect.minX * CGFloat(width))), x1 = min(width - 1, Int(rect.maxX * CGFloat(width)))
        let y0 = max(0, Int(rect.minY * CGFloat(height))), y1 = min(height - 1, Int(rect.maxY * CGFloat(height)))
        guard x1 > x0, y1 > y0 else { return 0 }
        var hit = 0, total = 0
        var y = y0
        while y <= y1 {
            var x = x0
            while x <= x1 {
                total += 1
                if isAccent(x, y) { hit += 1 }
                x += 2
            }
            y += 2
        }
        return total == 0 ? 0 : Double(hit) / Double(total)
    }

    /// Y centers (normalized) of filled, roughly circular accent marks in the right-hand column
    /// (selected radio buttons). Long runs (buttons, outlined boxes) and thin strokes (text) are rejected.
    func selectionMarkerYs(columnFrom: CGFloat = 0.84, columnTo: CGFloat = 0.985, top: CGFloat = 0.08, bottom: CGFloat = 0.88) -> [CGFloat] {
        let cx0 = Int(columnFrom * CGFloat(width)), cx1 = Int(columnTo * CGFloat(width))
        let minRun = Int(0.022 * CGFloat(width)), maxRun = Int(0.075 * CGFloat(width))
        var rows: [(y: Int, run: Int)] = []
        for y in Int(top * CGFloat(height))..<Int(bottom * CGFloat(height)) {
            // Count + horizontal span (not the longest run): the white ✓ inside a filled tick splits the run.
            var count = 0, first = -1, last = -1
            for x in cx0...cx1 where isAccent(x, y) {
                count += 1
                if first < 0 { first = x }
                last = x
            }
            let span = first < 0 ? 0 : last - first + 1
            // The orange "Đặt hàng"/outlined buttons and badges extend left of the column: reject those rows.
            let leftAccent = isAccent(Int(0.80 * CGFloat(width)), y)
            if span >= minRun && span <= maxRun && count * 3 >= minRun && !leftAccent { rows.append((y, span)) }
        }
        var markers: [CGFloat] = []
        var start: Int?
        var prev = -10
        func flush() {
            guard let s = start else { return }
            let h = prev - s + 1
            let hn = CGFloat(h) / CGFloat(height)
            if hn >= 0.008 && hn <= 0.035 { markers.append((CGFloat(s + prev) / 2) / CGFloat(height)) }
            start = nil
        }
        for r in rows {
            if r.y != prev + 1 { flush(); start = r.y }
            prev = r.y
        }
        flush()
        return markers
    }

    /// Switch state on the row of `rowY` (normalized): accent or iOS green knob track = on.
    func switchOn(rowY: CGFloat) -> Bool {
        let rect = CGRect(x: 0.84, y: rowY - 0.012, width: 0.13, height: 0.024)
        let x0 = Int(rect.minX * CGFloat(width)), x1 = Int(rect.maxX * CGFloat(width))
        let y0 = Int(rect.minY * CGFloat(height)), y1 = Int(rect.maxY * CGFloat(height))
        var on = 0, total = 0
        for y in stride(from: max(0, y0), to: min(height, y1), by: 2) {
            for x in stride(from: max(0, x0), to: min(width, x1), by: 2) {
                total += 1
                if isAccent(x, y) || isSwitchGreen(x, y) { on += 1 }
            }
        }
        return total > 0 && Double(on) / Double(total) > 0.2
    }

    /// A selected variant chip renders its label/border in the accent colour.
    func isHighlighted(_ box: ScreenTextBox) -> Bool {
        accentRatio(in: box.frame.insetBy(dx: -0.012, dy: -0.006)) > 0.03
    }

    /// Builds a checkout page read with the pixel facts filled in.
    func checkoutPage(_ boxes: [ScreenTextBox], image: CGImage? = nil) -> CheckoutPageRead {
        let coinRow = boxes.first { $0.folded.contains("shopee xu") && $0.center.y < 0.88 }
        var boxes = boxes
        if let image {
            // Item quantity steppers: "+" glyph at the right edge with no readable number next to it.
            for plus in boxes where plus.folded == "+" && plus.center.x > 0.85 && plus.center.y < 0.88 {
                let hasNumber = boxes.contains { $0.center.x > 0.6 && $0.center.x < plus.center.x && abs($0.center.y - plus.center.y) < 0.015 && $0.folded.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil }
                if !hasNumber, let n = ShopeeVisionOCR.readStepperValue(image, plus: plus) {
                    let f = plus.frame
                    boxes.append(ScreenTextBox(text: "- \(n) +", frame: CGRect(x: f.minX - 0.12, y: f.minY, width: 0.12 + f.width, height: f.height)))
                }
            }
        }
        return CheckoutPageRead(
            boxes: boxes,
            selectionMarkerYs: selectionMarkerYs(),
            coinToggleOn: coinRow.map { switchOn(rowY: $0.center.y) }
        )
    }
}
