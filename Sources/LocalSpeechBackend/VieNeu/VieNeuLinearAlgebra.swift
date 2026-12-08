import Accelerate
import Foundation

/// Row-major Float projections for VieNeu. No Accelerate-specific integer types cross the module boundary.
enum VieNeuLinearAlgebra {
    static func multiply(_ matrix: [Float], offset: Int = 0, rows: Int, columns: Int, vector: [Float]) throws -> [Float] {
        let product = rows.multipliedReportingOverflow(by: columns)
        let end = offset.addingReportingOverflow(product.partialValue)
        guard rows >= 0, columns >= 0, offset >= 0, !product.overflow, !end.overflow,
              end.partialValue <= matrix.count, offset <= matrix.count, vector.count >= columns,
              rows <= 1_000_000,
              let m = __LAPACK_int(exactly: rows), let n = __LAPACK_int(exactly: columns) else {
            throw vieNeuError("Kích thước phép chiếu VieNeu không hợp lệ.")
        }
        guard rows > 0 else { return [] }
        var output = [Float](repeating: 0,count: rows)
        guard columns > 0 else { return output }
        matrix.withUnsafeBufferPointer { a in vector.withUnsafeBufferPointer { x in output.withUnsafeMutableBufferPointer { y in
            cblas_sgemv(CblasRowMajor,CblasNoTrans,m,n,1,a.baseAddress!+offset,n,x.baseAddress!,1,0,y.baseAddress!,1)
        } } }
        return output
    }
}
