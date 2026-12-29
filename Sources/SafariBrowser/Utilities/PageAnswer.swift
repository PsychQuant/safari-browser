import Foundation

/// What a page answers to the code of a command (#569). Safari gives an empty text for code that throws, a selector that is
/// not valid for one, and for a tab that runs no script, as one that is still loading. The code of a command that acts on
/// the page always says something, so an empty answer is no success there; that of a command that reads can have an empty
/// value to tell, so an empty answer is asked about once more.
enum PageAnswer {
    /// `code` is an expression. A text gets a mark in front, so that an empty one is an answer; anything else, such as the
    /// number of `get count`, stays what it is, because Safari writes a number in its own way.
    static func asking(_ code: String) -> String {
        "(function(){ try { var v = (\(code)); return typeof v === 'string' ? '=' + v : v; } catch (e) { return '!' + e; } })()"
    }

    /// The value of a custom element can be an array. Its first item can begin with a mark, so it is made the text that Safari
    /// writes for it, before it is marked, measured or read in parts (#570). Nothing of the page is used for a text or a number.
    static func arrayAsText(_ code: String) -> String {
        "(function(v){ return typeof v === 'object' && Array.isArray(v) ? Array.prototype.join.call(v, ', ') : v; })((\(code)))"
    }

    /// What the code answered, or nil when the page said nothing. What it threw is the error of the command. By scalars: a
    /// value can begin with one that joins the mark, such as an accent, and the two are one `Character` then.
    static func read(_ reply: String) throws -> String? {
        let rest = String(reply.unicodeScalars.dropFirst())
        switch reply.unicodeScalars.first {
        case nil: return nil
        case "=": return rest
        case "!": throw SafariBrowserError.appleScriptFailed("JavaScript error: " + TerminalText.visible(rest))
        default: return reply
        }
    }

    static let silentAfterAnAction = SafariBrowserError.appleScriptFailed(
        "the page gave no answer, as one that is still loading does, so it is not known whether this was done. Look at the page before you run the command again")
    static let silentWhenRead = SafariBrowserError.appleScriptFailed(
        "the page gave no answer, as one that is still loading does. Wait until it has loaded, and run the command again")
    /// A value that is read in parts leaves nothing behind but that it threw.
    static let threwWhenRead = SafariBrowserError.appleScriptFailed("JavaScript error: the page threw an error while its value was read")
}

extension SafariBridge {
    /// Runs `code`, an expression that acts on the page and always answers something, once. No answer is an error (#569).
    static func act(
        _ code: String, target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> String {
        var tab = target
        guard let answer = try await ask(code, following: &tab, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) else {
            throw PageAnswer.silentAfterAnAction
        }
        return answer
    }

    /// As above for `code` that has nothing to tell.
    static func carryOut(
        _ code: String, target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        _ = try await act("(\(code)), 'OK'", target: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
    }

    /// What `code` answers, an expression that changes nothing and always has something short to tell.
    static func answer(
        to code: String, target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> String {
        var tab = target
        return try await answer(to: code, following: &tab, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
    }

    /// As above for a command that reads more than once: `target` becomes the tab that answered (#233).
    static func answer(
        to code: String, following target: inout TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String? = nil
    ) async throws -> String {
        guard let answer = try await ask(code, following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) else {
            throw PageAnswer.silentWhenRead
        }
        return answer
    }

    /// The value of `code`, an expression that changes nothing and whose value can be empty. An empty answer is asked about
    /// once more, by its length: the value is empty, or too large for one reply and read in parts, or the page says nothing.
    static func value(
        of code: String, target: TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> String {
        var tab = target; let code = PageAnswer.arrayAsText(code)
        if let answer = try await ask(code, following: &tab, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile) { return answer }
        let within = SafariBridge.profile(profile, for: tab, foundBy: target)
        let length = try await answer(to: "String(String(\(code)).length)", following: &tab, firstMatch: firstMatch, warnWriter: warnWriter, profile: within)
        guard length != "0" else { return "" }
        return try await doJavaScriptLarge(code, target: tab, firstMatch: firstMatch, warnWriter: warnWriter, profile: within)
    }

    private static func ask(
        _ code: String, following target: inout TargetDocument, firstMatch: Bool, warnWriter: ((String) -> Void)?, profile: String?
    ) async throws -> String? {
        try PageAnswer.read(await doJavaScript(
            PageAnswer.asking(code), following: &target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile))
    }
}
