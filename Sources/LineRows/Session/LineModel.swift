import AppKit
import Canvas
import Selection

// What a kind gives to have its rows written as lines: its rows in order (each a part of its shape, by its `PartID`), a
// grammar a role, where each line is drawn, how a change is written (the props and whatever goes with them, in one
// transaction) and what a change is called, which names its step ("Rename Column" exactly when only the name changed).

/// A change to a kind's rows, as a commit makes it.
public enum LineChange<Row> {
    /// Rows put in at an index: one typed ("Add Column"), or a block pasted ("Paste Columns").
    case add([Row], at: Int)
    /// A row written over: what it was, what it is ("Rename Column" when only its name changed, else "Change Column").
    case change(from: Row, to: Row)
    /// Rows taken out ("Delete Column").
    case delete([Row])
    /// A row moved to another index in its shape ("Move Column").
    case move(Row, to: Int)
}

/// A kind written as lines: its rows, their grammars and their look, and how a change is written and named.
@MainActor
public protocol LineModel {
    associatedtype Props: ShapeProps
    associatedtype Row: Equatable
    /// What its rows are called.
    var noun: LineNoun { get }
    /// How its lines look while they're typed.
    var style: LineStyle { get }
    /// Its rows, in order.
    func rows(of props: Props) -> [Row]
    /// `props` holding `rows`, in that order.
    func setRows(_ rows: [Row], in props: inout Props)
    /// A row's id, its shape's own.
    func id(of row: Row) -> PartID
    /// What kind of row it is.
    func role(of row: Row) -> LineRole
    /// What kind of row a new line at `index` is.
    func roleOfNewRow(at index: Int, in props: Props) -> LineRole
    /// The grammar rows of a role are written in.
    func grammar(for role: LineRole) -> any LineGrammar<Row>
    /// Line `line` of a shape laid out at `frame` (world units): the rows' rects as the kind draws them, the waiting line
    /// one of them.
    func lineRect(_ line: Int, in frame: CGRect) -> CGRect
    /// A row read from its line joined onto the row it was: what the line doesn't say (a card's fields) kept. By default
    /// the row read.
    func merged(_ read: Row, onto held: Row) -> Row
    /// The same for a line typed in `context`, where what a row's words stand for is known, so a line can be told to say what it did
    /// though a name in it is called something else now. By default `merged(_:onto:)`.
    func merged(_ read: Row, onto held: Row, in context: LineContext) -> Row
    /// Writes `changes` to shape `id` in `transaction`: its props and whatever goes with them. By default the rows set
    /// in order and each row taken out handed to the core (`removeParts`), so nothing stays bound to it (`applyPlainly`, what a kind
    /// that has more to say of a change goes on to). False writes nothing and the shape shakes.
    func apply(_ changes: [LineChange<Row>], to id: ShapeID, in transaction: inout Transaction) -> Bool
    /// What a change is called, as its step is.
    func stepName(of change: LineChange<Row>) -> String
    /// The rows a fold to its marks keeps (⌃⌘↑: a table's keys and unique columns), as `reading` lays the shape out. By
    /// default none, so a fold keeps the first two rows.
    func marked(_ shape: ShapeRecord<Props>, in reading: LayoutReading) -> Set<PartID>
    /// Whether a row heads the rows after it, up to the next that does (a path prefix's header): a fold can close it. By
    /// default none does.
    func isHeader(_ row: Row) -> Bool
    /// The second block of its rows, for a kind whose rows are of two sorts (a table's rules, under its columns): what they're called
    /// and the gap before them. Nil, by default, for rows of one sort. A new line opens by itself under the first block's last row, and
    /// the changes keep the blocks apart (`applyingPlainly`, `reordering`): a row put in or dropped in the other's goes to the nearest
    /// place in its own. One typed above the second goes last of it.
    var secondBlock: LineSecondBlock? { get }
    /// Whether a row is of the second block. By default none is.
    func isInSecondBlock(_ row: Row) -> Bool
    /// A row's words, where they go over onto more lines once they're wider than the shape is, so the row is as tall as its lines, at
    /// rest and while it's typed in (a table's rule). Nil, by default, for a row of one line.
    func wrapped(_ row: Row) -> WrappedWords?
    /// The room the kind draws in under a row's own line, world units (what a row said before it was changed): the row is as tall as
    /// both, its words typed in its own line and a connection to it come in there. 0 by default.
    func roomUnder(_ row: Row) -> CGFloat
    /// Whether a row shows through every fold, in its place, as a hit of Find's does (one that is about to change). By default none does.
    func staysShown(_ row: Row) -> Bool
    /// Whether row `index` of `rows`, folded away, shows while Find is open for hits at `ranges` of its found text (UTF-16): by
    /// default for any. An API's endpoint doesn't for hits only in its group's prefix, which are drawn on the group's header.
    func peeks(_ row: Row, at index: Int, of rows: [Row], hitAt ranges: [Range<Int>]) -> Bool
    /// The widest the shape is laid out while a line typed in it is wider than it is (world units), past which the line
    /// slides in its field; nil, by default, for no limit.
    var widestLine: CGFloat? { get }
    /// A row's card, ⌘↓ in its line: what more it holds than the line says (a column's on delete), a line each. Nil, by
    /// default, for a row with nothing more (a table's rule): ⌘↓ does nothing there.
    func card(of row: Row, in context: LineContext) -> LineCard<Row>?
    /// `row` under another id: a row moved into a shape that already holds its id.
    func renaming(_ row: Row, to id: PartID) -> Row
    /// The props of a new shape holding `rows` taken out of `shape` (⌘X then ⌘V on the board, the take-out in the selection's
    /// menu): by default the shape's own props holding only them, so a new shape of its kind, untitled. A table's has its
    /// `id uuid pk` first.
    func takeOut(_ rows: [Row], from shape: ShapeRecord<Props>) -> Props
    /// Whether `rows` may stand in a shape of their own. By default any may; a table's rules alone may not: they're of their table's
    /// columns, so nothing offers their take-out and one dropped on the board lands nowhere.
    func takesOut(_ rows: [Row]) -> Bool
    /// `rows` with only those `wanted` names left: what moves, or is copied, as a shape of its own (a copy's, a cut's, a drag's, a
    /// take-out's rows, each saying what it said where it was). By default the rest taken out as `applying` takes rows out (an API's
    /// endpoints keep their full paths); a kind where taking a row out takes others says which go along.
    func carrying(_ wanted: Set<PartID>, from rows: [Row]) -> [Row]
    /// Whether a shape taken out has its name typed at once (T5: "Name it addresses"). False by default; never for a take-out of
    /// another kind (`takeOutShape`), which its kind names.
    var takeOutEditsTitle: Bool { get }
    /// The shape `rows` taken out of `shape` make where it is of another kind than this one (one endpoint taken out of an API is
    /// an endpoint of its own, under the row's id): a record of its own, under a new id. Nil, by default, for `takeOut`'s, a shape
    /// of this kind.
    func takeOutShape(_ rows: [Row], from shape: ShapeRecord<Props>) -> AnyShapeRecord?
    /// What taking `rows` out is called, where the kind names it ("Take Out Endpoint"); nil, by default, for the noun's ("Move
    /// Columns to New Table").
    func takeOutStep(of rows: [Row]) -> String?
    /// Whether a shape of the kind is its rows, one row standing alone (an endpoint taken out of its API): it takes no rows, has
    /// no take-out, and goes when the last of its rows goes, moved into another shape, cut or deleted. False by default.
    var goesWithItsRows: Bool { get }
    /// Whether its shapes take rows of `kind`, besides their own kind's (an API takes an endpoint's row, dropped on it or pasted in
    /// it): false by default.
    func takesRows(of kind: ShapeKind) -> Bool
    /// The rows of `record`, a shape of a kind its shapes take (`takesRows(of:)`), as rows of this kind: what's put in when they
    /// land. Nil, by default.
    func rows(taken record: AnyShapeRecord) -> [Row]?
    /// What a click on row `index`'s lead does besides what a click on the row does (an endpoint's method chip: its method menu,
    /// the method it has checked), with what VoiceOver calls it ("Method, PATCH"), which Space on the row selected does too. Nil, by
    /// default, for none: a click goes a level at a time, as on the row.
    func leadAction(of row: Row, at index: Int, among rows: [Row], in context: LineContext) -> LineLeadAction?
    /// Whether the row with the caret shows a "›" at its right that a click opens its card by (an endpoint's, E3 panel 1);
    /// false by default (a column's card is ⌘↓'s alone, as the frames draw a table).
    var showsCardChevron: Bool { get }
    /// The line every shape of the kind has above its rows, never a row (an API's server, `LineFixedLine`): a stop after the
    /// title, typed as a row's line is in a grammar of its own and written as its stop is left. Nil, by default, for none.
    var fixedLine: LineFixedLine<Props>? { get }
    /// What a full page of a shape has over its rows (`fullPage()`), a line each of the shape's own: by default its fixed line. Nil for
    /// a kind with none.
    func pageLines(in context: LineContext) -> LinePageLines<Props>?
    /// The line a full page heads a row by, over its card's lines: by default the row's line, whole. A kind whose card says what's in its
    /// line too (an endpoint's body) heads it with less.
    func pageHeading(of row: Row, in context: LineContext) -> LineCardLine<Row>
    /// A row typed on a full page, which writes each one whole, as it's kept and where: at `index`, where it was typed or is (an
    /// endpoint's path without its header's prefix), or, where it doesn't belong there (a path not under that prefix), at its index among
    /// the others. By default the same, there.
    func placed(_ row: Row, at index: Int, in props: Props) -> (row: Row, index: Int)
    /// Whether a connection to the shape as a whole comes in at a line it has of its own (`ShapeGeometry.line`), never at a row: by
    /// default where it has a fixed line. A class's is the strip above its methods.
    var hasOwnLine: Bool { get }
    /// What a shape with no rows yet says where its first will be, faint and slanted, while it's edited: what goes there ("method",
    /// `GET /orders`), from the moment it lands with the caret in its name, gone at the first letter typed there. Nil, by default,
    /// for a kind that starts with a row, or says enough without it.
    var firstRowPlaceholder: String? { get }
    /// How far in from the line's text inset the text of the row at `index` of `rows` starts (a header's members are
    /// indented under it); `isNew` for a new line put in at `index` (the waiting line). 0 by default.
    func indent(at index: Int, of rows: [Row], isNew: Bool) -> CGFloat
    /// One change made to `rows`, as `apply` makes each: false refuses it (nothing is written, the shape shakes). By default
    /// a row put in, written over, taken out or moved plainly; a kind whose rows mean something by their neighbors (an API's
    /// path prefixes: a row's full path is its header's and its own) overrides it, so what a change leaves under another
    /// neighbor still says what it did. A row put in may come out as no row of its own (a table's `unique (email)` is the column's own
    /// mark): the line it was typed on is empty again.
    func applying(_ change: LineChange<Row>, to rows: inout [Row]) -> Bool
    /// The changes that put the pasted rows `made` in, the block wanted at `index` of `rows`: by default the block itself, there.
    /// A kind whose rows say where they go (a full path under its header) places each where it belongs.
    func placing(pasted made: [Row], at index: Int, among rows: [Row]) -> [LineChange<Row>]
    /// The same for rows read from a block of lines pasted as text, whose lines may say what becomes of rows the shape has already (a
    /// diff's do). By default they're rows pasted.
    func placing(read made: [Row], at index: Int, among rows: [Row]) -> [LineChange<Row>]
    /// What VoiceOver calls the row at `index` of `rows`: by default "Column 2 of 5", the noun and its place.
    func accessibleLabel(of row: Row, at index: Int, among rows: [Row]) -> String
    /// `rows` with those `moved` names taken out and put back as one block at `index` among the rest, in their order: what ⌥↑
    /// ⌥↓ on rows selected as items and a drag within the shape write (a header moved comes with the rows it heads, in `moved`
    /// already). By default the block there, plainly; a kind whose rows mean something by their neighbors keeps what they mean,
    /// as `applying` does for one row (an API: an endpoint that leaves every group takes its prefix along, one moved under
    /// another header keeps its own path, and those a header lands among or leaves keep their full paths).
    func reordering(_ moved: Set<PartID>, to index: Int, in rows: [Row]) -> [Row]
    /// What headers alone are called, in the steps of moving, cutting or taking them out and in a menu (an API's "path prefix": "Move
    /// Path Prefix"). Nil, by default, for the kind's noun.
    var headerNoun: LineNoun? { get }
    /// Where the lead of row `index` of `rows` is drawn, world units, its line at `line` (a column's key mark, an endpoint's
    /// method chip): a press there drags the row at once, selected or not, and a click selects it as a click on the shape
    /// would. Nil, by default, for none.
    func lead(of row: Row, at index: Int, among rows: [Row], line: CGRect, in context: LineContext) -> CGRect?
    /// What else of the file the name of a shape that had none says, as it's typed, a letter at a time (`now`, after `was`), in the write
    /// that says it: a table's, in the columns made to key to it before it was called anything. Nothing, by default.
    func firstNamed(_ id: ShapeID, _ now: String?, after was: String?, in transaction: inout Transaction, _ editor: CanvasEditor)
}

