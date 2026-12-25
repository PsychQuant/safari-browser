import ArgumentParser
import Foundation

struct FindCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "find",
        abstract: "Find element by text, role, label, or placeholder and perform an action"
    )

    @Argument(help: "Locator type: text, role, label, placeholder")
    var locator: String

    @Argument(help: "Value to search for")
    var value: String

    @Argument(help: "Action to perform: click, fill")
    var action: String

    @Argument(help: "Text for fill action (optional)")
    var actionText: String?

    @OptionGroup var target: TargetOptions

    func run() async throws {
        // #233: the element is left in the page, and a later step may come to another tab, where nothing is left or
        // what an earlier `find` left. The steps take only the one that carries the mark of this command.
        let mark = UUID().uuidString
        let findJS: String = switch locator.lowercased() {
        case "text":
            """
            (function(){
                var els = document.querySelectorAll('*');
                for (var i = 0; i < els.length; i++) {
                    if (els[i].children.length === 0 && els[i].textContent.indexOf('\(value.escapedForJS)') !== -1) {
                        window.__sbFound = els[i]; window.__sbFoundBy = '\(mark)'; return 'OK';
                    }
                }
                return 'NOT_FOUND';
            })()
            """
        case "role":
            """
            (function(){
                var el = document.querySelector('[role="\(value.escapedForJS)"]');
                if (!el) return 'NOT_FOUND';
                window.__sbFound = el; window.__sbFoundBy = '\(mark)'; return 'OK';
            })()
            """
        case "label":
            """
            (function(){
                var labels = document.querySelectorAll('label');
                for (var i = 0; i < labels.length; i++) {
                    if (labels[i].textContent.indexOf('\(value.escapedForJS)') !== -1) {
                        var forId = labels[i].getAttribute('for');
                        if (forId) { window.__sbFound = document.getElementById(forId); }
                        else { window.__sbFound = labels[i].querySelector('input,textarea,select'); }
                        if (window.__sbFound) { window.__sbFoundBy = '\(mark)'; return 'OK'; }
                    }
                }
                return 'NOT_FOUND';
            })()
            """
        case "placeholder":
            """
            (function(){
                var el = document.querySelector('[placeholder*="\(value.escapedForJS)"]');
                if (!el) return 'NOT_FOUND';
                window.__sbFound = el; window.__sbFoundBy = '\(mark)'; return 'OK';
            })()
            """
        default:
            throw ValidationError("Locator must be text, role, label, or placeholder")
        }

        // #354: --window N becomes the id of that window, once — after the arguments are checked (verify F12),
        // before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        var (documentTarget, firstMatch, warnWriter) = target.resolveWithFirstMatch()
        let profile = target.resolveProfile()

        // #59: thread firstMatch/warnWriter through. Previously both were
        // destructured but dropped, so `find` silently skipped the multi-match
        // URL fallback warning every other read-path command emits, and the
        // follow-up JS calls below could re-resolve a multi-match --url to a
        // different document than findJS landed on. #233: they follow the tab
        // findJS ran in, which is where `__sbFound` is.
        let findResult = try await SafariBridge.doJavaScript(
            findJS, following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile
        )
        if findResult == "NOT_FOUND" {
            throw SafariBrowserError.elementNotFound("\(locator)=\(value)")
        }

        let element = "var el = window.__sbFoundBy === '\(mark)' ? window.__sbFound : null; if (!el || !el.isConnected) return 'GONE';"
        func checkItIsThere(_ reply: String) throws {
            guard reply == "GONE" else { return }
            throw SafariBrowserError.elementNotFound("\(locator)=\(value) (element found, but the page or the tab changed before the \(action.lowercased()), which was not done)")
        }
        switch action.lowercased() {
        case "click":
            // Check if element is visible and not obstructed by an overlay (#8)
            let occlusionResult = try await SafariBridge.doJavaScript("""
                (function(){
                    \(element)
                    var style = window.getComputedStyle(el);
                    if (style.display === 'none') return 'HIDDEN';
                    if (style.visibility === 'hidden') return 'HIDDEN';
                    if (!el.offsetParent && el.tagName !== 'BODY' && el.tagName !== 'HTML'
                        && style.position !== 'fixed' && style.position !== 'sticky') return 'HIDDEN';
                    var rect = el.getBoundingClientRect();
                    if (rect.width === 0 || rect.height === 0) return 'HIDDEN';
                    el.scrollIntoView({block:'center',behavior:'instant'});
                    rect = el.getBoundingClientRect();
                    var cx = rect.left + rect.width / 2;
                    var cy = rect.top + rect.height / 2;
                    var topEl = document.elementFromPoint(cx, cy);
                    if (!topEl) return 'OK';
                    if (el === topEl || el.contains(topEl) || topEl.contains(el)) return 'OK';
                    return 'OBSTRUCTED:' + topEl.tagName;
                })()
                """, following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
            try checkItIsThere(occlusionResult)
            if occlusionResult.isEmpty || occlusionResult == "HIDDEN" {
                throw SafariBrowserError.elementNotFound("\(locator)=\(value) (element found but hidden)")
            }
            if occlusionResult.hasPrefix("OBSTRUCTED") {
                let blocker = occlusionResult.replacingOccurrences(of: "OBSTRUCTED:", with: "")
                throw SafariBrowserError.elementNotFound("\(locator)=\(value) (element obstructed by \(blocker))")
            }
            try checkItIsThere(try await SafariBridge.doJavaScript(
                "(function(){ \(element) el.click(); })()",
                following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile))
        case "fill":
            guard let text = actionText else {
                throw ValidationError("fill action requires text argument")
            }
            try checkItIsThere(try await SafariBridge.doJavaScript(
                "(function(){ \(element) el.value = '\(text.escapedForJS)'; el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true})); })()",
                following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile
            ))
        default:
            throw ValidationError("Action must be click or fill")
        }
    }
}
