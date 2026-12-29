import Foundation

/// Why `upload --js --frame` did not put the file into a field (#396).
enum UploadFrameFailure: Error, Equatable, Sendable {
    case badSelector(String)
    case frameNotFound(String)
    case severalFrames(String, Int)
    case notAFrame(String, String)
    case frameNotReadable(String)
    case fieldNotFound(String, frame: String)
    case severalFields(String, Int, frame: String)
    case notAFileField(String, frame: String)
    case fileNotTaken(String, frame: String)
    case fieldReplaced(String, frame: String)
    case pageReplaced
    case incomplete
}

extension UploadFrameFailure: LocalizedError, CustomStringConvertible {
    var errorDescription: String? { description }

    var description: String {
        switch self {
        case .badSelector(let selector):
            return "Not a valid CSS selector: \(selector)"
        case .frameNotFound(let frame):
            return """
                No frame matches --frame \(frame).
                It is looked up in the page itself, not inside other frames. A picker may add its frame only after a button is pressed.
                """
        case .severalFrames(let frame, let count):
            return "--frame \(frame) matches \(count) elements. Give a selector that matches one frame."
        case .notAFrame(let frame, let tag):
            return "--frame \(frame) matches <\(tag)>, not a frame."
        case .frameNotReadable(let frame):
            return """
                The page may not read the content of the frame \(frame). It shows a page of another origin, or it is still loading.
                Nothing was sent to it. If it is of another origin, the file has to be chosen by hand.
                """
        case .fieldNotFound(let selector, let frame):
            return "No element matches \(selector) in the frame \(frame)."
        case .severalFields(let selector, let count, let frame):
            return "\(selector) matches \(count) elements in the frame \(frame). Give a selector that matches one file field."
        case .notAFileField(let selector, let frame):
            return "\(selector) in the frame \(frame) is not a file field (<input type=file>)."
        case .fileNotTaken(let selector, let frame):
            return "The field \(selector) in the frame \(frame) did not take the file. The page was not told of a change."
        case .fieldReplaced(let selector, let frame):
            return "The field \(selector) in the frame \(frame) was replaced while the file was being sent. The new one was not given the file; run the command again."
        case .pageReplaced:
            return """
                The data of this upload is no longer in the page, so no field was given the file. The page may have been reloaded or \
                replaced, or the upload may have stood still for more than ten minutes.
                """
        case .incomplete:
            return "The upload failed: only part of the file reached the page. No field was given it; run the command again."
        }
    }
}

/// A file that `upload --js` does not send. No `ValidationError`: the command was written correctly, so it ends with 1
/// and shows no usage.
struct UploadFileRefused: LocalizedError, CustomStringConvertible, Sendable {
    let description: String
    var errorDescription: String? { description }
}

/// `upload --js --frame` (#396). The chunks are kept in a slot of this call (`ResultSlot`): another upload in the
/// page cannot write into it, a page that is replaced has no slot, and one that is left behind is removed by a later
/// call. The slot also holds the field and its document, which is why the address of the page is not compared here.
struct UploadFrame {
    let selector: String
    let frame: String
    let fileName: String
    let mimeType: String
    let slot = ResultSlot.make()

    private var ref: String { "window.\(slot.key)" }

    /// Finds the frame and the field; every way out but the last names what is wrong. `el` is the field and `w`
    /// the frame's window. One level only, and never a guess: more than one match is an answer of its own.
    private var find: String {
        """
        var frames, w, d = null, els;
        try { frames = document.querySelectorAll('\(frame.escapedForJS)'); } catch (e) { return 'BAD_FRAME'; }
        if (frames.length === 0) return 'NO_FRAME';
        if (frames.length > 1) return 'FRAMES:' + frames.length;
        if (!/^I?FRAME$/i.test(frames[0].tagName) || !('contentDocument' in frames[0])) return 'NOT_FRAME:' + frames[0].tagName;
        try { d = frames[0].contentDocument; w = frames[0].contentWindow; } catch (e) {}
        if (!d) return 'NOT_READABLE';
        try { els = d.querySelectorAll('\(selector.escapedForJS)'); } catch (e) { return 'BAD_FIELD'; }
        if (els.length === 0) return 'NO_FIELD';
        if (els.length > 1) return 'FIELDS:' + els.length;
        var el = els[0];
        if (el.localName !== 'input' || el.namespaceURI !== 'http://www.w3.org/1999/xhtml' || el.type !== 'file') return 'NOT_FILE';
        """
    }

