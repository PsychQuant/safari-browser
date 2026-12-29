import XCTest
@testable import SafariBrowser

final class SafariBridgeTimeoutTests: XCTestCase {

    func testRunShellReturnsOutputWhenUnderTimeout() async throws {
        let result = try await SafariBridge.runShell(
            "/bin/echo",
            ["hello-timeout-test"],
            timeout: 5.0
        )
        XCTAssertEqual(result, "hello-timeout-test")
    }

    func testRunShellThrowsProcessTimedOutWhenSubprocessHangs() async throws {
        let start = Date()
        do {
            _ = try await SafariBridge.runShell(
                "/bin/sleep",
                ["60"],
                timeout: 1.0
            )
            XCTFail("Expected processTimedOut error but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .processTimedOut(let command, let seconds) = error else {
                XCTFail("Expected .processTimedOut but got \(error)")
                return
            }
            XCTAssertEqual(command, "/bin/sleep", "of any program, not only of osascript (#518)")
            XCTAssertEqual(seconds, 1)
        }
        let elapsed = Date().timeIntervalSince(start)
        // Should terminate within timeout + SIGTERM grace (1s) + overhead
        XCTAssertLessThan(elapsed, 5.0, "Timeout took too long: \(elapsed)s")
    }

    /// #518: what the program was given is a script, with the address of a page in it. The message and the payload,
    /// which is what a caller sees that prints the error itself, name the program only.
    // spectra-scenario: document-targeting / a program that runs out of time / a script with an address in it
    func testATimeoutNamesTheProgramAndNotWhatItWasGiven() async throws {
        let script = "delay 60\n-- https://a.example/reset?token=SECRET"
        do {
            _ = try await SafariBridge.runShell("/usr/bin/osascript", ["-e", script], timeout: 0.5)
            XCTFail("it ends after 60 seconds")
        } catch let error as SafariBrowserError {
            guard case .processTimedOut = error else { return XCTFail("\(error)") }
            XCTAssertTrue(error.localizedDescription.hasPrefix("Process timed out after 1 seconds: /usr/bin/osascript\nHint: if this recurs, check Console.app"), error.localizedDescription)
            for text in [error.localizedDescription, "\(error)"] {
                for part in ["SECRET", "a.example", "delay"] { XCTAssertFalse(text.contains(part), text) }
            }
        }
    }

    func testRunShellPropagatesNonZeroExitWhenNotTimedOut() async throws {
        do {
            _ = try await SafariBridge.runShell(
                "/bin/sh",
                ["-c", "exit 2"],
                timeout: 5.0
            )
            XCTFail("Expected error but runShell returned normally")
        } catch let error as SafariBrowserError {
            // #73: /bin/sh is not osascript, so the failure is attributed to
            // the process that actually failed rather than blamed on
            // AppleScript.
            guard case .subprocessFailed(let executable, _) = error else {
                XCTFail("Expected .subprocessFailed but got \(error)")
                return
            }
            XCTAssertEqual(executable, "/bin/sh")
        }
    }

    /// #73: osascript keeps `.appleScriptFailed`. This is not stylistic —
    /// `UploadCommand.staleDialogGuidance` and the e2e harnesses match on that
    /// message, so recategorising it would break recovery paths that currently
    /// work. The split exists precisely so this case can stay put.
    func testRunShellKeepsAppleScriptCategoryForOsascript() async throws {
        do {
            _ = try await SafariBridge.runShell(
                "/usr/bin/osascript",
                ["-e", "error \"deliberate failure\""],
                timeout: 5.0
            )
            XCTFail("Expected error but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .appleScriptFailed = error else {
                XCTFail("osascript must stay .appleScriptFailed, got \(error)")
                return
            }
        }
    }

    // MARK: - Input validation (#19 follow-up: F1/F5)

    func testRunShellRejectsNegativeTimeout() async throws {
        do {
            _ = try await SafariBridge.runShell("/bin/echo", ["hi"], timeout: -1.0)
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout(let value) = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
            XCTAssertEqual(value, -1.0)
        }
    }

    func testRunShellRejectsZeroTimeout() async throws {
        do {
            _ = try await SafariBridge.runShell("/bin/echo", ["hi"], timeout: 0)
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    func testRunShellRejectsNaNTimeout() async throws {
        do {
            _ = try await SafariBridge.runShell("/bin/echo", ["hi"], timeout: .nan)
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    func testRunShellRejectsInfiniteTimeout() async throws {
        do {
            _ = try await SafariBridge.runShell("/bin/echo", ["hi"], timeout: .infinity)
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    // MARK: - Round 2 follow-up: R2-F1' huge finite + R2-F1'' sub-nanosecond (#19)

    func testRunShellRejectsGreatestFiniteMagnitude() async throws {
        // `.greatestFiniteMagnitude` ≈ 1.8e308 is finite and > 0, but
        // multiplying by 1e9 overflows to +Inf, and UInt64(.infinity) traps.
        // Guard must reject this BEFORE the multiplication.
        do {
            _ = try await SafariBridge.runShell(
                "/bin/echo",
                ["hi"],
                timeout: .greatestFiniteMagnitude
            )
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    func testRunShellRejectsExcessivelyLargeTimeout() async throws {
        // A year's worth of seconds is clearly beyond any legitimate subprocess
        // and pushes timeout * 1e9 perilously close to UInt64 overflow.
        do {
            _ = try await SafariBridge.runShell(
                "/bin/echo",
                ["hi"],
                timeout: 1e300
            )
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    func testRunShellRejectsSubNanosecondTimeout() async throws {
        // Sub-nanosecond positive values (< 1e-9) round to 0 nanoseconds,
        // causing the watchdog to fire instantly. Semantically invalid —
        // reject as invalidTimeout rather than silently SIGKILLing everything.
        do {
            _ = try await SafariBridge.runShell(
                "/bin/echo",
                ["hi"],
                timeout: 1e-12
            )
            XCTFail("Expected invalidTimeout but runShell returned normally")
        } catch let error as SafariBrowserError {
            guard case .invalidTimeout = error else {
                XCTFail("Expected .invalidTimeout but got \(error)")
                return
            }
        }
    }

    // MARK: - Signal attribution (#19 follow-up: F2)

    func testRunShellDoesNotReportSelfKillAsTimeout() async throws {
        // Child kills itself with SIGTERM via `kill -TERM $$`. This should
        // NOT be reported as a timeout — only the watchdog's kill counts.
        do {
            _ = try await SafariBridge.runShell(
                "/bin/sh",
                ["-c", "kill -TERM $$"],
                timeout: 10.0
            )
            XCTFail("Expected error but runShell returned normally")
        } catch let error as SafariBrowserError {
            if case .processTimedOut = error {
                XCTFail("External SIGTERM was misreported as processTimedOut — F2 regression")
                return
            }
            // Signal exit surfaces as the subprocess's own failure (#73) —
            // the point of this test is that it is not a timeout.
            guard case .subprocessFailed = error else {
                XCTFail("Expected .subprocessFailed but got \(error)")
                return
            }
        }
    }
}
