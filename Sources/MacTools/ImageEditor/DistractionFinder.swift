import AppKit
import CoreImage
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Something in the photo that is probably unwanted: a passer-by, a small stray object,
/// a corner logo. Only ever suggested; nothing is removed until the user asks.
struct Distraction: Identifiable, Equatable {
    enum Kind: String { case person, object, text }

    let id: Int
    let kind: Kind
    var title: String
    /// Normalised box (top-left origin) in the oriented photo.
    let box: CGRect
    /// Grey mask (white = the object) at the analysed size.
    let mask: CGImage

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.title == b.title && a.box == b.box }

    var icon: String {
        switch kind {
        case .person: return "figure.walk"
        case .object: return "cube"
        case .text: return "textformat"
        }
    }
}

enum DistractionFinder {
    /// Candidates from Vision, then (when available) Apple Intelligence keeps the ones that
    /// really spoil the photo and names them. Slow: call off the main thread.
    static func find(in image: CGImage, isDocument: Bool) async -> [Distraction] {
        let candidates = candidates(in: image, isDocument: isDocument)
        guard !candidates.isEmpty else { return [] }
        #if canImport(FoundationModels)
        if #available(macOS 27.0, *), let chosen = await DistractionAI.choose(candidates, in: image) {
            return chosen
        }
        #endif
        return candidates
    }

    /// Rule-based candidates: secondary people, small stray objects, small corner text.
    static func candidates(in image: CGImage, isDocument: Bool) -> [Distraction] {
        let picture = ImageRenderPipeline.downscaled(image, maxSide: 1024)
        let w = picture.width, h = picture.height
        let handler = VNImageRequestHandler(cgImage: picture, options: [:])
        let people = VNGeneratePersonInstanceMaskRequest()
        let objects = VNGenerateForegroundInstanceMaskRequest()
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .fast
        try? handler.perform([people, objects, saliency] + (isDocument ? [] : [text]))

        let attention = saliency.results?.first.flatMap { Self.grid(CIImage(cvPixelBuffer: $0.pixelBuffer)) }
        var found: [Distraction] = []
        var nextID = 1

        // People: the biggest is the subject; clearly smaller ones away from it are passers-by.
        if let result = people.results?.first {
            let instances = result.allInstances.compactMap { index -> (Int, CGImage, CGRect, Double)? in
                guard let buffer = try? result.generateScaledMaskForImage(forInstances: [index], from: handler),
                      let mask = Self.cgMask(buffer, w, h), let (box, area) = Self.extent(mask) else { return nil }
                return (index, mask, box, area)
            }
            let biggest = instances.map(\.3).max() ?? 0
            for (_, mask, box, area) in instances where instances.count > 1 && area < biggest * 0.45 {
                found.append(Distraction(id: nextID, kind: .person, title: "Người phụ \(Self.place(box))", box: box, mask: mask))
                nextID += 1
            }
        }

        // Stray objects: small, little attention, not overlapping a person already listed or the main subject.
        if let result = objects.results?.first {
            let instances = result.allInstances.compactMap { index -> (CGImage, CGRect, Double)? in
                guard let buffer = try? result.generateScaledMaskForImage(forInstances: [index], from: handler),
                      let mask = Self.cgMask(buffer, w, h), let (box, area) = Self.extent(mask) else { return nil }
                return (mask, box, area)
            }
            let biggest = instances.map(\.2).max() ?? 0
            for (mask, box, area) in instances where instances.count > 1 && area < biggest * 0.3 && area < 0.12 {
                let focus = attention.map { Self.mean($0, in: box) } ?? 0
                guard focus < 0.45, !found.contains(where: { $0.box.intersection(box).width * $0.box.intersection(box).height > box.width * box.height * 0.5 }) else { continue }
                found.append(Distraction(id: nextID, kind: .object, title: "Vật thể nhỏ \(Self.place(box))", box: box, mask: mask))
                nextID += 1
            }
        }

        // Small text near the edges: watermarks, logos, date stamps.
        for observation in text.results ?? [] {
            let b = observation.boundingBox
            let box = CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height)
            let nearEdge = box.minX < 0.15 || box.maxX > 0.85 || box.minY < 0.12 || box.maxY > 0.88
            guard nearEdge, box.width * box.height < 0.03, let mask = Self.boxMask(box.insetBy(dx: -0.01, dy: -0.01), w, h) else { continue }
            let label = observation.topCandidates(1).first?.string ?? ""
            found.append(Distraction(id: nextID, kind: .text, title: label.isEmpty ? "Chữ ở góc ảnh" : "Chữ “\(label.prefix(18))”", box: box, mask: mask))
            nextID += 1
        }
        return Array(found.prefix(8))
    }

    /// Where a box is, in words ("bên trái", "góc phải dưới").
    static func place(_ box: CGRect) -> String {
        let x = box.midX, y = box.midY
        let horizontal = x < 0.33 ? "bên trái" : (x > 0.67 ? "bên phải" : "ở giữa")
        if y > 0.7 { return horizontal == "ở giữa" ? "phía dưới" : "\(horizontal), phía dưới" }
        if y < 0.3 { return horizontal == "ở giữa" ? "phía trên" : "\(horizontal), phía trên" }
        return horizontal
    }

    /// Normalised bounds and area share of a grey mask.
    static func extent(_ mask: CGImage) -> (CGRect, Double)? {
        guard let px = RGBAImage(mask, width: mask.width, height: mask.height) else { return nil }
        let values = (0..<(mask.width * mask.height)).map { px.data[$0 * 4] }
        guard let bounds = EraseMask(width: mask.width, height: mask.height, values: values).bounds else { return nil }
        let area = Double(values.filter { $0 > 127 }.count) / Double(values.count)
        return (CGRect(x: bounds.minX / CGFloat(mask.width), y: bounds.minY / CGFloat(mask.height),
                       width: bounds.width / CGFloat(mask.width), height: bounds.height / CGFloat(mask.height)), area)
    }

    static func cgMask(_ buffer: CVPixelBuffer, _ w: Int, _ h: Int) -> CGImage? {
        let image = SmartMaskCache.scaled(CIImage(cvPixelBuffer: buffer), to: CGRect(x: 0, y: 0, width: w, height: h))
        return CIContext().createCGImage(image, from: image.extent)
    }

    static func boxMask(_ box: CGRect, _ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: box.minX * CGFloat(w), y: (1 - box.maxY) * CGFloat(h), width: box.width * CGFloat(w), height: box.height * CGFloat(h)))
        return ctx.makeImage()
    }

    /// A small attention grid (0…1), 32×32, top row first.
    private static func grid(_ image: CIImage) -> [Double]? {
        let side = 32
        let scaled = SmartMaskCache.scaled(image, to: CGRect(x: 0, y: 0, width: side, height: side))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent), let px = RGBAImage(cg, width: side, height: side) else { return nil }
        return (0..<(side * side)).map { Double(px.data[$0 * 4]) / 255 }
    }

    private static func mean(_ grid: [Double], in box: CGRect) -> Double {
        let side = 32
        var sum = 0.0, n = 0.0
        for y in Int(box.minY * 32)...min(side - 1, Int(box.maxY * 32)) {
            for x in Int(box.minX * 32)...min(side - 1, Int(box.maxX * 32)) { sum += grid[y * side + x]; n += 1 }
        }
        return n > 0 ? sum / n : 0
    }
}

