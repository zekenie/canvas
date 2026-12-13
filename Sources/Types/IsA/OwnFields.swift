import Canvas
import CanvasRPC
import Formulas
import Foundation

// A shape's own values become the fields of the type it is made, and the fields of a type become values again when it is not one.
// What the shape held stays on its record as it was, hidden while it is a type: `OwnFields.schema` and `OwnFields.turnBack` write
// what the other side shows.

@MainActor
enum OwnFields {
    /// The schema `text` with a field for each value `record` has of its own, in their order, of the kind each is, and its own formula or
    /// one left half written in the field, and the formula of each property in `properties` (`$color`) it has of its own in the
    /// directive a type says it in. A name `text` already has a field for keeps it, as a property it says a formula of does: what is held
    /// under it shows there. The text as it is where nothing is added.
    static func schema(adding record: AnyShapeRecord, to text: String, book: FieldBook, properties: Set<String>) -> String {
        var text = fields(adding: record, to: text, book: book)
        let said = TypeFormulaBook.directiveFormulas(inSchema: text)
        for slot in properties.sorted() where said[slot] == nil {
            guard let kept = record[FormulasProperty.self]?[slot], let next = TypeFormulaBook.text(text, setting: kept, ofDirective: slot) else { continue }
            text = next
        }
        return text
    }

    private static func fields(adding record: AnyShapeRecord, to text: String, book: FieldBook) -> String {
        let rows = book.ownRows(of: record).filter { !$0.key.isEmpty }
        guard !rows.isEmpty, let node = try? JSONReader.read(text), node.isObject else { return text }
        var root = SchemaValue(node)
        let held = Set(SchemaFields.fields(of: root).map(\.key))
        var added: [OwnRow] = []
        for row in rows where !held.contains(row.key) {
            guard let next = adding(row, to: root) else { continue }
            root = next
            added.append(row)
        }
        guard !added.isEmpty else { return text }
        var written = root.pretty
        let formulas = record[FormulasProperty.self]
        for row in added {
            guard let kept = formulas?[row.key], let next = TypeFormulaBook.text(written, setting: kept, ofField: row.key) else { continue }
            written = next
        }
        return written
    }

    /// The schema with a field for the value, after the others: of the kind the value is, as a person would define it where it is one
    /// of the five, else as the value reads.
    private static func adding(_ row: OwnRow, to root: SchemaValue) -> SchemaValue? {
        switch row.shape {
        case .plain(let plain):
            let kind: DefinedKind = switch plain {
            case .text: .text
            case .number: .number
            case .yesNo: .yesNo
            case .day: .date
            }
            return SchemaFields.adding(row.key, kind: kind, to: root, isKey: true)?.schema
        case .list, .other:
            guard var members = root.members else { return nil }
            let field = SchemaMember(key: row.key, value: row.shape.schema)
            if let place = members.firstIndex(where: { $0.key == "properties" }) {
                guard var properties = members[place].value.members else { return nil }
                properties.append(field)
                members[place].value = .object(properties)
            } else {
                members.append(SchemaMember(key: "properties", value: .object([field])))
            }
            return .object(members)
        }
    }

    /// The record of a shape that was a type, as it is once it is none: each field the type defined that has a formula or one left
    /// half written has it as the shape's own, one that has none has none, and the values stand in the order the fields did. What is
    /// typed under a field was kept on the record all along. A field with neither a value nor a formula is nothing the shape holds. What
    /// the type said of a property in `properties` (`$color`) by a formula is the shape's own formula of it, in the same way.
    static func turnBack(_ record: inout AnyShapeRecord, book: FieldBook, properties: Set<String>) {
        guard let schema = record[TypeSchemaProperty.self] else { return }
        let id = record.id
        let fields = book.fields(types: [id]).fields.filter { $0.source == id }
        var formulas = record[FormulasProperty.self] ?? ShapeFormulas()
        for field in fields {
            let kept = KeptFormula(field.field.formula, draft: field.field.draft)
            formulas[field.field.name] = kept.formula == nil && kept.draft == nil ? nil : kept
        }
        // A text that is no JSON object says nothing of them, and takes nothing away.
        if (try? JSONReader.read(schema.text))?.isObject == true {
            let said = TypeFormulaBook.directiveFormulas(inSchema: schema.text)
            for slot in properties { formulas[slot] = said[slot] }
        }
        record[FormulasProperty.self] = formulas.isEmpty ? nil : formulas
        guard !fields.isEmpty else { return }
        record[TypeSchemaProperty.self] = nil
        let names = fields.map(\.field.name)
        let own = OwnValues.keys(of: record, given: book.fields(of: record))
        let order = names.filter(own.contains) + own.filter { !names.contains($0) }
        record[FieldOrderProperty.self] = order.count > 1 ? order : nil
    }
}