extension LineModel {
    public func firstNamed(_ id: ShapeID, _ now: String?, after was: String?, in transaction: inout Transaction, _ editor: CanvasEditor) {}
    public func merged(_ read: Row, onto held: Row) -> Row { read }
    public func merged(_ read: Row, onto held: Row, in context: LineContext) -> Row { merged(read, onto: held) }
    public func marked(_ shape: ShapeRecord<Props>, in reading: LayoutReading) -> Set<PartID> { [] }
    public func isHeader(_ row: Row) -> Bool { false }
    public var secondBlock: LineSecondBlock? { nil }
    public func isInSecondBlock(_ row: Row) -> Bool { false }
    public func wrapped(_ row: Row) -> WrappedWords? { nil }
    public func roomUnder(_ row: Row) -> CGFloat { 0 }
    public func staysShown(_ row: Row) -> Bool { false }
    public func peeks(_ row: Row, at index: Int, of rows: [Row], hitAt ranges: [Range<Int>]) -> Bool { true }
    public var widestLine: CGFloat? { nil }

    public func card(of row: Row, in context: LineContext) -> LineCard<Row>? { nil }
    public func takeOut(_ rows: [Row], from shape: ShapeRecord<Props>) -> Props {
        var props = shape.props
        setRows(rows, in: &props)
        return props
    }
    public func takesOut(_ rows: [Row]) -> Bool { true }
    public func carrying(_ wanted: Set<PartID>, from rows: [Row]) -> [Row] {
        removing(Set(rows.map(id(of:)).filter { !wanted.contains($0) }), from: rows)
    }
    public var takeOutEditsTitle: Bool { false }
    public func takeOutShape(_ rows: [Row], from shape: ShapeRecord<Props>) -> AnyShapeRecord? { nil }
    public func takeOutStep(of rows: [Row]) -> String? { nil }
    public var goesWithItsRows: Bool { false }
    public func takesRows(of kind: ShapeKind) -> Bool { false }
    public func rows(taken record: AnyShapeRecord) -> [Row]? { nil }
    public func leadAction(of row: Row, at index: Int, among rows: [Row], in context: LineContext) -> LineLeadAction? { nil }
    public var headerNoun: LineNoun? { nil }
    public var showsCardChevron: Bool { false }
    public var fixedLine: LineFixedLine<Props>? { nil }
    public var hasOwnLine: Bool { fixedLine != nil }
    public func pageLines(in context: LineContext) -> LinePageLines<Props>? {
        fixedLine.map { LinePageLines([$0.asCardLine], stepName: $0.stepName) }
    }
    public func pageHeading(of row: Row, in context: LineContext) -> LineCardLine<Row> { wholeLine(of: row) }
    public func placed(_ row: Row, at index: Int, in props: Props) -> (row: Row, index: Int) { (row, index) }
    public var firstRowPlaceholder: String? { nil }
    public func indent(at index: Int, of rows: [Row], isNew: Bool) -> CGFloat { 0 }
    public func placing(pasted made: [Row], at index: Int, among rows: [Row]) -> [LineChange<Row>] { [.add(made, at: index)] }
    public func placing(read made: [Row], at index: Int, among rows: [Row]) -> [LineChange<Row>] { placing(pasted: made, at: index, among: rows) }
    public func accessibleLabel(of row: Row, at index: Int, among rows: [Row]) -> String {
        // Counted in its own block: "Column 2 of 5", "Rule 1 of 2".
        let start = secondStart(of: rows) ?? rows.count
        return index < start ? "\(noun.title) \(index + 1) of \(start)" : "\(noun(of: [row]).title) \(index - start + 1) of \(rows.count - start)"
    }
    public func lead(of row: Row, at index: Int, among rows: [Row], line: CGRect, in context: LineContext) -> CGRect? { nil }

