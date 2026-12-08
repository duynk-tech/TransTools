import XCTest
@testable import MacTools
@testable import SharedCore
@testable import SharedCore

final class TemperatureSensorsTests: XCTestCase {
    func testBatteryIsAveragedAndChipIsTheHottestDie() {
        let reading = TemperatureSensors.summarize([
            ("gas gauge battery", 29.0), ("gas gauge battery", 29.4),
            ("PMU tdie1", 59.43), ("PMU2 tdie3", 51.1), ("PMU tdev4", -1.2), ("NAND CH0 temp", 37)
        ])
        XCTAssertEqual(reading.batteryC, 29.2)
        XCTAssertEqual(reading.chipC, 59.4)
    }

    func testMissingOrUnusedSensorsGiveNoNumber() {
        XCTAssertEqual(TemperatureSensors.summarize([]), .init(batteryC: nil, chipC: nil))
        XCTAssertEqual(TemperatureSensors.summarize([("PMU tdie5", -1.4), ("gas gauge battery", 0)]), .init(batteryC: nil, chipC: nil))
    }

    func testReadingSensorsNeverCrashes() {
        _ = TemperatureSensors.read()
    }
}
