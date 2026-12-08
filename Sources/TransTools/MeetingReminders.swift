import EventKit
import Foundation

/// Creates one reminder at a time in the user's default Reminders list. Callers create
/// a reminder only after the user confirmed that specific item.
@MainActor final class MeetingRemindersService {
    static let shared = MeetingRemindersService()
    private let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    /// Asks once; returns a message for the UI when access is not granted.
    func ensureAccess() async -> String? {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            return nil
        case .notDetermined:
            let granted = (try? await store.requestFullAccessToReminders()) ?? false
            return granted ? nil : "Trans Tools chưa được phép dùng Nhắc nhở."
        default:
            return "Trans Tools chưa được phép dùng Nhắc nhở. Bật trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Lời nhắc."
        }
    }

    /// Adds the reminder and returns its identifier.
    func create(title: String, notes: String, due: Date?) throws -> String {
        guard let calendar = store.defaultCalendarForNewReminders() else {
            throw NSError(domain: "MeetingReminders", code: 1, userInfo: [NSLocalizedDescriptionKey: "Chưa có danh sách Nhắc nhở mặc định."])
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.notes = notes
        reminder.calendar = calendar
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: due)
        }
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    nonisolated static func notes(for item: MeetingInsights.ActionItem, session: MeetingSession) -> String {
        var lines = ["Từ cuộc họp: \(session.title) (\(session.createdAt.formatted(date: .abbreviated, time: .shortened)))"]
        if let owner = item.owner, !owner.isEmpty { lines.append("Phụ trách: \(owner)") }
        if let due = item.due, !due.isEmpty { lines.append("Hạn ghi trong cuộc họp: \(due)") }
        lines.append("Tạo bằng Trans Tools")
        return lines.joined(separator: "\n")
    }

    /// Best-effort due date from what was said: "hôm nay", "ngày mai", "tuần sau",
    /// "thứ Năm", "chủ nhật", "25/12", "25/12/2026", or an English date. Nil when unsure.
    nonisolated static func dueDate(from text: String?, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let folded = NotebookSearch.normalize(text)
        let today = calendar.startOfDay(for: now)
        if folded.contains("hom nay") || folded == "today" { return today }
        if folded.contains("ngay mai") || folded.contains("tomorrow") { return calendar.date(byAdding: .day, value: 1, to: today) }
        if let match = folded.range(of: #"(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?"#, options: .regularExpression) {
            let parts = folded[match].split(separator: "/").compactMap { Int($0) }
            var components = calendar.dateComponents([.year], from: today)
            components.day = parts[0]
            components.month = parts[1]
            if parts.count > 2 { components.year = parts[2] < 100 ? 2000 + parts[2] : parts[2] }
            guard (1...31).contains(parts[0]), (1...12).contains(parts[1]), var date = calendar.date(from: components) else { return nil }
            if parts.count == 2, date < today, let next = calendar.date(byAdding: .year, value: 1, to: date) { date = next }
            return date
        }
        // Calendar weekdays: 1 = Sunday … 7 = Saturday.
        let weekdays: [(String, Int)] = [("chu nhat", 1), ("thu hai", 2), ("thu ba", 3), ("thu tu", 4), ("thu nam", 5), ("thu sau", 6), ("thu bay", 7),
                                         ("thu 2", 2), ("thu 3", 3), ("thu 4", 4), ("thu 5", 5), ("thu 6", 6), ("thu 7", 7), ("cn", 1),
                                         ("sunday", 1), ("monday", 2), ("tuesday", 3), ("wednesday", 4), ("thursday", 5), ("friday", 6), ("saturday", 7)]
        let words = " " + folded.replacingOccurrences(of: ",", with: " ") + " "
        if let weekday = weekdays.first(where: { words.contains(" \($0.0) ") })?.1 {
            let current = calendar.component(.weekday, from: today)
            if folded.contains("tuan sau") || folded.contains("tuan toi") || folded.contains("next week") {
                // Weeks start on Monday: that weekday in the coming calendar week.
                let sinceMonday = (current + 5) % 7
                guard let nextMonday = calendar.date(byAdding: .day, value: 7 - sinceMonday, to: today) else { return nil }
                return calendar.date(byAdding: .day, value: (weekday + 5) % 7, to: nextMonday)
            }
            let ahead = (weekday - current + 7) % 7
            return calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today)
        }
        if folded.contains("tuan sau") || folded.contains("tuan toi") || folded.contains("next week") {
            return calendar.date(byAdding: .day, value: 7, to: today)
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let found = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date {
            return calendar.startOfDay(for: found)
        }
        return nil
    }
}