    public func reordering(_ moved: Set<PartID>, to index: Int, in rows: [Row]) -> [Row] {
        var rest = rows.filter { !moved.contains(id(of: $0)) }
        rest.insert(contentsOf: rows.filter { moved.contains(id(of: $0)) }, at: min(max(0, index), rest.count))
        return inBlocks(rest)
    }

    /// `rows` with the second block's after the others, each block in its order; those of it named in `strays` last.
    private func inBlocks(_ rows: [Row], strays: Set<PartID> = []) -> [Row] {
        guard secondBlock != nil else { return rows }
        let second = rows.filter(isInSecondBlock)
        guard !second.isEmpty else { return rows }
        return rows.filter { !isInSecondBlock($0) } + second.filter { !strays.contains(id(of: $0)) } + second.filter { strays.contains(id(of: $0)) }
    }

    /// Where the second block starts among `rows`: the index of its first row; nil where it has none.
    func secondStart(of rows: [Row]) -> Int? { secondBlock == nil ? nil : rows.firstIndex(where: isInSecondBlock) }

    /// Where a new line opens by itself among `rows`: last, under the first block's last row where there's a second.
    func newLine(among rows: [Row]) -> Int { secondStart(of: rows) ?? rows.count }

    /// What a fold, and what names rows, knows of one.
    func foldRow(_ row: Row) -> FoldRow {
        FoldRow(id: id(of: row), isHeader: isHeader(row), isSecond: isInSecondBlock(row), wrapped: wrapped(row), roomUnder: roomUnder(row), staysShown: staysShown(row))
    }

