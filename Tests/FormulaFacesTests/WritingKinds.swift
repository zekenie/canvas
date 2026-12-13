import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Mentions
import Palette
import Titles
import Topology
import Types

// Kinds of the tests' own that draw values the way the app's surfaces do and say where each stands (`formulaPlaces`), so that writing
// them is tried over a plain surface: a slab (a card with rows under its words: values, or on a type its fields), a pen (a region
// whose tab says its values in a line) and wires (arrows, which formulas follow).

struct Slab: BoxShapeProps {
    static let kind: ShapeKind = "slab"
    static let properties = Properties<Slab>(title: "Slab") {
        Property("frame", \.frame).required()
        Property("text", \.text)
    }
    var frame: CGRect
    var text: MentionText
    init(frame: CGRect = CGRect(x: 0, y: 0, width: 240, height: 120), text: MentionText = "") {
        self.frame = frame
        self.text = text
    }
    init() { self.init(text: "") }
}

struct Pen: BoxShapeProps {
    static let kind: ShapeKind = "pen"
    static let properties = Properties<Pen>(title: "Pen") {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(frame: CGRect = CGRect(x: 0, y: 0, width: 400, height: 300)) { self.frame = frame }
    init() { self.init(frame: CGRect(x: 0, y: 0, width: 400, height: 300)) }
}

/// Where everything stands, in world units, at 14 points in a slab and 11 in a pen's tab.
@MainActor
enum SlabLayout {
    static let top: CGFloat = 46
    static let pitch: CGFloat = 22
    static let nameX: CGFloat = 16
    static let valueX: CGFloat = 120
    static let font = NSFont.systemFont(ofSize: 14)
    static let tabFont = NSFont.systemFont(ofSize: 11)

    static func width(_ text: String, _ font: NSFont = SlabLayout.font) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// What a value says: an answer after a quiet `=`, what is typed, a draft after `=`.
    static func words(_ said: SaidValue) -> String {
        switch said.words {
        case .typed(let text): text
        case .box(let on): on ? "yes" : "no"
        case .worked(let worked): "= " + (worked.spoken ?? "")
        case .draft(let text): text.hasPrefix("=") ? text : "= " + text
        case .nothing: ""
        }
    }

    /// The row of a shape's values, as a slab shows them.
    struct Row {
        let slot: String
        let name: String
        let said: SaidValue?
        let isOwn: Bool
        let formula: String?
        let kind: String
    }

    static func rows(of record: AnyShapeRecord, book: FieldBook?, index: FormulaIndex?) -> [Row] {
        guard let book else { return [] }
        if record[TypeSchemaProperty.self] != nil {
            let key = FormulaNamesKey([record.id])
            return book.fields(types: [record.id]).fields.map { field in
                Row(slot: field.field.name, name: FieldName.words(of: field.field), said: nil, isOwn: false,
                    formula: field.field.formula.map { index?.worded($0, for: key).text ?? $0.text }, kind: book.kind(of: field).typeLabel())
            }
        }
        let own = Set(book.own(of: record).map(\.field.name))
        return book.said(of: record).map { said in
            Row(slot: said.key, name: said.key.isEmpty ? "name" : said.name, said: said, isOwn: own.contains(said.key), formula: nil, kind: "")
        }
    }

