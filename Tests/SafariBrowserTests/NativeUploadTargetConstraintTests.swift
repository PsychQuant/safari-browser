import Foundation
import XCTest
@testable import SafariBrowser

/// #101: what a page has to satisfy just before the file dialog opens. The tab switch and the read before it make the
/// same comparison in AppleScript (`SafariBridge.tabGuardClause`); the worker gets it as data.
final class NativeUploadTargetConstraintTests: XCTestCase {
    private typealias Constraint = NativeUploadTargetConstraint
    private typealias Matcher = SafariBridge.UrlMatcher
    private static let page = "https://a.example/Upload?q=1"

    private func constraint(_ matcher: Matcher, at address: String? = page, firstMatch: Bool = false, windowID: Int? = 42) throws -> Constraint {
        let value = try Constraint.from(.urlMatch(matcher), resolved: .init(
            windowIndex: 1, tabIndexInWindow: nil, windowID: windowID, anchorTabIndex: 2, address: address), firstMatch: firstMatch)
        return try XCTUnwrap(value)
    }

    /// Whether the clause of the scripts lets `url` through, run by the fake Safari.
    private func clauseAllows(_ url: String, _ matcher: Matcher, at address: String, firstMatch: Bool, windowID: Int?) async throws -> Bool {
        let clause = try XCTUnwrap(SafariBridge.tabGuardClause(
            for: .init(windowIndex: 1, tabIndexInWindow: nil, windowID: windowID, anchorTabIndex: 1, address: address), named: .urlMatch(matcher), firstMatch: firstMatch))
        let fake = WindowLevelFakeSafari(windows: [.init(id: 42, profile: "Work", tabs: [url])])
        do {
            _ = try await fake.drive { try await SafariBridge.runAppleScript("tell application \"Safari\"\nset _t to tab 1 of window id 42\n\(clause)\nend tell") }
            return true
        } catch SafariBrowserError.appleScriptFailed(let message) where message.contains("SB_TARGET_CHANGED") {
            return false
        }
    }

    /// One comparison in two forms: both answer the same for every address, flag and way of finding the tab.
    // spectra-scenario: file-upload / The page changes before the file dialog opens / the comparison of the worker
    func testTheComparisonIsTheOneOfTheScripts() async throws {
        let long = "https://a.example/Upload?q=" + String(repeating: "x", count: 2_500)
        let matchers: [Matcher] = [.contains("a.example"), .contains("Upload"), .exact(Self.page), .endsWith("?q=1"), .endsWith("#part"),
                                   .contains("#part"), .contains(""), .regex(try NSRegularExpression(pattern: "Upload"))]
        var allowed = 0, refused = 0
        for address in [Self.page, Self.page + "#part", long, long + "#part"] {
            let shown = [address, Self.page, Self.page + "#other", Self.page + "#part", Self.page + "&r=2", "https://a.example/upload?q=1", "https://a.example/other",
                         "https://b.example/Upload?q=1", "about:blank", long, long + "y", long + "#x", String(long.dropLast(600))]
            for matcher in matchers {
                for firstMatch in [false, true] {
                    for id in [42, nil] as [Int?] {
                        let value = try constraint(matcher, at: address, firstMatch: firstMatch, windowID: id)
                        for url in shown {
                            let clause = try await clauseAllows(url, matcher, at: address, firstMatch: firstMatch, windowID: id)
                            XCTAssertEqual(value.matches(url), clause, "\(matcher.description) first \(firstMatch) id \(String(describing: id))\nfound at \(address)\nshown \(url)")
                            if clause { allowed += 1 } else { refused += 1 }
                        }
                    }
                }
            }
        }
        XCTAssertTrue(allowed > 100 && refused > 100, "\(allowed), \(refused)")
    }

    func testTheSamePageGoesOnAndANeighbourDoesNot() throws {
        let value = try constraint(.contains("a.example"), at: Self.page + "#top")
        XCTAssertTrue(value.matches(Self.page))
        XCTAssertTrue(value.matches(Self.page + "#bottom"))
        XCTAssertFalse(value.matches("https://a.example/other"), "it still has what --url asks for, and is another page")
        XCTAssertFalse(value.matches(Self.page.lowercased()))
        // Of several tabs the first: the whole address.
        let first = try constraint(.contains("a.example"), at: Self.page + "#top", firstMatch: true)
        XCTAssertTrue(first.matches(Self.page + "#top"))
        XCTAssertFalse(first.matches(Self.page))
    }

    /// Two spellings of one letter are two addresses.
    func testTheAddressIsComparedByItsBytes() throws {
        let composed = "https://a.example/caf\u{E9}", decomposed = "https://a.example/cafe\u{301}"
        XCTAssertEqual(composed, decomposed)
        for matcher in [Matcher.contains("a.example"), .regex(try NSRegularExpression(pattern: "a"))] {
            XCTAssertFalse(try constraint(matcher, at: composed).matches(decomposed))
            XCTAssertTrue(try constraint(matcher, at: composed).matches(composed))
        }
    }

    func testATabThatWasNotFoundByItsURLHasNothingToCompare() throws {
        let resolved = SafariBridge.ResolvedWindowTarget(windowIndex: 1, tabIndexInWindow: 2, windowID: 42)
        for target: SafariBridge.TargetDocument in [.frontWindow, .windowIndex(2), .documentIndex(3), .windowTab(window: 2, tabInWindow: 4), .windowID(42, tabInWindow: 2)] {
            XCTAssertNil(try Constraint.from(target, resolved: resolved, firstMatch: false))
        }
    }

    /// The resolution read no address: every page is refused.
    func testWithoutAnAddressNothingIsAllowed() throws {
        for matcher in [Matcher.contains("a"), .regex(try NSRegularExpression(pattern: "a"))] {
            XCTAssertFalse(try constraint(matcher, at: nil).matches(Self.page))
        }
    }

    func testItSurvivesTheWayToTheWorker() throws {
        for matcher in [Matcher.contains("台灣🧪"), .exact(Self.page), .endsWith("1"), .regex(try NSRegularExpression(pattern: "Upload"))] {
            for firstMatch in [false, true] {
                let value = try constraint(matcher, at: "https://a.example/台灣🧪/Upload?q=1", firstMatch: firstMatch)
                XCTAssertEqual(try JSONDecoder().decode(Constraint.self, from: JSONEncoder().encode(value)), value)
            }
        }
        XCTAssertThrowsError(try JSONDecoder().decode(Constraint.self, from: Data(#"{"flag":"script","pattern":"x","address":"a","isCut":false}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(Constraint.self, from: Data(#"{"flag":"contains","pattern":"x"}"#.utf8)))
        XCTAssertFalse(try JSONDecoder().decode(Constraint.self, from: Data(#"{"flag":"contains","address":"a","isCut":false}"#.utf8)).matches("a"))
    }

    /// A pattern that the worker cannot take stops the upload; it is never left out.
    func testAPatternThatIsTooLongIsRefused() throws {
        XCTAssertNoThrow(try constraint(.contains(String(repeating: "x", count: 65_536))))
        XCTAssertThrowsError(try constraint(.contains(String(repeating: "x", count: 65_537))))
        // By the whole address: the pattern is not sent.
        XCTAssertNoThrow(try constraint(.contains(String(repeating: "x", count: 65_537)), firstMatch: true))
    }
}
