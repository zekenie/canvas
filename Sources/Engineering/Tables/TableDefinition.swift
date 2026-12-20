import AppKit
import Canvas
import Draw
import Geometry
import LineRows
import Palette
import Titles

/// A table, at rest: its paper, and a row a column, `KitStyle.rowHeight` apart: in the gutter a primary key's key, else a key's
/// link (a column that starts a key, read from the key index), else a unique column's "1"; its name; and at the right its type
/// in grey monospace, and a nullable column's `?` after it; then, under a thin line, its rules, in the types' grey monospace
/// (`TableRows`). Its width is its own; its height its rows' (`LaidOutBox`), so nothing is written when rows come and go. Its
/// rows are its parts (`PartedShape`), each where its row is in its geometry. Edited, its title is typed in its pill
/// (`TitleField`) and its rows a line each (LineRows): it draws no row the field has and leaves the waiting line's room
/// (`KitRows`).
@MainActor
struct TableDefinition {}

extension TableDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<DatabaseTable>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.draw(frame, shape[DiffProperty.self], in: context)
        let columns = shape.props.columns, placed = TableRows(shape, in: context.shapes), rows = placed.rows
        let lines = placed.inView(in: frame, context)
        // The table's keys, read once a frame and only for a table with rows in view.
        let keys = lines.isEmpty ? [:] : context.shapes.keys?.keys(of: shape.id) ?? [:]
        let more = rows.more
        for line in lines {
            let rect = placed.rect(ofLine: line, in: frame)
            if line == more?.line, let more {
                MoreLine.draw(more.count, in: rect, context)
                continue
            }
            guard let index = rows.row(atLine: line) else { rows.drawWaiting(in: rect, context.cg); continue }
            let own = placed.own(ofLine: line, in: frame), start = rect.minX + KitStyle.nameInset
            if let rule = placed.rule(index).map({ shape.props.rules[$0] }) {
                rows.drawing(rule.id, in: context.cg) {
                    rows.draw(rule, rule.id, in: rect, own: own, from: start, context.cg) { isTyped in
                        guard !isTyped else { return [] }
                        let texts = TableRows.lines(of: rule, in: own)
                        for text in texts { RowText.draw(text.line, at: text.x, middle: text.middle, in: context.cg) }
                        return texts.map { RowStrike(x: $0.x, width: $0.line.width, middle: $0.middle) }
                    }
                }
                continue
            }
            let column = columns[index]
            rows.drawing(column.id, in: context.cg) {
                rows.draw(column, column.id, in: rect, own: own, from: start, context.cg) { isTyped in
                    isTyped ? [] : [drawColumn(column, isKey: keys[column.id] != nil, in: own, context)]
                }
            }
        }
        placed.drawHairline(in: frame, context)
    }

    /// One column's row: its mark, its name, and its type at the right (the type wins the room: a name too long is cut). Where its name
    /// is, for a line through it.
    private func drawColumn(_ column: Column, isKey: Bool, in row: CGRect, _ context: RenderContext) -> RowStrike {
        let cg = context.cg, middle = row.midY
        if column.primaryKey {
            RowMarks.draw(TableStyle.keySymbol, color: TableStyle.keyColor, centeredAt: CGPoint(x: row.minX + KitStyle.gutterMiddle, y: middle))
        } else if isKey {
            RowMarks.draw(TableStyle.linkSymbol, color: TableStyle.linkColor, centeredAt: CGPoint(x: row.minX + KitStyle.gutterMiddle, y: middle))
        } else if column.unique {
            RowMarks.draw(TableStyle.uniqueSymbol, color: TableStyle.uniqueColor, centeredAt: CGPoint(x: row.minX + KitStyle.gutterMiddle, y: middle))
        }
        let laid = ColumnRow(column, in: row)
        if let null = laid.null { RowText.draw(null.line, at: null.x, middle: middle, in: cg) }
        if let type = laid.type { RowText.draw(type.line, at: type.x, middle: middle, room: type.width, in: cg) }
        RowText.draw(laid.name.line, at: laid.name.x, middle: middle, room: laid.name.width, in: cg)
        return RowStrike(x: laid.name.x, width: max(0, min(laid.name.line.width, laid.name.width)), middle: middle)
    }

    /// How wide a table is drawn for every row to read whole at rest: a column as `ColumnRow` lays it out (its name, a row's gap,
    /// `KitStyle.wholeGap`, its type, a nullable's `?`), at most `TableStyle.mostWholeWidth`, and a rule's text, at most
    /// `TableStyle.mostRuleWidth`, past which it goes over onto more lines; never narrower than a new table (`TableStyle.width`). What a commit widens a table to
    /// (`ReadsWhole`) and what a pasted table is made at.
    static func wholeWidth(of table: DatabaseTable) -> CGFloat {
        let was = (table.columns.map(DiffStyle.wasWidth) + table.rules.map(DiffStyle.wasWidth)).max() ?? 0
        return max(wholeWidth(of: table.columns, rules: table.rules.map(\.text)),
                   was == 0 ? 0 : min((KitStyle.nameInset + was + KitStyle.trailingInset).rounded(.up), TableStyle.mostWholeWidth))
    }

    /// The same, of columns and rules by their texts: what the SQL paste makes a table at.
    static func wholeWidth(of columns: [Column], rules: [String]) -> CGFloat {
        var widest = TableStyle.width
        for column in columns {
            var width = KitStyle.nameInset + RowText.line(column.name, .name).width + KitStyle.wholeGap + KitStyle.trailingInset
            if !column.type.isEmpty { width += RowText.line(column.type, .type).width }
            if column.nullable { width += RowText.line(TableStyle.nullMark, .null).width }
            widest = max(widest, width)
        }
        let ruled = rules.map { KitStyle.nameInset + RowText.line($0, .rule).width + KitStyle.trailingInset }.max() ?? 0
        return max(min(widest.rounded(.up), TableStyle.mostWholeWidth), min(ruled.rounded(.up), TableStyle.mostRuleWidth))
    }

    /// Its laid-out frame, and a part a row.
    func geometry(of shape: ShapeRecord<DatabaseTable>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape), rows = TableRows(shape, in: context)
        let ids = shape.props.columns.map(\.id) + shape.props.rules.map(\.id)
        let parts = ids.enumerated().map { rows.part($0, id: $1, in: frame) }
        // A line to the table as a whole meets its first column, at the side facing it (E8 panel 2, T6 panel 1).
        let entries = parts.first(where: { $0.isShown && $0.isConnectable }).map { ShapeEntry.sides(of: $0.rect) } ?? []
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: PartFrames(parts), entries: entries)
    }
}