    static func places(_ editor: CanvasEditor, _ record: AnyShapeRecord) -> [FormulaPlace] {
        guard let box = record.box else { return [] }
        if record.kind == Pen.kind { return tab(editor, record, box) }
        let pad = FormulaMarkLook.padding
        var places: [FormulaPlace] = []
        let rows = rows(of: record, book: editor.fieldBook, index: editor.formulas)
        var y = box.minY + top
        for row in rows {
            if let said = row.said {
                if row.isOwn { places.append(FormulaPlace(row.slot, CGRect(x: box.minX + nameX - pad, y: y + 1.5, width: width(row.name) + 2 * pad, height: 19), .name)) }
                let text = words(said), valueWidth = width(text)
                if !text.isEmpty { places.append(FormulaPlace(row.slot, CGRect(x: box.minX + valueX - pad, y: y + 1.5, width: valueWidth + 2 * pad, height: 19))) }
                if let covered = said.covered {
                    places.append(FormulaPlace(row.slot, CGRect(x: box.minX + valueX + valueWidth + 8, y: y + 1.5, width: width(covered) + 2 * pad, height: 19), .covered))
                }
            } else {
                if let formula = row.formula {
                    places.append(FormulaPlace(row.slot, CGRect(x: box.minX + nameX - pad, y: y + pitch + 1.5, width: width("= " + formula) + 2 * pad, height: 19), .formula))
                }
                if let count = editor.formulas?.shapes(over: record.id, row.slot).count, count > 0 {
                    let text = FieldWords.typedOver(count)
                    places.append(FormulaPlace(row.slot, CGRect(x: box.maxX - nameX - width(text) - pad, y: y + 1.5, width: width(text) + 2 * pad, height: 19), .overs))
                }
                if row.formula != nil { y += pitch }
            }
            y += pitch
        }
        places.append(FormulaPlace("", CGRect(x: box.minX + 12, y: min(y, box.maxY - 8 - 11) - 0, width: box.width - 24, height: 22), .new))
        return places
    }

    /// A pen's tab: its values in a line after the title, each with a place; and the line that adds one just after the tab's end, on the edge.
    static func tab(_ editor: CanvasEditor, _ record: AnyShapeRecord, _ box: CGRect) -> [FormulaPlace] {
        guard let book = editor.fieldBook else { return [] }
        let size: CGFloat = 11, pad = FormulaMarkLook.padding
        var x = box.minX + 12 + width(editor.registry.title(of: record) ?? "", tabFont) + 10
        var places: [FormulaPlace] = []
        for said in SaidValue.inALine(book.said(of: record)) {
            let name = said.name, text = words(said)
            let total = width(name + " " + text, tabFont) + 5
            places.append(FormulaPlace(said.key, CGRect(x: x - pad, y: box.maxY + 4, width: total + 2 * pad, height: 18), .value, wordsSize: size))
            if let covered = said.covered {
                places.append(FormulaPlace(said.key, CGRect(x: x + total + 4, y: box.maxY + 4, width: width(covered, tabFont) + 2 * pad, height: 18), .covered, wordsSize: size))
                x += width(covered, tabFont) + 14
            }
            x += total + 10
        }
        places.append(FormulaPlace("", CGRect(x: x, y: box.maxY + 4, width: 76, height: 18), .new, wordsSize: size))
        return places
    }
}

@MainActor
struct SlabDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Slab>, in context: RenderContext) {
        let cg = context.cg, record = AnyShapeRecord(shape), box = shape.frame
        let isType = record[TypeSchemaProperty.self] != nil
        cg.setFillColor((isType ? NSColor(white: 0.88, alpha: 1) : NSColor(srgbRed: 1, green: 0.87, blue: 0.4, alpha: 1)).cgColor)
        cg.fill(box)
        let ink = NSColor(white: 0.12, alpha: 1), quiet = ink.withAlphaComponent(0.5)
        ((record[TitleProperty.self] ?? "") as NSString).draw(at: CGPoint(x: box.minX + 16, y: box.minY + 12), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: ink])
        let light = context.service(FormulaLight.self), writing = light?.writing?.cell
        var y = box.minY + SlabLayout.top
        for row in SlabLayout.rows(of: record, book: context.service(FieldBook.self), index: context.service(FormulaIndex.self)) {
            (row.name as NSString).draw(at: CGPoint(x: box.minX + SlabLayout.nameX, y: y + 2), withAttributes: [.font: SlabLayout.font, .foregroundColor: row.said != nil && row.slot.isEmpty ? SlabStyle.amber : quiet])
            if let said = row.said {
                let text = SlabLayout.words(said), cell = FormulaCell(shape.id, row.slot)
                if writing != cell, !text.isEmpty {
                    if let mark = light?.marks[cell] {
                        FormulaMarkLook(mark).draw(around: CGRect(x: box.minX + SlabLayout.valueX - FormulaMarkLook.padding, y: y + 1.5, width: SlabLayout.width(text) + 8, height: 19), in: cg)
                    }
                    (text as NSString).draw(at: CGPoint(x: box.minX + SlabLayout.valueX, y: y + 2), withAttributes: [.font: SlabLayout.font, .foregroundColor: ink])
                    if let covered = said.covered {
                        let x = box.minX + SlabLayout.valueX + SlabLayout.width(text) + 12
                        (covered as NSString).draw(at: CGPoint(x: x, y: y + 2), withAttributes: [.font: SlabLayout.font, .foregroundColor: quiet, .strikethroughStyle: NSUnderlineStyle.single.rawValue])
                    }
                }
            } else {
                (row.kind as NSString).draw(at: CGPoint(x: box.maxX - 16 - SlabLayout.width(row.kind), y: y + 2), withAttributes: [.font: SlabLayout.font, .foregroundColor: quiet])
                if let formula = row.formula {
                    y += SlabLayout.pitch
                    ("= " + formula as NSString).draw(at: CGPoint(x: box.minX + SlabLayout.nameX, y: y + 2), withAttributes: [.font: SlabLayout.font, .foregroundColor: quiet])
                }
            }
            y += SlabLayout.pitch
        }
    }
}

