#if canImport(XCTest)
import Foundation
import XCTest

/// macdoc#348: proves the growth check itself. The timing tests that use it only
/// mean something if quadratic work still fails and waiting for the CPU does not.
final class LinearTimeAssertionTests: XCTestCase {
    func testGrowthVerdict() {
        XCTAssertNil(growthFailure(small: 1.0, large: 4.2))
        XCTAssertNil(growthFailure(small: 1.0, large: 6.9))
        XCTAssertNotNil(growthFailure(small: 1.0, large: 7.0))
        XCTAssertNotNil(growthFailure(small: 1.0, large: 15.8))
    }

    func testUnmeasurablySmallTimeFailsInsteadOfDividingByZero() throws {
        XCTAssertTrue(try XCTUnwrap(growthFailure(small: 0, large: 1)).contains("量不到"))
        XCTAssertTrue(try XCTUnwrap(growthFailure(small: 0, large: 0)).contains("量不到"))
    }

    func testLinearWorkPasses() {
        let result = assertRoughlyLinear(largeSize: 4_000, input: { $0 }) { size in
            spin(size * 500)
        }
        XCTAssertEqual(result.input, 4_000)
        XCTAssertEqual(result.output, 2_000_000)
    }

    func testQuadraticWorkFails() {
        XCTExpectFailure("平方成長的工作必須被判定為失敗") {
            _ = assertRoughlyLinear(largeSize: 4_000, input: { $0 }) { size in
                spin(size * size)
            }
        }
    }

    func testWaitingDoesNotCountAsCPUTime() {
        let seconds = threadCPUSeconds { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertLessThan(seconds, 0.1)
    }

    @inline(never)
    private func spin(_ steps: Int) -> Int {
        var done = 0
        while done < steps { done += 1 }
        return done
    }
}
#endif
