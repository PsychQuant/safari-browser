import WebKit
import XCTest
@testable import SafariBrowser

/// #396: `upload --js --frame` puts the file into a file field of a same-origin frame.
///
/// These run the command's own scripts in JavaScriptCore against a small page. That a real WebKit accepts
/// what they do is `UploadFrameWebKitTests`.
final class UploadFrameTests: XCTestCase, @unchecked Sendable {
    /// A page with one frame (`iframe.picker`) and one file field in it, each with its own constructors, so a
    /// test can tell which realm made the file. `log` records the events of the field.
    private static let page = """
        var log = [];
        function realm(name) {
          var w = { name: name };
          w.Uint8Array = Uint8Array;
          w.Blob = function(parts, o) { this.realm = name; this.bytes = parts[0]; this.type = o.type; };
          w.File = function(parts, n, o) { this.realm = name; this.name = n; this.type = o.type; this.size = parts[0].bytes.length; };
          w.DataTransfer = function() { var files = []; this.files = files; this.items = { add: function(f) { files.push(f); } }; };
          w.Event = function(type, o) { this.type = type; this.bubbles = o.bubbles; };
          return w;
        }
        function field(type) {
          return { tagName: 'INPUT', type: type, files: [], dispatchEvent: function(e) {
            log.push(e.type + ':' + (this.files[0] ? this.files[0].realm + '/' + this.files[0].name + '/' + this.files[0].size + '/' + this.files[0].type : 'empty'));
            if (e.type === 'change') this.files = [];
          } };
        }
        var fields = { 'input[type=file]': [field('file')], '.two': [field('file'), field('file')], '.text': [field('text')], '.none': [] };
        function find(table) { return function(s) { if (!(s in table)) throw new SyntaxError('bad selector'); return table[s]; }; }
        var inner = { querySelectorAll: find(fields) };
        var frame = { tagName: 'IFRAME', contentDocument: inner, contentWindow: realm('frame') };
        var foreign = { tagName: 'IFRAME', contentDocument: null, contentWindow: {} };
        var refusing = { tagName: 'IFRAME', get contentDocument() { throw new Error('SecurityError'); } };
        var top_ = realm('top');
        for (var k in top_) { if (k !== 'name' && k !== 'Uint8Array') window[k] = top_[k]; }
        var location = { href: 'https://forms.example/a' };
        function atob(s) {
          var abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/', out = '', bits = 0, n = 0;
          for (var i = 0; i < s.length; i++) { var v = abc.indexOf(s[i]); if (v < 0) break; bits = bits << 6 | v; n += 6; if (n >= 8) { n -= 8; out += String.fromCharCode(bits >> n & 255); } }
          return out;
        }
        var document = {
          querySelectorAll: find({ 'iframe.picker': [frame], 'iframe': [frame, foreign], '#gone': [], '#foreign': [foreign], '#refusing': [refusing], 'div': [{ tagName: 'DIV' }] }),
          querySelector: function(s) { return s === '#top' ? topField : null; }
        };
        var topField = field('file');
        """

