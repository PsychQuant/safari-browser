import ArgumentParser
import Foundation

struct SnapshotCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "snapshot",
        abstract: "Scan interactive elements and assign @ref IDs"
    )

    @Flag(name: .shortAndLong, help: "Only interactive elements (default)")
    var interactive = false

    @Flag(name: .shortAndLong, help: "Exclude hidden/invisible elements")
    var compact = false

    @Option(name: .shortAndLong, help: "Scope to descendants of this CSS selector")
    var selector: String?

    @Option(name: .shortAndLong, help: "Max DOM depth to scan")
    var depth: Int?

    @Flag(name: .long, help: "Full page state: accessibility tree + metadata + live regions + dialogs + validation")
    var page = false

    @Flag(name: .long, help: "Output as JSON array")
    var json = false

    @OptionGroup var target: TargetOptions

    /// The label of an `input` that has nothing but its value: JavaScript, for `el`. A password is never in it, also when
    /// Safari filled it in: what is printed ends up in a transcript or a log (#560).
    private static let valueLabelJS = #"(el.type === 'password' ? 'value=(hidden)' : 'value="' + el.value.substring(0, 40) + '"')"#

    func run() async throws { try await PageVisibilityWatch.reading { try await read() } }

    private func read() async throws {
        // #354: --window N becomes the id of that window, once, before anything reaches Safari.
        let target = try await self.target.pinWindowAtStart(for: .reads)
        if page {
            try await runPageScan(target: target)
            return
        }
        let scopeJS = if let selector {
            "document.querySelector('\(selector.escapedForJS)')"
        } else {
            "document.body || document"
        }

        let depthCheck = if let depth {
            """
            function getDepth(el, root) {
                var d = 0; var n = el;
                while (n && n !== root && d <= \(depth)) { d++; n = n.parentElement; }
                return d;
            }
            """
        } else {
            "function getDepth() { return 0; }"
        }

        let depthFilter = if let depth {
            "if (getDepth(el, root) > \(depth)) continue;"
        } else {
            ""
        }

        let compactFilter = compact ? """
            if (!cs) cs = getComputedStyle(el);
            if (cs.display === 'none' || cs.visibility === 'hidden') continue;
            var r = el.getBoundingClientRect();
            if (r.width === 0 && r.height === 0) continue;
            """ : ""

        let js = """
            (function(){
                var root = \(scopeJS);
                if (!root) return JSON.stringify({error: 'Scope element not found'});
                \(depthCheck)
                var sel = 'input,button,a,select,textarea,[role="button"],[role="link"],[role="menuitem"],[role="tab"],[contenteditable],[onclick]';
                var els = root.querySelectorAll(sel);
                var wantJSON = \(json);
                // The href of a link in an SVG is an object, and its address is the baseVal of it, as the page wrote it:
                // also with a line end, which would begin a line of its own in the listing (#663).
                function addressOf(el) {
                    var href = el.href;
                    if (href && typeof href === 'object') href = href.baseVal;
                    return typeof href === 'string' ? href : '';
                }
                var href, shortText;
                window.__sbRefs = [];
                var results = [];
                var jsonResults = [];
                for (var i = 0; i < els.length; i++) {
                    var el = els[i];
                    \(depthFilter)
                    var cs = null;
                    if (el.tagName !== 'INPUT' && el.type !== 'hidden' && el.offsetParent === null) {
                        cs = getComputedStyle(el);
                        if (cs.position !== 'fixed' && cs.position !== 'sticky') continue;
                    }
                    \(compactFilter)
                    window.__sbRefs.push(el);
                    var idx = window.__sbRefs.length;
                    var tag = el.tagName.toLowerCase();
                    var clsArr = Array.prototype.slice.call(el.classList, 0, 3);
                    if (wantJSON) {
                        var jo = {ref: '@e' + idx, tag: tag};
                        if (el.type) jo.type = el.type;
                        if (el.id) jo.id = el.id;
                        if (clsArr.length) jo.classes = clsArr;
                        if (el.disabled) jo.disabled = true;
                        if (el.placeholder) jo.placeholder = el.placeholder;
                        else if (el.getAttribute('aria-label')) jo.ariaLabel = el.getAttribute('aria-label');
                        else if ((shortText = (el.textContent || "").trim()) && shortText.length < 60) jo.text = shortText.replace(/\\s+/g, ' ');
                        else if (href = addressOf(el)) jo.href = href;
                        jsonResults.push(jo);
                    } else {
                        var desc = '';
                        if (el.type && el.type !== 'submit' && el.type !== 'button') desc += '[type="' + el.type + '"]';
                        if (el.type === 'submit') desc += '[type="submit"]';
                        if (el.disabled) desc += '[disabled]';
                        var idStr = el.id ? '  #' + el.id : '';
                        var clsStr = clsArr.length > 0 ? '  .' + clsArr.join('.') : '';
                        var label = '';
                        if (el.placeholder) label = 'placeholder="' + el.placeholder + '"';
                        else if (el.getAttribute('aria-label')) label = 'aria-label="' + el.getAttribute('aria-label') + '"';
                        else if ((shortText = (el.textContent || "").trim()) && shortText.length < 60) label = '"' + shortText.replace(/\\s+/g, ' ') + '"';
                        else if (el.value && tag === 'input') label = \(Self.valueLabelJS);
                        else if (href = addressOf(el)) label = 'href="' + href.replace(/\\s+/g, ' ').substring(0, 60) + '"';
                        results.push('@e' + idx + '  ' + tag + desc + idStr + clsStr + (label ? '  ' + label : ''));
                    }
                }
                return JSON.stringify(wantJSON ? {json: jsonResults} : {refs: results}, \(Self.wholeCharactersJS));
            })()
            """

        guard let parsed = try await snapshotReply(js, target: target) else {
            FileHandle.standardError.write(Data("warning: snapshot output could not be parsed. Page may have too many elements.\n".utf8))
            return
        }

        if let error = parsed["error"] as? String {
            throw SafariBrowserError.elementNotFound(error)
        }

        if json {
            if let jsonArr = parsed["json"] as? [[String: Any]] {
                let jsonData = try JSONSerialization.data(withJSONObject: jsonArr, options: [.prettyPrinted, .sortedKeys])
                print(String(data: jsonData, encoding: .utf8) ?? "[]")
            }
        } else {
            if let refs = parsed["refs"] as? [String] {
                for ref in refs { printLine(ref) }
            }
        }
    }

    /// JavaScript, for what a scan answers. A text that is cut can end with one half of an emoji, and a page can write such
    /// a half as well. JSON with a half in it cannot be read, and the whole listing was lost (#666).
    private static let wholeCharactersJS = #"function(k, v) { if (typeof v !== 'string') return v; if (typeof v.toWellFormed === 'function') { try { return v.toWellFormed(); } catch (_) {} } return v.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\uD800-\uDFFF]/g, function(c) { return c.length === 2 ? c : '\uFFFD'; }); }"#

    /// A page writes the labels, and the reader of a listing acts on its lines. A line end in a label would begin a line
    /// that looks like an element, and an escape sequence can write over the lines above, so both are shown, not done (#664).
    private func printLine(_ text: String) { print(TerminalText.visible(text)) }

    private func snapshotReply(_ js: String, target: TargetOptions) async throws -> [String: Any]? {
        func decode(_ reply: String) -> Any? {
            guard !reply.isEmpty else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(reply.utf8))
        }

        var (resolvedTarget, firstMatch, warnWriter) = target.resolveWithFirstMatch()
        let profile = target.resolveProfile()
        let given = resolvedTarget
        // Only oversized strings use the existing one-call slot protocol.
        // The scan itself runs outside the wrapper's scope.
        let wrapped = """
            (function(payload) {
                if (payload.length <= \(JSWrapper.inlineResultLimit)) return payload;
                return \(JSWrapper.inlineExpression("payload"));
            })(\(js))
            """
        let inline = try await SafariBridge.doJavaScript(
            wrapped, following: &resolvedTarget, firstMatch: firstMatch, warnWriter: warnWriter, profile: profile)
        if inline.hasPrefix("SB1:BIG:") {
            guard case .stored(let slot, let length) = JSWrapper.parseInline(inline) else {
                throw SafariBrowserError.appleScriptFailed("Invalid snapshot slot reply.")
            }
            let result = try await JSCommand.readStoredResult(slot: slot, length: length, target: resolvedTarget, firstMatch: firstMatch)
            guard let value = decode(result) as? [String: Any] else {
                throw SafariBrowserError.appleScriptFailed("Invalid stored snapshot.")
            }
            return value
        }
        if let decoded = decode(inline) { return decoded as? [String: Any] }

        // Empty or malformed replies may be truncated. Stay on the tab that answered.
        let large = try await SafariBridge.doJavaScriptLarge(
            js, target: resolvedTarget, firstMatch: firstMatch, warnWriter: warnWriter,
            profile: SafariBridge.profile(profile, for: resolvedTarget, foundBy: given))
        return decode(large) as? [String: Any]
    }

    // MARK: - --page: Full page state scan (#13)

    private func runPageScan(target: TargetOptions) async throws {
        let scopeJS = if let selector {
            "document.querySelector('\(selector.escapedForJS)')"
        } else {
            "document.body || document"
        }

        let js = """
            (function(){
                var root = \(scopeJS);
                if (!root) return JSON.stringify({error: 'Scope element not found'});

                var meta = {
                    url: window.location.href,
                    title: document.title,
                    readyState: document.readyState
                };

                var wantJSON = \(json);
                window.__sbRefs = [];
                var interactiveSelector = 'input,button,a,select,textarea,[role="button"],[role="link"],[role="menuitem"],[role="tab"],[contenteditable],[onclick]';

                var lines = [];
                var jsonTree = [];
                var jsonRefs = [];
                var jsonValidation = [];
                var refCount = 0;
                var maxLines = 2000;
                var totalLines = 0;
                var truncated = false;

                function isHidden(el) {
                    if (el.nodeType !== 1) return false;
                    if (el.getAttribute('aria-hidden') === 'true') return true;
                    var cs = getComputedStyle(el);
                    return cs.display === 'none' || cs.visibility === 'hidden';
                }

                function isInteractive(el) {
                    return el.matches && el.matches(interactiveSelector);
                }

                function getRole(el) {
                    var explicit = el.getAttribute('role');
                    if (explicit) return explicit;
                    var tag = el.tagName;
                    if (tag === 'NAV') return 'navigation';
                    if (tag === 'MAIN') return 'main';
                    if (tag === 'ASIDE') return 'complementary';
                    if (tag === 'HEADER') return 'banner';
                    if (tag === 'FOOTER') return 'contentinfo';
                    if (tag === 'SECTION') return el.getAttribute('aria-label') ? 'region' : null;
                    if (tag === 'FORM') return 'form';
                    if (/^H[1-6]$/.test(tag)) return 'heading';
                    if (tag === 'UL' || tag === 'OL') return 'list';
                    if (tag === 'LI') return 'listitem';
                    if (tag === 'TABLE') return 'table';
                    if (tag === 'DIALOG') return 'dialog';
                    return null;
                }

                function getLabel(el) {
                    if (el.getAttribute('aria-label')) return el.getAttribute('aria-label');
                    if (el.placeholder) return 'placeholder="' + el.placeholder + '"';
                    if (el.tagName === 'A' || el.tagName === 'BUTTON') {
                        var shortText = el.textContent.trim();
                        if (shortText.length < 60) return '"' + shortText.replace(/\\s+/g, ' ') + '"';
                    }
                    if (el.tagName === 'INPUT' && el.value) return \(Self.valueLabelJS);
                    return '';
                }

                function addLine(indent, text, jsonNode) {
                    if (wantJSON) {
                        if (jsonNode) jsonTree.push(jsonNode);
                        return;
                    }
                    totalLines++;
                    if (!truncated && lines.length < maxLines) {
                        lines.push('  '.repeat(indent) + text);
                    } else {
                        truncated = true;
                    }
                }

                function walk(el, depth) {
                    // Children were checked by their parent before recursion.
                    if (el === root && isHidden(el)) return;

                    for (var i = 0; i < el.childNodes.length; i++) {
                        var node = el.childNodes[i];

                        // Text node
                        if (node.nodeType === 3) {
                            var txt = node.textContent.trim().replace(/\\s+/g, ' ');
                            if (txt && txt.length > 0 && txt.length < 200) {
                                // Skip if parent is interactive (label already captured)
                                if (!isInteractive(node.parentElement)) {
                                    addLine(depth, '[text] ' + txt, {type: 'text', text: txt, depth: depth});
                                }
                            }
                            continue;
                        }

                        if (node.nodeType !== 1) continue;
                        if (isHidden(node)) continue;

                        var tag = node.tagName.toLowerCase();
                        var role = getRole(node);

                        // Heading
                        if (/^H[1-6]$/.test(node.tagName)) {
                            var level = parseInt(node.tagName[1]);
                            var hText = node.textContent.trim().replace(/\\s+/g, ' ').substring(0, 120);
                            addLine(depth, '[heading level=' + level + '] ' + hText, {type: 'heading', level: level, text: hText, depth: depth});
                            continue; // don't recurse into heading children
                        }

                        // Landmark
                        if (role === 'navigation' || role === 'main' || role === 'complementary' || role === 'banner' || role === 'contentinfo' || role === 'region' || role === 'form') {
                            var landmarkName = node.getAttribute('aria-label') || '';
                            addLine(depth, '[' + role + (landmarkName ? ' "' + landmarkName + '"' : '') + ']', {type: 'landmark', role: role, name: landmarkName, depth: depth});
                            walk(node, depth + 1);
                            continue;
                        }

                        // List
                        if (role === 'list') {
                            addLine(depth, '[list]', {type: 'list', depth: depth});
                            walk(node, depth + 1);
                            continue;
                        }
                        if (role === 'listitem') {
                            // Get direct text of listitem
                            var liText = '';
                            for (var j = 0; j < node.childNodes.length; j++) {
                                if (node.childNodes[j].nodeType === 3) liText += node.childNodes[j].textContent.trim() + ' ';
                            }
                            liText = liText.trim().replace(/\\s+/g, ' ').substring(0, 120);
                            addLine(depth, '[listitem] ' + (liText ? '"' + liText + '"' : ''), {type: 'listitem', text: liText, depth: depth});
                            walk(node, depth + 1);
                            continue;
                        }

                        // Dialog
                        if (role === 'dialog' || tag === 'dialog') {
                            var isOpen = tag === 'dialog' ? node.open : true;
                            if (isOpen) {
                                var modal = node.getAttribute('aria-modal') === 'true';
                                addLine(depth, '[dialog' + (modal ? ' aria-modal=true' : '') + ']', {type: 'dialog', modal: modal, depth: depth});
                                walk(node, depth + 1);
                            }
                            continue;
                        }

                        // Live region
                        var ariaLive = node.getAttribute('aria-live');
                        if (ariaLive) {
                            var liveText = node.textContent.trim().replace(/\\s+/g, ' ').substring(0, 200);
                            if (liveText) {
                                addLine(depth, '[' + (node.getAttribute('role') || 'region') + ' aria-live=' + ariaLive + '] ' + liveText, {type: 'live', role: node.getAttribute('role') || 'region', ariaLive: ariaLive, text: liveText, depth: depth});
                            }
                            continue; // don't recurse, text already captured
                        }

                        // Interactive element → @ref
                        if (isInteractive(node)) {
                            window.__sbRefs.push(node);
                            refCount++;
                            var ref = '@e' + refCount;
                            var desc = tag;
                            if (node.type && node.type !== 'submit' && node.type !== 'button') desc += '[type="' + node.type + '"]';
                            if (node.type === 'submit') desc += '[type="submit"]';
                            if (node.disabled) desc += '[disabled]';
                            var lbl = getLabel(node);
                            var refLine = ref + ' ' + desc + (lbl ? ' ' + lbl : '');
                            addLine(depth, refLine, null);
                            if (wantJSON) jsonRefs.push({ref: ref, tag: tag, type: node.type || undefined, label: lbl || undefined, depth: depth});

                            // checkValidity() dispatches invalid events. A read must leave page handlers alone.
                            if ((tag === 'input' || tag === 'select' || tag === 'textarea') && node.willValidate && !node.validity.valid) {
                                var msg = node.validationMessage || 'invalid';
                                addLine(depth, '  [invalid: "' + msg + '"]', null);
                                if (wantJSON) jsonValidation.push({ref: ref, tag: tag, message: msg});
                            }
                            // Don't recurse into interactive elements
                            continue;
                        }

                        // Table
                        if (role === 'table') {
                            var caption = node.querySelector('caption');
                            addLine(depth, '[table' + (caption ? ' "' + caption.textContent.trim().substring(0, 60) + '"' : '') + ']', {type: 'table', depth: depth});
                            walk(node, depth + 1);
                            continue;
                        }

                        // Generic container — recurse without adding a line
                        walk(node, depth);
                    }
                }

                walk(root, 0);

                return JSON.stringify(wantJSON
                    ? {meta: meta, jsonTree: jsonTree, jsonRefs: jsonRefs, jsonValidation: jsonValidation}
                    : {meta: meta, lines: lines, totalLines: totalLines, truncated: truncated}, \(Self.wholeCharactersJS));
            })()
            """

        guard let parsed = try await snapshotReply(js, target: target) else {
            FileHandle.standardError.write(Data("warning: page scan output could not be parsed.\n".utf8))
            return
        }

        if let error = parsed["error"] as? String {
            throw SafariBrowserError.elementNotFound(error)
        }

        let meta = parsed["meta"] as? [String: Any] ?? [:]
        let lines = parsed["lines"] as? [String] ?? []
        let totalLines = parsed["totalLines"] as? Int ?? lines.count
        let truncated = parsed["truncated"] as? Bool ?? false

        if json {
            let jsonOutput: [String: Any] = [
                "url": meta["url"] ?? "",
                "title": meta["title"] ?? "",
                "readyState": meta["readyState"] ?? "",
                "tree": parsed["jsonTree"] ?? [],
                "refs": parsed["jsonRefs"] ?? [],
                "validation": parsed["jsonValidation"] ?? [],
            ]
            if let jsonData = try? JSONSerialization.data(withJSONObject: jsonOutput, options: [.prettyPrinted, .sortedKeys]) {
                print(String(data: jsonData, encoding: .utf8) ?? "{}")
            }
        } else {
            // Metadata header
            printLine("URL: \(meta["url"] as? String ?? "")")
            printLine("Title: \(meta["title"] as? String ?? "")")
            printLine("Loading: \(meta["readyState"] as? String ?? "")")
            print("")

            for line in lines { printLine(line) }

            if truncated {
                print("... truncated (\(totalLines) total lines). Use -s \"<selector>\" to narrow scope.")
            }
        }
    }
}
