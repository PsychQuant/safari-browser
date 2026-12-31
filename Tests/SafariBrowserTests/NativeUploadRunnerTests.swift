import Foundation
import XCTest
@testable import SafariBrowser

final class NativeUploadRunnerTests: XCTestCase {
    // spectra-scenario: document-targeting / The list of processes while a script runs / the worker of an upload
    /// The error of the worker becomes the one of a script, with its number at the end, and its times are counted.
    func testTheErrorOfTheWorkerKeepsItsNumber() async throws {
        let program = try NativeUploadRun.file(named: "worker", """
        #!/bin/sh
        [ "$1" = __native-upload ] && [ $# = 2 ] || exit 9
        [ "$(base64 -D | grep -c 'token=SECRET')" = 1 ] || exit 8
        printf '[safari-browser timing] {"schemaVersion":1,"requestID":"12345678-1234-1234-1234-123456789abc","processID":%s,"status":"error","totalNanoseconds":12,"spans":[{"id":1,"phase":"ax.inspect","durationNanoseconds":10,"outcome":"ok"}],"droppedSpans":0}\\n' "$$" >&2
        echo 'Error: execution error: SB_TAB_GONE (9003)' >&2
        exit 1
        """)
        defer { try? FileManager.default.removeItem(at: program.deletingLastPathComponent()) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)
        let collector = PerformanceTrace.Collector()
        let request = NativeUploadRequest(selector: "#f", path: "/a", fileSize: 1, modificationTimeMilliseconds: 1, clipboardChangeCount: 1, timeout: 60, nonce: "n", windowID: 1, deadlineUptime: 1,
                                          targetConstraint: .init(flag: nil, pattern: nil, address: "x?token=SECRET", isCut: false))
        do {
            try await PerformanceTrace.$context.withValue(.init(collector: collector, parentID: nil)) { try await NativeUploadRunner.run(request, program: program.path) }
            XCTFail("the worker failed")
        } catch SafariBrowserError.appleScriptFailed(let message) {
            XCTAssertEqual(SafariBridge.appleScriptErrorCode(in: message), 9003, message)
        }
        XCTAssertEqual(collector.finish(status: .error)?.spans.filter { $0.phase == .axInspect }.count, 1)
    }

    func testOwnWorkerTraceIsImportedWithoutChangingFailure() async throws {
        let collector = PerformanceTrace.Collector()
        let body = #"""
        printf '[safari-browser timing] {"schemaVersion":1,"requestID":"12345678-1234-1234-1234-123456789abc","processID":%s,"status":"error","totalNanoseconds":12,"spans":[{"id":1,"phase":"ax.inspect","durationNanoseconds":10,"outcome":"ok"}],"droppedSpans":0}\n' "$$" >&2
        printf 'Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)\n' >&2
        exit 1
        """#
        do {
            _ = try await PerformanceTrace.$context.withValue(.init(collector: collector, parentID: nil)) {
                try await SafariBridge.runShell("/bin/sh", ["-c", body], timeout: 3, importOwnTiming: true)
            }
            XCTFail("must retain failure")
        } catch SafariBrowserError.subprocessFailed(_, let message) {
            XCTAssertEqual(message, "Error: execution error: SB_UPLOAD_INPUT_NOT_FOUND (-2700)")
        }
        let result = try XCTUnwrap(collector.finish(status: .error))
        XCTAssertEqual(result.spans.filter { $0.phase == .axInspect }.count, 1)
    }
    func testUntrustedTraceLinesRemainDiagnosticText() throws {
        let collector = PerformanceTrace.Collector()
        let summary = PerformanceTrace.Summary(schemaVersion: 1, requestID: UUID().uuidString,
            processID: 42, status: .ok, totalNanoseconds: 1, spans: [], droppedSpans: 0)
        let line = String(decoding: try XCTUnwrap(PerformanceTrace.line(summary)), as: UTF8.self)
        for raw in [line, PerformanceTrace.prefix + "not-json\n", line.replacingOccurrences(of: "schemaVersion\":1", with: "schemaVersion\":9")] {
            let remaining = PerformanceTrace.$context.withValue(.init(collector: collector, parentID: nil)) {
                PerformanceTrace.consumingOwnSummaryLines(from: raw, processID: 99)
            }
            XCTAssertEqual(remaining, raw)
        }
        XCTAssertEqual(collector.finish(status: .ok)?.spans.count, 0)
    }

}
