import Canvas
import CanvasRPC
import Colors
import Draw
import Formulas
import Queries

/// Types' values in draw, in Types: `fieldValues: {…}` joins what a shape holds, member by member
/// at every depth (a list replaced whole, `null` clearing the member it is written at), so a statement
/// names only what it changes and a script run again says `unchanged`. The merged value goes through
/// the property's own rule (`FieldValues.pruned`: empties are not kept), so what is compared and what
/// is stored are the same. The text in it is mention text, which Draw has written before it joins (`@[Title]`
/// a mention of that shape), as it writes a note's words.
/// And it reports on each shape a run draws, changes or restates (and on each arrow it deletes, for what
/// the row says of it): its row's `problems` (what its values still need and what is wrong, as the check
/// of the run says it, against types the script draws too), and, for a shape the run wrote values on, each
/// member no field of its types names (kept, and warned about), each a formula gives, its types' or its
/// own (kept, and it stands in the answer's place), and each that reads the same as another the shape has.
/// The values that are the shape's own stand in the order the script names them. And it tells `canvas
/// measure` of a document which edges are one line through a relationship type (`RelationshipLines`).
public struct FieldValuesPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { "draw-field-values" }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.drawValueWriter(for: FieldValuesProperty.key, merge: { written, held in
            FieldValues.pruned(FieldValuesMerge.merged(written, into: held)) ?? .null
        })
        // The values of a shape's own that a statement brings stand in the order it names them, whichever attribute says each.
        registrar.drawOrder(of: FieldValuesProperty.key.rawValue, FormulasProperty.key.rawValue) { record, texts, before, editor in
            guard let book = editor.fieldBook else { return }
            OwnValues.keepOrder(in: &record, was: before.map { OwnValues.keys(of: $0, given: book.fields(of: $0)) } ?? [], given: book.fields(of: record),
                                coming: texts.flatMap { text in (try? JSONReader.read(text))?.members?.map(\.key) ?? [] })
        }
        // An arrow's `endRule: {needed: true}` sets the members it names and keeps the rest, so a script
        // run again says `unchanged` and one that sets Only one does not undo Needed.
        registrar.drawValueWriter(for: RelationshipEndProperty.key, merge: { written, held in
            EndRuleMerge.merged(written, into: held)
        })
        registrar.drawLines { connections, shapes, registry in RelationshipLines.lines(connections, shapes, registry) }
        registrar.drawReports(members: RelationshipDrawReport.members) { record, written, shapes, bothHeads in
            guard let reading = shapes.reading, let checks = reading.service(FieldChecks.self) else { return DrawShapeReport() }
            // A connection the run deleted is not on the board: its members, and nothing of its values.
            guard reading.shape(inFile: record.id) != nil else {
                var gone = DrawShapeReport()
                RelationshipDrawReport.add(to: &gone, record: record, written: written, shapes: shapes, bothHeads: bothHeads)
                return gone
            }
            let values = written?[FieldValuesProperty.key.rawValue]?.objectValue
            let drawn = checks.drawn(record, written: values, reading: reading)
            var report = DrawShapeReport(problems: drawn.check.problems.map { problem in
                ShapeProblem(field: problem.placeName, path: problem.pointer, class: problem.kind.word, message: problem.message)
            })
            let key = FieldValuesProperty.key.rawValue
            func issue(_ message: String) -> DrawIssue { DrawIssue(message, field: key) }
            let own = record[FormulasProperty.self], types = drawn.typeNames.joined(separator: " or ")
            for member in drawn.unnamed {
                guard let name = member.path.steps.last, case .key(let word) = name else { continue }
                report.warnings.append(issue("\"\(word)\" isn't a field of \(member.within ?? types)"))
            }
            for (name, value) in (values ?? [:]).sorted(by: { $0.key < $1.key }) where value != .null && own?[name]?.formula != nil {
                report.warnings.append(DrawIssue("it has a formula of its own for \"\(name)\", and this value stands in the answer's place",
                                                 field: key, hint: "leave \(name) out; null puts the answer back"))
            }
            for name in drawn.workedOut where own?[name]?.formula == nil {
                report.warnings.append(DrawIssue("a formula of \(types) gives \"\(name)\", and this value stands in the answer's place",
                                                 field: key, hint: "leave \(name) out; null puts the answer back"))
            }
            let names = Set(record[FieldValuesProperty.self]?.values.keys.map { $0 } ?? []).union(own?.bySlot.keys.map { $0 } ?? []).sorted()
            for (name, value) in (values ?? [:]).sorted(by: { $0.key < $1.key }) where value != .null {
                let plain = OwnValues.plain(name)
                // Of two the statement brings, the later is the one to say it of.
                guard !plain.isEmpty, let other = names.first(where: { $0 != name && OwnValues.plain($0) == plain && (values?[$0] ?? .null == .null || $0 < name) }) else { continue }
                report.warnings.append(DrawIssue("\"\(name)\" stands beside its \"\(other)\", which reads the same", field: key,
                                                 hint: "write \(other), and \(name) as null"))
            }
            // A color the statement gives the shape stands over the formula that would give it.
            if written?[ColorProperty.key.rawValue] ?? .null != .null, record[TypeSchemaProperty.self] == nil,
               drawn.propertiesGiven.contains(TypeColorDirective.key)
                || (own?[TypeColorDirective.key]?.formula != nil && reading.registry.formulaTargetSlots.contains(TypeColorDirective.key)) {
                report.warnings.append(DrawIssue("a formula gives its color, and this color stands in the answer's place", field: ColorProperty.key.rawValue,
                                                 hint: "leave color out; null puts the answer back"))
            }
            RelationshipDrawReport.add(to: &report, record: record, written: written, shapes: shapes, bothHeads: bothHeads)
            return report
        }
    }
}

/// The merge of an arrow's `endRule`, pure: `written` over `held` member by member (`null` takes a member
/// away), the whole `null` when nothing is left that is true, as the property's own rule has it.
public enum EndRuleMerge {
    public static func merged(_ written: JSONValue, into held: JSONValue?) -> JSONValue {
        guard case .object(let members) = written else { return written }
        var result: JSONObject = held?.objectValue ?? [:]
        for (key, member) in members {
            if member == .null { result.removeValue(forKey: key) } else { result[key] = member }
        }
        return result.values.contains(.bool(true)) ? .object(result) : .null
    }
}
