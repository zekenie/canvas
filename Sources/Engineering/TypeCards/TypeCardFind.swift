import AppKit
import Canvas
import Find
import LineRows
import Types

// Find over a type: a text a field, as its row reads (`copies? number ≤ 5 = 3`), each by its row's id (the field), as a class's methods
// are (`ClassFind`): stepping goes top to bottom, a folded type shows the fields with hits while Find is open, and a type is said by its
// name now.

@MainActor
enum TypeCardFind {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("rows", of: TypeCard.self, affected: { changes, context in
            context.service(RowTypeUsers.self)?.naming(changes) ?? []
        }, texts: { shape, context in
            let fields = shape.props.fields, places = FieldGrammar.places(of: fields), types = context.editor.types
            return zip(fields, places).map { FindableText(field: $0.id.description, text: text(of: $0, $1, types: types)) }
        }, rects: { shape, field, ranges, context in
            let shapes = context.editor.shapeContext, types = context.editor.types, fields = shape.props.fields
            guard let index = fields.firstIndex(where: { $0.id.description == field }),
                  let geometry = shapes.geometry(of: shape.id), case let bounds = geometry.bounds, !bounds.isNull,
                  let row = geometry.parts.frame(fields[index].id)?.rect else { return ranges.map { _ in [] } }
            let place = FieldGrammar.places(of: fields)[index]
            return ranges.map { rects(of: $0, in: fields[index], place, on: row, types: types).map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) } }
        })
    }

    /// What a field's row says: its name, then, a space after it, its type.
    static func text(of field: TypeField, _ place: FieldGrammar.Place, types: TypeIndex?) -> String {
        let lead = FieldRow.lead(of: field, place, types: types).map(\.text).joined(), trail = FieldRow.trail(of: field, types: types).map(\.text).joined()
        return trail.isEmpty ? lead : "\(lead) \(trail)"
    }

    /// Where UTF-16 `range` of what a field's row says is drawn on `row`. Nothing for what the row has no room to draw.
    static func rects(of range: Range<Int>, in field: TypeField, _ place: FieldGrammar.Place, on row: CGRect, types: TypeIndex?) -> [CGRect] {
        let laid = FieldRow(field, place, types: types, in: row)
        let lead = FieldRow.lead(of: field, place, types: types).map(\.text), trail = FieldRow.trail(of: field, types: types).map(\.text)
        var found: [CGRect] = [], at = 0
        func take(_ pieces: [String], _ runs: [FieldRow.Run]) {
            for (index, piece) in pieces.enumerated() {
                let part = at..<(at + (piece as NSString).length)
                at = part.upperBound
                guard range.overlaps(part), runs.indices.contains(index) else { continue }
                let hit = range.clamped(to: part)
                found.append(RowText.hit((hit.lowerBound - part.lowerBound)..<(hit.upperBound - part.lowerBound), of: runs[index].line, at: runs[index].x, room: runs[index].room, on: row))
            }
        }
        take(lead, laid.lead)
        at += 1
        take(trail, laid.trail)
        return found
    }
}
