import Foundation
import XCTest
@testable import TransTools
@testable import SharedCore

final class SystemIdleImpactTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SystemIdleImpactTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try super.tearDownWithError()
    }

    func testConservingPolicyRespondsToEcoLowPowerAndThermalStates() {
        XCTAssertFalse(AppPerformancePolicy.isConserving(ecoMode: false, lowPowerMode: false, thermalState: .nominal))
        XCTAssertFalse(AppPerformancePolicy.isConserving(ecoMode: false, lowPowerMode: false, thermalState: .fair))
        XCTAssertTrue(AppPerformancePolicy.isConserving(ecoMode: true, lowPowerMode: false, thermalState: .nominal))
        XCTAssertTrue(AppPerformancePolicy.isConserving(ecoMode: false, lowPowerMode: true, thermalState: .nominal))
        XCTAssertTrue(AppPerformancePolicy.isConserving(ecoMode: false, lowPowerMode: false, thermalState: .serious))
        XCTAssertTrue(AppPerformancePolicy.isConserving(ecoMode: false, lowPowerMode: false, thermalState: .critical))
    }

    func testTabsToRetainShrinksToActiveInEcoMode() {
        let visited: Set<Int> = [0, 1, 3, 5, 6]

        let normalAfterSwitch = AppPerformancePolicy.tabsToRetain(visited: visited, activeTab: 4, ecoMode: false)
        XCTAssertEqual(normalAfterSwitch, visited)

        // Eco mode drops every inactive tab
        let ecoRetained = AppPerformancePolicy.tabsToRetain(visited: visited, activeTab: 3, ecoMode: true)
        XCTAssertEqual(ecoRetained, [3])
    }

    func testDashboardOpensOnlyOnTheFirstLaunchAfterInstall() throws {
        let suite = "TransToolsFirstLaunchTest_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(AppReopenPolicy.consumeFirstLaunch(defaults: defaults))
        XCTAssertFalse(AppReopenPolicy.consumeFirstLaunch(defaults: defaults))

        let upgradeSuite = "TransToolsUpgradeTest_\(UUID().uuidString)"
        let upgraded = try XCTUnwrap(UserDefaults(suiteName: upgradeSuite))
        defer { upgraded.removePersistentDomain(forName: upgradeSuite) }
        upgraded.set(true, forKey: "TransTools_NotesEdgeEnabled")
        XCTAssertFalse(AppReopenPolicy.consumeFirstLaunch(defaults: upgraded))
    }
}
