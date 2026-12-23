import ApplicationServices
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
    func testIncompleteDiagnosticDoesNotRecommendIdenticalRetry() {
        let message = SafariBrowserError.dialogInspectionIncomplete.localizedDescription
        XCTAssertFalse(message.contains("dialog list again"))
        XCTAssertTrue(message.contains("--window-id"))
        XCTAssertTrue(message.contains("manually"))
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
            let expectedScope: Int? = args.count == 2 ? nil : 42
            var inspections = 0, presses = 0
            try command.execute(inspect: { scope in
                XCTAssertEqual(scope, expectedScope)
                inspections += 1
                return observation()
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
            XCTAssertThrowsError(try command.execute(inspect: { _ in value },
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
            XCTAssertThrowsError(try command.execute(inspect: { _ in observation() },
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
            XCTAssertThrowsError(try command.execute(inspect: { _ in observation(p) },
                press: { _, _, _ in XCTFail("button must be uniquely named"); return .pressed }))
        }
    }

    func testScopedListingNamesStableIDAndRecoveryScope() throws {
        let text = try DialogListCommand.output(for: observation().scanResult, windowID: 42)
        XCTAssertEqual(text.components(separatedBy: "\n").first, "blocking dialog present")
        XCTAssertTrue(text.contains("Safari window id 42"))
        XCTAssertTrue(text.contains("dialog dismiss --window-id 42 --button"))
        let none = try DialogListCommand.output(for: .none, windowID: 42)
        XCTAssertEqual(none, "Safari window id 42\nno blocking dialog found")
        XCTAssertTrue(SafariBrowserError.noBlockingDialog.localizedDescription.contains("exposes"))
        XCTAssertTrue(SafariBrowserError.noBlockingDialog.localizedDescription.contains("manually"))
    }

    // MARK: - from the command line to the scanner

    /// Window 42 has the dialog; window 99 cannot be read. Only a scan that is confined to 42 is complete.
    private func withUnreadableNeighbour(_ body: () async throws -> Void) async throws {
        var windows = DialogTreeScannerTests.dialog
        windows.roots = [8, 1]
        windows.nodes[8] = .init(role: "AXWindow", id: 99)
        windows.unreadableNodes = [8]
        let provider = windows
        try await GUISession.$live.withValue(GUISession { [:] }) {
            try await GlobalDialogProbe.$shared.withValue(GlobalDialogProbe { provider }) { try await body() }
        }
    }

    private func isIncomplete(_ error: any Error) -> Bool {
        if case SafariBrowserError.dialogInspectionIncomplete = error { return true }
        return false
    }

    // spectra-scenario: scoped-dialog-inspection / The command confines the scan / list with and without the option
    func testListScansOnlyTheWindowItWasGiven() async throws {
        try await withUnreadableNeighbour {
            let output = try await captured { try await DialogListCommand.parse(["--window-id", "42"]).run() }
            XCTAssertTrue(output.contains("Source Body"), output)
            do {
                try await DialogListCommand.parse([]).run()
                XCTFail("a scan of all windows is incomplete here")
            } catch { XCTAssertTrue(isIncomplete(error), "\(error)") }
        }
    }

    private final class Scopes: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Int?] = []
        func add(_ value: Int?) { lock.withLock { values.append(value) } }
        var all: [Int?] { lock.withLock { values } }
    }

    // spectra-scenario: scoped-dialog-inspection / The command confines the scan / the read before the press
    func testDismissConfinesTheReadItPressesFrom() async throws {
        for args in [["--window-id", "42"], ["--expect-window-id", "42", "--expect-message", "Source Body"]] {
            let scopes = Scopes()
            try await withUnreadableNeighbour {
                try await SafariBridge.$dialogPressScan.withValue({ _, windowID in
                    scopes.add(windowID)
                    return DialogTreeSnapshot(isComplete: false)
                }) {
                    _ = try await captured {
                        do {
                            try await DialogDismissCommand.parse(["--button", "Continue"] + args).run()
                            XCTFail("the read before the press is incomplete")
                        } catch { XCTAssertTrue(self.isIncomplete(error), "\(error)") }
                    }
                }
            }
            XCTAssertEqual(scopes.all, [42], "\(args)")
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
            }
        }
        let dismissal = try await captured {
            try DialogDismissCommand.parse(["--button", "Continue"]).execute(
                inspect: { _ in self.observation() }, press: { _, _, _ in .pressed })
        }
        XCTAssertFalse(dismissal.contains("window id"), dismissal)
    }

    // spectra-scenario: scoped-dialog-inspection / Two dialogs in the scope / what the error says
    func testAmbiguityNamesTheScope() throws {
        var two = DialogTreeScannerTests.dialog
        two.nodes[1]!.children.append(10)
        two.nodes[10] = .init(role: "AXSheet")
        let scan = observation(two).scanResult
        XCTAssertThrowsError(try DialogListCommand.output(for: scan, windowID: 42)) { error in
            XCTAssertTrue(error.localizedDescription.contains("in Safari window id 42"), error.localizedDescription)
            XCTAssertFalse(error.localizedDescription.contains("close the extra window"), error.localizedDescription)
        }
        XCTAssertThrowsError(try DialogListCommand.output(for: scan)) { error in
            XCTAssertFalse(error.localizedDescription.contains("window id"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("close the extra window"), error.localizedDescription)
        }
        for args in [["--window-id", "42"], ["--expect-window-id", "42", "--expect-message", "Source Body"]] {
            let command = try DialogDismissCommand.parse(["--button", "Continue"] + args)
            XCTAssertThrowsError(try command.execute(inspect: { _ in observation(two) }, press: { _, _, _ in .pressed })) {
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

    /// Standard output of `body`.
    private func captured(_ body: () async throws -> Void) async throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("scoped-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        let handle = try FileHandle(forWritingTo: file)
        fflush(stdout)
        let saved = dup(STDOUT_FILENO)
        dup2(handle.fileDescriptor, STDOUT_FILENO)
        let result: Result<Void, any Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        fflush(stdout)
        dup2(saved, STDOUT_FILENO)
        close(saved)
        try handle.close()
        try result.get()
        return try String(contentsOf: file, encoding: .utf8)
    }
}
