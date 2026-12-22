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
            return "--frame \(frame) matches <\(tag.lowercased())>, not a frame."
        case .frameNotReadable(let frame):
            return """
                The page may not read the content of the frame \(frame). It shows a page of another origin, or it is still loading.
                Nothing was sent to it. If it is of another origin, use `upload --native` or choose the file by hand.
                """
        case .fieldNotFound(let selector, let frame):
            return "No element matches \(selector) in the frame \(frame)."
        case .severalFields(let selector, let count, let frame):
            return "\(selector) matches \(count) elements in the frame \(frame). Give a selector that matches one file field."
        case .notAFileField(let selector, let frame):
            return "\(selector) in the frame \(frame) is not a file field (<input type=file>)."
        case .fileNotTaken(let selector, let frame):
            return "The field \(selector) in the frame \(frame) did not take the file. The page was not told of a change."
        }
    }
}

/// The page scripts of `upload --js --frame` (#396).
enum UploadFrame {
    /// Finds the frame and the field; every way out but the last names what is wrong. `el` is the field and `w`
    /// the frame's window. One level only, and never a guess: more than one match is an answer of its own.
    private static func find(selector: String, frame: String) -> String {
        """
        var frames, w, d = null, els;
        try { frames = document.querySelectorAll('\(frame.escapedForJS)'); } catch (e) { return 'BAD_FRAME'; }
        if (frames.length === 0) return 'NO_FRAME';
        if (frames.length > 1) return 'FRAMES:' + frames.length;
        if (!/^I?FRAME$/i.test(frames[0].tagName)) return 'NOT_FRAME:' + frames[0].tagName;
        try { d = frames[0].contentDocument; w = frames[0].contentWindow; } catch (e) {}
        if (!d) return 'NOT_READABLE';
        try { els = d.querySelectorAll('\(selector.escapedForJS)'); } catch (e) { return 'BAD_FIELD'; }
        if (els.length === 0) return 'NO_FIELD';
        if (els.length > 1) return 'FIELDS:' + els.length;
        var el = els[0];
        if (!/^INPUT$/i.test(el.tagName) || el.type !== 'file') return 'NOT_FILE';
        """
    }

    /// Asked before the file is sent, so a wrong selector does not cost the transfer.
    static func checkScript(selector: String, frame: String) -> String {
        "(function(){ \(find(selector: selector, frame: frame)) return 'OK'; })()"
    }

    /// Joins the chunks and gives the field a file made by the frame's own constructors: a page can tell a `File`
    /// of another window from its own. The field is read only before the events, because a page may take the file
    /// and empty the field while it handles them.
    static func injectionScript(selector: String, frame: String, fileName: String, mimeType: String) -> String {
        """
        (function(){
            \(find(selector: selector, frame: frame))
            try {
                var bin = atob(window.__sbUploadChunks.join(''));
                delete window.__sbUploadChunks;
                var bytes = new w.Uint8Array(bin.length);
                for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
                bin = null;
                var blob = new w.Blob([bytes], {type: '\(mimeType)'});
                var dt = new w.DataTransfer();
                dt.items.add(new w.File([blob], '\(fileName.escapedForJS)', {type: '\(mimeType)'}));
                el.files = dt.files;
                if (!el.files || el.files.length !== 1) return 'NOT_TAKEN';
                el.dispatchEvent(new w.Event('input', {bubbles: true}));
                el.dispatchEvent(new w.Event('change', {bubbles: true}));
                return 'OK';
            } catch (e) {
                return 'JS_FAILED:' + e.message;
            }
        })()
        """
    }

    /// Turns a script's answer into the error it names; `OK` is no error.
    static func check(_ answer: String, selector: String, frame: String) throws {
        let parts = answer.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let detail = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "OK": return
        case "BAD_FRAME": throw UploadFrameFailure.badSelector(frame)
        case "BAD_FIELD": throw UploadFrameFailure.badSelector(selector)
        case "NO_FRAME": throw UploadFrameFailure.frameNotFound(frame)
        case "FRAMES": throw UploadFrameFailure.severalFrames(frame, Int(detail) ?? 0)
        case "NOT_FRAME": throw UploadFrameFailure.notAFrame(frame, detail)
        case "NOT_READABLE": throw UploadFrameFailure.frameNotReadable(frame)
        case "NO_FIELD": throw UploadFrameFailure.fieldNotFound(selector, frame: frame)
        case "FIELDS": throw UploadFrameFailure.severalFields(selector, Int(detail) ?? 0, frame: frame)
        case "NOT_FILE": throw UploadFrameFailure.notAFileField(selector, frame: frame)
        case "NOT_TAKEN": throw UploadFrameFailure.fileNotTaken(selector, frame: frame)
        default: throw SafariBrowserError.appleScriptFailed("JS file injection failed: \(answer)")
        }
    }
}