    /// Before the file is sent: names what cannot be used, or makes the slot, which remembers the field and its document (a node can be moved to another document).
    var prepareScript: String {
        "(function(){ \(find) \(ResultSlot.sweepExpression); \(ref) = { u: \(ResultSlot.stampExpression), el: el, d: d, parts: [] }; return 'OK'; })()"
    }

    /// `index` is the number of chunks before this one, so that one that is lost or arrives twice is noticed.
    func chunkScript(_ chunk: String, index: Int) -> String {
        "(function(){ var s = \(ref); if (!s || !s.parts) return 'GONE'; if (s.parts.length !== \(index)) return 'INCOMPLETE'; s.parts.push('\(chunk.escapedForJS)'); \(ResultSlot.touchStatement) return 'OK'; })()"
    }

    var removeScript: String { "delete \(ref)" }

    /// Gives the field a file made by the frame's own constructors: a page can tell a `File` of another window from
    /// its own. The field is read only before the events, because a page may take the file and empty the field while
    /// it handles them.
    func giveScript(length: Int) -> String {
        """
        (function(){
            var s = \(ref);
            if (!s || !s.parts) return 'GONE';
            delete \(ref);
            var full = s.parts.join('');
            s.parts = [];
            if (full.length !== \(length)) return 'INCOMPLETE';
            \(find)
            if (el !== s.el || d !== s.d) return 'CHANGED';
            try {
                var bin = atob(full);
                full = null;
                var bytes = new w.Uint8Array(bin.length);
                for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                bin = null;
                var blob = new w.Blob([bytes], {type: '\(mimeType)'});
                var file = new w.File([blob], '\(fileName.escapedForJS)', {type: '\(mimeType)'});
                var dt = new w.DataTransfer();
                dt.items.add(file);
                if (!dt.files || dt.files.length !== 1 || dt.files[0] !== file) return 'NOT_TAKEN';
                // Both before the first is sent: its handler can change the frame's own constructors.
                var input = new w.Event('input', {bubbles: true}), change = new w.Event('change', {bubbles: true});
                var send = el.dispatchEvent, first = send.bind(el, input), second = send.bind(el, change);
                // The constructors are the page's: they can have moved the field.
                var problem = (function(){ \(find) return el === s.el && d === s.d ? '' : 'CHANGED'; })();
                if (problem) return problem;
                el.files = dt.files;
                if (!el.files || el.files.length !== 1 || el.files[0] !== file) return 'NOT_TAKEN';
                first();
                second();
                return 'OK';
            } catch (e) {
                return 'JS_FAILED:' + e.message;
            }
        })()
        """
    }

    /// The whole upload. `evaluate` runs one script in the page.
    func upload(_ base64: String, chunkSize: Int = 200_000, evaluate: (String) async throws -> String) async throws {
        do {
            try check(try await evaluate(prepareScript))
            var offset = base64.startIndex, index = 0
            while offset < base64.endIndex {
                let end = base64.index(offset, offsetBy: chunkSize, limitedBy: base64.endIndex) ?? base64.endIndex
                try check(try await evaluate(chunkScript(String(base64[offset..<end]), index: index)))
                offset = end
                index += 1
            }
            try check(try await evaluate(giveScript(length: base64.utf8.count)))
        } catch {
            if ResultSlot.removalIsWorthTrying(after: error) {
                _ = try? await DaemonRequestContext.cleaningUp { try await evaluate(removeScript) }
            }
            throw error
        }
    }