#if canImport(FoundationModels)
/// Flat on purpose (see `AIPhotoPlan`): numbers as text, no nested lists, no fractional ranges.
@available(macOS 27.0, *)
@Generable
struct AIDistractionPick {
    @Guide(description: "Các số thứ tự của những vật thể nên xoá vì làm xấu bức ảnh, cách nhau dấu phẩy, ví dụ: 1,3. Để trống nếu không nên xoá gì. Không chọn chủ thể chính.")
    var remove: String
    @Guide(description: "Tên ngắn tiếng Việt cho từng số đã chọn, dạng: 1=Người qua đường bên trái; 3=Thùng rác góc phải")
    var names: String
}

@available(macOS 27.0, *)
enum DistractionAI {
    static func choose(_ candidates: [Distraction], in image: CGImage) async -> [Distraction]? {
        let device = SystemLanguageModel.default
        guard case .available = device.availability, device.capabilities.contains(.vision),
              let marked = numbered(candidates, on: ImageRenderPipeline.downscaled(image, maxSide: 1024)) else { return nil }
        let list = candidates.map { "\($0.id): \($0.kind == .person ? "người" : ($0.kind == .text ? "chữ" : "vật thể")) \(DistractionFinder.place($0.box))" }
            .joined(separator: "; ")
        do {
            let session = LanguageModelSession(instructions: "Bạn là biên tập viên ảnh. Chỉ chọn những thứ làm phân tán, không phải chủ thể bức ảnh.")
            let response = try await session.respond(generating: AIDistractionPick.self) {
                "Các ô đánh số trên ảnh: \(list). Ô nào nên xoá?"
                Attachment(marked)
            }
            return apply(response.content.remove, names: response.content.names, to: candidates)
        } catch {
            return nil
        }
    }

    /// Keeps the numbers the model picked (ignoring any it made up) and uses its names.
    static func apply(_ remove: String, names: String, to candidates: [Distraction]) -> [Distraction] {
        let picked = Set(remove.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) })
        var labels: [Int: String] = [:]
        for part in names.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1)
            if pieces.count == 2, let n = Int(pieces[0].trimmingCharacters(in: .whitespaces)) {
                let label = pieces[1].trimmingCharacters(in: .whitespaces)
                if !label.isEmpty { labels[n] = String(label.prefix(40)) }
            }
        }
        return candidates.filter { picked.contains($0.id) }.map { item in
            var named = item
            if let label = labels[item.id] { named.title = label }
            return named
        }
    }

    /// The photo with each candidate boxed and numbered, for the model to look at.
    private static func numbered(_ candidates: [Distraction], on image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let graphics = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        for item in candidates {
            let r = CGRect(x: item.box.minX * CGFloat(w), y: (1 - item.box.maxY) * CGFloat(h), width: item.box.width * CGFloat(w), height: item.box.height * CGFloat(h))
            NSColor.systemRed.setStroke()
            let path = NSBezierPath(rect: r); path.lineWidth = max(2, CGFloat(w) / 300); path.stroke()
            let label = NSAttributedString(string: " \(item.id) ", attributes: [.font: NSFont.boldSystemFont(ofSize: max(14, CGFloat(w) / 40)),
                                                                                 .foregroundColor: NSColor.white, .backgroundColor: NSColor.systemRed])
            label.draw(at: CGPoint(x: r.minX, y: r.maxY + 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
#endif