    /// A row's line as a card's: read, printed and offered in as it is on the board, and joined onto the row as a typed line is.
    private func wholeLine(of row: Row) -> LineCardLine<Row> { wholeLine(in: grammar(for: role(of: row)), called: noun(of: [row]).singular) }

    private func wholeLine(in grammar: some LineGrammar<Row>, called name: String) -> LineCardLine<Row> {
        .field(name, grammar: grammar, get: { row, _ in row }, set: { row, read, context in if let read { row = merged(read, onto: row, in: context) } })
    }

    /// What some of its rows are called (`LineNoun.naming`).
    func noun(of rows: some Sequence<Row>) -> LineNoun { LineNoun.naming(rows.map(foldRow), noun, header: headerNoun, second: secondBlock) }

    /// Where the lines of a shape holding `rows` are, laid out at `frame` with every row shown, the waiting line one of them where it
    /// takes room (`waiting`), and the line being typed in, where there is one, as much taller than one as what's typed on it makes it
    /// (`typed`), whatever its row says in the file.
    func places(of rows: [Row], waiting: Int?, typed: (line: Int, extra: CGFloat)? = nil, in frame: CGRect) -> LinePlaces {
        var gap: (line: Int, height: CGFloat)?
        if let second = secondBlock, let line = LineBlocks.gapLine(before: secondStart(of: rows), shown: nil, waiting: waiting) { gap = (line, second.gap) }
        var tall: [(line: Int, extra: CGFloat)] = [], under: [(line: Int, room: CGFloat)] = []
        for (index, row) in rows.enumerated() {
            let line = LineRowsLayout.line(of: index, waiting: waiting), room = roomUnder(row)
            if line != typed?.line, let wrapped = wrapped(row) { tall.append((line, wrapped.extra(in: frame.width))) }
            if room > 0 { under.append((line, room)) }
        }
        if let typed { tall.append(typed) }
        return LinePlaces(even: { self.lineRect($0, in: $1) }, frame: frame, gap: gap, tall: TallLines(tall, under: under))
    }

