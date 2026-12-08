import XCTest
@testable import MacTools
@testable import SharedCore
@testable import SharedCore

final class NotesManagerTests: XCTestCase {
    private func note(_ title: String, _ content: String, minutesAgo: Double, checklist: [String] = []) -> StickyNoteItem {
        StickyNoteItem(title: title, content: content, checklist: checklist.map { QuickChecklistItem(title: $0) },
                       updatedAt: Date().addingTimeInterval(-minutesAgo * 60))
    }

    func testTitleFallsBackToFirstLineAndPreviewSkipsIt() {
        let untitled = note("", "Họp sprint\nchốt API\n\nreview PR", minutesAgo: 1)
        XCTAssertEqual(NotesManagerList.displayTitle(untitled), "Họp sprint")
        XCTAssertEqual(NotesManagerList.preview(untitled), "chốt API review PR")
        XCTAssertEqual(NotesManagerList.displayTitle(note("  ", "", minutesAgo: 1)), "Ghi chú mới")
        XCTAssertEqual(NotesManagerList.preview(note("Việc", "dòng 1", minutesAgo: 1)), "dòng 1")
    }

    func testSearchCoversTitleTextAndTasksNewestFirst() {
        let notes = [note("Mua sắm", "sữa", minutesAgo: 30), note("Công việc", "deploy staging", minutesAgo: 5),
                     note("Nhà", "", minutesAgo: 1, checklist: ["Gọi thợ sửa ống nước"])]
        XCTAssertEqual(NotesManagerList.filtered(notes, query: "").map(\.title), ["Nhà", "Công việc", "Mua sắm"])
        XCTAssertEqual(NotesManagerList.filtered(notes, query: "STAGING").map(\.title), ["Công việc"])
        XCTAssertEqual(NotesManagerList.filtered(notes, query: "ống nước").map(\.title), ["Nhà"])
        XCTAssertTrue(NotesManagerList.filtered(notes, query: "không có").isEmpty)
    }
}
