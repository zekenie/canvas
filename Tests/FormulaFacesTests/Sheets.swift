import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Palette
import Queries
import Selection
import Titles
import Topology

// A kind of the tests' own that says where its values stand and draws them by their marks: a card, with rows of values under its
// words, each a typed value or the answer of a formula, drawn as the Rows that draw them in the app do (a quiet `=`, the box of a lit
// one). Types are cards too, with fields and a formula for each; an arrow is a wire, which a relationship's row is found by.

// MARK: What cards hold

enum Caption {}
extension Caption: ShapeProperty {
    static let key: PropertyKey = "caption"
    static var defaultValue: String? { nil }
    static func isNone(_ value: String) -> Bool { value.allSatisfy(\.isWhitespace) }
}

struct TypedValues: Codable, Hashable, Sendable {
    var values: [String: JSONValue] = [:]
}

extension TypedValues: SchemaDescribed {
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "object"] }
}

enum Typed {}
extension Typed: ShapeProperty {
    static let key: PropertyKey = "typed"
    static var defaultValue: TypedValues? { nil }
    static func isNone(_ value: TypedValues) -> Bool { value.values.isEmpty }
}

enum Sorts {}
extension Sorts: ShapeProperty {
    static let key: PropertyKey = "sorts"
    static var defaultValue: [ShapeID]? { nil }
    static func isNone(_ value: [ShapeID]) -> Bool { value.isEmpty }
}

/// What a type gives its shapes: fields, each with a formula or none; and, for a relationship, what it joins.
struct Recipe: Codable, Hashable, Sendable {
    struct Field: Codable, Hashable, Sendable {
        var key: String
        var label: String
        var formula: String?
        /// `number`, `yesNo`, `day` or `text`.
        var kind: String = "number"

        /// What its row says it takes.
        var kindWords: String { ["yesNo": "Yes or no", "day": "Date", "text": "Text"][kind] ?? "Number" }

        var formulaKind: FormulaKind {
            switch kind {
            case "yesNo": .yesNo
            case "day": .day
            case "text": .text
            default: .number
            }
        }
    }

    struct Join: Codable, Hashable, Sendable {
        var from: ShapeID
        var to: ShapeID
        var fromRow: String
        var toRow: String
    }

    var fields: [Field] = []
    /// What its chip is drawn in.
    var tint: UInt32 = 0x44AAAA
    var join: Join?
}

extension Recipe: SchemaDescribed {
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "object"] }
}

enum Recipes {}
extension Recipes: ShapeProperty {
    static let key: PropertyKey = "recipe"
    static var defaultValue: Recipe? { nil }
}

enum WireEdge {}
extension WireEdge: EdgeType {
    static let id: EdgeTypeID = "wire"
    static let summary: String? = "a wire, from the shape it starts on to the shape it ends on"
}

enum SortEdge {}
extension SortEdge: EdgeType {
    static let id: EdgeTypeID = "sort"
    static let summary: String? = "from a shape to a type it is of"
}

// MARK: Cards

struct Card: BoxShapeProps {
    static let kind: ShapeKind = "card"
    static let properties = Properties<Card> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

/// An arrow: from one card to another, drawn between their edges with a head.
struct Wire: ShapeProps {
    static let kind: ShapeKind = "wire"
    static let properties = Properties<Wire> {
        Property("from", \.from)
        Property("to", \.to)
    }
    var from: ShapeID?
    var to: ShapeID?
    init(from: ShapeID?, to: ShapeID?) {
        self.from = from
        self.to = to
    }
    init() { self.init(from: nil, to: nil) }
}

/// One row of a card.
struct CardRow {
    enum Kind {
        /// A value: typed, or an answer.
        case value
        /// A field of a type, and the formula it gives, which a second line says.
        case field(formula: String?)
        /// What a relationship gives: the shapes at its far end.
        case relation
    }

    let slot: String
    let label: String
    let kind: Kind
}

@MainActor
enum Layout {
    static let top: CGFloat = 16
    static let pitch: CGFloat = 22
    static let labelX: CGFloat = 14
    static let valueX: CGFloat = 126
    static let font = NSFont.systemFont(ofSize: 15)

