import Adornments
import AppKit
import Canvas
import Draw
import Geometry
import LineRows
import Palette
import Titles
import Types

/// A class, at rest: the kit's paper, and a method a line, 24 apart: its name in code, what it takes after it in grey (a type note
/// its arguments name in the type's ink), and at the right an arrow and what it gives back, a type note's pill where it names one.
/// Where a line is longer than the class is wide, what it takes is cut first, then what it gives back goes, and its name is cut last
/// (`MethodRow`). A method marked is drawn as its mark says (`DiffStyle`). Its width is its own, its height its methods' (`LaidOutBox`); with none it is a strip under its name. Its methods
/// are its parts; its top strip is the class as a whole, where an arrow to it comes in. Edited, its name is typed in its pill and its
/// methods a line each (LineRows).
@MainActor
struct ClassDefinition {}

extension ClassDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<CodeClass>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.draw(frame, shape[DiffProperty.self], in: context)
        let methods = shape.props.methods, rows = KitRows(shape, in: context.shapes), placed = KitLines(methods, rows)
        let rowsFrame = ClassRows.rowsFrame(frame)
        let lines = placed.inView(in: rowsFrame, context)
        guard !lines.isEmpty else { return }
        let types = context.shapes.service(TypeIndex.self), more = rows.more, cg = context.cg
        for line in lines {
            let rect = placed.rect(ofLine: line, in: rowsFrame)
            if line == more?.line, let more {
                MoreLine.draw(more.count, in: rect, at: ClassStyle.inset, context)
                continue
            }
            guard let index = rows.row(atLine: line) else { rows.drawWaiting(in: rect, cg); continue }
            let method = methods[index], own = placed.own(ofLine: line, in: rowsFrame)
            rows.drawing(method.id, in: cg) {
                rows.draw(method, method.id, in: rect, own: own, from: rect.minX + ClassStyle.inset, cg) { isTyped in
                    guard !isTyped else { return [] }
                    let row = MethodRow(method, types: types, in: own)
                    row.draw(in: cg)
                    return [row.strike]
                }
            }
        }
    }

    /// Its laid-out frame, a part a method, and its top strip, which is the class as a whole: a line to it comes in there (or above or
    /// below), never beside a method it says nothing of.
    func geometry(of shape: ShapeRecord<CodeClass>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape), placed = KitLines(shape.props.methods, KitRows(shape, in: context)), rowsFrame = ClassRows.rowsFrame(frame)
        let parts = shape.props.methods.enumerated().map { placed.part($0, id: $1.id, in: rowsFrame) }
        let line = ClassRows.lineRect(in: frame)
        return ShapeGeometry(outline: frame.polygon, bounds: frame, parts: PartFrames(parts), entries: ShapeEntry.around(frame, line: line), line: line)
    }
}

/// A card (`KitCard`) whose rows are typed (`KitRowsCard`): it makes room as its methods grow, a class gaining one pushing what is
/// below it down, and a line that reads wider what is beside it right, in the same step.
extension ClassDefinition: KitRowsCard {}

/// As wide as every method reads whole at rest: a commit of its lines widens it so, and so does what `canvas draw` writes.
extension ClassDefinition: ReadsWhole {
    func wholeWidth(of shape: ShapeRecord<CodeClass>, in context: ShapeContext) -> CGFloat? {
        MethodRow.wholeWidth(of: shape.props.methods, types: context.service(TypeIndex.self))
    }
}

/// As wide as it stores, as tall as its strip and its methods.
extension ClassDefinition: LaidOutBox {
    func laidOutSize(of shape: ShapeRecord<CodeClass>, in context: ShapeContext) -> CGSize {
        let rows = KitRows(shape, in: context), placed = KitLines(shape.props.methods, rows)
        return CGSize(width: rows.width(stored: shape.frame.width), height: ClassRows.height(lines: placed.count) + placed.tall.total)
    }
}

