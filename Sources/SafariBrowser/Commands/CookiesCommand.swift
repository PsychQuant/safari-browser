import ArgumentParser

struct CookiesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cookies",
        abstract: "Manage cookies",
        subcommands: [
            CookiesGet.self,
            CookiesSet.self,
            CookiesClear.self,
        ]
    )
}

struct CookiesGet: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Get cookies (all or by name)"
    )

    @Argument(help: "Cookie name (optional — omit for all)")
    var name: String?

    @Flag(name: .long, help: "Output as JSON object")
    var json = false

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        let documentTarget = target.resolve()
        let profile = target.resolveProfile()
        if let name {
            let result = try await SafariBridge.doJavaScript(
                "(function(){ var n = '\(name.escapedForJS)'.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&'); var m = document.cookie.match('(?:^|; )' + n + '=([^;]*)'); return m ? decodeURIComponent(m[1]) : ''; })()",
                target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile
            )
            print(result)
        } else if json {
            let result = try await SafariBridge.doJavaScript(
                "(function(){ var o = {}; document.cookie.split(';').forEach(function(c){ var p = c.trim().split('='); if (p[0]) o[p[0]] = decodeURIComponent(p.slice(1).join('=')); }); return JSON.stringify(o); })()",
                target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile
            )
            print(result)
        } else {
            print(try await SafariBridge.doJavaScript("document.cookie", target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile))
        }
    }
}

struct CookiesSet: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Set a cookie"
    )

    @Argument(help: "Cookie name")
    var name: String

    @Argument(help: "Cookie value")
    var value: String

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        _ = try await SafariBridge.doJavaScript(
            "document.cookie = '\(name.escapedForJS)=\(value.escapedForJS); path=/'",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
    }
}

struct CookiesClear: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "clear",
        abstract: "Clear all cookies for the current domain"
    )

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        _ = try await SafariBridge.doJavaScript(
            "(function(){ document.cookie.split(';').forEach(function(c){ var n = c.split('=')[0].trim(); document.cookie = n + '=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/'; }); })()",
            target: target.resolve(), firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile()
        )
    }
}
