import AppKit
import CoreGraphics
import Foundation

/// Lays an attributed string out over as many A4 pages as it needs and writes a PDF.
public enum AttributedPDFRenderer {
    public nonisolated static func render(_ attrStr: NSAttributedString, to outputURL: URL) -> Bool {
        var pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(url: outputURL as CFURL),
              let pdfCtx = CGContext(consumer: consumer, mediaBox: &pageRect, nil) else { return false }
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
}