/// Its stored height is kept in step with its methods wherever it's made from properties (`canvas draw`).
extension ClassDefinition: DerivedProps {
    func derive(_ shape: inout CodeClass) {
        shape.frame.size.height = ClassRows.height(lines: shape.methods.count) + shape.methods.reduce(0) { $0 + DiffStyle.roomUnder($1) }
    }
}

/// Its methods are its parts, each by its name: one stands alone (a pill on another board is for the method, a plain arrow ends at
/// it) and is read with its class away from it (`RefundsService.create`); taken out by their ids (`canvas draw`'s `delete`).
extension ClassDefinition: PartedShape {
    func parts(of shape: ShapeRecord<CodeClass>) -> [PartName] {
        shape.props.methods.map { PartName(id: $0.id, name: $0.name, kindWord: ClassStyle.methodWord, standsAlone: true, isReadWithShape: true) }
    }

    func removing(_ parts: Set<PartID>, from shape: ShapeRecord<CodeClass>) -> CodeClass? {
        var left = shape.props
        left.methods.removeAll { parts.contains($0.id) }
        guard left.methods.count < shape.props.methods.count else { return nil }
        derive(&left)
        return left
    }
}

/// Zoomed out: its paper, and a bar a method (its name and what it takes), with one at the right for what it gives back, in the
/// type's color where it names one, a marked one's on its mark's paper; a row under three view points, the paper alone.
extension ClassDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<CodeClass>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        KitPaper.drawSkeleton(frame, shape[DiffProperty.self], in: context)
        let drawsRows = KitPaper.skeletonDrawsRows(context)
        guard drawsRows || MarkedShapes.has(shape.id, context.shapes) else { return }
        let methods = shape.props.methods, rows = KitRows(shape, in: context.shapes), more = rows.more, placed = KitLines(methods, rows)
        let rowsFrame = ClassRows.rowsFrame(frame)
        guard drawsRows else { return DiffPapers(methods, rows, context) { placed.rect(ofLine: $0, in: rowsFrame) }.fill(in: context.cg) }
        var bars: [CGRect] = [], faded: [CGRect] = [], papers = DiffPapers()
        for line in placed.skeletonInView(in: rowsFrame, context) {
            let rect = placed.own(ofLine: line, in: rowsFrame)
            if line == more?.line, let more {
                if let bar = MoreLine.bar(more.count, in: rect, at: ClassStyle.inset) { bars.append(bar) }
                continue
            }
            guard let index = rows.row(atLine: line) else { continue }
            papers.add(methods[index].diff, placed.rect(ofLine: line, in: rowsFrame))
            let drawn = MethodRow.bars(of: methods[index], in: rect)
            if rows.faded?.contains(methods[index].id) == true { faded += drawn } else { bars += drawn }
        }
        papers.fill(in: context.cg)
        context.fillSkeletonText(bars)
        rows.fillFaded(text: faded, in: context) {}
    }
}

/// Edited, its name is typed in its pill, and its methods a line each.
extension ClassDefinition: Editable {
    func makeEditingView(for shape: ShapeRecord<CodeClass>, context: EditContext<CodeClass>) -> EditingView {
        LineRowsView.make(shape, context: context, model: ClassLines(), title: LineTitle { title in
            TitleField(title: title, systemImage: ClassStyle.symbol, tint: nil, placeholder: ClassStyle.placeholder, name: ClassStyle.titleFieldName)
        })
    }

    var editingStepName: String? { ClassStyle.renameStep }
}