    /// The whole of a file of at most `limit` bytes, which is the 10 MB of `--js`.
    static func readWhole(_ path: String, limit: Int) throws -> Data {
        let data = try read(path, upTo: limit + 1)
        guard data.count <= limit else {
            throw UploadFileRefused(description: "The file grew past the 10 MB limit of --js after it was checked. Nothing was sent to the page.")
        }
        return data
    }

    /// The first `limit` bytes of a regular file. What is opened is what is looked at, and opening waits for nobody:
    /// a pipe is refused, as it was before, not waited for.
    static func read(_ path: String, upTo limit: Int) throws -> Data {
        let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw UploadFileRefused(description: "\(oneLine(path)) cannot be read: \(String(cString: strerror(errno)))") }
        defer { close(file) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw UploadFileRefused(description: "\(oneLine(path)) is not a regular file, and --js sends nothing else. Nothing was sent to the page.")
        }
        return try read(upTo: limit) { try handle.read(upToCount: $0) }
    }

    /// What `read` gives, up to `limit` bytes: one read may give less than it was asked for, and nothing is the end.
    static func read(upTo limit: Int, from read: (Int) throws -> Data?) rethrows -> Data {
        var data = Data()
        while data.count < limit, let more = try read(limit - data.count), !more.isEmpty { data.append(more) }
        return data
    }

    /// A selector or a file name for a line of output: control characters and line ends are written as `\u{…}`.
    /// Backslashes directly before such a sequence, or before a `u{` of the text itself, are doubled, so that no two
    /// texts print the same. Any other backslash stays as it is, the one in a CSS selector for example.
    static func oneLine(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var line = "", backslashes = 0
        for (index, scalar) in scalars.enumerated() {
            guard scalar != "\\" else { backslashes += 1; continue }
            let isWritten = [.control, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
            let looksWritten = scalar == "u" && scalars[(index + 1)...].first == "{"
            line += String(repeating: "\\", count: isWritten || looksWritten ? 2 * backslashes : backslashes)
            backslashes = 0
            line += isWritten ? "\\u{\(String(scalar.value, radix: 16))}" : String(scalar)
        }
        return line + String(repeating: "\\", count: backslashes)
    }

    /// Turns a script's answer into the error it names; `OK` is no error.
    private func check(_ answer: String) throws {
        // By its bytes: an accent behind the colon makes one character with it.
        let parts = answer.utf8.split(separator: UInt8(ascii: ":"), maxSplits: 1, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        let detail = TerminalText.visible(parts.count > 1 ? parts[1] : "")
        let selector = Self.oneLine(selector), frame = Self.oneLine(frame)
        switch parts[0] {
        case "OK": return
        case "BAD_FRAME": throw UploadFrameFailure.badSelector(frame)
        case "BAD_FIELD": throw UploadFrameFailure.badSelector(selector)
        case "NO_FRAME": throw UploadFrameFailure.frameNotFound(frame)
        case "FRAMES": throw UploadFrameFailure.severalFrames(frame, Int(detail) ?? 0)
        case "NOT_FRAME": throw UploadFrameFailure.notAFrame(frame, TerminalText.visible((parts.count > 1 ? parts[1] : "").lowercased()))
        case "NOT_READABLE": throw UploadFrameFailure.frameNotReadable(frame)
        case "NO_FIELD": throw UploadFrameFailure.fieldNotFound(selector, frame: frame)
        case "FIELDS": throw UploadFrameFailure.severalFields(selector, Int(detail) ?? 0, frame: frame)
        case "NOT_FILE": throw UploadFrameFailure.notAFileField(selector, frame: frame)
        case "NOT_TAKEN": throw UploadFrameFailure.fileNotTaken(selector, frame: frame)
        case "CHANGED": throw UploadFrameFailure.fieldReplaced(selector, frame: frame)
        case "GONE": throw UploadFrameFailure.pageReplaced
        case "INCOMPLETE": throw UploadFrameFailure.incomplete
        case "": throw SafariBrowserError.appleScriptFailed("JS file injection failed: the page did not answer")
        default: throw SafariBrowserError.appleScriptFailed("JS file injection failed: \(TerminalText.visible(answer))")
        }
    }
}
