import Security
import XCTest
@testable import SafariBrowser

/// #402: `setup --check` answers for the process macOS holds responsible, so it says how it was started.
final class ProcessOriginTests: XCTestCase {
    // spectra-scenario: blocking-dialog-probe / setup --check says which process it checked / a run from a terminal
    func testTheReportNamesTheBuildAndTheProcessesThatStartedIt() {
        let table: [pid_t: ProcessOrigin.Process] = [
            40: .init(id: 40, name: "safari-browser", parent: 30), 30: .init(id: 30, name: "zsh", parent: 20),
            20: .init(id: 20, name: "Terminal\u{1B}[2J", parent: 1), 1: .init(id: 1, name: "launchd", parent: 0),
        ]
        let chain = ProcessOrigin.chain(from: 40) { table[$0] }
        XCTAssertEqual(chain.map(\.id), [40, 30, 20, 1])
        let signed = ProcessOrigin.report(signature: .init(identifier: "org.example.sb", team: "ABCDE12345", isAdHoc: false, codeHash: "00ff"), chain: chain)
        XCTAssertTrue(signed.contains("team ABCDE12345, identifier org.example.sb, code hash 00ff"), signed)
        XCTAssertTrue(signed.contains("safari-browser (40) — this process\n  zsh (30)\n  Terminal"), signed)
        XCTAssertTrue(signed.contains("launchd (1)") && !signed.contains("does not tell"), signed)
        XCTAssertFalse(signed.contains("\u{1B}"), "a process chooses its name")
        let adHoc = ProcessOrigin.report(signature: .init(identifier: "x", team: nil, isAdHoc: true, codeHash: "0a"), chain: chain)
        XCTAssertTrue(adHoc.contains("ad hoc, code hash 0a"), adHoc)
    }

    // spectra-scenario: blocking-dialog-probe / setup --check says which process it checked / a process that cannot be read
    func testAChainThatEndsEarlySaysSoAndALoopEnds() {
        let cut = ProcessOrigin.chain(from: 40) { $0 == 40 ? .init(id: 40, name: "a", parent: 30) : nil }
        let report = ProcessOrigin.report(signature: nil, chain: cut)
        XCTAssertTrue(report.contains("  a (40) — this process\n  … macOS does not tell the rest"), report)
        XCTAssertTrue(report.contains("none that could be read"), report)
        XCTAssertEqual(ProcessOrigin.chain(from: 2) { .init(id: $0, name: "a", parent: $0 == 2 ? 3 : 2) }.count, 2)
        XCTAssertEqual(ProcessOrigin.chain(from: 100) { .init(id: $0, name: "a", parent: $0 + 1) }.count, 32)
    }

    // spectra-scenario: blocking-dialog-probe / setup --check says which process it checked / a starter that has ended
    func testAStarterThatHasEndedIsNotMissedSilently() {
        func report(_ ids: [(pid_t, pid_t)]) -> String {
            ProcessOrigin.report(signature: nil, chain: ids.map { .init(id: $0.0, name: "p\($0.0)", parent: $0.1) })
        }
        XCTAssertTrue(report([(40, 1), (1, 0)]).contains("  p1 (1)\n  … launchd takes over a process whose starter has ended"))
        XCTAssertFalse(report([(40, 30), (30, 1), (1, 0)]).contains("starter"))
    }

    /// `setup --check` reads two permissions and asks for none, so the command itself can run here.
    func testTheCommandPrintsTheReport() throws {
        let process = Process(), output = Pipe()
        process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser")
        process.arguments = ["setup", "--check"]
        process.standardOutput = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertTrue(text.contains("Signature of this binary:") && text.contains("safari-browser (\(process.processIdentifier)) — this process"), text)
        XCTAssertTrue(text.contains("(\(getpid()))"), "this test started it: \(text)")
        let program = SetupCommand.resolvedBinaryPath(executableURL: process.executableURL, argv0: nil)
        XCTAssertTrue(text.contains("This program:\n  \(program)\n"), "\(program) is not in \(text)")
    }

    /// Of two real files: one that Apple signed, and the program as `swift build` leaves it, signed ad hoc by the linker.
    func testTheSignatureOfAFileIsRead() throws {
        func signature(_ url: URL) throws -> ProcessOrigin.Signature {
            var code: SecStaticCode?
            XCTAssertEqual(SecStaticCodeCreateWithPath(url as CFURL, [], &code), errSecSuccess)
            return try XCTUnwrap(ProcessOrigin.signature(of: XCTUnwrap(code)))
        }
        let apple = try signature(URL(fileURLWithPath: "/bin/ls"))
        XCTAssertEqual(apple.identifier, "com.apple.ls"); XCTAssertFalse(apple.isAdHoc)
        let built = try signature(Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appendingPathComponent("safari-browser"))
        XCTAssertTrue(built.isAdHoc); XCTAssertNil(built.team); XCTAssertEqual(built.identifier?.hasSuffix("safari-browser"), true, "\(built)")
    }

    func testThisProcessAndTheOneThatStartedItAreRead() throws {
        let chain = ProcessOrigin.chain()
        XCTAssertEqual(chain.first?.id, getpid())
        XCTAssertEqual(chain.dropFirst().first?.id, getppid())
        XCTAssertFalse(try XCTUnwrap(chain.first).name.isEmpty)
        XCTAssertFalse(try XCTUnwrap(ProcessOrigin.signature()?.codeHash).isEmpty)
    }
}
