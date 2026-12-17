import XCTest
@testable import SafariBrowser

/// #395 item 2 — the native upload pastes the file path into the file dialog's
/// Go to Folder panel, which resolves a relative path against the folder the
/// dialog shows. `resolvedFilePath` makes the path absolute against the working
/// directory first, so the existence check and the dialog name the same file.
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

    func testTheNavigationScriptCarriesTheAbsolutePath() {
        let resolved = UploadCommand.resolvedFilePath("notes.txt", workingDirectory: "/Users/a/project")
        let script = SafariBridge.fileDialogNavigationScript(path: resolved)
        XCTAssertTrue(script.contains("/Users/a/project/notes.txt"))
    }

    func testHelpSaysRelativePathsUseTheWorkingDirectory() {
        let help = UploadCommand.helpMessage(columns: 10_000)
        XCTAssertTrue(help.contains("working directory"), help)
    }
}
