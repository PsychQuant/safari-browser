import ArgumentParser

struct GetCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Get page or element information",
        subcommands: [
            GetURL.self,
            GetTitle.self,
            GetText.self,
            GetSource.self,
            GetHTML.self,
            GetValue.self,
            GetAttr.self,
            GetCount.self,
            GetBox.self,
        ]
    )
}

struct GetURL: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "url",
        abstract: "Get the current page URL"
    )

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        print(try await SafariBridge.getCurrentURL(
            target: target.resolve(),
            firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter,
            profile: target.resolveProfile()
        ))
    }
}

struct GetTitle: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "title",
        abstract: "Get the current page title"
    )

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        print(try await SafariBridge.getCurrentTitle(
            target: target.resolve(),
            firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter,
            profile: target.resolveProfile()
        ))
    }
}

struct GetText: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "text",
        abstract: "Get page text or element text by selector"
    )

    @Argument(help: "CSS selector (optional — omit for full page text)")
    var selector: String?

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        // #220: `--first-match` used to be dropped here, so an ambiguous target threw although the
        // flag was given (`resolveFirstMatchOnce` says why, and `get html` had the same, #231).
        var documentTarget = try await target.resolveFirstMatchOnce()
        if let selector {
            let result = try await elementContent(.textContent, selector: selector, target: documentTarget, firstMatch: target.firstMatch)
            if !result.isEmpty { print(result) }
        } else {
            // Try native property first
            let nativeResult = try await SafariBridge.getCurrentText(following: &documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
            if nativeResult.isEmpty {
                // Fallback to JS + chunked read for large pages
                let jsResult = try await SafariBridge.doJavaScriptLarge("document.body.innerText", target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
                print(jsResult)
            } else {
                print(nativeResult)
            }
        }
    }
}

struct GetSource: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "source",
        abstract: "Get the current page HTML source"
    )

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        print(try await SafariBridge.getCurrentSource(target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()))
    }
}

struct GetHTML: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "html",
        abstract: "Get element innerHTML by selector"
    )

    @Argument(help: "CSS selector")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let documentTarget = try await target.resolveFirstMatchOnce()
        print(try await elementContent(.innerHTML, selector: selector, target: documentTarget, firstMatch: target.firstMatch))
    }
}

private enum ContentField: String { case innerHTML, textContent }

/// Frame even the empty value. A missing element is a separate response,
/// never a magic string that can also occur in the element's text.
private func elementContent(_ field: ContentField, selector: String,
                            target: SafariBridge.TargetDocument, firstMatch: Bool) async throws -> String {
    var tab = target
    // The whole content, however long it is: Safari hands back 30 MB in one answer (#190).
    let query = """
        (function(){ var el = \(selector.resolveRefJS); if (!el) return 'absent';
            var v = el.\(field.rawValue);
            return ' SB1:OK:' + v.length + ':' + v + '\\u001e'; })()
        """
    let inline = try await SafariBridge.doJavaScript(query, following: &tab, firstMatch: firstMatch,
                                                    warnWriter: TargetOptions.stderrWarnWriter)
    if inline == "absent" { throw SafariBrowserError.elementNotFound(selector) }
    // The daemon trims both ends. A leading space identifies replies
    // that kept their whitespace, as in PageVisibilityWatch.take.
    let keptSpace = inline.utf8.first == 32
    if case .value(let value) = JSWrapper.parseInline(keptSpace ? String(inline.dropFirst()) : inline) {
        return keptSpace ? value : value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    // Preserve the bounded lookup and the concrete target on a lost reply.
    let size = try await SafariBridge.answer(
        to: "(function(){ var el = \(selector.resolveRefJS); return el ? String(el.\(field.rawValue).length) : 'absent'; })()",
        following: &tab, firstMatch: firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
    if size == "absent" { throw SafariBrowserError.elementNotFound(selector) }
    // The page answered now, so a length of 0 is an empty element, as in `SafariBridge.value`.
    guard size != "0" else { return "" }
    let large = try await SafariBridge.doJavaScriptLarge(query, target: tab, firstMatch: firstMatch,
                                                          warnWriter: TargetOptions.stderrWarnWriter)
    if large == "absent" { throw SafariBrowserError.elementNotFound(selector) }
    guard case .value(let value) = JSWrapper.parseInline(large.utf8.first == 32 ? String(large.dropFirst()) : large) else { throw PageAnswer.threwWhenRead }
    return value
}

struct GetValue: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "value",
        abstract: "Get input/textarea value by selector"
    )

    @Argument(help: "CSS selector")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let result = try await SafariBridge.value(
            of: "(function(){ var el = \(selector.resolveRefJS); if (!el) return '\\0NOT_FOUND'; var v = el.value || ''; if (typeof v !== 'string') { \(PageVisibilityWatch.leaveMark) } return v; })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "\0NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
        print(result)
        // The value of a `<progress>` or `<li>` is a number, and one of a custom element can be anything.
        await PageVisibilityWatch.askApart()
    }
}

struct GetAttr: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "attr",
        abstract: "Get element attribute value"
    )

    @Argument(help: "CSS selector")
    var selector: String

    @Argument(help: "Attribute name")
    var name: String

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let result = try await SafariBridge.value(
            of: "(function(){ var el = \(selector.resolveRefJS); if (!el) return '\\0NOT_FOUND'; return el.getAttribute('\(name.escapedForJS)') || ''; })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "\0NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
        print(result)
    }
}

struct GetCount: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "count",
        abstract: "Count elements matching a selector"
    )

    @Argument(help: "CSS selector")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        PageVisibilityWatch.current?.asksApartOnly()
        do {
            print(try await SafariBridge.answer(
                to: "(function(){ try { return document.querySelectorAll('\(selector.escapedForJS)').length; } finally { \(PageVisibilityWatch.leaveMark) } })()",
                target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()))
        } catch {
            await PageVisibilityWatch.askApart()   // the page has the mark after a selector that is not valid too
            throw error
        }
        await PageVisibilityWatch.askApart()
    }
}

struct GetBox: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "box",
        abstract: "Get element bounding box as JSON"
    )

    @Argument(help: "CSS selector")
    var selector: String

    @OptionGroup var target: TargetOptions

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let result = try await SafariBridge.answer(
            to: "(function(){ var el = \(selector.resolveRefJS); if (!el) return '\\0NOT_FOUND'; var r = el.getBoundingClientRect(); return JSON.stringify({x:Math.round(r.x),y:Math.round(r.y),width:Math.round(r.width),height:Math.round(r.height)}); })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
        if result == "\0NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
        print(result)
    }
}
