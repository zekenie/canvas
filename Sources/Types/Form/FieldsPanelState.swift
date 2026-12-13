import Canvas
import Formulas
import Observation

/// What the panel's Fields hold that no document does: what the person is in the middle of, for the shape shown, and the word that
/// answers landed, which come with no commit to the shape and so make nothing else draw its values again.
///
/// - `typing`: the value of the shape's own that a box is typed in, which keeps its place in the section, and the section with it, though
///   it was emptied.
/// - `begun`: the formula that is being begun (`=` typed in a value's box).
/// - `back`: the value whose formula Return took away, whose box the keyboard goes back to.
///
/// One box has the keyboard, so there is one of each, let go as the keyboard leaves it or its view goes.
@MainActor
@Observable
final class FieldsPanelState {
    /// A formula that is being begun: whose, and what the value held before.
    struct Begun: Equatable {
        let shape: ShapeID
        let key: String
        let before: HeldValue
    }

    private struct Back: Equatable {
        let shape: ShapeID
        let key: String
    }

    @ObservationIgnored private weak var editor: CanvasEditor?
    @ObservationIgnored private var shape: ShapeID?
    @ObservationIgnored private var isListening = false
    private var landings = 0
    private var typing: OwnValueTyping?
    private var begun: Begun?
    private var back: Back?
    /// The row each renamed value of the shape shown is, by its name now: the one it was, so that the keyboard stays in it.
    @ObservationIgnored private var rows: (shape: ShapeID, byKey: [String: String])?

    init(editor: CanvasEditor) {
        self.editor = editor
    }

    /// Read in the body of a view that says what formulas came to for `shape`: it draws again as they land. The engine is listened to when
    /// first asked, since its plugin is after the one that makes this.
    func observe(_ shape: ShapeID) {
        self.shape = shape
        if !isListening, let formulas = editor?.formulas {
            isListening = true
            formulas.onChange { [weak self] change in self?.answersLanded(change) }
        }
        _ = landings
    }

    private func answersLanded(_ change: FormulaAnswersChange) {
        guard let shape, change.slots[shape] != nil else { return }
        landings += 1
    }

    // MARK: A value typed in

    func typing(in shape: ShapeID) -> OwnValueTyping? { typing?.shape == shape ? typing : nil }

    /// A value of the shape's own is typed in: the same one for as long as the keyboard is in its box.
    func type(in key: String, of shape: ShapeID) -> OwnValueTyping? {
        if let typing, typing.shape == shape, typing.key == key { return typing }
        guard let record = editor?.shape(inFile: shape), let book = editor?.fieldBook else { return nil }
        typing = OwnValueTyping(key, of: record, in: book)
        return typing
    }

    func stopTyping(in key: String, of shape: ShapeID) {
        if typing?.shape == shape, typing?.key == key { typing = nil }
        if goesBack(to: key, of: shape) { back = nil }
    }

    /// Whether a value emptied on the way is all the shape's Fields have, which keeps the section shown.
    func holds(_ shape: ShapeID) -> Bool { typing?.shape == shape }

    // MARK: A formula begun

    func begun(_ key: String, of shape: ShapeID) -> Begun? { begun?.shape == shape && begun?.key == key ? begun : nil }

    func begin(_ key: String, of shape: ShapeID, before: HeldValue) { begun = Begun(shape: shape, key: key, before: before) }

    func endBegun(_ key: String, of shape: ShapeID) {
        if begun?.shape == shape, begun?.key == key { begun = nil }
    }

    /// The formula of the value was taken away from under the keyboard: it goes to the value's box, which keeps its row with nothing in it.
    func goBack(to key: String, of shape: ShapeID) {
        if editor?.shape(inFile: shape).map({ editor?.fieldBook?.fields(of: $0).field(named: key) == nil }) == true { _ = type(in: key, of: shape) }
        back = Back(shape: shape, key: key)
    }

    func goesBack(to key: String, of shape: ShapeID) -> Bool { back == Back(shape: shape, key: key) }

    // MARK: A name changed

    func renamed(_ key: String, to new: String, of shape: ShapeID) {
        let row = self.row(of: key, on: shape)
        var byKey = rows?.shape == shape ? rows?.byKey ?? [:] : [:]
        byKey[key] = nil
        byKey[new] = row
        rows = (shape, byKey)
    }

    /// What tells a value's row from the others: its name, or the one it had when its row was first shown.
    func row(of key: String, on shape: ShapeID) -> String {
        guard let rows, rows.shape == shape else { return key }
        // Another value under the name that one had is another row.
        return rows.byKey[key] ?? (rows.byKey.values.contains(key) ? key + " " : key)
    }
}

extension FieldsPanelState: EditorService {}
