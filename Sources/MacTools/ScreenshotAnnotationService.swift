import SharedCore
import Foundation
import AppKit
import SwiftUI
import CoreGraphics
import CoreImage
import UniformTypeIdentifiers

// MARK: - Annotation Tool Models

public enum AnnotationTool: String, CaseIterable, Identifiable, Codable {
    case arrow = "Mũi tên"
    case line = "Đường thẳng"
    case rectangle = "Khung hộp"
    case oval = "Hình tròn"
    case text = "Chèn chữ"
    case stepCounter = "Đánh số ①②③"
    case pen = "Bút vẽ"
    case highlighter = "Dạ quang"
    case mosaic = "Làm mờ Mosaic"
    case blur = "Làm mờ"
    case spotlight = "Spotlight"
    case magnifier = "Kính lúp"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .oval: return "circle"
        case .text: return "textformat"
        case .stepCounter: return "1.circle.fill"
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .mosaic: return "checkerboard.rectangle"
        case .blur: return "drop.halffull"
        case .spotlight: return "flashlight.on.fill"
        case .magnifier: return "plus.magnifyingglass"
        }
    }

    public var tooltip: String {
        switch self {
        case .arrow: return "Mũi tên chỉ dẫn"
        case .line: return "Đường thẳng"
        case .rectangle: return "Khung chữ nhật"
        case .oval: return "Khung tròn / elip"
        case .text: return "Chèn chữ"
        case .stepCounter: return "Đánh số từng bước (1, 2, 3…)"
        case .pen: return "Bút vẽ tự do"
        case .highlighter: return "Bút dạ quang"
        case .mosaic: return "Che bằng ô pixel"
        case .blur: return "Làm mờ vùng nhạy cảm"
        case .spotlight: return "Làm tối mọi thứ ngoài vùng chọn"
        case .magnifier: return "Phóng to một vùng"
        }
    }

    /// Single-key shortcut shown in tooltips and handled by the editor.
    var shortcut: Character {
        switch self {
        case .arrow: return "a"
        case .line: return "l"
        case .rectangle: return "r"
        case .oval: return "o"
        case .text: return "t"
        case .stepCounter: return "n"
        case .pen: return "p"
        case .highlighter: return "h"
        case .mosaic: return "x"
        case .blur: return "b"
        case .spotlight: return "s"
        case .magnifier: return "m"
        }
    }

    /// Tools drawn by dragging out a rectangle.
    var isBoxShaped: Bool { [.rectangle, .oval, .mosaic, .blur, .spotlight, .magnifier].contains(self) }
    var isFreehand: Bool { self == .pen || self == .highlighter }
    var isLinear: Bool { self == .arrow || self == .line }

    /// Stable key saved in the screenshot library; the raw value is a display label.
    var storageKey: String {
        switch self {
        case .arrow: return "arrow"
        case .line: return "line"
        case .rectangle: return "rectangle"
        case .oval: return "oval"
        case .text: return "text"
        case .stepCounter: return "step"
        case .pen: return "pen"
        case .highlighter: return "highlighter"
        case .mosaic: return "mosaic"
        case .blur: return "blur"
        case .spotlight: return "spotlight"
        case .magnifier: return "magnifier"
        }
    }

    public init(from decoder: Decoder) throws {
        let key = try decoder.singleValueContainer().decode(String.self)
        guard let tool = Self.allCases.first(where: { $0.storageKey == key }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown tool \(key)"))
        }
        self = tool
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageKey)
    }
}

public struct AnnotationElement: Identifiable, Equatable, Codable {
    public var id: UUID
    public var tool: AnnotationTool
    public var startPoint: CGPoint
    public var endPoint: CGPoint
    public var points: [CGPoint]
    public var colorHex: String
    public var lineWidth: CGFloat
    public var text: String
    public var stepNumber: Int
    /// 0…1 for the whole object.
    public var opacity: Double = 1
    /// Text size in points; nil keeps the size older notes derived from the line width.
    public var fontSize: CGFloat?
    /// Text drawn on a light rounded label (the original look) or bare.
    public var textBackground = true
    /// Arrow heads on both ends.
    public var doubleHeaded = false
    /// Rectangles and ovals filled with a light tint of their colour.
    public var filled = false
    /// Magnifier zoom factor.
    public var magnification: CGFloat = 2

