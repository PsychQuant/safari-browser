import Foundation
import XCTest
@testable import SafariBrowser

/// #169, #171: the window of a native upload is found once, by one listing that holds each window's profile and its id,
/// and every later step holds on to that id. A second look by position could name a window of another profile.
final class NativeUploadProfileResolutionTests: XCTestCase {
    private typealias Fake = WindowLevelFakeSafari

    private func fake(_ more: [Fake.Window] = []) -> Fake {
        Fake(windows: [.init(id: 41, profile: "Personal", tabs: ["https://personal.test/"]), .init(id: 42, profile: "Work", tabs: ["https://work.test/upload"])] + more)
    }

    private func plan(_ flags: [String], on fake: Fake) async throws -> UploadCommand.NativeUploadPlan {
        let command = try UploadCommand.parse(["--native", "#file", "/tmp/a.txt"] + flags)
        return try await fake.drive { try await command.nativeUploadPlan(expandedPath: "/tmp/a.txt", notice: { _ in }) }
    }

    // spectra-scenario: file-upload / Native upload holds one window / the order of the windows changes
    func testTheWindowIsTheOneThatWasFoundAlsoWhenTheOrderChanges() async throws {
        for flags in [["--profile", "Work"], ["--profile", "Work", "--url", "work.test"], ["--profile", "Work", "--window", "1"]] {
            let safari = fake()
            for script in 1...4 { safari.after(script: script) { $0.reverse() } }
            let plan = try await plan(flags, on: safari)
            XCTAssertEqual(plan.windowID, 42, "\(flags)")
            XCTAssertEqual(plan.profile, "Work")
            XCTAssertFalse(safari.scripts(afterFirst: { Fake.isAnchor($0) || Fake.isEnumeration($0) }).contains(where: Fake.namesAPosition), "\(flags): \(safari.transcript)")
        }
    }

    func testAPageOfAnotherProfileIsNotTaken() async throws {
        do {
            _ = try await plan(["--profile", "Work", "--url", "personal.test"], on: fake())
            XCTFail("the page belongs to another profile")
        } catch SafariBrowserError.documentNotFound(_, let listed) {
            XCTAssertFalse(listed.contains { $0.contains("personal.test") }, "\(listed)")
        }
    }

    func testSeveralPagesThatFitAreRefusedUnlessTheFirstIsAskedFor() async throws {
        let more = [Fake.Window(id: 43, profile: "Work", tabs: ["https://work.test/upload"])]
        do {
            _ = try await plan(["--profile", "Work", "--url", "work.test"], on: fake(more))
            XCTFail("two pages fit")
        } catch SafariBrowserError.ambiguousWindowMatch {}
        let first = try await plan(["--profile", "Work", "--url", "work.test", "--first-match"], on: fake(more))
        XCTAssertEqual(first.windowID, 42)
        XCTAssertEqual(first.constraint?.flag, nil, "the whole address counts then")
    }

    /// Without an id there is nothing to hold on to: no tab is switched and no dialog opened.
    // spectra-scenario: file-upload / Native upload holds one window / Safari does not say which window it is
    func testAWindowWithoutAnIDIsRefused() async throws {
        final class Sent: @unchecked Sendable { var all: [String] = [] }
        let sent = Sent()
        for (page, says) in [("https://work.test/upload", "no file dialog was opened"), (nil, "work.test")] as [(String?, String)] {
            let command = try UploadCommand.parse(["--native", "#file", "/tmp/a.txt", "--window", "2"])
            do {
                _ = try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                        sent.all.append(script)
                        if script == SafariBridge.listAllWindowsScript { return FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://work.test/"])]) }
                        if script.contains("URL of"), let page { return page }
                        throw SafariBrowserError.appleScriptFailed("execution error: x (\(script.contains("URL of") ? -1719 : -1712))")
                    }) { try await command.nativeUploadPlan(expandedPath: "/tmp/a.txt", notice: { _ in XCTFail("no tab is switched") }) }
                }
                XCTFail("the window has no id")
            } catch { XCTAssertTrue(error.localizedDescription.contains(says), "\(error)") }
        }
        XCTAssertFalse(sent.all.contains { $0.contains("set current tab") || $0.contains("set index") }, "\(sent.all)")
    }

    /// The first look at the window's id had no answer, and a later one had: from then on it is the window of that id.
    func testAnIDThatIsReadLaterIsHeldFromThenOn() async throws {
        let safari = fake()
        safari.anchorDoesNotAnswer = true
        let held = try await plan(["--window", "2"], on: safari)
        XCTAssertEqual(held.windowID, 42)
    }
}
