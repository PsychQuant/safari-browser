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
            let result = try await SafariBridge.doJavaScript(
                "(function(){ var el = \(selector.resolveRefJS); if (!el) return '\\0NOT_FOUND'; return el.textContent; })()",
                following: &documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter
            )
            if result == "\0NOT_FOUND" {
                throw SafariBrowserError.elementNotFound(selector)
            }
            // Check if empty is genuine or truncation
            if result.isEmpty {
                let lenStr = try await SafariBridge.answer(
                    to: "(function(){ var el = \(selector.resolveRefJS); return el ? String(el.textContent.length) : '\\0NOT_FOUND'; })()",
                    following: &documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter
                )
                // The tab may be another one by now (#233), and that one may have no such element.
                if lenStr == "\0NOT_FOUND" { throw SafariBrowserError.elementNotFound(selector) }
                let len = Int(lenStr.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                if len > 0 {
                    // Truncated — use chunked read. The element is looked up again (a read, with no
                    // effect); the chunked read parks the text in a slot of its own (#190).
                    let text = try await SafariBridge.doJavaScriptLarge(
                        "(function(){ var el = \(selector.resolveRefJS); return el ? el.textContent : '\\0NOT_FOUND'; })()",
                        target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
                    if text == "\0NOT_FOUND" { throw SafariBrowserError.elementNotFound(selector) }
                    print(text)
                }
                // else genuinely empty — print nothing
            } else {
                print(result)
            }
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
        var documentTarget = try await target.resolveFirstMatchOnce()
        let result = try await SafariBridge.doJavaScript(
            "(function(){ var el = \(selector.resolveRefJS); if (!el) return '\\0NOT_FOUND'; return el.innerHTML; })()",
            following: &documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter
        )
        if result == "\0NOT_FOUND" {
            throw SafariBrowserError.elementNotFound(selector)
        }
        if result.isEmpty {
            // May be truncated — check length and use chunked read
            let lenStr = try await SafariBridge.answer(
                to: "(function(){ var el = \(selector.resolveRefJS); return el ? String(el.innerHTML.length) : '\\0NOT_FOUND'; })()",
                following: &documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter
            )
            if lenStr == "\0NOT_FOUND" { throw SafariBrowserError.elementNotFound(selector) }
            let len = Int(lenStr.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            if len > 0 {
                let html = try await SafariBridge.doJavaScriptLarge(
                    "(function(){ var el = \(selector.resolveRefJS); return el ? el.innerHTML : '\\0NOT_FOUND'; })()",
                    target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter)
                if html == "\0NOT_FOUND" { throw SafariBrowserError.elementNotFound(selector) }
                print(html)
                return
            }
        }
        print(result)
    }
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
