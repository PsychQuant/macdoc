#if canImport(XCTest)
import Darwin
import XCTest

/// macdoc#348: these tests used to compare wall-clock time with a fixed number
/// of seconds, so they failed whenever the machine was busy. The helpers below
/// measure CPU time of the calling thread (time spent waiting for a core does
/// not count) and compare two input lengths, so a slower machine or core
/// changes both sides alike.

/// How much longer the large input is than the small one.
private let linearGrowthFactor = 4
/// Linear work takes about 4 times as long on the 4 times longer input,
/// quadratic work about 16 times. Measured with every core busy, the linear
/// paths stay between 3.1 and 4.6. The limit sits well below 16 because a
/// regression usually adds quadratic work on top of the linear part.
private let maximumTimeRatio = 7.0

/// CPU seconds the calling thread spends in `body`.
func threadCPUSeconds(_ body: () throws -> Void) rethrows -> Double {
    let started = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try body()
    return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - started) / 1_000_000_000
}

/// Why the two times do not look linear, or nil when they do.
func growthFailure(small: Double, large: Double) -> String? {
    guard small > 0 else {
        return "較短輸入的 CPU 時間量不到（\(small) 秒），無法比較；請加大輸入"
    }
    let ratio = large / small
    guard ratio >= maximumTimeRatio else { return nil }
    return "輸入長 \(linearGrowthFactor) 倍，CPU 時間變成 \(ratio) 倍"
        + "（\(small) 秒 → \(large) 秒）；線性約 4 倍，平方約 16 倍，上限 \(maximumTimeRatio) 倍"
}

/// Fails when `run` grows clearly faster than its input. `run` is called on
/// inputs built for `largeSize` and a quarter of it; building the inputs is not
/// timed. Returns the large input and its last output for further assertions.
///
/// The shortest time per length is kept, since interruptions and slower cores
/// only ever add time. Rounds alternate between the lengths; when three rounds
/// do not look linear, two more let a disturbed measurement settle.
/// Quadratic work stays quadratic however often it is measured, so a failing
/// result is final once the rounds have used `cpuBudget` seconds of CPU time.
/// A linear round takes at most 0.35 seconds here (four times that on a slow
/// core), so the budget only shortens real failures. When the small input alone
/// uses up the budget, the large one would take minutes: the small input and a
/// quarter of it are compared instead, and the small input is returned.
@discardableResult
func assertRoughlyLinear<Input, Output>(
    largeSize: Int,
    input makeInput: (Int) -> Input,
    cpuBudget: Double = 3,
    file: StaticString = #filePath,
    line: UInt = #line,
    run: (Input) throws -> Output
) rethrows -> (input: Input, output: Output) {
    let smallInput = makeInput(largeSize / linearGrowthFactor)
    let largeInput = makeInput(largeSize)
    let smallerInput = makeInput(largeSize / linearGrowthFactor / linearGrowthFactor)
    var output = try run(smallerInput)  // warm-up, not timed
    let firstSmall = try threadCPUSeconds { output = try run(smallInput) }
    if firstSmall >= cpuBudget {
        let smaller = try threadCPUSeconds { _ = try run(smallerInput) }
        if let failure = growthFailure(small: smaller, large: firstSmall) {
            XCTFail(failure, file: file, line: line)
            return (smallInput, output)
        }
    }

    var small = Double.infinity
    var large = Double.infinity
    var spent = 0.0

    for round in 1...5 {
        let smallTime = try threadCPUSeconds { _ = try run(smallInput) }
        let largeTime = try threadCPUSeconds { output = try run(largeInput) }
        small = min(small, smallTime)
        large = min(large, largeTime)
        spent += smallTime + largeTime
        let looksLinear = growthFailure(small: small, large: large) == nil
        if looksLinear ? round >= 3 : spent >= cpuBudget { break }
    }

    if let failure = growthFailure(small: small, large: large) {
        XCTFail(failure, file: file, line: line)
    }
    return (largeInput, output)
}
#endif
