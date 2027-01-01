import ArgumentParser
import Foundation
import XCTest
@testable import SafariBrowser

final class ScopedDialogCommandTests: XCTestCase {
    func testPositiveStableWindowScopeIsAcceptedByBothCommands() throws {
        _ = try DialogListCommand.parse(["--window-id", "42"])
        _ = try DialogDismissCommand.parse(["--window-id", "42", "--button", "好"])
        _ = try DialogDismissCommand.parse(["--window-id", "42", "--button", "好",
            "--expect-window-id", "42", "--expect-message", "新增這筆資料。確定嗎？"])
    }

    func testInvalidAndConflictingScopesAreRejected() {
        for id in ["0", "-1", "not-an-id"] {
            XCTAssertThrowsError(try DialogListCommand.parse(["--window-id=\(id)"]))
            XCTAssertThrowsError(try DialogDismissCommand.parse(["--window-id=\(id)", "--button", "好"]))
        }
        XCTAssertThrowsError(try DialogDismissCommand.parse(["--window-id", "42", "--button", "好",
            "--expect-window-id", "99", "--expect-message", "nonce"]))
    }

    // spectra-scenario: scoped-dialog-inspection / Visible but unexposed card / the message of an incomplete inspection
    // spectra-scenario: global-dialog-inspection / A window in another Space / what is said
    func testIncompleteDiagnosticDoesNotRecommendIdenticalRetry() {
        let message = SafariBrowserError.dialogInspectionIncomplete().localizedDescription
        XCTAssertTrue(message.contains("A window in a Space that is not shown now, as one in full screen can be, cannot be read until that Space is shown."))
        XCTAssertFalse(message.contains("dialog list again"))
        XCTAssertTrue(message.contains("--window-id"))
        XCTAssertTrue(message.contains("manually"))
        XCTAssertTrue(message.contains("Safari does not expose every dialog"))
        XCTAssertTrue(message.contains("with the same `--profile` in both commands if one was given"))
    }

    private func observation(_ provider: DialogTreeScannerTests.Provider = DialogTreeScannerTests.dialog) -> WindowDialogObservation {
        WindowDialogObservation(snapshot: DialogTreeScanner<DialogTreeScannerTests.Provider>().scan(
            provider: provider, deadline: .now() + 1))
    }

    func testAllThreeOperationsRetainScopeAndObservedIdentity() throws {
        for args in [["--button", "Continue"],
                     ["--button", "Continue", "--window-id", "42"],
                     ["--button", "Continue", "--expect-window-id", "42", "--expect-message", "Source Body"]] {
            let command = try DialogDismissCommand.parse(args)
            let expectedScope: DialogScope? = args.count == 2 ? nil : .window(42)
            var inspections = 0, presses = 0
            try command.execute(in: expectedScope, inspect: { scope in
                XCTAssertEqual(scope, expectedScope)
                inspections += 1
                return inspections == 1 ? observation() : WindowDialogObservation(snapshot: DialogTreeSnapshot<Int>())
            }, press: { expectedID, scope, decide in
                XCTAssertEqual(expectedID, 42, "even global dismissal anchors the first observed identity")
                XCTAssertEqual(scope, expectedScope, "global mode must not silently narrow on the second scan")
                XCTAssertEqual(decide(.init(message: "Source Body", buttons: ["Cancel", "Continue"])), 1)
                presses += 1
                return .pressed
            })
            XCTAssertEqual(inspections, 2)
            XCTAssertEqual(presses, 1)
        }
    }

