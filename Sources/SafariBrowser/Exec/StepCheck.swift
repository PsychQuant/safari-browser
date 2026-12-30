import Foundation

/// What a step wants to be true before it runs (`before`) or after it ran (`after`) (#493). `js` runs in the tab of the
/// step, and what the `js` command would print for it has to be exactly `equals`, apart from line breaks at the ends: the
/// value of a step has none there.
struct StepCheck: Equatable {
    static let defaultWithin = 5000, longestWithin = 600_000
    static let interval: UInt64 = 250_000_000

    let js: String
    let equals: String
    /// How long, in milliseconds, `after` waits for the page to get there. The CLI asks again and again: a timer in the
    /// page runs slowly in a tab that nobody sees. A step does not wait for its `before`.
    let within: Int

    init(_ raw: AnyCodable, key: String) throws {
        func refuse(_ text: String) -> ScriptParseError { .invalidStepSchema("'\(key)' \(text)") }
        guard let object = raw.raw as? [String: AnyCodable] else { throw refuse("must be an object with 'js' and 'equals'") }
        let allowed: Set = key == "after" ? ["js", "equals", "within"] : ["js", "equals"]
        if let unknown = object.keys.filter({ !allowed.contains($0) }).min() { throw refuse("has no key '\(unknown)'") }
        guard let js = object["js"]?.stringValue, let equals = object["equals"]?.stringValue else {
            throw refuse("needs 'js' and 'equals', both text")
        }
        self.js = js
        self.equals = equals
        guard let within = object["within"] else { within = key == "after" ? Self.defaultWithin : 0; return }
        guard let number = within.raw as? Int, (0...Self.longestWithin).contains(number) else {
            throw refuse("takes a whole number of milliseconds from 0 to \(Self.longestWithin) as 'within'")
        }
        self.within = number
    }

    func dictionary(isAfter: Bool) -> [String: Any] {
        isAfter ? ["js": js, "equals": equals, "within": within] : ["js": js, "equals": equals]
    }
}

extension ScriptInterpreter {
    /// Nil when the page gives what the check expects, or else what it gave, or why it could not be asked. Only a
    /// cancelled run throws: a check that cannot be asked holds no more than one that fails. `target` is the target of the step.
    func fault(of check: StepCheck, at target: [String], sharedTargetArgs: [String], store: VariableStore) async throws -> String? {
        let code: String, expected: String
        do {
            code = try await store.substitute(inCode: check.js)
            expected = try await store.substitute(check.equals).trimmingCharacters(in: .newlines)
        } catch let error as ScriptDispatchError { return "`\(check.js)` could not be asked: \(error.message)" }
        let asked = code.hasPrefix("-") ? target + ["--", code] : [code] + target
        let deadline = ContinuousClock.now + .milliseconds(check.within)
        while true {
            try DaemonRequestContext.checkStillWanted()
            let seen: String
            do {
                func ask() async throws -> String {
                    try await dispatcher.dispatch(cmd: "js", args: asked, sharedTargetArgs: sharedTargetArgs).trimmingCharacters(in: .newlines)
                }
                var value = try await ask()
                // `js` prints nothing as well when another page came while the code ran, so nothing has to be the answer twice.
                if expected.isEmpty, value.isEmpty { value = try await ask() }
                // By bytes: for Swift, two spellings of an accented letter are equal.
                if value.utf8.elementsEqual(expected.utf8) { return nil }
                seen = "gave \(quoted(value))"
            } catch let error as CancellationError {
                throw error
            } catch let error as ScriptDispatchError {   // the same at every try
                return "`\(check.js)` could not be asked: \(error.message)"
            } catch {   // the page can be on its way to another one
                seen = "failed: \(quoted((error as? LocalizedError)?.errorDescription ?? "\(error)", isAnError: true))"
            }
            if ContinuousClock.now >= deadline {
                return (check.within > 0 ? "after \(check.within) ms " : "") + "`\(check.js)` \(seen), and not \(quoted(expected))"
            }
            try await Task.sleep(nanoseconds: StepCheck.interval)
        }
    }

    /// In an error the text of the page is escaped already (#581): a backslash of it stays one.
    private func quoted(_ text: String, isAnError: Bool = false) -> String { "\"" + TerminalText.escaped(redact(text), limit: 200, keepsBackslashes: isAnError) + "\"" }
}