/// Where a class's lines are, world units: the strip at its top, then its methods, 24 apart.
@MainActor
enum ClassRows {
    /// The strip that is the class as a whole, where a line to it comes in: all of a class with no methods, at its middle.
    static func lineRect(in frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height > ClassStyle.bareHeight ? ClassStyle.line : frame.height)
    }

    /// The paper the methods are on: below the band.
    static func rowsFrame(_ frame: CGRect) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY + ClassStyle.band, width: frame.width, height: max(0, frame.height - ClassStyle.band))
    }

    /// Line `line`'s rect on paper at `frame`, every line as tall.
    static func rowRect(_ line: Int, in frame: CGRect) -> CGRect { KitStyle.rowRect(line, in: rowsFrame(frame)) }

    /// How tall a class of `lines` lines is.
    static func height(lines: Int) -> CGFloat { lines > 0 ? ClassStyle.band + KitStyle.height(rows: lines) : ClassStyle.bareHeight }
}

/// One method's row laid out, world units: its name, what it takes, the words after it, and at the right what it gives back.
@MainActor
struct MethodRow {
    /// A run of the row and where it starts; `room` is what it's drawn in, less than its width where it's cut short.
    struct Run {
        let line: RowText.Line
        let x: CGFloat
        let room: CGFloat
    }

    let name: Run
    /// What it takes and the words after it, a run each, in grey but for a type that's a note's.
    private(set) var after: [Run] = []
    private(set) var arrow: Run?
    /// What it gives back: a type note's pill, or its words.
    private(set) var pill: (label: AdornmentLabel, rect: CGRect)?
    private(set) var returns: Run?
    let middle: CGFloat

    init(_ method: ClassMethod, types: TypeIndex?, in rect: CGRect) {
        let start = rect.minX + ClassStyle.inset, end = rect.maxX - KitStyle.trailingInset
        middle = rect.midY
        let name = RowText.line(method.name, .code), runs = Self.words(of: method, types: types).map { RowText.line($0.text, $0.role) }
        let given = Self.given(method, types: types)
        // What it gives back shows while the name has its room beside it; what it takes has what's left.
        let shows = given.width > 0 && name.width + ClassStyle.gap + given.width <= end - start
        let right = shows ? end - given.width : end
        self.name = Run(line: name, x: start, room: end - start)
        let room = right - (shows ? ClassStyle.gap : 0) - start - name.width
        var x = start + name.width
        for (line, room) in zip(runs, RowText.rooms(of: runs.map(\.width), in: max(0, room), ellipsis: RowText.line("…", .faintCode).width)) {
            after.append(Run(line: line, x: x, room: room))
            x += line.width
        }
        guard shows else { return }
        let arrow = RowText.line(MethodGrammar.arrow, .faintCode)
        self.arrow = Run(line: arrow, x: right, room: arrow.width)
        let at = right + arrow.width + ClassStyle.arrowGap
        if let label = given.pill {
            let size = label.contentSize
            pill = (label, CGRect(x: at, y: middle - size.height / 2, width: size.width, height: size.height))
        } else if let words = given.words {
            returns = Run(line: words, x: at, room: words.width)
        }
    }

    /// What a removed method has a line through: its name and what it takes, as far as they're drawn.
    var strike: RowStrike {
        let last = after.last ?? name
        return RowStrike(x: name.x, width: last.x + min(last.room, last.line.width) - name.x, middle: middle)
    }

    func draw(in cg: CGContext) {
        func draw(_ run: Run) { RowText.draw(run.line, at: run.x, middle: middle, room: run.room, in: cg) }
        draw(name)
        after.forEach(draw)
        arrow.map(draw)
        returns.map(draw)
        if let pill { pill.label.draw(at: pill.rect.origin, in: cg) }
    }

