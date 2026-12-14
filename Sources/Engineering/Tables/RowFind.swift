import Adornments
import AppKit
import Canvas
import Find
import LineRows
import Titles

// Find over rows: a table's columns and rules and an enum's values are found a text a row, in row order, each by its row's id (the
// field), so stepping goes top to bottom and a folded table shows the rows with hits while Find is open (LineRows' peeks,
// from `FindState.fieldsHit`). Two contributions, since a look is a contribution's: "rows", a highlighter over a column's
// `name type`, a rule and an enum's value where they're drawn on the paper; "row pills", a ring round an enum-typed column's
// pill, which says the enum's name now. Results stay one per shape: a shape's rows are its texts.

extension PluginID {
    public static let engineeringFind: PluginID = "engineering-find"
}

@MainActor
enum RowFind {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("rows", of: DatabaseTable.self, affected: { changes, context in
            context.service(RowTypeUsers.self)?.naming(changes, among: DatabaseTable.kind) { $0.kind == DatabaseEnum.kind } ?? []
        }, texts: { shape, context in
            shape.props.columns.map { column in
                let pill = TableDefinition.enumName(of: column, in: shape.id, registry: context.registry, inFile: context.editor.shape(inFile:), names: context.editor.service(KitNames.self)) != nil
                return FindableText(field: column.id.description, text: pill || column.type.words.isEmpty ? column.name : column.name + " " + column.type.words)
            } + shape.props.rules.map { FindableText(field: $0.id.description, text: $0.text) }
        }, rects: { shape, field, ranges, context in
            guard let (index, row, bounds) = tableRow(shape, field: field, context) else { return ranges.map { _ in [] } }
            guard shape.props.columns.indices.contains(index) else {
                let text = TableRows.text(of: shape.props.rules[index - shape.props.columns.count], in: row)
                return ranges.map { [RowText.hit($0, of: text.line, at: text.x, room: text.width, on: row).offsetBy(dx: -bounds.minX, dy: -bounds.minY)] }
            }
            let column = shape.props.columns[index]
            let laid = ColumnRow(column, in: row, pill: TableDefinition.enumPill(of: column, in: shape.id, registry: context.registry, inFile: context.editor.shape(inFile:), names: context.editor.service(KitNames.self)))
            let nameLength = (column.name as NSString).length
            return ranges.map { range in
                var rects: [CGRect] = []
                if range.lowerBound < nameLength {
                    rects.append(RowText.hit(range.clamped(to: 0..<nameLength), of: laid.name.line, at: laid.name.x, room: laid.name.width, on: row))
                }
                if let type = laid.type, range.upperBound > nameLength + 1 {
                    let start = max(range.lowerBound, nameLength + 1) - nameLength - 1, end = range.upperBound - nameLength - 1
                    rects.append(RowText.hit(start..<end, of: type.line, at: type.x, room: type.width, on: row))
                }
                return rects.map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) }
            }
        })
        // An enum's name in a column's pill, and whether a column's type is a pill at all: an enum renamed, deleted, brought
        // back (an undo) or made changes both with no commit to the table, so a commit that reaches an enum reads again the
        // tables of the file that name it.
        registrar.findableTexts("row pills", of: DatabaseTable.self, look: .ring, affected: { changes, context in
            context.service(RowTypeUsers.self)?.naming(changes, among: DatabaseTable.kind) { $0.kind == DatabaseEnum.kind } ?? []
        }, texts: { shape, context in
            shape.props.columns.compactMap { column in
                TableDefinition.enumName(of: column, in: shape.id, registry: context.registry, inFile: context.editor.shape(inFile:), names: context.editor.service(KitNames.self))
                    .map { FindableText(field: column.id.description, text: $0) }
            }
        }, rects: { shape, field, ranges, context in
            guard let (index, row, bounds) = tableRow(shape, field: field, context), shape.props.columns.indices.contains(index),
                  case let column = shape.props.columns[index],
                  let label = TableDefinition.enumPill(of: column, in: shape.id, registry: context.registry, inFile: context.editor.shape(inFile:), names: context.editor.service(KitNames.self)),
                  let pill = ColumnRow(column, in: row, pill: label).pill else { return ranges.map { _ in [] } }
            let ring = pill.rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            return ranges.map { _ in [ring] }
        })
        registrar.findableTexts("rows", of: DatabaseEnum.self, texts: { shape, _ in
            shape.props.values.map { FindableText(field: $0.id.description, text: $0.text) }
        }, rects: { shape, field, ranges, context in
            let editor = context.editor
            guard let index = shape.props.values.firstIndex(where: { $0.id.description == field }),
                  let bounds = editor.shapeContext.geometry(of: shape.id)?.bounds, !bounds.isNull else { return ranges.map { _ in [] } }
            let shapes = editor.shapeContext, frame = shapes.frame(of: shape)
            let row = KitStyle.rowRect(KitRows(shape, in: shapes).line(of: index), in: frame), start = row.minX + KitStyle.nameInset
            let text = ColumnRow.Text(line: RowText.line(shape.props.values[index].text, .value), x: start, width: row.maxX - KitStyle.trailingInset - start)
            let length = (shape.props.values[index].text as NSString).length
            return ranges.map { [RowText.hit($0.clamped(to: 0..<length), of: text.line, at: text.x, room: text.width, on: row).offsetBy(dx: -bounds.minX, dy: -bounds.minY)] }
        })
    }

    /// The row a field names, by its index among the table's columns and then its rules, the rect of the line it's drawn on (or
    /// stands at, folded), and the shape's bounds.
    private static func tableRow(_ shape: ShapeRecord<DatabaseTable>, field: String, _ context: FindContext) -> (Int, CGRect, CGRect)? {
        let editor = context.editor
        guard let index = (shape.props.columns.map(\.id) + shape.props.rules.map(\.id)).firstIndex(where: { $0.description == field }),
              let bounds = editor.shapeContext.geometry(of: shape.id)?.bounds, !bounds.isNull else { return nil }
        let shapes = editor.shapeContext
        return (index, TableRows(shape, in: shapes).rect(ofRow: index, in: shapes.frame(of: shape)), bounds)
    }
}
