import Foundation
import AppKit
import PDFKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import SharedCore

// MARK: - Image Tools Models

public enum ImageOutputFormat: String, CaseIterable, Identifiable {
    case jpeg = "jpg"
    case png = "png"
    case heic = "heic"
    case tiff = "tiff"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .jpeg: return "JPEG (.jpg) · Tối ưu dung lượng"
        case .png: return "PNG (.png) · Giữ nền trong suốt"
        case .heic: return "HEIC (.heic) · Chuẩn Apple siêu nhẹ"
        case .tiff: return "TIFF (.tiff) · Chất lượng in ấn"
        }
    }

    public var utType: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .tiff: return .tiff
        }
    }
}

public enum ImageResizePreset: String, CaseIterable, Identifiable {
    case original = "original"
    case maxWidth2560 = "2560"
    case maxWidth1920 = "1920"
    case maxWidth1280 = "1280"
    case maxWidth800 = "800"
    case scale75 = "75pct"
    case scale50 = "50pct"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return "Giữ nguyên kích thước gốc"
        case .maxWidth2560: return "Tối đa 2560px (2K)"
        case .maxWidth1920: return "Tối đa 1920px (Full HD)"
        case .maxWidth1280: return "Tối đa 1280px (HD Web)"
        case .maxWidth800: return "Tối đa 800px (Email / Nhẹ)"
        case .scale75: return "Thu nhỏ còn 75%"
        case .scale50: return "Thu nhỏ còn 50%"
        }
    }

    public func targetSize(for original: CGSize) -> CGSize {
        guard original.width > 0, original.height > 0 else { return original }
        switch self {
        case .original:
            return original
        case .maxWidth2560:
            return Self.scaled(original, maxDimension: 2560)
        case .maxWidth1920:
            return Self.scaled(original, maxDimension: 1920)
        case .maxWidth1280:
            return Self.scaled(original, maxDimension: 1280)
        case .maxWidth800:
            return Self.scaled(original, maxDimension: 800)
        case .scale75:
            return CGSize(width: max(1, round(original.width * 0.75)), height: max(1, round(original.height * 0.75)))
        case .scale50:
            return CGSize(width: max(1, round(original.width * 0.50)), height: max(1, round(original.height * 0.50)))
        }
    }

    private static func scaled(_ size: CGSize, maxDimension: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return size }
        let ratio = maxDimension / longest
        return CGSize(width: max(1, round(size.width * ratio)), height: max(1, round(size.height * ratio)))
    }
}

public struct ImageProcessResult: Identifiable, Equatable {
    public let id = UUID()
    public let sourceURL: URL
    public let outputURL: URL
    public let originalBytes: Int64
    public let outputBytes: Int64

    public var savedPercent: Int {
        guard originalBytes > 0 else { return 0 }
        let diff = Double(originalBytes - outputBytes) / Double(originalBytes) * 100.0
        return Int(round(diff))
    }
}

// MARK: - PDF Tools Models

public enum PDFToolOperation: String, CaseIterable, Identifiable {
    case merge = "merge"
    case splitPages = "split"
    case extractRange = "extract"
    case compress = "compress"
    case watermark = "watermark"
    case pdfToImages = "images"
    case documentsToPDF = "doc2pdf"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .merge: return "Ghép nhiều file PDF thành 1 file"
        case .splitPages: return "Tách từng trang thành file PDF rời"
        case .extractRange: return "Trích xuất theo trang (VD: 1-3, 5)"
        case .compress: return "Giảm dung lượng PDF (Nén trang ảnh)"
        case .watermark: return "Đóng dấu chữ (Watermark) lên PDF"
        case .pdfToImages: return "Xuất các trang PDF thành ảnh PNG"
        case .documentsToPDF: return "Chuyển Word / Văn bản / Ảnh → PDF"
        }
    }

    public var icon: String {
        switch self {
        case .merge: return "doc.on.doc.fill"
        case .splitPages: return "rectangle.split.2x1"
        case .extractRange: return "scissors"
        case .compress: return "arrow.down.right.and.arrow.up.left"
        case .watermark: return "signature"
        case .pdfToImages: return "photo.stack"
        case .documentsToPDF: return "doc.richtext.fill"
        }
    }
}

// MARK: - Media (Video / Audio) Tools Models

public enum MediaToolOperation: String, CaseIterable, Identifiable {
    case trim = "trim"
    case extractAudioMP3 = "mp3"
    case extractAudioM4A = "m4a"
    case joinAudio = "joinAudio"
    case convertMP4 = "mp4"
    case createGIF = "gif"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .trim: return "Cắt đoạn Video / Audio (Trim & Chỉnh âm lượng)"
        case .extractAudioMP3: return "Tách nhạc sang MP3 (thiếu FFmpeg thì ra M4A)"
        case .extractAudioM4A: return "Tách âm thanh gốc (.m4a)"
        case .joinAudio: return "Ghép nối nhiều file Âm thanh thành 1 file"
        case .convertMP4: return "Chuyển đổi / Nén sang MP4 (H.264)"
        case .createGIF: return "Tạo ảnh động GIF từ đoạn Video"
        }
    }

    public var icon: String {
        switch self {
        case .trim: return "timeline.selection"
        case .extractAudioMP3: return "music.note.list"
        case .extractAudioM4A: return "waveform"
        case .joinAudio: return "waveform.badge.plus"
        case .convertMP4: return "film"
        case .createGIF: return "sparkles.rectangle.stack"
        }
    }
}

// MARK: - MacMediaAndPDFProcessor

@MainActor
public final class MacMediaAndPDFProcessor: ObservableObject {
    public static let shared = MacMediaAndPDFProcessor()

