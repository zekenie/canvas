import Canvas
import Connections
import CoreGraphics
import Selection
import Topology

// How the connections at shapes written as lines are drawn among those that share their path (Connections'
// `ConnectionBundle`), provided by LineRows, the owner of what's folded: the lines a fold shows say where each row's
// connections end. Worked out per shape written as lines from Topology's literal connections at it, and again only for the
// shapes a change reaches (a connection drawn, re-aimed or deleted; a shape's rows changed; a fold, a peek, editing begun or
// ended) and the shapes at their connections' other ends, O(their connections); the connections whose answer moved are laid
// out again. Nothing is stored in the file.
//
// - Connections whose two ends are drawn at one place (a row's line, the fold line standing for it, a shape as a whole) share
//   a path. Those of one channel with an end a fold hides are a bundle: the first in the board's order leads (drawn once, its
//   pill counting them, "writes · 9"), the rest are its members (drawn, hit, spoken and selected by it). The rest of them (a
//   writes and a reads from one row to one table) and the leads each take a slot, bowed apart.
// - Connections that end on one side of a shape come in at places of their own down it, in the order their lines come: into a
//   shape as a whole at its rows or between them (`landings`), keys into one row by their marks (`RowGathering`). Where the side
//   or the row is too short for them they are fanned at one place: each comes in at an angle of its own, by where its other end is.
// - Connections from a shape to itself (a call inside one API) loop out from its side, each clear of the ones inside it.
// - A connection to a shape written as lines as a whole comes in at a row clear of the rows other connections end at on its
//   side (nil where its first row is: the kind's own entry), from the end of the shape nearer its other end.

/// Where a connection's end is drawn on its shape, as far as sharing a path goes.
private enum Standing: Hashable {
    /// The shape as a whole: a shape not written as lines whatever part its binding names (a pill meets it whole), or one
    /// written as lines with no part named.
    case whole(ShapeID)
    /// A line of a shape written as lines: a row's own, or the fold's line standing for it.
    case line(ShapeID, Int)

    var shape: ShapeID {
        switch self {
        case .whole(let id), .line(let id, _): id
        }
    }

    var line: Int? { if case .line(_, let line) = self { line } else { nil } }
}

/// The connections at shapes written as lines, and how each is drawn among those sharing its path, on every board of the file
/// a layout reads (the board shown, and any other read for `canvas draw --on`, a capture or a preview): a board is read when
/// it is first asked, and kept until a commit reaches it.
@MainActor
final class RowBundles {
    unowned let editor: CanvasEditor
    private var following: TopologyFollowing?
    /// What is worked out of each board read.
    private var states: [BoardID: BoardState] = [:]

    /// One board's bundles.
    private final class BoardState {
        let board: BoardID
        /// Each shape written as lines worked out, with what it says of each connection at it, and the bundles it found, each
        /// lead's connections, the lead first.
        var partials: [ShapeID: Partial] = [:]
        /// The shapes worked out that each connection is at.
        var shapesOf: [ShapeID: [ShapeID]] = [:]
        /// Each connection's answer, its ends' partials joined; none for a connection drawn as ever.
        var answers: [ShapeID: ConnectionBundle] = [:]
        /// Each bundle's connections, its lead first: what a press on any of them selects.
        var bundles: [ShapeID: [ShapeID]] = [:]
        /// The shapes at connections' far ends whose boxes a shape's entry rows were read from, by that shape: when one moves
        /// the shape is worked out again.
        var readers: [ShapeID: Set<ShapeID>] = [:]
        /// The shapes written as lines to work out again once the change being delivered has settled.
        var dirty: Set<ShapeID> = []
        var flushAsked = false

        init(board: BoardID) { self.board = board }
    }

    private struct Partial {
        var answers: [ShapeID: ConnectionBundle] = [:]
        var bundles: [ShapeID: [ShapeID]] = [:]
        /// The shapes whose boxes this was read from.
        var reads: Set<ShapeID> = []
        /// The shapes not written as lines its connections end at: where those come in is worked out of each.
        var meets: Set<ShapeID> = []
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        following = editor.topology?.follow { [weak self] change in self?.heard(change) }
        // A fold, a peek, editing begun or ended: what a shape's lines show changed.
        editor.rowFolds?.whenLinesChange { [weak self] ids in self?.mark(ids) }
    }

    // MARK: Asking

    /// The board's shapes as they are committed: the editor's own for the board shown.
    private func document(of board: BoardID) -> CanvasDocument { board == editor.board ? editor.document : editor.file[board] }

    /// What is worked out of `board`, read the first time it is asked; nil for a board that can't be shown.
    private func state(of board: BoardID) -> BoardState? {
        if let known = states[board] { return known }
        guard editor.canShow(board) else { return nil }
        let state = BoardState(board: board)
        states[board] = state
        let registry = editor.registry
        let shapes = document(of: board).shapes.lazy.filter { registry.lineRows(of: $0.kind) != nil }.map(\.id)
        let touched = work(Set(shapes), in: state)
        for id in touched { join(id, in: state) }
        return state
    }

    /// The answer for a connection as `reading` lays it out: mid-transaction, the committed one unless the transaction changed it.
    func answer(for record: AnyShapeRecord, in reading: LayoutReading) -> ConnectionBundle? {
        guard let board = reading.board(containing: record.id), let state = state(of: board),
              !state.answers.isEmpty, let answer = state.answers[record.id] else { return nil }
        // Mid-transaction, a connection the transaction changed keeps its answer while its ends are where they were (a bend
        // dragged keeps its slot's bow, and a pill typed in stays on its line); re-aimed, it is drawn as ever until the commit.
        if !reading.isCommitted, reading.isChanged(record.id) {
            guard let committed = document(of: board)[record.id], endsOf(committed) == endsOf(record) else { return nil }
        }
        return answer
    }