    /// `rows` with `gone` taken out as `applying` takes rows out (an API's endpoints keeping their full paths): what's left of a
    /// shape whose rows move away, and, by default, the rest taken out, what moves (`carrying`).
    func removing(_ gone: Set<PartID>, from rows: [Row]) -> [Row] {
        let taken = rows.filter { gone.contains(id(of: $0)) }
        guard !taken.isEmpty else { return rows }
        var left = rows
        guard applying(.delete(taken), to: &left) else { return rows.filter { !gone.contains(id(of: $0)) } }
        return left
    }

    /// `rows` with `added` put in, the block wanted at `index`, as a paste puts rows in (`placing`, then `applying`): nil where the
    /// kind refuses a change.
    func inserting(_ added: [Row], at index: Int, into rows: [Row]) -> [Row]? {
        var held = rows
        for change in placing(pasted: added, at: min(max(0, index), rows.count), among: rows) {
            guard applying(change, to: &held) else { return nil }
        }
        return held
    }

    public func applying(_ change: LineChange<Row>, to rows: inout [Row]) -> Bool { applyingPlainly(change, to: &rows) }

    /// A change made plainly, the blocks kept apart: what a kind whose rows mean more starts from.
    public func applyingPlainly(_ change: LineChange<Row>, to rows: inout [Row]) -> Bool {
        // A row turned into one of the second block, above it: it goes last there, as one typed does.
        var strays: Set<PartID> = []
        switch change {
        case .add(let added, let index):
            rows.insert(contentsOf: added, at: min(max(0, index), rows.count))
        case .change(let from, let to):
            guard let at = rows.firstIndex(where: { self.id(of: $0) == self.id(of: from) }) else { return false }
            if !isInSecondBlock(rows[at]) { strays = [self.id(of: to)] }
            rows[at] = to
        case .delete(let gone):
            let ids = Set(gone.map(self.id(of:)))
            rows.removeAll { ids.contains(self.id(of: $0)) }
        case .move(let row, let index):
            guard let at = rows.firstIndex(where: { self.id(of: $0) == self.id(of: row) }) else { return false }
            let moved = rows.remove(at: at)
            rows.insert(moved, at: min(max(0, index), rows.count))
        }
        rows = inBlocks(rows, strays: strays)
        return true
    }

