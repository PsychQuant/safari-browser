import ArgumentParser

struct PressCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "press",
        abstract: "Press a keyboard key (Enter submits forms, Tab moves focus, Escape blurs)"
    )

    @Argument(help: "Key to press (Enter, Tab, Shift+Tab, Escape, ArrowDown). Note: modifier combos like Control+a dispatch events but don't trigger native browser shortcuts.")
    var key: String

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // The key's own check comes first (verify F12): a key with no name never reaches Safari.
        guard key.split(separator: "+").last != nil else {
            throw ValidationError("The key must not be empty or made only of '+'.")
        }
        // #354: --window N becomes the id of that window, once — after the arguments are checked (verify F12),
        // before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        try await Self.perform(
            key: key, target: target.resolve(), firstMatch: target.firstMatch,
            warnWriter: TargetOptions.stderrWarnWriter, profile: target.resolveProfile())
    }

    /// Shared by this command and the in-process `exec` dispatcher (#219).
    static func perform(
        key: String, target: SafariBridge.TargetDocument, firstMatch: Bool,
        warnWriter: ((String) -> Void)?, profile: String?
    ) async throws {
        let parts = key.split(separator: "+").map(String.init)
        // An empty key, or one made only of `+`, has no key name. This used to trap on a force-unwrap,
        // which kills a child process and, run in-process, would kill the daemon (#219).
        guard let keyName = parts.last else {
            throw ValidationError("The key must not be empty or made only of '+'.")
        }
        var ctrlKey = false
        var shiftKey = false
        var altKey = false
        var metaKey = false

        for modifier in parts.dropLast() {
            switch modifier.lowercased() {
            case "control", "ctrl": ctrlKey = true
            case "shift": shiftKey = true
            case "alt": altKey = true
            case "meta", "cmd", "command": metaKey = true
            default: break
            }
        }

        let js = """
            (function(){
                var el = document.activeElement || document.body;
                var opts = {key: '\(keyName.escapedForJS)', bubbles: true, cancelable: true, ctrlKey: \(ctrlKey), shiftKey: \(shiftKey), altKey: \(altKey), metaKey: \(metaKey)};
                var down = el.dispatchEvent(new KeyboardEvent('keydown', opts));
                el.dispatchEvent(new KeyboardEvent('keyup', opts));
                // Simulate browser default behavior for common keys
                if (down) {
                    var key = '\(keyName.escapedForJS)';
                    if (key === 'Enter') {
                        var tag = el.tagName;
                        if (tag === 'BUTTON' || (tag === 'INPUT' && (el.type === 'submit' || el.type === 'button'))) {
                            el.click();
                        } else if (tag === 'INPUT' && el.form && el.type !== 'textarea') {
                            el.form.requestSubmit ? el.form.requestSubmit() : el.form.submit();
                        }
                        // textarea, contenteditable, etc: do nothing (Enter = newline, handled by page)
                    } else if (key === 'Tab') {
                        var all = Array.from(document.querySelectorAll('input:not([type=hidden]):not(:disabled),button:not(:disabled),select:not(:disabled),textarea:not(:disabled),a[href],[tabindex]'));
                        all = all.filter(function(n){ var ti = n.getAttribute('tabindex'); return ti !== '-1' && n.offsetParent !== null; });
                        all.sort(function(a,b){ var ta = parseInt(a.getAttribute('tabindex')||'0',10); var tb = parseInt(b.getAttribute('tabindex')||'0',10); return (ta||9999)-(tb||9999); });
                        var idx = all.indexOf(el);
                        if (idx >= 0) {
                            var next = \(shiftKey) ? all[idx - 1] : all[idx + 1];
                            if (next) next.focus();
                        }
                    } else if (key === 'Escape') {
                        if (el.blur) el.blur();
                    }
                }
                return 'OK';
            })()
            """
        _ = try await SafariBridge.doJavaScript(js, target: target, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
    }
}
