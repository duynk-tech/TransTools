import XCTest
@testable import LocalSpeechBackend

final class VieNeuLinearAlgebraTests: XCTestCase {
    func testRectangularAndOffsetProjection() throws {
        let output = try VieNeuLinearAlgebra.multiply([999,1,2,3,-4,5,-6],offset:1,rows:2,columns:3,vector:[2,-1,0.5])
        XCTAssertEqual(output,[1.5,-16])
    }
    func testSpeakerProjectionMatchesReference() throws {
        let rows = 768, columns = 192
        let matrix = (0..<(rows*columns)).map { Float(($0%23)-11)*0.013 }
        let vector = (0..<columns).map { Float(($0%17)-8)*0.021 }
        let result = try VieNeuLinearAlgebra.multiply(matrix,rows:rows,columns:columns,vector:vector)
        for r in 0..<rows {
            let expected = (0..<columns).reduce(0.0) { $0 + Double(matrix[r*columns+$1])*Double(vector[$1]) }
            XCTAssertEqual(Double(result[r]),expected,accuracy:1e-4 + abs(expected)*1e-4)
        }
    }
    func testEmptyAndInvalidDimensionsNeverReachBLAS() throws {
        XCTAssertEqual(try VieNeuLinearAlgebra.multiply([],rows:0,columns:0,vector:[]),[])
        XCTAssertEqual(try VieNeuLinearAlgebra.multiply([],rows:3,columns:0,vector:[]),[0,0,0])
        XCTAssertThrowsError(try VieNeuLinearAlgebra.multiply([],rows:-1,columns:1,vector:[]))
        XCTAssertThrowsError(try VieNeuLinearAlgebra.multiply([1],offset:2,rows:1,columns:1,vector:[1]))
        XCTAssertThrowsError(try VieNeuLinearAlgebra.multiply([1],rows:1,columns:2,vector:[1,2]))
        XCTAssertThrowsError(try VieNeuLinearAlgebra.multiply([1,2],rows:1,columns:2,vector:[1]))
        XCTAssertThrowsError(try VieNeuLinearAlgebra.multiply([],rows:Int.max,columns:Int.max,vector:[]))
    }
}
