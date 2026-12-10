import XCTest
@testable import TransTools

final class MascotWordQuizTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testPicksTheLongestOverdueWordFirst() {
        let later = VocabularyItem(word: "later", meaning: "sau", dueAt: now.addingTimeInterval(-60))
        let oldest = VocabularyItem(word: "oldest", meaning: "cũ nhất", dueAt: now.addingTimeInterval(-86_400))
        let future = VocabularyItem(word: "future", meaning: "tương lai", dueAt: now.addingTimeInterval(86_400))
        XCTAssertEqual(MascotWordQuizRules.pick(from: [later, future, oldest], now: now)?.word, "oldest")
    }

    func testFallsBackToTheLeastRecentlyReviewedAndSkipsMastered() {
        var a = VocabularyItem(word: "a", meaning: "a", dueAt: now.addingTimeInterval(3600))
        a.lastReviewedAt = now.addingTimeInterval(-100)
        var b = VocabularyItem(word: "b", meaning: "b", dueAt: now.addingTimeInterval(3600))
        b.lastReviewedAt = now.addingTimeInterval(-10_000)
        let mastered = VocabularyItem(word: "m", meaning: "m", isMastered: true)
        XCTAssertEqual(MascotWordQuizRules.pick(from: [a, b, mastered], now: now)?.word, "b")
        XCTAssertNil(MascotWordQuizRules.pick(from: [mastered], now: now))
    }

    func testWaitsForTheChosenInterval() {
        XCTAssertTrue(MascotWordQuizRules.isTime(lastShown: nil, minutes: 30, now: now))
        XCTAssertFalse(MascotWordQuizRules.isTime(lastShown: now.addingTimeInterval(-29 * 60), minutes: 30, now: now))
        XCTAssertTrue(MascotWordQuizRules.isTime(lastShown: now.addingTimeInterval(-30 * 60), minutes: 30, now: now))
    }

    func testStreakCountsDaysInARow() {
        let calendar = Calendar(identifier: .gregorian)
        let day: TimeInterval = 86_400
        XCTAssertEqual(MascotWordQuizRules.nextStreak(current: 0, lastDay: nil, now: now, calendar: calendar), 1)
        XCTAssertEqual(MascotWordQuizRules.nextStreak(current: 3, lastDay: now, now: now, calendar: calendar), 3)
        XCTAssertEqual(MascotWordQuizRules.nextStreak(current: 3, lastDay: now.addingTimeInterval(-day), now: now, calendar: calendar), 4)
        XCTAssertEqual(MascotWordQuizRules.nextStreak(current: 3, lastDay: now.addingTimeInterval(-3 * day), now: now, calendar: calendar), 1)
    }
}
