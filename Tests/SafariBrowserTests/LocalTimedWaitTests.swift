import XCTest
@testable import SafariBrowser

final class LocalTimedWaitTests: XCTestCase {
    // spectra-scenario: wait / Local fixed-duration waits / Local fixed-duration waits
    func testOnlyPlainValidUntaggedWaitsQualify() {
        func duration(_ args: [String], cmd: String = "wait", target: [String] = [], tracing: Bool = false) -> UInt64? {
            SubprocessStepDispatcher.localWait(cmd: cmd, args: args, sharedTargetArgs: target, tracing: tracing)
        }
        XCTAssertEqual(duration(["0"]), 0)
        XCTAssertEqual(duration(["0012"]), 12_000_000)
        XCTAssertNil(duration(["0"], cmd: "wait --js"))
        XCTAssertNil(duration(["0"], cmd: "js"))
        XCTAssertNil(duration(["0"], target: ["--profile", "Work"]))
        XCTAssertNil(duration(["0"], tracing: true))
        for args in [[], [""], ["-1"], ["--", "0"], ["--help"], ["0", "--window", "1"],
                     ["--jitter", "cauchy"], ["--for-url", "x"], ["--js", "true"],
                     ["12.5"], ["0", "1"], [String(Int.max)], [String(UInt64.max)]] {
            XCTAssertNil(duration(args), "\(args)")
        }
    }

    func testWaitReturnsEmptyAndCancellationStopsIt() async throws {
        let result = try await SubprocessStepDispatcher().dispatch(cmd: "wait", args: ["0"], sharedTargetArgs: [])
        XCTAssertEqual(result, "")
        let task = Task {
            try await SubprocessStepDispatcher().dispatch(cmd: "wait", args: ["5000"], sharedTargetArgs: [])
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled wait finished")
        } catch is CancellationError {}
    }
}