    public init(
        id: UUID = UUID(),
        tool: AnnotationTool,
        startPoint: CGPoint,
        endPoint: CGPoint,
        points: [CGPoint] = [],
        colorHex: String = "#EF4444",
        lineWidth: CGFloat = 3.5,
        text: String = "",
        stepNumber: Int = 1
    ) {
        self.id = id
        self.tool = tool
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.points = points
        self.colorHex = colorHex
        self.lineWidth = lineWidth
        self.text = text
        self.stepNumber = stepNumber
    }

    enum CodingKeys: String, CodingKey {
        case id, tool, startPoint, endPoint, points, colorHex, lineWidth, text, stepNumber
        case opacity, fontSize, textBackground, doubleHeaded, filled, magnification
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        tool = try c.decode(AnnotationTool.self, forKey: .tool)
        startPoint = try c.decode(CGPoint.self, forKey: .startPoint)
        endPoint = try c.decode(CGPoint.self, forKey: .endPoint)
        points = try c.decodeIfPresent([CGPoint].self, forKey: .points) ?? []
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "#EF4444"
        lineWidth = try c.decodeIfPresent(CGFloat.self, forKey: .lineWidth) ?? 3.5
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        stepNumber = try c.decodeIfPresent(Int.self, forKey: .stepNumber) ?? 1
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        fontSize = try c.decodeIfPresent(CGFloat.self, forKey: .fontSize)
        textBackground = try c.decodeIfPresent(Bool.self, forKey: .textBackground) ?? true
        doubleHeaded = try c.decodeIfPresent(Bool.self, forKey: .doubleHeaded) ?? false
        filled = try c.decodeIfPresent(Bool.self, forKey: .filled) ?? false
        magnification = try c.decodeIfPresent(CGFloat.self, forKey: .magnification) ?? 2
    }

    /// The rectangle a box-shaped tool covers, in image points.
    var box: CGRect {
        CGRect(x: min(startPoint.x, endPoint.x), y: min(startPoint.y, endPoint.y),
               width: abs(endPoint.x - startPoint.x), height: abs(endPoint.y - startPoint.y))
    }

    var resolvedFontSize: CGFloat { fontSize ?? max(13, lineWidth * 3.2) }
    var stepRadius: CGFloat { max(14, lineWidth * 3.5) }
}

// MARK: - Annotation Colors & Palette

public struct AnnotationColorPalette {
    public static let colors: [String] = [
        "#EF4444", // Red
        "#F97316", // Orange
        "#10B981", // Emerald Green
        "#3B82F6", // Blue
        "#8B5CF6", // Purple
        "#0F172A", // Dark Slate
        "#FFFFFF"  // White
    ]

    public static func nsColor(from hex: String) -> NSColor {
        var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#") { clean.removeFirst() }
        var rgbValue: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&rgbValue)
        let r = CGFloat((rgbValue & 0xFF0000) >> 16) / 255.0
        let g = CGFloat((rgbValue & 0x00FF00) >> 8) / 255.0
        let b = CGFloat(rgbValue & 0x0000FF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    public static func color(from hex: String) -> Color {
        Color(nsColor: nsColor(from: hex))
    }
}

// MARK: - Core Graphics Annotation Renderer (Pixel-Perfect High Res)

/// The single drawing code for annotations: the editor preview and every export use it, so
/// what you see is exactly what gets saved.
public final class AnnotationRenderer {

    /// Kết xuất ảnh gốc kết hợp với toàn bộ các lớp chú thích vector thành một NSImage Retina sắc nét
    public static func renderCompositeImage(base: NSImage, annotations: [AnnotationElement]) -> NSImage {
        let size = base.size
        guard size.width > 0, size.height > 0 else { return base }
        let pixelScale = max(1, CGFloat(base.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width ?? Int(size.width * 2)) / size.width)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int((size.width * pixelScale).rounded()),
            pixelsHigh: Int((size.height * pixelScale).rounded()),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return base
        }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current = context
        base.draw(in: NSRect(origin: .zero, size: size))
        if let cg = context?.cgContext {
            // Annotations use a top-left origin like SwiftUI.
            cg.saveGState()
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1.0, y: -1.0)
            for item in annotations {
                drawElement(item, in: cg, baseImage: base, imageSize: size)
            }
            cg.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()