    /// What a card's rows are: for a type, its fields (a second row for each formula); for a shape of types, their fields in order, the
    /// first to give a name winning, then the values typed that no type names, then the rows relationships give it; for the rest what is
    /// typed or has a formula of its own.
    @MainActor static func rows(of record: AnyShapeRecord, in shapes: ShapeContext, index: FormulaIndex?) -> [CardRow] {
        if let recipe = record[Recipes.self] {
            return recipe.fields.flatMap { field -> [CardRow] in
                [CardRow(slot: field.key, label: field.label, kind: .field(formula: field.formula))]
            }
        }
        var rows: [CardRow] = [], seen = Set<String>()
        for type in record[Sorts.self] ?? [] {
            for field in shapes.shape(type)?[Recipes.self]?.fields ?? [] where seen.insert(field.key).inserted {
                rows.append(CardRow(slot: field.key, label: field.label, kind: .value))
            }
        }
        var more = Set(record[Typed.self]?.values.keys.map { $0 } ?? [])
        for slot in record[FormulasProperty.self]?.bySlot.keys.map({ $0 }) ?? [] { more.insert(slot) }
        for slot in more.sorted() where seen.insert(slot).inserted { rows.append(CardRow(slot: slot, label: slot, kind: .value)) }
        for type in record[Sorts.self] ?? [] {
            for other in shapes.document.shapes {
                guard let join = other[Recipes.self]?.join else { continue }
                if join.to == type { rows.append(CardRow(slot: "↤" + join.toRow, label: join.toRow, kind: .relation)) }
                if join.from == type { rows.append(CardRow(slot: "↦" + join.fromRow, label: join.fromRow, kind: .relation)) }
            }
        }
        return rows
    }

    /// What a value row says: a quiet `=` and the answer where a formula gives it, the value as it was typed, nothing where it has none.
    @MainActor static func said(_ row: CardRow, on record: AnyShapeRecord, index: FormulaIndex?) -> (text: String, isWorkedOut: Bool, isQuiet: Bool, isTrouble: Bool)? {
        let today = FormulaDay(year: 2026, month: 12, day: 12)
        if let answer = index?.answer(of: record.id, row.slot) {
            switch answer.outcome {
            case .value(let value): return value.isBlank ? (answer.nothing, true, true, false) : (value.shown(today: today), true, false, false)
            case .problem(let problem): return (problem.short, false, true, problem.kind != .waits)
            }
        }
        guard let typed = record[Typed.self]?.values[row.slot] else { return nil }
        return (FormulaValue(typed).shown(today: today), false, false, false)
    }

    static func width(of text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// Where a row's value stands: its words and `FormulaMarkLook.padding` to each side, 19 high in a row of 22.
    static func place(row index: Int, of frame: CGRect, width: CGFloat) -> CGRect {
        CGRect(x: frame.minX + valueX - FormulaMarkLook.padding, y: frame.minY + top + CGFloat(index) * pitch + 1.5,
               width: width + 2 * FormulaMarkLook.padding, height: 19)
    }
}

/// The rows' places: every value of a card that is a value, and the formula of every field of a type.
@MainActor func cardPlaces(_ editor: CanvasEditor, _ record: AnyShapeRecord) -> [FormulaPlace] {
    guard let box = record.box else { return [] }
    let index = editor.formulas
    var places: [FormulaPlace] = []
    for (number, row) in Layout.rows(of: record, in: editor.shapeContext, index: index).enumerated() {
        switch row.kind {
        case .value:
            guard let said = Layout.said(row, on: record, index: index) else { continue }
            let text = said.isWorkedOut ? "= " + said.text : said.text
            places.append(FormulaPlace(row.slot, Layout.place(row: number, of: box, width: Layout.width(of: text))))
        case .field(let formula?):
            let text = "= " + formula
            places.append(FormulaPlace(row.slot, CGRect(x: box.minX + Layout.labelX - 4, y: box.minY + Layout.top + CGFloat(number) * Layout.pitch + 1.5 + 17,
                                                        width: Layout.width(of: text) + 8, height: 19), .formula))
        default: break
        }
    }
    return places
}

struct CardDefinition {}

extension CardDefinition: ShapeDefinition {
    /// Paper in the color of its first type, the rows under its words: names at the left, values where `Layout.valueX` says.
    func render(_ shape: ShapeRecord<Card>, in context: RenderContext) {
        let cg = context.cg, record = AnyShapeRecord(shape), frame = shape.frame
        let index = context.service(FormulaIndex.self), light = context.service(FormulaLight.self)
        let tint = (record[Sorts.self] ?? []).first.flatMap { context.shapes.shape($0)?[Recipes.self]?.tint }
        let paper = record[Recipes.self] != nil ? CGColor(gray: 0.85, alpha: 1) : tint.map { RGB(hex: $0).paper } ?? CGColor(srgbRed: 1, green: 0.87, blue: 0.4, alpha: 1)
        context.fillWithShadow(CGPath(rect: frame, transform: nil), NSColor(cgColor: paper) ?? .systemYellow)
        let ink = NSColor(white: 0.12, alpha: 1), quiet = NSColor(white: 0.12, alpha: 0.5)
        let rows = Layout.rows(of: record, in: context.shapes, index: index)
        var separated = false
        for (number, row) in rows.enumerated() {
            let y = frame.minY + Layout.top + CGFloat(number) * Layout.pitch + 2
            if case .relation = row.kind, !separated {
                separated = true
                cg.saveGState()
                cg.setStrokeColor(quiet.cgColor)
                cg.setLineDash(phase: 0, lengths: [4, 3])
                cg.setLineWidth(1)
                cg.move(to: CGPoint(x: frame.minX + Layout.labelX, y: y - 1))
                cg.addLine(to: CGPoint(x: frame.maxX - Layout.labelX, y: y - 1))
                cg.strokePath()
                cg.restoreGState()
            }
            (row.label as NSString).draw(at: CGPoint(x: frame.minX + Layout.labelX, y: y), withAttributes: [.font: Layout.font, .foregroundColor: quiet])
            switch row.kind {
            case .value:
                guard let said = Layout.said(row, on: record, index: index) else { continue }
                draw(said, at: number, of: frame, cell: FormulaCell(record.id, row.slot), light: light, ink: ink, in: cg)
            case .field(let formula):
                let takes = record[Recipes.self]?.fields.first { $0.key == row.slot }?.kindWords ?? ""
                (takes as NSString).draw(at: CGPoint(x: frame.maxX - Layout.labelX - Layout.width(of: takes), y: y), withAttributes: [.font: Layout.font, .foregroundColor: quiet])
                if let formula {
                    ("= " + formula as NSString).draw(at: CGPoint(x: frame.minX + Layout.labelX, y: y + 17), withAttributes: [.font: Layout.font, .foregroundColor: quiet])
                }
            case .relation:
                break
            }
        }
    }

