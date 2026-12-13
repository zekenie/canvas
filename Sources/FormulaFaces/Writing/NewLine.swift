import AppKit
import Canvas
import Formulas
import Palette
import Selection
import Types
import Geometry

// The faint line that gives a shape its next value (`add value`, or `add field` on a type): where the next value would stand, drawn
// while the pointer is on the shape (a frame: on its tab) or it is the only one selected, never on a skeleton, a read-only shape or
// while something is dragged. It changes no layout: it is an overlay, and a press on it opens the field.

/// A press on a value or the line that adds one.
struct WritingFace: Hashable, Sendable {
    let cell: FormulaCell
}

/// The line that adds a value where it stands off its shape (a frame's, on its tab): a canvas button, since it is on nothing of the shape's.
struct NewLineButton: Hashable, Sendable {
    let shape: ShapeID
}

extension InPlaceWriting {
    /// The shapes the line may show on: the one the pointer is on, the one it was last on while it is on that one's line off it (a frame's,
    /// by its tab), and the one selected alone.
    func newLineCandidates() -> [ShapeID] {
        var shapes: [ShapeID] = []
        if let hovered = editor.hovered {
            shapes.append(hovered)
        } else if let last = lastHovered, isPointerOnLine(of: last) {
            shapes.append(last)
        }
        let selected = editor.selectedShapeIDs
        if selected.count == 1, !shapes.contains(selected[0]) { shapes.append(selected[0]) }
        return shapes
    }

    private func isPointerOnLine(of shape: ShapeID) -> Bool {
        guard let record = editor.shape(inFile: shape), let (place, _) = newLine(of: record), standsOff(place, of: record) else { return false }
        return place.rect.insetBy(dx: -2, dy: -2).contains(editor.pointerWorldLocation)
    }

    /// Whether the faint line shows on a shape now: it is one of those the line may show on, it can take another value (a shape of a type
    /// says what its type has), it is drawn in full and can change, and nothing is being dragged or written on it.
    func showsNewLine(on record: AnyShapeRecord) -> Bool {
        (editor.session == nil || editor.pressedButton != nil) && canShowNewLine(on: record) && newLineCandidates().contains(record.id)
    }

    /// Whether the shape may show it, wherever the pointer is.
    private func canShowNewLine(on record: AnyShapeRecord) -> Bool {
        guard session == nil || session?.shape != record.id, editor.editingShapeID != record.id,
              !editor.drawsSkeleton(of: record.id), !editor.isReadOnly(inFile: record.id), book?.offersNewValue(on: record) == true,
              record[RelationshipProperty.self] != true else { return false }
        return true
    }

    /// Whether the faint line that gives a shape its next value shows on it now.
    public func isOffering(_ shape: ShapeID) -> Bool {
        editor.shape(inFile: shape).map { showsNewLine(on: $0) } ?? false
    }

    /// Where the line stands, and what it says.
    func newLine(of record: AnyShapeRecord) -> (place: FormulaPlace, words: String)? {
        guard let place = editor.formulaPlaces(of: record).first(where: { $0.content == .new }) else { return nil }
        return (place, record[TypeSchemaProperty.self] != nil ? FieldWords.addField : FieldWords.addValue)
    }

    /// Whether the line stands off the shape it is for, so that nothing of the shape is under it.
    func standsOff(_ place: FormulaPlace, of record: AnyShapeRecord) -> Bool {
        guard let frame = editor.shapeContext.frame(of: record.id) else { return true }
        return !frame.contains(CGPoint(x: place.rect.midX, y: place.rect.midY))
    }

    // MARK: Pressing a value

    /// The cell a press on a shape lands on: a value its place covers, the line that adds one. A typed value in a note's row is the rows' own.
    func face(on record: AnyShapeRecord, at point: CGPoint) -> WritingFace? {
        guard editor.editingShapeID != record.id, !editor.isReadOnly(inFile: record.id) else { return nil }
        let isRows = editor.registry.typeRows(of: record.kind) != nil
        for place in editor.formulaPlaces(of: record) where place.rect.contains(point) {
            switch place.content {
            case .value:
                if isRows, record[FieldValuesProperty.self]?[place.slot] != nil { continue }
            case .new:
                guard showsNewLine(on: record) else { continue }
            case .name, .formula, .covered, .overs:
                break
            case .field:
                continue
            }
            return WritingFace(cell: FormulaCell(record.id, place.slot, place.content))
        }
        return nil
    }