/// A card (`KitCard`) whose rows are typed (`KitRowsCard`): it makes room as its rows grow, a table gaining a column pushing what is
/// below it in its database down, and a line that reads wider what is beside it right, in the same step.
extension TableDefinition: KitRowsCard {}

/// As wide as it stores, as tall as its rows.
extension TableDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<DatabaseTable>, in context: ShapeContext) -> CGSize {
        let rows = TableRows(shape, in: context)
        return CGSize(width: rows.rows.width(stored: shape.frame.width), height: rows.height)
    }
}

/// Wherever it's made from properties (`canvas draw`), a rule that says what its columns say themselves is their mark
/// (`TableRules`), and its stored height is kept in step with its rows, so the box it stores is the table as it's laid out.
extension TableDefinition: DerivedProps {
    func derive(_ table: inout DatabaseTable) {
        TableRules.settle(&table.columns, &table.rules)
        table.frame.size.height = TableRows.height(of: table)
    }
}

/// As wide as every column and rule reads whole at rest (`TableDefinition.wholeWidth`): a commit of its lines widens it so, and so
/// does a key column made for it and what `canvas draw` writes.
extension TableDefinition: ReadsWhole {
    func wholeWidth(of shape: ShapeRecord<DatabaseTable>, in context: ShapeContext) -> CGFloat? {
        Self.wholeWidth(of: shape.props)
    }
}

/// Its rows are its parts: a column each, by its name, and a rule each, by what it says, no end of a connection; and taken out by
/// their ids (`canvas draw`'s `delete "orders".id`), a column with the rules that name it.
extension TableDefinition: PartedShape {
    func parts(of shape: ShapeRecord<DatabaseTable>) -> [PartName] {
        shape.props.columns.map { column in
            PartName(id: column.id, name: column.name, kindWord: "Column",
                     lead: column.primaryKey ? .symbol(TableStyle.keySymbol) : column.unique ? .symbol(TableStyle.uniqueSymbol) : .none)
        } + shape.props.rules.map { PartName(id: $0.id, name: $0.text, kindWord: TableStyle.ruleWord, isConnectable: false) }
    }

    func removing(_ parts: Set<PartID>, from shape: ShapeRecord<DatabaseTable>) -> DatabaseTable? {
        var table = shape.props
        table.columns.removeAll { parts.contains($0.id) }
        table.rules.removeAll { parts.contains($0.id) }
        guard table.columns.count < shape.props.columns.count || table.rules.count < shape.props.rules.count else { return nil }
        TableRules.follow(shape.props.columns, columns: &table.columns, rules: &table.rules)
        derive(&table)
        return table
    }
}