    @MainActor private func draw(_ said: (text: String, isWorkedOut: Bool, isQuiet: Bool, isTrouble: Bool), at row: Int, of frame: CGRect, cell: FormulaCell,
                                 light: FormulaLight?, ink: NSColor, in cg: CGContext) {
        let text = said.isWorkedOut ? "= " + said.text : said.text
        let box = Layout.place(row: row, of: frame, width: Layout.width(of: text))
        let mark = light?.marks[cell]
        let look = mark.map { FormulaMarkLook($0, isBlank: said.isQuiet && said.isWorkedOut) }
        look?.draw(around: box, in: cg)
        let color = look?.ink.flatMap { NSColor(cgColor: $0) } ?? (said.isTrouble ? NSColor(red: 0.85, green: 0.13, blue: 0.13, alpha: 1) : said.isQuiet ? ink.withAlphaComponent(0.5) : ink)
        let origin = CGPoint(x: box.minX + FormulaMarkLook.padding, y: box.minY + 1)
        if said.isWorkedOut, !said.isTrouble {
            let equals = look?.quietInk.flatMap { NSColor(cgColor: $0) } ?? ink.withAlphaComponent(0.5)
            ("=" as NSString).draw(at: origin, withAttributes: [.font: Layout.font, .foregroundColor: equals])
            let shift = Layout.width(of: "= ")
            (said.text as NSString).draw(at: CGPoint(x: origin.x + shift, y: origin.y), withAttributes: [.font: Layout.font, .foregroundColor: color])
        } else {
            (said.text as NSString).draw(at: origin, withAttributes: [.font: Layout.font, .foregroundColor: color])
        }
    }
}

extension RGB {
    /// A pale paper of the color, as chips tint a note.
    var paper: CGColor {
        CGColor(srgbRed: 1 - (1 - red) * 0.45, green: 1 - (1 - green) * 0.45, blue: 1 - (1 - blue) * 0.45, alpha: 1)
    }
}

extension CardDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<Card>, context: EditContext<Card>) -> EditingView {
        let field = NSTextField()
        return EditingView(view: field, firstResponder: field)
    }
}

struct WireDefinition {}

