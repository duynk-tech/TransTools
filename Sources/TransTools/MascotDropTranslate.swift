import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// What can be dropped on the mascot to be read and translated.
enum MascotDropContent: Equatable {
    case image(URL)
    case pdf(URL)
    case text(URL)

    static let acceptedTypes: [UTType] = [.fileURL, .image]

    /// Classifies a dropped file by its type; nil for anything the mascot cannot read.
    static func classify(_ url: URL) -> MascotDropContent? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .pdf) { return .pdf(url) }
        if type.conforms(to: .image) { return .image(url) }
        if type.conforms(to: .plainText) || type.conforms(to: .rtf) || type.conforms(to: .sourceCode) { return .text(url) }
        return nil
    }

    /// Text of a PDF's text layer, at most `maxPages` pages; empty for a scanned PDF.
    static func pdfText(_ url: URL, maxPages: Int = 20) -> String {
        guard let document = PDFDocument(url: url) else { return "" }
        let count = min(document.pageCount, maxPages)
        return (0..<count).compactMap { document.page(at: $0)?.string }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The first pages of a PDF drawn as images, for OCR when it has no text layer.
    static func pdfImages(_ url: URL, maxPages: Int = 3) -> [CGImage] {
        guard let document = PDFDocument(url: url) else { return [] }
        return (0..<min(document.pageCount, maxPages)).compactMap { index in
            guard let page = document.page(at: index) else { return nil }
            let bounds = page.bounds(for: .mediaBox)
            let scale: CGFloat = 2
            let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
    }
}

extension ScreenOCRService {
    /// Reads a file dropped on the mascot and opens the usual Chụp & Dịch result: images and
    /// scanned PDFs go through Vision OCR, PDFs with text and text files are read directly.
    func translateDropped(_ content: MascotDropContent) {
        guard !isCapturing else { return }
        isCapturing = true
        ScreenOCRHUDController.shared.showProcessing()
        Task { @MainActor in
            let started = Date()
            var text = ""
            switch content {
            case .image(let url):
                if let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    text = await performVisionOCR(cgImage: image, preferredLang: sourceLanguage).text
                }
            case .pdf(let url):
                text = MascotDropContent.pdfText(url)
                if text.isEmpty {
                    var pages: [String] = []
                    for image in MascotDropContent.pdfImages(url) {
                        pages.append(await performVisionOCR(cgImage: image, preferredLang: sourceLanguage).text)
                    }
                    text = pages.joined(separator: "\n\n")
                }
            case .text(let url):
                text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                if text.count > 8_000 { text = String(text.prefix(8_000)) }
            }
            handleRecognizedText(text, duration: Date().timeIntervalSince(started))
        }
    }

    /// An image dropped straight from another app (no file behind it).
    func translateDropped(image: NSImage) {
        guard !isCapturing, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        isCapturing = true
        ScreenOCRHUDController.shared.showProcessing()
        Task { @MainActor in
            let (text, duration) = await performVisionOCR(cgImage: cgImage, preferredLang: sourceLanguage)
            handleRecognizedText(text, duration: duration)
        }
    }
}

/// Accepts files and images dropped on the mascot; `isTargeted` lights the mascot up while
/// something is dragged over it.
struct MascotDropModifier: ViewModifier {
    @Binding var isTargeted: Bool

    func body(content: Content) -> some View {
        content.onDrop(of: MascotDropContent.acceptedTypes, isTargeted: $isTargeted) { providers in
            Self.handle(providers)
        }
    }

    static func handle(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: NSURL.self) { item, _ in
                guard let url = (item as? NSURL) as URL?, let content = MascotDropContent.classify(url) else {
                    Task { @MainActor in NSSound.beep() }
                    return
                }
                Task { @MainActor in ScreenOCRService.shared.translateDropped(content) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: NSImage.self) {
            _ = provider.loadObject(ofClass: NSImage.self) { image, _ in
                guard let image = image as? NSImage else { return }
                Task { @MainActor in ScreenOCRService.shared.translateDropped(image: image) }
            }
            return true
        }
        return false
    }
}
