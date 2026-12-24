import AppKit
import Canvas
import Geometry
import LineRows
import Palette
import Titles
import Types

/// A type, at rest: the kit's paper, and a field a line, 24 apart: its name in code, a grey `?` after one that may be left out, and at
/// the right its type, what names a type of the file in the one ink type names are in, values in theirs, and what it is where it's left
/// out (`FieldRow`). A field of a field is in under it, beside a thin line. The words that say what the type is come first, slanted, a line
/// under them. A field marked is drawn as its mark says (`DiffStyle`). Its width is its own, its height its fields' (`LaidOutBox`). Its fields
/// are its parts. Edited, its name is typed in its pill and its fields a line each (LineRows). It is always a type (`isAlwaysType`), its
/// schema what its fields say (`TypeCardSchema`).
@MainActor
struct TypeCardDefinition {}

extension TypeCardDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<TypeCard>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.draw(frame, shape[DiffProperty.self], in: context)
        let fields = shape.props.fields, rows = KitRows(shape, in: context.shapes), placed = KitLines(fields, rows)
        let lines = placed.inView(in: frame, context)
        guard !lines.isEmpty else { return }
        let types = context.shapes.service(TypeIndex.self), more = rows.more, cg = context.cg, places = FieldGrammar.places(of: fields)
        for line in lines {
            let rect = placed.rect(ofLine: line, in: frame)
            if line == more?.line, let more {
                MoreLine.draw(more.count, in: rect, at: TypeCardStyle.inset, context)
                continue
            }
            guard let index = rows.row(atLine: line) else { rows.drawWaiting(in: rect, cg); continue }
            let field = fields[index], place = places[index], own = placed.own(ofLine: line, in: frame)
            rows.drawing(field.id, in: cg) {
                rows.draw(field, field.id, in: rect, own: own, from: FieldRow.start(place, in: rect), cg) { isTyped in
                    guard !isTyped else { return [] }
                    let row = FieldRow(field, place, types: types, in: own)
                    row.draw(in: cg)
                    return [row.strike]
                }
            }
            TypeCardRows.drawGuides(place.depth, in: rect, cg)
            if index == 0, field.isNote, fields.count > 1 { TypeCardRows.drawRule(under: rect, cg) }
        }
    }

    func geometry(of shape: ShapeRecord<TypeCard>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape), placed = KitLines(shape.props.fields, KitRows(shape, in: context))
        let parts = shape.props.fields.enumerated().map { placed.part($0, id: $1.id, in: frame) }
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: PartFrames(parts))
    }
}

/// A card (`KitCard`) whose rows are typed (`KitRowsCard`): it makes room as its fields grow.
extension TypeCardDefinition: KitRowsCard {}

/// As wide as every field reads whole at rest.
extension TypeCardDefinition: ReadsWhole {
    func wholeWidth(of shape: ShapeRecord<TypeCard>, in context: ShapeContext) -> CGFloat? {
        FieldRow.wholeWidth(of: shape.props.fields, types: context.service(TypeIndex.self))
    }
}

/// As wide as it stores, as tall as its fields.
extension TypeCardDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<TypeCard>, in context: ShapeContext) -> CGSize {
        let rows = KitRows(shape, in: context), placed = KitLines(shape.props.fields, rows)
        return CGSize(width: rows.width(stored: shape.frame.width), height: TypeCardRows.height(lines: placed.count) + placed.tall.total)
    }
}

/// Its stored height is kept in step with its fields wherever it's made from properties (`canvas draw`).
extension TypeCardDefinition: DerivedProps {
    func derive(_ shape: inout TypeCard) {
        shape.frame.size.height = TypeCardRows.height(lines: shape.fields.count) + shape.fields.reduce(0) { $0 + DiffStyle.roomUnder($1) }
    }

    /// Its fields and its schema kept saying one thing (`TypeCardSchema.keep`), and where that read the fields from the schema, its height theirs.
    static func keep(_ before: AnyShapeRecord?, _ record: inout AnyShapeRecord, _ shape: (ShapeID) -> AnyShapeRecord?) {
        let fields = record.typed(as: TypeCard.self)?.props.fields
        TypeCardSchema.keep(before, &record, shape)
        guard record.typed(as: TypeCard.self)?.props.fields != fields else { return }
        record.modify(as: TypeCard.self) { TypeCardDefinition().derive(&$0.props) }
    }
}

