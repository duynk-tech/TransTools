import Foundation

enum NotebookSubtitleExport {
    /// Captions worth exporting: microphone captions judged to be speaker echo stay in the
    /// notebook only (FR-009b).
    static func exportable(_ captions: [CaptionRecord]) -> [CaptionRecord] {
        captions.filter { !$0.isEchoSuspected }
    }

    /// Speaker labels are added only when the meeting had both streams, so single-stream
    /// exports keep their old format.
    static func labelsSpeakers(_ captions: [CaptionRecord]) -> Bool {
        Set(captions.compactMap(\.streamRole)).count > 1
    }

    /// "Đối tác: " / "Tôi: " (data-model.md `CaptionRecord.streamRole`), or empty.
    static func speakerPrefix(_ record: CaptionRecord, labels: Bool) -> String {
        guard labels, let role = record.streamRole else { return "" }
        return role.label + ": "
    }

    static func content(captions: [CaptionRecord], mode: Int) -> String {
        let rows = exportable(captions)
        let labels = labelsSpeakers(rows)
        return rows.enumerated().map { index, item in
            let prefix = speakerPrefix(item, labels: labels)
            let text: String
            switch mode {
            case 1: text = prefix + item.original
            case 2: text = prefix + (item.vietnamese.isEmpty ? item.original : item.vietnamese)
            default: text = prefix + item.original + (item.vietnamese.isEmpty ? "" : "\n" + item.vietnamese)
            }
            return "\(index + 1)\n\(MeetingModel.timestamp(item.start)) --> \(MeetingModel.timestamp(max(item.end, item.start + 0.1)))\n\(text)\n"
        }.joined(separator: "\n")
    }
}
