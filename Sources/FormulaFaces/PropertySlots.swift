import Canvas
import Formulas
import Types

// A slot that is a property's, not a value's (`$color`, or one of many a property takes): what it is called, and where one is written
// from nothing.

extension FormulaIndex {
    /// What a property's slot on a shape is called: its target's words for it, or the property's name where its kind takes none
    /// (a type's note); nil for a value's slot, which is called as its row says it.
    func caption(of slot: String, on record: AnyShapeRecord?) -> String? {
        SchemaDirectives.name(slot).map { name in record.flatMap { target(slot, of: $0.kind) }?.caption(of: slot) ?? name }
    }
}

extension CanvasEditor {
    /// Whether a property's slot is written on a shape that holds no values, formula or none yet: its kind takes one there.
    func writesSlot(_ slot: String, of record: AnyShapeRecord) -> Bool {
        !SchemaDirectives.isField(slot) && !registry.properties(for: record.kind).contains(FieldValuesProperty.key)
            && keepsFormula(in: slot, of: record.kind)
    }
}

extension InPlaceWriting {
    /// Whether several things may be what the formula written comes to: the property it fills on this shape holds them.
    func takesSeveral(_ session: WritingSession) -> Bool {
        guard session.role == .cell, session.giver == nil, let record = editor.shape(inFile: session.shape),
              let target = index?.target(session.slot, of: record.kind) else { return false }
        return type(of: target).holdsSeveral
    }
}
