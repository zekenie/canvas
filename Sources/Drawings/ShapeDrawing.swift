import Canvas
import Draw

// Whether one shape is still as a program drew it, for a module that must know before it takes a shape away: the question
// `:changed("NAME")` asks of a whole drawing, asked of one shape without knowing the drawing's name.

/// A shape a drawing made: the drawing, and how the shape differs from what it last wrote there.
public struct ShapeDrawing: Sendable, Equatable {
    /// The drawing's name.
    public let name: String
    /// Its record, as the file keeps it: every shape it made, this one among them, with what it last wrote.
    public let record: DrawingRecord
    /// How the shape differs from what was written, as `DrawnState.changes(from:)` names it (`moved`, `resized`, `frame`,
    /// `board`, `kind`, each property); empty while it is as the drawing left it.
    public let changes: [String]

    public var isAsDrawn: Bool { changes.isEmpty }
}

extension CanvasEditor {
    /// The drawing that made the shape, and how it has changed since; nil for one no drawing made (a person's, a copy of a
    /// drawn shape), one the file doesn't hold, one this build can't read, and every shape while the file's drawings are kept
    /// aside. Where more than one drawing wrote it, the one it differs from least, the first by name of equals: a shape as any
    /// of them left it is as drawn. Reads the file alone, and only this shape.
    public func drawing(of id: ShapeID) -> ShapeDrawing? {
        guard let board = file.board(containing: id), let record = file.record(id), !record.isOpaque else { return nil }
        let facts = DrawingFacts(editor: self)
        let made = facts.file[DrawingsProperty.self].drawings.sorted { $0.key < $1.key }.compactMap { name, drawing in
            drawing.shapes[id.description].map { _ in ShapeDrawing(name: name, record: drawing, changes: facts.changes(of: record, on: board, in: drawing)) }
        }
        return made.min { $0.changes.count < $1.changes.count }
    }
}