    // Image Batch State
    @Published public var imageInputURLs: [URL] = []
    @Published public var imageFormat: ImageOutputFormat = .jpeg
    @Published public var imageQuality: Double = 0.80
    @Published public var imageResizePreset: ImageResizePreset = .original
    @Published public var imageWatermarkEnabled: Bool = false
    @Published public var imageWatermarkText: String = "© TransTools"
    @Published public var imageEXIFFrameEnabled: Bool = false
    @Published public var collageLayout: String = "grid" // "grid", "horizontal", "vertical"
    @Published public var isProcessingImages: Bool = false
    @Published public var imageResults: [ImageProcessResult] = []
    @Published public var lastImageOutputDirectory: URL? {
        didSet {
            if let folder = lastImageOutputDirectory {
                MacUtilitiesManager.shared.recordOperation(.image, title: "Xử lý \(imageInputURLs.count) ảnh vào \(folder.lastPathComponent)",
                                                           urls: [folder], count: max(1, imageInputURLs.count))
            }
        }
    }

    // PDF State
    @Published public var pdfInputURLs: [URL] = []
    @Published public var pdfOperation: PDFToolOperation = .merge
    @Published public var pdfExtractRangeText: String = "1-3"
    @Published public var pdfCompressQuality: Double = 0.65
    @Published public var pdfWatermarkText: String = "TÀI LIỆU NỘI BỘ"
    @Published public var isProcessingPDF: Bool = false
    @Published public var lastPDFOutputURL: URL? {
        didSet {
            if let output = lastPDFOutputURL {
                MacUtilitiesManager.shared.recordOperation(.pdf, title: "\(pdfOperation.title): \(output.lastPathComponent)", urls: [output])
            }
        }
    }

    // Media State
    @Published public var mediaInputURL: URL? {
        didSet {
            if let url = mediaInputURL {
                Task { await loadMediaMetadata(url: url) }
            } else {
                mediaDurationSeconds = 0
                trimStartSeconds = 0
                trimEndSeconds = 0
            }
        }
    }
    @Published public var audioJoinURLs: [URL] = []
    @Published public var mediaOperation: MediaToolOperation = .trim
    @Published public var mediaDurationSeconds: Double = 0
    @Published public var trimStartSeconds: Double = 0
    @Published public var trimEndSeconds: Double = 10
    @Published public var mediaVolumeBoost: Double = 1.0
    @Published public var gifFPS: Int = 10
    @Published public var gifWidth: Int = 480
    @Published public var isProcessingMedia: Bool = false
    @Published public var lastMediaOutputURL: URL? {
        didSet {
            if let output = lastMediaOutputURL {
                MacUtilitiesManager.shared.recordOperation(.media, title: "\(mediaOperation.title): \(output.lastPathComponent)", urls: [output])
            }
        }
    }

    private init() {}

    // MARK: - 1. Image Batch Processing

    public func processBatchImages() async {
        guard !imageInputURLs.isEmpty, !isProcessingImages else { return }
        isProcessingImages = true
        imageResults.removeAll()
        defer { isProcessingImages = false }

        let urls = imageInputURLs
        let format = imageFormat
        let quality = imageQuality
        let resize = imageResizePreset
        let watermark = imageWatermarkEnabled ? imageWatermarkText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let exifFrame = imageEXIFFrameEnabled

        let firstParent = urls.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let outputDir = firstParent.appendingPathComponent("TransTools_Images_\(Self.timestampTag())", isDirectory: true)
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let results: [ImageProcessResult] = await Task.detached(priority: .userInitiated) {
            var processed: [ImageProcessResult] = []
            for url in urls {
                if let res = Self.convertSingleImage(
                    sourceURL: url,
                    outputDirectory: outputDir,
                    format: format,
                    quality: quality,
                    resizePreset: resize,
                    watermarkText: watermark,
                    exifFrame: exifFrame
                ) {
                    processed.append(res)
                }
            }
            return processed
        }.value

        imageResults = results
        if !results.isEmpty {
            lastImageOutputDirectory = outputDir
            let totalBefore = results.reduce(Int64(0)) { $0 + $1.originalBytes }
            let totalAfter = results.reduce(Int64(0)) { $0 + $1.outputBytes }
            let fmt = ByteCountFormatter()
            fmt.countStyle = .file
            MacUtilitiesManager.shared.notify(
                "Đã xử lý \(results.count) ảnh (\(fmt.string(fromByteCount: totalBefore)) → \(fmt.string(fromByteCount: totalAfter)))."
            )
        } else {
            MacUtilitiesManager.shared.notify("Không xử lý được ảnh nào. Hãy kiểm tra định dạng ảnh đầu vào.", isError: true)
        }
    }

