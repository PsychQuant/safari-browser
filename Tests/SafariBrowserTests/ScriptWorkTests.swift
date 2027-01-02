import XCTest

@testable import SafariBrowser

final class ScriptWorkTests: XCTestCase {
  func testRawIdentifiersAreScannedAtOriginalOffsets() {
    let raw = "abc${raw:變數12}d"
    XCTAssertEqual(ScriptCode.rawReference(in: Array(raw), at: 3)?.name, "變數12")
    XCTAssertEqual(ScriptCode.rawReference(in: Array(raw), at: 3)?.end, raw.count - 1)
    XCTAssertEqual(
      VariableStore.rawReferences(in: String(repeating: raw, count: 1000)),
      Array(repeating: "變數12", count: 1000))
    for bad in ["${raw:}", "${raw:123}", "${raw:foo", "\\${raw:no}"] {
      XCTAssertTrue(VariableStore.rawReferences(in: bad).isEmpty)
    }
  }

  func testNoReferencePreservesUnicodeAndBackslashes() async throws {
    let text = "e\u{301}😀\\\n" + String(repeating: "xyz", count: 9000)
    let store = VariableStore()
    let substituted = try await store.substitute(text)
    XCTAssertTrue(substituted.utf8.elementsEqual(text.utf8))
    XCTAssertFalse(VariableStore.containsReference(text))
    XCTAssertTrue(VariableStore.references(in: text).isEmpty)
    XCTAssertEqual(VariableStore.part(of: text, before: []), text)
    let escaped = try await store.substitute("\\$a")
    XCTAssertEqual(escaped, "$a")
  }

  func testParsedStepsAndConditionalValuesStayDynamic() async throws {
    let source = #"[{"cmd":"wait","args":["0"],"if":"$value equals \"yes\""}]"#
    let rows = try JSONSerialization.jsonObject(with: Data(source.utf8))
    XCTAssertEqual(
      try ScriptInterpreter.parseSteps(rows, maxSteps: 1),
      try ScriptInterpreter.parseScript(source: source, maxSteps: 1))
    XCTAssertThrowsError(try ScriptInterpreter.parseSteps(rows, maxSteps: 0))
    let condition = try ExpressionEvaluator.parse("$value equals \"yes\"")
    let store = VariableStore()
    await store.bind(name: "value", value: "yes")
    let first = await ExpressionEvaluator.evaluate(condition, store: store)
    await store.bind(name: "value", value: "no")
    let second = await ExpressionEvaluator.evaluate(condition, store: store)
    XCTAssertTrue(first)
    XCTAssertFalse(second)
  }

  func testSharedOptionsRequireTheValidatedBytesAndNoOverride() throws {
    let flags = ["--url", "é", "--profile", "School"]
    let parsed = try TargetOptions.parse(flags)
    let dispatcher = InProcessStepDispatcher(validatedTarget: (flags, parsed))
    XCTAssertEqual(dispatcher.sharedOptions(for: flags, hasOverride: false)?.profileFlag, "School")
    XCTAssertNil(dispatcher.sharedOptions(for: flags, hasOverride: true))
    XCTAssertNil(
      dispatcher.sharedOptions(
        for: ["--url", "e\u{301}", "--profile", "School"], hasOverride: false))
    XCTAssertNil(dispatcher.sharedOptions(for: flags + ["--"], hasOverride: false))
    XCTAssertNil(
      dispatcher.sharedOptions(for: ["--url=é", "--profile", "School"], hasOverride: false))
    XCTAssertNil(InProcessStepDispatcher().sharedOptions(for: flags, hasOverride: false))
    for args in [[], ["--url-regex", "^https://example[.]com/"], ["--profile=-Work"]] {
      let request = InProcessStepDispatcher(validatedTarget: (args, try TargetOptions.parse(args)))
      XCTAssertNotNil(request.sharedOptions(for: args, hasOverride: false))
    }
  }

  func testTypedAndDaemonResultsAgreeOnErrorsAndProfileNotes() throws {
    let steps = try ScriptInterpreter.parseScript(
      source: #"[{"cmd":"get url"},{"cmd":"get url","args":["--profile","Home"]}]"#, maxSteps: 2)
    try PreferredProfile.$setting.withValue(.named(.init(name: "Work", source: .environment))) {
      for index in [-1, 0, 1, 2] {
        let results: [StepResult] = [
          .skipped(step: 0, reason: "if:false"),
          .error(step: index, code: "documentNotFound", message: "x"),
        ]
        let rows = try ExecCommand.DaemonResults(StepResult.encodeArray(results)).rows
        XCTAssertTrue(StepResult.hasError(inRows: rows))
        let typed = PreferredProfile.note(afterResults: results, of: steps)
        XCTAssertEqual(typed, PreferredProfile.note(afterRows: rows, of: steps))
        XCTAssertEqual(typed != nil, index == 0)
      }
      let odd = try ExecCommand.DaemonResults("[null]")
      XCTAssertFalse(StepResult.hasError(inRows: odd.rows))
      XCTAssertNil(PreferredProfile.note(afterRows: odd.rows, of: steps))
    }
  }
}
