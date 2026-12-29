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
          return { tagName: 'INPUT', localName: 'input', namespaceURI: 'http://www.w3.org/1999/xhtml', type: type, files: [], dispatchEvent: function(e) {
            log.push(e.type + (e.bubbles ? ':' : '(does not bubble):') + (this.files[0] ? this.files[0].realm + '/' + this.files[0].name + '/' + this.files[0].size + '/' + this.files[0].type : 'empty'));
            if (e.type === 'change') this.files = [];
          } };
        }
        var fields = { 'input[type=file]': [field('file')], '.two': [field('file'), field('file')], '.text': [field('text')], '.none': [], '.xml': [Object.assign(field('file'), { namespaceURI: 'urn:x' })], '.other': [Object.assign(field('file'), { localName: 'x:input' })] };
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
          querySelectorAll: find({ 'iframe.picker': [frame], 'iframe': [frame, foreign], '#gone': [], '#foreign': [foreign], '#refusing': [refusing], 'div': [{ tagName: 'DIV' }], '#svg': [{ tagName: 'iframe' }] }),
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
            try await command.run()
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
        let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
        do { try await upload("input[type=file]", frame: "iframe.picker", page: page) } catch { _ = err.stop(); throw error }
        XCTAssertEqual(err.stop(), "Gave a'b.pdf (5 bytes) to input[type=file] in the frame iframe.picker. Look at the page to see what it did with the file.\n")
        XCTAssertEqual(page.evaluate("log.join(' ')"), "input:frame/a'b.pdf/5/application/pdf change:frame/a'b.pdf/5/application/pdf")
        XCTAssertEqual(page.evaluate("fields['input[type=file]'][0].files.length"), "0", "the page took the file and emptied the field")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [], "the chunks are removed")
    }

    // spectra-scenario: file-upload / A frame that cannot be used / none, two, another origin, not a frame
    func testAFrameThatCannotBeUsedIsNamedBeforeTheFileIsSent() async throws {
        for (frame, expected) in [
            ("#gone", UploadFrameFailure.frameNotFound("#gone")),
            ("iframe", .severalFrames("iframe", 2)),
            ("div", .notAFrame("div", "DIV")),
            ("#svg", .notAFrame("#svg", "iframe")),
            ("#foreign", .frameNotReadable("#foreign")),
            ("#refusing", .frameNotReadable("#refusing")),
            ("[", .badSelector("[")),
        ] {
            let page = page()
            do {
                try await upload("input[type=file]", frame: frame, page: page)
                XCTFail("\(frame) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)"); UploadFrameTests.assertSaysWhatIsWrong(error) }
            XCTAssertFalse(page.sent.contains { $0.contains(".parts.push(") }, "nothing of the file goes to the page for \(frame)")
            XCTAssertEqual(page.evaluate("log.length"), "0")
        }
    }

    // spectra-scenario: file-upload / A field that cannot be used in the frame / none, two, a text field
    func testAFieldThatCannotBeUsedIsNamedBeforeTheFileIsSent() async throws {
        for (selector, expected) in [
            (".none", UploadFrameFailure.fieldNotFound(".none", frame: "iframe.picker")),
            (".two", .severalFields(".two", 2, frame: "iframe.picker")),
            (".text", .notAFileField(".text", frame: "iframe.picker")),
            (".xml", .notAFileField(".xml", frame: "iframe.picker")), (".other", .notAFileField(".other", frame: "iframe.picker")),
            ("[", .badSelector("[")),
        ] {
            let page = page()
            do {
                try await upload(selector, frame: "iframe.picker", page: page)
                XCTFail("\(selector) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)"); UploadFrameTests.assertSaysWhatIsWrong(error) }
            XCTAssertFalse(page.sent.contains { $0.contains(".parts.push(") })
        }
    }

    func testAFrameThatIsReplacedWhileTheFileIsSentIsCaughtAndTheChunksAreRemoved() async throws {
        let page = page()
        page.beforeRun = { [unowned page] script in
            if script.contains(".parts.push(") { _ = page.evaluate("frame.contentDocument = null") }
        }
        do {
            try await upload("input[type=file]", frame: "iframe.picker", page: page)
            XCTFail("used a frame that can no longer be read")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .frameNotReadable("iframe.picker"), "\(error)") }
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [], "the chunks are removed")
    }

    // spectra-scenario: file-upload / The page changes while the file is sent / a new page, a new field
    func testAPageOrAFieldThatIsReplacedWhileTheFileIsSentGetsNothing() async throws {
        for (change, expected) in [
            ("fields['input[type=file]'] = [field('file')]", UploadFrameFailure.fieldReplaced("input[type=file]", frame: "iframe.picker")),
            ("fields['input[type=file]'][0].moved = 1; frame.contentDocument = Object.assign({}, frame.contentDocument)",
             .fieldReplaced("input[type=file]", frame: "iframe.picker")),
            ("reload", .pageReplaced),
        ] {
            let page = page()
            page.beforeRun = { [unowned page] script in
                guard script.contains(".parts.push(") else { return }
                if change == "reload" { page.replaceDocument(); _ = page.evaluate(Self.page) } else { _ = page.evaluate(change) }
            }
            do {
                try await upload("input[type=file]", frame: "iframe.picker", page: page)
                XCTFail("\(change)")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)"); UploadFrameTests.assertSaysWhatIsWrong(error) }
            XCTAssertEqual(page.evaluate("log.length"), "0")
            XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
        }
    }

    /// Two uploads in one page at the same time: each field gets its own file.
    func testAnotherUploadInThePageDoesNotMixItsChunksIn() async throws {
        let page = page()
        _ = page.evaluate("fields['#a'] = [field('file')]; fields['#b'] = [field('file')]")
        let evaluate: (String) async throws -> String = { page.evaluate($0) ?? "" }
        let first = UploadFrame(selector: "#a", frame: "iframe.picker", fileName: "a", mimeType: "t/a")
        let second = UploadFrame(selector: "#b", frame: "iframe.picker", fileName: "b", mimeType: "t/b")
        var started = false
        try await first.upload(Data(repeating: 1, count: 9).base64EncodedString(), chunkSize: 4) { script in
            if script.contains(".parts.push("), !started {
                started = true
                try await second.upload(Data(repeating: 2, count: 6).base64EncodedString(), chunkSize: 4, evaluate: evaluate)
            }
            return try await evaluate(script)
        }
        XCTAssertEqual(page.evaluate("log.join(' ')"), "input:frame/b/6/t/b change:frame/b/6/t/b input:frame/a/9/t/a change:frame/a/9/t/a")
    }

    /// The words of the spec's scenarios in what the person reads.
    static func assertSaysWhatIsWrong(_ error: Error, line: UInt = #line) {
        let words: [String]
        switch error as? UploadFrameFailure {
        case .badSelector(let s): words = ["Not a valid CSS selector", s]
        case .frameNotFound(let f): words = ["No frame matches", f]
        case .severalFrames(let f, let n): words = [f, "matches \(n) elements"]
        case .notAFrame(let f, _): words = [f, "not a frame"]
        case .frameNotReadable(let f): words = ["may not read the content of the frame \(f)", "another origin", "still loading", "by hand"]
        case .fieldNotFound(let s, let f): words = ["No element matches", s, f]
        case .severalFields(let s, let n, let f): words = [s, f, "matches \(n) elements"]
        case .notAFileField(let s, let f): words = [s, f, "not a file field"]
        case .fileNotTaken(let s, let f): words = [s, f, "did not take the file"]
        case .fieldReplaced(let s, let f): words = [s, f, "was replaced"]
        case .pageReplaced: words = ["The data of this upload is no longer in the page"]
        case .incomplete: words = ["only part of the file reached the page"]
        case nil: words = ["(another error)"]
        }
        for word in words { XCTAssertTrue(error.localizedDescription.contains(word), "\(word): \(error.localizedDescription)", line: line) }
    }

    func testWhatIsPrintedStaysOneLineAndKeepsNamesApart() {
        XCTAssertEqual(UploadFrame.oneLine("a\nb\u{1B}[31m\u{2028}報告 é.pdf"), "a\\u{a}b\\u{1b}[31m\\u{2028}報告 é.pdf")
        // spectra-scenario: file-upload / A line that names a file or a selector / a line break and its written form
        // Two names never print the same, and a selector with an escape in it prints as it was typed.
        XCTAssertEqual(UploadFrame.oneLine(#"a\u{a}b"#), #"a\\u{a}b"#)
        XCTAssertEqual(UploadFrame.oneLine(#"#a\:b, \\d"#), #"#a\:b, \\d"#)
        for same in [#"a\ub"#, #"\u0041{"#, #"\u"#, #"\\u x"#] { XCTAssertEqual(UploadFrame.oneLine(same), same, "no brace after the u") }
        let names = ["\n", #"\u{a}"#, "\\\n", #"\\u{a}"#, #"\\\u{a}"#, "\\\\\n", "\n\n", #"\u{a}"# + "\n", "u{a}"]
        XCTAssertEqual(Set(names.map(UploadFrame.oneLine)).count, names.count, "\(names.map(UploadFrame.oneLine))")
    }

    func testAnErrorWritesControlCharactersOut() async throws {
        do {
            try await upload("input[type=file]", frame: "#gone\u{1B}[2J", page: page())
            XCTFail("no such frame")
        } catch { XCTAssertFalse(error.localizedDescription.unicodeScalars.contains("\u{1B}"), error.localizedDescription) }
    }

    func testTheLineAfterAnUploadIsOneLineWhateverTheFileIsCalled() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)a\nb\u{1B}.pdf")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let page = page(), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
        do {
            try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                try await UploadCommand.parse(["--js", "input[type=file]", file.path, "--frame", "iframe.picker"]).run()
            }
        } catch { _ = err.stop(); throw error }
        let said = err.stop()
        XCTAssertTrue(said.contains("a\\u{a}b\\u{1b}.pdf (1 bytes)"), said)
        XCTAssertEqual(said.filter { $0 == "\n" }.count, 1, said)
    }

    /// The page's `DataTransfer` may put another file in.
    func testAnotherFileInTheFieldIsNotTakenForThisOne() async throws {
        let page = page()
        _ = page.evaluate("var P = frame.contentWindow.DataTransfer; frame.contentWindow.DataTransfer = function() { var t = new P(), add = t.items.add; t.items.add = function(f) { add.call(this, Object.assign({}, f)); }; return t; }")
        do {
            try await upload("input[type=file]", frame: "iframe.picker", page: page)
            XCTFail("another file was given")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .fileNotTaken("input[type=file]", frame: "iframe.picker"), "\(error)") }
        XCTAssertEqual(page.evaluate("log.length"), "0")
        XCTAssertEqual(page.evaluate("fields['input[type=file]'][0].files.length"), "0", "the field is as it was")
    }

    /// The constructors are the page's own code: the field may be another one after they ran.
    func testAFieldThatAConstructorReplacesGetsNothing() async throws {
        for change in ["fields['input[type=file]'] = [field('file')]", "frame.contentDocument = Object.assign({}, inner)"] {
            let page = page()
            _ = page.evaluate("var old = fields['input[type=file]'][0], P = frame.contentWindow.DataTransfer; frame.contentWindow.DataTransfer = function() { \(change); return new P(); }")
            do {
                try await upload("input[type=file]", frame: "iframe.picker", page: page)
                XCTFail(change)
            } catch { XCTAssertEqual(error as? UploadFrameFailure, .fieldReplaced("input[type=file]", frame: "iframe.picker"), "\(error)") }
            XCTAssertEqual(page.evaluate("log.length + old.files.length"), "0")
        }
    }

    /// Pieces that are smaller than what was asked for are put together, and nothing past the limit is asked for.
    func testAFileThatComesInPiecesIsReadWhole() {
        var file = Data((0..<10).map { UInt8($0) })
        let piece: (Int) -> Data? = { asked in
            defer { file = Data(file.dropFirst(min(asked, 3))) }
            return file.prefix(min(asked, 3))
        }
        XCTAssertEqual(UploadFrame.read(upTo: 7, from: piece), Data((0..<7).map { UInt8($0) }))
        XCTAssertEqual(UploadFrame.read(upTo: 100, from: piece), Data((7..<10).map { UInt8($0) }))
    }

    /// The files are there and go through the command. What cannot be read tells when it is said: the size is refused before
    /// the file is read, and the warning comes after it was.
    // spectra-scenario: file-upload / A field in a same-origin frame / a file above 5 MB
    func testFilesOf5And6And11MB() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for megabytes in [5, 6, 11] {
            let file = folder.appendingPathComponent("\(megabytes)")
            try Data(count: megabytes * 1_048_576).write(to: file)
            for readable in [true, false] {
                try FileManager.default.setAttributes([.posixPermissions: readable ? 0o600 : 0], ofItemAtPath: file.path)
                for options in [["--js", "--frame", "#gone"], ["--js"], []] {
                    let page = page(), err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO), what = "\(megabytes) MB, readable: \(readable), \(options)"
                    page.forced = { _ in "" } // nothing the command can go on with
                    var failure = "", asked = 0
                    page.beforeRun = { if $0.contains("do JavaScript") { asked += 1 } }
                    err.start()
                    do {
                        // With --js the size is refused when the command is parsed.
                        let command = try UploadCommand.parse(["#top", file.path] + options)
                        try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await command.run() }
                        XCTFail(what)
                    } catch { failure = UploadCommand.message(for: error) }
                    let said = err.stop()
                    XCTAssertEqual(asked > 0, megabytes < 11 && readable, "\(what): \(failure)")
                    XCTAssertEqual(said.contains("File is "), megabytes == 6 && readable, "\(what): \(said)")
                    XCTAssertEqual(said.contains("File is 6.0 MB"), megabytes == 6 && readable, "\(what): \(said)")
                    XCTAssertFalse(said.contains("--native"), "\(what): \(said)")
                    XCTAssertEqual(failure.contains("capped at 10 MB (file is 11.0 MB)"), megabytes == 11, "\(what): \(failure)")
                    XCTAssertEqual(failure.contains("safari-browser upload --native"), megabytes == 11 && !options.contains("--frame"), "\(what): \(failure)")
                }
            }
        }
    }

    /// 5 to 10 MB is slow and more is refused, and `--native` is no way out inside a frame.
    func testTheAdviceAboutABigFileFitsTheFrame() throws {
        let inFrame = try UploadCommand.parse(["input", "/no/such/file", "--js", "--frame", "iframe"])
        let inPage = try UploadCommand.parse(["input", "/no/such/file"])
        for command in [inFrame, inPage] { XCTAssertNil(try command.jsSizeNotice(size: 5 * 1_048_576)) }
        let slow = try XCTUnwrap(inFrame.jsSizeNotice(size: 6 * 1_048_576))
        XCTAssertTrue(slow.contains("6.0 MB") && !slow.contains("--native"), slow)
        // Nor is a file dialog advised where the file still goes through JavaScript: it takes the person's screen (#494).
        XCTAssertEqual(try inPage.jsSizeNotice(size: 6 * 1_048_576), slow)
        XCTAssertThrowsError(try inFrame.jsSizeNotice(size: 11 * 1_048_576)) {
            XCTAssertTrue("\($0)".contains("--native cannot reach a field inside a frame") && !"\($0)".contains("safari-browser upload --native"), "\($0)")
        }
        XCTAssertThrowsError(try inPage.jsSizeNotice(size: 11 * 1_048_576)) { XCTAssertTrue("\($0)".contains("safari-browser upload --native"), "\($0)") }
    }

    /// The command that the error suggests is copied into a shell, with whatever the file is called.
    // spectra-scenario: file-upload / A command that an error suggests / a name with quotes and a command in it
    // spectra-scenario: file-upload / A command that an error suggests / names that a reader of whole characters gets wrong
    func testTheSuggestedCommandNamesTheFileAndNothingElse() async throws {
        func suggested(_ selector: String, _ path: String) throws -> String {
            var text = ""
            XCTAssertThrowsError(try UploadCommand.parse(["--", selector, path]).jsSizeNotice(size: 11 * 1_048_576)) { text = "\($0)" }
            return try XCTUnwrap(text.split(separator: "\n").first { $0.contains("safari-browser upload --native") }).trimmingCharacters(in: .whitespaces)
        }
        let selector = #"input[name="f"]"#
        for path in ["/no/such/a b.bin", #"/no/such/$(printf x)`printf y`"z"'\.bin"#, "/no/such/'", "/no/such/報告.bin", "-big.bin", "/no/such/x'\u{301};echo INJECTED;'", "/no/such/'\u{FF9E}"] {
            let line = try suggested(selector, path)
            let words = line.replacingOccurrences(of: "PATTERN", with: "example.com").dropFirst("safari-browser ".count)
            let read = try await SafariBridge.runShell("/bin/sh", ["-c", "for w in \(words); do printf '%s\\n' \"$w\"; done"]).components(separatedBy: "\n")
            XCTAssertEqual(read.map { Array($0.utf8) }, ["upload", "--native", "--url", "example.com", "--", selector, path].map { Array($0.utf8) }, line)
            // The command takes them for what they are, also a name that looks like an option.
            let again = try UploadCommand.parse(Array(read.dropFirst()))
            XCTAssertEqual([again.selector, again.filePath], [selector, path])
        }
        XCTAssertEqual(try suggested("input", "/no/such/a\nb.bin"), "safari-browser upload --native --url PATTERN -- 'input' FILE")
        XCTAssertEqual(try suggested("input,\nselect", "/no/such/a.bin"), "safari-browser upload --native --url PATTERN -- SELECTOR '/no/such/a.bin'")
    }

    /// The size is that of the file that is read. A link can be pointed at another one after it was checked.
    // spectra-scenario: file-upload / A file above 5 MB behind a link that changes / the note
    func testTheNoteAboutAFileAbove5MBIsAboutTheFileThatIsRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let small = folder.appendingPathComponent("small"), large = folder.appendingPathComponent("large"), link = folder.appendingPathComponent("link")
        try Data(count: 5).write(to: small); try Data(count: 6 * 1_048_576).write(to: large)
        for (first, second, notes) in [(small, large, 1), (large, large, 1), (large, small, 0), (small, small, 0)] {
            // The last one has no --js: the command takes the same way by itself (#494).
            // It checks the size when it starts, so the link is changed after that, when Safari is asked for the window.
            for options in [["--js", "--frame", "#gone"], ["--js"], ["--window", "1"]] {
                try? FileManager.default.removeItem(at: link)
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: first)
                let err = JSCommandRoundTripTests.FDCapture(STDERR_FILENO); err.start()
                let page = page()
                page.forced = { _ in FileHandle.standardError.write(Data("<script>".utf8)); return "" }   // nothing the command can go on with
                var asked = 0
                func change() throws {
                    try FileManager.default.removeItem(at: link)
                    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: second)
                }
                page.beforeRun = { script in
                    asked += 1
                    guard asked == 1, !options.contains("--js") else { return }
                    XCTAssertFalse(script.contains("do JavaScript"), script)
                    do { try change() } catch { XCTFail("\(error)") }
                }
                do {
                    let command = try UploadCommand.parse(["#top", link.path] + options)
                    if options.contains("--js") { try change() }
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await command.run() }
                    XCTFail("nothing answered")
                } catch {}
                let said = err.stop()
                XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), second.path, "the link was changed: \(options)")
                XCTAssertEqual(said.components(separatedBy: "File is 6.0 MB").count - 1, notes, "\(first.lastPathComponent), then \(second.lastPathComponent), \(options): \(said)")
                XCTAssertTrue(said.contains("<script>"), said)
                XCTAssertFalse(said.drop { $0 != "<" }.contains("File is"), "the note comes before anything is sent: \(said)")
            }
        }
    }

    // spectra-scenario: file-upload / A file above 5 MB behind a link that changes / closed when it was read
    func testTheFileIsClosedWhenItWasRead() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("closed-\(UUID().uuidString)")
        try Data(count: 5).write(to: file); defer { try? FileManager.default.removeItem(at: file) }
        func isOpen() -> Bool {
            (0..<Int32(getdtablesize())).contains { fd in
                var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
                return fcntl(fd, F_GETPATH, &path) == 0 && String(cString: path).hasSuffix(file.lastPathComponent)
            }
        }
        try autoreleasepool {
            XCTAssertEqual(try UploadFrame.read(file.path, upTo: 9).count, 5)
            XCTAssertFalse(isOpen())
            let open = try FileHandle(forReadingFrom: file); XCTAssertTrue(isOpen(), "the check sees an open file"); try open.close()
        }
    }

    // spectra-scenario: file-upload / A file that --js does not send / a pipe
    /// Not a file with bytes of its own: the field keeps what it has, with and without a frame.
    func testAPipeAFolderAndAFileThatCannotBeReadAreRefused() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipe = folder.appendingPathComponent("pipe"), secret = folder.appendingPathComponent("secret")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0) // nobody writes to it: opening it the usual way waits for ever
        XCTAssertTrue(FileManager.default.createFile(atPath: secret.path, contents: Data([1]), attributes: [.posixPermissions: 0]))
        // The name of the folder is written as `--frame` writes names, with and without a frame.
        // spectra-scenario: file-upload / A file that --js does not send / the name in the error
        let named = folder.appendingPathComponent("a\nb\\u{a}c"), closed = folder.appendingPathComponent("d\ne")
        try FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: closed.path, contents: Data([1]), attributes: [.posixPermissions: 0]))
        for (path, says) in [(named.path, #"/a\u{a}b\\u{a}c is not a regular file"#), (closed.path, #"/d\u{a}e cannot be read"#), (pipe.path, "is not a regular file"), (folder.path, "is not a regular file"), ("/dev/null", "is not a regular file"),
                             (secret.path, "cannot be read: Permission denied")] {
            for frame in [["--frame", "iframe.picker"], []] {
                let page = page()
                let command = try UploadCommand.parse(["--js", frame.isEmpty ? "#top" : "input[type=file]", path] + frame)
                do {
                    try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
                        try await command.run()
                    }
                    XCTFail("\(path) was sent")
                } catch {
                    XCTAssertTrue("\(error)".contains(says), "\(path): \(error)")
                    XCTAssertEqual(UploadCommand.exitCode(for: error), .failure, "the command was written correctly")
                    XCTAssertFalse(UploadCommand.fullMessage(for: error).contains("Usage:"))
                }
                XCTAssertEqual(page.sent, [], path)
            }
        }
    }

    /// A handler of `input` may take the frame's constructors away; `change` still follows.
    func testAHandlerOfTheFirstEventCannotStopTheSecond() async throws {
        let page = page()
        _ = page.evaluate("var win = frame.contentWindow, d = fields['input[type=file]'][0].dispatchEvent; fields['input[type=file]'][0].dispatchEvent = function(e) { win.Event = undefined; var r = d.apply(this, [e]); this.dispatchEvent = function() { return true; }; Function.prototype.call = function() { return true; }; return r; }")
        try await upload("input[type=file]", frame: "iframe.picker", page: page)
        XCTAssertEqual(page.evaluate("log.length"), "2")
    }

    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / a field in a frame
    func testOnlyTheRemovalOfTheChunksIsOwedToThePage() async throws {
        let page = page(), frame = UploadFrame(selector: "input[type=file]", frame: "iframe.picker", fileName: "a", mimeType: "t/a")
        var marked: [String] = [], unmarked = 0
        do {
            try await frame.upload("AAAABBBB", chunkSize: 4) {
                if DaemonRequestContext.isCleaningUp { marked.append($0) } else { unmarked += 1 }
                if $0.contains("'BBBB'") { throw SafariBrowserError.appleScriptFailed("lost") }
                return page.evaluate($0) ?? ""
            }
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("lost"), "\(error)") }
        XCTAssertEqual(marked, [frame.removeScript])
        XCTAssertEqual(unmarked, 3, "the slot and the two chunks")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    /// The command itself: the removal goes to the tab the chunks went to, without a lookup.
    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / a field in a frame of a tab named by its address
    func testTheRemovalInAFrameNeedsNoLookup() async throws {
        final class Sent: @unchecked Sendable { private let lock = NSLock(); private var all: [String] = []
            var scripts: [String] { lock.withLock { all } }; func add(_ s: String) { lock.withLock { all.append(s) } } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.pdf"), page = page(), sent = Sent()
        try Data(repeating: 7, count: 5).write(to: file)
        let windows = FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://other.example/", "https://forms.example/a"], currentTab: 1)])
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    sent.add(script)
                    if script.contains("set windowCount to count of windows") { return windows }
                    guard script.contains("do JavaScript") else { return "https://forms.example/a" }
                    let answer = try page.respond(script)
                    if script.contains(".parts.push(") { throw SafariBrowserError.appleScriptFailed("lost") }
                    return answer
                }) { try await UploadCommand.parse(["--js", "input[type=file]", file.path, "--frame", "iframe.picker", "--url", "forms.example"]).run() }
            }
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("lost"), "\(error)") }
        let failed = try XCTUnwrap(sent.scripts.lastIndex { $0.contains(".parts.push(") }), after = Array(sent.scripts[(failed + 1)...])
        XCTAssertEqual(after.count, 1, "\(after)")
        XCTAssertTrue(after.last?.contains("in tab 2 of window id 7") == true, "\(after)")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    /// The slot was made and its answer was lost: no script has said where the tab is, so the removal looks it up.
    // spectra-scenario: file-upload / The upload fails after a part of the file reached the page / the first script was lost
    func testTheRemovalAfterAFirstScriptThatWasLostLooksTheTabUp() async throws {
        final class Sent: @unchecked Sendable { private let lock = NSLock(); private var all: [(String, Bool)] = []
            var scripts: [(String, Bool)] { lock.withLock { all } }
            func add(_ s: String) { lock.withLock { all.append((s, DaemonRequestContext.isCleaningUp)) } } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.pdf"), page = page(), sent = Sent()
        try Data(repeating: 7, count: 5).write(to: file)
        let windows = FakeEnumeration.sourceForm([.titledTabs(id: 7, profile: "Work", urls: ["https://other.example/", "https://forms.example/a"], currentTab: 1)])
        do {
            try await DaemonRequestContext.$current.withValue(DaemonRequestContext(probe: { _ in .clear }, environment: [:])) {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let first = !sent.scripts.contains { $0.0.contains("do JavaScript") }
                    sent.add(script)
                    if script.contains("set windowCount to count of windows") { return windows }
                    guard script.contains("do JavaScript") else { return "https://forms.example/a" }
                    let answer = try page.respond(script)
                    if first { throw SafariBrowserError.appleScriptFailed("lost") }
                    return answer
                }) { try await UploadCommand.parse(["--js", "input[type=file]", file.path, "--frame", "iframe.picker", "--url", "forms.example"]).run() }
            }
            XCTFail("reported success")
        } catch { XCTAssertTrue("\(error)".contains("lost"), "\(error)") }
        let owed = sent.scripts.filter(\.1).map(\.0)
        XCTAssertEqual(owed.count, 2, "the lookup and the removal: \(owed)")
        XCTAssertTrue(owed.first?.contains("set windowCount to count of windows") == true, "\(owed)")
        XCTAssertTrue(owed.last?.contains("tab 2 of window id 7") == true, "\(owed)")
        XCTAssertEqual(page.keys(withPrefix: "__sb"), [])
    }

    func testChunksThatDoNotAllArriveAndAFailingCallLeaveNothingBehind() async throws {
        let page = page()
        let frame = UploadFrame(selector: "input[type=file]", frame: "iframe.picker", fileName: "a", mimeType: "t/a")
        do {
            try await frame.upload("AAAAAAAA", chunkSize: 4) { $0.contains("'AAAA'") && page.evaluate("window.lost") == nil ? { _ = page.evaluate("window.lost = 1"); return "OK" }() : page.evaluate($0) ?? "" }
            XCTFail("a chunk was lost")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .incomplete) }
        // The last one: no later chunk has a number that would not fit.
        do {
            try await frame.upload("AAAABBBB", chunkSize: 4) { $0.contains("'BBBB'") ? "OK" : page.evaluate($0) ?? "" }
            XCTFail("the last chunk was lost")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .incomplete) }
        // The first one twice and the second not at all: the length is right, the content is not.
        do {
            try await frame.upload("AAAABBBB", chunkSize: 4) { page.evaluate($0.contains("'BBBB'") ? $0.replacingOccurrences(of: "'BBBB'", with: "'AAAA'").replacingOccurrences(of: "!== 1)", with: "!== 0)") : $0) ?? "" }
            XCTFail("the first chunk stood in for the second")
        } catch { XCTAssertEqual(error as? UploadFrameFailure, .incomplete) }
        // What a daemon's client says when the time is over, and when the connection was lost for another reason.
        let late = DaemonClient.Error.requestOutcomeUnknown(DaemonClient.Error.ioError(DaemonClient.Error.timedOut).description)
        for (failure, busy) in [(SafariBrowserError.appleScriptFailed("x"), false), (SafariBrowserError.processTimedOut(command: "x", seconds: 1), true),
                                (late, true), (DaemonClient.Error.requestOutcomeUnknown("daemon io error: read: Connection reset by peer"), false)] as [(Error, Bool)] {
          XCTAssertEqual(page.keys(withPrefix: "__sb"), [], "nothing is left by what went before")
          do {
            try await frame.upload("AAAAAAAA", chunkSize: 4) {
                if $0.contains(".parts.push("), page.evaluate("window.\(frame.slot.key).parts.length") == "1" { throw failure }
                return page.evaluate($0) ?? ""
            }
            XCTFail("the call failed")
          } catch { XCTAssertEqual("\(error)", "\(failure)") }
          XCTAssertEqual(page.keys(withPrefix: "__sb"), busy ? ["\(frame.slot.key)"] : [], "\(failure): a page that did not answer is not asked again")
          _ = page.evaluate(frame.removeScript)
        }
        XCTAssertEqual(page.evaluate("log.length"), "0")
    }

    /// What is missing is said first, also when the field is gone too, and a page that answers nothing is said to.
    func testAMissingChunkAMissingSlotAndNoAnswerAreToldApart() async throws {
        let page = page()
        let frame = UploadFrame(selector: "input[type=file]", frame: "iframe.picker", fileName: "a", mimeType: "t/a")
        func fail(_ answer: @escaping (String) -> String) async -> String {
            do { try await frame.upload("AAAABBBB", chunkSize: 4, evaluate: { answer($0) }); return "no failure" } catch { return "\(error)" }
        }
        let missing = await fail { script in
            if script.contains("'BBBB'") { _ = page.evaluate("var kept = fields['input[type=file]']; fields['input[type=file]'] = []"); return "OK" }
            return page.evaluate(script) ?? ""
        }
        XCTAssertEqual(missing, "\(UploadFrameFailure.incomplete)")
        _ = page.evaluate("fields['input[type=file]'] = kept")
        let gone = await fail { script in
            if script.contains("'BBBB'") { _ = page.evaluate("delete window.\(frame.slot.key)") }
            return page.evaluate(script) ?? ""
        }
        XCTAssertTrue(gone.contains("no longer in the page") && gone.contains("ten minutes"), gone)
        let silent = await fail { $0.contains("'BBBB'") ? "" : page.evaluate($0) ?? "" }
        XCTAssertTrue(silent.contains("the page did not answer"), silent)
    }

    /// Without `--frame` the chunks are in a slot too, and a busy page is not asked twice there either.
    func testAPageThatDidNotAnswerADaemonIsNotAskedToRemoveTheChunks() async throws {
        for frame in ["iframe.picker", nil] {
            let page = page()
            do {
                try await DaemonRequestContext.$appleScriptRunner.withValue({ script in
                    let reply = try page.respond(script)
                    if script.contains(".parts.push(") || script.contains(".chunks[0] =") { throw DaemonClient.Error.requestOutcomeUnknown("daemon io error: timeout") }
                    return reply
                }) { try await self.send(page: page, frame: frame) }
                XCTFail("the time was over")
            } catch DaemonClient.Error.requestOutcomeUnknown {}
            XCTAssertEqual(page.sent.filter { $0.contains("delete window.__sbr_") && !$0.contains("function") }, [], "\(frame ?? "no frame")")
        }
    }

    private func send(page: FakePage, frame: String?) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1, 2, 3]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await UploadCommand.parse(["--js", frame == nil ? "#top" : "input[type=file]", file.path] + (frame.map { ["--frame", $0] } ?? [])).run()
    }

    /// A file that grew after its size was checked is refused, not cut; one that just fits is read whole.
    func testAFileThatGrewPastTheLimitIsNotCut() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(repeating: 7, count: 5).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try UploadFrame.readWhole(file.path, limit: 5).count, 5)
        XCTAssertThrowsError(try UploadFrame.readWhole(file.path, limit: 4)) {
            XCTAssertTrue("\($0)".contains("grew past the 10 MB limit"), "\($0)")
            XCTAssertEqual(UploadCommand.exitCode(for: $0), .failure)
        }
    }

    func testAFileBehindASymbolicLinkIsSent() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("file"), link = folder.appendingPathComponent("link.pdf")
        try Data(repeating: 7, count: 5).write(to: file)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let page = page()
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) {
            try await UploadCommand.parse(["--js", "#top", link.path]).run()
        }
        XCTAssertEqual(page.evaluate("log.join(' ')"), "change:top/link.pdf/5/application/pdf")
    }

    /// An upload to a frame removes what a killed one left ten minutes ago, and says that it is alive itself.
    func testAFrameUploadReclaimsOldChunksAndKeepsItsOwnAlive() {
        let page = page(), frame = UploadFrame(selector: "input[type=file]", frame: "iframe.picker", fileName: "a", mimeType: "t/a")
        _ = page.evaluate("window.__sbr_old = { u: 1, parts: [] }; window.__sbr_new = { u: \(ResultSlot.stampExpression), parts: [] }")
        XCTAssertEqual(page.evaluate(frame.prepareScript), "OK")
        XCTAssertEqual(Set(page.keys(withPrefix: "__sbr_")), ["__sbr_new", "\(frame.slot.key)"])
        _ = page.evaluate("window.\(frame.slot.key).u = 1")
        XCTAssertEqual(page.evaluate(frame.chunkScript("AAAA", index: 0)), "OK")
        XCTAssertEqual(page.evaluate("window.\(frame.slot.key).u > 1"), "true")
    }

    func testTheSizeLimitCountsTheFileBehindASymbolicLink() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let big = folder.appendingPathComponent("big"), link = folder.appendingPathComponent("link")
        XCTAssertTrue(FileManager.default.createFile(atPath: big.path, contents: nil))
        try FileHandle(forWritingTo: big).truncate(atOffset: 11 * 1_048_576)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: big)
        XCTAssertThrowsError(try UploadCommand.parse(["input", link.path, "--js", "--frame", "iframe"]))
    }

    // spectra-scenario: file-upload / A path that names no file / a big file with a slash after its name
    /// A file with a slash after its name is no file, however big it is.
    func testAPathThatNamesNoFileIsNotFoundWhateverItsSizeWouldBe() async throws {
        let big = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: 11 * 1_048_576).write(to: big)
        defer { try? FileManager.default.removeItem(at: big) }
        XCTAssertThrowsError(try UploadCommand.parse(["--js", "input", big.path])) { XCTAssertTrue("\($0)".contains("capped at 10 MB"), "\($0)") }
        for frame in [["--frame", "iframe.picker"], []] {
            do {
                try await UploadCommand.parse(["--js", "input", big.path + "/"] + frame).run()
                XCTFail("sent")
            } catch SafariBrowserError.fileNotFound(let path) { XCTAssertEqual(path, big.path + "/") }
        }
    }

    // spectra-scenario: file-upload / A field in a same-origin frame / a window that is not in front
    private final class Sent: @unchecked Sendable { var scripts: [String] = [] }
    /// Every script of an upload into a frame goes to the tab the command names.
    func testAFrameUploadStaysInTheTabThatWasNamed() async throws {
        let page = page(), sent = Sent()
        page.beforeRun = { if $0.contains("do JavaScript") { sent.scripts.append($0) } }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(count: 300_000).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let command = try UploadCommand.parse(["--js", "input[type=file]", file.path, "--frame", "iframe.picker", "--window-id", "4711"])
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try page.respond($0) }) { try await command.run() }
        XCTAssertEqual(sent.scripts.count, 4)   // the look-up, two chunks, the file
        for script in sent.scripts { XCTAssertTrue(script.contains("window id 4711"), String(script.suffix(200))) }
    }

    func testAFieldThatDoesNotTakeTheFileIsAFailureAndNoEventIsSent() async throws {
        let page = page()
        _ = page.evaluate("Object.defineProperty(fields['input[type=file]'][0], 'files', { get: function() { return ['an older file']; }, set: function() {} })")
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

    /// Every chunk differs, and the sum depends on where a byte is.
    private static let bytes = Data((0..<450_000).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 257) })
    private static let sum = bytes.enumerated().reduce(0) { ($0 + Int($1.element) * ($1.offset % 8191 + 1)) % 1_000_003 }

    private static let inner = """
        <input id=one type=file><input class=two type=file><input class=two type=file><p id=out></p>\
        <script>one.oninput=function(){out.textContent+='input ';};one.onchange=function(){var f=one.files[0];\
        out.textContent+='change '+(f instanceof File)+' '+f.name+' '+f.size+' '+f.type;f.arrayBuffer().then(function(b){\
        out.textContent+=' '+new Uint8Array(b).reduce(function(a,x,i){return (a+x*(i%8191+1))%1000003;},0)+' '+one.files.length;});one.value='';};</script>
        """

    private func load() async throws -> TabPDFWebKitTests.Tab {
        let tab = TabPDFWebKitTests.Tab()
        let srcdoc = Self.inner.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        // A sandboxed frame has an origin of its own, as a frame from another site does.
        await tab.load(html: "<!doctype html><iframe id=same srcdoc=\"\(srcdoc)\"></iframe><iframe id=other sandbox=allow-scripts srcdoc=\"\(srcdoc)\"></iframe>")
        let ready = "String(document.readyState==='complete'&&!!document.getElementById('same').contentDocument.getElementById('out'))"
        struct NotLoaded: Error, CustomStringConvertible { let description = "the page and its frame did not load within 30 s" }
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while true {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            guard left > 0 else { await tab.close(); throw NotLoaded() }
            if tab.evaluate(ready, timeout: left) == "true" { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        tab.page.forced = { [weak tab] in tab?.evaluate($0) }
        return tab
    }

    private func upload(_ selector: String, frame: String, tab: TabPDFWebKitTests.Tab) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString) 報告.pdf")
        try Self.bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let command = try UploadCommand.parse(["--js", selector, file.path, "--frame", frame])
        try await DaemonRequestContext.$appleScriptRunner.withValue({ try tab.page.respond($0) }) { try await command.run() }
    }

    func testAFieldInASameOriginFrameGetsTheWholeFileAsAFileOfThatFrame() async throws {
        let tab = try await load()
        addTeardownBlock { await tab.close() }
        try await upload("#one", frame: "#same", tab: tab)
        var out = ""
        for _ in 0..<200 {
            out = tab.evaluate("document.getElementById('same').contentDocument.getElementById('out').textContent")
            if out.hasSuffix(" 0") { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(out.hasPrefix("input change true "), out)
        XCTAssertTrue(out.hasSuffix(" 報告.pdf 450000 application/pdf \(Self.sum) 0"), out)
    }

    func testAFrameOfAnotherOriginAndTwoFieldsAreRefused() async throws {
        let tab = try await load()
        addTeardownBlock { await tab.close() }
        for (selector, frame, expected) in [("#one", "#other", UploadFrameFailure.frameNotReadable("#other")),
                                            (".two", "#same", .severalFields(".two", 2, frame: "#same")),
                                            ("#one", "iframe", .severalFrames("iframe", 2)), ("#one", "a[", .badSelector("a["))] {
            do {
                try await upload(selector, frame: frame, tab: tab)
                XCTFail("\(frame) \(selector) was used")
            } catch { XCTAssertEqual(error as? UploadFrameFailure, expected, "\(error)"); UploadFrameTests.assertSaysWhatIsWrong(error) }
        }
        XCTAssertEqual(tab.evaluate("document.getElementById('same').contentDocument.getElementById('out').textContent"), "")
    }
}
