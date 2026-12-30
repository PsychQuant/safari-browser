import XCTest
@testable import SafariBrowser

/// #395 item 2 — the native upload pastes the file path into the file dialog's
/// Go to Folder panel, which resolves a relative path against the folder the
/// dialog shows. `resolvedFilePath` makes the path absolute against the working
/// directory first, so the existence check and the dialog start from the same folder.
final class UploadPathResolutionTests: XCTestCase {

    func testRelativePathIsJoinedToTheWorkingDirectory() {
        XCTAssertEqual(
            UploadCommand.resolvedFilePath("notes.txt", workingDirectory: "/Users/a/project"),
            "/Users/a/project/notes.txt")
        XCTAssertEqual(
            UploadCommand.resolvedFilePath("docs/notes.txt", workingDirectory: "/Users/a/project"),
            "/Users/a/project/docs/notes.txt")
    }

    func testAbsolutePathIsUnchanged() {
        XCTAssertEqual(
            UploadCommand.resolvedFilePath("/Volumes/data/report.pdf", workingDirectory: "/Users/a"),
            "/Volumes/data/report.pdf")
    }

    func testTildeIsExpandedBeforeTheWorkingDirectoryIsConsidered() {
        let home = NSHomeDirectory()
        XCTAssertEqual(
            UploadCommand.resolvedFilePath("~/notes.txt", workingDirectory: "/elsewhere"),
            home + "/notes.txt")
    }

    func testDotAndEmptyComponentsAreDroppedButParentReferencesAreKept() {
        // `..` is left for the file system: removing it as text would change the
        // meaning of a path that passes through a symbolic link.
        XCTAssertEqual(
            UploadCommand.resolvedFilePath("./a//../b.txt", workingDirectory: "/w/"),
            "/w/a/../b.txt")
    }

    func testEmptyArgumentStaysEmptySoTheExistenceCheckStillFails() {
        XCTAssertEqual(UploadCommand.resolvedFilePath("", workingDirectory: "/w"), "")
    }

    func testRelativePathResolvesToAnExistingFileFromTheWorkingDirectory() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: dir.appendingPathComponent("notes.txt"))
        let resolved = UploadCommand.resolvedFilePath("notes.txt", workingDirectory: dir.path)
        XCTAssertTrue(resolved.hasPrefix("/"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolved))
    }

    func testATrailingSlashIsKeptSoAFileNamedThatWayStillFailsTheExistenceCheck() {
        XCTAssertEqual(UploadCommand.resolvedFilePath("notes.txt/", workingDirectory: "/w"), "/w/notes.txt/")
        XCTAssertEqual(UploadCommand.resolvedFilePath("notes.txt/.", workingDirectory: "/w"), "/w/notes.txt/")
        XCTAssertEqual(UploadCommand.resolvedFilePath("/", workingDirectory: "/w"), "/")
    }

    func testARelativePathWithoutAnAbsoluteWorkingDirectoryResolvesToNothing() {
        // An unreadable working directory comes back empty; `notes.txt` must not become `/notes.txt`.
        XCTAssertEqual(UploadCommand.resolvedFilePath("notes.txt", workingDirectory: ""), "")
        XCTAssertEqual(UploadCommand.resolvedFilePath("notes.txt", workingDirectory: "relative/dir"), "")
        XCTAssertEqual(UploadCommand.resolvedFilePath("/a.txt", workingDirectory: ""), "/a.txt")
    }

    func testACombiningMarkAfterASlashDoesNotHideIt() {
        // `/` followed by U+0301 is one Character; the path is still absolute and still split there.
        XCTAssertEqual(UploadCommand.resolvedFilePath("/\u{301}a/b.txt", workingDirectory: "/w"), "/\u{301}a/b.txt")
        XCTAssertEqual(UploadCommand.resolvedFilePath("x/\u{301}a", workingDirectory: "/w"), "/w/x/\u{301}a")
    }

    // MARK: the command uses the resolved path

    /// A file of `bytes` bytes (sparse) with a unique name in a new temporary folder.
    private func sparseFile(bytes: UInt64) throws -> (dir: URL, name: String) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("upload-395-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "big-\(UUID().uuidString).bin"
        let url = dir.appendingPathComponent(name)
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: bytes)
        try handle.close()
        return (dir, name)
    }

    /// `--js`'s size check (at parse time) reads the file at the resolved path: a relative name that exists only
    /// in the working directory the command resolves against is found and capped. The process's own working
    /// directory does not hold the file, so a check of the raw argument would find nothing and pass.
    func testTheJSSizeCheckReadsTheResolvedPath() throws {
        let (dir, name) = try sparseFile(bytes: 11 * 1_048_576)
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: name), "the process's working directory must not hold the file")
        try UploadCommand.$workingDirectoryOverride.withValue(dir.path) {
            XCTAssertThrowsError(try UploadCommand.parse(["input[type=file]", name, "--js"])) { error in
                XCTAssertTrue(UploadCommand.message(for: error).contains("capped at 10 MB"), "\(error)")
            }
        }
    }

    /// `run`'s existence check and its no-Accessibility fallback read the resolved path too: the command gets as
    /// far as the size cap (before any Safari call) instead of failing with "File not found".
    // spectra-scenario: file-upload / A large file without --native is refused
    func testRunChecksTheResolvedPath() async throws {
        let (dir, name) = try sparseFile(bytes: 11 * 1_048_576)
        defer { try? FileManager.default.removeItem(at: dir) }
        let command = try UploadCommand.parse(["input[type=file]", name, "--url", "plaud"])
        do {
            try await UploadCommand.$workingDirectoryOverride.withValue(dir.path) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ XCTFail("sent to Safari: \($0)"); return "" }) { try await command.run() }
            }
            XCTFail("expected the size cap")
        } catch {
            XCTAssertTrue(UploadCommand.message(for: error).contains("capped at 10 MB"), "\(error)")
            XCTAssertTrue(UploadCommand.message(for: error).contains("--native"), "the error names the way for a larger file")
        }
        // spectra-scenario: file-upload / A relative path / a file that is not there
        // And a name that is not in that folder is not found, whatever the process's own folder holds.
        let absent = "absent-\(UUID().uuidString).bin"
        let missing = try UploadCommand.parse(["input[type=file]", absent])
        do {
            try await UploadCommand.$workingDirectoryOverride.withValue(dir.path) {
                try await missing.run()
            }
            XCTFail("expected File not found")
        } catch SafariBrowserError.fileNotFound(let path) {
            XCTAssertEqual(path, dir.path + "/" + absent, "the error names the place where it looked")
        } catch {
            XCTFail("expected File not found, got \(error)")
        }
    }

    func testTheStaleDialogAdviceAsksForTheFullPath() {
        let text = UploadCommand.staleDialogGuidance(forErrorText: "Go to Folder panel did not appear")
        XCTAssertNotNil(text)
        XCTAssertTrue(text?.contains("full path (starting with /)") ?? false, text ?? "")
    }

    func testHelpSaysRelativePathsUseTheWorkingDirectory() {
        let help = UploadCommand.helpMessage(columns: 10_000)
        XCTAssertTrue(help.contains("working directory"), help)
    }
}