    /// Where a connection's two ends are, as its record says them: its literal connection edges' ends.
    private func endsOf(_ record: AnyShapeRecord) -> [Edge] {
        editor.registry.edges(of: record).filter(\.isConnection)
    }

    /// The shapes `id` is selected with: its bundle's, lead first; nil for a connection in none.
    func unit(of id: ShapeID) -> [ShapeID]? {
        guard let board = editor.file.board(containing: id), let state = state(of: board),
              !state.bundles.isEmpty, let answer = state.answers[id] else { return nil }
        switch answer.role {
        case .lead: return state.bundles[id]
        case .member(let lead): return state.bundles[lead]
        case .alone: return nil
        }
    }

    // MARK: Hearing

    private func heard(_ change: TopologyChange) {
        switch change.cause {
        case .rebuild: rebuildLater()
        case .provide: return
        case .commit: mark(change.touched)
        }
    }

    /// Works out again the shapes written as lines among `ids` (and those that read where an id is), once what changed has
    /// settled; only on the boards read.
    private func mark(_ ids: some Sequence<ShapeID>) {
        guard !states.isEmpty else { return }
        let registry = editor.registry, ids = Array(ids)
        for state in states.values {
            let document = document(of: state.board)
            var marked: Set<ShapeID> = []
            for id in ids {
                if let readers = state.readers[id] { marked.formUnion(readers) }
                if state.partials[id] != nil || document[id].map({ registry.lineRows(of: $0.kind) != nil }) == true { marked.insert(id) }
            }
            guard !marked.isEmpty else { continue }
            state.dirty.formUnion(marked)
            guard !state.flushAsked else { continue }
            state.flushAsked = true
            let board = state.board
            editor.onceSettled { [weak self] in self?.flush(board) }
        }
    }

    private func rebuildLater() {
        guard !states.isEmpty else { return }
        editor.onceSettled { [weak self] in
            guard let self else { return }
            let boards = Array(states.keys)
            var before = Set<ShapeID>()
            for state in states.values { before.formUnion(state.answers.keys) }
            states = [:]
            var after = before
            for board in boards { if let state = state(of: board) { after.formUnion(state.answers.keys) } }
            editor.connectionBundlesDidChange(after)
        }
    }

    /// A commit reached other boards: what is worked out of them is read again as asked, and their connections are laid out again.
    private func forget(_ boards: Set<BoardID>) {
        var ids = Set<ShapeID>()
        for board in boards {
            guard let state = states.removeValue(forKey: board) else { continue }
            ids.formUnion(state.answers.keys)
        }
        guard !ids.isEmpty else { return }
        editor.onceSettled { [weak self] in self?.editor.connectionBundlesDidChange(ids) }
    }

    private func flush(_ board: BoardID) {
        guard let state = states[board] else { return }
        state.flushAsked = false
        guard !state.dirty.isEmpty else { return }
        var shapes = state.dirty
        state.dirty = []
        // The shapes at the other ends of their connections: what is drawn at one end of a path is read from both.
        let registry = editor.registry, document = document(of: board)
        for id in shapes where document[id].map({ registry.lineRows(of: $0.kind) != nil }) != false {
            for arrow in state.partials[id].map({ Array($0.answers.keys) }) ?? [] { shapes.formUnion(state.shapesOf[arrow] ?? []) }
            for edge in connections(at: id, in: document) {
                for end in [edge.source, edge.target] where document[end].map({ registry.lineRows(of: $0.kind) != nil }) == true { shapes.insert(end) }
            }
        }
        let touched = work(shapes, in: state)
        var changed: Set<ShapeID> = []
        for id in touched where join(id, in: state) { changed.insert(id) }
        editor.connectionBundlesDidChange(changed)
        keepSelectionWhole(among: changed, in: state)
    }

    /// A connection selected that a fold has just bundled under its lead (a member, drawn by it) is selected with its bundle,
    /// as a click on the lead selects it: the selection setter takes the rest.
    private func keepSelectionWhole(among changed: Set<ShapeID>, in state: BoardState) {
        guard state.board == editor.board else { return }
        let selected = editor.selectedShapeIDs
        let members = selected.filter { changed.contains($0) && state.answers[$0]?.lead != nil }
        guard !members.isEmpty else { return }
        // Laid out as the member it is now (hidden), which is what the selection takes a pick by.
        for id in members { _ = editor.shapeContext.geometry(of: id) }
        editor.selectedShapeIDs = selected
    }

    // MARK: Working out

    /// The literal connections at `id` that are on `document`'s board, each once.
    private func connections(at id: ShapeID, in document: CanvasDocument) -> [Edge] {
        guard let topology = editor.topology, let kind = editor.registry.connectorKind else { return [] }
        var seen = Set<ShapeID>()
        return topology.edges(of: id, .either, view: .literal).filter { edge in
            edge.isConnection && document[edge.carrier]?.kind == kind && seen.insert(edge.carrier).inserted
        }
    }

    /// Works `shapes` out again: each one's partial answers. Returns the connections whose answer may have moved.
    private func work(_ shapes: Set<ShapeID>, in state: BoardState) -> Set<ShapeID> {
        var touched: Set<ShapeID> = [], asked = shapes, waiting = Array(shapes)
        while let id = waiting.popLast() {
            let met = state.partials[id]?.meets ?? []
            for arrow in state.partials[id].map({ Array($0.answers.keys) }) ?? [] {
                touched.insert(arrow)
                state.shapesOf[arrow]?.removeAll { $0 == id }
                if state.shapesOf[arrow]?.isEmpty == true { state.shapesOf[arrow] = nil }
            }
            for far in state.partials[id]?.reads ?? [] {
                state.readers[far]?.remove(id)
                if state.readers[far]?.isEmpty == true { state.readers[far] = nil }
            }
            let found = partial(of: id, in: state)
            let isKept = !found.answers.isEmpty || !found.reads.isEmpty
            state.partials[id] = isKept ? found : nil
            for arrow in found.answers.keys {
                touched.insert(arrow)
                state.shapesOf[arrow, default: []].append(id)
            }
            for far in found.reads { state.readers[far, default: []].insert(id) }
            for far in met.union(found.meets) where asked.insert(far).inserted { waiting.append(far) }
        }
        return touched
    }