        let composite = NSImage(size: size)
        composite.addRepresentation(rep)
        return composite
    }

    /// Draws into a context whose origin is already top-left (a SwiftUI Canvas), in image points.
    static func draw(_ items: [AnnotationElement], in cg: CGContext, baseImage: NSImage, imageSize: CGSize) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        for item in items {
            drawElement(item, in: cg, baseImage: baseImage, imageSize: imageSize)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    static func drawElement(_ item: AnnotationElement, in cg: CGContext, baseImage: NSImage, imageSize: CGSize) {
        let color = AnnotationColorPalette.nsColor(from: item.colorHex)
        cg.saveGState()
        defer { cg.restoreGState() }
        // One layer per object so overlapping parts (shaft and head) do not double up when faded.
        let faded = item.opacity < 0.999
        if faded {
            cg.setAlpha(CGFloat(max(0.05, item.opacity)))
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer { if faded { cg.endTransparencyLayer() } }

        switch item.tool {
        case .arrow:
            drawArrow(from: item.startPoint, to: item.endPoint, color: color, width: item.lineWidth,
                      doubleHeaded: item.doubleHeaded, in: cg)

        case .line:
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(item.lineWidth)
            cg.setLineCap(.round)
            cg.move(to: item.startPoint)
            cg.addLine(to: item.endPoint)
            cg.strokePath()

        case .rectangle, .oval:
            let rect = item.box
            let path = item.tool == .rectangle
                ? CGPath(roundedRect: rect, cornerWidth: min(4, rect.width / 2), cornerHeight: min(4, rect.height / 2), transform: nil)
                : CGPath(ellipseIn: rect, transform: nil)
            if item.filled {
                cg.setFillColor(color.withAlphaComponent(0.22).cgColor)
                cg.addPath(path)
                cg.fillPath()
            }
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(item.lineWidth)
            cg.setLineJoin(.round)
            cg.addPath(path)
            cg.strokePath()

        case .stepCounter:
            let radius = item.stepRadius
            let center = item.startPoint
            let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            cg.setFillColor(color.cgColor)
            cg.fillEllipse(in: circleRect)
            cg.setStrokeColor(NSColor.white.cgColor)
            cg.setLineWidth(2.0)
            cg.strokeEllipse(in: circleRect)
            let numText = "\(item.stepNumber)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: radius * 1.15), .foregroundColor: NSColor.white]
            let textSize = numText.size(withAttributes: attrs)
            // `cg` is flipped (origin top-left); flip back locally so the text is upright.
            cg.translateBy(x: center.x, y: center.y)
            cg.scaleBy(x: 1.0, y: -1.0)
            numText.draw(at: NSPoint(x: -textSize.width / 2, y: -textSize.height / 2), withAttributes: attrs)

        case .text:
            guard !item.text.isEmpty else { return }
            let layout = textLayout(item)
            if item.textBackground {
                let path = CGPath(roundedRect: layout.background, cornerWidth: 6, cornerHeight: 6, transform: nil)
                cg.setFillColor(NSColor(white: 1.0, alpha: 0.92).cgColor)
                cg.addPath(path)
                cg.fillPath()
                cg.setStrokeColor(color.withAlphaComponent(0.4).cgColor)
                cg.setLineWidth(1.0)
                cg.addPath(path)
                cg.strokePath()
            }
            cg.translateBy(x: layout.text.minX, y: layout.text.maxY)
            cg.scaleBy(x: 1.0, y: -1.0)
            (item.text as NSString).draw(with: CGRect(origin: .zero, size: layout.text.size),
                                         options: [.usesLineFragmentOrigin], attributes: layout.attributes)

        case .mosaic, .blur:
            let area = item.box.intersection(CGRect(origin: .zero, size: imageSize))
            guard area.width > 2, area.height > 2 else { return }
            let patch = item.tool == .mosaic
                ? pixelatedPatch(of: baseImage, rect: area, imageSize: imageSize)
                : blurredPatch(of: baseImage, rect: area, imageSize: imageSize, radius: max(6, item.lineWidth * 2.5))
            guard let patch else {
                // Without pixels to sample, cover the area completely.
                cg.setFillColor(NSColor(white: 0.5, alpha: 1).cgColor)
                cg.fill(area)
                return
            }
            cg.interpolationQuality = item.tool == .mosaic ? .none : .high
            drawUpright(patch, in: area, on: cg)

        case .spotlight:
            let rect = item.box
            guard rect.width > 2, rect.height > 2 else { return }
            let path = CGMutablePath()
            path.addRect(CGRect(origin: .zero, size: imageSize))
            path.addRoundedRect(in: rect, cornerWidth: min(8, rect.width / 2), cornerHeight: min(8, rect.height / 2))
            cg.addPath(path)
            cg.setFillColor(NSColor(white: 0, alpha: 0.55).cgColor)
            cg.fillPath(using: .evenOdd)

        case .magnifier:
            let rect = item.box
            guard rect.width > 4, rect.height > 4,
                  let full = baseImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let m = max(1.2, item.magnification)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let zoomed = CGRect(x: center.x - center.x * m, y: center.y - center.y * m,
                                width: imageSize.width * m, height: imageSize.height * m)
            cg.saveGState()
            cg.addEllipse(in: rect)
            cg.clip()
            cg.interpolationQuality = .high
            drawUpright(full, in: zoomed, on: cg)
            cg.restoreGState()
            cg.setStrokeColor(NSColor.white.cgColor)
            cg.setLineWidth(max(3, item.lineWidth))
            cg.strokeEllipse(in: rect)
            cg.setStrokeColor(color.cgColor)
            cg.setLineWidth(max(1.5, item.lineWidth * 0.5))
            cg.strokeEllipse(in: rect.insetBy(dx: -max(3, item.lineWidth) / 2, dy: -max(3, item.lineWidth) / 2))

        case .pen, .highlighter:
            guard item.points.count > 1 else { return }
            let highlighter = item.tool == .highlighter
            cg.setStrokeColor((highlighter ? color.withAlphaComponent(0.38) : color).cgColor)
            cg.setLineWidth(highlighter ? item.lineWidth * 2.8 : item.lineWidth)
            cg.setLineCap(highlighter ? .square : .round)
            cg.setLineJoin(.round)
            cg.move(to: item.points[0])
            for pt in item.points.dropFirst() { cg.addLine(to: pt) }
            cg.strokePath()
        }
    }

    /// Text frame, background label and attributes for a text annotation (image points).
    static func textLayout(_ item: AnnotationElement) -> (text: CGRect, background: CGRect, attributes: [NSAttributedString.Key: Any]) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: item.resolvedFontSize, weight: .bold),
            .foregroundColor: AnnotationColorPalette.nsColor(from: item.colorHex)
        ]
        let measured = (item.text as NSString).boundingRect(with: CGSize(width: 4000, height: 4000),
                                                            options: [.usesLineFragmentOrigin], attributes: attributes)
        let text = CGRect(origin: item.startPoint, size: CGSize(width: ceil(measured.width), height: ceil(measured.height)))
        return (text, text.insetBy(dx: -8, dy: -4), attributes)
    }

    private static func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, width: CGFloat, doubleHeaded: Bool, in cg: CGContext) {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 4 else { return }
        let headLength: CGFloat = min(max(14, width * 3.6), length * (doubleHeaded ? 0.45 : 0.8))
        cg.setStrokeColor(color.cgColor)
        cg.setFillColor(color.cgColor)
        cg.setLineWidth(width)
        cg.setLineCap(.round)

        // Stop the shaft inside the heads so a thick line does not poke through the tip.
        let unit = CGPoint(x: (end.x - start.x) / length, y: (end.y - start.y) / length)
        let inset = headLength * 0.6
        let shaftEnd = CGPoint(x: end.x - unit.x * inset, y: end.y - unit.y * inset)
        let shaftStart = doubleHeaded ? CGPoint(x: start.x + unit.x * inset, y: start.y + unit.y * inset) : start
        cg.move(to: shaftStart)
        cg.addLine(to: shaftEnd)
        cg.strokePath()

        func head(at tip: CGPoint, angle: CGFloat) {
            cg.move(to: tip)
            cg.addLine(to: CGPoint(x: tip.x - headLength * cos(angle - .pi / 7), y: tip.y - headLength * sin(angle - .pi / 7)))
            cg.addLine(to: CGPoint(x: tip.x - headLength * cos(angle + .pi / 7), y: tip.y - headLength * sin(angle + .pi / 7)))
            cg.closePath()
            cg.fillPath()
        }
        let angle = atan2(end.y - start.y, end.x - start.x)
        head(at: end, angle: angle)
        if doubleHeaded { head(at: start, angle: angle + .pi) }
    }

    /// Draws a CGImage upright into `rect` of a top-left-origin context.
    private static func drawUpright(_ image: CGImage, in rect: CGRect, on cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: 0, y: rect.maxY)
        cg.scaleBy(x: 1, y: -1)
        cg.draw(image, in: CGRect(x: rect.minX, y: 0, width: rect.width, height: rect.height))
        cg.restoreGState()
    }

    /// The pixels under `rect` (image points, top-left origin) at full resolution.
    private static func crop(_ base: NSImage, rect: CGRect, imageSize: CGSize) -> CGImage? {
        let area = rect.standardized.intersection(CGRect(origin: .zero, size: imageSize))
        guard area.width >= 1, area.height >= 1, imageSize.width > 0, imageSize.height > 0,
              let full = base.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let sx = CGFloat(full.width) / imageSize.width
        let sy = CGFloat(full.height) / imageSize.height
        return full.cropping(to: CGRect(x: area.minX * sx, y: area.minY * sy, width: area.width * sx, height: area.height * sy).integral)
    }

    /// The real pixels under `rect` (image points, top-left origin) shrunk to one
    /// pixel per block. Drawn back enlarged without smoothing, nothing underneath
    /// stays readable (the old grey pattern was 85% opaque and let text show through).
    public static func pixelatedPatch(of base: NSImage, rect: CGRect, imageSize: CGSize, blockSize: CGFloat = 11) -> CGImage? {
        let area = rect.standardized.intersection(CGRect(origin: .zero, size: imageSize))
        guard let crop = crop(base, rect: area, imageSize: imageSize) else { return nil }
        let cols = max(1, Int((area.width / blockSize).rounded(.up)))
        let rows = max(1, Int((area.height / blockSize).rounded(.up)))
        guard let small = CGContext(
            data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: cols, height: rows))
        return small.makeImage()
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])
    private static let blurCache = NSCache<NSString, CGImage>()

    /// A Gaussian-blurred copy of the pixels under `rect`, cached because the preview redraws
    /// on every pointer move.
    static func blurredPatch(of base: NSImage, rect: CGRect, imageSize: CGSize, radius: CGFloat) -> CGImage? {
        let area = rect.standardized.intersection(CGRect(origin: .zero, size: imageSize)).integral
        let key = "\(ObjectIdentifier(base).hashValue)-\(area.debugDescription)-\(Int(radius))" as NSString
        if let cached = blurCache.object(forKey: key) { return cached }
        guard let crop = crop(base, rect: area, imageSize: imageSize) else { return nil }
        let input = CIImage(cgImage: crop)
        let scale = CGFloat(crop.width) / max(area.width, 1)
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: Double(radius * scale)).cropped(to: input.extent)
        guard let result = ciContext.createCGImage(output, from: input.extent) else { return nil }
        blurCache.setObject(result, forKey: key)
        return result
    }
}

