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

    /// Slow work must be reported after the first round that used up the CPU
    /// budget, not measured again and again. Cubic work puts the budget a factor
    /// of 8 away from both lengths, so a busy machine cannot blur the count.
    func testExpensiveWorkFailsAfterOneLargeRun() {
        let largeSteps = 400 * 400 * 400 / 4
        let budget = threadCPUSeconds { _ = spin(largeSteps) } / 8
        XCTAssertEqual(largeRunsOfFailingCubicWork(cpuBudget: budget), 1)
    }

    /// When the shorter input alone uses up the budget, the longer one would
    /// take many times as long; the shorter lengths already show the growth.
    func testVeryExpensiveWorkFailsWithoutAnyLargeRun() {
        XCTAssertEqual(largeRunsOfFailingCubicWork(cpuBudget: 0), 0)
    }

    private func largeRunsOfFailingCubicWork(cpuBudget: Double) -> Int {
        var largeRuns = 0
        XCTExpectFailure("成長過快的工作必須被判定為失敗") {
            _ = assertRoughlyLinear(largeSize: 400, input: { $0 }, cpuBudget: cpuBudget) { size in
                if size == 400 { largeRuns += 1 }
                return spin(size * size * size / 4)
            }
        }
        return largeRuns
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