    func testIncompleteAmbiguousAndWrongWindowObservationsNeverReachPress() throws {
        let command = try DialogDismissCommand.parse(["--button", "Continue", "--window-id", "42"])
        var other = DialogTreeScannerTests.dialog
        other.nodes[1]!.id = 99
        var multiple = DialogTreeScannerTests.dialog
        multiple.nodes[1]!.children.append(10)
        multiple.nodes[10] = .init(role: "AXSheet")
        for value in [WindowDialogObservation.unavailable(reason: "incomplete"), observation(other), observation(multiple)] {
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in value },
                press: { _, _, _ in XCTFail("unconfirmed candidate must not press"); return .pressed }))
        }
    }

    func testChangedMessageOrButtonsInActualSecondScanNeverPress() throws {
        let command = try DialogDismissCommand.parse(["--button", "Continue", "--window-id", "42"])
        for variant in ["message", "missing", "duplicate", "reordered"] {
            var p = DialogTreeScannerTests.dialog
            switch variant {
            case "message": p.nodes[3]!.text = "Delete everything?"
            case "missing": p.nodes[7]!.title = nil
            case "duplicate": p.nodes[6]!.title = "Continue"
            default: p.nodes[2]!.children = [3, 4, 7, 6]
            }
            let reread = DialogTreeScanner<DialogTreeScannerTests.Provider>().scan(provider: p, deadline: .now() + 1)
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observation() },
                press: { expectedID, _, decide in
                    DialogPressExecutor.perform(snapshot: reread, deadline: .now() + 1, session: .init { [:] },
                        expectedWindowID: expectedID, decide: decide,
                        press: { _, _ in XCTFail("changed dialog must not press"); return .pressed })
                }), variant)
        }
    }

    func testMissingOrDuplicateNamedButtonRefusesBeforePress() throws {
        for title in ["Missing", "Continue"] {
            var p = DialogTreeScannerTests.dialog
            if title == "Continue" { p.nodes[6]!.title = "Continue" }
            let command = try DialogDismissCommand.parse(["--button", title, "--window-id", "42"])
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observation(p) },
                press: { _, _, _ in XCTFail("button must be uniquely named"); return .pressed }))
        }
    }

    func testScopedListingNamesStableIDAndRecoveryScope() throws {
        let text = try DialogListCommand.output(for: observation().scanResult, scope: .window(42), windowID: 42)
        XCTAssertEqual(text.components(separatedBy: "\n").first, "blocking dialog present")
        XCTAssertTrue(text.contains("Safari window id 42"))
        XCTAssertTrue(text.contains("dialog dismiss --window-id 42 --button"))
        let none = try DialogListCommand.output(for: .none, scope: .window(42))
        XCTAssertEqual(none, "Safari window id 42\nno blocking dialog found")
        XCTAssertTrue(SafariBrowserError.noBlockingDialog().localizedDescription.contains("exposes"))
        XCTAssertTrue(SafariBrowserError.noBlockingDialog().localizedDescription.contains("manually"))
    }

    // MARK: - from the command line to the scanner

    /// Window 42 has the dialog; window 99 cannot be read. Only a scan that is confined to 42 is complete.
    private func withUnreadableNeighbour(_ body: (DialogTreeScannerTests.Provider) async throws -> Void) async throws {
        var windows = DialogTreeScannerTests.dialog
        windows.roots = [8, 1]
        windows.nodes[8] = .init(role: "AXWindow", id: 99)
        windows.unreadableNodes = [8]
        let provider = windows
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { provider }) { try await body(provider) }
        }
    }

    private func isIncomplete(_ error: any Error) -> Bool {
        if case SafariBrowserError.dialogInspectionIncomplete = error { return true }
        return false
    }

    // spectra-scenario: scoped-dialog-inspection / The command confines the scan / list with and without the option
    func testListScansOnlyTheWindowItWasGiven() async throws {
        try await withUnreadableNeighbour { _ in
            let output = try await captured { try await DialogListCommand.parse(["--window-id", "42"]).run() }
            XCTAssertTrue(output.contains("Source Body"), output)
            do {
                try await DialogListCommand.parse([]).run()
                XCTFail("a scan of all windows is incomplete here")
            } catch { XCTAssertTrue(isIncomplete(error), "\(error)") }
        }
    }

    private final class Pressed: @unchecked Sendable {
        private let lock = NSLock()
        private var nodes: [Int] = []
        func add(_ node: Int) { lock.withLock { nodes.append(node) } }
        var all: [Int] { lock.withLock { nodes } }
    }

    /// The command against `windows` as they are when it reads them for the press. Everything but the read of a window
    /// and the press itself is the product. Returns the nodes that were pressed.
    private func pressing(_ windows: DialogTreeScannerTests.Provider, _ body: () async throws -> Void) async throws -> [Int] {
        let pressed = Pressed()
        let boundary = DialogPressBoundary(provider: { _ in windows }, press: { node, _, _ in pressed.add(node); return .pressed })
        try await DialogPressBoundary.$current.withValue(boundary) { try await body() }
        return pressed.all
    }

    // spectra-scenario: scoped-dialog-inspection / The command confines the scan / the read before the press
    func testDismissConfinesTheReadItPressesFrom() async throws {
        try await withUnreadableNeighbour { windows in
            for args in [["--window-id", "42"], ["--expect-window-id", "42", "--expect-message", "Source Body"]] {
                let pressed = try await pressing(windows) {
                    _ = try await captured { try await DialogDismissCommand.parse(["--button", "Continue"] + args).run() }
                }
                XCTAssertEqual(pressed, [7], "\(args)")
            }
        }
    }

    // spectra-scenario: guarded-dialog-expectations / No expectation is given / the same words in another window
    func testWithoutAScopeTheSameDialogInAnotherWindowIsNotPressed() async throws {
        var moved = DialogTreeScannerTests.dialog
        moved.nodes[1]!.id = 99
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { DialogTreeScannerTests.dialog }) {
                let command = try DialogDismissCommand.parse(["--button", "Continue"])
                let refused = try await pressing(moved) {
                    _ = try await captured {
                        do { try await command.run(); XCTFail("window 99 was not the one that was read") } catch {
                            XCTAssertTrue(error.localizedDescription.contains("in another Safari window"), error.localizedDescription)
                        }
                    }
                }
                XCTAssertEqual(refused, [])
                let pressed = try await pressing(DialogTreeScannerTests.dialog) { _ = try await captured { try await command.run() } }
                XCTAssertEqual(pressed, [7])
            }
        }
    }

    // MARK: - what is printed

    // spectra-scenario: scoped-dialog-inspection / No scope was given / list and dismiss of all windows
    func testWithoutAScopeNothingSuggestsOne() async throws {
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { DialogTreeScannerTests.dialog }) {
                let listing = try await captured { try await DialogListCommand.parse([]).run() }
                XCTAssertEqual(listing, DialogListCommand.describe(
                    .init(message: "Source Body", buttons: ["Cancel", "Continue"])) + "\n")
                XCTAssertTrue(listing.contains("  safari-browser dialog dismiss --button "), listing)
                XCTAssertFalse(listing.contains("window"), listing)
                var dismissal = ""
                let pressed = try await pressing(DialogTreeScannerTests.dialog) {
                    dismissal = try await self.captured { try await DialogDismissCommand.parse(["--button", "Continue"]).run() }
                }
                XCTAssertEqual(pressed, [7])
                XCTAssertFalse(dismissal.contains("window id"), dismissal)
                XCTAssertTrue(dismissal.hasSuffix("pressed; a dialog is still present: \"Source Body\"\n"), dismissal)
            }
        }
    }

    // spectra-scenario: scoped-dialog-inspection / After the press / what is said
    func testWhatIsSaidAfterThePress() async throws {
        var two = DialogTreeScannerTests.dialog
        two.nodes[1]!.children.append(10)
        two.nodes[10] = .init(role: "AXSheet")
        let none = WindowDialogObservation(snapshot: DialogTreeSnapshot<Int>())
        let incomplete = WindowDialogObservation.unavailable(reason: "incomplete")
        let note = DialogListCommand.undetectedDialogGuidance + "\n"
        for (after, args, said, noted) in [
            (observation(two), [], "pressed; more than one dialog is now present — run `dialog list`\n", ""),
            (observation(two), ["--window-id", "42"], "pressed; more than one dialog is now present in Safari window id 42; inspect Safari before another action\n", ""),
            (none, [], "pressed; no dialog remains\n", note),
            (none, ["--window-id", "42"], "inspection scope: Safari window id 42\npressed; no dialog remains\n", note),
            (observation(two), ["--profile", "Work"], "pressed; more than one dialog is now present in the windows of profile \"Work\"; inspect Safari before another action\n", ""),
            (none, ["--profile", "Work"], "inspection scope: the windows of profile \"Work\"\npressed; no dialog remains\n", note),
            (incomplete, [], "pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.\n", note),
            (incomplete, ["--window-id", "42"], "inspection scope: Safari window id 42\npressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.\n", note),
            (incomplete, ["--profile", "Work"], "inspection scope: the windows of profile \"Work\"\npressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.\n", note),
            (.unavailable(reason: "locked"), ["--profile", "Work"], "inspection scope: the windows of profile \"Work\"\npressed; could not re-check: \(SafariBrowserError.guiSessionLocked.localizedDescription)\n", ""),
            (.unavailable(reason: "unavailable"), ["--profile", "Work"], "inspection scope: the windows of profile \"Work\"\npressed; could not re-check: \(SafariBrowserError.guiSessionUnavailable.localizedDescription)\n", ""),
            (.unavailable(reason: "denied"), ["--profile", "Work"], "inspection scope: the windows of profile \"Work\"\npressed; could not re-check (Accessibility no longer available)\n", ""),
        ] as [(WindowDialogObservation, [String], String, String)] {
            let scope: DialogScope? = args.isEmpty ? nil : args[0] == "--profile" ? .init(windowIDs: [42, 43], label: "the windows of profile \"Work\"") : .window(42)
            var reads = 0
            let command = try DialogDismissCommand.parse(["--button", "Continue"] + args)
            var errors = ""
            let output = try await captured {
                errors = try await self.captured(STDERR_FILENO) {
                    try command.execute(in: scope, inspect: { _ in reads += 1; return reads == 1 ? self.observation() : after }, press: { _, _, _ in .pressed }, fading: .init(looks: 0))
                }
            }
            XCTAssertTrue(output.hasSuffix(said), output)
            XCTAssertEqual(errors, noted)
        }
    }

    /// Safari leaves a dialog in its tree for about 0.4 s after the press, while it fades out (#240, macOS 27.4).
    // spectra-scenario: scoped-dialog-inspection / After the press / a dialog that fades out
    func testADialogThatFadesOutIsNotSaidToBeStillPresent() async throws {
        let gone = WindowDialogObservation(snapshot: DialogTreeSnapshot<Int>())
        let incomplete = WindowDialogObservation.unavailable(reason: "incomplete")
        var second = DialogTreeScannerTests.dialog
        // The same words in another element: the page asked again.
        second.nodes[1]!.children = second.nodes[1]!.children.map { $0 == 2 ? 20 : $0 }
        second.nodes[20] = second.nodes.removeValue(forKey: 2)
        // The next one is there while the first one fades out.
        var both = DialogTreeScannerTests.dialog
        both.nodes[1]!.children.append(20)
        both.nodes[20] = .init(role: "AXSheet")
        var next = both
        next.nodes[1]!.children.removeAll { $0 == 2 }
        next.nodes[2] = nil
        let still = "pressed; a dialog is still present in Safari window id 42: \"Source Body\"\n"
        let other = "pressed; a dialog is still present in Safari window id 42: (no readable message)\n"
        let unread = "pressed; could not re-check the inspection scope. Inspect Safari manually; do not repeat the press.\n"
        for (looks, said, count) in [
            ([observation(), observation(), gone], "pressed; no dialog remains\n", 3),
            ([incomplete, observation(), incomplete, gone], "pressed; no dialog remains\n", 4),
            ([observation(), observation(second)], still, 2),
            ([observation(second)], still, 1),
            ([observation(both), observation(next)], other, 2),
            ([observation()], still, 4),
            ([incomplete], unread, 4),
        ] as [([WindowDialogObservation], String, Int)] {
            var reads = -1, pauses = 0
            let command = try DialogDismissCommand.parse(["--button", "Continue", "--window-id", "42"])
            let output = try await captured {
                try command.execute(in: .window(42), inspect: { _ in
                    reads += 1
                    return reads == 0 ? self.observation() : looks[min(reads, looks.count) - 1]
                }, press: { _, _, _ in .pressed }, fading: .init(looks: 3, pause: { pauses += 1 }))
            }
            XCTAssertTrue(output.hasSuffix(said), output)
            XCTAssertEqual(reads, count, said)
            XCTAssertEqual(pauses, count - 1, said)
        }
    }

    /// A window that is slow to read does not make the command wait for all the looks.
    func testTheLooksAfterThePressEndWithTheirTime() throws {
        var reads = 0
        let command = try DialogDismissCommand.parse(["--button", "Continue", "--window-id", "42"])
        try command.execute(in: .window(42), inspect: { _ in reads += 1; return self.observation() },
            press: { _, _, _ in .pressed }, fading: .init(looks: 1000, seconds: 0.2, pause: { usleep(50_000) }))
        XCTAssertLessThan(reads, 10)
    }

    // spectra-scenario: scoped-dialog-inspection / Nothing is found / list and dismiss
    func testWhenNothingIsFoundTheWindowAndTheLimitAreNamed() async throws {
        let empty = DialogTreeScannerTests.Provider()
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { empty }) {
                for (args, listed, missing) in [([], "no blocking dialog found\n", "no blocking dialog found. "),
                                                (["--window-id", "42"], "Safari window id 42\nno blocking dialog found\n", "no blocking dialog found in Safari window id 42. ")] {
                    var output = ""
                    let errors = try await captured(STDERR_FILENO) {
                        output = try await self.captured { try await DialogListCommand.parse(args).run() }
                    }
                    XCTAssertEqual(output, listed)
                    XCTAssertEqual(errors, DialogListCommand.undetectedDialogGuidance + "\n")
                    do { try await DialogDismissCommand.parse(["--button", "OK"] + args).run(); XCTFail("nothing to dismiss") } catch {
                        XCTAssertEqual(error.localizedDescription, missing + DialogListCommand.undetectedDialogGuidance)
                    }
                }
            }
        }
    }

    // spectra-scenario: scoped-dialog-inspection / Two dialogs in the scope / what the error says
    func testAmbiguityNamesTheScope() throws {
        var two = DialogTreeScannerTests.dialog
        two.nodes[1]!.children.append(10)
        two.nodes[10] = .init(role: "AXSheet")
        let scan = observation(two).scanResult
        XCTAssertThrowsError(try DialogListCommand.output(for: scan, scope: .window(42))) { error in
            XCTAssertTrue(error.localizedDescription.contains("in Safari window id 42"), error.localizedDescription)
            XCTAssertFalse(error.localizedDescription.contains("close the extra window"), error.localizedDescription)
        }
        XCTAssertThrowsError(try DialogListCommand.output(for: scan)) { error in
            XCTAssertFalse(error.localizedDescription.contains("window id"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("close the extra window"), error.localizedDescription)
        }
        for args in [["--window-id", "42"], ["--expect-window-id", "42", "--expect-message", "Source Body"]] {
            let command = try DialogDismissCommand.parse(["--button", "Continue"] + args)
            XCTAssertThrowsError(try command.execute(in: .window(42), inspect: { _ in observation(two) }, press: { _, _, _ in .pressed })) {
                XCTAssertTrue($0.localizedDescription.contains("in Safari window id 42"), $0.localizedDescription)
            }
        }
    }

    // spectra-scenario: scoped-dialog-inspection / A warning about a known window / what it says to run
    func testWarningsPointAtTheWindowTheyAreAbout() {
        let dialog = SafariBridge.BlockingDialog(message: "Sure?", buttons: ["OK"])
        for (key, command) in [(BlockingDialogGate.WindowKey.id(42), "safari-browser dialog list --window-id 42"),
                               (.front, "safari-browser dialog list")] {
            for line in [BlockingDialogWarning.firstLine(windowKey: key, dialog: dialog),
                         BlockingDialogWarning.unmappableLine(windowKey: key)] {
                XCTAssertTrue(line.hasSuffix(command), line)
            }
        }
    }

    /// What `body` writes to a stream of the process, standard output if none is given.
    private func captured(_ stream: Int32 = STDOUT_FILENO, _ body: () async throws -> Void) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("scoped-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        fflush(nil)
        let saved = dup(stream)
        dup2(handle.fileDescriptor, stream)
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        fflush(nil)
        dup2(saved, stream)
        close(saved)
        try handle.close()
        try result.get()
        return try String(contentsOf: file, encoding: .utf8)
    }
}