/// Zoomed out: its paper, a bar a name, a bar a type and a bar a rule in one fill, a marked row's on its mark's paper.
extension TableDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<DatabaseTable>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.drawSkeleton(frame, shape[DiffProperty.self], in: context)
        let drawsRows = KitPaper.skeletonDrawsRows(context)
        guard drawsRows || MarkedShapes.has(shape.id, context.shapes) else { return }
        let columns = shape.props.columns, placed = TableRows(shape, in: context.shapes), rows = placed.rows
        guard drawsRows else {
            var papers = DiffPapers(columns, rows, context) { placed.rect(ofLine: $0, in: frame) }
            papers.add(shape.props.rules, from: columns.count, rows, context) { placed.rect(ofLine: $0, in: frame) }
            return papers.fill(in: context.cg)
        }
        var text: [CGRect] = [], fadedText: [CGRect] = [], papers = DiffPapers()
        let more = rows.more
        for line in placed.skeletonInView(in: frame, context) {
            let row = placed.own(ofLine: line, in: frame)
            if line == more?.line, let more {
                if let bar = MoreLine.bar(more.count, in: row) { text.append(bar) }
                continue
            }
            guard let index = rows.row(atLine: line) else { continue }
            let start = row.minX + KitStyle.nameInset, end = row.maxX - KitStyle.trailingInset
            if let rule = placed.rule(index).map({ shape.props.rules[$0] }) {
                papers.add(rule.diff, placed.rect(ofLine: line, in: frame))
                for said in TableRows.lines(of: rule, in: row) {
                    guard let bar = KitPaper.bar(columns: SkeletonText.columns(of: said.text, upTo: TableStyle.skeletonMostColumns), column: TableStyle.skeletonTypeColumn,
                                                 at: said.x, in: said.row, room: end - said.x) else { continue }
                    if rows.faded?.contains(rule.id) == true { fadedText.append(bar) } else { text.append(bar) }
                }
                continue
            }
            let column = columns[index]
            papers.add(column.diff, placed.rect(ofLine: line, in: frame))
            // The rows a drag takes, as bars faded where they are.
            let taken = rows.faded?.contains(column.id) == true
            let type = KitPaper.bar(columns: SkeletonText.columns(of: column.type, upTo: TableStyle.skeletonMostColumns),
                                    column: TableStyle.skeletonTypeColumn, at: end, trailing: true, in: row, room: (end - start) / 2)
            if let type {
                if taken { fadedText.append(type) } else { text.append(type) }
            }
            if let name = KitPaper.bar(columns: SkeletonText.columns(of: column.name, upTo: TableStyle.skeletonMostColumns), column: TableStyle.skeletonNameColumn,
                                       at: start, in: row, room: max(0, (type?.minX ?? end) - KitStyle.nameGap - start)) {
                if taken { fadedText.append(name) } else { text.append(name) }
            }
        }
        papers.fill(in: context.cg)
        context.fillSkeletonText(text)
        rows.fillFaded(text: fadedText, in: context) {}
    }
}

/// Edited, its name is typed in its pill (the field over the pill's row, above its paper) and its columns a line each.
extension TableDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<DatabaseTable>, context: EditContext<DatabaseTable>) -> EditingView {
        LineRowsView.make(shape, context: context, model: TableLines(table: shape.id, keys: context.service(KeyIndex.self)), title: LineTitle { title in
            TitleField(title: title, systemImage: TableStyle.symbol, tint: nil, placeholder: TableStyle.placeholder, name: TableStyle.titleFieldName)
        })
    }

    var editingStepName: String? { TableStyle.renameStep }
}

/// Where a column's row puts what it says, world units: at the right its nullable's `?`, then its type (grey text, which wins the
/// room over the name), and its name from the names' inset, cut short where it meets the type. What the render draws and what
/// Find marks.
@MainActor
struct ColumnRow {
    /// A line of text, from `x`, as wide as it may be drawn (`width`; past it, cut short).
    struct Text {
        let line: RowText.Line
        let x: CGFloat
        let width: CGFloat
    }

    let name: Text
    let type: Text?
    let null: Text?

    init(_ column: Column, in row: CGRect) {
        var end = row.maxX - KitStyle.trailingInset
        if column.nullable {
            let null = RowText.line(TableStyle.nullMark, .null)
            end -= null.width
            self.null = Text(line: null, x: end, width: null.width)
        } else {
            null = nil
        }
        let start = row.minX + KitStyle.nameInset
        let name = RowText.line(column.name, .name)
        if !column.type.isEmpty {
            let line = RowText.line(column.type, .type)
            let room = max(0, end - start - KitStyle.nameGap - name.width)
            let width = min(line.width, max(room, (end - start) / 2))
            end -= width
            type = Text(line: line, x: end, width: width)
        } else {
            type = nil
        }
        self.name = Text(line: name, x: start, width: end - KitStyle.nameGap - start)
    }
}
