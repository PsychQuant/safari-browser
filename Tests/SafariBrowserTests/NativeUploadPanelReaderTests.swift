import ApplicationServices
import XCTest
@testable import SafariBrowser

/// #169: what the worker's script asks about Safari's window while a file dialog is open, read without System Events.
final class NativeUploadPanelReaderTests: XCTestCase {
    final class Provider: NativeUploadPanelProvider {
        struct Failed: Error {}
        struct Element { var role = "AXGroup", children: [Int] = [], id = 0, title: String?, enabled: Bool? = true, subrole: String? = "AXStandardWindow" }
        typealias Node = Int; var nodes: [Int: Element], order = [2, 1], focused: Int? = 1, front: Bool? = true, pressed: [Int] = [], fails: Set<String> = [], isTaken = true
        /// Window 901 is node 1, behind window 902: a page and the file dialog, which has its buttons in a split group.
        init() {
            nodes = [
                1: Element(role: "AXWindow", children: [10, 11], id: 901), 2: Element(role: "AXWindow", children: [20], id: 902),
                10: Element(role: "AXSplitGroup"), 11: Element(role: "AXSheet", children: [12]),
                12: Element(role: "AXSplitGroup", children: [13, 14, 15]), 13: Element(role: "AXScrollArea"),
                14: Element(role: "AXButton", title: "取消"), 15: Element(role: "AXButton", title: "上傳"), 20: Element(role: "AXToolbar"),
            ]
        }
        func isFrontmost() throws -> Bool? { if fails.contains("front") { throw Failed() }; return front }
        func windows() throws -> [Int] { if fails.contains("windows") { throw Failed() }; return order }
        func focusedWindow() throws -> Int? { if fails.contains("focused") { throw Failed() }; return focused }
        func windowID(_ node: Int) throws -> Int { nodes[node]!.id }
        func string(_ node: Int, _ attribute: String) throws -> String? {
            if fails.contains("\(attribute) \(node)") { throw Failed() }
            return attribute == "AXRole" ? nodes[node]!.role : attribute == "AXSubrole" ? nodes[node]!.subrole : nodes[node]!.title
        }
        func flag(_ node: Int, _ attribute: String) throws -> Bool? { if fails.contains("\(attribute) \(node)") { throw Failed() }; return nodes[node]!.enabled }
        func elements(_ node: Int, _ attribute: String, limit: Int) throws -> [Int] { if fails.contains("children \(node)") { throw Failed() }; return nodes[node]!.children }
        func prepareToPress(_ node: Int) throws { if fails.contains("prepare") { throw Failed() } }
        func press(_ node: Int) -> Bool { pressed.append(node); return isTaken }
    }

    private func ask(_ question: String, _ change: (Provider) -> Void = { _ in }, window: Int = 901) -> String {
        let provider = Provider(); change(provider)
        return NativeUploadPanelReader.answer(question, provider: provider, windowID: window)
    }

    // spectra-scenario: file-upload / The window and its dialog are read / what each question answers
    func testWhatIsAnsweredToEachQuestion() {
        XCTAssertEqual(ask("front"), "YES"); XCTAssertEqual(ask("front") { $0.front = false }, "NO")
        XCTAssertEqual(ask("first"), "NO"); XCTAssertEqual(ask("first") { $0.order = [1, 2] }, "YES")
        // The sheets are those of the window with this id, wherever it stands.
        XCTAssertEqual(ask("sheets"), "1"); XCTAssertEqual(ask("sheets", window: 902), "0")
        XCTAssertEqual(ask("sheets") { $0.nodes[1]!.children = [10, 11, 11] }, "2")
        XCTAssertEqual(ask("nested"), "NO"); XCTAssertEqual(ask("nested") { $0.nodes[11]!.children = [12, 16]; $0.nodes[16] = .init(role: "AXSheet") }, "YES")
        XCTAssertEqual(ask("nested", window: 902), "NO")
        XCTAssertEqual(ask("button"), "上傳")
    }

    // spectra-scenario: file-upload / The window and its dialog are read / a panel in front of the window
    func testAPanelThatTakesNoTypingIsNotTheFirstWindow() {
        func panel(_ provider: Provider) { provider.nodes[3] = .init(role: "AXWindow", id: 903, subrole: "AXDialog"); provider.order = [3, 1, 2] }
        XCTAssertEqual(ask("first", panel), "YES")
        XCTAssertEqual(ask("first") { panel($0); $0.nodes[3]!.subrole = nil }, "YES")
        XCTAssertEqual(ask("first") { panel($0); $0.focused = 3 }, "NO", "it takes what is typed")
        XCTAssertEqual(ask("first") { panel($0); $0.focused = nil }, "NO", "nobody knows whether it does")
        XCTAssertEqual(ask("first") { panel($0); $0.nodes[3]!.subrole = "AXStandardWindow" }, "NO")
        XCTAssertEqual(ask("first") { panel($0); $0.order = [3, 2, 1] }, "NO", "another window is behind the panel")
        XCTAssertEqual(ask("first") { panel($0); $0.order = [3] }, "UNKNOWN")
        XCTAssertEqual(ask("first") { panel($0); $0.fails = ["AXSubrole 3"] }, "UNKNOWN")
    }