    /// The line off its shape under a view point. Asked as the pointer moves, before the shape under it is another: the one it leaves is kept.
    func button(atViewPoint point: CGPoint) -> NewLineButton? {
        if let hovered = editor.hovered { lastHovered = hovered }
        let world = editor.camera.toWorld(point)
        // The pointer that has gone from a frame onto the line off it is the shape it was last on.
        var shapes = newLineCandidates()
        if let last = lastHovered, !shapes.contains(last) { shapes.append(last) }
        for id in shapes {
            guard let record = editor.shape(inFile: id), canShowNewLine(on: record), let (place, _) = newLine(of: record),
                  standsOff(place, of: record), place.rect.contains(world) else { continue }
            return NewLineButton(shape: id)
        }
        return nil
    }

    func click(_ face: WritingFace) { _ = open(FormulaOpening(face.cell)) }

    func click(_ button: NewLineButton) { _ = open(FormulaOpening(FormulaCell(button.shape, "", .new))) }

    // MARK: The keys

    /// The shape `=` and Add Value are for: one shape selected that holds values, and can have another.
    func valueTarget(of shapes: [ShapeID]) -> AnyShapeRecord? {
        guard shapes.count == 1, let record = editor.shape(inFile: shapes[0]), editor.isReadOnly(inFile: record.id) == false,
              record[RelationshipProperty.self] != true,
              editor.registry.properties(for: record.kind).contains(FieldValuesProperty.key) || record[TypeSchemaProperty.self] != nil,
              editor.formulaPlaces(of: record).contains(where: { $0.content == .new }) else { return nil }
        return record
    }

    /// Opens the line for the next value, with `=` typed on it as from the keyboard.
    func addValue(to shapes: [ShapeID], typing typed: String?) {
        guard let record = valueTarget(of: shapes) else { return }
        _ = open(FormulaOpening(FormulaCell(record.id, "", .new), typed: typed))
    }

    // MARK: Parts

    /// The line that adds a value as a part of its shape, which ⌥Tab reaches and Return opens.
    func parts(of record: AnyShapeRecord) -> [ShapePart] {
        guard !editor.isReadOnly(inFile: record.id), book?.offersNewValue(on: record) == true, record[RelationshipProperty.self] != true,
              let (place, words) = newLine(of: record) else { return [] }
        let cell = FormulaCell(record.id, "", .new)
        return [ShapePart(id: cell, title: words, role: .button, rect: place.rect, press: { $0.openPart(cell) })]
    }
}

/// The faint line, over the shape it is for.
struct NewLineOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }

    func draw(in context: OverlayContext) {
        guard let writing = context.editor.inPlaceWriting, !context.drawsSkeletons else { return }
        let editor = context.editor
        for id in writing.newLineCandidates() {
            guard let record = editor.shape(inFile: id), writing.showsNewLine(on: record), let (place, words) = writing.newLine(of: record) else { continue }
            let offset = context.worldDrawingOffset(of: id), rect = place.rect.offsetBy(dx: offset.x, dy: offset.y)
            // On the paper of a kind that draws rows it is a row as the paper says one; elsewhere, words on the canvas or on a card.
            let isOnPaper = editor.registry.typeRows(of: record.kind) != nil
            if writing.standsOff(place, of: record) {
                // On a ground of the canvas's own, so the shape's edge doesn't run through the words.
                context.cg.setFillColor(Swatch.canvas[dark: NSAppearance.currentDrawing().isDark].cgColor)
                context.cg.fill(rect)
            }
            if let rule = place.rule {
                context.cg.setFillColor(TypesStyle.rowsRule)
                context.cg.fill(rule.offsetBy(dx: offset.x, dy: offset.y))
            }
            let ink = (isOnPaper ? TypesStyle.rowInk : NSColor.labelColor).withAlphaComponent(WritingStyle.offered)
            let font = NSFontManager.shared.convert(NSFont.systemFont(ofSize: place.wordsSize), toHaveTrait: .italicFontMask)
            let text = NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: ink])
            text.draw(at: CGPoint(x: rect.minX + place.wordsInset, y: rect.midY - text.size().height / 2))
        }
    }
}