    public func apply(_ changes: [LineChange<Row>], to id: ShapeID, in transaction: inout Transaction) -> Bool { applyPlainly(changes, to: id, in: &transaction) }

    /// `changes` written as they are, the rows set in order (`applying`) and each taken out handed to the core.
    public func applyPlainly(_ changes: [LineChange<Row>], to id: ShapeID, in transaction: inout Transaction) -> Bool {
        guard let record = transaction.document[id]?.typed(as: Props.self) else { return false }
        var rows = rows(of: record.props)
        let held = rows.map(self.id(of:))
        for change in changes { guard applying(change, to: &rows) else { return false } }
        // Those taken out, and those that went with them.
        let removed = Set(held).subtracting(rows.map(self.id(of:)))
        // A shape that is its rows goes with the last of them, and what's bound to it with it, as a delete of it takes it.
        if goesWithItsRows, rows.isEmpty {
            guard !transaction.isReadOnly(AnyShapeRecord(record)) else { return false }
            transaction.delete([id])
            return true
        }
        var refused = false
        transaction.update(id, as: Props.self) { setRows(rows, in: &$0.props) }
        if transaction.document[id]?.typed(as: Props.self).map({ self.rows(of: $0.props) != rows }) ?? true { refused = true }
        guard !refused else { return false }
        transaction.removeParts(Set(removed.map { PartAddress(id, part: $0) }))
        return true
    }

