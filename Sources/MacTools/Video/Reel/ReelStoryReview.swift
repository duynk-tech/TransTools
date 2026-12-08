import Foundation

/// Editable timeline provenance, derived only from actual source IDs and timing.
struct ReelStoryReview: Codable, Equatable {
    struct Scene: Codable, Equatable {
        var clipID: UUID
        var section: String
        var reason: String
    }
    var scenes: [Scene]
    var warnings: [String]
    var usedCount: Int
    var omittedCount: Int

    static func make(draft: ReelProject, original: ReelProject) -> Self {
        let used = Set(draft.compositionClips.map(\.id))
        let all = Set(original.compositionClips.map(\.id))
        let scenes = draft.clips.enumerated().map { index, clip in
            Scene(clipID: clip.id,
                  section: index == 0 ? "Mở đầu" : index == draft.clips.count - 1 ? "Kết thúc" : "Nội dung",
                  reason: draft.storyReview?.scenes.first(where: { $0.clipID == clip.id })?.reason
                    ?? (index == 0 ? "Giới thiệu tư liệu mở đầu." : index == draft.clips.count - 1 ? "Khép lại chuỗi tư liệu." : "Tiếp nối nội dung theo thứ tự bản dựng."))
        }
        var warnings: [String] = []
        if original.creativeBrief?.preserveOriginalAudio != false,
           draft.clips.contains(where: { $0.kind == .video }) {
            warnings.append("Giữ nguyên đoạn video đã chọn để tránh cắt cụt lời nói. Hãy nghe lại trước khi xuất.")
        }
        if original.creativeBrief?.allowReordering != true { warnings.append("Đang giữ thứ tự tư liệu gốc.") }
        warnings += draft.storyReview?.warnings.filter { !warnings.contains($0) } ?? []
        return Self(scenes: scenes, warnings: warnings, usedCount: used.intersection(all).count,
                    omittedCount: all.subtracting(used).count)
    }
}
