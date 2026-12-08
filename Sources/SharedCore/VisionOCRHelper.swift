import CoreGraphics
import Foundation
import Vision

/// Pure Apple Vision OCR helper shared across TransTools (ScreenOCRService) and MacTools (ScreenshotLibrary / ImageEditor).
public enum VisionOCRHelper {
    public struct TextBox: Sendable {
        public let text: String
        public let boundingBox: CGRect

        public init(text: String, boundingBox: CGRect) {
            self.text = text
            self.boundingBox = boundingBox
        }
    }

    public static func recognizeText(
        cgImage: CGImage,
        preferredLocales: [String] = ["vi-VN", "en-US"]
    ) async -> (text: String, duration: TimeInterval) {
        let startTime = Date()
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { req, error in
                guard error == nil, let observations = req.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: ("", Date().timeIntervalSince(startTime)))
                    return
                }
                let boxes = observations.compactMap { obs -> TextBox? in
                    guard let text = obs.topCandidates(1).first?.string else { return nil }
                    return TextBox(text: text, boundingBox: obs.boundingBox)
                }
                let joined = assembleLayoutText(from: boxes)
                let duration = Date().timeIntervalSince(startTime)
                continuation.resume(returning: (joined, duration))
            }

            request.recognitionLevel = .accurate
            let supported = (try? request.supportedRecognitionLanguages()) ?? ["en-US", "vi-VN"]
            let filtered = preferredLocales.filter { supported.contains($0) }
            request.recognitionLanguages = filtered.isEmpty ? ["en-US", "vi-VN"].filter { supported.contains($0) } : filtered
            request.automaticallyDetectsLanguage = true
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(returning: ("", Date().timeIntervalSince(startTime)))
            }
        }
    }

    public static func assembleLayoutText(from boxes: [TextBox]) -> String {
        guard !boxes.isEmpty else { return "" }
        // Sort top-to-bottom (Vision origin is bottom-left, so higher maxY is higher on screen), then left-to-right.
        let sorted = boxes.sorted {
            let yDiff = $0.boundingBox.midY - $1.boundingBox.midY
            if abs(yDiff) > max($0.boundingBox.height, $1.boundingBox.height) * 0.45 {
                return yDiff > 0
            }
            return $0.boundingBox.minX < $1.boundingBox.minX
        }

        var lines: [[TextBox]] = []
        for box in sorted {
            if var lastLine = lines.last, let ref = lastLine.last {
                let threshold = max(ref.boundingBox.height, box.boundingBox.height) * 0.55
                if abs(ref.boundingBox.midY - box.boundingBox.midY) <= threshold {
                    lastLine.append(box)
                    lines[lines.count - 1] = lastLine
                    continue
                }
            }
            lines.append([box])
        }

        return lines.map { line in
            line.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
                .map(\.text)
                .joined(separator: " ")
        }.joined(separator: "\n")
    }
}
