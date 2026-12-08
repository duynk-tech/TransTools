import XCTest
@testable import MacTools
@testable import SharedCore

@MainActor
final class FinderActionsTests: XCTestCase {
    func testOnlyFinderLinksAreHandled() {
        XCTAssertFalse(FinderActions.handle(URL(string: "https://example.com/finder?action=terminal&path=/tmp")!))
        XCTAssertFalse(FinderActions.handle(URL(string: "mactools://other?action=terminal&path=/tmp")!))
        XCTAssertFalse(FinderActions.handle(URL(string: "mactools://finder?path=/tmp")!), "no action")
    }

    func testMissingPathsDoNothing() {
        // Paths that do not exist are dropped before any action runs.
        XCTAssertTrue(FinderActions.handle(URL(string: "mactools://finder?action=terminal&path=/no/such/folder-\(UUID().uuidString)")!))
    }
}
