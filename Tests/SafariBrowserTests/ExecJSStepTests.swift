import XCTest
@testable import SafariBrowser

/// #283, #244: a `js` step that `exec` runs in its own process, and the `js` command that a step is otherwise, against a
/// page that really runs what it is sent. As measured in a real Safari, a bare script is a program there: a `return` in it
/// is an error, and an error is answered with nothing.
final class ExecJSStepTests: XCTestCase, @unchecked Sendable {
    private let target = ["--window", "1", "--tab-in-window", "53"]
    private struct Ran: Equatable { var value: String?, error: String?, notes = "" }

    private func world(_ page: FakePage, _ fake: JSCommandRoundTripTests.FakeSafari) -> DaemonRequestContext.AppleScriptRunner {
        { script in script.contains("do JavaScript") ? try page.respond(script) : try fake.respond(script) }
    }
    private func message(_ error: Error) -> String {
        if case SafariBrowserError.appleScriptFailed(let message) = error { return message }
        return "\(error)"
    }

    /// The step as the daemon runs it, whose answers have lost the whitespace at their ends.
    private func step(_ code: String, page: FakePage, fake: JSCommandRoundTripTests.FakeSafari = .init()) async -> Ran {
        page.transport = .daemon
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:]), run = world(page, fake)
        var ran = Ran()
        await DaemonRequestContext.$current.withValue(context) {
            await DaemonRequestContext.$appleScriptRunner.withValue(run) {
                do { ran.value = try await InProcessStepDispatcher().dispatch(cmd: "js", args: [code], sharedTargetArgs: target) } catch { ran.error = message(error) }
            }
        }
        ran.notes = context.diagnostics.joined()
        return ran
    }

    /// The step as a process of its own, whose output is read as `exec` reads it.
    private func command(_ code: String, page: FakePage, fake: JSCommandRoundTripTests.FakeSafari = .init()) async throws -> Ran {
        page.transport = .stateless
        let context = DaemonRequestContext(probe: { _ in .clear }, environment: [:]), run = world(page, fake)
        let command = try JSCommand.parse(target + ["--", code])
        let out = JSCommandRoundTripTests.FDCapture(STDOUT_FILENO), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO)
        var ran = Ran()
        out.start(); err.start()
        await DaemonRequestContext.$current.withValue(context) {
            await DaemonRequestContext.$appleScriptRunner.withValue(run) {
                do { try await command.run() } catch { ran.error = message(error) }
            }
        }
        ran.notes = err.stop()
        let printed = out.stop()
        if ran.error == nil { ran.value = printed.trimmingCharacters(in: .newlines) }
        return ran
    }

    // spectra-scenario: script-exec / one answer for the same code / values
    func testAStepAnswersAsTheCommandDoes() async throws {
        let cases: [(code: String, value: String)] = [
            ("1 + 1", "2"), ("return 5", "5"), ("var a = 2; a + 3", "undefined"), ("var a = 2; return a + 3", "5"), ("{}", "[object Object]"),
            ("{ let z = 2; z + 3 }", "undefined"), ("typeof arguments", "object"), ("'  two  '", "  two  "), ("'\\t'", "\t"), ("''", ""), ("null", "null"),
            ("'A'), ('B'", "A"), ("'x'.repeat(300000)", String(repeating: "x", count: 300_000)), ("return 'é\\n中 '", "é\n中 "),
        ]
        for (code, value) in cases {
            let page = FakePage(), stepped = await step(code, page: page), ran = try await command(code, page: page)
            XCTAssertEqual(stepped, Ran(value: value), "the step: \(code)")
            XCTAssertEqual(ran, Ran(value: value), "the command: \(code)")
            XCTAssertTrue(page.keys(withPrefix: "__sbr_").isEmpty, "nothing stays in the page: \(code)")
        }
    }

    // spectra-scenario: script-exec / one answer for the same code / code that fails
    func testAStepFailsAsTheCommandDoes() async throws {
        for (code, message) in [("throw new Error('no')", "JavaScript error: "), ("nothingOfThatName", "JavaScript error: "), ("a b", "JavaScript syntax error"), ("await 1", "JavaScript syntax error")] {
            let page = FakePage(), stepped = await step(code, page: page), ran = try await command(code, page: page)
            XCTAssertTrue(stepped.error?.hasPrefix(message) == true, "\(code): \(stepped)")
            XCTAssertEqual(stepped, ran, code)
        }
    }

    /// What a step leaves in the page is what the command leaves: a `var` is the step's own.
    // spectra-scenario: script-exec / one answer for the same code / a variable of the code
    func testAVariableOfAStepIsItsOwn() async throws {
        let page = FakePage()
        _ = await step("var mine = 1; window.shared = 2; return mine", page: page)
        XCTAssertFalse(page.has("mine")); XCTAssertTrue(page.has("shared"))
    }

    // spectra-scenario: script-exec / one answer for the same code / code that takes the page elsewhere
    func testAStepThatNavigatesHasNoValueAndSaysSo() async throws {
        func navigating() -> JSCommandRoundTripTests.FakeSafari {
            let fake = JSCommandRoundTripTests.FakeSafari(); fake.navigatedURL = "https://w1.example/done"; return fake
        }
        let page = FakePage(); page.forced = { _ in "" }   // the reply went with the old page
        let stepped = await step("location.href = '/done'", page: page, fake: navigating()), ran = try await command("location.href = '/done'", page: page, fake: navigating())
        XCTAssertEqual(stepped, Ran(value: "", notes: JSCommand.navigationNote(for: "https://w1.example/done")))
        XCTAssertEqual(ran, stepped)
    }

    /// The code goes to Safari once for each step, and the tabs are not listed for it.
    func testAStepIsOneCallAndSendsItsCodeOnce() async throws {
        let page = FakePage(), fake = JSCommandRoundTripTests.FakeSafari(), ran = await step("(__count(), 'done')", page: page, fake: fake)
        XCTAssertEqual(ran, Ran(value: "done")); XCTAssertEqual(page.executions, 1); XCTAssertEqual(page.javaScripts.count, 1)
        XCTAssertEqual(fake.enumerations, 0)
    }
}