/// Its fields are its parts, each by its name, read with its type away from it (`Order.total`).
extension TypeCardDefinition: PartedShape {
    func parts(of shape: ShapeRecord<TypeCard>) -> [PartName] {
        shape.props.fields.map { PartName(id: $0.id, name: $0.isNote ? "" : $0.isAlias ? $0.type : $0.name, kindWord: TypeCardStyle.fieldWord, isReadWithShape: true) }
    }

    func removing(_ parts: Set<PartID>, from shape: ShapeRecord<TypeCard>) -> TypeCard? {
        var left = shape.props
        left.fields = FieldGrammar.without(parts, of: left.fields)
        guard left.fields.count < shape.props.fields.count else { return nil }
        derive(&left)
        return left
    }
}

/// Zoomed out: its paper, and a bar a field with one at the right for its type, a marked one's on its mark's paper; a row under three
/// view points, the paper alone.
extension TypeCardDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<TypeCard>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.drawSkeleton(frame, shape[DiffProperty.self], in: context)
        let drawsRows = KitPaper.skeletonDrawsRows(context)
        guard drawsRows || MarkedShapes.has(shape.id, context.shapes) else { return }
        let fields = shape.props.fields, rows = KitRows(shape, in: context.shapes), more = rows.more, placed = KitLines(fields, rows)
        guard drawsRows else { return DiffPapers(fields, rows, context) { placed.rect(ofLine: $0, in: frame) }.fill(in: context.cg) }
        var bars: [CGRect] = [], faded: [CGRect] = [], papers = DiffPapers()
        let places = FieldGrammar.places(of: fields)
        for line in placed.skeletonInView(in: frame, context) {
            let rect = placed.own(ofLine: line, in: frame)
            if line == more?.line, let more {
                if let bar = MoreLine.bar(more.count, in: rect, at: TypeCardStyle.inset) { bars.append(bar) }
                continue
            }
            guard let index = rows.row(atLine: line) else { continue }
            papers.add(fields[index].diff, placed.rect(ofLine: line, in: frame))
            let drawn = FieldRow.bars(of: fields[index], places[index], in: rect)
            if rows.faded?.contains(fields[index].id) == true { faded += drawn } else { bars += drawn }
        }
        papers.fill(in: context.cg)
        context.fillSkeletonText(bars)
        rows.fillFaded(text: faded, in: context) {}
    }
}

/// Edited, its name is typed in its pill, and its fields a line each.
extension TypeCardDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<TypeCard>, context: EditContext<TypeCard>) -> EditingView {
        LineRowsView.make(shape, context: context, model: TypeCardLines(), title: LineTitle { title in
            TitleField(title: title, systemImage: TypeCardStyle.symbol, tint: nil, placeholder: TypeCardStyle.placeholder, name: TypeCardStyle.titleFieldName)
        })
    }

    var editingStepName: String? { TypeCardStyle.renameStep }
}

/// Where a type's lines are, world units: 24 apart from its paper's top.
@MainActor
enum TypeCardRows {
    static func rowRect(_ line: Int, in frame: CGRect) -> CGRect { KitStyle.rowRect(line, in: frame) }

    /// How tall a type of `lines` lines is.
    static func height(lines: Int) -> CGFloat { lines > 0 ? KitStyle.height(rows: lines) : TypeCardStyle.bareHeight }

    /// The lines beside a field of a field, one for each it is in, as tall as its row so they run on from one to the next.
    static func drawGuides(_ depth: Int, in rect: CGRect, _ cg: CGContext) {
        guard depth > 0 else { return }
        cg.setFillColor(TypeCardStyle.guideColor.cgColor)
        for level in 0..<depth {
            cg.fill(CGRect(x: rect.minX + TypeCardStyle.inset + CGFloat(level) * TypeCardStyle.nestedInset + TypeCardStyle.guideInset, y: rect.minY, width: 1, height: rect.height))
        }
    }

    /// The line under what a type is said to be, edge to edge.
    static func drawRule(under rect: CGRect, _ cg: CGContext) {
        cg.setFillColor(TypeCardStyle.ruleColor.cgColor)
        cg.fill(CGRect(x: rect.minX, y: rect.maxY - TypeCardStyle.ruleWidth, width: rect.width, height: TypeCardStyle.ruleWidth))
    }
}
