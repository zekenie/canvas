import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import ContextMenus
import DetailPanel
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Keyboard
import LanguageModels
import Mentions
import ProseMaps
import Queries
import Selection
import SlashCommands
import TableOfContents
import TestKit
import TextEditing
import Titles
import Topology
import Types
import Validation

// A canvas in an unshown window over every plugin writing a value needs, the kinds of the tests' own, and keys and presses as a person's
// hands send them. What a field shows and changes is read off the card the host shows and off the file.

@MainActor
final class WritingRig {
    let h: EditorHarness
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: true)
    let canvas: CanvasView
    /// How each field that was opened closed, in order.
    var closings: [FormulaOpeningClose] = []
    let today = FormulaDay(year: 2026, month: 12, day: 12)

    var editor: CanvasEditor { h.editor }

    init(more: [any CanvasPlugin] = [], model: ScriptedLanguageModel = ScriptedLanguageModel()) throws {
        let day = FormulaDay(year: 2026, month: 12, day: 12)
        let plugins: [any CanvasPlugin] = [
            KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), ValidationPlugin(), AdornmentsPlugin(), DetailPanelPlugin(), ContextMenusPlugin(),
            SlashCommandsPlugin(), TableOfContentsPlugin(), TitlesPlugin(), MentionsPlugin(), TypesPlugin(), TypeValidationPlugin(), TypeDetailsPlugin(),
            ValidationDetailsPlugin(), LanguageModelsPlugin(model: model), ProseMapsPlugin(), QueriesPlugin(), TitleQueriesPlugin(),
            TypeQueriesPlugin(), FormulasPlugin(today: { day }), TypeFormulasPlugin(), FormulaFacesPlugin(reducesMotion: { true }), FormulaWritingPlugin(),
            writingKinds(),
        ]
        h = try EditorHarness(plugins: plugins + more)
        canvas = CanvasView(editor: h.editor)
        canvas.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        window.makeFirstResponder(canvas)
    }

    static let number = "{\"type\": \"number\"}"
    static let text = "{\"type\": \"string\"}"
    static let yesNo = "{\"type\": \"boolean\"}"

    // MARK: Shapes

    @discardableResult
    func slab(_ title: String, at origin: CGPoint = CGPoint(x: 60, y: 80), size: CGSize = CGSize(width: 240, height: 140), of types: [ShapeID] = [],
              values: [String: JSONValue] = [:], formulas: [String: String] = [:], order: [String] = [], in container: ShapeID? = nil) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Slab(frame: CGRect(origin: origin, size: size))))
        record[TitleProperty.self] = title
        if !types.isEmpty { record[IsAProperty.self] = types.map(TypeLink.init) }
        if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
        if !formulas.isEmpty { record[FormulasProperty.self] = ShapeFormulas(formulas.mapValues { KeptFormula(FormulaText($0, order: .labelsFirst)) }) }
        if order.count > 1 { record[FieldOrderProperty.self] = order }
        editor.transact { $0.insert(record) }
        if let container { editor.transact("Put In") { $0.setContainer(record.id, to: container) } }
        return record.id
    }

    @discardableResult
    func pen(_ title: String, frame: CGRect, of types: [ShapeID] = [], values: [String: JSONValue] = [:]) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pen(frame: frame)))
        record[TitleProperty.self] = title
        if !types.isEmpty { record[IsAProperty.self] = types.map(TypeLink.init) }
        if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
        editor.transact { $0.insert(record) }
        return record.id
    }

    @discardableResult
    func wire(_ from: ShapeID, _ to: ShapeID) -> ShapeID {
        let record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Wire(from: from, to: to)))
        editor.transact { $0.insert(record) }
        return record.id
    }

    /// A type of fields in order: `(name, schema, formula)`, each schema as JSON (`WritingRig.number`) and each formula or none.
    @discardableResult
    func type(_ title: String, at origin: CGPoint = CGPoint(x: 700, y: 80), _ fields: [(String, String, String?)]) -> ShapeID {
        let properties = fields.map { "\"\($0.0)\": \($0.1)" }.joined(separator: ", ")
        var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Slab(frame: CGRect(origin: origin, size: CGSize(width: 240, height: 60 + CGFloat(fields.count) * 44)))))
        record[TitleProperty.self] = title
        record[TypeSchemaProperty.self] = SchemaText("{\"title\": \"\(title)\", \"type\": \"object\", \"properties\": {\(properties)}}")
        editor.transact { $0.insert(record) }
        for (name, _, formula) in fields {
            guard let formula else { continue }
            let text = FormulaText(formula, order: .labelsFirst), key = FormulaNamesKey([record.id])
            editor.fieldDefiner?.setFormula(KeptFormula(editor.formulas?.bound(text, for: key) ?? text), ofField: name, in: record.id)
        }
        settle()
        return record.id
    }

    func settle() {
        h.scheduler.advance(by: .zero)
        guard editor.formulas?.isBusy == true else { return }
        _ = spinRunLoop(until: {
            self.h.scheduler.advance(by: .milliseconds(200))
            return self.editor.formulas?.isBusy != true
        }, timeout: 60)
    }

    // MARK: What the file says

    func record(_ id: ShapeID) throws -> AnyShapeRecord { try require(editor.shape(inFile: id)) }

    /// What a shape's values say, one each: `cost 1480`, `cost = 420`, `cost 50 | 2500` for one typed over a formula.
    func line(_ id: ShapeID) throws -> [String] {
        try require(editor.fieldBook).said(of: record(id)).map { said in
            (said.name.isEmpty ? "" : said.name + " ") + SlabLayout.words(said) + (said.covered.map { " | " + $0 } ?? "")
        }
    }

    func typed(_ id: ShapeID) throws -> [String: JSONValue] { try record(id)[FieldValuesProperty.self]?.values ?? [:] }
    func formula(_ id: ShapeID, _ key: String) throws -> String? { try record(id)[FormulasProperty.self]?[key]?.formula?.text }
    func draft(_ id: ShapeID, _ key: String) throws -> String? { try record(id)[FormulasProperty.self]?[key]?.draft }

    /// A type's formula for a field, as it is worded.
    func giverFormula(_ type: ShapeID, _ key: String) -> String? {
        editor.fieldDefiner?.formula(ofField: key, in: type).formula.flatMap { editor.formulas?.worded($0, for: FormulaNamesKey([type])).text }
    }

    // MARK: Opening and writing

    @discardableResult
    func open(_ cell: FormulaCell, part: FormulaOpening.Part = .value, typed: String? = nil) -> Bool {
        let opened = editor.formulaLight?.open(FormulaOpening(cell, part: part, typed: typed, closed: { [unowned self] in closings.append($0) })) ?? false
        window.settle()
        return opened
    }

    func place(_ cell: FormulaCell) throws -> FormulaPlace { try require(editor.formulaPlace(for: cell)) }

    /// The text view that has the keyboard in the card.
    var field: EditingTextView? { window.firstResponder as? EditingTextView }
    var card: CanvasCard? { editor.card }
    var isOpen: Bool { editor.card != nil }
    /// What VoiceOver calls the card.
    var label: String? { (card?.view as? any CardAccessibilityLabeling)?.cardAccessibilityLabel }

    /// The text of the field with the keyboard.
    var text: String { field?.string ?? "" }

    /// Every text view of the card: the name, then the value.
    var texts: [String] { (card?.view.descendants(EditingTextView.self) ?? []).map(\.string) }

    /// The rows of the list under the field or in the card, as `words` or `words | about`.
    var rows: [String] { editor.inPlaceWriting?.listed ?? [] }
    var lit: Int? { editor.inPlaceWriting?.litRow }

    func type(_ words: String) {
        window.type(words)
        window.settle()
    }

    func press(_ chord: Chord) {
        window.press(chord)
        window.settle()
        settle()
    }

    /// A click on a cell's place, as the pointer clicks.
    func click(_ cell: FormulaCell) throws {
        let rect = try place(cell).rect, point = editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY))
        h.click(at: point)
        window.settle()
    }

    /// The pointer on a cell's place, resting.
    func point(at cell: FormulaCell) throws {
        let rect = try place(cell).rect
        h.move(to: editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY)))
    }

    /// The pointer on a point of a shape, resting.
    func hover(_ id: ShapeID) {
        guard let frame = editor.shapeContext.frame(of: id) else { return }
        // A region that holds shapes is on its edge, and a card anywhere in it.
        let isRegion = editor.shape(inFile: id)?.kind == Pen.kind
        h.move(to: editor.camera.toView(CGPoint(x: isRegion ? frame.minX + 100 : frame.midX, y: isRegion ? frame.minY : frame.minY + 20)))
    }

    func close() {
        editor.closeCard()
        window.close()
    }
}
