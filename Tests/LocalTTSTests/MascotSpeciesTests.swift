import XCTest
@testable import TransTools

final class MascotSpeciesTests: XCTestCase {
    func testDrawnSpeciesComeFromTheStyleSetting() {
        XCTAssertEqual(MascotSpecies.drawn("jelly"), .glassJelly)
        XCTAssertEqual(MascotSpecies.drawn("parrot"), .rioParrot)
        XCTAssertEqual(MascotSpecies.drawn("fox"), .fox)
        // A removed character falls back to Chip Chip.
        XCTAssertNil(MascotSpecies.drawn("woofo"))
        // Chip Chip's illustration and Pixel Art are not drawn in code.
        XCTAssertNil(MascotSpecies.drawn("sprite"))
        XCTAssertNil(MascotSpecies.drawn("pixel"))
        XCTAssertNil(MascotSpecies.drawn(nil))
    }

    func testEachSpeciesHasItsOwnDefaultName() {
        let names = MascotSpecies.allCases.map(\.defaultName)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertEqual(MascotSpecies.chipChip.defaultName, "Chip Chip")
    }

    func testBlinkKeepsEyesOpenAtTheStartOfABurst() {
        let frame = CritterFrame(t: 0, pose: CritterPose(), scale: 1)
        XCTAssertEqual(frame.eyeOpenness(), 1)
        XCTAssertEqual(CritterFrame(t: 0, pose: CritterPose(sleeping: true), scale: 1).eyeOpenness(), 0)
    }
}
