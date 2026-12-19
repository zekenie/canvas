import AppKit
import Canvas
import Find
import LineRows
import Titles

// Find over rows: a table's columns and rules are found a text a row, in row order, each by its row's id (the field), so stepping
// goes top to bottom and a folded table shows the rows with hits while Find is open (LineRows' peeks, from
// `FindState.fieldsHit`): a highlighter over a column's `name type` and a rule where they're drawn on the paper. Results stay one
// per shape: a shape's rows are its texts.

extension PluginID {
    public static let engineeringFind: PluginID = "engineering-find"
}

@MainActor
enum RowFind {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("rows", of: DatabaseTable.self, texts: { shape, _ in
            shape.props.columns.map { column in
                FindableText(field: column.id.description, text: column.type.isEmpty ? column.name : column.name + " " + column.type)
            } + shape.props.rules.map { FindableText(field: $0.id.description, text: $0.text) }
        }, rects: { shape, field, ranges, context in
            guard let (index, row, bounds) = tableRow(shape, field: field, context) else { return ranges.map { _ in [] } }
            guard shape.props.columns.indices.contains(index) else {
                // A hit in words gone over onto more lines is marked on each line it's on.
                let lines = TableRows.lines(of: shape.props.rules[index - shape.props.columns.count], in: row)
                return ranges.map { range in
                    lines.filter { $0.range.overlaps(range) }.map { line in
                        let held = range.clamped(to: line.range), start = line.range.lowerBound
                        return RowText.hit(held.lowerBound - start..<held.upperBound - start, of: line.line, at: line.x, on: line.row)
                            .offsetBy(dx: -bounds.minX, dy: -bounds.minY)
                    }
                }
            }
            let column = shape.props.columns[index]
            let laid = ColumnRow(column, in: row)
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