// MARK: - Floating Screenshot Annotation Editor Panel Controller

final class ScreenshotAnnotationWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        self.hidesOnDeactivate = false
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}

@MainActor
public final class ScreenshotAnnotationPanelController: NSObject, NSWindowDelegate {
    public static let shared = ScreenshotAnnotationPanelController()
    private var window: NSPanel?
    private var currentImage: NSImage?

    private override init() {
        super.init()
    }

    /// Imports an image that is not in the library yet, then opens it.
    public func show(image: NSImage) {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let item = ScreenshotLibrary.shared.add(cg, pointSize: image.size) {
            show(item: item)
        } else {
            present(image: image, item: nil)
        }
    }

    /// Opens a library capture with its saved annotations: inside the Ảnh page when the main
    /// window is open, otherwise in its own window (a quick capture while the app is hidden).
    func show(item: ScreenshotItem) {
        let appState = MacToolsAppState.shared
        if appState.mainWindow?.isVisible == true, appState.mainWindow?.isMiniaturized == false {
            AppHostBridge.closeMenuBarPanelHandler?()
            close()
            appState.selectedDashboardTab = 10
            ScreenshotLibrary.shared.beginEditing(item)
            appState.showMainWindow()
            return
        }
        guard let image = ScreenshotLibrary.shared.baseImage(item) else { return }
        present(image: image, item: item)
    }