    /// Joins a connection's answer from its ends' partials. Returns whether it changed.
    @discardableResult
    private func join(_ arrow: ShapeID, in state: BoardState) -> Bool {
        var joined: ConnectionBundle?
        var led: [ShapeID]?
        var partings: [(fan: ConnectionBundle.Fan, parted: [ShapeID])] = []
        for shape in state.shapesOf[arrow] ?? [] {
            guard let partial = state.partials[shape], let part = partial.answers[arrow] else { continue }
            if let parting = part.parting { partings.append((parting, part.parted)) }
            if led == nil, case .lead = part.role { led = partial.bundles[arrow] }
            guard var answer = joined else {
                joined = part
                continue
            }
            for fan in part.fans where answer.fan(at: fan.end) == nil { answer.fans.append(fan) }
            answer.entries.merge(part.entries) { first, _ in first }
            answer.landings.merge(part.landings) { first, _ in first }
            if answer.abreast.isEmpty { (answer.abreast, answer.nest) = (part.abreast, part.nest) }
            // Parted from its row on its own, whichever end's shape says the two share a path.
            if part.slots < answer.slots { (answer.slot, answer.slots) = (part.slot, part.slots) }
            if answer.run == nil { answer.run = part.run }
            // Each end's shape's partial says the marks at the other: both, joined.
            answer.runMarks.merge(part.runMarks) { first, _ in first }
            joined = answer
        }
        // One parting: the one at an end that is not fanned (where a fan slides its pill). Both of an arrow's ends may part (rows of
        // two shapes each with connections to other places), and which shape said it first changes with every edit, so the start's
        // is the one kept, whichever shape worked out first (review U12-C1). At a fanned end (two keys into one row, from rows of
        // one table) the fan holds the lines apart, and a parting there says nothing.
        if let answer = joined {
            var chosen: (fan: ConnectionBundle.Fan, parted: [ShapeID])?
            for end in [ConnectionBundle.End.start, .end] where chosen == nil && answer.fan(at: end) == nil {
                chosen = partings.first { $0.fan.end == end }
            }
            joined?.parting = chosen?.fan
            joined?.parted = chosen?.parted ?? []
        }
        let answer = joined.flatMap { $0.isPlain ? nil : $0 }
        let before = state.answers[arrow]
        state.answers[arrow] = answer
        state.bundles[arrow] = led
        return before != answer
    }