    /// The step of `changes`, named by the first, and by what a delete took along, counted even for one ("Delete Column
    /// and 1 Arrow": the row is the step's noun, what went is how many), `went` the rows among it (a table's rules, "Delete
    /// Column and 1 Rule").
    func stepName(of changes: [LineChange<Row>], rows went: [Row] = [], along: [KindCount], in registry: Registry) -> String {
        RowSteps.counted(changes.first.map(stepName(of:)) ?? noun.title, rows: (noun(of: went), went.count), along: along, in: registry)
    }

    /// A record's rows; none for one that's gone.
    private func rows(of record: AnyShapeRecord?) -> [Row] { record?.typed(as: Props.self).map { rows(of: $0.props) } ?? [] }

    /// The rows of `held` that `changes`, written, took out though none of them names them. None for a step that only puts rows in or
    /// moves them: one that's a row no more then is said by another (a table's `unique (code)`, once there's a `code`).
    private func wentAlong(_ changes: [LineChange<Row>], from held: [Row], to left: [Row]) -> [Row] {
        let takes = changes.contains { change in
            switch change {
            case .change, .delete: true
            case .add, .move: false
            }
        }
        guard takes else { return [] }
        var said = Set(left.map(id(of:)))
        for change in changes {
            switch change {
            case .change(let from, _): said.insert(id(of: from))
            case .delete(let gone): said.formUnion(gone.map(id(of:)))
            case .add, .move: break
            }
        }
        return held.filter { !said.contains(id(of: $0)) }
    }

    /// One step of `changes` to shape `id`, named as `stepName(of:along:in:)` names it (by `naming` where the changes are how a
    /// kind placed one, a paste placed under its headers), and heard by VoiceOver: what a row's line, a row's card and rows
    /// selected on the canvas write, and what a kind's other writers (a menu's change of a row) go through as well, so the shape is
    /// widened to read whole, room made beside it, the step named and VoiceOver told, as a typed line's commit does. A refusal (a locked
    /// shape) writes nothing and shakes it.
    @discardableResult
    public func write(_ changes: [LineChange<Row>], to id: ShapeID, in editor: CanvasEditor, coalescing key: AnyHashable? = nil,
               named naming: LineChange<Row>? = nil) -> Bool {
        var name = ""
        let registry = editor.registry
        let written: Bool? = editor.transactWhole(nil, coalescing: key, shaking: [id]) { transaction in
            let held = rows(of: transaction.document[id])
            guard apply(changes, to: id, in: &transaction) else { throw Transaction.Refused([id]) }
            // As wide as its rows read whole at rest (the kind's `ReadsWhole`), in the same step, and room made beside it for what it says.
            let current = transaction.document[id]?.box?.width ?? 0
            transaction.widenToReadWhole(id) { _ in widestLine.map { max($0, current) } ?? .infinity }
            name = stepName(of: naming.map { [$0] } ?? changes, rows: wentAlong(changes, from: held, to: rows(of: transaction.document[id])),
                            along: transaction.deletedAlong, in: registry)
            transaction.stepName = name
            return true
        }
        guard written == true else { return false }
        editor.announce(name)
        return true
    }
}

