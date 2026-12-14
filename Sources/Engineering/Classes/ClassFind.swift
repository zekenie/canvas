import AppKit
import Canvas
import Find
import LineRows
import Types

// Find over a class: a text a method, as its row reads (`create(order, amount: Int) → Refund`), each by its row's id (the field), so
// stepping goes top to bottom and a folded class shows the methods with hits while Find is open (LineRows' peeks). A type is said by
// its name now, so a rename is found with nothing written to the class.

@MainActor
enum ClassFind {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("rows", of: CodeClass.self, affected: { changes, context in
            context.service(RowTypeUsers.self)?.naming(changes, among: CodeClass.kind) ?? []
        }, texts: { shape, context in
            let types = context.editor.types
            return shape.props.methods.map { FindableText(field: $0.id.description, text: pieces(of: $0, types: types).joined()) }
        }, rects: { shape, field, ranges, context in
            let shapes = context.editor.shapeContext, types = context.editor.types
            guard let index = shape.props.methods.firstIndex(where: { $0.id.description == field }),
                  let bounds = shapes.geometry(of: shape.id)?.bounds, !bounds.isNull else { return ranges.map { _ in [] } }
            let method = shape.props.methods[index], row = ClassRows.rowRect(KitRows(shape, in: shapes).line(of: index), in: shapes.frame(of: shape))
            return ranges.map { rects(of: $0, in: method, on: row, types: types).map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) } }
        })
    }

    /// What a method's row says, in the pieces it's drawn in: its name, what it takes, and, where it gives something back, the arrow
    /// and that.
    static func pieces(of method: ClassMethod, types: TypeIndex?) -> [String] {
        let given = method.returns.map { RowTypes.printed($0, types: types) } ?? ""
        return [method.name] + MethodRow.words(of: method, types: types).map(\.text) + (given.isEmpty ? [] : [" \(MethodGrammar.arrow) ", given])
    }

    /// Where UTF-16 `range` of what a method's row says is drawn on `row`: each run it touches, what it gives back in its pill as the
    /// whole pill. Nothing for what the row has no room to draw.
    static func rects(of range: Range<Int>, in method: ClassMethod, on row: CGRect, types: TypeIndex?) -> [CGRect] {
        let laid = MethodRow(method, types: types, in: row), pieces = pieces(of: method, types: types)
        let given = method.returns?.words.isEmpty == false ? pieces.count - 1 : nil
        var found: [CGRect] = [], at = 0
        for (index, piece) in pieces.enumerated() {
            let part = at..<(at + (piece as NSString).length)
            at = part.upperBound
            guard range.overlaps(part) else { continue }
            let hit = (range.clamped(to: part).lowerBound - part.lowerBound)..<(range.clamped(to: part).upperBound - part.lowerBound)
            if index == given, let pill = laid.pill {
                found.append(pill.rect)
            } else if let run = index == 0 ? laid.name : index == given ? laid.returns : given.map({ index == $0 - 1 }) == true ? laid.arrow
                : laid.after.indices.contains(index - 1) ? laid.after[index - 1] : nil {
                // The arrow's piece has a space either side of it.
                let of = index == given.map({ $0 - 1 }) ? 0..<min(1, hit.count) : hit
                found.append(RowText.hit(of, of: run.line, at: run.x, room: run.room, on: row))
            }
        }
        return found
    }
}