    /// What `shape`, written as lines, says of each connection at it: bundles and slots among those sharing both drawn ends,
    /// fans among those with their other end at one place and theirs at different lines of it, and the row a connection to it as a
    /// whole comes in at. Of a shape met by them and not written as lines (a note, a frame, a reference): where each comes in at its side.
    private func partial(of shape: ShapeID, in state: BoardState) -> Partial {
        let document = document(of: state.board), registry = editor.registry, context = editor.shapeContext
        guard let record = document[shape], record.box != nil else { return Partial() }
        let isWritten = registry.lineRows(of: record.kind) != nil
        let edges = connections(at: shape, in: document)
        guard !edges.isEmpty else { return Partial() }
        var reader = StandingReader(document: document, context: context, registry: registry)

        struct Drawn {
            let arrow: ShapeID
            let order: Int
            let channel: EdgeTypeID
            let start: Standing
            let end: Standing
            /// An end a fold hides, and the line that stands for it.
            let hidden: Bool
            let foldLine: PartAddress?
            let sourcePart: PartID?
            let targetPart: PartID?
            let source: ShapeID
            let target: ShapeID
        }
        var drawn: [Drawn] = []
        for edge in edges {
            let start = reader.standing(of: edge.source, part: edge.sourcePart)
            let end = reader.standing(of: edge.target, part: edge.targetPart)
            let hiddenStart = start.hidden, hiddenEnd = end.hidden
            drawn.append(Drawn(arrow: edge.carrier, order: document.index(of: edge.carrier) ?? 0, channel: edge.type,
                               start: start.standing, end: end.standing, hidden: hiddenStart || hiddenEnd,
                               foldLine: hiddenStart ? start.foldLine : hiddenEnd ? end.foldLine : nil,
                               sourcePart: edge.sourcePart, targetPart: edge.targetPart, source: edge.source, target: edge.target))
        }
        drawn.sort { $0.order < $1.order }
        var answers: [ShapeID: ConnectionBundle] = [:], bundles: [ShapeID: [ShapeID]] = [:]
        for item in drawn { answers[item.arrow] = ConnectionBundle() }

        // Sharing both drawn ends, whichever way each runs (a call and its callback between two rows): a bundle of a channel where a
        // fold hides an end, of those running one way, then a slot each for what is drawn. An arrow running the other way from the
        // path's first takes the mirror of its slot, since its bow is measured across its own chord, the other way (review R23).
        struct Path: Hashable { let ends: Set<Standing> }
        var paths: [Path: [Drawn]] = [:], pathOrder: [Path] = []
        for item in drawn {
            let path = Path(ends: [item.start, item.end])
            if paths[path] == nil { pathOrder.append(path) }
            paths[path, default: []].append(item)
        }
        var members = Set<ShapeID>()
        for path in pathOrder {
            guard let sharing = paths[path], sharing.count > 1 else { continue }
            var shown: [ShapeID] = []
            struct Way: Hashable { let channel: EdgeTypeID; let start: Standing }
            var channels: [Way: [Drawn]] = [:], channelOrder: [Way] = []
            for item in sharing where item.hidden {
                let way = Way(channel: item.channel, start: item.start)
                if channels[way] == nil { channelOrder.append(way) }
                channels[way, default: []].append(item)
            }
            for channel in channelOrder {
                guard let bundle = channels[channel], bundle.count > 1, let lead = bundle.first else { continue }
                answers[lead.arrow]?.role = .lead(count: bundle.count, standing: lead.foldLine)
                answers[lead.arrow]?.bundled = bundle.map(\.arrow)
                bundles[lead.arrow] = bundle.map(\.arrow)
                for member in bundle.dropFirst() {
                    answers[member.arrow]?.role = .member(lead: lead.arrow)
                    members.insert(member.arrow)
                }
            }
            var reversed = Set<ShapeID>()
            for item in sharing where !members.contains(item.arrow) {
                shown.append(item.arrow)
                if item.start != sharing[0].start { reversed.insert(item.arrow) }
            }
            guard shown.count > 1 else { continue }
            for (slot, arrow) in shown.enumerated() {
                answers[arrow]?.slot = reversed.contains(arrow) ? shown.count - 1 - slot : slot
                answers[arrow]?.slots = shown.count
                answers[arrow]?.sharing = shown
            }
        }

        // What is read of other shapes, so that a commit to one works this out again (the parting's far ends, the sides' containers).
        var reads: Set<ShapeID> = []

        // The sides rows' ends are drawn at, by the one rule the connector draws by (Connections' `PartSide`), from the shapes' boxes
        // alone: a row spans its shape, so its box says all the rule reads of it, and a board that isn't shown has no laid-out
        // geometry in the shown board's context (review U12-C7). Over the board this is on: a table on another board isn't in the
        // shown one's context, and every key would read many to one there (review U13-C3).
        let looking = state.board == editor.board ? context : context.over(document)
        // The container a shape written as lines is in, as the connector reads it. Read, so the shape holding it is `reads`: a
        // database resized or moved works the sides out again.
        func container(of id: ShapeID) -> CGRect? {
            guard let held = document[id], registry.lineRows(of: held.kind) != nil, let holder = held.container, let record = document[holder],
                  registry.containingKinds.contains(record.kind), !record.isOpaque else { return nil }
            reads.insert(holder)
            return record.box
        }
        func drawnSides(_ item: Drawn) -> (start: PartSide?, end: PartSide?) {
            guard let a = document[item.source]?.box, let b = document[item.target]?.box else { return (nil, nil) }
            let shared = container(of: item.source).flatMap { mine in container(of: item.target).flatMap { $0 == mine ? mine : nil } }
            return PartSide.drawn(start: (item.start.line == nil ? nil : a, a, a.midX), end: (item.end.line == nil ? nil : b, b, b.midX), container: shared)
        }
        // Where a row is, by its line as its kind places it (never by a layout, which only the board shown has: the same board is
        // stacked the same shown, captured or drawn on); a shape's middle for a shape as a whole.
        func y(of standing: Standing) -> CGFloat {
            guard let held = document[standing.shape], let box = held.box else { return 0 }
            return standing.line.flatMap { reader.middle(ofLine: $0, of: held, in: box) } ?? box.midY
        }

        // The ends of connections at each side of each row of this shape, whichever shapes the other ends are at: the order their
        // lines leave it in. Marked ends there (a key's bars) each take a place along it, and unmarked ends part, so a row's side
        // has one answer among its ends, never one from each shape they come from.
        struct Gathered { let arrow: ShapeID; let end: ConnectionBundle.End; let far: Standing; let zone: Int; let key: CGFloat; let order: Int }
        struct Spot: Hashable { let line: Int; let side: PartSide }
        var spots: [Spot: [Gathered]] = [:]
        let byArrow = Dictionary(drawn.map { ($0.arrow, $0) }, uniquingKeysWith: { first, _ in first })
        // Of two ends whose others are at one place, which is the upper (`RowEnd.order`). Two that share both ends (a call and its
        // callback) as their slots bow them, each to the right of the way it goes: ordered the other way, a head comes in where the
        // other line leaves.
        func order(of item: Drawn, at end: ConnectionBundle.End, on side: PartSide, zone: Int) -> Int {
            var first = item, bow = 0
            if let answer = answers[item.arrow], answer.slots > 1 {
                first = answer.sharing.first.flatMap { byArrow[$0] } ?? item
                bow = (2 * answer.slot - answer.slots + 1) * ((end == .start) == (side == .right) ? 1 : -1)
            }
            return (zone == 2 ? -first.order : first.order) * 2 * drawn.count + bow
        }
        for item in drawn where !members.contains(item.arrow) {
            let sides = drawnSides(item)
            for end in [ConnectionBundle.End.start, .end] {
                let (here, far, side, farSide) = end == .start ? (item.start, item.end, sides.start, sides.end) : (item.end, item.start, sides.end, sides.start)
                guard here.shape == shape, let line = here.line, let side else { continue }
                let dy = y(of: far) - y(of: here)
                let zone = farSide != side ? 1 : dy < 0 ? 0 : 2
                spots[Spot(line: line, side: side), default: []]
                    .append(Gathered(arrow: item.arrow, end: end, far: far, zone: zone, key: zone == 1 ? dy : -dy, order: order(of: item, at: end, on: side, zone: zone)))
            }
        }
        // How an end is marked, as its connection's meaning says it looks; nil for none (or an arrowhead).
        func mark(of arrow: ShapeID, at end: ConnectionBundle.End) -> EndMark? {
            guard let item = byArrow[arrow], let record = document[arrow] else { return nil }
            let look = registry.connectionLook(of: record, from: PartAddress(item.source, part: item.sourcePart),
                                               to: PartAddress(item.target, part: item.targetPart), in: looking)
            guard let mark = look?.mark(atStart: end == .start), mark != .none, mark != .arrowhead else { return nil }
            return mark
        }
        // The marked ends at such a side: at a place of their own there (true), or all at the row's middle.
        struct Marked: Hashable { let arrow: ShapeID; let end: ConnectionBundle.End }
        var marked: [Marked: Bool] = [:]
        // What each goes to is read, one alone at its side too: moved across, it takes its line to the others' side.
        if drawn.count > 1 { reads.formUnion(spots.values.joined().map(\.far.shape).filter { $0 != shape }) }
        for (_, ends) in spots where ends.count > 1 {
            let rowEnds = ends.indices.map { RowEnd(id: $0, mark: mark(of: ends[$0].arrow, at: ends[$0].end), zone: ends[$0].zone, key: ends[$0].key, order: ends[$0].order) }
            let places = RowGathering.places(rowEnds)
            for end in rowEnds where end.mark != nil { marked[Marked(arrow: ends[end.id].arrow, end: ends[end.id].end)] = !places.isEmpty }
            for (index, place) in places.enumerated() {
                for id in place.ends {
                    answers[ends[id].arrow]?.fans.append(ConnectionBundle.Fan(end: ends[id].end, index: index, count: places.count, column: place.column, turn: place.turn))
                }
            }
        }

        // Fans: those drawn with their other end at one place, their end here at different lines of this shape.
        struct Far: Hashable { let far: Standing; let farEnd: ConnectionBundle.End }
        var fans: [Far: [(arrow: ShapeID, here: Standing)]] = [:]
        for item in drawn where !members.contains(item.arrow) && item.source != item.target {
            let (here, far, farEnd): (Standing, Standing, ConnectionBundle.End) =
                item.source == shape ? (item.start, item.end, .end) : (item.end, item.start, .start)
            fans[Far(far: far, farEnd: farEnd), default: []].append((item.arrow, here))
        }
        for (far, group) in fans {
            // Ordered along this shape: by line, a connection to it as a whole first.
            let lines = Array(Set(group.map(\.here))).sorted { ($0.line ?? -1) < ($1.line ?? -1) }
            guard lines.count > 1 else { continue }
            for (arrow, here) in group {
                guard let index = lines.firstIndex(of: here) else { continue }
                // A marked end at a row is placed by the row's own shape, among every marked end at its side.
                if far.far.line != nil, mark(of: arrow, at: far.farEnd) != nil { continue }
                answers[arrow]?.fans.append(ConnectionBundle.Fan(end: far.farEnd, index: index, count: lines.count))
            }
        }

        // Loops: connections between two rows of this shape (a call from one endpoint to another of its API, a key to a row of its own
        // table), drawn out of their side and back, each standing out past what it goes round (`Loop.around`): the loops inside its span,
        // the shorter first by the board's order, and any other connection's end at its side at a row from its first to its last, the
        // pills stacked there among them. Nesting replaces the bow of a slot: two between the same rows (a call and its callback) are
        // one inside the other, each with its head.
        func span(_ item: Drawn) -> ClosedRange<Int>? {
            guard item.source == item.target, let from = item.start.line, let to = item.end.line else { return nil }
            return min(from, to)...max(from, to)
        }
        for loop in drawn where !members.contains(loop.arrow) {
            guard let mine = span(loop), let side = drawnSides(loop).start else { continue }
            var around: [ShapeID] = []
            for item in drawn where item.arrow != loop.arrow && !members.contains(item.arrow) {
                let sides = drawnSides(item)
                if let theirs = span(item) {
                    if sides.start == side, theirs.overlaps(mine), (theirs.count, item.order) < (mine.count, loop.order) { around.append(item.arrow) }
                } else if item.source == shape, let line = item.start.line, mine.contains(line), sides.start == side {
                    around.append(item.arrow)
                } else if item.target == shape, let line = item.end.line, mine.contains(line), sides.end == side {
                    around.append(item.arrow)
                }
            }
            answers[loop.arrow]?.loop = ConnectionBundle.Loop(around: around)
            answers[loop.arrow]?.slot = 0
            answers[loop.arrow]?.slots = 1
        }

        // Parting: the unmarked ends at one side of a row whose other ends are at different places (a row's writes and reads to two
        // tables, a call and its callback), ordered by where those are: the order their lines leave the row in (`RowGathering`). Their
        // pills stack out from the row in their own band (UX walk 4 evolve-1), the one whose far end is farthest above or below the
        // row first (its line turns away soonest, and the others stay level past it), and a pill out along its line keeps clear of the
        // others' lines. Marked ends at the row's middle (one alone, or many alike) are one place among them, which nothing else takes,
        // and stay. Ties by the board's order, never by a set's, which differs from one pass to the next and would swap which pill
        // steps out (review U9-C6).
        for (spot, ends) in spots where ends.count > 1 {
            func isMarked(_ item: Gathered) -> Bool { marked[Marked(arrow: item.arrow, end: item.end)] != nil }
            let group = ends.filter { marked[Marked(arrow: $0.arrow, end: $0.end)] != true }
            guard group.count > 1, !group.allSatisfy(isMarked) else { continue }
            let sorted = RowGathering.ordered(group.indices.map { RowEnd(id: $0, mark: nil, zone: group[$0].zone, key: group[$0].key, order: group[$0].order) }).map { group[$0.id] }
            // Two to one place (an endpoint's reads and writes of one table) bow apart, their pills with them; where others fan in there
            // too, whose pills are slid to their rows, theirs would lie on each other there, so each parts from the row on its own.
            enum Place: Hashable { case middle, toward(Standing, ConnectionBundle.End), own(ShapeID, Standing) }
            func isSlid(_ item: Gathered) -> Bool { answers[item.arrow].map { $0.slots > 1 && $0.fan(at: item.end == .start ? .end : .start) != nil } ?? false }
            let slid = Set(group.filter(isSlid).map(\.arrow))
            func place(of item: Gathered) -> Place {
                isMarked(item) ? .middle : slid.contains(item.arrow) ? .own(item.arrow, item.far) : .toward(item.far, item.end)
            }
            var places: [Place] = []
            for item in sorted where !places.contains(place(of: item)) { places.append(place(of: item)) }
            guard places.count > 1 else { continue }
            // Of an odd count the middle place is drawn at the row's middle: the marked ends' own.
            if places.count % 2 == 1, let at = places.firstIndex(of: .middle) { places.insert(places.remove(at: at), at: places.count / 2) }
            let here = y(of: .line(shape, spot.line))
            // Stacked from the row: the farthest above or below it first; ties top to bottom.
            func away(_ place: Place) -> CGFloat {
                switch place {
                case .middle: 0
                case .toward(let far, _), .own(_, let far): abs(y(of: far) - here)
                }
            }
            let stack = places.indices.sorted { a, b in
                let (da, db) = (away(places[a]), away(places[b]))
                return da != db ? da > db : a < b
            }
            var parted: [ShapeID] = []
            for index in stack {
                parted += sorted.filter { place(of: $0) == places[index] }.map(\.arrow).sorted { (document.index(of: $0) ?? 0) < (document.index(of: $1) ?? 0) }
            }
            for item in sorted where !isMarked(item) {
                guard let index = places.firstIndex(of: place(of: item)) else { continue }
                let fan = ConnectionBundle.Fan(end: item.end, index: index, count: places.count)
                if slid.contains(item.arrow) {
                    answers[item.arrow]?.slot = 0
                    answers[item.arrow]?.slots = 1
                }
                // A loop leaves by its start's place (a bundle keeps one `parting`, the start's, as `join` has it across shapes) and
                // comes in by `arriving`.
                if answers[item.arrow]?.loop != nil, item.end == .end {
                    answers[item.arrow]?.loop?.arriving = fan
                    continue
                }
                answers[item.arrow]?.parting = fan
                answers[item.arrow]?.parted = parted
            }
        }

        // Run: connections between the same two shapes at rows of both, in the order they meet the one on the right (top to bottom),
        // which Arrows turns their middles across a narrow gap in, each at a place of its own (UX walk 4 tables-1, review U12-E8).
        // Read from both shapes' boxes (`reads`), the same from either end.
        struct Between: Hashable { let ends: Set<ShapeID> }
        var runs: [Between: [(arrow: ShapeID, end: ConnectionBundle.End, line: Int)]] = [:]
        for item in drawn where !members.contains(item.arrow) && item.source != item.target {
            guard let from = item.start.line, let to = item.end.line,
                  let a = document[item.source]?.box, let b = document[item.target]?.box, a.midX != b.midX else { continue }
            reads.insert(item.source == shape ? item.target : item.source)
            let targetIsRight = b.midX > a.midX
            runs[Between(ends: [item.source, item.target]), default: []]
                .append((item.arrow, targetIsRight ? .end : .start, targetIsRight ? to : from))
        }
        for (_, group) in runs where group.count > 1 {
            let ordered = group.sorted { ($0.line, document.index(of: $0.arrow) ?? 0) < ($1.line, document.index(of: $1.arrow) ?? 0) }
            for (index, item) in ordered.enumerated() {
                answers[item.arrow]?.run = ConnectionBundle.Fan(end: item.end, index: index, count: ordered.count)
            }
            // The marks they end with at this shape (the fans there are its to say: every marked end at a side of its rows), once a
            // run, so a connection's layout reads them rather than its run's every look (UX walk 5 tables-1). The other shape's
            // partial says the marks at it.
            var marks: Set<EndMark> = [], nudges = 0
            for item in ordered {
                guard let drawn = byArrow[item.arrow], let record = document[item.arrow] else { continue }
                let look = registry.connectionLook(of: record, from: PartAddress(drawn.source, part: drawn.sourcePart),
                                                   to: PartAddress(drawn.target, part: drawn.targetPart), in: looking)
                let end: ConnectionBundle.End = drawn.target == shape ? .end : .start
                if let mark = end == .start ? look?.start : look?.end, mark != .none, mark != .arrowhead { marks.insert(mark) }
                if let fan = answers[item.arrow]?.fan(at: end) { nudges = max(nudges, fan.index % ConnectionBundle.Fan.mostPlaces) }
            }
            guard !marks.isEmpty else { continue }
            for item in ordered {
                guard let drawn = byArrow[item.arrow] else { continue }
                answers[item.arrow]?.runMarks[drawn.target == shape ? .end : .start] = ConnectionBundle.RunMarks(marks: marks, nudges: nudges)
            }
        }

        // Landings: the unmarked ends of connections from rows, whatever shapes those are in, that come in at one side of this shape
        // as a whole, each at a place of its own there. One with no rows to come in at is entered by a side that its line has the
        // room to reach, else from above or below (Arrows), where they come in together.
        let met = isWritten ? nil : looking.geometry(of: shape), bounds = isWritten ? looking.frame(of: record) : met?.bounds
        let rows: [(row: PartID, y: CGFloat)] = isWritten ? reader.entryRows(of: record)?.map { ($0.row, y(of: .line(shape, $0.line))) } ?? []
            : met?.parts.frames.filter { $0.isShown && $0.isConnectable }.map { ($0.id, $0.rect.midY) } ?? []
        func landingSide(of item: Drawn, end: ConnectionBundle.End, on bounds: CGRect) -> PartSide? {
            let sides = drawnSides(item)
            let (mine, theirs, far) = end == .start ? (sides.start, sides.end, item.target) : (sides.end, sides.start, item.source)
            if let mine { return mine }
            guard let other = document[far]?.box else { return nil }
            if rows.isEmpty {
                let gap = max(bounds.minX - other.maxX, other.minX - bounds.maxX), isBeside = other.minY < bounds.maxY && bounds.minY < other.maxY
                guard gap >= (isBeside ? 0 : PartSide.sideRoom) else { return nil }
            }
            return PartSide.entered(bounds, joinedTo: other, leavingBy: theirs) ?? PartSide(facing: other.midX, from: bounds)
        }
        struct Arriving { let arrow: ShapeID; let end: ConnectionBundle.End; let far: Standing }
        var arriving: [PartSide: [(item: Arriving, end: RowEnd)]] = [:], taken: [PartSide: [CGFloat]] = [:]
        // One with a line of its own (an expanded pill for one, by what it draws) is met there whatever comes in: no row of its rows,
        // and no place beside them, is the whole's.
        if let bounds, registry.lineRows(of: record.kind)?.hasOwnLine != true, met?.line == nil {
            for item in drawn where !members.contains(item.arrow) {
                for end in [ConnectionBundle.End.start, .end] {
                    let (here, far, part) = end == .start ? (item.start, item.end, item.sourcePart) : (item.end, item.start, item.targetPart)
                    guard here.shape == shape, let side = landingSide(of: item, end: end, on: bounds) else { continue }
                    if let at = here.line != nil ? y(of: here) : part.flatMap({ part in rows.first { $0.row == part }?.y }) {
                        taken[side, default: []].append(at)
                        continue
                    }
                    guard far.line != nil, far.shape != shape, mark(of: item.arrow, at: end) == nil else { continue }
                    let sides = drawnSides(item), dy = y(of: far) - bounds.midY
                    let zone = (end == .start ? sides.end : sides.start) != side ? 1 : dy < 0 ? 0 : 2
                    arriving[side, default: []].append((Arriving(arrow: item.arrow, end: end, far: far),
                        RowEnd(id: arriving[side]?.count ?? 0, mark: nil, zone: zone, key: zone == 1 ? dy : -dy, order: order(of: item, at: end, on: side, zone: zone))))
                }
            }
            // An expanded reference's side starts under its pill, which sits across its card's top edge.
            var top = bounds.minY
            while !isWritten, !arriving.isEmpty, top < bounds.midY, !looking.hitTest(CGPoint(x: bounds.minX + 1, y: top + 1), shape: shape) { top += RowLandings.grain }
            for (side, ends) in arriving {
                let ordered = RowGathering.ordered(ends.map(\.end)).map { ends[$0.id] }
                guard let places = RowLandings.landings(ordered.map { y(of: $0.item.far) }, on: bounds, from: top, rows: rows, taken: taken[side] ?? []) else { continue }
                for ((item, _), place) in zip(ordered, places) { answers[item.arrow]?.landings[item.end] = place }
                for beside in Dictionary(grouping: ordered, by: \.item.far.shape).values where beside.count > 1 {
                    // Those that come back down from above go round the ones before them; those from below, the ones after.
                    for (index, (item, end)) in beside.enumerated() {
                        answers[item.arrow]?.abreast = beside.map(\.item.arrow)
                        answers[item.arrow]?.nest = end.zone == 1 ? 0 : (end.zone == 0 ? beside[..<index] : beside[(index + 1)...]).count { $0.end.zone == end.zone }
                    }
                }
            }
        }
        // Kept without one too, to be worked out again as it's moved or resized, wherever its lines come in now.
        guard isWritten else {
            return Partial(answers: answers.filter { !$0.value.landings.isEmpty }, bundles: bundles, reads: drawn.count > 1 ? [shape] : [])
        }

        // A connection to this shape as a whole: a row clear of the rows others end at on its side. Read from the boxes of the
        // shapes at its other ends (`reads`: when one moves, this is worked out again).
        let wholes = drawn.filter { item in
            (item.source == shape && item.sourcePart == nil) || (item.target == shape && item.targetPart == nil)
        }
        if !wholes.isEmpty, let entries = reader.entryRows(of: record), let box = record.box {
            // Which side of this shape an end at it is on (true: the right), by the one rule the connector draws by (Connections'
            // `PartSide`), read for every end from the shapes' boxes (`drawnSides`): rows sided together by the boxes at rest, else
            // facing the other end; inside a container both are in, a side with no room flipped; an end here at the shape as a
            // whole, joined to a row of a shape whose span overlaps, comes in at the side that row leaves by.
            func side(of item: Drawn, end: ConnectionBundle.End) -> Bool {
                let (far, farEnd) = end == .start ? (item.target, ConnectionBundle.End.end) : (item.source, .start)
                reads.insert(far)
                let sides = drawnSides(item)
                if let mine = end == .start ? sides.start : sides.end { return mine != .left }
                guard let other = document[far]?.box else { return true }
                let farSide = farEnd == .start ? sides.start : sides.end
                if let entered = PartSide.entered(box, joinedTo: other, leavingBy: farSide) { return entered == .right }
                return other.midX >= box.midX
            }
            var taken: [Bool: Set<Int>] = [:]
            for item in drawn {
                if item.source == shape, item.sourcePart != nil, let line = item.start.line { taken[side(of: item, end: .start), default: []].insert(line) }
                if item.target == shape, item.targetPart != nil, let line = item.end.line { taken[side(of: item, end: .end), default: []].insert(line) }
            }
            for item in wholes {
                let far = item.source == shape ? item.target : item.source
                // Joined to a row of the other shape: sided with it, as Arrows comes in (`ArrowGeometry`).
                guard let lines = taken[side(of: item, end: item.source == shape ? .start : .end)], !lines.isEmpty else { continue }
                reads.insert(far)
                let below = (document[far]?.box?.midY ?? .infinity) > box.midY
                guard let row = RowBundles.clear(entries, taken: lines, fromTheEnd: below) else { continue }
                let end: ConnectionBundle.End = item.target == shape && item.targetPart == nil ? .end : .start
                answers[item.arrow]?.entries[end] = row
            }
        }
        let meets = Set(drawn.flatMap { [$0.source, $0.target] }).filter { id in document[id].map { registry.lineRows(of: $0.kind) == nil } ?? false }
        return Partial(answers: answers, bundles: bundles, reads: reads, meets: meets)
    }