/// A kind's fixed first line (an API's server, `host[/path] [bearer]`): above its rows, never a row, always there, so nothing
/// adds or takes it out. Typed as a row's line is, in a grammar of its own (looks, offers, `->` as `→`), with a faint
/// placeholder while it's empty; a stop after the title (↑ from the first row comes to it, Return goes on to the waiting line);
/// written as its stop is left, if it changed, one step the kind names ("Change Server"). The kind draws it at rest and leaves
/// it to the field while it has the caret (`LineRowsLayout.fixed`).
@MainActor
public struct LineFixedLine<Props: ShapeProps> {
    /// What VoiceOver calls it: "Server".
    public let name: String
    /// What it shows, faint, while it's empty: "server".
    public let placeholder: String
    /// Its step: "Change Server".
    public let stepName: String
    /// Where it's drawn on a shape laid out at a frame, world units.
    let rect: @MainActor (CGRect) -> CGRect
    let print: @MainActor (Props, LineContext) -> LineText
    let look: @MainActor (LineText, LineContext) -> (spans: [LineSpan], mark: LineMark?)
    let offers: @MainActor (Int, LineText, LineContext) -> LineOffers?
    let write: @MainActor (LineText, inout Props, LineContext) -> Void
    let substitutions: [LineSubstitution]

    /// The line, in `grammar`: `get` the value the shape holds (nil: none, an empty line), `set` the shape holding the line's
    /// value (nil for an empty line); `rect` where it's drawn in a frame.
    public init<Grammar: LineGrammar>(name: String, placeholder: String, stepName: String, grammar: Grammar,
                                      rect: @escaping @MainActor (CGRect) -> CGRect,
                                      get: @escaping @MainActor (Props) -> Grammar.Row?,
                                      set: @escaping @MainActor (inout Props, Grammar.Row?) -> Void) {
        self.name = name
        self.placeholder = placeholder
        self.stepName = stepName
        self.rect = rect
        print = { props, context in get(props).map { grammar.print($0, in: context) } ?? LineText("") }
        look = { line, context in
            let reading = grammar.read(line, id: context.row ?? PartID(), in: context)
            return (reading.spans, reading.mark)
        }
        offers = { caret, line, context in
            grammar.offers(at: caret, in: line, reading: grammar.read(line, id: context.row ?? PartID(), in: context), context: context)
        }
        write = { line, props, context in set(&props, grammar.read(line, id: context.row ?? PartID(), in: context).row) }
        substitutions = grammar.substitutions
    }
}

extension LineFixedLine {
    /// The line as a card's of the shape: its placeholder its label.
    var asCardLine: LineCardLine<Props> {
        LineCardLine(label: placeholder, kind: .text(LineCardText(
            lines: { props, context in [print(props, context)] }, look: look, offers: offers,
            write: { line, props, context in
                var props = props
                write(line, &props, context)
                return props
            }, substitutions: substitutions)))
    }
}

/// The lines a full page of a shape has over its rows (`LineModel.pageLines(in:)`): the shape's own, each typed as a card's line is, and
/// what writing one is called.
@MainActor
public struct LinePageLines<Props: ShapeProps> {
    public var lines: [LineCardLine<Props>]
    public var stepName: String

    public init(_ lines: [LineCardLine<Props>], stepName: String) {
        self.lines = lines
        self.stepName = stepName
    }
}

/// What a row's lead does besides what a click on the row does (`LineModel.leadAction`): an endpoint's method chip pops its method
/// menu. Its click, Space on the row selected as an item, and VoiceOver's press on it (a button after the row, `title`) all do it.
@MainActor
public struct LineLeadAction {
    /// What VoiceOver calls it: "Method, PATCH".
    public var title: String
    /// What it does, given the lead's rect (world units: a menu hangs from it).
    public var press: @MainActor (CanvasEditor, CGRect) -> Void

    public init(title: String, press: @escaping @MainActor (CanvasEditor, CGRect) -> Void) {
        self.title = title
        self.press = press
    }
}
