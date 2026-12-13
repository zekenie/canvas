import AppKit
import Canvas
import Draw
import Mentions
import TextEditing
import Topology

// What ⌘L lists on one shape: every shape in the file it can be connected to, on any board, ranked as the `@` picker ranks them
// (Mentions' catalog: `candidates(matching:in:for:kinds:listingUnnamed:admitting:)`), each line the shape's name and where it is
// ("shop", "archive") and `· will be made public` when the pick would do that (`FarVerdict`), and "Itself" last. Headless, as
// `RelationPicker` is: the host feeds it the text and shows its list in a `CaretListWindow`.
//
// The kinds it lists are the ones a drag from the source could end on: those the port table can join it to on a channel, and, where
// either joins anything (`joinsAnything`), plainly, directly or through the pill that stands for a shape of another board (a pill has
// the ports of what it stands for); the ones a connection to could mean more than a plain arrow come first, between equals. A pick
// the source's kind does not admit (`ConnectPicks`), a shape the source holds or is held by (`mayConnect`) and one that cannot be
// reached (`FarVerdict.cannot`) are left out. Asked once a commit, not once a shape a keystroke.
//
// It lists rows too, as Mentions' catalog has them (`listingParts`): those that stand alone, by their names (an API's endpoints);
// and, opened on a row (one being edited, ⌘L), every row that takes what a connection from that row starts on, by its path, its
// shape's name before its own (`orders cust`, `orders.cust`: a key's far column). A pick is then that row, or a shape, which the
// source's kind may make a row of (a table's primary key).

@MainActor
public final class ConnectPicker {
    /// One row of the list: a shape (and what its pick would make of it first, in a word), Itself, or the one row an empty list shows.
    public enum Row: Hashable, Sendable {
        case shape(MentionChoice, needs: String?)
        case itself
        case empty(String)
    }

    private let editor: CanvasEditor
    /// The shape the picker was opened on.
    public let source: ShapeID
    /// The row of it the picker was opened on (one being edited), nil for the shape as a whole.
    public let sourcePart: PartID?
    /// The shape or row the picker was opened on.
    public var sourceEnd: ConnectEnd { ConnectEnd(source, part: sourcePart) }
    /// What a connection from the source could end on.
    public let reach: Reach
    /// Whether the connector can join the source to itself: Itself is listed.
    public var canLoop: Bool { reach.loops }
    /// What's typed.
    public private(set) var query = ""
    /// What it lists for the query, row for row as the list shows them.
    public private(set) var rows: [Row] = []
    /// The list the picker shows: its rows as they're drawn and said, and the highlight.
    public let list = CaretList(metrics: ConnectionsStyle.pickerMetrics)

    /// What was asked once for the commit it was made at (`editor.revision`): the verdict on a pick of each shape.
    private var seen: Int?
    private var verdicts: FarVerdicts?
    private var context: ShapeContext?
    private var admitted: [ShapeID: FarVerdict?] = [:]
    private var admittedParts: [PartAddress: Bool] = [:]
    /// The rows of each shape asked about that the list may offer.
    private var offered: [ShapeID: Set<PartID>] = [:]
    /// What a pill reaching a shape on another board takes, asked once for the commit, whatever the source's kind admits of the shape
    /// as a whole (a table with no primary key is no pick, though its columns are).
    private var reached: [ShapeID: FarVerdict] = [:]

    /// What a connection from a shape, or a row of one, could end on, as a drag from its dots could.
    public struct Reach: Equatable, Sendable {
        /// The kinds it joins as wholes: those that take what it starts on there, and those it may be joined to plainly.
        public var kinds: Set<ShapeKind> = []
        /// The kinds it joins at their rows: every row, for those whose rows take what it starts on (`takingRows`), and the rows that
        /// stand alone (`PartName.standsAlone`: an API's endpoints).
        public var rowKinds: Set<ShapeKind> = []
        /// Of `rowKinds`, those whose rows take what it starts on (an endpoint's `calls`; from a column, a table's keys).
        public var takingRows: Set<ShapeKind> = []
        /// The kinds a connection to could be more than a plain one, whichever way round: listed first, between equals.
        public var meant: Set<ShapeKind> = []
        /// Whether it can be joined to itself.
        public var loops = false
    }