    /// The row a line to a shape as a whole comes in at, clear of the lines in `taken` (other lines' ends on that side): the first,
    /// from the end the line comes from (`fromTheEnd`: the last row first), with no taken line beside it; else the first not taken.
    /// Nil where the kind's own entry (the first row) is clear already, or every line is taken.
    static func clear(_ entries: [(line: Int, row: PartID)], taken: Set<Int>, fromTheEnd: Bool) -> PartID? {
        func isClear(_ line: Int) -> Bool { !taken.contains(line) && !taken.contains(line - 1) && !taken.contains(line + 1) }
        if let first = entries.first, isClear(first.line) { return nil }
        let ordered = fromTheEnd ? Array(entries.reversed()) : entries
        if let clear = ordered.first(where: { isClear($0.line) }) { return clear.row }
        return ordered.first { !taken.contains($0.line) }?.row
    }
}

/// Reads where connections' ends are drawn on shapes written as lines: each shape's rows and the lines its fold shows, read once.
@MainActor
private struct StandingReader {
    /// The board the shapes are on.
    let document: CanvasDocument
    let context: ShapeContext
    let registry: Registry
    private var read: [ShapeID: (index: [PartID: Int], rows: [FoldRow], shown: RowsShown?)?] = [:]

    init(document: CanvasDocument, context: ShapeContext, registry: Registry) {
        self.document = document
        self.context = context
        self.registry = registry
    }

