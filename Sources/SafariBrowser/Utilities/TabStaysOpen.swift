import Foundation

/// #595: a close can still take effect later. Never tell the caller to retry it.
struct TabStaysOpen: LocalizedError, Equatable {
    let place: SafariBridge.TabPlace?
    let windowID: Int?
    /// Another tab may have disappeared to the left of the requested slot.
    let positionsMayHaveShifted: Bool

    init(place: SafariBridge.TabPlace?, windowID: Int?, positionsMayHaveShifted: Bool) {
        self.place = place
        self.windowID = place?.window ?? windowID
        self.positionsMayHaveShifted = positionsMayHaveShifted
    }

    init(unconfirmedWindow id: Int?, tab: Int?) {
        let known = id.flatMap { window in tab.map { SafariBridge.TabPlace(window: window, tab: $0) } }
        self.init(place: known, windowID: id, positionsMayHaveShifted: true)
    }

    var errorDescription: String? {
        let window = windowID.map { " of window id \($0)" } ?? ""
        let tab = place.map { "tab \($0.tab)" } ?? "the tab"
        let list = "safari-browser dialog list" + (windowID.map { " --window-id \($0)" } ?? "")
        return """
            It is not known that Safari closed \(tab)\(window). The result could not be verified.
            A dialog in the window can keep the tab open, and it can close later, when the dialog is answered.
            Look at the window before you go on, and do not repeat the close: \(list)
            """
    }
}

extension SafariBridge {
    /// The lenient TabPlace decoder also accepts the replies of open and tab new.
    /// A place alone is only a pre-close observation, never proof of closure.
    static func confirmedClose(_ answer: String, windowID: Int?, tab: Int?) throws -> TabPlace? {
        let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if windowID == nil, answer == closeNotAsked { return nil }
        let fields = answer.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 3,
              let id = Int(fields[0]), id > 0, String(id) == fields[0],
              let slot = Int(fields[1]), slot > 0, String(slot) == fields[1],
              windowID == nil || windowID == id, tab == nil || tab == slot,
              fields[2] == "closed" || fields[2] == "open" || fields[2] == "changed" else {
            throw TabStaysOpen(unconfirmedWindow: windowID, tab: tab)
        }
        let place = TabPlace(window: id, tab: slot)
        guard fields[2] == "closed" else {
            throw TabStaysOpen(place: place, windowID: id, positionsMayHaveShifted: fields[2] == "changed")
        }
        return place
    }
}
