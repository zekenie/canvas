import Canvas
import Formulas
import Geometry

// The formula a pull keeps: one of many on its page, `$pull:<id>`, answered as any formula of a shape's own is.

/// A kind whose text holds pulls: a page.
protocol HoldsPulls {}

extension SkillFileDefinition: HoldsPulls {}

/// A page's pulls as formulas fill them: a slot each, which may hold several.
struct PullFormulas: FormulaTarget {
    static let name = "pull"
    static let hasManySlots = true
    static let holdsSeveral = true

    func caption(of _: String) -> String { PullStyle.caption }
    func typed(on _: AnyShapeRecord) -> FormulaValue? { nil }
    func problem(with _: FormulaValue) -> FormulaProblem? { nil }
    /// Under its lines, where the page shows them and they can be read.
    func isTroubleSaid(of slot: String, on page: AnyShapeRecord, in editor: CanvasEditor) -> Bool {
        editor.camera.zoom >= PullStyle.readZoom && editor.pullRects(of: page.id).keys.contains { PullMarker.slot($0) == slot }
    }
}

extension ShapeRecord where Props == SkillFile {
    /// The pulls its text has a marker of; none for a file that isn't a page.
    var pullMarkers: [PullMarker] { props.isPage ? PullMarker.all(in: props.text) : [] }
    /// A pull's formula as it's kept.
    func pullFormula(_ pull: String) -> FormulaText? { self[FormulasProperty.self]?[PullMarker.slot(pull)]?.formula }
}

extension AnyShapeRecord {
    /// The slots of a page's pulls it keeps a formula in.
    var pullSlots: [String] { self[FormulasProperty.self]?.bySlot.keys.filter(PullFormulas.takes) ?? [] }
}

extension Transaction {
    /// Keeps a formula for a pull, and takes one away for nil.
    mutating func setPullFormula(_ formula: KeptFormula?, _ pull: String, of page: ShapeID) { setPullFormula(formula, in: PullMarker.slot(pull), of: page) }

    mutating func setPullFormula(_ formula: KeptFormula?, in slot: String, of page: ShapeID) {
        update(page) { record in
            var formulas = record[FormulasProperty.self] ?? ShapeFormulas()
            formulas[slot] = formula
            record[FormulasProperty.self] = formulas.isEmpty ? nil : formulas
        }
    }
}
