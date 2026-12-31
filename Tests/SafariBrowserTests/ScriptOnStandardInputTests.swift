import XCTest
@testable import SafariBrowser

/// #590: other programs of the same person can read the arguments of a process, and a script can hold the address of a
/// tab, with a token in it, or what was given to `js`.
final class ScriptOnStandardInputTests: XCTestCase {
    /// Asks the process that runs it, which is `osascript`, for its own arguments.
    private static let ownArguments = "return (do shell script \"ps -o args= -p $PPID\") -- SECRET é"

    /// The scripts here say something and touch nothing, so they may run in a test.
    private static func fileDialog(_ script: String) async throws -> String {
        try await SafariBridge.$fileDialogStandIn.withValue(nil) { try await SafariBridge.runFileDialogScript(script) }
    }

    // spectra-scenario: document-targeting / The list of processes while a script runs / each way to run a script
    func testNoScriptIsAnArgumentOfItsProcess() async throws {
        try await DaemonRequestContext.$current.withValue(DaemonRequestContext(environment: [:])) {
            let text = try await SafariBridge.runAppleScript(Self.ownArguments)
            let dialog = try await Self.fileDialog(Self.ownArguments)
            let list = try await SafariBridge.runAppleScriptSourceForm(Self.ownArguments)
            XCTAssertEqual(text.trimmingCharacters(in: .newlines), "/usr/bin/osascript -")
            XCTAssertEqual(dialog.trimmingCharacters(in: .newlines), "/usr/bin/osascript -")
            XCTAssertEqual(list.trimmingCharacters(in: .newlines), "\"/usr/bin/osascript -s s -\"")
        }
    }

    // spectra-scenario: document-targeting / The list of processes while a script runs / what comes back
    func testWhatAScriptSaysIsTheSame() async throws {
        let long = String(repeating: "x", count: 3_000_000)   // longer than all arguments of a process together may be
        for text in ["a  ", "e\u{301} é 😀", long] {
            let said = try await SafariBridge.runAppleScript("return \"\(text)\"")
            XCTAssertTrue(said == text + "\n" || said == text, String(said.prefix(40)))
            XCTAssertTrue(said.unicodeScalars.starts(with: text.unicodeScalars))
        }
        for run in [{ try await SafariBridge.runAppleScript($0) }, { try await Self.fileDialog($0) }, { try await SafariBridge.runAppleScriptSourceForm($0) }] as [(String) async throws -> String] {
            do { _ = try await run("error \"SB_WINDOW_GONE\" number 9002"); XCTFail("no error") } catch {
                XCTAssertTrue("\(error)".contains("execution error: SB_WINDOW_GONE (9002)"), "\(error)")
            }
        }
    }

    /// Only scripts that are the same for everybody are given as an argument.
    func testNoOtherPlaceGivesAScriptAsAnArgument() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        var found: [String: Int] = [:]
        for case let file as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)! where file.pathExtension == "swift" {
            let count = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\"-e\"").count - 1
            if count > 0 { found[file.lastPathComponent] = count }
        }
        // The name of the front window and the check of System Events; whether a tab is the current one; the size of the window.
        XCTAssertEqual(found, ["SafariBridge.swift": 2, "BackgroundTabDiagnostics.swift": 1, "ScreenshotCommand.swift": 3])
    }
}