extension WireDefinition: ShapeDefinition {
    /// The wire's two ends, on the edges of the cards it joins.
    func geometry(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> ShapeGeometry {
        guard let from = shape.props.from.flatMap(context.geometry(of:))?.bounds, let to = shape.props.to.flatMap(context.geometry(of:))?.bounds,
              from != to, !from.isNull, !to.isNull else { return ShapeGeometry(outline: [], bounds: .zero, isClosed: false) }
        let a = CGPoint(x: from.midX, y: from.midY), b = CGPoint(x: to.midX, y: to.midY)
        return ShapeGeometry(outline: [Self.exit(of: from, toward: b, from: a), Self.exit(of: to, toward: a, from: b)], isClosed: false)
    }

    /// Where the line from the middle of a box toward a point leaves the box.
    static func exit(of box: CGRect, toward target: CGPoint, from middle: CGPoint) -> CGPoint {
        let dx = target.x - middle.x, dy = target.y - middle.y
        guard dx != 0 || dy != 0 else { return middle }
        let sx = dx == 0 ? CGFloat.infinity : (box.width / 2) / abs(dx), sy = dy == 0 ? CGFloat.infinity : (box.height / 2) / abs(dy)
        let scale = min(sx, sy)
        return CGPoint(x: middle.x + dx * scale, y: middle.y + dy * scale)
    }

    /// The line and its head, which an outline of it covers.
    func indicatorPath(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGPath {
        let path = CGMutablePath()
        guard let outline = context.geometry(of: shape.id)?.outline, outline.count == 2 else { return path }
        let (a, b) = (outline[0], outline[1]), angle = atan2(b.y - a.y, b.x - a.x)
        path.move(to: a)
        path.addLine(to: b)
        for turn in [CGFloat.pi * 0.85, -CGFloat.pi * 0.85] {
            path.move(to: b)
            path.addLine(to: CGPoint(x: b.x + cos(angle + turn) * 10, y: b.y + sin(angle + turn) * 10))
        }
        return path
    }

    func render(_ shape: ShapeRecord<Wire>, in context: RenderContext) {
        let cg = context.cg
        cg.setStrokeColor(NSColor(white: 0.45, alpha: 1).cgColor)
        cg.setLineWidth(2)
        cg.addPath(indicatorPath(of: shape, in: context.shapes))
        cg.strokePath()
    }
}

extension WireDefinition: StrokedShape {
    func lineWidth(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGFloat { 2 }
}

extension WireDefinition: ShapeReferencing {
    func remappingReferences(of shape: ShapeRecord<Wire>, _ map: (ShapeID) -> ShapeID?, in _: ShapeContext) -> Wire? {
        Wire(from: shape.props.from.flatMap(map), to: shape.props.to.flatMap(map))
    }
}

// MARK: Chips

/// A shape's types, after its title.
enum SheetChip {}
extension SheetChip: Adornment {
    static var placement: AdornmentPlacement { .aboveTopLeft }
    static var order: Order<Self> { .after(TitlePill.self) }
}

/// What the types are called and drawn in, read off the file.
@MainActor
final class SheetTypes {
    private unowned let editor: CanvasEditor
    init(editor: CanvasEditor) { self.editor = editor }

    func chip(of type: ShapeID) -> AdornmentLabel? {
        guard let record = editor.shape(inFile: type), let title = record[Caption.self] else { return nil }
        let tint = RGB(hex: record[Recipes.self]?.tint ?? 0x888888)
        return AdornmentLabel(title).tagged(AdornmentTag(type)).tinted(AdornmentTint(NSColor(tint), ink: NSColor(tint), style: .light))
    }
}

extension SheetTypes: EditorService {}

// MARK: The plugin

/// The kinds, what they hold, the edges between them and the names formulas read off them.
func sheetsPlugin() -> Contributor {
    Contributor(id: "sheets") { registrar in
        registrar.declare(Caption.self)
        registrar.declare(Typed.self)
        registrar.declare(Sorts.self)
        registrar.declare(Recipes.self)
        registrar.shape(CardDefinition()) { card in card.label("Card", systemImage: "square") }
        registrar.shape(WireDefinition()) { wire in wire.label("Wire", systemImage: "arrow.right") }
        registrar.edgeType(WireEdge.self)
        registrar.edgeType(SortEdge.self)
        @MainActor func hold<K: ShapeProps>(_ kind: K.Type) {
            registrar.optIn(kind, to: Typed.self)
            registrar.optIn(kind, to: Sorts.self)
            registrar.optIn(kind, to: FormulasProperty.self)
            registrar.optIn(kind, to: Caption.self)
            registrar.edges(kind) { record, _, sink in
                for sort in record[Sorts.self] ?? [] { sink.emit(SortEdge.id, from: record.id, to: sort, slot: Sorts.key.rawValue) }
            }
        }
        hold(Card.self)
        hold(Corral.self)
        hold(Wire.self)
        registrar.optIn(Card.self, to: Recipes.self)
        registrar.edges(Wire.self) { record, _, sink in
            guard let wire = record.props as? Wire, let from = wire.from, let to = wire.to else { return }
            sink.emit(WireEdge.id, from: from, to: to)
        }
        registrar.queryNames(attribute: Caption.key.rawValue,
                             source: { kind, registry in registry.properties(for: kind).contains(Caption.key) ? .named : .none },
                             named: { record in record[Caption.self].map { $0.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) } },
                             derived: { _, _ in nil },
                             fold: { $0.trimmingCharacters(in: .whitespaces) })
        registrar.service { SheetTypes(editor: $0) }
        registrar.forShapes(holding: Typed.self) { scope in scope.formulaPlaces { editor, record in cardPlaces(editor, record) } }
        // A worked-out value is a part, which ⌥Tab reaches: it presses as a still stop, and ← → go over what its formula reads.
        registrar.forShapes(holding: Typed.self) { scope in
            scope.shapeParts { editor, record in
                guard let index = editor.formulas else { return [] }
                let sources = index.sources(of: record.id)
                var parts: [ShapePart] = []
                for place in cardPlaces(editor, record) where place.content == .value && sources[place.slot] != nil {
                    let cell = FormulaCell(record.id, place.slot)
                    let press: @MainActor (CanvasEditor) -> Void = { _ = $0.formulaLight?.press(cell) }
                    let adjust: @MainActor (CanvasEditor, PartStep) -> Bool = { editor, step in
                        step.direction.y == 0 ? editor.formulaLight?.step(by: Int(step.direction.x)) ?? false : false
                    }
                    parts.append(ShapePart(id: cell, title: place.slot, role: .button, rect: place.rect, press: press, adjust: adjust))
                }
                return parts
            }
        }
        registrar.forShapes(holding: Caption.self) { scope in
            scope.adornment(TitlePill.self) { shape, _ in shape[Caption.self].map { AdornmentLabel($0) } }
        }
        registrar.forShapes(holding: Sorts.self) { scope in
            scope.adornments(SheetChip.self) { shape, context in
                shape.kind == Card.kind ? (shape[Sorts.self] ?? []).compactMap { context.service(SheetTypes.self)?.chip(of: $0) } : []
            }
        }
        registrar.formulaNames(givers: { Sheets.types(in: $0).map(\.id) },
                               key: { Sheets.key(of: $0) },
                               names: { key, editor in Sheets.names(of: key, in: editor) },
                               typed: { record, key in record[Typed.self]?.values[key] },
                               typedKeys: { record in record[Typed.self]?.values.keys.sorted() ?? [] })
    }
}

/// What the names formulas read come from, worked out from the file alone.
enum Sheets {
    static func key(of record: AnyShapeRecord) -> FormulaNamesKey? {
        guard !record.isOpaque, record[Recipes.self] == nil else { return nil }
        var seen = Set<ShapeID>()
        return FormulaNamesKey((record[Sorts.self] ?? []).filter { seen.insert($0).inserted })
    }

    @MainActor static func records(in editor: CanvasEditor) -> [AnyShapeRecord] {
        editor.withoutObservingDocument { editor.file }.everyBoard.flatMap { editor.file[$0].shapes }
    }

    @MainActor static func types(in editor: CanvasEditor) -> [AnyShapeRecord] {
        records(in: editor).filter { $0[Recipes.self] != nil }.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }

    @MainActor static func names(of key: FormulaNamesKey, in editor: CanvasEditor) -> FormulaNames {
        let all = Dictionary(uniqueKeysWithValues: types(in: editor).map { ($0.id, $0) })
        var values: [FormulaNames.Value] = []
        for giver in key.givers.reversed() {
            for field in all[giver]?[Recipes.self]?.fields ?? [] where !values.contains(where: { $0.key == field.key }) {
                values.append(FormulaNames.Value(key: field.key, label: field.label, kind: field.formulaKind, giver: giver, formula: field.formula.map { FormulaText($0) }))
            }
        }
        var rows: [FormulaNames.Row] = []
        for relationship in all.values.sorted(by: { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }) {
            guard let join = relationship[Recipes.self]?.join else { continue }
            for (label, isStart, near, far) in [(join.toRow, false, join.to, join.from), (join.fromRow, true, join.from, join.to)] where key.givers.contains(near) {
                let query = ":edge-to(#\(relationship.id.rawValue.uuidString), sort):\(isStart ? "starts-at" : "ends-at")(:scope)"
                rows.append(FormulaNames.Row(label: label, declared: [relationship.id], searches: [.init(query: query, nearIsStart: isStart)], far: [FormulaNamesKey([far])]))
            }
        }
        return FormulaNames(title: key.givers.first.flatMap { all[$0]?[Caption.self] }, values: values, rows: rows)
    }
}
