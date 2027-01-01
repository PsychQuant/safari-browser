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
        // The value is compared as it is, not put into a selector: a quote or a backslash in it means nothing there (#474).
        func byAttribute(_ name: String, _ test: String) -> String {
            """
            (function(){
                var els = document.querySelectorAll('[\(name)]'), value = '\(value.escapedForJS)';
                for (var i = 0; i < els.length; i++) {
                    var has = els[i].getAttribute('\(name)');
                    if (\(test)) { window.__sbFound = els[i]; window.__sbFoundBy = '\(mark)'; return 'OK'; }
                }
                return 'NOT_FOUND';
            })()
            """
        }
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
            byAttribute("role", "value !== '' && has === value")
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
            byAttribute("placeholder", "value !== '' && has.indexOf(value) !== -1")
        default:
            throw ValidationError("Locator must be text, role, label, or placeholder")
        }

        func notFound(_ why: String) -> SafariBrowserError { .foundNothing("find \(locator) \(value.singleQuotedForShell): \(why).") }
        guard !value.isEmpty else { throw notFound("an empty \(locator.lowercased()) is in every element, or in none") }

        enum Action {
            case click
            case fill(String)
        }
        let requested: Action
        switch action.lowercased() {
        case "click":
            requested = .click
        case "fill":
            guard let actionText else { throw ValidationError("fill action requires text argument") }
            requested = .fill(actionText)
        default:
            throw ValidationError("Action must be click or fill")
        }

        // #354: --window N becomes the id of that window, once — after the arguments are checked (verify F12),
        // before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .changes)
        var (documentTarget, firstMatch, warnWriter) = target.resolveWithFirstMatch()
        var profile = target.resolveProfile(); let given = documentTarget

        // #59: `firstMatch` and `warnWriter` go along, or the first of several matches would be taken without a word.
        // #233: the later steps follow the tab in which the element was found, which is where `__sbFound` is.
        // #569: code that fails in the page is an error, and so is a page that says nothing.
        let findResult = try await SafariBridge.answer(to: findJS, following: &documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        profile = SafariBridge.profile(profile, for: documentTarget, foundBy: given)
        guard findResult == "OK" else { throw notFound("no element has it on this page. A page that has not loaded, a frame and Shadow DOM are not searched") }

        let element = "var el = window.__sbFoundBy === '\(mark)' ? window.__sbFound : null; if (!el || !el.isConnected) return 'GONE';"
        func checkItIsThere(_ reply: String) throws {
            guard reply == "GONE" else { return }
            throw notFound("the element was found, but the page or the tab changed before the \(action.lowercased()), which was not done")
        }
        switch requested {
        case .click:
            // Check if element is visible and not obstructed by an overlay (#8)
            let occlusionResult = try await SafariBridge.answer(to: """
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
            if occlusionResult == "HIDDEN" { throw notFound("the element was found, but it is hidden") }
            if occlusionResult.hasPrefix("OBSTRUCTED:") { throw notFound("the element was found, but a \(occlusionResult.dropFirst(11)) element is in front of it") }
            try checkItIsThere(try await SafariBridge.act(
                "(function(){ \(element) el.click(); return 'OK'; })()",
                target: documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile))
        case .fill(let text):
            try checkItIsThere(try await SafariBridge.act(
                "(function(){ \(element) el.value = '\(text.escapedForJS)'; el.dispatchEvent(new Event('input',{bubbles:true})); el.dispatchEvent(new Event('change',{bubbles:true})); return 'OK'; })()",
                target: documentTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile))
        }
    }
}