    /// What the connector can join `source`, or its row `part`, to. Nil where there is nothing to pick for it: nothing makes
    /// connections, or it ends nowhere (a pill that stands for nothing), or it joins no kind of shape and not itself. A row starts on
    /// its rows' channels (an endpoint's `calls`, `writes`, `reads`), a shape on its sides' dots; and two kinds, neither of which has
    /// dots where a connection would start, or one of which joins anything, are joined plainly where they share no channel. A row
    /// joins its own shape as a whole only where the kind says what that is (`ConnectPicks`: a column to its table's own key).
    static func reach(of source: ShapeID, part: PartID? = nil, in editor: CanvasEditor) -> Reach? {
        guard editor.registry.drawsConnections, let record = editor.document[source], let ports = editor.service(PortState.self),
              editor.registry.canConnect(source, in: editor.shapeContext), ports.standingKinds(of: record) != nil else { return nil }
        let registry = editor.registry
        let connector = registry.connectorKind
        let standIns = registry.standIns.kinds
        // A pill's, by what it stands for: one for a row (an endpoint) starts what the row does, at its own sides.
        let own = ports.ports(of: record), isRow = part != nil && !standIns.contains(record.kind)
        let starts = isRow ? own?.partDots ?? [] : own?.entries.filter { $0.role != .target && !$0.sides.isEmpty }.map(\.channel) ?? []
        func joins(_ kind: ShapeKind, _ far: KindPorts?) -> (whole: Bool, rows: Bool) {
            var whole = false, rows = false
            for entry in starts.compactMap({ far?.entry(on: $0) }) where entry.role.allows(.target) {
                if entry.onParts { rows = true } else { whole = true }
            }
            return (whole, rows)
        }
        func plainly(_ kind: ShapeKind, _ far: KindPorts?) -> Bool {
            own?.joinsAnything == true || far?.joinsAnything == true || starts.isEmpty && registry.dotChannels(of: kind).isEmpty
        }
        var reach = Reach()
        for kind in registry.kinds where kind != connector && !standIns.contains(kind) {
            let far = ports.kindPorts(kind), joined = joins(kind, far), isPlain = plainly(kind, far)
            if joined.whole || isPlain { reach.kinds.insert(kind) }
            if joined.rows { reach.takingRows.insert(kind) }
            if joined.rows || isPlain && registry.isParted(kind) { reach.rowKinds.insert(kind) }
            if let far, own?.shares(with: far) == true { reach.meant.insert(kind) }
        }
        let far = ports.kindPorts(record.kind), joined = joins(record.kind, far)
        let hasPicks = !registry.contributions(to: ConnectPicks.self, for: record.kind).isEmpty
        // From a row, a kind joined at its rows is listed whole too where the source's kind makes a row of such a pick (a table: its
        // primary key).
        if part != nil, hasPicks { reach.kinds.formUnion(reach.takingRows) }
        // The connector can join it to itself where it can join its kind to its kind, and the kind admits it.
        reach.loops = (part == nil ? joined.whole || plainly(record.kind, far) : joined.rows && hasPicks)
            && editor.connectPicksAdmit(from: ConnectEnd(source, part: part), to: ConnectEnd(source))
        return reach.kinds.isEmpty && reach.rowKinds.isEmpty && !reach.loops ? nil : reach
    }

    /// A picker for `source`, a shape of the board shown; nil where there is nothing to pick for it (`reach`).
    public convenience init?(editor: CanvasEditor, source: ShapeID) {
        self.init(editor: editor, source: ConnectEnd(source))
    }

    /// A picker for `source`, a shape of the board shown or a row of one; nil where there is nothing to pick for it (`reach`), or
    /// the row isn't one of the shape's.
    public init?(editor: CanvasEditor, source: ConnectEnd) {
        let source = editor.asJoined(source)
        // A row of its own, that is an end; a pill's is the one it stands for.
        if let part = source.part, let record = editor.document[source.shape], !editor.registry.standIns.kinds.contains(record.kind) {
            guard editor.registry.parts(of: record)?.contains(where: { $0.id == part }) == true,
                  editor.registry.isConnectable(part: part, of: record) else { return nil }
        }
        guard let reach = Self.reach(of: source.shape, part: source.part, in: editor) else { return nil }
        self.editor = editor
        self.source = source.shape
        sourcePart = source.part
        self.reach = reach
        setQuery("")
    }

    /// Lists for `text` again (each keystroke), the first row highlighted. The set is judged again after a commit.
    public func setQuery(_ text: String) {
        relist(text, keepingHighlight: false)
    }

    /// Lists for `text` again after a commit: the set is judged anew, and the highlight stays on the shape it was on while that
    /// shape is still listed (a pick is what the person saw highlighted), else it is the first row.
    func relistAfterCommit(_ text: String) {
        relist(text, keepingHighlight: true)
    }

    private func relist(_ text: String, keepingHighlight: Bool) {
        let held = keepingHighlight ? list.highlighted.flatMap { end(row: $0) } : nil
        listFor(text)
        if let held, let row = rows.indices.first(where: { end(row: $0) == held }) { list.highlight(row: row) }
    }