    private func upload(_ selector: String, frame: String?, page: FakePage) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a'b.pdf")
        try Data(repeating: 7, count: 5).write(to: file)
        let command = try UploadCommand.parse(["--js", selector, file.path] + (frame.map { ["--frame", $0] } ?? []))
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
            try await command.run(accessibilityProbe: { XCTFail("--js asks for no permission"); return false })
        }
    }

    private func page() -> FakePage {
        let page = FakePage()
        _ = page.evaluate(Self.page)
        return page
    }

    // spectra-scenario: file-upload / A field in a same-origin frame / a picker that empties the field
    func testTheFileIsMadeByTheFrameAndAFieldEmptiedByThePageIsNotAFailure() async throws {
        let page = page()
        try await upload("input[type=file]", frame: "iframe.picker", page: page)
        XCTAssertEqual(page.evaluate("log.join(' ')"), "input:frame/a'b.pdf/5/application/pdf change:frame/a'b.pdf/5/application/pdf")
        XCTAssertEqual(page.evaluate("fields['input[type=file]'][0].files.length"), "0", "the page took the file and emptied the field")
        XCTAssertFalse(page.has("__sbUploadChunks"))
    }

    // spectra-scenario: file-upload / A frame that cannot be used / none, two, another origin, not a frame
    func testAFrameThatCannotBeUsedIsNamedBeforeTheFileIsSent() async throws {
        for (frame, expected) in [
            ("#gone", UploadFrameFailure.frameNotFound("#gone")),
            ("iframe", .severalFrames("iframe", 2)),
            ("div", .notAFrame("div", "DIV")),
            ("#foreign", .frameNotReadable("#foreign")),
            ("#refusing", .frameNotReadable("#refusing")),
            ("[", .badSelector("[")),
        ] {
            let page = page()
            do {
                try await upload("input[type=file]", frame: frame, page: page)
                XCTFail("\(frame) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)") }
            XCTAssertFalse(page.sent.contains { $0.contains("__sbUploadChunks.push") }, "nothing of the file goes to the page for \(frame)")
            XCTAssertEqual(page.evaluate("log.length"), "0")
        }
    }

    // spectra-scenario: file-upload / A field that cannot be used in the frame / none, two, a text field
    func testAFieldThatCannotBeUsedIsNamedBeforeTheFileIsSent() async throws {
        for (selector, expected) in [
            (".none", UploadFrameFailure.fieldNotFound(".none", frame: "iframe.picker")),
            (".two", .severalFields(".two", 2, frame: "iframe.picker")),
            (".text", .notAFileField(".text", frame: "iframe.picker")),
            ("[", .badSelector("[")),
        ] {
            let page = page()
            do {
                try await upload(selector, frame: "iframe.picker", page: page)
                XCTFail("\(selector) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)") }
            XCTAssertFalse(page.sent.contains { $0.contains("__sbUploadChunks.push") })
        }
    }

    func testAFrameThatIsReplacedWhileTheFileIsSentIsCaughtAndTheChunksAreRemoved() async throws {
        let page = page()
        page.beforeRun = { [unowned page] script in
            if script.contains("__sbUploadChunks.push") { _ = page.evaluate("frame.contentDocument = null") }
        }
        do {
            try await upload("input[type=file]", frame: "iframe.picker", page: page)
            XCTFail("used a frame that can no longer be read")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .frameNotReadable("iframe.picker"), "\(error)") }
        XCTAssertFalse(page.has("__sbUploadChunks"))
    }

    func testAFieldThatDoesNotTakeTheFileIsAFailureAndNoEventIsSent() async throws {
        let page = page()
        _ = page.evaluate("Object.defineProperty(fields['input[type=file]'][0], 'files', { get: function() { return []; }, set: function() {} })")
        do {
            try await upload("input[type=file]", frame: "iframe.picker", page: page)
            XCTFail("the field did not take the file")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .fileNotTaken("input[type=file]", frame: "iframe.picker"), "\(error)") }
        XCTAssertEqual(page.evaluate("log.length"), "0")
    }

    func testWithoutFrameTheTopLevelFieldGetsOneChangeEventAsBefore() async throws {
        let page = page()
        try await upload("#top", frame: nil, page: page)
        XCTAssertEqual(page.evaluate("log.join(' ')"), "change:top/a'b.pdf/5/application/pdf")
        XCTAssertFalse(page.sent.contains { $0.contains("contentDocument") })
    }

    // spectra-scenario: file-upload / Combinations that are refused / without --js, a ref, an empty selector
    func testFrameNeedsJSAndRefusesRefs() throws {
        for arguments in [["input", "/tmp/x"], ["input", "/tmp/x", "--native"], ["input", "/tmp/x", "--js", "--native"],
                          ["input", "/tmp/x", "--js", "--allow-hid"], ["@e3", "/tmp/x", "--js"]] {
            XCTAssertThrowsError(try UploadCommand.parse(arguments + ["--frame", "iframe"]), "\(arguments)")
        }
        XCTAssertThrowsError(try UploadCommand.parse(["input", "/tmp/x", "--js", "--frame", "@e1"]))
        XCTAssertThrowsError(try UploadCommand.parse(["input", "/tmp/x", "--js", "--frame", " "]))
        XCTAssertNoThrow(try UploadCommand.parse(["input", "/tmp/x", "--js", "--frame", "iframe"]))
        XCTAssertNoThrow(try UploadCommand.parse(["@e3", "/tmp/x", "--js"]))
    }

    func testMessagesSayWhatToDo() {
        XCTAssertTrue("\(UploadFrameFailure.frameNotReadable("#f"))".contains("another origin"))
        XCTAssertTrue("\(UploadFrameFailure.severalFrames("iframe", 3))".contains("3 elements"))
        XCTAssertEqual(UploadFrameFailure.frameNotFound("#f").localizedDescription, "\(UploadFrameFailure.frameNotFound("#f"))")
    }
}

/// The same scripts in a real WebKit, an off-screen `WKWebView`; no Safari, no server. `make test-upload-frame-webkit`.
final class UploadFrameWebKitTests: XCTestCase, @unchecked Sendable {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["UPLOAD_WEBKIT"] == "1",
                          "starts WebKit processes; run with `make test-upload-frame-webkit`")
    }

    private static let inner = """
        <input id=one type=file><input class=two type=file><input class=two type=file><p id=out></p>\
        <script>one.oninput=function(){out.textContent+='input ';};one.onchange=function(){var f=one.files[0];\
        out.textContent+='change '+(f instanceof File)+' '+f.name+' '+f.size+' '+f.type;f.arrayBuffer().then(function(b){\
        out.textContent+=' '+new Uint8Array(b).reduce(function(a,x){return a+x;},0)+' '+one.files.length;});one.value='';};</script>
        """

    private func load() async throws -> TabPDFWebKitTests.Tab {
        let tab = TabPDFWebKitTests.Tab()
        let srcdoc = Self.inner.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        // A sandboxed frame has an origin of its own, as a frame from another site does.
        await tab.load(html: "<!doctype html><iframe id=same srcdoc=\"\(srcdoc)\"></iframe><iframe id=other sandbox=allow-scripts srcdoc=\"\(srcdoc)\"></iframe>")
        for _ in 0..<600 where tab.evaluate("String(document.readyState==='complete'&&!!document.getElementById('same').contentDocument.getElementById('out'))") != "true" {
            try await Task.sleep(for: .milliseconds(50))
        }
        tab.page.forced = { tab.evaluate($0) }
        return tab
    }

    private func upload(_ selector: String, frame: String, tab: TabPDFWebKitTests.Tab) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString) 報告.pdf")
        try Data(repeating: 1, count: 450_000).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let command = try UploadCommand.parse(["--js", selector, file.path, "--frame", frame])
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.page.respond($0) }) { try await command.run() }
    }

    func testAFieldInASameOriginFrameGetsTheWholeFileAsAFileOfThatFrame() async throws {
        let tab = try await load()
        try await upload("#one", frame: "#same", tab: tab)
        var out = ""
        for _ in 0..<200 {
            out = tab.evaluate("document.getElementById('same').contentDocument.getElementById('out').textContent")
            if out.hasSuffix(" 0") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(out.hasPrefix("input change true "), out)
        XCTAssertTrue(out.hasSuffix(" 報告.pdf 450000 application/pdf 450000 0"), out)
        await tab.close()
    }

    func testAFrameOfAnotherOriginAndTwoFieldsAreRefused() async throws {
        let tab = try await load()
        for (selector, frame, expected) in [("#one", "#other", UploadFrameFailure.frameNotReadable("#other")),
                                            (".two", "#same", .severalFields(".two", 2, frame: "#same")),
                                            ("#one", "iframe", .severalFrames("iframe", 2)), ("#one", "a[", .badSelector("a["))] {
            do {
                try await upload(selector, frame: frame, tab: tab)
                XCTFail("\(frame) \(selector) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)") }
        }
        XCTAssertEqual(tab.evaluate("document.getElementById('same').contentDocument.getElementById('out').textContent"), "")
        await tab.close()
    }
}