    private func present(image: NSImage, item: ScreenshotItem?) {
        AppHostBridge.closeMenuBarPanelHandler?()
        FloatingFinderToolbarController.shared.resumeFromAction()
        self.currentImage = image

        // Determine sensible editor dimensions based on image aspect ratio and screen
        let targetScreen = PopupPresentation.screen()
        let screen = targetScreen?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1400, height: 900)
        let imgSize = image.size
        let maxW = min(screen.width * 0.92, 1400)
        let maxH = min(screen.height * 0.88, 920)

        let toolbarH: CGFloat = 44 + 28 // header, title bar
        let marginY: CGFloat = 56
        let marginX: CGFloat = 52 + 264 + 56 // tool dock, inspector, canvas margin

        var targetW = imgSize.width + marginX
        var targetH = imgSize.height + toolbarH + marginY

        if targetW > maxW || targetH > maxH {
            let scaleW = maxW / targetW
            let scaleH = maxH / targetH
            let s = min(scaleW, scaleH)
            targetW *= s
            targetH *= s
        }

        targetW = max(targetW, 900)
        targetH = max(targetH, 520)

        if window == nil {
            let panel = ScreenshotAnnotationWindow(
                contentRect: NSRect(x: 0, y: 0, width: targetW, height: targetH),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = false
            panel.minSize = NSSize(width: 880, height: 440)
            // Dark title bar in the header's colour so the two read as one bar.
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.backgroundColor = NSColor(StudioPalette.panel)
            panel.hasShadow = true
            panel.delegate = self
            self.window = panel
        }
        window?.hidesOnDeactivate = false
        window?.isMovableByWindowBackground = false

        guard let window = window else { return }

        let hosting = NSHostingController(
            rootView: ImageEditorView(
                image: image,
                item: item,
                onClose: { [weak self] in
                    self?.close()
                }
            )
        )
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: targetW, height: targetH))
        window.setFrameOrigin(CGPoint(x: screen.midX - window.frame.width / 2, y: screen.midY - window.frame.height / 2))
        PopupPresentation.constrain(window)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func close() {
        window?.orderOut(nil)
        window?.close()
        window = nil
        FloatingFinderToolbarController.shared.resumeFromAction()
    }

    public func windowWillClose(_ notification: Notification) {
        window?.orderOut(nil)
        window = nil
        FloatingFinderToolbarController.shared.resumeFromAction()
    }
}