    private func listFor(_ text: String) {
        refresh()
        query = text
        guard let mentions = editor.mentions else {
            rows = canLoop ? [.itself] : [.empty(ConnectionsStyle.noShapes)]
            list.setRows(Self.listRows(rows, choices: []))
            return
        }
        var rowRule: (@MainActor (PartAddress) -> Bool)?
        if !reach.rowKinds.isEmpty { rowRule = { [self] address in admits(part: address) } }
        let found = mentions.candidates(matching: text, in: AnyMentionable.self, for: source, kinds: reach.kinds.union(reach.rowKinds),
                                        listingUnnamed: true, admitting: { [self] id in admits(id) || reachesRows(of: id) },
                                        listingParts: rowRule, ownRows: .row, favoring: { [self] id in isMeant(id) })
        // A shape listed for its rows alone (a table with no primary key, whose columns can be picked and which can't as a whole) is no row.
        let choices = mentions.choicesNamingBoardShown(found.all.filter { $0.part != nil || admits($0.id) })
        let typed = text.contains { !$0.isWhitespace }
        var rows: [Row] = choices.map { choice in
            if choice.candidate.part == nil, case .fulfils(let needs)? = admitted[choice.candidate.id] { return .shape(choice, needs: needs) }
            // A row of a shape on another board, picked, makes its shape what the pill needs too, which the line says first.
            if choice.candidate.part != nil, editor.document[choice.candidate.id] == nil, case .fulfils(let needs)? = farVerdict(of: choice.candidate.id) {
                return .shape(choice, needs: needs)
            }
            return .shape(choice, needs: nil)
        }
        // Itself is last while anything is listed, or nothing is typed: a typed word that finds nothing leaves the list empty, so a
        // Return on it makes no loop.
        if canLoop, !rows.isEmpty || !typed { rows.append(.itself) }
        if rows.isEmpty { rows = [.empty(typed ? ConnectionsStyle.noMatches : ConnectionsStyle.noShapes)] }
        self.rows = rows
        list.setRows(Self.listRows(rows, choices: choices))
    }

    // MARK: The set

    private func refresh() {
        guard seen != editor.revision else { return }
        seen = editor.revision
        verdicts = FarVerdicts(editor)
        context = editor.shapeContext
        admitted = [:]
        admittedParts = [:]
        reached = [:]
        offered = [:]
    }

    private func kind(of id: ShapeID) -> ShapeKind? { (editor.document[id] ?? editor.shape(inFile: id))?.kind }

    /// Whether a connection to a shape could be more than a plain one (`Reach.meant`).
    private func isMeant(_ id: ShapeID) -> Bool { kind(of: id).map(reach.meant.contains) == true }

    /// The rows of a shape the list may offer, of those that are ends (`PartName.isConnectable`): all of them, where they take what a
    /// connection from the source starts on, opened on a row; else those that stand alone, and none of the source's own.
    private func offeredRows(of id: ShapeID) -> Set<PartID> {
        if let known = offered[id] { return known }
        var rows: Set<PartID> = []
        if let record = editor.document[id] ?? editor.shape(inFile: id), reach.rowKinds.contains(record.kind) {
            let takesAny = sourcePart != nil && reach.takingRows.contains(record.kind)
            if takesAny || id != source {
                rows = Set((editor.registry.parts(of: record) ?? []).lazy.filter { $0.isConnectable && (takesAny || $0.standsAlone) }.map(\.id))
            }
        }
        offered[id] = rows
        return rows
    }

    /// Whether the list offers a shape as a whole: not the source, of a kind joined whole, a pick its kind admits, not one the source
    /// holds or is held by, and one that can be reached from the board shown.
    private func admits(_ id: ShapeID) -> Bool {
        if id == source { return false }
        if let known = admitted[id] { return known != .cannot }
        var verdict: FarVerdict = .cannot
        if kind(of: id).map(reach.kinds.contains) == true, editor.connectPicksAdmit(from: sourceEnd, to: ConnectEnd(id)) {
            if editor.document[id] != nil {
                verdict = context?.mayConnect(source, id) == false ? .cannot : .here
            } else if let verdicts {
                verdict = verdicts.verdict(of: id)
            }
        }
        admitted[id] = verdict
        return verdict != .cannot
    }

    /// Whether the rows of a shape may be listed though the shape isn't a pick: one of the board shown, which the source may be joined to
    /// (the source's own rows too: a column keyed to another of its table's), or one on another board a pill can reach (a row there is
    /// reached through a pill for its shape, or its own: `editor.connect`).
    private func reachesRows(of id: ShapeID) -> Bool {
        guard kind(of: id).map(reach.rowKinds.contains) == true else { return false }
        if editor.document[id] != nil { return context?.mayConnect(source, id) != false }
        return farReaches(id)
    }

