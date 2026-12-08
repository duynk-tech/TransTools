import XCTest
@testable import TransTools
@testable import SharedCore

final class NotebookAssistantTests: XCTestCase {
    private var previousSession: URLSession!
    private let ollama = AIModelRef(connectionID: "ollama", model: "llama3.2")

    override func setUp() {
        super.setUp()
        previousSession = AI.urlSession
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAIURLProtocol.self]
        AI.urlSession = URLSession(configuration: config)
        MockAIURLProtocol.replies = []
        MockAIURLProtocol.requests = []
        MockAIURLProtocol.bodies = []
    }

    override func tearDown() {
        AI.urlSession = previousSession
        super.tearDown()
    }

    private func sse(_ payloads: [String]) -> String {
        payloads.map { "data: \($0)\n\n" }.joined()
    }

    private func date(_ text: String) -> Date { NotebookIndex.day(text)! }

    private lazy var sprint = MeetingSession(
        title: "Họp sprint", createdAt: date("2026-10-20").addingTimeInterval(9 * 3600), durationSeconds: 1800, audioSource: "Âm thanh hệ thống",
        notes: "## Việc cần làm\n- Gửi báo giá cho khách\n- [x] Cập nhật roadmap",
        captions: [
            CaptionRecord(id: UUID(), start: 65, end: 70, original: "The budget for Q4 is fixed", vietnamese: "Ngân sách quý 4 đã chốt"),
            CaptionRecord(id: UUID(), start: 125, end: 130, original: "We will send the quote to the customer", vietnamese: "Chúng ta sẽ gửi báo giá cho khách"),
            CaptionRecord(id: UUID(), start: 300, end: 305, original: "Lunch break", vietnamese: "Nghỉ trưa")
        ])
    private lazy var customer = MeetingSession(
        title: "Gặp khách hàng ACME", createdAt: date("2026-10-27").addingTimeInterval(14 * 3600), durationSeconds: 1200, audioSource: "Micro",
        captions: [CaptionRecord(id: UUID(), start: 30, end: 34, original: "ACME wants a lower budget", vietnamese: "ACME muốn giảm ngân sách")])

    // MARK: Index

    func testSearchFindsBilingualLinesAndHonoursDateRange() {
        let all = [sprint, customer]
        let hits = NotebookIndex.search("ngan sach", in: all)
        XCTAssertEqual(Set(hits.map(\.sessionID)), [sprint.id, customer.id])
        XCTAssertEqual(hits.first { $0.sessionID == sprint.id }?.start, 65)

        let lastWeek = NotebookIndex.sessions(all, from: date("2026-10-25"), to: NotebookIndex.day("2026-10-28", endOfDay: true))
        XCTAssertEqual(lastWeek.map(\.id), [customer.id])
        XCTAssertEqual(NotebookIndex.search("ngân sách", in: lastWeek).map(\.sessionID), [customer.id])
    }

    func testSearchLetsTitleWordsCountTowardsLongQueries() {
        let hits = NotebookIndex.search("sprint báo giá khách", in: [sprint, customer])
        XCTAssertEqual(hits.first?.sessionID, sprint.id)
        XCTAssertEqual(hits.first?.start, 125)
    }

    func testKeywordsDropQuestionWords() {
        XCTAssertEqual(NotebookIndex.keywords(from: "Cuộc họp tuần trước đã nói gì về ngân sách?"), "ngan sach")
    }

    func testNoteTasksReadCheckboxesAndTaskSections() {
        let tasks = NotebookIndex.noteTasks("Tổng quan\n- Không phải việc\n### Action items\n- Viết tài liệu\n* [x] Sửa lỗi đăng nhập\nKết luận:\n- Hết việc")
        XCTAssertEqual(tasks.map(\.task), ["Viết tài liệu", "Sửa lỗi đăng nhập"])
        XCTAssertEqual(tasks.map(\.done), [false, true])
    }

    func testActionItemsMergeMinutesAndNotesWithLocatedTimes() {
        let minutes = MeetingMinutes(template: .team, summary: "", decisions: [], openQuestions: [],
                                     actionItems: [.init(task: "Gửi báo giá cho khách", owner: "An", due: "Thứ Sáu")])
        let items = NotebookIndex.actionItems(in: [sprint], minutes: [sprint.id: minutes])
        XCTAssertEqual(items.map(\.task), ["Gửi báo giá cho khách", "Cập nhật roadmap"], "the same task from notes is not repeated")
        XCTAssertEqual(items.first?.owner, "An")
        XCTAssertEqual(items.first?.time, 125)
        XCTAssertEqual(items.last?.done, true)
    }

    // MARK: Citations

    func testCitationSegmentsParseKeysAndTimes() {
        let segments = NotebookCitations.segments("Đã chốt ngân sách [M1 @ 01:05]. Khách muốn giảm [M2 @ 00:30, 75:10] và xem [M3]. Ghi chú [không phải].")
        XCTAssertEqual(segments, [
            .text("Đã chốt ngân sách "),
            .citations([.init(key: "M1", seconds: 65)]),
            .text(". Khách muốn giảm "),
            .citations([.init(key: "M2", seconds: 30), .init(key: "M2", seconds: 4510)]),
            .text(" và xem "),
            .citations([.init(key: "M3", seconds: 0)]),
            .text(". Ghi chú [không phải].")
        ])
        XCTAssertEqual(NotebookCitations.seconds("1:02:03"), 3723)
        XCTAssertNil(NotebookCitations.seconds("1:a"))
    }

    func testCitationURLRoundTrips() {
        let id = UUID()
        let target = NotebookCitations.target(NotebookCitations.url(sessionID: id, seconds: 125))
        XCTAssertEqual(target?.sessionID, id)
        XCTAssertEqual(target?.seconds, 125)
        XCTAssertNil(NotebookCitations.target(URL(string: "https://example.com")!))
    }

    func testFocusPicksLineAtOrBeforeTime() {
        XCTAssertEqual(NotebookFocus.captionIndex(for: 126, in: sprint.captions), 1)
        XCTAssertEqual(NotebookFocus.captionIndex(for: 10, in: sprint.captions), 0)
        XCTAssertEqual(NotebookFocus.captionIndex(for: 999, in: sprint.captions), 2)
    }

    // MARK: Tools

    func testToolsShareMeetingKeysAndFilterByDate() {
        let context = NotebookToolContext()
        context.update(sessions: [sprint, customer], minutes: [:], scopeStart: nil)
        let found = context.searchNotebook(["query": "ngân sách", "from": "2026-10-25"])
        XCTAssertTrue(found.contains("[M1 @ 00:30] ACME wants a lower budget"), found)
        XCTAssertFalse(found.contains("Q4"), "outside the date range")
        XCTAssertEqual(context.session(forKey: "M1")?.id, customer.id)

        let detail = context.getMeeting(["meeting": "sprint", "from_time": "02:00"])
        XCTAssertTrue(detail.contains("M2 · \"Họp sprint\""), detail)
        XCTAssertTrue(detail.contains("[M2 @ 02:05] We will send the quote"))
        XCTAssertFalse(detail.contains("Q4 is fixed"), "before from_time")

        let open = context.listActionItems(["open_only": true])
        XCTAssertTrue(open.contains("Gửi báo giá cho khách"))
        XCTAssertFalse(open.contains("Cập nhật roadmap"))
    }

    func testScopeAppliesWhenModelGivesNoStart() {
        let context = NotebookToolContext()
        context.update(sessions: [sprint, customer], minutes: [:], scopeStart: date("2026-10-25"))
        XCTAssertTrue(context.listMeetings([:]).contains("Gặp khách hàng ACME"))
        XCTAssertFalse(context.listMeetings([:]).contains("Họp sprint"))
        XCTAssertTrue(context.listMeetings(["from": "2026-10-01"]).contains("Họp sprint"))
    }

    func testFreeContextStaysSmallAndCitesLines() {
        let context = NotebookToolContext()
        context.update(sessions: [sprint, customer], minutes: [:], scopeStart: nil)
        let text = context.freeContext(question: "Ai cần làm gì về báo giá?", limit: 3_200)
        XCTAssertLessThanOrEqual(text.count, 3_220)
        XCTAssertTrue(text.contains("Việc cần làm:"))
        XCTAssertTrue(text.contains("@ 02:05]"), text)
    }

    /// Mocked provider: the agent calls search_notebook, gets cited lines, and answers
    /// with a citation the view can turn into a link.
    func testAgentLoopCallsSearchToolAndCites() async throws {
        let context = NotebookToolContext()
        context.update(sessions: [sprint, customer], minutes: [:], scopeStart: nil)
        MockAIURLProtocol.replies = [
            .init(status: 200, body: sse([
                #"{"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","function":{"name":"search_notebook","arguments":"{\"query\":\"ngân sách\",\"from\":\"2026-10-01\"}"}}]}}]}"#,
                #"{"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#, "[DONE]"])),
            .init(status: 200, body: sse([#"{"choices":[{"delta":{"content":"Ngân sách Q4 đã chốt [M2 @ 01:05], khách muốn giảm [M1 @ 00:30]."}}]}"#, "[DONE]"]))
        ]
        var answer = ""
        var used: [String] = []
        for try await event in AIAgent(model: ollama, system: "test", tools: context.tools()).run([.user("Ngân sách?")]) {
            if case .textDelta(let delta) = event { answer += delta }
            if case .toolFinished(let call, let result) = event {
                used.append(call.name)
                XCTAssertTrue(result.contains("[M2 @ 01:05] The budget for Q4 is fixed"), result)
                XCTAssertTrue(result.contains("[M1 @ 00:30] ACME wants a lower budget"), "newest meeting first")
            }
        }
        XCTAssertEqual(used, ["search_notebook"])
        let segments = NotebookCitations.segments(answer)
        XCTAssertEqual(segments.last, .text("."))
        XCTAssertEqual(context.session(forKey: "M2")?.id, sprint.id)
        XCTAssertEqual(segments.count, 5)
        let toolMessage = (MockAIURLProtocol.bodies.last?["messages"] as? [[String: Any]])?.first { $0["role"] as? String == "tool" }
        XCTAssertNotNil(toolMessage, "the tool result goes back to the model")
    }

    @MainActor func testRenderedAnswerLinksCitationsToMeetings() {
        let store = NotebookAssistantStore()
        store.context.update(sessions: [sprint], minutes: [:], scopeStart: nil)
        _ = store.context.key(for: sprint.id)
        let rendered = store.rendered("Đã chốt [M1 @ 01:05]", sessions: [sprint])
        let link = rendered.runs.compactMap(\.link).first
        XCTAssertEqual(link.flatMap(NotebookCitations.target)?.sessionID, sprint.id)
        XCTAssertTrue(String(rendered.characters).contains("Họp sprint · 01:05"))
    }
}

final class MeetingMinutesTemplateTests: XCTestCase {
    private var previousSession: URLSession!

    override func setUp() {
        super.setUp()
        previousSession = AI.urlSession
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockAIURLProtocol.self]
        AI.urlSession = URLSession(configuration: config)
        MockAIURLProtocol.replies = []
        MockAIURLProtocol.requests = []
        MockAIURLProtocol.bodies = []
    }

    override func tearDown() {
        AI.urlSession = previousSession
        super.tearDown()
    }

    private let session = MeetingSession(title: "Phỏng vấn Backend", durationSeconds: 2400, audioSource: "Micro", notes: "Ứng viên: Bình",
                                         captions: [CaptionRecord(id: UUID(), start: 12, end: 15, original: "I led the payment migration", vietnamese: "Tôi dẫn dắt việc chuyển hệ thống thanh toán")])

    func testEveryTemplateHasDecisionsRisksAndOpenQuestions() {
        for template in MeetingMinutesTemplate.allCases {
            let minutes = MeetingMinutes(template: template, summary: "Tóm tắt", sections: template.sectionTitles.map { .init(title: $0, items: []) },
                                         decisions: [], openQuestions: [], actionItems: [])
            let md = MeetingMinutesExporter.markdown(session, minutes: minutes)
            for heading in ["## Quyết định", "## Rủi ro", "## Câu hỏi còn mở"] + template.sectionTitles.map({ "## \($0)" }) {
                XCTAssertTrue(md.contains(heading), "\(template) missing \(heading)")
            }
            XCTAssertTrue(md.hasPrefix("# \(template.heading): Phỏng vấn Backend"))
        }
    }

    func testDraftSectionsAreMatchedToTemplateTitles() {
        let draft = MeetingMinutes.Draft(summary: " Ổn ", sections: [.init(title: "diem can luu y", items: ["Ít kinh nghiệm Kubernetes", " "]),
                                                                    .init(title: "Điểm mạnh của ứng viên", items: ["Dẫn dắt migration"])],
                                         decisions: ["Mời vòng 2"], risks: nil, openQuestions: ["Mức lương?"],
                                         actionItems: [.init(task: "Gửi lịch vòng 2", owner: "HR", due: "thứ Hai"), .init(task: " ")])
        let minutes = MeetingMinutes(draft: draft, template: .interview)
        XCTAssertEqual(minutes.summary, "Ổn")
        XCTAssertEqual(minutes.sections.map(\.title), MeetingMinutesTemplate.interview.sectionTitles)
        XCTAssertEqual(minutes.sections[0].items, ["Dẫn dắt migration"])
        XCTAssertEqual(minutes.sections[1].items, ["Ít kinh nghiệm Kubernetes"])
        XCTAssertEqual(minutes.sections[2].items, [])
        XCTAssertEqual(minutes.risks, [])
        XCTAssertEqual(minutes.actionItems.map(\.task), ["Gửi lịch vòng 2"])
    }

    func testGeneratorUsesMockedProviderAndTemplateSchema() async throws {
        let json = #"{"summary":"Ứng viên mạnh về thanh toán.","sections":[{"title":"Điểm mạnh của ứng viên","items":["Dẫn dắt migration"]},{"title":"Điểm cần lưu ý","items":[]},{"title":"Đề xuất bước tiếp theo","items":["Vòng 2"]}],"decisions":["Mời vòng 2"],"risks":["Có thể nhận offer khác"],"openQuestions":[],"actionItems":[{"task":"Gửi lịch vòng 2","owner":"HR"}]}"#
        let escaped = json.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        MockAIURLProtocol.replies = [.init(status: 200, body: "data: {\"choices\":[{\"delta\":{\"content\":\"\(escaped)\"}}]}\n\ndata: [DONE]\n\n")]
        let minutes = try await MeetingMinutesGenerator.generate(session, template: .interview, model: AIModelRef(connectionID: "ollama", model: "llama3.2"))
        XCTAssertEqual(minutes.template, .interview)
        XCTAssertEqual(minutes.risks, ["Có thể nhận offer khác"])
        XCTAssertEqual(minutes.actionItems.first?.owner, "HR")
        let messages = MockAIURLProtocol.bodies.first?["messages"] as? [[String: Any]] ?? []
        let prompt = messages.compactMap { $0["content"] as? String }.joined()
        XCTAssertTrue(prompt.contains("[00:12] I led the payment migration"))
        XCTAssertTrue(prompt.contains("Điểm cần lưu ý"), "template sections are requested")
    }

    func testEmailBodyHasMinutesButNoTranscript() {
        let minutes = MeetingMinutes(template: .customer, summary: "Khách cần báo giá.", sections: [], decisions: ["Giảm 5%"],
                                     risks: ["Trễ hạn"], openQuestions: [], actionItems: [.init(task: "Gửi báo giá", owner: "An", due: nil)])
        let body = MeetingMinutesExporter.emailBody(session, minutes: minutes)
        XCTAssertTrue(body.contains("QUYẾT ĐỊNH\n- Giảm 5%"))
        XCTAssertTrue(body.contains("RỦI RO\n- Trễ hạn"))
        XCTAssertTrue(body.contains("☐ Gửi báo giá (An)"))
        XCTAssertFalse(body.contains("payment migration"))
        XCTAssertTrue(MeetingMinutesExporter.emailSubject(session, minutes: minutes).hasPrefix("Biên bản làm việc với khách hàng: Phỏng vấn Backend"))
    }

    func testTemplateMinutesExportToWord() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).docx")
        defer { try? FileManager.default.removeItem(at: url) }
        let minutes = MeetingMinutes(template: .study, summary: "Học về Swift.", sections: [.init(title: "Kiến thức chính", items: ["Actor"])],
                                     decisions: [], risks: ["Thiếu thời gian"], openQuestions: [], actionItems: [])
        try MeetingMinutesExporter.write(.docx, session: session, minutes: minutes, to: url)
        let docx = try NSAttributedString(url: url, options: [:], documentAttributes: nil)
        XCTAssertTrue(docx.string.contains("Ghi chép buổi học"))
        XCTAssertTrue(docx.string.contains("Thiếu thời gian"))
    }

    func testArchiveKeepsTemplateMinutesOverLiveInsights() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/minutes.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let archive = MeetingMinutesArchive(url: url)
        let id = UUID()
        archive.saveLive(MeetingInsights(summary: "Live", decisions: [], actionItems: [], openQuestions: []), for: id)
        XCTAssertEqual(archive.minutes(for: id)?.summary, "Live")
        try archive.save(MeetingMinutes(template: .team, summary: "Mẫu", decisions: [], openQuestions: [], actionItems: []), for: id)
        archive.saveLive(MeetingInsights(summary: "Live 2", decisions: [], actionItems: [], openQuestions: []), for: id)
        XCTAssertEqual(archive.minutes(for: id)?.summary, "Mẫu")
    }

    func testReminderDueDatesFromSpokenText() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let wednesday = NotebookIndex.day("2026-10-28", calendar: calendar)!
        func due(_ text: String) -> String? {
            MeetingRemindersService.dueDate(from: text, now: wednesday, calendar: calendar).map {
                let parts = calendar.dateComponents([.year, .month, .day], from: $0)
                return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
            }
        }
        XCTAssertEqual(due("ngày mai"), "2026-10-29")
        XCTAssertEqual(due("Thứ Sáu"), "2026-10-30")
        XCTAssertEqual(due("thứ 2 tuần sau"), "2026-11-02")
        XCTAssertEqual(due("chủ nhật tuần sau"), "2026-11-08")
        XCTAssertEqual(due("tuần sau"), "2026-11-04")
        XCTAssertEqual(due("5/11"), "2026-11-05")
        XCTAssertEqual(due("1/2"), "2027-02-01")
        XCTAssertNil(due("khi nào xong"))
        XCTAssertNil(due(""))
    }
}
