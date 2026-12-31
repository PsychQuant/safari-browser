import AppKit
import XCTest
@testable import SafariBrowser

/// Exercise the same lease, representation and lock code on launch daemons without a pasteboard server.
/// The hosted macOS job requires the real service and must fail if it cannot read its private board.
@MainActor
protocol UploadTestPasteboard: UploadPasteboard {
    func releaseGlobally()
    @discardableResult func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool
    func string(forType type: NSPasteboard.PasteboardType) -> String?
    var fileURLs: [URL]? { get }
}

extension NSPasteboard: UploadTestPasteboard {
    var fileURLs: [URL]? { readObjects(forClasses: [NSURL.self]) as? [URL] }
}

@MainActor
enum UploadTestBoards {
    private static let hasService: Bool = {
        let probe = NSPasteboard(name: .init("upload-probe-" + UUID().uuidString))
        defer { probe.releaseGlobally() }
        probe.clearContents()
        let ok = probe.setString("probe", forType: .string) && probe.string(forType: .string) == "probe"
        if !ok && ProcessInfo.processInfo.environment["SAFARI_BROWSER_REQUIRE_PASTEBOARD"] == "1" {
            XCTFail("The macOS integration job requires a working private NSPasteboard")
        }
        if !ok { print("Private pasteboard unavailable, exercising the in-memory upload board") }
        return ok
    }()

    static func make(name: NSPasteboard.Name = .init("upload-" + UUID().uuidString)) -> any UploadTestPasteboard {
        precondition(name != .general)
        if hasService { return NSPasteboard(name: name) }
        return MemoryBoard(name: name)
    }

    private final class MemoryBoard: UploadTestPasteboard {
        let name: NSPasteboard.Name
        init(name: NSPasteboard.Name) { self.name = name }
        var changeCount = 0
        var pasteboardItems: [NSPasteboardItem]? = []
        var types: [NSPasteboard.PasteboardType]? { pasteboardItems?.flatMap { $0.types } }

        @discardableResult func clearContents() -> Int {
            changeCount += 1
            pasteboardItems = []
            return changeCount
        }
        func releaseGlobally() { clearContents() }
        func setString(_ string: String, forType type: NSPasteboard.PasteboardType) -> Bool {
            let item = NSPasteboardItem()
            return item.setString(string, forType: type) && writeObjects([item])
        }
        func string(forType type: NSPasteboard.PasteboardType) -> String? {
            pasteboardItems?.first?.string(forType: type)
        }
        var fileURLs: [URL]? {
            pasteboardItems?.compactMap { $0.string(forType: .fileURL).flatMap { URL(string: $0) } }
        }
        func writeObjects(_ objects: [any NSPasteboardWriting]) -> Bool {
            var next: [NSPasteboardItem] = []
            for object in objects {
                let item = NSPasteboardItem()
                if let source = object as? NSPasteboardItem {
                    for type in source.types {
                        guard let data = source.data(forType: type), item.setData(data, forType: type) else { return false }
                    }
                } else if let url = object as? NSURL, url.isFileURL {
                    guard item.setString(url.absoluteString, forType: .fileURL) else { return false }
                } else { return false }
                next.append(item)
            }
            pasteboardItems = next
            return true
        }
    }
}
