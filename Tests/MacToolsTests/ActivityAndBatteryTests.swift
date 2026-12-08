import XCTest
@testable import MacTools
@testable import SharedCore

final class BatteryTemperatureTests: XCTestCase {
    func testReadsRealTemperatureOrNothing() {
        XCTAssertEqual(MacUtilitiesManager.batteryTemperature(fromIORegistry: #""Temperature" = 3050"#), 30.5)
        XCTAssertEqual(MacUtilitiesManager.batteryTemperature(fromIORegistry: #""BatteryData" = {"Temperature"=2987,"Voltage"=12000}"#), 29.9)
        // macOS 26+ on Apple silicon: no "Temperature", the averages stay at 0.
        XCTAssertNil(MacUtilitiesManager.batteryTemperature(fromIORegistry: #""AverageBattVirtualTemp"=0 "AverageBattSkinTemp"=0"#))
        XCTAssertNil(MacUtilitiesManager.batteryTemperature(fromIORegistry: #""Temperature" = 99999"#), "implausible values are ignored")
        XCTAssertNil(MacUtilitiesManager.batteryTemperature(fromIORegistry: ""))
        XCTAssertEqual(MacUtilitiesManager.batteryTemperature(fromIORegistry: #""VirtualTemperature" = 3112"#), 31.1)
    }

    func testThermalStatusNamesEveryState() {
        XCTAssertEqual(ThermalStatus(.nominal).title, "Mát")
        XCTAssertEqual(ThermalStatus(.fair).title, "Ấm")
        XCTAssertEqual(ThermalStatus(.serious).title, "Nóng")
        XCTAssertEqual(ThermalStatus(.critical).title, "Rất nóng")
    }
}

@MainActor
final class ActivityLogTests: XCTestCase {
    private var savedStore: ActivityLogStore!
    private var savedActivity: [MacOperationRecord] = []
    private var folder: URL!

    override func setUp() async throws {
        let manager = MacUtilitiesManager.shared
        savedStore = manager.activityStore
        savedActivity = manager.activity
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ActivityLogTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        manager.activityStore = ActivityLogStore(url: folder.appendingPathComponent("activity.json"))
        manager.activity = []
    }

    override func tearDown() async throws {
        MacUtilitiesManager.shared.activityStore = savedStore
        MacUtilitiesManager.shared.activity = savedActivity
        try? FileManager.default.removeItem(at: folder)
    }

    func testStatusMessagesAreNotActivity() {
        let manager = MacUtilitiesManager.shared
        manager.notify("Finder: Đang chọn 3 mục")
        manager.notify("Đã chọn thư mục: /tmp")
        XCTAssertTrue(manager.activity.isEmpty)
    }

    func testRecordsAreSavedAndPruned() {
        let manager = MacUtilitiesManager.shared
        manager.recordOperation(.compress, title: "Nén", urls: [folder])
        XCTAssertEqual(ActivityLogStore(url: folder.appendingPathComponent("activity.json")).load().first?.kind, .compress)

        let old = MacOperationRecord(kind: .pdf, title: "cũ", date: Date().addingTimeInterval(-40 * 86_400), count: 1, paths: [])
        let many = (0..<250).map { MacOperationRecord(kind: .image, title: "\($0)", count: 1, paths: []) }
        let pruned = ActivityLogStore.pruned(many + [old])
        XCTAssertEqual(pruned.count, ActivityLogStore.maxRecords)
        XCTAssertFalse(pruned.contains { $0.title == "cũ" }, "older than 30 days is dropped")
    }

    func testRenameCanBeUndoneFromItsActivityRow() throws {
        let manager = MacUtilitiesManager.shared
        let files = ["a.txt", "b.txt"].map { folder.appendingPathComponent($0) }
        for file in files { try Data("x".utf8).write(to: file) }
        let saved = (manager.renameFiles, manager.renameMode, manager.renamePattern, manager.renameCaseStyle, manager.renameCustomExtension)
        defer {
            manager.renameFiles = saved.0
            manager.renameMode = saved.1
            manager.renamePattern = saved.2
            manager.renameCaseStyle = saved.3
            manager.renameCustomExtension = saved.4
        }
        manager.renameFiles = files
        manager.renameMode = .pattern
        manager.renamePattern = "moi_{###}"
        manager.renameCaseStyle = .keep
        manager.renameCustomExtension = ""
        manager.applyBatchRename()

        let record = try XCTUnwrap(manager.activity.first)
        XCTAssertEqual(record.kind, .rename)
        XCTAssertEqual(record.count, 2)
        XCTAssertTrue(record.existingURLs.allSatisfy { $0.lastPathComponent.hasPrefix("moi_") })
        XCTAssertTrue(manager.canUndo(record))

        manager.undo(record)
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "original names are back")
        XCTAssertTrue(manager.activity.first?.undone ?? false)
        XCTAssertFalse(manager.canUndo(manager.activity[0]))
    }
}

final class BatteryHealthTests: XCTestCase {
    private let macOS27Registry = #"""
      "CycleCount" = 325
      "DesignCycleCount9C" = 1000
      "BatteryData" = {"FullChargeCapacity"=5071,"NominalChargeCapacity"=5221,"DesignCapacity"=6075,"MaxCapacity"=100}
      "MaxCapacity" = 100
    """#

    func testDerivesWearFromRegistryWhenProfilerMissing() {
        let health = MacUtilitiesManager.batteryHealth(fromIORegistry: macOS27Registry, profilerJSON: nil)
        XCTAssertEqual(health.designCapacityMAh, 6075)
        XCTAssertEqual(health.fullChargeCapacityMAh, 5221, "Nominal capacity, not the percent-style MaxCapacity")
        XCTAssertEqual(health.maxCapacityPercent, 86)
        XCTAssertEqual(health.cycleCount, 325)
        XCTAssertEqual(health.designCycleCount, 1000)
        XCTAssertEqual(health.condition, "Tốt")
    }

    func testPrefersApplesMaximumCapacity() {
        let json = #"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_cycle_count":326,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"87%"}}]}"#
        let health = MacUtilitiesManager.batteryHealth(fromIORegistry: macOS27Registry, profilerJSON: Data(json.utf8))
        XCTAssertEqual(health.maxCapacityPercent, 87)
        XCTAssertEqual(health.cycleCount, 326)
    }

    func testFlagsWornBatteries() {
        let json = #"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health":"Service Recommended","sppower_battery_health_maximum_capacity":"74%"}}]}"#
        XCTAssertEqual(MacUtilitiesManager.batteryHealth(fromIORegistry: "", profilerJSON: Data(json.utf8)).condition, "Nên thay pin")
        let worn = #""AppleRawMaxCapacity" = 4200 "DesignCapacity" = 6075"#
        let health = MacUtilitiesManager.batteryHealth(fromIORegistry: worn, profilerJSON: nil)
        XCTAssertEqual(health.maxCapacityPercent, 69)
        XCTAssertEqual(health.condition, "Nên thay pin (<80%)")
    }
}