    /// Whether the list offers a row: one it may (`offeredRows(of:)`), not the source's own, of a shape on the board shown it may be
    /// joined to, or on another board a pill can reach, that the source's kind admits.
    private func admits(part address: PartAddress) -> Bool {
        if let known = admittedParts[address] { return known }
        let here = editor.document[address.shape] != nil
        let admitted = address != sourceEnd.address && address.part.map(offeredRows(of: address.shape).contains) == true
            && (here ? context?.mayConnect(source, address.shape) != false : farReaches(address.shape))
            && editor.connectPicksAdmit(from: sourceEnd, to: ConnectEnd(address))
        admittedParts[address] = admitted
        return admitted
    }

    /// Whether a shape on another board can be reached through a pill (as it is, or once a pick makes it what the pill needs).
    private func farReaches(_ id: ShapeID) -> Bool {
        switch farVerdict(of: id) {
        case .reads?, .fulfils?: true
        default: false
        }
    }

    /// What a pick of a shape on another board takes, for the commit the list is judged at.
    private func farVerdict(of id: ShapeID) -> FarVerdict? {
        if let known = reached[id] { return known }
        guard let verdict = verdicts?.verdict(of: id) else { return nil }
        reached[id] = verdict
        return verdict
    }

    // MARK: The rows

    /// The rows as the list draws and says them: a shape's line is Mentions' (`MentionChoice.items`), with what a pick makes of it
    /// first after its place; Itself last, set off by a line.
    private static func listRows(_ rows: [Row], choices: [MentionChoice]) -> [CaretListRow] {
        let items = MentionChoice.items(choices)
        var position = 0
        return rows.map { row in
            switch row {
            case .empty(let words): return .empty(words)
            case .itself:
                return .item(CaretListItem(ConnectionsStyle.itself, symbol: ConnectionsStyle.itselfSymbol, separated: !choices.isEmpty,
                                           spoken: ConnectionsStyle.itself))
            case .shape(_, let needs):
                var line = items[position]
                position += 1
                if let needs {
                    let words = FarVerdict.willBeMade(needs)
                    line.detail = [line.detail, words].compactMap { $0 }.joined(separator: " · ")
                    line.place = nil
                    line.spoken += ", \(words)"
                }
                return .item(line)
            }
        }
    }

    /// The shape a row picks: nil for a row that is no pick. Itself is the source.
    public func target(row index: Int) -> ShapeID? { end(row: index)?.shape }

    /// The shape, or the row of one, a row picks: nil for a row that is no pick. Itself is the source's shape as a whole.
    public func end(row index: Int) -> ConnectEnd? {
        guard rows.indices.contains(index) else { return nil }
        switch rows[index] {
        case .shape(let choice, _): return ConnectEnd(choice.candidate.address)
        case .itself: return ConnectEnd(source)
        case .empty: return nil
        }
    }

    /// Pressed on a row: the shape, and that it counts among the recent picks (a pick of Itself counts for none).
    public func pick(row index: Int) -> ShapeID? { pickEnd(row: index)?.shape }

    /// Pressed on a row: the shape or row it picks, and that its shape counts among the recent picks (a pick of Itself counts for
    /// none).
    public func pickEnd(row index: Int) -> ConnectEnd? {
        guard let target = end(row: index) else { return nil }
        if target.shape != source { editor.mentions?.didPick(target.shape) }
        return target
    }
}

extension ConnectionsStyle {
    /// The picker's field: its width (the list's), its height, the space round its text, and its text.
    static let pickerFieldWidth: CGFloat = 280
    static let pickerFieldHeight: CGFloat = 28
    static let pickerInset: CGFloat = 8
    static let pickerLeadGap: CGFloat = 6
    static let pickerFont = NSFont.systemFont(ofSize: 13)
    /// The faint lead before what's typed.
    static let lead = "→"
    /// The list's size: wide as the field, as many rows as Jump To's smaller list.
    static let pickerMetrics = CaretListMetrics(width: pickerFieldWidth, rowHeight: 28, rowsShown: 8, offset: 4)
    /// The last row: the shape itself.
    static let itself = "Itself"
    static let itselfSymbol = "arrow.uturn.right.circle"
    static let noShapes = "No shapes"
    static let noMatches = "No matches"
    /// What VoiceOver calls the field and its list.
    static let fieldLabel = "Connect to"
    static let listLabel = "Connect to"
    /// What VoiceOver calls the card: "Connect from order_items".
    static func cardLabel(_ name: String) -> String { name.isEmpty ? "Connect" : "Connect from \(name)" }
}