// MARK: - Floating Pinned Screenshot Sticker Window Manager

@MainActor
public final class PinnedScreenshotPanelController: NSObject {
    public static let shared = PinnedScreenshotPanelController()
    private var activePinnedPanels: [NSPanel] = []

    private override init() {
        super.init()
    }

    public func pin(image: NSImage) {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 100, y: 100, width: 1200, height: 800)
        let maxDim: CGFloat = 460
        var w = image.size.width
        var h = image.size.height
        if w > maxDim || h > maxDim {
            let s = min(maxDim / w, maxDim / h)
            w *= s
            h *= s
        }

        let originX = screen.midX - (w / 2) + CGFloat(activePinnedPanels.count * 24)
        let originY = screen.midY - (h / 2) - CGFloat(activePinnedPanels.count * 24)
        let frame = CGRect(x: originX, y: originY, width: w, height: h)

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true

        let hosting = NSHostingController(
            rootView: PinnedScreenshotFloatingStickerView(
                image: image,
                onClose: { [weak self, weak panel] in
                    guard let self = self, let panel = panel else { return }
                    panel.orderOut(nil)
                    self.activePinnedPanels.removeAll(where: { $0 == panel })
                }
            )
        )
        panel.contentViewController = hosting
        panel.orderFrontRegardless()
        activePinnedPanels.append(panel)
    }

    public func closeAll() {
        for p in activePinnedPanels {
            p.orderOut(nil)
        }
        activePinnedPanels.removeAll()
    }
}