    public nonisolated static func convertSingleImage(
        sourceURL: URL,
        outputDirectory: URL,
        format: ImageOutputFormat,
        quality: Double,
        resizePreset: ImageResizePreset,
        watermarkText: String,
        exifFrame: Bool = false
    ) -> ImageProcessResult? {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = Self.orientedImage(from: source) else {
            return nil
        }

        let originalSize = CGSize(width: cgImage.width, height: cgImage.height)
        let targetSize = resizePreset.targetSize(for: originalSize)
        let imgW = Int(max(1, targetSize.width))
        let imgH = Int(max(1, targetSize.height))

        let borderPad = exifFrame ? max(24, Int(Double(min(imgW, imgH)) * 0.04)) : 0
        let footerH = exifFrame ? max(64, Int(Double(min(imgW, imgH)) * 0.11)) : 0
        let width = imgW + borderPad * 2
        let height = imgH + borderPad * 2 + footerH

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        let fullRect = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        if format == .jpeg || exifFrame {
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(fullRect)
        }
        let drawRect = CGRect(x: CGFloat(borderPad), y: CGFloat(borderPad + footerH), width: CGFloat(imgW), height: CGFloat(imgH))
        ctx.draw(cgImage, in: drawRect)

        // Optional EXIF Gallery Frame Footer
        if exifFrame {
            let meta = Self.readEXIFSummary(from: source, fallbackName: sourceURL.deletingPathExtension().lastPathComponent, size: originalSize)
            let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            let titleFontSize = max(13.0, CGFloat(footerH) * 0.28)
            let subFontSize = max(11.0, CGFloat(footerH) * 0.22)
            let titleAttr = NSAttributedString(string: meta.cameraLine, attributes: [
                .font: NSFont.systemFont(ofSize: titleFontSize, weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.15, blue: 0.14, alpha: 1.0)
            ])
            let subAttr = NSAttributedString(string: meta.exposureLine, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: subFontSize, weight: .regular),
                .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.46, blue: 0.45, alpha: 1.0)
            ])
            let tSize = titleAttr.size()
            let sSize = subAttr.size()
            let centerY = CGFloat(borderPad + footerH / 2)
            titleAttr.draw(at: NSPoint(x: (CGFloat(width) - tSize.width) / 2, y: centerY + 2))
            subAttr.draw(at: NSPoint(x: (CGFloat(width) - sSize.width) / 2, y: max(8, centerY - sSize.height - 2)))
            NSGraphicsContext.restoreGraphicsState()
        }

        // Optional watermark drawing
        if !watermarkText.isEmpty {
            let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            let fontSize = max(14.0, CGFloat(min(width, height)) * 0.032)
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
            shadow.shadowBlurRadius = 4
            shadow.shadowOffset = NSSize(width: 1, height: -1)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.82),
                .shadow: shadow
            ]
            let attrStr = NSAttributedString(string: watermarkText, attributes: attrs)
            let textSize = attrStr.size()
            let margin = max(12.0, fontSize * 0.8)
            let point = NSPoint(x: max(margin, CGFloat(width) - textSize.width - margin), y: margin)
            attrStr.draw(at: point)
            NSGraphicsContext.restoreGraphicsState()
        }

        guard let renderedImage = ctx.makeImage() else { return nil }

        let stem = sourceURL.deletingPathExtension().lastPathComponent
        var outputURL = outputDirectory.appendingPathComponent("\(stem).\(format.rawValue)")
        var idx = 2
        while FileManager.default.fileExists(atPath: outputURL.path) {
            outputURL = outputDirectory.appendingPathComponent("\(stem)_\(idx).\(format.rawValue)")
            idx += 1
        }

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))
        ]
        CGImageDestinationAddImage(destination, renderedImage, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }

        let origBytes = Int64((try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        let outBytes = Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return ImageProcessResult(
            sourceURL: sourceURL,
            outputURL: outputURL,
            originalBytes: origBytes,
            outputBytes: outBytes
        )
    }

    /// Full-size image with its EXIF orientation applied. The raw frame of a portrait
    /// iPhone photo is stored sideways; drawing it directly rotates the output.
    nonisolated static func orientedImage(from source: CGImageSource) -> CGImage? {
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let w = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
        let orientation = (props[kCGImagePropertyOrientation] as? UInt32) ?? 1
        guard orientation != 1, max(w, h) > 0 else {
            return CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(w, h)
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public nonisolated static func readEXIFSummary(from url: URL) -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let w = (props[kCGImagePropertyPixelWidth] as? CGFloat) ?? 0
        let h = (props[kCGImagePropertyPixelHeight] as? CGFloat) ?? 0
        let summary = readEXIFSummary(from: source, fallbackName: url.deletingLastPathComponent().lastPathComponent, size: CGSize(width: w, height: h))
        return "\(summary.cameraLine) · \(summary.exposureLine)"
    }

    public nonisolated static func readEXIFSummary(from source: CGImageSource, fallbackName: String, size: CGSize) -> (cameraLine: String, exposureLine: String) {
        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let tiff = (props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
        let exif = (props[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]

        let make = (tiff[kCGImagePropertyTIFFMake] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let model = (tiff[kCGImagePropertyTIFFModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lens = (exif[kCGImagePropertyExifLensModel] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let cameraLine: String
        if !model.isEmpty {
            cameraLine = model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)".trimmingCharacters(in: .whitespaces)
        } else {
            cameraLine = fallbackName
        }

        var parts: [String] = []
        if !lens.isEmpty { parts.append(lens) }
        if let focal = exif[kCGImagePropertyExifFocalLength] as? Double, focal > 0 {
            parts.append(String(format: "%.0fmm", focal))
        }
        if let fNumber = exif[kCGImagePropertyExifFNumber] as? Double, fNumber > 0 {
            parts.append(String(format: "f/%.1f", fNumber))
        }
        if let expTime = exif[kCGImagePropertyExifExposureTime] as? Double, expTime > 0 {
            if expTime < 1.0 {
                parts.append("1/\(Int(round(1.0 / expTime)))s")
            } else {
                parts.append(String(format: "%.1fs", expTime))
            }
        }
        if let isos = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isos.first {
            parts.append("ISO \(iso)")
        }
        if parts.isEmpty {
            parts.append("\(Int(size.width)) × \(Int(size.height)) px")
        }
        return (cameraLine, parts.joined(separator: "  ·  "))
    }

    public func createPhotoCollage() async {
        guard imageInputURLs.count >= 2, !isProcessingImages else {
            MacUtilitiesManager.shared.notify("Hãy chọn từ 2 ảnh trở lên để ghép Collage.", isError: true)
            return
        }
        isProcessingImages = true
        defer { isProcessingImages = false }

        let urls = Array(imageInputURLs.prefix(9))
        let layout = collageLayout
        let baseFolder = urls.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let outURL = baseFolder.appendingPathComponent("Collage_\(Self.timestampTag()).jpg")

        let ok = await Task.detached(priority: .userInitiated) {
            Self.renderCollage(urls: urls, layout: layout, outputURL: outURL)
        }.value

        if ok {
            lastImageOutputDirectory = baseFolder
            NSWorkspace.shared.activateFileViewerSelecting([outURL])
            MacUtilitiesManager.shared.notify("Đã ghép \(urls.count) ảnh thành Collage → \(outURL.lastPathComponent)")
        } else {
            MacUtilitiesManager.shared.notify("Không thể ghép ảnh Collage.", isError: true)
        }
    }

    public nonisolated static func renderCollage(urls: [URL], layout: String, outputURL: URL) -> Bool {
        let images: [CGImage] = urls.compactMap { url in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return Self.orientedImage(from: src)
        }
        guard images.count >= 2 else { return false }

        let cols: Int
        let rows: Int
        if layout == "horizontal" {
            cols = images.count
            rows = 1
        } else if layout == "vertical" {
            cols = 1
            rows = images.count
        } else {
            cols = Int(ceil(sqrt(Double(images.count))))
            rows = Int(ceil(Double(images.count) / Double(cols)))
        }

        let cellW = 800
        let cellH = 600
        let gap = 24
        let totalW = cols * cellW + (cols + 1) * gap
        let totalH = rows * cellH + (rows + 1) * gap

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: totalW,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }

        ctx.setFillColor(CGColor(red: 0.98, green: 0.99, blue: 0.98, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))
        ctx.interpolationQuality = .high

        for (index, img) in images.enumerated() {
            let r = index / cols
            let c = index % cols
            let cellX = gap + c * (cellW + gap)
            let cellY = totalH - (r + 1) * (cellH + gap)
            let scale = min(CGFloat(cellW) / CGFloat(max(1, img.width)), CGFloat(cellH) / CGFloat(max(1, img.height)))
            let drawW = CGFloat(img.width) * scale
            let drawH = CGFloat(img.height) * scale
            let rect = CGRect(
                x: CGFloat(cellX) + (CGFloat(cellW) - drawW) / 2,
                y: CGFloat(cellY) + (CGFloat(cellH) - drawH) / 2,
                width: drawW,
                height: drawH
            )
            ctx.draw(img, in: rect)
        }

        guard let outImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(outputURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, outImage, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(dest)
    }

    public func createContactSheetPDF() async {
        guard !imageInputURLs.isEmpty, !isProcessingImages else { return }
        isProcessingImages = true
        defer { isProcessingImages = false }

        let urls = imageInputURLs
        let baseFolder = urls.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        let outURL = baseFolder.appendingPathComponent("ContactSheet_\(Self.timestampTag()).pdf")

        let ok = await Task.detached(priority: .userInitiated) {
            Self.renderContactSheetPDF(urls: urls, outputURL: outURL)
        }.value

        if ok {
            NSWorkspace.shared.activateFileViewerSelecting([outURL])
            MacUtilitiesManager.shared.notify("Đã xuất PDF Contact Sheet (\(urls.count) ảnh) → \(outURL.lastPathComponent)")
        } else {
            MacUtilitiesManager.shared.notify("Không thể tạo PDF Contact Sheet.", isError: true)
        }
    }

    public nonisolated static func renderContactSheetPDF(urls: [URL], outputURL: URL) -> Bool {
        var mediaBox = CGRect(x: 0, y: 0, width: 595, height: 842) // A4
        guard let consumer = CGDataConsumer(url: outputURL as CFURL),
              let pdfCtx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return false }

        let cols = 3
        let rows = 4
        let perPage = cols * rows
        let margin: CGFloat = 32
        let gapX: CGFloat = 16
        let gapY: CGFloat = 24
        let cellW = (mediaBox.width - margin * 2 - CGFloat(cols - 1) * gapX) / CGFloat(cols)
        let cellH = (mediaBox.height - margin * 2 - CGFloat(rows - 1) * gapY) / CGFloat(rows)

        for (idx, url) in urls.enumerated() {
            let slot = idx % perPage
            if slot == 0 {
                if idx > 0 { pdfCtx.endPDFPage() }
                pdfCtx.beginPDFPage(nil)
            }
            let r = slot / cols
            let c = slot % cols
            let x = margin + CGFloat(c) * (cellW + gapX)
            let y = mediaBox.height - margin - CGFloat(r + 1) * cellH - CGFloat(r) * gapY

            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let cgImg = Self.orientedImage(from: src) {
                let imgAreaH = cellH - 22
                let scale = min(cellW / CGFloat(max(1, cgImg.width)), imgAreaH / CGFloat(max(1, cgImg.height)))
                let dw = CGFloat(cgImg.width) * scale
                let dh = CGFloat(cgImg.height) * scale
                let imgRect = CGRect(x: x + (cellW - dw) / 2, y: y + 20 + (imgAreaH - dh) / 2, width: dw, height: dh)
                pdfCtx.draw(cgImg, in: imgRect)
            }

            let graphicsContext = NSGraphicsContext(cgContext: pdfCtx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            let label = url.lastPathComponent
            let attr = NSAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 9, weight: .medium),
                .foregroundColor: NSColor.darkGray
            ])
            attr.draw(in: CGRect(x: x, y: y, width: cellW, height: 16))
            NSGraphicsContext.restoreGraphicsState()
        }
        if !urls.isEmpty {
            pdfCtx.endPDFPage()
        }
        pdfCtx.closePDF()
        return true
    }

    // MARK: - 2. PDF Processing (Merge, Split, Extract Range, Compress, Watermark, PDF -> Images, Office/Doc -> PDF)

    public func processPDFOperation() async {
        guard !pdfInputURLs.isEmpty, !isProcessingPDF else { return }
        isProcessingPDF = true
        defer { isProcessingPDF = false }

        let urls = pdfInputURLs
        let op = pdfOperation
        let rangeText = pdfExtractRangeText
        let compressQuality = pdfCompressQuality
        let watermarkText = pdfWatermarkText
        let baseFolder = urls.first?.deletingLastPathComponent() ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")

        do {
            switch op {
            case .merge:
                let outURL = baseFolder.appendingPathComponent("Merged_\(Self.timestampTag()).pdf")
                let totalPages = try await Task.detached(priority: .userInitiated) {
                    try Self.mergePDFs(urls: urls, to: outURL)
                }.value
                lastPDFOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã ghép \(urls.count) file PDF (\(totalPages) trang) → \(outURL.lastPathComponent)")

            case .splitPages:
                guard let firstURL = urls.first, let doc = PDFDocument(url: firstURL) else {
                    MacUtilitiesManager.shared.notify("Không mở được file PDF.", isError: true)
                    return
                }
                let outFolder = baseFolder.appendingPathComponent("\(firstURL.deletingPathExtension().lastPathComponent)_Pages_\(Self.timestampTag())", isDirectory: true)
                try FileManager.default.createDirectory(at: outFolder, withIntermediateDirectories: true)
                let count = doc.pageCount
                for idx in 0..<count {
                    if let page = doc.page(at: idx) {
                        let singleDoc = PDFDocument()
                        singleDoc.insert(page, at: 0)
                        let pageURL = outFolder.appendingPathComponent(String(format: "Page_%03d.pdf", idx + 1))
                        singleDoc.write(to: pageURL)
                    }
                }
                lastPDFOutputURL = outFolder
                NSWorkspace.shared.activateFileViewerSelecting([outFolder])
                MacUtilitiesManager.shared.notify("Đã tách \(count) trang PDF vào thư mục \(outFolder.lastPathComponent)")

            case .extractRange:
                guard let firstURL = urls.first, let doc = PDFDocument(url: firstURL) else {
                    MacUtilitiesManager.shared.notify("Không mở được file PDF.", isError: true)
                    return
                }
                let indices = Self.parsePageIndices(from: rangeText, maxPageCount: doc.pageCount)
                guard !indices.isEmpty else {
                    MacUtilitiesManager.shared.notify("Khoảng trang không hợp lệ (file có \(doc.pageCount) trang).", isError: true)
                    return
                }
                let newDoc = PDFDocument()
                for pageIdx in indices {
                    if let page = doc.page(at: pageIdx) {
                        newDoc.insert(page, at: newDoc.pageCount)
                    }
                }
                let outURL = baseFolder.appendingPathComponent("\(firstURL.deletingPathExtension().lastPathComponent)_Extracted_\(Self.timestampTag()).pdf")
                newDoc.write(to: outURL)
                lastPDFOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã trích xuất \(indices.count) trang PDF → \(outURL.lastPathComponent)")

            case .compress:
                guard let firstURL = urls.first else { return }
                let outURL = baseFolder.appendingPathComponent("\(firstURL.deletingPathExtension().lastPathComponent)_Compressed_\(Self.timestampTag()).pdf")
                let ok = await Task.detached(priority: .userInitiated) {
                    Self.compressPDF(sourceURL: firstURL, outputURL: outURL, quality: compressQuality)
                }.value
                if ok {
                    lastPDFOutputURL = outURL
                    let beforeSize = Int64((try? firstURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    let afterSize = Int64((try? outURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    let fmt = ByteCountFormatter()
                    fmt.countStyle = .file
                    NSWorkspace.shared.activateFileViewerSelecting([outURL])
                    MacUtilitiesManager.shared.notify("Đã nén PDF (\(fmt.string(fromByteCount: beforeSize)) → \(fmt.string(fromByteCount: afterSize)))")
                } else {
                    MacUtilitiesManager.shared.notify("Không thể nén file PDF này.", isError: true)
                }

            case .watermark:
                guard let firstURL = urls.first else { return }
                let outURL = baseFolder.appendingPathComponent("\(firstURL.deletingPathExtension().lastPathComponent)_Watermarked_\(Self.timestampTag()).pdf")
                let ok = await Task.detached(priority: .userInitiated) {
                    Self.watermarkPDF(sourceURL: firstURL, outputURL: outURL, text: watermarkText)
                }.value
                if ok {
                    lastPDFOutputURL = outURL
                    NSWorkspace.shared.activateFileViewerSelecting([outURL])
                    MacUtilitiesManager.shared.notify("Đã đóng dấu PDF → \(outURL.lastPathComponent)")
                } else {
                    MacUtilitiesManager.shared.notify("Không thể đóng dấu file PDF này.", isError: true)
                }

            case .pdfToImages:
                guard let firstURL = urls.first, let doc = PDFDocument(url: firstURL) else { return }
                let outFolder = baseFolder.appendingPathComponent("\(firstURL.deletingPathExtension().lastPathComponent)_Images_\(Self.timestampTag())", isDirectory: true)
                try FileManager.default.createDirectory(at: outFolder, withIntermediateDirectories: true)
                let count = doc.pageCount
                for idx in 0..<count {
                    if let page = doc.page(at: idx) {
                        let bounds = page.bounds(for: .mediaBox)
                        let scale: CGFloat = 2.0
                        let imgSize = NSSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
                        let image = page.thumbnail(of: imgSize, for: .mediaBox)
                        if let tiff = image.tiffRepresentation,
                           let rep = NSBitmapImageRep(data: tiff),
                           let pngData = rep.representation(using: .png, properties: [:]) {
                            let imgURL = outFolder.appendingPathComponent(String(format: "Page_%03d.png", idx + 1))
                            try? pngData.write(to: imgURL)
                        }
                    }
                }
                lastPDFOutputURL = outFolder
                NSWorkspace.shared.activateFileViewerSelecting([outFolder])
                MacUtilitiesManager.shared.notify("Đã xuất \(count) trang PDF thành ảnh PNG sắc nét!")

            case .documentsToPDF:
                var exported: [URL] = []
                for url in urls {
                    let outURL = baseFolder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)_\(Self.timestampTag()).pdf")
                    if Self.convertDocumentOrImageToPDF(sourceURL: url, outputURL: outURL) {
                        exported.append(outURL)
                    }
                }
                if let firstOut = exported.first {
                    lastPDFOutputURL = firstOut
                    NSWorkspace.shared.activateFileViewerSelecting(exported)
                    MacUtilitiesManager.shared.notify("Đã chuyển \(exported.count) tài liệu sang PDF!")
                } else {
                    MacUtilitiesManager.shared.notify("Không chuyển đổi được tài liệu sang PDF.", isError: true)
                }
            }
        } catch {
            MacUtilitiesManager.shared.notify("Lỗi xử lý PDF: \(error.localizedDescription)", isError: true)
        }
    }

    public nonisolated static func watermarkPDF(sourceURL: URL, outputURL: URL, text: String) -> Bool {
        guard let doc = PDFDocument(url: sourceURL), doc.pageCount > 0 else { return false }
        var mediaBox = doc.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return false }

        let stamp = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "CONFIDENTIAL" : text
        for idx in 0..<doc.pageCount {
            guard let page = doc.page(at: idx) else { continue }
            var box = page.bounds(for: .mediaBox)
            ctx.beginPage(mediaBox: &box)
            page.draw(with: .mediaBox, to: ctx)

            ctx.saveGState()
            ctx.translateBy(x: box.midX, y: box.midY)
            ctx.rotate(by: .pi / 6)
            let graphicsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphicsContext
            let attr = NSAttributedString(string: stamp, attributes: [
                .font: NSFont.systemFont(ofSize: max(28, box.width * 0.065), weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.15, green: 0.45, blue: 0.38, alpha: 0.20)
            ])
            let sz = attr.size()
            attr.draw(at: NSPoint(x: -sz.width / 2, y: -sz.height / 2))
            NSGraphicsContext.restoreGraphicsState()
            ctx.restoreGState()
            ctx.endPage()
        }
        ctx.closePDF()
        return true
    }

    /// Lays an attributed string out over as many A4 pages as it needs and writes a PDF.
    public nonisolated static func renderAttributedPDF(_ attrStr: NSAttributedString, to outputURL: URL) -> Bool {
        var pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL),
              let pdfCtx = CGContext(consumer: consumer, mediaBox: &pageRect, nil) else { return false }
        // Flow the text across as many A4 pages as it needs; drawing into a
        // single rect silently dropped everything after page one.
        let textRect = pageRect.insetBy(dx: 42, dy: 42)
        let storage = NSTextStorage(attributedString: attrStr)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        var containers: [NSTextContainer] = []
        var laidOut = 0
        repeat {
            let container = NSTextContainer(size: textRect.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            containers.append(container)
            let range = layout.glyphRange(for: container)
            if range.length == 0 && laidOut < layout.numberOfGlyphs { break }
            laidOut = NSMaxRange(range)
        } while laidOut < layout.numberOfGlyphs && containers.count < 5000

        for container in containers {
            pdfCtx.beginPDFPage(nil)
            pdfCtx.saveGState()
            pdfCtx.translateBy(x: 0, y: pageRect.height)
            pdfCtx.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: pdfCtx, flipped: true)
            let range = layout.glyphRange(for: container)
            layout.drawBackground(forGlyphRange: range, at: textRect.origin)
            layout.drawGlyphs(forGlyphRange: range, at: textRect.origin)
            NSGraphicsContext.restoreGraphicsState()
            pdfCtx.restoreGState()
            pdfCtx.endPDFPage()
        }
        pdfCtx.closePDF()
        return true
    }

    public nonisolated static func convertDocumentOrImageToPDF(sourceURL: URL, outputURL: URL) -> Bool {
        let ext = sourceURL.pathExtension.lowercased()
        // 1. If image -> wrap into PDFPage
        if ["png", "jpg", "jpeg", "heic", "tiff", "webp", "bmp"].contains(ext),
           let image = NSImage(contentsOf: sourceURL),
           let page = PDFPage(image: image) {
            let doc = PDFDocument()
            doc.insert(page, at: 0)
            return doc.write(to: outputURL)
        }
        // 2. If Office document and LibreOffice or textutil / NSAttributedString can read it
        if ["txt", "md", "rtf", "html", "doc", "docx"].contains(ext) {
            let attrStr: NSAttributedString?
            if let loaded = try? NSAttributedString(url: sourceURL, options: [:], documentAttributes: nil) {
                attrStr = loaded
            } else if let plain = try? String(contentsOf: sourceURL, encoding: .utf8) {
                attrStr = NSAttributedString(string: plain, attributes: [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: NSColor.black
                ])
            } else {
                attrStr = nil
            }
            if let attrStr {
                return renderAttributedPDF(attrStr, to: outputURL)
            }
        }
        return false
    }

    public nonisolated static func mergePDFs(urls: [URL], to outputURL: URL) throws -> Int {
        let merged = PDFDocument()
        for url in urls {
            guard let doc = PDFDocument(url: url) else { continue }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) {
                    merged.insert(page, at: merged.pageCount)
                }
            }
        }
        guard merged.pageCount > 0, merged.write(to: outputURL) else {
            throw NSError(domain: "PDFTools", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không thể tạo file PDF đã ghép."])
        }
        return merged.pageCount
    }

    /// Parses page ranges like "1-3, 5, 8-10" into 0-based page indices.
    public nonisolated static func parsePageIndices(from rangeString: String, maxPageCount: Int) -> [Int] {
        guard maxPageCount > 0 else { return [] }
        var indices: [Int] = []
        let tokens = rangeString.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for token in tokens where !token.isEmpty {
            let parts = token.split(separator: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == 1, let page = Int(parts[0]), page >= 1, page <= maxPageCount {
                if !indices.contains(page - 1) { indices.append(page - 1) }
            } else if parts.count == 2, let start = Int(parts[0]), let end = Int(parts[1]) {
                let lower = max(1, min(start, end))
                let upper = min(maxPageCount, max(start, end))
                if lower <= upper {
                    for p in lower...upper where !indices.contains(p - 1) {
                        indices.append(p - 1)
                    }
                }
            }
        }
        return indices
    }

    public nonisolated static func compressPDF(sourceURL: URL, outputURL: URL, quality: Double) -> Bool {
        guard let sourceDoc = PDFDocument(url: sourceURL), sourceDoc.pageCount > 0 else { return false }
        let compressedDoc = PDFDocument()
        let scale: CGFloat = 1.4
        for idx in 0..<sourceDoc.pageCount {
            guard let page = sourceDoc.page(at: idx) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let renderSize = NSSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
            let thumb = page.thumbnail(of: renderSize, for: .mediaBox)
            if let tiff = thumb.tiffRepresentation,
               let bitmap = NSBitmapImageRep(data: tiff),
               let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: max(0.25, min(0.92, quality))]),
               let compressedImage = NSImage(data: jpegData),
               let newPage = PDFPage(image: compressedImage) {
                compressedDoc.insert(newPage, at: compressedDoc.pageCount)
            } else {
                compressedDoc.insert(page, at: compressedDoc.pageCount)
            }
        }
        return compressedDoc.write(to: outputURL)
    }

    // MARK: - 3. Video & Audio Processing (Trim, Extract Audio, MP4, Video -> GIF)

    public func loadMediaMetadata(url: URL) async {
        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            let secs = max(0, CMTimeGetSeconds(duration))
            if secs.isFinite && secs > 0 {
                mediaDurationSeconds = secs
                trimStartSeconds = 0
                trimEndSeconds = min(secs, max(5, secs))
            }
        }
    }

    public func processMediaOperation() async {
        guard !isProcessingMedia else { return }
        let op = mediaOperation
        if op == .joinAudio {
            let urls = !audioJoinURLs.isEmpty ? audioJoinURLs : (mediaInputURL.map { [$0] } ?? [])
            guard urls.count >= 2, let first = urls.first else {
                MacUtilitiesManager.shared.notify("Vui lòng chọn ít nhất 2 file âm thanh để ghép nối.", isError: true)
                return
            }
            isProcessingMedia = true
            defer { isProcessingMedia = false }
            let outURL = first.deletingLastPathComponent().appendingPathComponent("\(first.deletingPathExtension().lastPathComponent)_Joined_\(Self.timestampTag()).m4a")
            let boost = mediaVolumeBoost
            do {
                try await Self.joinAudioFiles(urls: urls, outputURL: outURL, volume: boost)
                lastMediaOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã ghép \(urls.count) file âm thanh thành công → \(outURL.lastPathComponent)")
            } catch {
                MacUtilitiesManager.shared.notify("Lỗi ghép âm thanh: \(error.localizedDescription)", isError: true)
            }
            return
        }

        guard let sourceURL = mediaInputURL else { return }
        isProcessingMedia = true
        defer { isProcessingMedia = false }

        let startSec = max(0, min(trimStartSeconds, trimEndSeconds))
        let endSec = max(startSec + 0.2, trimEndSeconds)
        let folder = sourceURL.deletingLastPathComponent()
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let tag = Self.timestampTag()
        let vol = mediaVolumeBoost

        do {
            switch op {
            case .trim:
                let ext = sourceURL.pathExtension.lowercased()
                let isAudioOnly = ["mp3", "m4a", "wav", "aac"].contains(ext)
                let outExt = isAudioOnly ? "m4a" : "mp4"
                let outURL = folder.appendingPathComponent("\(stem)_Trimmed_\(tag).\(outExt)")
                try await Self.exportTrimmedMedia(
                    sourceURL: sourceURL,
                    outputURL: outURL,
                    startSeconds: startSec,
                    endSeconds: endSec,
                    audioOnly: isAudioOnly,
                    volume: vol
                )
                lastMediaOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã cắt file thành công → \(outURL.lastPathComponent)")

            case .extractAudioM4A:
                let outURL = folder.appendingPathComponent("\(stem)_Audio_\(tag).m4a")
                try await Self.exportTrimmedMedia(
                    sourceURL: sourceURL,
                    outputURL: outURL,
                    startSeconds: startSec,
                    endSeconds: endSec,
                    audioOnly: true,
                    volume: vol
                )
                lastMediaOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã tách âm thanh M4A → \(outURL.lastPathComponent)")

            case .extractAudioMP3:
                let tempM4A = FileManager.default.temporaryDirectory.appendingPathComponent("TransTools_Extract_\(UUID().uuidString).m4a")
                defer { try? FileManager.default.removeItem(at: tempM4A) }
                try await Self.exportTrimmedMedia(
                    sourceURL: sourceURL,
                    outputURL: tempM4A,
                    startSeconds: startSec,
                    endSeconds: endSec,
                    audioOnly: true,
                    volume: vol
                )
                if MP3AudioExporter.encoder != nil,
                   let mp3Temp = try? await MP3AudioExporter.convert(tempM4A) {
                    let finalMP3 = folder.appendingPathComponent("\(stem)_Audio_\(tag).mp3")
                    try? FileManager.default.removeItem(at: finalMP3)
                    try FileManager.default.moveItem(at: mp3Temp, to: finalMP3)
                    lastMediaOutputURL = finalMP3
                    NSWorkspace.shared.activateFileViewerSelecting([finalMP3])
                    MacUtilitiesManager.shared.notify("Đã tách nhạc MP3 thành công → \(finalMP3.lastPathComponent)")
                } else {
                    let fallbackM4A = folder.appendingPathComponent("\(stem)_Audio_\(tag).m4a")
                    try FileManager.default.copyItem(at: tempM4A, to: fallbackM4A)
                    lastMediaOutputURL = fallbackM4A
                    NSWorkspace.shared.activateFileViewerSelecting([fallbackM4A])
                    MacUtilitiesManager.shared.notify("Đã tách nhạc thành M4A → \(fallbackM4A.lastPathComponent)")
                }

            case .convertMP4:
                let outURL = folder.appendingPathComponent("\(stem)_Converted_\(tag).mp4")
                try await Self.exportTrimmedMedia(
                    sourceURL: sourceURL,
                    outputURL: outURL,
                    startSeconds: startSec,
                    endSeconds: endSec,
                    audioOnly: false,
                    volume: vol
                )
                lastMediaOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã chuyển đổi sang MP4 → \(outURL.lastPathComponent)")

            case .createGIF:
                let outURL = folder.appendingPathComponent("\(stem)_\(tag).gif")
                let fps = gifFPS
                let width = gifWidth
                try await Task.detached(priority: .userInitiated) {
                    try await Self.generateAnimatedGIF(
                        from: sourceURL,
                        outputURL: outURL,
                        startSeconds: startSec,
                        endSeconds: min(endSec, startSec + 15), // Cap GIF duration at 15s for snappy output
                        fps: fps,
                        maxWidth: width
                    )
                }.value
                lastMediaOutputURL = outURL
                NSWorkspace.shared.activateFileViewerSelecting([outURL])
                MacUtilitiesManager.shared.notify("Đã tạo ảnh động GIF → \(outURL.lastPathComponent)")

            case .joinAudio:
                break
            }
        } catch {
            MacUtilitiesManager.shared.notify("Lỗi xử lý Media: \(error.localizedDescription)", isError: true)
        }
    }

    public nonisolated static func joinAudioFiles(
        urls: [URL],
        outputURL: URL,
        volume: Double = 1.0
    ) async throws {
        let composition = AVMutableComposition()
        guard let dstTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw NSError(domain: "MediaTools", code: 10, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được track âm thanh."])
        }

        var cursor = CMTime.zero
        for url in urls {
            let asset = AVURLAsset(url: url)
            let duration = try await asset.load(.duration)
            let audioTracks = try await asset.loadTracks(withMediaType: .audio)
            if let srcTrack = audioTracks.first, duration.seconds > 0 {
                try dstTrack.insertTimeRange(
                    CMTimeRange(start: .zero, duration: duration),
                    of: srcTrack,
                    at: cursor
                )
                cursor = CMTimeAdd(cursor, duration)
            }
        }

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "MediaTools", code: 11, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ xuất M4A."])
        }
        try? FileManager.default.removeItem(at: outputURL)
        session.outputURL = outputURL
        session.outputFileType = .m4a

        if abs(volume - 1.0) > 0.01 {
            let mix = AVMutableAudioMix()
            let params = AVMutableAudioMixInputParameters(track: dstTrack)
            params.setVolume(Float(max(0.1, min(3.0, volume))), at: .zero)
            mix.inputParameters = [params]
            session.audioMix = mix
        }

        await session.export()
        if session.status != .completed {
            throw session.error ?? NSError(domain: "MediaTools", code: 12, userInfo: [NSLocalizedDescriptionKey: "Không thể ghép file âm thanh."])
        }
    }

    private nonisolated static func exportTrimmedMedia(
        sourceURL: URL,
        outputURL: URL,
        startSeconds: Double,
        endSeconds: Double,
        audioOnly: Bool,
        volume: Double = 1.0
    ) async throws {
        let asset = AVURLAsset(url: sourceURL)
        let preset = audioOnly ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw NSError(domain: "MediaTools", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ xuất Media."])
        }
        try? FileManager.default.removeItem(at: outputURL)
        session.outputURL = outputURL
        session.outputFileType = audioOnly ? .m4a : .mp4
        let startTime = CMTime(seconds: startSeconds, preferredTimescale: 600)
        let endTime = CMTime(seconds: endSeconds, preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: startTime, end: endTime)

        if abs(volume - 1.0) > 0.01,
           let audioTracks = try? await asset.loadTracks(withMediaType: .audio),
           !audioTracks.isEmpty {
            let mix = AVMutableAudioMix()
            mix.inputParameters = audioTracks.map { track in
                let params = AVMutableAudioMixInputParameters(track: track)
                params.setVolume(Float(max(0.1, min(3.0, volume))), at: .zero)
                return params
            }
            session.audioMix = mix
        }

        await session.export()
        if session.status != .completed {
            throw session.error ?? NSError(domain: "MediaTools", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không xuất được file Media."])
        }
    }

    public nonisolated static func generateAnimatedGIF(
        from videoURL: URL,
        outputURL: URL,
        startSeconds: Double,
        endSeconds: Double,
        fps: Int,
        maxWidth: Int
    ) async throws {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: CGFloat(maxWidth), height: CGFloat(maxWidth))
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let duration = max(0.5, min(15.0, endSeconds - startSeconds))
        let clampedFPS = max(4, min(20, fps))
        let totalFrames = max(2, Int(duration * Double(clampedFPS)))
        let frameDelay = 1.0 / Double(clampedFPS)

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            totalFrames,
            nil
        ) else {
            throw NSError(domain: "MediaTools", code: 3, userInfo: [NSLocalizedDescriptionKey: "Không tạo được file GIF."])
        }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)

        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ]
        ]

        for i in 0..<totalFrames {
            let t = startSeconds + Double(i) * frameDelay
            let cmTime = CMTime(seconds: t, preferredTimescale: 600)
            if let cgImage = try? generator.copyCGImage(at: cmTime, actualTime: nil) {
                CGImageDestinationAddImage(destination, cgImage, frameProps as CFDictionary)
            }
        }

        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "MediaTools", code: 4, userInfo: [NSLocalizedDescriptionKey: "Không thể hoàn tất đóng gói GIF."])
        }
    }

    private nonisolated static func timestampTag() -> String {
        let df = DateFormatter()
        df.dateFormat = "HHmmss"
        return df.string(from: Date())
    }
}