    /// Where the lines of each shape asked about are, laid out in the box it was asked in.
    private var placed: [ShapeID: (box: CGRect, places: LinePlaces)] = [:]

    private mutating func lines(of id: ShapeID) -> (index: [PartID: Int], rows: [FoldRow], shown: RowsShown?)? {
        if let known = read[id] { return known }
        var found: (index: [PartID: Int], rows: [FoldRow], shown: RowsShown?)?
        if let record = document[id], let kind = registry.lineRows(of: record.kind), let rows = kind.rows(record) {
            var index: [PartID: Int] = [:]
            for (at, row) in rows.enumerated() where index[row.id] == nil { index[row.id] = at }
            found = (index, rows, context.layoutInput(LineRowsLayout.shown, of: record))
        }
        read[id] = .some(found)
        return found
    }

    /// Where an end at `part` of `id` is drawn: whether a fold hides its row, and the fold's line standing for it then.
    mutating func standing(of id: ShapeID, part: PartID?) -> (standing: Standing, hidden: Bool, foldLine: PartAddress?) {
        guard let part, let lines = lines(of: id), let index = lines.index[part] else { return (.whole(id), false, nil) }
        guard let shown = lines.shown else { return (.line(id, index), false, nil) }
        let line = shown.line(standingFor: index)
        let hidden = !shown.isShown(index)
        let header = hidden ? shown.row(atLine: line).map { PartAddress(id, part: lines.rows[$0].id) } : nil
        return (.line(id, line), hidden, hidden ? header ?? PartAddress(id, part: nil) : nil)
    }