enum SlabStyle {
    static let amber = NSColor(red: 0.72, green: 0.33, blue: 0, alpha: 1)
}

@MainActor
struct PenDefinition: ShapeDefinition, ShapeContaining {
    func render(_ shape: ShapeRecord<Pen>, in context: RenderContext) {
        let cg = context.cg, record = AnyShapeRecord(shape), box = shape.frame
        cg.setFillColor(NSColor(srgbRed: 0.85, green: 0.95, blue: 0.87, alpha: 1).cgColor)
        cg.fill(box)
        cg.setStrokeColor(NSColor(srgbRed: 0.25, green: 0.6, blue: 0.3, alpha: 1).cgColor)
        cg.stroke(box)
        let title = record[TitleProperty.self] ?? ""
        let ink = NSColor(white: 0.12, alpha: 1), quiet = ink.withAlphaComponent(0.56)
        var x = box.minX + 12
        let y = box.maxY + 6
        (title as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: SlabLayout.tabFont, .foregroundColor: ink])
        x += SlabLayout.width(title, SlabLayout.tabFont) + 10
        let writing = context.service(FormulaLight.self)?.writing?.cell
        for said in SaidValue.inALine(context.service(FieldBook.self)?.said(of: record) ?? []) {
            if writing == FormulaCell(shape.id, said.key) { x += SlabLayout.width(said.name + " " + SlabLayout.words(said), SlabLayout.tabFont) + 15; continue }
            (said.name as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: SlabLayout.tabFont, .foregroundColor: quiet])
            let nameWidth = SlabLayout.width(said.name + " ", SlabLayout.tabFont)
            (SlabLayout.words(said) as NSString).draw(at: CGPoint(x: x + nameWidth, y: y), withAttributes: [.font: SlabLayout.tabFont, .foregroundColor: ink])
            x += SlabLayout.width(said.name + " " + SlabLayout.words(said), SlabLayout.tabFont) + 15
        }
    }
}

/// The kinds, wires between them and what holds values.
func writingKinds() -> Contributor {
    Contributor(id: "writing-kinds") { registrar in
        registrar.shape(SlabDefinition()) { slab in
            slab.title()
            slab.mentionText { _ in [] }
            slab.mentionable(untitled: { $0.props.text.firstLine })
            slab.typeWords(\.text, drawnIn: { _ in nil })
            slab.canBeType()
            slab.typeable(fillsFromWords: false)
        }
        registrar.shape(PenDefinition()) { pen in
            pen.title()
            pen.typeable(fillsFromWords: false)
        }
        registrar.shape(WireDefinition()) { wire in wire.label("Wire", systemImage: "arrow.right") }
        registrar.edgeType(WireEdge.self)
        registrar.edges(Wire.self) { record, _, sink in
            guard let wire = record.props as? Wire, let from = wire.from, let to = wire.to else { return }
            sink.emit(WireEdge.id, from: from, to: to)
        }
        registrar.forShapes(holding: FieldValuesProperty.self) { scope in scope.formulaPlaces { editor, record in SlabLayout.places(editor, record) } }
    }
}