    /// What follows the name, side by side: its brackets and what's in them, a type that's a note's in the type's ink, then the words
    /// nothing reads.
    static func words(of method: ClassMethod, types: TypeIndex?) -> [(text: String, role: RowText.Role)] {
        var runs: [(text: String, role: RowText.Role)] = [], grey = ""
        func flush() {
            if !grey.isEmpty { runs.append((grey, .faintCode)) }
            grey = ""
        }
        if let arguments = method.arguments {
            grey = "("
            for (index, argument) in arguments.enumerated() {
                if index > 0 { grey += ", " }
                grey += argument.name
                guard let type = argument.type, !type.words.isEmpty else { continue }
                grey += ": "
                guard let types, let note = RowTypes.resolved(type, types: types), types.isType(note) else { grey += type.words; continue }
                let words = RowTypes.printed(type, types: types) as NSString, name = RowTypes.name(in: words as String)
                grey += words.substring(to: name.location)
                flush()
                runs.append((words.substring(with: name), .coloredCode(RowTypes.inkHex(of: note, in: types))))
                grey = words.substring(from: NSMaxRange(name))
            }
            grey += ")"
        }
        if !method.unread.isEmpty { grey += " " + method.unread }
        flush()
        return runs
    }

    /// What it gives back, with its arrow, as wide as it's drawn: nothing where it says nothing.
    private static func given(_ method: ClassMethod, types: TypeIndex?) -> (width: CGFloat, pill: AdornmentLabel?, words: RowText.Line?) {
        guard let type = method.returns, !type.words.isEmpty else { return (0, nil, nil) }
        let lead = RowText.line(MethodGrammar.arrow, .faintCode).width + ClassStyle.arrowGap
        if let types, let note = RowTypes.resolved(type, types: types), types.isType(note) {
            let label = RowTypes.pill(type, types: types)
            return (lead + label.contentSize.width, label, nil)
        }
        let words = RowText.line(type.words, .faintCode)
        return (lead + words.width, nil, words)
    }

    /// The most that what it gives back takes: its words, or the pill they are in once a type is called so, which may come after them.
    private static func mostGiven(_ method: ClassMethod, types: TypeIndex?) -> CGFloat {
        let given = given(method, types: types)
        guard let words = given.words, let type = method.returns else { return given.width }
        return max(given.width, given.width - words.width + RowTypes.pill(type, types: types).contentSize.width)
    }

    /// How wide a class is drawn for each of `methods` to read whole: never narrower than a new class nor wider than
    /// `ClassStyle.mostWholeWidth`, but as wide as its longest name needs whatever that is.
    static func wholeWidth(of methods: [ClassMethod], types: TypeIndex?) -> CGFloat {
        var widest = ClassStyle.width, longest: CGFloat = 0
        let sides = ClassStyle.inset + KitStyle.trailingInset
        for method in methods {
            let name = RowText.line(method.name, .code).width, given = mostGiven(method, types: types)
            longest = max(longest, sides + name)
            widest = max(widest, sides + name + words(of: method, types: types).reduce(0) { $0 + RowText.line($1.text, $1.role).width } + (given > 0 ? ClassStyle.gap + given : 0),
                         sides + DiffStyle.wasWidth(method))
        }
        return max(min(widest.rounded(.up), ClassStyle.mostWholeWidth), longest.rounded(.up))
    }

    /// Zoomed out: a bar for its name and what it takes, and one at the right for what it gives back, where both have room.
    static func bars(of method: ClassMethod, in rect: CGRect) -> [CGRect] {
        let start = rect.minX + ClassStyle.inset, end = rect.maxX - KitStyle.trailingInset
        let given = method.returns.flatMap { type in
            KitPaper.bar(columns: SkeletonText.columns(of: type.words, upTo: KitStyle.skeletonMostColumns), column: ClassStyle.skeletonColumn, at: end, trailing: true, in: rect,
                         room: (end - start) / 2)
        }
        let columns = SkeletonText.columns(of: method.name, upTo: KitStyle.skeletonMostColumns) + (method.arguments ?? []).reduce(method.arguments == nil ? 0 : 2) {
            min($0 + SkeletonText.columns(of: $1.name, upTo: KitStyle.skeletonMostColumns) + 2, KitStyle.skeletonMostColumns)
        }
        let said = KitPaper.bar(columns: columns, column: ClassStyle.skeletonColumn, at: start, in: rect, room: (given?.minX ?? end + ClassStyle.gap) - ClassStyle.gap - start)
        return [said, given].compactMap { $0 }
    }
}
