import XCTest
import ArgumentParser
@testable import SafariBrowser

/// Tests for OpenCommand flag parsing & validation, with emphasis on
/// the new `--replace-tab` opt-in flag introduced by tab-targeting-v2.
final class OpenCommandTests: XCTestCase {

    // MARK: - --replace-tab

    func testReplaceTabParsesAsBooleanFlag() throws {
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--replace-tab",
        ])
        XCTAssertEqual(cmd.url, "https://example.com")
        XCTAssertTrue(cmd.replaceTab)
        XCTAssertFalse(cmd.newTab)
        XCTAssertFalse(cmd.newWindow)
    }

    func testReplaceTabDefaultFalse() throws {
        let cmd = try OpenCommand.parse(["https://example.com"])
        XCTAssertFalse(cmd.replaceTab)
    }

    func testReplaceTabConflictsWithNewTab() {
        XCTAssertThrowsError(try OpenCommand.parse([
            "https://example.com",
            "--replace-tab",
            "--new-tab",
        ])) { error in
            let msg = "\(error)"
            XCTAssertTrue(
                msg.contains("--replace-tab") || msg.contains("conflicts"),
                "Error must describe the mutual exclusivity, got: \(msg)"
            )
        }
    }

    func testReplaceTabConflictsWithNewWindow() {
        XCTAssertThrowsError(try OpenCommand.parse([
            "https://example.com",
            "--replace-tab",
            "--new-window",
        ]))
    }

    func testReplaceTabCompatibleWithTargetingFlags() throws {
        // --replace-tab may combine with --url (both flags express
        // "navigate this specific target"). This is not a conflict.
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--replace-tab",
            "--window", "2",
        ])
        XCTAssertTrue(cmd.replaceTab)
        XCTAssertEqual(cmd.target.window, 2)
    }

    // MARK: - --new-window with --profile (#383)

    /// Safari cannot be told which profile a new window opens in: with --profile the command fails before
    /// anything is sent to Safari, and the message names the alternative and the opt-in.
    // spectra-scenario: navigation / New window with a profile fails closed
    func testNewWindowWithProfileFailsClosed() {
        XCTAssertThrowsError(try OpenCommand.parse([
            "https://example.com",
            "--new-window",
            "--profile", "Work",
        ])) { error in
            let msg = OpenCommand.message(for: error)
            XCTAssertTrue(msg.contains("--new-tab --profile \"Work\""), msg)
            XCTAssertTrue(msg.contains("--allow-unscoped-window"), msg)
            XCTAssertTrue(msg.contains("--allow-hid"), msg)
            XCTAssertTrue(msg.contains("nothing was opened"), msg)
        }
    }

    func testNewWindowWithProfileAndTheOptInParses() throws {
        let cmd = try OpenCommand.parse([
            "https://example.com",
            "--new-window",
            "--profile", "Work",
            "--allow-unscoped-window",
        ])
        XCTAssertTrue(cmd.newWindow)
        XCTAssertTrue(cmd.allowUnscopedWindow)
        XCTAssertEqual(cmd.target.profile, "Work")
    }

    func testNewWindowWithoutProfileStillParses() throws {
        let cmd = try OpenCommand.parse(["https://example.com", "--new-window"])
        XCTAssertTrue(cmd.newWindow)
        XCTAssertFalse(cmd.allowUnscopedWindow)
        XCTAssertTrue(try OpenCommand.parse(["https://example.com", "--new-window", "--allow-unscoped-window"]).allowUnscopedWindow)
    }

    /// The opt-in only means something for a new window; elsewhere it is a usage error, not a no-op.
    func testAllowUnscopedWindowWithoutNewWindowIsRejected() {
        for args in [["--allow-unscoped-window"],
                     ["--new-tab", "--profile", "Work", "--allow-unscoped-window"]] {
            XCTAssertThrowsError(try OpenCommand.parse(["https://example.com"] + args), "\(args)") { error in
                XCTAssertTrue(OpenCommand.message(for: error).contains("--allow-unscoped-window"), "\(args)")
            }
        }
    }

    // MARK: - Existing validation regression

    func testNewTabRejectsTabInWindow() {
        // Regression guard — tab-targeting-v2 added --tab-in-window, and
        // --new-tab's validator must reject it (creating a new tab
        // makes no sense with a pre-existing tab coordinate).
        XCTAssertThrowsError(try OpenCommand.parse([
            "https://example.com",
            "--new-tab",
            "--window", "1",
            "--tab-in-window", "2",
        ]))
    }

    // MARK: - --allow-hid of another command

    // spectra-scenario: non-interference / PDF export requires --allow-hid
    func testPDFExportNeedsAllowHid() async {
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ XCTFail("Safari was asked: \($0)"); return "" }) {
                try await PdfCommand.parse(["/tmp/page.pdf"]).run()
            }
            XCTFail("pdf brings Safari to the front")
        } catch { XCTAssertTrue(PdfCommand.message(for: error).contains("--allow-hid"), "\(error)") }
    }
}