    /// The middle of `line` of a shape in `box`, as its kind places its lines; nil for a kind not written as lines.
    mutating func middle(ofLine line: Int, of record: AnyShapeRecord, in box: CGRect) -> CGFloat? {
        if let known = placed[record.id], known.box == box { return known.places.own(line).midY }
        guard let kind = registry.lineRows(of: record.kind) else { return nil }
        // Its rows are read for where a second block starts, and for those taller than a line.
        let held = lines(of: record.id), places = kind.places(of: held?.rows ?? [], shown: held?.shown, in: box)
        placed[record.id] = (box, places)
        return places.own(line).midY
    }

    /// The lines of a shape a connection to it as a whole may come in at, each with the row drawn there: its rows shown, by line, a
    /// second block's aside (a table's rules: a line come in at one would read as drawn to it); nil for a shape with a line of its
    /// own (`LineRowsContribution.hasOwnLine`), where every one comes in.
    mutating func entryRows(of record: AnyShapeRecord) -> [(line: Int, row: PartID)]? {
        guard registry.lineRows(of: record.kind)?.hasOwnLine != true, let lines = lines(of: record.id), !lines.rows.isEmpty else { return nil }
        let rows = lines.rows
        guard let shown = lines.shown else { return rows.enumerated().filter { !$0.element.isSecond }.map { ($0.offset, $0.element.id) } }
        return shown.lines.indices.compactMap { line in
            shown.row(atLine: line).flatMap { rows[$0].isSecond ? nil : (line, rows[$0].id) }
        }
    }
}

extension RowBundles: EditorService {
    /// A shape written as lines changed (its rows), or a shape moved that a connection's entry row was read from: what its
    /// connections stand at may have moved. A commit that reached other boards (an agent's `--on`) drops what is read of them.
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !states.isEmpty else { return }
        if changes.replacedDocument { return rebuildLater() }
        forget(changes.boardsReached)
        mark(changes.changed.union(changes.added).union(changes.removed))
    }

    /// What is laid out from another shape's size with no commit to it (a reference that shows its original): where lines come in there.
    func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        guard !states.isEmpty else { return }
        mark(ids.filter { id in
            states.values.contains { $0.partials[id] != nil } && editor.shape(inFile: id).map { editor.registry.lineRows(of: $0.kind) == nil } == true
        })
    }

    /// Another board shown, or another file: read afresh as it is first asked.
    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        states = [:]
    }
}
