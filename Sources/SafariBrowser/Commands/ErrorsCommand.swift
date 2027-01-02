import ArgumentParser

struct ErrorsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "errors",
        abstract: "Capture and view JavaScript errors"
    )

    @Flag(name: .long, help: "Start capturing errors")
    var start = false

    @Flag(name: .long, help: "Clear the captured buffer")
    var clear = false

    @Option(name: .long, help: "Read only the last N messages, without clearing the buffer.")
    var tail: Int?

    func validate() throws {
        if let tail, tail < 0 || start || clear {
            throw ValidationError("--tail requires a non-negative count and cannot be used with --start or --clear")
        }
    }

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: start || clear ? .changes : .reads)
        let documentTarget = target.resolve()
        let profile = target.resolveProfile()
        if start {
            try await SafariBridge.carryOut("""
                (function(){
                    if (!window.__sbErrorsInstalled) {
                        window.__sbErrors = window.__sbErrors || [];
                        window.__sbErrorsInstalled = true;
                        var origOnerror = window.onerror;
                        window.onerror = function(msg, src, line, col, err) {
                            window.__sbErrors.push(msg + ' at ' + src + ':' + line + ':' + col);
                            if (origOnerror) return origOnerror(msg, src, line, col, err);
                        };
                    }
                })()
                """, target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        } else if clear {
            try await SafariBridge.carryOut("window.__sbErrors = []", target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile)
        } else {
            let result = try await SafariBridge.value(
                of: PageLog.script(reading: "window.__sbErrors", tail: tail),
                target: documentTarget, firstMatch: target.firstMatch, warnWriter: TargetOptions.stderrWarnWriter, profile: profile
            )
            if !result.isEmpty {
                print(PageLog.text(result))
            }
        }
    }
}