    // spectra-scenario: file-upload / The window and its dialog are read / what cannot be read
    func testWhatCannotBeReadIsNoAnswer() {
        for (question, failures) in [("front", ["front"]), ("first", ["windows", "focused"]), ("sheets", ["windows", "children 1", "AXRole 10", "AXRole 11"]),
                                     ("nested", ["windows", "children 1", "children 11", "AXRole 12"]), ("button", ["windows", "children 11", "children 12", "AXRole 13", "AXTitle 14", "AXEnabled 15"])] {
            for failure in failures { XCTAssertEqual(ask(question) { $0.fails = [failure] }, "UNKNOWN", "\(question), \(failure)") }
        }
        XCTAssertEqual(ask("front") { $0.front = nil }, "UNKNOWN")
        for question in ["sheets", "nested", "button"] {
            XCTAssertEqual(ask(question, window: 903), "UNKNOWN", "no such window")
            XCTAssertEqual(ask(question) { $0.nodes[2]!.id = 901 }, "UNKNOWN", "two of that id")
        }
        XCTAssertEqual(ask("first") { $0.order = [] }, "UNKNOWN"); XCTAssertEqual(ask("anything else"), "UNKNOWN")
    }

    // spectra-scenario: file-upload / The button of the file dialog / one named button
    func testTheButtonIsTheOneWithAnExactNameThatCanBePressed() {
        for title in ["Open", "Upload", "打開", "開啟", "上傳"] { XCTAssertEqual(ask("button") { $0.nodes[15]!.title = title }, title) }
        for title in ["open", "Öpen", "Open…", "儲存", "", nil] as [String?] { XCTAssertEqual(ask("button") { $0.nodes[15]!.title = title }, "NONE", title ?? "nil") }
        XCTAssertEqual(ask("button") { $0.nodes[14]!.title = "Open" }, "NONE", "two of them")
        XCTAssertEqual(ask("button") { $0.nodes[15]!.enabled = false }, "DISABLED")
        XCTAssertEqual(ask("button") { $0.nodes[15]!.enabled = nil }, "UNKNOWN")
        // In the dialog itself, or in a split group right in it, and nowhere else.
        XCTAssertEqual(ask("button") { $0.nodes[11]!.children = [12, 15]; $0.nodes[12]!.children = [13, 14] }, "上傳")
        XCTAssertEqual(ask("button") { $0.nodes[12]!.children = [13, 14]; $0.nodes[13] = .init(role: "AXSplitGroup", children: [15]) }, "NONE")
        // Not with a second dialog about.
        XCTAssertEqual(ask("button") { $0.nodes[11]!.children = [12, 16]; $0.nodes[16] = .init(role: "AXSheet") }, "UNKNOWN")
        XCTAssertEqual(ask("button") { $0.nodes[1]!.children = [10, 11, 16]; $0.nodes[16] = .init(role: "AXSheet") }, "UNKNOWN")
        XCTAssertEqual(ask("button") { $0.nodes[1]!.children = [10] }, "UNKNOWN")
    }

    // spectra-scenario: file-upload / The button of the file dialog / the press
    func testTheButtonIsPressedOnceAndOnlyWhenItIsAllowed() {
        func press(_ title: String = "上傳", _ change: (Provider) -> Void = { _ in }, allow: Bool = true) -> (String, [Int], Int) {
            let provider = Provider(); change(provider); var asked = 0
            let answer = NativeUploadPanelReader.press(title, provider: provider, windowID: 901) { asked += 1; return allow }
            return (answer, provider.pressed, asked)
        }
        XCTAssertTrue(press() == ("PRESSED", [15], 1))
        // It is certain that it was not taken: that is said, and it is not made again.
        XCTAssertTrue(press("上傳", { $0.isTaken = false }) == ("REFUSED", [15], 1))
        for (status, taken) in [(.success, true), (.cannotComplete, true), (.invalidUIElement, false), (.actionUnsupported, false), (.failure, false)] as [(AXError, Bool)] {
            XCTAssertEqual(NativeUploadPanelReader.canBeTaken(status), taken, "\(status.rawValue)")
        }
        // Too late, before anybody is asked.
        XCTAssertTrue(press("上傳", { $0.fails = ["prepare"] }) == ("UNREAD", [], 0))
        XCTAssertTrue(press("上傳", allow: false) == ("REFUSED", [], 1))
        // Another button than the one that was read, or none: nobody is asked, and nothing is pressed.
        XCTAssertTrue(press("Open") == ("REFUSED", [], 0)); XCTAssertTrue(press("取消") == ("REFUSED", [], 0)); XCTAssertTrue(press("NONE") == ("REFUSED", [], 0))
        XCTAssertTrue(press("上傳", { $0.nodes[15]!.enabled = false }) == ("REFUSED", [], 0))
        // No answer: nothing is pressed, and it can be asked again.
        for change in [{ $0.fails = ["windows"] }, { $0.nodes[1]!.children = [10] }] as [(Provider) -> Void] { XCTAssertTrue(press("上傳", change) == ("UNREAD", [], 0)) }
    }
}