public struct PinnedScreenshotFloatingStickerView: View {
    public let image: NSImage
    public var onClose: (() -> Void)?

    @State private var isHovered: Bool = false
    @State private var opacity: Double = 1.0

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.30), radius: 12, y: 5)
                .opacity(opacity)

            // Hover Action Pill Controls
            if isHovered {
                HStack(spacing: 6) {
                    // Opacity toggle
                    Button {
                        if opacity > 0.85 {
                            opacity = 0.65
                        } else if opacity > 0.50 {
                            opacity = 0.35
                        } else {
                            opacity = 1.0
                        }
                    } label: {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.black.opacity(0.65), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Chỉnh độ trong suốt (100% -> 65% -> 35%)")

                    // Copy
                    Button {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.writeObjects([image])
                        MacUtilitiesManager.shared.notify("Đã chép ảnh ghim vào Clipboard.")
                    } label: {
                        Image(systemName: "doc.on.doc.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.black.opacity(0.65), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Sao chép ảnh này vào Clipboard")

                    // Close
                    Button {
                        onClose?()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Color.black.opacity(0.65), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Đóng ghim ảnh (Esc hoặc Double click)")
                }
                .padding(6)
                .transition(.opacity)
            }
        }
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) {
            onClose?()
        }
    }
}

// MARK: - Core Screenshot Capture & Annotation Service

@MainActor
public final class ScreenshotAnnotationService: ObservableObject {
    public static let shared = ScreenshotAnnotationService()

    @Published public var isCapturing: Bool = false

    private init() {}

    /// Mở overlay chọn vùng / cửa sổ / màn hình, chụp rồi mở Bàn vẽ chú thích.
    public func startInteractiveCaptureAndAnnotate() {
        startInteractiveCaptureAndAnnotate(mode: .area)
    }

    func startInteractiveCaptureAndAnnotate(mode: RegionPickerMode) {
        guard !isCapturing else { return }
        isCapturing = true
        AppHostBridge.closeMenuBarPanelHandler?()
        Task { @MainActor in
            defer { isCapturing = false }
            guard let selection = await ScreenRegionPicker.shared.pick(intent: .screenshot, mode: mode) else { return }
            do {
                let cgImage = try await ScreenRegionCapture.image(for: selection)
                NSSound(named: "camera")?.play()
                // Every capture goes into the library first, so closing the editor loses nothing.
                if let item = ScreenshotLibrary.shared.add(cgImage, pointSize: selection.rect.size) {
                    ScreenshotAnnotationPanelController.shared.show(item: item)
                } else {
                    ScreenshotAnnotationPanelController.shared.show(image: NSImage(cgImage: cgImage, size: selection.rect.size))
                }
            } catch {
                MacUtilitiesManager.shared.notify("Không chụp được màn hình. Kiểm tra quyền Ghi màn hình trong Cài đặt hệ thống.")
            }
        }
    }

    /// Mở Bàn vẽ chú thích với bất kỳ file ảnh nào từ bên ngoài
    public func openAnnotatorWithImage(_ image: NSImage) {
        ScreenshotAnnotationPanelController.shared.show(image: image)
    }
}
