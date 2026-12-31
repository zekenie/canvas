import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Selection
import TestKit
import Titles

// A double-click on a title's pill types the title (`PillNaming`), whatever the kind does with a double-click on itself: on a memo, a kind of
// the test's own whose words are typed in by a double-click on it; on a plaque, which has nothing to type on the canvas; on a sign, whose own
// editor is its name's field. A memo at (100, 100), 200 × 120, at 100% from the origin, so its pill's row is 27 to 9 points above it.

struct Memo: BoxShapeProps {
    static let kind: ShapeKind = "memo"
    static let properties = Properties<Memo> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor
struct MemoDefinition {}

extension MemoDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Memo>, in context: RenderContext) { context.fillWithShadow(CGPath(rect: shape.frame, transform: nil), .white) }
}

extension MemoDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<Memo>, context: EditContext<Memo>) -> EditingView {
        let words = NSTextView(frame: .zero)
        return EditingView(view: words, firstResponder: words)
    }
}

struct MemosPlugin: CanvasPlugin {
    var id: PluginID { "memos" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(MemoDefinition()) { memo in
            memo.label("Memo", systemImage: "note")
            memo.title(placeholderInPill: "Name")
        }
    }
}

@MainActor private func memos(_ more: [any CanvasPlugin] = []) throws -> (EditorHarness, ShapeID) {
    let h = try EditorHarness { try titleEditor([MemosPlugin(), SignsPlugin()] + more, scheduler: $0) }
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return (h, h.add(Memo(CGRect(x: 100, y: 100, width: 200, height: 120))))
}

/// A double-click as AppKit sends it, at a shape's pill.
@MainActor private func doubleClickPill(_ h: EditorHarness, _ id: ShapeID) throws {
    let pill = try require(h.editor.titlePillRect(of: id))
    let point = h.editor.camera.toView(CGPoint(x: pill.midX, y: pill.midY))
    h.click(at: point)
    h.click(at: point, clickCount: 2)
}

@MainActor private func field(_ h: EditorHarness) throws -> TitleField {
    try require(h.editor.card?.view as? TitleField, "a field on a card")
}

@MainActor private func type(_ h: EditorHarness, _ text: String) throws {
    let field = try field(h).field
    field.insertText(text, replacementRange: NSRange(location: 0, length: field.string.utf16.count))
}

@MainActor let pillNamingTests = Suite("A double-click on a title's pill", [
    test("types the title in a field over the pill, one step, the words left alone; Return is done") {
        let (h, memo) = try memos()
        h.editor.transact { $0.update(memo) { $0[TitleProperty.self] = "tone" } }
        try doubleClickPill(h, memo)
        expectEqual(h.editor.editingShapeID, nil, "the words aren't opened")
        expectEqual(h.editor.selection, memo)
        expectEqual(try field(h).field.string, "tone")
        expectEqual(try field(h).field.accessibilityLabel(), "Memo name")
        try type(h, "vo")
        try type(h, "voice")
        expectEqual(h.editor.title(memo), "voice")
        try require(try field(h).finished)(.done)
        expect(h.editor.card == nil, "Return closes it")
        expectEqual(h.editor.undoHistory.undoName, "Rename Memo")
        h.editor.undo()
        expectEqual(h.editor.title(memo), "tone", "one step")
    },
    test("on the dim placeholder of one with no name, the same; a double-click on the shape still opens it") {
        let (h, memo) = try memos()
        try doubleClickPill(h, memo)
        try type(h, "voice")
        expectEqual(h.editor.title(memo), "voice")
        h.editor.closeCard()
        h.click(at: CGPoint(x: 200, y: 160))
        h.click(at: CGPoint(x: 200, y: 160), clickCount: 2)
        expectEqual(h.editor.editingShapeID, memo)
        expect(h.editor.card == nil)
    },
    test("where the kind's own editor reaches the pill, it's that editor's: a shape named as it's put down") {
        let (h, _) = try memos()
        var sign = ShapeRecord(Sign(CGRect(x: 400, y: 100, width: 200, height: 120)))
        sign[TitleProperty.self] = "Exit"
        h.editor.transact { $0.insert(sign) }
        try doubleClickPill(h, sign.id)
        expectEqual(h.editor.editingShapeID, sign.id)
        expect(h.editor.card == nil)
        expect(try require(h.editor.makeEditingView()).view is TitleField)
    },
    test("a shape that can't change takes no name: the double-click is the shape's, which refuses it") {
        let log = RefusalLog()
        let (h, memo) = try memos([FreezingPlugin(log: log)])
        h.editor.transact { $0.update(memo) { $0[TitleProperty.self] = "tone"; $0[Frozen.self] = true } }
        try doubleClickPill(h, memo)
        expect(h.editor.card == nil)
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(log.refusals, [[memo]])
    },
])
