import Canvas
import CanvasRPC
import CoreGraphics
import DrawScript
import Foundation
import Topology

// `canvas apply`: a whole document drawn by key, on every board it reaches, in one step, or not at all. The document is drawn
// on a rehearsal of the editor (`editor.rehearsal()`), in `draw`'s own runs, a board at a time and in the order only the
// app knows: what holds shapes before what it holds, every shape before any property is written, a property naming a type
// after the type has its schema (a run that refuses a name not yet written is put off to a later round, so types come
// before their notes whatever board each is on), every shape and property before the edges, and a pill's shape stood for as
// it is (one a pill can't stand for until a person changes it, a private one, is refused, never changed); a pill an edge drew
// before is put where the document says now, and an
// edge drawn otherwise than the document draws it now (straight, or through a pill) is drawn anew. Each shape is named by its id, the drawing's from its record for a key
// it has, a new one picked here for any other (`DrawOptions.reserved`), placed exactly where the document says
// (`DrawOptions.places`), and a value may name a node by its key (`DrawOptions.keys`). What the drawing made whose key is gone
// is deleted. Then the editor takes in what the rehearsal did as one step (`editor.adopt`), and the drawing's record with it,
// so nothing reaches the file unless all of it lands. A refusal anywhere is the app's own words, naming the node's key or the
// edge's place in the list, and leaves the file as it was.

/// Draws `text`, a document with places, as one step on `editor`'s file (or, `dryRun`, says what it would do): the drawing it
/// names updated by key, its new keys' shapes made, its shapes whose keys are gone deleted; its top on the board of the shape
/// `on` names (a title, a path or an id, as a script writes a name: a subboard), else where the drawing was drawn, else the
/// root. `program` is what hints call the command line.
@MainActor
public func apply(document text: String, dryRun: Bool, on target: String?, program: String, in editor: CanvasEditor) throws(DocumentError) -> DocumentResult {
    let document = try DrawDocument(parsing: text, registry: editor.registry)
    guard let records = editor.registry.drawRecording else {
        throw DocumentError(reason: "no_drawings", message: "nothing here keeps drawings, so a document can't be drawn by key",
                            hint: "\(program) draw draws a script by titles")
    }
    guard let name = document.drawing else {
        throw DocumentError(reason: "invalid_document", message: "the document says no drawing",
                            hint: "write \"drawing\": \"<name>\": a later apply of the same name finds its shapes by their keys")
    }
    if let no = records.unreadable(in: editor.file) { throw DocumentError(reason: no.reason, message: no.message, hint: no.hint) }
    var run = DocumentRun(document: document, name: name, records: records, program: program, editor: editor)
    try run.prepare(on: target)
    return try run.draw(dryRun: dryRun)
}

/// A key a record keeps for a document's edge (its own key, else its ends and what tells it apart from another of the pair),
/// and for the pill an edge made.
enum RecordKey {
    static func edge(_ key: String) -> String { "edge " + key }
    static func pill(_ key: String) -> String { "pill " + key }
    /// The key a `canvas draw --drawing` run gives a shape it joins to a drawing that has none for it: its id, as a script writes one.
    static func joined(_ id: ShapeID) -> String { "\(ShapeName.idMark)\(id)" }
    static func isJoined(_ key: String, _ id: ShapeID) -> Bool { key == joined(id) }
}

@MainActor
struct DocumentRun {
    let document: DrawDocument
    let name: String
    let records: DrawRecording
    let program: String
    let editor: CanvasEditor
    let registry: Registry
    /// The drawing as the file has it.
    let before: DrawingRecord?
    /// `before`'s ids by key, made once.
    private let known: [String: ShapeID]

    /// The board the document's top goes on.
    private(set) var top: BoardID = .root
    /// Each node's id, by key: the drawing's for a key it made (on the board the node goes on), else a new one.
    private(set) var ids: [String: ShapeID] = [:] { didSet { reversed.keys = nil } }
    /// `ids` the other way round, made when a message is first said.
    private let reversed = Reversed()
    /// The ids new to the file.
    private(set) var made: Set<ShapeID> = []
    /// The board each node goes on, and how deep in frames on it.
    private(set) var boardOf: [String: BoardID] = [:]
    private(set) var depthOf: [String: Int] = [:]
    /// What each node whose shape the file has holds as the file has it (`place.held`): nothing for a shape made now.
    private var held: [String: Set<DrawDocument.Held>] = [:]
    /// What the drawing made whose key is gone, or that is drawn anew (on another board, or of another kind).
    private(set) var deletes: [(key: String, id: ShapeID)] = []
    /// Each edge's key in the record.
    private(set) var edgeKeys: [String] = []

    /// What each run's lines are about, and what they did.
    private var nodeRows: [String: [DrawChange]] = [:]
    private var edgeRows: [Int: DrawChange] = [:]
    private var problems: [String: [JSONValue]] = [:]
    /// What the runs said, each with the shape whose issue it is: the drawing's own shapes' issues are said once, at the end.
    private var warnings: [(about: ShapeID?, said: DocumentResult.Warning)] = []
    private var warned: Set<String> = []
    /// Each shape of the drawing with the issues its run said of it, for the second look once the answers have come.
    private var drawnIssues: [DocumentAftermath.Drawn] = []
    /// What the nodes wrote through attributes that write part of a property, to be written again once the edges are drawn.
    private var attributes: [AttributeWriting] = []
    /// The nodes' shapes that changed, when they were.
    private var settledAttributes: Set<ShapeID> = []
    /// The edges whose pill was put where the document says now.
    private var movedPills: Set<Int> = []
    /// Where the document says each pill goes, and what of that it said last time too, so the file's stays.
    private var saidPlaces: [ShapeID: DrawnPlace] = [:], saidOfPills: [ShapeID: DrawnState.Said] = [:]
    /// The drawing's pill of each edge whose group's maker a person aimed at a pill of theirs, by edge: the arrows drawn for the
    /// group's edges go into it, and the maker's `place.pill` places it, wherever the maker's arrow runs.
    private var ownPills: [Int: ShapeID] = [:]
    /// A person's containers that go along with what they hold, until they have (`takeAlong`).
    private var leaving: Set<ShapeID> = []
    /// Whether every node says where it goes, so that no run looks at what the view shows.
    private lazy var placesEveryNode = document.nodes.allSatisfy { $0.place != nil }
    /// The rows this document writes, by shape and property: what the record keeps of them (`DrawnState.rows`).
    private var writtenRows: [ShapeID: [String: [String]]] = [:]

    init(document: DrawDocument, name: String, records: DrawRecording, program: String, editor: CanvasEditor) {
        self.document = document
        self.name = name
        self.records = records
        self.program = program
        self.editor = editor
        registry = editor.registry
        before = records.read(name, editor.file)
        known = before?.idsByKey ?? [:]
    }

    // MARK: Where everything goes

    mutating func prepare(on target: String?) throws(DocumentError) {
        let file = editor.file
        let recorded = before.flatMap { BoardID(recorded: $0.board) }
        if let target {
            top = try board(named: target)
            if let recorded, recorded != top, before?.shapes.keys.contains(where: { UUID(uuidString: $0).map { file.record(ShapeID($0)) != nil } ?? false }) == true {
                throw DocumentError(reason: "several_boards", message: "\(quoted(name)) is drawn on another board than --on names",
                                    hint: "leave --on out to draw it where it is, or draw it as another drawing")
            }
        } else if let recorded, editor.canShow(recorded) {
            top = recorded
        }
        guard editor.canShow(top) else {
            throw DocumentError(reason: "board_gone", message: "the board \(quoted(name)) was drawn on is gone", hint: "say where with --on")
        }
        // Each key the drawing has keeps its shape where it can: the same kind, on the board the node goes on. A shape the
        // node can't be (another kind, another board: `draw` moves no shape between boards) is deleted and drawn anew.
        for node in document.nodes {
            if let id = known[node.key], let record = file.record(id) {
                if record.kind == node.kind {
                    ids[node.key] = id
                    held[node.key] = node.place?.held
                    continue
                }
                deletes.append((node.key, id))
            }
            mint(node.key)
        }
        var settled = false
        while !settled {
            settled = true
            boardOf = [:]
            depthOf = [:]
            for node in document.nodes { _ = place(node.key) }
            for node in document.nodes {
                guard let id = ids[node.key], !made.contains(id), let on = file.board(containing: id), on != boardOf[node.key] else { continue }
                deletes.append((node.key, id))
                mint(node.key)
                held[node.key] = nil
                settled = false
            }
        }
        edgeKeys = try edgeRecordKeys()
        // An edge the drawing drew otherwise than the document draws it now is drawn anew: straight where it goes through a pill
        // now, through one where it is straight now, or from another board. `draw` keeps an edge as it was drawn (an arrow
        // through a pill is the edge, and `via:` over one drawn straight is refused), so its arrow goes first.
        // A node drawn anew (another board, another kind) is another shape: an arrow at it went with the old one, and one into a pill
        // that stood for it would stay, standing for nothing the drawing has.
        let anew = Set(document.nodes.compactMap { node in known[node.key].map { $0 != ids[node.key] } == true ? node.key : nil })
        var contexts: [BoardID: ShapeContext] = [:]
        // The edges through pills come in groups, one a pill: the edge that makes it (no share) and those that share it, by the
        // shape they are beside (the host), the end it stands for, that end's row where a pill stands for the row itself, and
        // which end it is. Two edges that make pills are two groups but where `draw` puts them into one (the same rows, told
        // apart by a channel; an edge told apart by `is`, into its near end's own). Which edge of a group the plan calls its
        // maker is the plan's to pick, so a group keeps the pill its arrows already share whichever it picks; an arrow in another
        // group's pill (a group the plan split, or a sharer that shares another host now) is drawn anew, and so is a group whose
        // maker's arrow isn't through a pill it may keep.
        func ends(_ edge: DrawDocument.Edge) -> (near: String, far: String)? {
            guard let pill = edge.pill else { return nil }
            let far = pill.standsFor ?? edge.to
            return (far == edge.to ? edge.from : edge.to, far)
        }
        /// The row the pill stands for: the far end's, where the shape has one by that name that stands alone.
        func ownPart(_ edge: DrawDocument.Edge, _ far: String) -> PartName? {
            guard let row = edge.row(of: far), let id = ids[far], let record = file.record(id), let parts = registry.parts(of: record),
                  let part = try? Drawing.row(named: row, among: parts, said: far, fold: fold), part.standsAlone else { return nil }
            return part
        }
        func ownRow(_ edge: DrawDocument.Edge, _ far: String) -> String? { ownPart(edge, far) == nil ? nil : edge.row(of: far) }
        /// Whether `pill` is a person's that stands for `far`, and the edge's row of it: an arrow a person aimed at it stays.
        func isTheirs(_ pill: ShapeID, for edge: DrawDocument.Edge, _ far: String) -> Bool {
            guard isPersons(pill), let record = file.record(pill), let stood = registry.standIns.forwarding(of: record) else { return false }
            return stood.onlyShape == ids[far] && stood.part == ownPart(edge, far)?.id
        }
        func pillKey(_ edge: DrawDocument.Edge, host: String, far: String) -> [String] {
            [host, far, ownRow(edge, far) ?? "", far == edge.from ? "start" : "end"]
        }
        let identity = registry.drawEdgeIdentityKeys
        var makers: [[String]: [Int]] = [:], maker: [[String]: Int] = [:]
        var groupsOf: [Int: [Int]] = [:]
        for edge in document.edges {
            guard edge.pill?.share == nil, let (near, far) = ends(edge) else { continue }
            let identified = identity.contains { edge.props[$0].map { $0 != .null } ?? false }
            let alike = pillKey(edge, host: near, far: far) + (identified ? [] : [edge.row(of: near) ?? ""])
            let group = maker[alike] ?? edge.index
            if maker[alike] == nil {
                maker[alike] = group
                makers[pillKey(edge, host: near, far: far), default: []].append(group)
            }
            groupsOf[edge.index] = [group]
        }
        var pillOf: [Int: ShapeID] = [:], straight: [Int: Bool] = [:], arrows: [Int: ShapeID] = [:]
        for edge in document.edges {
            let recordKey = RecordKey.edge(edgeKeys[edge.index])
            if let share = edge.pill?.share, let (near, far) = ends(edge) {
                // Its own way first (one near end may make a pill at each side of a board), else the other: a shared pill may
                // serve a link into its shape and one out of it, and `share:` finds it either way.
                let key = pillKey(edge, host: share == far ? near : share, far: far)
                groupsOf[edge.index] = makers[key] ?? makers[key.dropLast() + [key.last == "start" ? "end" : "start"]] ?? []
            }
            guard let arrow = known[recordKey], let record = file.record(arrow), let on = file.board(containing: arrow),
                  let from = ids[edge.from], let to = ids[edge.to] else { continue }
            arrows[edge.index] = arrow
            // a node drawn anew (another board, another kind) is another shape: an arrow at it went with the old one, and one into
            // a pill that stood for it would stay, standing for nothing the drawing has
            if anew.contains(edge.from) || anew.contains(edge.to) { continue }
            if contexts[on] == nil { contexts[on] = ShapeContext(document: file[on], registry: registry) }
            let bound = Set(record.boundShapes(in: contexts[on]!))
            guard let (near, far) = ends(edge) else {
                let throughTheirs = bound.count == 2 && [(from, to, edge.to), (to, from, edge.from)].contains { here, away, far in
                    guard bound.contains(here), !bound.contains(away), let pill = bound.subtracting([here]).first else { return false }
                    return isTheirs(pill, for: edge, far)
                }
                straight[edge.index] = on == boardOf[edge.from] && (bound.contains(from) && bound.contains(to) || throughTheirs)
                continue
            }
            // through a pill: from the near end, not to the far one, on the near end's board, into one other shape
            guard let nearID = ids[near], let farID = ids[far], on == boardOf[near], bound.contains(nearID), !bound.contains(farID),
                  bound.count == 2, let pill = bound.subtracting([nearID]).first else { continue }
            pillOf[edge.index] = pill
        }
        // Whose each pill is: the group of the edge the record keeps it under, where that group still runs into it; else the
        // first group whose maker's arrow does; else the first that does.
        var pillKeyEdge: [String: Int] = [:]
        for edge in document.edges { pillKeyEdge[RecordKey.pill(edgeKeys[edge.index])] = edge.index }
        var recordedUnder: [ShapeID: Int] = [:]
        for (text, shape) in before?.shapes ?? [:] {
            if let uuid = UUID(uuidString: text), let edge = pillKeyEdge[shape.key] { recordedUnder[ShapeID(uuid)] = edge }
        }
        var users: [ShapeID: Set<Int>] = [:]
        for (edge, pill) in pillOf { users[pill, default: []].formUnion(groupsOf[edge] ?? []) }
        var ownerOf: [ShapeID: Int] = [:]
        for (pill, groups) in users where !groups.isEmpty {
            if let edge = recordedUnder[pill], let group = groupsOf[edge]?.first(where: groups.contains) {
                ownerOf[pill] = group
            } else {
                ownerOf[pill] = groups.sorted().first { pillOf[$0] == pill } ?? groups.min()
            }
        }
        // The pill each group keeps: its maker's, where its maker's arrow runs into a pill the group owns.
        var kept: [Int: ShapeID] = [:]
        // (Where a person aimed the maker's arrow at a pill of theirs, the one the group's other arrows share.)
        let theirs = Set(document.edges.compactMap { edge -> Int? in
            guard let pill = pillOf[edge.index], let far = ends(edge)?.far, isTheirs(pill, for: edge, far) else { return nil }
            return edge.index
        })
        for group in Set(maker.values) {
            let members = theirs.contains(group) ? groupsOf.filter { $0.value.contains(group) }.keys.sorted() : [group]
            kept[group] = members.compactMap { pillOf[$0] }.first { ownerOf[$0] == group && !isPersons($0) }
        }
        // What the drawing made whose key is gone, but a pill a group keeps: the edge it was recorded under may be gone while
        // another still goes into it.
        let wanted = Set(document.nodes.map(\.key))
        let edgeWanted = Set(edgeKeys.flatMap { [RecordKey.edge($0), RecordKey.pill($0)] })
        let keptPills = Set(kept.values)
        for edge in document.edges {
            guard let group = groupsOf[edge.index]?.first(where: theirs.contains) else { continue }
            // One its arrows run into, else the one the record has for the maker, its arrows gone elsewhere.
            ownPills[edge.index] = kept[group] ?? before?.shapes.first { $0.value.key == RecordKey.pill(edgeKeys[group]) }
                .flatMap { UUID(uuidString: $0.key).map(ShapeID.init) }.flatMap { file.record($0) == nil ? nil : $0 }
        }
        for (text, shape) in (before?.shapes ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let uuid = UUID(uuidString: text), file.record(ShapeID(uuid)) != nil else { continue }
            // What a `canvas draw --drawing` run joined to the drawing (keyed by its own id) is no document's to delete.
            if RecordKey.isJoined(shape.key, ShapeID(uuid)) { continue }
            if !wanted.contains(shape.key), !edgeWanted.contains(shape.key), !keptPills.contains(ShapeID(uuid)) { deletes.append((shape.key, ShapeID(uuid))) }
        }
        for edge in document.edges {
            guard let arrow = arrows[edge.index] else { continue }
            let asPlanned = edge.pill == nil
                ? straight[edge.index] == true
                : theirs.contains(edge.index) || pillOf[edge.index] != nil && (groupsOf[edge.index] ?? []).contains { kept[$0] == pillOf[edge.index] }
            // On another channel than the edge writes, `draw` would add an arrow and leave this one.
            let isAnother = EdgeApart(tellsApart: registry.drawEdgeApart, attributes: edge.props.compactMapValues(\.stringValue)).map { apart in
                file.record(arrow).map { !apart.matches($0) && !apart.isPlain($0) } ?? false
            } ?? false
            if !asPlanned || isAnother { deletes.append((RecordKey.edge(edgeKeys[edge.index]), arrow)) }
        }
        // A shape deleted takes its board with it: never one holding what the drawing didn't make.
        let drawn = Set((before?.shapes ?? [:]).keys.compactMap { UUID(uuidString: $0).map(ShapeID.init) }).union(ids.values)
        for (key, id) in deletes {
            for board in file.subtree(ownedBy: [id]) {
                guard let stranger = file[board].shapes.first(where: { !drawn.contains($0.id) }) else { continue }
                if document.node(key) != nil {
                    throw DocumentError(key: key, reason: ScriptError.Reason.readOnly.rawValue,
                                        message: "\(quoted(key)) is drawn anew (it goes on another board now, or is another kind), and the board of the shape it was holds \(indefinite(stranger.kind)) the drawing didn't make",
                                        hint: "move what is yours off that board first, or keep the node where it was")
                }
                throw DocumentError(key: key, reason: ScriptError.Reason.readOnly.rawValue,
                                    message: "\(quoted(key)) is gone from the document, and its board holds \(indefinite(stranger.kind)) the drawing didn't make",
                                    hint: "move what is yours off its board first, or keep the key")
            }
        }
    }

    /// A shape the file held before this run that the drawing's record doesn't: a person's (or another drawing's), and a pill
    /// that is one is never moved, recorded or deleted.
    private func isPersons(_ id: ShapeID) -> Bool { editor.file.record(id) != nil && before?.shapes[id.description] == nil }

    private var fold: (String) -> String? {
        let naming = registry.drawNaming
        return { naming?.fold($0) ?? $0 }
    }

    private mutating func mint(_ key: String) {
        let id = ShapeID()
        ids[key] = id
        made.insert(id)
    }

    /// The board a node goes on, and how deep in frames, found once.
    private mutating func place(_ key: String) -> BoardID {
        if let board = boardOf[key] { return board }
        guard let node = document.node(key) else { return top }
        var board = top, depth = 0
        if held[key]?.contains(.in) == true, let id = ids[key], let on = editor.file.board(containing: id) {
            board = on
        } else if let container = node.container, let holder = document.node(container) {
            if registry.boardOwningKinds.contains(holder.kind), let owner = ids[container] {
                board = BoardID(owner: owner)
            } else {
                board = place(container)
                depth = (depthOf[container] ?? 0) + 1
            }
        }
        boardOf[key] = board
        depthOf[key] = depth
        return board
    }

    /// The board the shape `written` names holds: a subboard's, by its title, a path or an id.
    private func board(named written: String) throws(DocumentError) -> BoardID {
        try Self.board(named: written, in: editor, program: program)
    }

    /// The board the shape `written` names holds, in `editor`'s file: `--on`'s, for apply and for a measure of a document.
    static func board(named written: String, in editor: CanvasEditor, program: String) throws(DocumentError) -> BoardID {
        let registry = editor.registry
        guard let naming = registry.drawNaming else {
            throw DocumentError(reason: ScriptError.Reason.noNames.rawValue, message: "nothing here gives shapes names, so --on can't find one")
        }
        let names = FileNames(editor, naming: naming)
        var name = ShapeName.title(written)
        if ShapeName.isScriptSpelling(written), let parsed = try? ShapeName(parsing: written) { name = parsed }
        switch names.container(named: name, boards: true, board: editor.board) {
        case .board(let board)?, .shape(_, on: let board)?:
            return board
        case .holdsNone(let record)?:
            throw DocumentError(reason: ScriptError.Reason.cannotContain.rawValue, message: "\(quoted(written)) is \(indefinite(record.kind)), which holds no board",
                                hint: "--on names a shape that holds a board (a subboard)")
        case .ambiguous(let boards, let listing, let hint)?:
            throw DocumentError(reason: ScriptError.Reason.ambiguousTitle.rawValue, message: "\(boards.count) shapes that hold boards are called \(quoted(written)): \(listing)", hint: hint)
        case nil, .none?:
            throw DocumentError(reason: ScriptError.Reason.unknownTitle.rawValue, message: "there's no shape called \(quoted(written)) that holds a board",
                                hint: "\(program) query 'subboard' lists the subboards")
        }
    }

    /// Each edge's key in the record: its own key, else its ends and the values of what tells two arrows of a pair apart (`is`),
    /// as written; a second edge alike gets its place in the list after it, and one that differs from the first of its pair
    /// but for what else tells a pair's arrows apart (a channel) the words of that, so no key a record has kept changes. An edge
    /// the record keeps by its words, or whose pair's plain key is kept by an arrow another edge of the document is, has its words
    /// whichever comes first: edges listed in another order, or one left out, are the arrows they were.
    /// Refused for two edges of one key (a key given twice, or one that is another edge's key worked out): the record keeps an
    /// arrow by its edge's key, so a later apply would find one arrow for both.
    private func edgeRecordKeys() throws(DocumentError) -> [String] {
        let identity = registry.drawEdgeIdentityKeys, apart = registry.drawEdgeApart.keys.sorted()
        var seen: [String: Int] = [:], firstApart: [String: String] = [:]
        func words(_ names: [String], _ props: JSONObject?) -> String {
            names.map { name in props?[name].flatMap { $0 == .null ? nil : " \(name) \($0.compactText)" } ?? "" }.joined()
        }
        // An end's row is part of the pair: two calls between one pair of cards are two edges. An edge without rows says none.
        func end(_ key: String, _ row: String?) -> String { key + (row.map(ShapeName.writtenRow) ?? "") }
        let parts = document.edges.map { (pair: "\(end($0.from, $0.fromRow)) -> \(end($0.to, $0.toRow))" + words(identity, $0.props), told: words(apart, $0.props)) }
        var tolds: [String: Set<String>] = [:]
        for (edge, part) in zip(document.edges, parts) where edge.key == nil { tolds[part.pair, default: []].insert(part.told) }
        let keys = zip(document.edges, parts).map { edge, part in
            if let key = edge.key { return key }
            let (key, told) = part
            if !told.isEmpty {
                if known[RecordKey.edge(key + told)] != nil { return key + told }
                if let held = known[RecordKey.edge(key)].flatMap({ editor.file.record($0) }).map({ words(apart, $0.propertiesJSON) }),
                   held != told, tolds[key]?.contains(held) == true { return key + told }
            }
            seen[key, default: 0] += 1
            if seen[key] == 1 { firstApart[key] = told }
            if seen[key]! > 1, !told.isEmpty, told != firstApart[key] { return key + told }
            return seen[key]! > 1 ? "\(key) #\(seen[key]!)" : key
        }
        var first: [String: Int] = [:], refusals: [DocumentError.Refusal] = []
        for (place, key) in keys.enumerated() {
            guard let other = first[key] else {
                first[key] = place
                continue
            }
            let index = document.edges[place].index, otherIndex = document.edges[other].index
            refusals.append(DocumentError.Refusal(key: nil, edge: index, reason: ScriptError.Reason.duplicate.rawValue,
                                                  message: "edges[\(index)]'s key is \(quoted(key)), as edges[\(otherIndex)]'s is",
                                                  hint: "give each edge a key of its own, or none (an edge's ends and is: tell it apart)"))
        }
        guard refusals.isEmpty else { throw DocumentError(refusals) }
        return keys
    }

    // MARK: Drawing it

    mutating func draw(dryRun: Bool) throws(DocumentError) -> DocumentResult {
        let copy = editor.rehearsal()
        let current = Dictionary(uniqueKeysWithValues: ids.values.compactMap { id in DrawnState.of(id, in: editor.file, registry: registry).map { (id, $0) } })

        try deleteGone(on: copy)
        try takeUnsaid(on: copy)
        try drawShapes(on: copy)
        try writeProperties(on: copy)
        try takeRows(on: copy)
        try checkRows(on: copy)
        let kinds = try pillKinds(on: copy)
        let drawnEdges = try drawEdges(on: copy, standIns: kinds)
        dropForsakenPills(on: copy)
        try placePills(on: copy)
        stackContainers(on: copy)
        let settled = settle(attributes, in: copy, makesRoom: false)
        settledAttributes.formUnion(settled.changed)
        try holdPlaced(on: copy)
        try audit(on: copy)
        sayIssues(on: copy)
        sayAttributes(settled.warnings)
        writeRecord(on: copy, edges: drawnEdges)

        if !dryRun, !editor.adopt(copy, named: DrawStyle.stepName) {
            throw DocumentError(reason: ScriptError.Reason.busy.rawValue, message: "the board changed while the document was drawn, so nothing was",
                                hint: "apply it again")
        }
        return verdicts(copy: copy, current: current, edges: drawnEdges, dryRun: dryRun)
    }

    /// One run of `draw` on the copy, on `board`, of `lines`; each line's subject (a node's key, an edge's place) in `about`.
    private mutating func run(_ lines: [String], about: [Subject], on board: BoardID, places: [Int: CGPoint] = [:], starting: Set<ShapeID> = [],
                              standing: [Int: ShapeID] = [:], dryRun: Bool = false, in copy: CanvasEditor) throws(DrawError) -> DrawResult {
        var options = DrawOptions(reserved: made, places: places, keys: ids, board: board, program: true)
        options.standing = standing
        options.exactly = exactly
        options.makesRoom = false
        options.starting = starting
        options.saysLines = false
        options.seesBoard = !placesEveryNode
        return try Draw.draw(script: lines.joined(separator: "\n"), dryRun: dryRun, reveal: false, program: program, options: options, in: copy)
    }

    enum Subject: Hashable {
        case node(String)
        case edge(Int)
    }

    /// The boards in the order a run can draw on them: the top, then each board whose holder is on a board drawn before it.
    private var boardOrder: [BoardID] {
        var order: [BoardID] = [top], seen: Set<BoardID> = [top]
        var changed = true
        while changed {
            changed = false
            for node in document.nodes where registry.boardOwningKinds.contains(node.kind) {
                guard let id = ids[node.key], seen.contains(boardOf[node.key] ?? top), !seen.contains(BoardID(owner: id)) else { continue }
                let board = BoardID(owner: id)
                guard document.nodes.contains(where: { boardOf[$0.key] == board }) else { continue }
                order.append(board)
                seen.insert(board)
                changed = true
            }
        }
        // A board a person carried a node to, which no node of the document owns.
        for node in document.nodes {
            guard let board = boardOf[node.key], seen.insert(board).inserted else { continue }
            order.append(board)
        }
        return order
    }

    private mutating func deleteGone(on copy: CanvasEditor) throws(DocumentError) {
        guard !deletes.isEmpty else { return }
        let file = copy.file
        var shapes: [BoardID: [(key: String, id: ShapeID)]] = [:], arrows: [BoardID: Set<ShapeID>] = [:]
        let edgeKind = registry.drawEdging.flatMap { $0.kind(registry) }
        // A shape on a board that a shape deleted takes with it (a subboard's, at any depth) goes with that one, and is no
        // delete of its own: whichever board's run came first, the other would find it gone.
        let taken = Set(file.subtree(ownedBy: deletes.map(\.id)))
        for (key, id) in deletes {
            guard let board = file.board(containing: id), !taken.contains(board), let record = file.record(id) else { continue }
            if record.kind == edgeKind || !registry.drawCanName(record) { arrows[board, default: []].insert(id) } else { shapes[board, default: []].append((key, id)) }
        }
        // Arrows and pills, by id, with the pills they leave with no arrow: a script names neither.
        let route = StandInRoute(registry)
        // Not what a `draw` run joined: that stays, as what a person drew does.
        let mine = Set((before?.shapes ?? [:]).compactMap { text, shape in
            UUID(uuidString: text).map(ShapeID.init).flatMap { RecordKey.isJoined(shape.key, $0) ? nil : $0 }
        })
        let pills = Set(deletes.filter { $0.key.hasPrefix(RecordKey.pill("")) }.map(\.id))
        for (board, planned) in arrows.sorted(by: { $0.key.description < $1.key.description }) {
            let context = ShapeContext(document: copy.file[board], registry: registry)
            // A pill goes only when no arrow that stays runs into it: one a person drew into it keeps it.
            var gone = planned
            for record in copy.file[board].shapes where registry.referencingKinds.contains(record.kind) && !mine.contains(record.id) {
                gone.subtract(record.boundShapes(in: context).filter(pills.contains))
            }
            // The drawing's other arrows into a pill that goes (they shared it) go with it rather than lose an end: an edge still
            // wanted is drawn anew, as the document places it.
            var leaving = gone
            copy.file[board].shapes.forEach { record in
                guard registry.referencingKinds.contains(record.kind), mine.contains(record.id), !gone.contains(record.id) else { return }
                if !gone.isDisjoint(with: record.boundShapes(in: context)) { leaving.insert(record.id) }
            }
            let emptied = route.map { Set($0.emptied(by: leaving, in: copy.file[board])).intersection(mine) } ?? []
            // A locked one refuses the run, as a locked node the document drops does.
            let going = leaving.union(emptied)
            if let held = copy.file[board].shapes.first(where: { going.contains($0.id) && copy.isReadOnly(inFile: $0.id) }) {
                throw DocumentError(reason: ScriptError.Reason.readOnly.rawValue,
                                    message: "the \(held.kind.rawValue) \(ShapeName.idMark)\(held.id) is read-only (locked, say), and the document drops it, so it can't be deleted",
                                    hint: "ask the user to unlock it, or keep its edge as it was")
            }
            copy.transact(on: board, DrawStyle.stepName) { transaction in transaction.byAgent = true; transaction.delete(going) }
        }
        for (board, gone) in shapes.sorted(by: { $0.key.description < $1.key.description }) {
            let lines = gone.map { "\(Keyword.delete.rawValue) \(ShapeName.idMark)\($0.id)" }
            do throws(DrawError) {
                _ = try run(lines, about: gone.map { .node($0.key) }, on: board, in: copy)
            } catch {
                throw refusal(error, about: gone.map { .node($0.key) })
            }
        }
    }

    /// A node's `size:` clause (its props' size, else its place's) and where its room's top-left goes on the copy as it is now
    /// (`place.at` from its frame's top-left, else its board's origin), if the document says.
    private func sizeAndPlace(of node: DrawDocument.Node, on copy: CanvasEditor) -> (size: String, at: CGPoint?) {
        let held = self.held[node.key] ?? []
        var size = ""
        if held.contains(.size) {
            // As wide as the file has it, whatever it holds now, which says how tall it is where the kind works that out.
            if let box = ids[node.key].flatMap({ copy.file.record($0) })?.box {
                size = " \(LanguageKey.size.rawValue): \(KindSchema.number(Double(box.width)))x"
            }
        } else if let given = node.props[LanguageKey.size.rawValue] {
            size = " \(LanguageKey.size.rawValue): \(given.stringValue ?? given.compactText)"
        } else if let given = node.place?.size {
            size = " \(LanguageKey.size.rawValue): \(Drawing.written(given))"
        }
        guard !held.contains(.at), let at = node.place?.at else { return (size, nil) }
        var origin = CGPoint.zero
        if held.contains(.in) {
            // From the top-left of what holds it in the file.
            if let id = ids[node.key], let holder = copy.file.record(id)?.container, let box = copy.file.record(holder)?.box { origin = box.origin }
        } else if let container = node.container, let holder = document.node(container), let holderID = ids[container],
                  !registry.boardOwningKinds.contains(holder.kind), let box = copy.file.record(holderID)?.box {
            origin = box.origin
        }
        return (size, CGPoint(x: origin.x + at.x, y: origin.y + at.y))
    }

    /// What the run places exactly (`DrawHolding.swift`).
    private var exactly: DrawExactly {
        let drawn = Set(ids.values).union((before?.shapes ?? [:]).keys.compactMap { UUID(uuidString: $0).map(ShapeID.init) })
        var stated: [ShapeID: ShapeID] = [:]
        for node in document.nodes {
            guard let id = ids[node.key] else { continue }
            if held[node.key]?.contains(.in) == true {
                var holder = editor.file.record(id)?.container
                while let at = holder, !drawn.contains(at) { holder = editor.file.record(at)?.container }
                stated[id] = holder
            } else if let key = node.container, let holder = document.node(key), !registry.boardOwningKinds.contains(holder.kind) {
                stated[id] = ids[key]
            }
        }
        let placed = Set(document.nodes.filter { $0.place?.at != nil }.compactMap { ids[$0.key] })
        return DrawExactly(drawn: drawn, stated: stated, nodes: placed, leaving: leaving)
    }

    /// Each node and pill the document places, where the run leaves it otherwise than the file had it (new, moved or resized): in
    /// what holds it there, and a person's container grown round it (`DrawExactly`). One as it was is left alone, so an
    /// unchanged document changes nothing.
    private func holdPlaced(on copy: CanvasEditor) throws(DocumentError) {
        let exactly = exactly
        // A pill's frame (a node's is `exactly.stated`).
        func holder(_ key: String?) -> ShapeID? {
            guard let key, let node = document.node(key), !registry.boardOwningKinds.contains(node.kind) else { return nil }
            return ids[key]
        }
        var placed: [(id: ShapeID, stated: ShapeID?)] = []
        for node in document.nodes {
            if let id = ids[node.key], exactly.nodes.contains(id) { placed.append((id, exactly.stated[id])) }
        }
        for edge in document.edges {
            guard let pill = edge.pill, pill.share == nil, pill.at != nil,
                  let id = ownPills[edge.index] ?? edgeRows[edge.index]?.standIn, !isPersons(id) else { continue }
            placed.append((id, holder(pill.container)))
        }
        var byBoard: [BoardID: [(id: ShapeID, stated: ShapeID?)]] = [:]
        for shape in placed {
            guard let board = copy.file.board(containing: shape.id) else { continue }
            byBoard[board, default: []].append(shape)
        }
        for (board, shapes) in byBoard.sorted(by: { $0.key.description < $1.key.description }) {
            func moved(_ id: ShapeID, _ record: AnyShapeRecord?) -> Bool {
                let filed = editor.file.record(id)
                return record?.box != filed?.box || record?.container != filed?.container
            }
            guard shapes.contains(where: { moved($0.id, copy.file.record($0.id)) }) else { continue }
            var locked: ShapeID?
            copy.transact(on: board, DrawStyle.stepName) { transaction in
                transaction.byAgent = true
                let others = exactly.others(in: transaction.document, registry: registry)
                // Round again until nothing changes, as a frame grown over a shape takes it in, and the next run must find
                // it so. It ends: a frame only grows, so once it holds a shape whole it does from then on, and there are
                // only so many of each.
                var was: CanvasDocument
                repeat {
                    was = transaction.document
                    for shape in shapes where !others.isEmpty || moved(shape.id, transaction.document[shape.id]) {
                        let container = exactly.container(of: shape.id, stated: shape.stated, among: others, in: transaction.document, registry: registry)
                        if container != transaction.document[shape.id]?.container {
                            if let container, let holder = transaction.document[container], transaction.isReadOnly(holder) { locked = locked ?? container }
                            transaction.setContainer(shape.id, to: container)
                        }
                        if moved(shape.id, transaction.document[shape.id]) { locked = locked ?? exactly.grow(holding: shape.id, in: &transaction) }
                    }
                } while locked == nil && transaction.document != was
            }
            if let locked {
                throw DocumentError(reason: ScriptError.Reason.readOnly.rawValue,
                                    message: "the \(copy.file.record(locked)?.kind.rawValue ?? "container") \(ShapeName.idMark)\(locked) is read-only (locked, say), and the document puts a shape in it",
                                    hint: "ask the user to unlock it, or keep the document's places clear of it")
            }
        }
    }

    /// Takes off what the drawing's last document gave a node and this one doesn't, unless a person changed it since (then it
    /// is theirs): each such property is as a shape drawn from the node alone has it. Rows are `takeRows`'.
    private mutating func takeUnsaid(on copy: CanvasEditor) throws(DocumentError) {
        var dropped: [(node: DrawDocument.Node, id: ShapeID, keys: [String], alone: ShapeID)] = []
        for node in document.nodes {
            guard let id = ids[node.key], !made.contains(id), let shape = before?.shapes[id.description],
                  case let unsaid = (shape.gave ?? []).filter({ node.props[$0] == nil }), !unsaid.isEmpty,
                  let now = DrawnState.of(id, in: editor.file, registry: registry) else { continue }
            let naming = KindVocabulary(node.kind, in: registry).namingProperty
            let keys = unsaid.filter { key in
                // A value writer's rows are `takeRows`' (its other values, a schema, go as any property does).
                key != naming && key != LanguageKey.title.rawValue && (registry.drawValueWriters[key] == nil || shape.wrote.props[key]?.arrayValue == nil)
                    && now.props[key] == shape.wrote.props[key]
            }
            if !keys.isEmpty { dropped.append((node, id, keys, ShapeID())) }
        }
        guard !dropped.isEmpty else { return }
        let options = DrawOptions(reserved: Set(dropped.map(\.alone)), keys: ids, program: true, drawsImplied: false)
        let lines = dropped.map { statement(writing: $0.node, as: $0.alone) }.joined(separator: "\n")
        var alone: [ShapeID: AnyShapeRecord] = [:]
        do throws(DrawError) {
            let measured = try Draw.measured(script: lines, program: program, options: options, in: registry, namesBeyond: copy)
            for item in measured.drawing.items { alone[item.record.id] = item.record }
        } catch {
            throw refusal(error, about: dropped.map { .node($0.node.key) })
        }
        // One the transaction holds as it is (locked, or in what is) is tried again once the others are done: the lock it
        // waits on may be the document's own, coming off too.
        var waiting = dropped, progressed = true
        while progressed {
            progressed = false
            var held: [(node: DrawDocument.Node, id: ShapeID, keys: [String], alone: ShapeID)] = []
            for (node, id, keys, bare) in waiting {
                guard let board = copy.file.board(containing: id), let record = copy.file.record(id), let plain = alone[bare]?.propertiesJSON else { continue }
                var settings: JSONObject = [:]
                for key in keys where record.propertiesJSON?[key] != plain[key] { settings[key] = plain[key] ?? .null }
                guard !settings.isEmpty else { continue }
                let without: AnyShapeRecord
                do {
                    without = try registry.shape(record, setting: settings)
                } catch {
                    continue
                }
                copy.transact(on: board, DrawStyle.stepName) { transaction in
                    transaction.byAgent = true
                    transaction.update(id) { $0 = without }
                }
                if copy.file.record(id) == record {
                    held.append((node, id, keys, bare))
                } else {
                    progressed = true
                    settledAttributes.insert(id)
                }
            }
            waiting = held
        }
        if let first = waiting.first(where: { copy.isReadOnly(inFile: $0.id) }) {
            throw DocumentError(key: first.node.key, reason: ScriptError.Reason.readOnly.rawValue,
                                message: "\(quoted(first.node.key)) is read-only (locked, say), so it stays as it is", hint: "ask the user to unlock it")
        }
    }

    /// Every node made or moved where it goes, board by board, what holds shapes before what it holds; no property yet.
    private mutating func drawShapes(on copy: CanvasEditor) throws(DocumentError) {
        let drawn = exactly.drawn, company = DrawCompany(document, ids: ids, drawn: drawn, in: editor.file, registry: registry) { boardOf[$0] }
        leaving = Set(company.goes.keys)
        for board in boardOrder {
            let here = document.nodes.filter { boardOf[$0.key] == board }
            guard !here.isEmpty else { continue }
            for depth in 0...(here.map { depthOf[$0.key] ?? 0 }.max() ?? 0) {
                try takeAlong(company.goes.keys.filter { holder in
                    editor.file.board(containing: holder) == board && company.nodes[holder]?.compactMap { depthOf[$0] }.max() == depth
                }, of: company, drawn: drawn, on: board, of: copy)
                var lines: [String] = [], about: [Subject] = [], places: [Int: CGPoint] = [:]
                for node in here where depthOf[node.key] == depth {
                    guard let id = ids[node.key] else { continue }
                    var line = "\(node.kind.rawValue) \(ShapeName.idMark)\(id)"
                    if held[node.key]?.contains(.in) == true {
                        // Where the file has it: no `in`, which would carry it back.
                    } else if let container = node.container, document.node(container) != nil, let holderID = ids[container] {
                        line += " in \(ShapeName.idMark)\(holderID)"
                    } else if let owner = top.owner {
                        line += " in \(ShapeName.idMark)\(owner)"
                    }
                    let (size, at) = sizeAndPlace(of: node, on: copy)
                    line += size
                    if let at { places[lines.count + 1] = at }
                    lines.append(line)
                    about.append(.node(node.key))
                }
                guard !lines.isEmpty else { continue }
                do throws(DrawError) {
                    let result = try run(lines, about: about, on: board, places: places, in: copy)
                    note(result, about: about)
                } catch {
                    throw refusal(error, about: about)
                }
            }
        }
    }

    /// Takes a person's containers along with the nodes they hold, just before those are drawn, where the document has the nodes in
    /// another container than the file (`DrawCompany`): into that, as far as they go, or round where they go if they don't go alike.
    /// What else one holds comes along. A locked one refuses the run, as it would lose them.
    private mutating func takeAlong(_ holders: [ShapeID], of company: DrawCompany, drawn: Set<ShapeID>, on board: BoardID, of copy: CanvasEditor) throws(DocumentError) {
        leaving.subtract(holders)
        let kinds = registry.containingKinds
        // From the outermost in: what one takes along is where it goes already.
        let deep = holders.map { ($0, editor.file[board].containers(of: $0, containingKinds: kinds).count) }
        for (holder, _) in deep.sorted(by: { ($0.1, $0.0.description) < ($1.1, $1.0.description) }) {
            guard let record = copy.file.record(holder), let box = record.box, let place = company.goes[holder] else { continue }
            var from: [CGRect] = [], to: [CGRect] = []
            for key in company.nodes[holder] ?? [] {
                guard let node = document.node(key), let room = ids[key].flatMap(copy.frame(inFile:)) else { continue }
                from.append(room)
                to.append(CGRect(origin: sizeAndPlace(of: node, on: copy).at ?? room.origin, size: node.place?.size ?? room.size))
            }
            let steps = zip(from, to).map { CGPoint(x: $1.minX - $0.minX, y: $1.minY - $0.minY) }, first = steps.first ?? .zero
            var edge = box.offsetBy(dx: first.x, dy: first.y)
            if !steps.allSatisfy({ abs($0.x - first.x) < 1 && abs($0.y - first.y) < 1 }) {
                let was = from.reduce(CGRect.null) { $0.union($1) }, goes = to.reduce(CGRect.null) { $0.union($1) }
                let left = max(was.minX - box.minX, 0), above = max(was.minY - box.minY, 0)
                edge = CGRect(x: goes.minX - left, y: goes.minY - above,
                              width: left + goes.width + max(box.maxX - was.maxX, 0), height: above + goes.height + max(box.maxY - was.maxY, 0))
            }
            let into = place.container.flatMap { ids[$0] }
            let isThere = into == copy.file[board].containers(of: holder, containingKinds: kinds).first(where: drawn.contains)
            guard edge != box || !isThere else { continue }
            guard !copy.isReadOnly(inFile: holder) else {
                let there = place.container.map { "in \(quoted($0))" } ?? "on the board itself"
                throw DocumentError(key: place.container, reason: ScriptError.Reason.readOnly.rawValue,
                                    message: "the \(record.kind.rawValue) \(ShapeName.idMark)\(holder) is read-only (locked, say), and the document puts what it holds \(there)",
                                    hint: "ask the user to unlock it, or leave what it holds where it is")
            }
            copy.transact(on: board, DrawStyle.stepName) { transaction in
                transaction.byAgent = true
                if edge.origin != box.origin { transaction.translate([holder], by: CGPoint(x: edge.minX - box.minX, y: edge.minY - box.minY)) }
                if edge.size != box.size { transaction.update(holder) { $0.box = edge } }
                if !isThere { transaction.setContainer(holder, to: into) }
            }
        }
    }

    /// A row without its id: what a row with no name is known by.
    private func unnumbered(_ row: JSONValue) -> JSONValue {
        guard var members = row.objectValue else { return row }
        members["id"] = nil
        return .object(members)
    }

    /// Takes off the rows the drawing's last document wrote and this one doesn't: a kind's rows written a line each join what
    /// the shape holds (a property's value writer), so a row left out would stay. A row a person added, or changed since, stays.
    /// The document's rows are the ones a shape drawn from its node alone has, by name (`registry.parts(of:)`), and the
    /// rows are left in the document's order.
    private mutating func takeRows(on copy: CanvasEditor) throws(DocumentError) {
        let writers = registry.drawValueWriters
        let rowed = document.nodes.filter { node in
            node.props.keys.contains { writers[$0] != nil } || ids[node.key].map { before?.shapes[$0.description]?.wrote.rows != nil } == true
        }
        // A shape made now holds the document's rows and no others; a shape there already is asked what the document alone writes.
        let there = rowed.filter { node in ids[node.key].map { !made.contains($0) } == true }
        var alone: [String: ShapeID] = [:], lines: [String] = [], about: [Subject] = []
        for node in there {
            let id = ShapeID()
            alone[node.key] = id
            lines.append(statement(writing: node, as: id))
            about.append(.node(node.key))
        }
        var drawnAlone: [ShapeID: AnyShapeRecord] = [:]
        if !lines.isEmpty {
            let options = DrawOptions(reserved: Set(alone.values), keys: ids, program: true, drawsImplied: false)
            do throws(DrawError) {
                let measured = try Draw.measured(script: lines.joined(separator: "\n"), program: program, options: options, in: registry, namesBeyond: copy)
                for item in measured.drawing.items { drawnAlone[item.record.id] = item.record }
            } catch {
                throw refusal(error, about: about)
            }
        }
        let naming = registry.drawNaming
        let fold = { (name: String) in naming?.fold(name) ?? name }
        var taken: [BoardID: [AnyShapeRecord]] = [:]
        for node in rowed {
            guard let id = ids[node.key], let record = copy.file.record(id), let board = copy.file.board(containing: id),
                  let held = record.propertiesJSON, let parts = registry.parts(of: record) else { continue }
            let wrote = before?.shapes[id.description]?.wrote
            // Nil for a shape made now, whose rows are the document's, in its order.
            let written = made.contains(id) ? nil : alone[node.key].flatMap { drawnAlone[$0] }
            let writtenNames = Dictionary((written.flatMap { registry.parts(of: $0) } ?? []).map { ($0.id.description, fold($0.name)) },
                                          uniquingKeysWith: { first, _ in first })
            let names = Dictionary(parts.map { ($0.id.description, fold($0.name)) }, uniquingKeysWith: { first, _ in first })
            var kept: JSONObject = [:]
            for (property, value) in held.sorted(by: { $0.key < $1.key }) where writers[property] != nil {
                guard let rows = value.arrayValue else { continue }
                // Where the document has each row: by its name, else (a header, which has none) by all it says but its id.
                let document = written?.propertiesJSON?[property]?.arrayValue ?? []
                var byName: [String: Int] = [:], bySaid: [JSONValue: Int] = [:]
                for (index, row) in document.enumerated() {
                    if let name = row["id"]?.stringValue.flatMap({ writtenNames[$0] }) { byName[name] = index } else { bySaid[unnumbered(row)] = index }
                }
                let places: [Int?] = rows.enumerated().map { index, row in
                    guard written != nil else { return index }
                    if let name = row["id"]?.stringValue.flatMap({ names[$0] }) { return byName[name] }
                    return bySaid[unnumbered(row)]
                }
                // In the document's order, however they stood before: the record of an unchanged document is the same record.
                let ours = zip(rows, places).compactMap { row, place in place.flatMap { place in row["id"]?.stringValue.map { (place, $0) } } }
                    .sorted { $0.0 < $1.0 }.map(\.1)
                if !ours.isEmpty { writtenRows[id, default: [:]][property] = ours }
                let before = Set(wrote?.rows?[property] ?? []), then = wrote?.props[property]?.arrayValue ?? []
                // The document's rows in its order; a person's after the document's row it followed before this run (the writer
                // has joined the rows since), at the end where that one is gone.
                let gone = Set(rows.compactMap { row -> String? in
                    guard let rowID = row["id"]?.stringValue, before.contains(rowID), !ours.contains(rowID), then.contains(row) else { return nil }
                    return rowID
                })
                var placeOfRow: [String: Int] = [:], theirs: [JSONValue] = [], ordered: [(row: JSONValue, place: Int)] = []
                for (row, place) in zip(rows, places) {
                    if let place {
                        ordered.append((row, place))
                        if let rowID = row["id"]?.stringValue { placeOfRow[rowID] = place }
                    } else if row["id"]?.stringValue.map(gone.contains) != true {
                        theirs.append(row)
                    }
                }
                let stood = editor.file.record(id)?.propertiesJSON?[property]?.arrayValue?.map { $0["id"]?.stringValue ?? "" } ?? []
                let was = Dictionary(stood.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
                var first: [JSONValue] = [], after: [Int: [JSONValue]] = [:], last: [JSONValue] = []
                func index(_ row: JSONValue) -> Int { row["id"]?.stringValue.flatMap { was[$0] } ?? stood.count }
                for row in theirs.sorted(by: { index($0) < index($1) }) {
                    guard index(row) < stood.count else {
                        last.append(row)
                        continue
                    }
                    switch stood[..<index(row)].last(where: { placeOfRow[$0] != nil || gone.contains($0) }) {
                    case nil: first.append(row)
                    case let followed?:
                        if let place = placeOfRow[followed] { after[place, default: []].append(row) } else { last.append(row) }
                    }
                }
                let left = first + ordered.sorted { $0.place < $1.place }.flatMap { [$0.row] + (after[$0.place] ?? []) } + last
                if left != rows { kept[property] = .array(left) }
            }
            guard !kept.isEmpty, let without = try? registry.shape(record, setting: kept) else { continue }
            taken[board, default: []].append(without)
            settledAttributes.insert(id)
        }
        for (board, records) in taken.sorted(by: { $0.key.description < $1.key.description }) {
            copy.transact(on: board, DrawStyle.stepName) { transaction in
                transaction.byAgent = true
                for record in records { transaction.update(record.id) { $0 = record } }
            }
        }
    }

    /// Every node's properties, in one statement a node, a run a board; a run refused only for naming a node whose own
    /// properties aren't written yet (a type before its schema) is drawn again without those statements, which wait for a
    /// later round, so what a value names is written first, on whatever board. Each statement says its size and place again:
    /// what a node holds can lay it out otherwise than the shape it was made as (a type's instance has rows; a relationship type
    /// is a pill about the middle of the box it stores, which its words make taller), and the frame it is laid out in is the one
    /// the document places.
    private mutating func writeProperties(on copy: CanvasEditor) throws(DocumentError) {
        var pending: [BoardID: [DrawDocument.Node]] = [:]
        for node in document.nodes where !node.props.filter({ $0.key != LanguageKey.size.rawValue }).isEmpty {
            pending[boardOf[node.key] ?? top, default: []].append(node)
        }
        var waiting = Set(pending.values.joined().map(\.key))
        while !waiting.isEmpty {
            var progressed = false
            var last: (DrawError, [Subject])?
            for board in boardOrder {
                var nodes = (pending[board] ?? []).filter { waiting.contains($0.key) }
                while !nodes.isEmpty {
                    var lines: [String] = [], places: [Int: CGPoint] = [:]
                    for node in nodes {
                        let (size, at) = sizeAndPlace(of: node, on: copy)
                        if let at { places[lines.count + 1] = at }
                        lines.append(statement(writing: node) + size)
                    }
                    let about = nodes.map { Subject.node($0.key) }
                    do throws(DrawError) {
                        // Each node's properties are written once, so one this apply made holds nothing of the document's yet.
                        let result = try run(lines, about: about, on: board, places: places, starting: made, in: copy)
                        note(result, about: about)
                        for node in nodes { waiting.remove(node.key) }
                        progressed = true
                        nodes = []
                    } catch {
                        // Put off what names a node still waiting; anything else is the document's to mend.
                        var later: Set<Int> = []
                        for each in error.errors.isEmpty ? [error] : error.errors {
                            guard let line = each.line, each.fromNameLookup, let key = each.lookedFor, waiting.contains(key) else {
                                throw refusal(error, about: about)
                            }
                            later.insert(line)
                        }
                        last = (error, about)
                        nodes = nodes.enumerated().filter { !later.contains($0.offset + 1) }.map(\.element)
                    }
                }
            }
            if !progressed, let last { throw refusal(last.0, about: last.1) }
            if !progressed { break }
        }
    }

    /// A node's statement of its properties: its title, then every other attribute as written (a text that a list or an object
    /// is given takes its JSON text).
    /// What writes `node`'s properties on its own shape, or on a new one `id`.
    private func statement(writing node: DrawDocument.Node, as id: ShapeID? = nil) -> String {
        var line = "\(node.kind.rawValue) \(ShapeName.idMark)\(id ?? ids[node.key]!)"
        let vocabulary = KindVocabulary(node.kind, in: registry)
        for (key, value) in node.props.sorted(by: { $0.key < $1.key }) where key != LanguageKey.size.rawValue {
            if key == LanguageKey.title.rawValue || key == vocabulary.namingProperty {
                guard let title = value.stringValue else { continue }
                line += " \(LanguageKey.title.rawValue): \(DrawDocument.quotedLiteral(title))"
                continue
            }
            line += " \(key): \(DrawDocument.literal(value, takesText: Self.takesText(key, vocabulary)))"
        }
        return line
    }

    private static func takesText(_ key: String, _ vocabulary: KindVocabulary) -> Bool {
        if case .string? = vocabulary.schema.shape(of: key) { return true }
        return false
    }

    /// Refuses a row an edge names that its shape doesn't have, in the words `draw` says it in, by the node's key.
    private func checkRows(on copy: CanvasEditor) throws(DocumentError) {
        var refusals: [DocumentError.Refusal] = []
        var known: [String: [PartName]?] = [:]
        for edge in document.edges {
            for (key, row) in [(edge.from, edge.fromRow), (edge.to, edge.toRow)] {
                guard let row, let id = ids[key], let record = copy.file.record(id) else { continue }
                if known[key] == nil { known[key] = .some(registry.parts(of: record)) }
                guard let parts = known[key]! else {
                    refusals.append(DocumentError.Refusal(key: key, edge: edge.index, reason: ScriptError.Reason.unknownRow.rawValue,
                                                          message: "\(quoted(key)) is \(indefinite(record.kind)), which has no rows",
                                                          hint: "name a row of a shape that has them, as \"orders\".customer_id"))
                    continue
                }
                do throws(DrawError) {
                    _ = try Drawing.row(named: row, among: parts, said: quoted(key), fold: fold)
                } catch {
                    refusals.append(DocumentError.Refusal(key: key, edge: edge.index, reason: error.reason, message: error.message, hint: error.hint))
                }
            }
        }
        guard refusals.isEmpty else { throw DocumentError(refusals) }
    }

    /// The kind each edge's pill is: the first maker that stands for the pill's shape as the shape is. A shape no maker
    /// stands for until it's changed (a private one: a person made it so) is refused and left as it is, since making it
    /// what the pill needs (public) is the person's call, as for `canvas draw`; a kind no pill stands for is refused too.
    private func pillKinds(on copy: CanvasEditor) throws(DocumentError) -> [Int: ShapeKind] {
        let standIns = registry.standIns
        var kinds: [Int: ShapeKind] = [:]
        for edge in document.edges {
            guard let pill = edge.pill else { continue }
            let far = pill.standsFor ?? edge.to
            guard let id = ids[far], let record = copy.file.record(id) else { continue }
            if let chosen = standIns.makers.first(where: { standIns.admits($0, record) }) {
                kinds[edge.index] = chosen
                continue
            }
            // A maker that would stand for it once changed, asked of a copy and never written: what the shape lacks.
            let wanting = standIns.makers.first { maker in
                var probe = record
                return standIns.fulfil(maker, &probe)
            }
            if let wanting {
                // What the shape lacks is the person's to give it, said in the kind's word where it has one.
                let (lacks, ask) = standIns.needs(wanting).map { need in
                    ("which isn't \(need), and only \(indefinite(need)) shape can be stood for", "ask the user to make \(quoted(far)) \(need) (it's theirs to say)")
                } ?? ("which no pill stands for as it is", "ask the user whether \(quoted(far)) may be stood for (it's theirs to say)")
                throw DocumentError(key: far, edge: edge.index, reason: ScriptError.Reason.invalidValue.rawValue,
                                    message: "edges[\(edge.index)] goes through a pill for \(quoted(far)), \(lacks)", hint: "\(ask), or leave the edge out")
            }
            throw DocumentError(key: far, edge: edge.index, reason: ScriptError.Reason.invalidValue.rawValue,
                                message: "edges[\(edge.index)] goes through a pill for \(quoted(far)), \(indefinite(record.kind)), and no pill can stand for one",
                                hint: "canvas kinds says which kinds a pill can stand for (via); draw the edge straight")
        }
        return kinds
    }

    /// Every edge, a run a board: the pills edges make first, then those that share one, then the arrows drawn straight.
    private mutating func drawEdges(on copy: CanvasEditor, standIns kinds: [Int: ShapeKind]) throws(DocumentError) -> [Int: DrawChange] {
        var byBoard: [BoardID: [DrawDocument.Edge]] = [:]
        for edge in document.edges {
            let near = edge.pill.map { ($0.standsFor ?? edge.to) == edge.to ? edge.from : edge.to } ?? edge.from
            let board = boardOf[near] ?? top
            if edge.pill == nil, boardOf[edge.from] != boardOf[edge.to] {
                let stayed = [edge.from, edge.to].first { held[$0]?.contains(.in) == true }
                throw DocumentError(edge: edge.index, reason: ScriptError.Reason.severalBoards.rawValue,
                                    message: "edges[\(edge.index)] joins \(quoted(edge.from)) and \(quoted(edge.to)), which are on two boards"
                                        + (stayed.map { " (\(quoted($0)) is held \"in\")" } ?? ""),
                                    hint: "an edge between boards goes through a pill: give it place.pill")
            }
            byBoard[board, default: []].append(edge)
        }
        let rank: (DrawDocument.Edge) -> Int = { edge in edge.pill == nil ? 2 : edge.pill?.share != nil ? 1 : 0 }
        for board in boardOrder {
            let edges = (byBoard[board] ?? []).enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
            guard !edges.isEmpty else { continue }
            var lines: [String] = [], about: [Subject] = [], places: [Int: CGPoint] = [:], standing: [Int: ShapeID] = [:]
            for edge in edges {
                guard let from = ids[edge.from], let to = ids[edge.to] else { continue }
                let rows = (from: edge.fromRow.map(ShapeName.writtenRow) ?? "", to: edge.toRow.map(ShapeName.writtenRow) ?? "")
                var line = "\(Keyword.edge.rawValue) \(ShapeName.idMark)\(from)\(rows.from) -> \(ShapeName.idMark)\(to)\(rows.to)"
                // An arrow drawn already keeps its pill, which `placePills` moves to where the document says now: said here,
                // `in` would put it down as a new shape is, with room about it that a full frame doesn't have.
                let isDrawn = known[RecordKey.edge(edgeKeys[edge.index])].map { copy.file.record($0) != nil } ?? false
                if let pill = edge.pill {
                    let far = pill.standsFor ?? edge.to
                    if far == edge.to, let kind = kinds[edge.index] {
                        line += " \(EdgeKey.via.rawValue): \(kind.rawValue)"
                    } else if boardOf[edge.from] == boardOf[edge.to] {
                        throw DocumentError(edge: edge.index, reason: ScriptError.Reason.invalidValue.rawValue,
                                            message: "edges[\(edge.index)]'s pill stands for its start, \(quoted(edge.from)), which is on the board the pill is on",
                                            hint: "a pill stands for an edge's start only when the start is on another board")
                    }
                    // A sharer goes into the pill the host's own arrow goes into; one that names an end of its own, the near end's.
                    if let share = pill.share, let host = ids[share == far ? (far == edge.to ? edge.from : edge.to) : share] {
                        line += " \(EdgeKey.share.rawValue): \(ShapeName.idMark)\(host)"
                    } else {
                        var origin = CGPoint.zero
                        if !isDrawn, let container = pill.container, let holderID = ids[container] {
                            line += " in \(ShapeName.idMark)\(holderID)"
                            if let holder = document.node(container), !registry.boardOwningKinds.contains(holder.kind),
                               let box = copy.file.record(holderID)?.box { origin = box.origin }
                        }
                        if !isDrawn, let at = pill.at { places[lines.count + 1] = CGPoint(x: origin.x + at.x, y: origin.y + at.y) }
                    }
                }
                // Behind the shapes it passes, in the edge maker's own word, unless the edge's own properties say.
                if let behind = edge.behind, let key = registry.drawEdging?.line?.behind(registry), edge.props[key] == nil { line += " \(key): \(behind)" }
                let vocabulary = registry.drawEdging.flatMap { $0.kind(registry) }.map { KindVocabulary($0, in: registry) }
                var props = edge.props
                if let bend = edge.bend { props[Self.bendKey] = .number(bend) }
                for (key, value) in props.sorted(by: { $0.key < $1.key }) {
                    line += " \(key): \(DrawDocument.literal(value, takesText: vocabulary.map { Self.takesText(key, $0) } ?? false))"
                }
                // Its arrow deleted by a person: the edge is drawn anew into the pill still there, where and as they have it.
                if edge.pill?.share == nil, edge.pill != nil, let arrow = known[RecordKey.edge(edgeKeys[edge.index])],
                   editor.file.record(arrow) == nil, let pill = known[RecordKey.pill(edgeKeys[edge.index])], copy.file.board(containing: pill) == board {
                    standing[lines.count + 1] = pill
                } else if edge.pill?.share != nil, !isDrawn, let pill = ownPills[edge.index], copy.file.board(containing: pill) == board {
                    standing[lines.count + 1] = pill
                }
                lines.append(line)
                about.append(.edge(edge.index))
            }
            do throws(DrawError) {
                let result = try run(lines, about: about, on: board, places: places, standing: standing, in: copy)
                note(result, about: about)
            } catch {
                throw refusal(error, about: about)
            }
        }
        return edgeRows
    }

    /// A pill the record holds that no arrow runs into once the edges are drawn: a person deleted its arrow, and its edge was drawn
    /// elsewhere (another target, another pill, no pill). It goes, as one the run's own deletes leave with no arrow does; one
    /// locked or read-only stays, in the record (`writeRecord`).
    private mutating func dropForsakenPills(on copy: CanvasEditor) {
        let taken = Set(edgeRows.values.compactMap(\.standIn))
        var bound: [BoardID: Set<ShapeID>] = [:], going: [BoardID: Set<ShapeID>] = [:]
        for (text, shape) in (before?.shapes ?? [:]).sorted(by: { $0.key < $1.key }) where shape.key.hasPrefix(RecordKey.pill("")) {
            guard let uuid = UUID(uuidString: text), case let pill = ShapeID(uuid), !taken.contains(pill),
                  let board = copy.file.board(containing: pill), let record = copy.file.record(pill) else { continue }
            if bound[board] == nil {
                let context = ShapeContext(document: copy.file[board], registry: registry)
                bound[board] = Set(copy.file[board].shapes.flatMap { $0.boundShapes(in: context) })
            }
            if bound[board]?.contains(pill) == false, !registry.isReadOnly(record) {
                going[board, default: []].insert(pill)
                deletes.append((shape.key, pill))
            }
        }
        for (board, pills) in going.sorted(by: { $0.key.description < $1.key.description }) {
            copy.transact(on: board, DrawStyle.stepName) { transaction in transaction.byAgent = true; transaction.delete(pills) }
        }
    }

    /// What each node still needs or has wrong, read from a dry run of every node as it is once all is drawn.
    private mutating func audit(on copy: CanvasEditor) throws(DocumentError) {
        for board in boardOrder {
            let here = document.nodes.filter { boardOf[$0.key] == board }
            guard !here.isEmpty else { continue }
            let lines = here.map { "\($0.kind.rawValue) \(ShapeName.idMark)\(ids[$0.key]!)" }
            guard let result = try? run(lines, about: here.map { .node($0.key) }, on: board, dryRun: true, in: copy) else { continue }
            for row in result.changes {
                guard row.line >= 1, row.line <= here.count, let found = row.problems, !found.isEmpty else { continue }
                problems[here[row.line - 1].key] = found.compactMap { try? JSONValue(encoding: $0) }
            }
        }
    }

    /// The connector's attribute `place.bend` writes, as a script does.
    private static let bendKey = "bend"

    /// Each pill shown and put as the document says now: `place.pill.size` large where it says (what stands for its end shows
    /// it whole, or by its name again where the drawing had it whole and says no size now), in the frame `place.pill.in` names
    /// (or on its board), with `place.pill.at` from its top-left where the room it takes starts. A run that finds an edge drawn
    /// already places nothing, so a redraw whose cards moved would leave their pills where they were.
    ///
    /// Three ways, as the record is compared: the frame and each number of the place go where the document says where that
    /// isn't what it said last time, and else stay as the file has them, a person's move with them. A person's pill stays put.
    private mutating func placePills(on copy: CanvasEditor) throws(DocumentError) {
        let standIns = registry.standIns
        var byBoard: [BoardID: [(edge: Int, pill: AnyShapeRecord, container: ShapeID?, at: CGPoint?)]] = [:], seen: Set<ShapeID> = []
        for edge in document.edges {
            guard let pill = edge.pill, pill.share == nil, let id = ownPills[edge.index] ?? edgeRows[edge.index]?.standIn, !seen.contains(id), !isPersons(id),
                  var record = copy.file.record(id), let box = record.box, let board = copy.file.board(containing: id) else { continue }
            seen.insert(id)
            // Where its room starts from its box: a pill's own frame is its room; one showing what it stands for whole is not.
            var offset = CGPoint.zero
            let far = pill.standsFor ?? edge.to
            if let size = pill.size {
                guard let farID = ids[far], let original = copy.frame(inFile: farID)?.size,
                      let frame = standIns.showCard(&record, of: original, at: .fitting(size)) else {
                    throw DocumentError([.unshownSize(of: far, edge: edge)])
                }
                offset = CGPoint(x: frame.minX - box.minX, y: frame.minY - box.minY)
            } else if standIns.card(record) != nil, let keys = standIns.cardKeys(record.kind),
                      before?.shapes[id.description]?.wrote.props[keys.look] == record.propertiesJSON?[keys.look] {
                standIns.hideCard(&record)
            }
            var container: ShapeID?, origin = CGPoint.zero
            if let key = pill.container, let holder = document.node(key), let holderID = ids[key], !registry.boardOwningKinds.contains(holder.kind) {
                container = holderID
                origin = copy.file.record(holderID)?.box?.origin ?? .zero
            }
            var at = pill.at.map { CGPoint(x: origin.x + $0.x - offset.x, y: origin.y + $0.y - offset.y) }
            let said = DrawnPlace(at: pill.at.map { [Double($0.x - offset.x), Double($0.y - offset.y)] }, in: container?.description)
            saidPlaces[id] = said
            if let then = before?.shapes[id.description]?.said, let target = at, let was = then.at, let now = said.at, then.in == said.in,
               let had = editor.file.record(id), let old = had.box {
                // Where the file has it, along with its frame there. Where the run took that from the board it goes where the document
                // says, but for a locked one, which stays.
                let carried = moved(had.container, on: board, of: copy)
                if carried != nil || copy.isReadOnly(inFile: id) {
                    var left = DrawnState.Said()
                    (left.x, left.y, left.container) = (was[0] != now[0], was[1] != now[1], false)
                    saidOfPills[id] = left
                    let by = carried ?? .zero
                    at = CGPoint(x: left.x ? target.x : old.minX + by.x, y: left.y ? target.y : old.minY + by.y)
                    container = carried == nil ? record.container : had.container
                }
            }
            // In another frame its place line is another, and so is its width.
            if record.container != container, pill.size == nil {
                standIns.seat(&record, at: .file(container: container, board: board), in: copy.shapeContext)
            }
            let moves = at.map { record.container != container || box.origin != $0 } ?? false
            // A locked pill the document says another place for refuses the run, as a locked node does: placed nowhere, it
            // would read as placed, and stay.
            if moves, before?.shapes[id.description]?.said != said, copy.isReadOnly(inFile: id) || container.map(copy.isReadOnly(inFile:)) == true {
                throw DocumentError(edge: edge.index, reason: ScriptError.Reason.readOnly.rawValue,
                                    message: "the \(record.kind.rawValue) \(ShapeName.idMark)\(id) is read-only (locked, say), so it can't be moved",
                                    hint: "ask the user to unlock it, or keep its place as it was")
            }
            guard moves || record != copy.file.record(id) else { continue }
            byBoard[board, default: []].append((edge.index, record, container, at))
        }
        for (board, changes) in byBoard.sorted(by: { $0.key.description < $1.key.description }) {
            copy.transact(on: board, DrawStyle.stepName) { transaction in
                transaction.byAgent = true
                for change in changes {
                    let id = change.pill.id
                    if let now = transaction.document[id], now != change.pill { transaction.update(id) { $0 = change.pill } }
                    guard let at = change.at else { continue }
                    if transaction.document[id]?.container != change.container { transaction.setContainer(id, to: change.container) }
                    transaction.moveBox(id, to: at)
                }
            }
            // Against the file as it was, not the copy: a run may have nudged a pill that this puts back where it was.
            for change in changes where editor.file.record(change.pill.id) != copy.file.record(change.pill.id) { movedPills.insert(change.edge) }
        }
    }

    /// How far the run moved the container a shape was in, none for one on its board itself; `nil` where it took that from `board`.
    private func moved(_ container: ShapeID?, on board: BoardID, of copy: CanvasEditor) -> CGPoint? {
        guard let container else { return .zero }
        guard let from = editor.file.record(container)?.box, let to = copy.file[board][container]?.box else { return nil }
        return CGPoint(x: to.minX - from.minX, y: to.minY - from.minY)
    }

    /// The drawing's containers put under its other shapes on each board, each with what it holds, where they aren't already: an
    /// arrow behind the shapes is over the containers under its ends (their surfaces would hide it) and so over whatever lies lower
    /// than those. Nodes are drawn in the document's order, and a redraw's new container comes in on top of cards drawn before
    /// it. Only the drawing's own are moved: a person's shapes stay where they put them in the stack.
    private func stackContainers(on copy: CanvasEditor) {
        guard document.edges.contains(where: { $0.behind == true }) else { return }
        let pills = Set(edgeRows.values.compactMap(\.standIn))
        for board in boardOrder {
            let here = document.nodes.filter { boardOf[$0.key] == board }
            let containers = Set(here.filter { registry.containingKinds.contains($0.kind) }.compactMap { ids[$0.key] })
            guard !containers.isEmpty else { continue }
            let cards = Set(here.compactMap { ids[$0.key] }).union(pills).subtracting(containers)
            copy.transact(on: board, DrawStyle.stepName) { transaction in
                transaction.byAgent = true
                guard var lowest = transaction.document.shapes.first(where: { cards.contains($0.id) })?.id else { return }
                for container in transaction.document.shapes.map(\.id).filter(containers.contains) {
                    guard let at = transaction.document.index(of: container), let card = transaction.document.index(of: lowest), at > card else { continue }
                    transaction.move(container, below: lowest)
                    // The lowest card is one it brought along now, if it holds any (a container that can't move, locked say, brings none).
                    guard let now = transaction.document.index(of: container), let old = transaction.document.index(of: lowest), now < old else { continue }
                    let shapes = transaction.document.shapes
                    if let first = (now + 1..<old).first(where: { cards.contains(shapes[$0].id) }) { lowest = shapes[first].id }
                }
            }
        }
    }

    /// Every issue of the drawing's shapes as the copy leaves them, once: each node's, then each edge's arrow's and pill's, by
    /// key or edge. What a phase said of them mid-way is left out (a phase brings what a later one mends: a relationship's row
    /// empty until the edges are drawn), and so is what a shape still needs (a node's `problems` say it). What a run brought to
    /// a shape that isn't the drawing's is kept as it was said.
    private mutating func sayIssues(on copy: CanvasEditor) {
        var drawn: [ShapeID: (key: String?, edge: Int?)] = [:], order: [ShapeID] = []
        func own(_ id: ShapeID, key: String?, edge: Int?) {
            guard drawn[id] == nil else { return }
            drawn[id] = (key, edge)
            order.append(id)
        }
        for node in document.nodes { if let id = ids[node.key] { own(id, key: node.key, edge: nil) } }
        for edge in document.edges {
            guard let row = edgeRows[edge.index] else { continue }
            if let arrow = row.arrow { own(arrow, key: nil, edge: edge.index) }
            if let pill = row.standIn { own(pill, key: nil, edge: edge.index) }
        }
        warnings.removeAll { warning in warning.about.map { drawn[$0] != nil } ?? false }
        drawnIssues = []
        var contexts: [BoardID: ShapeContext] = [:]
        for id in order {
            guard let board = copy.file.board(containing: id), let owner = drawn[id] else { continue }
            let key = owner.key, edge = owner.edge
            if contexts[board] == nil { contexts[board] = copy.shapeContext.over(copy.contents(of: board)) }
            guard let shapes = contexts[board], let record = shapes.shape(id) else { continue }
            let found = registry.drawCheck.map { $0.check(record, shapes) }
                ?? registry.schemaViolations(of: record).map { DrawIssue($0.message, field: $0.property) }
            drawnIssues.append(DocumentAftermath.Drawn(id: id, key: key, edge: edge, said: found))
            for issue in found where !issue.isIncomplete {
                let severity: DrawWarning.Severity = issue.isError ? .error : .warning
                let name = key.map(quoted) ?? "edges[\(edge ?? 0)]"
                warnings.append((id, DocumentResult.Warning(key: key, edge: edge, message: "\(name): \(keyed(issue.message))",
                                                            severity: severity.rawValue, attribute: issue.field)))
            }
        }
    }

    /// What there is to say of the attributes written again, by key; what a phase said of them mid-way went with its issues.
    private mutating func sayAttributes(_ found: [DrawWarning]) {
        let keys = Dictionary(ids.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let edges = Dictionary(edgeRows.compactMap { index, row in row.arrow.map { ($0, index) } }, uniquingKeysWith: { first, _ in first })
        for warning in found {
            warnings.append((warning.about, DocumentResult.Warning(key: warning.about.flatMap { keys[$0] }, edge: warning.about.flatMap { edges[$0] }, message: keyed(warning.message),
                                                                   severity: warning.severity.rawValue, attribute: warning.attribute, hint: warning.hint)))
        }
    }

    /// The drawing's record as the copy leaves it: every node's shape, every edge's arrow and the pill it made, each with what
    /// it is now.
    private func writeRecord(on copy: CanvasEditor, edges: [Int: DrawChange]) {
        var record = DrawingRecord(board: top.description)
        var said = whatIsSaid(on: copy, edges: edges)
        let gave = Dictionary(document.nodes.compactMap { node in ids[node.key].map { ($0, node.props.keys.filter { $0 != LanguageKey.size.rawValue }.sorted()) } },
                              uniquingKeysWith: { first, _ in first })
        // Of a pill left where the file has it, the record keeps what was there before (a person's move stays one).
        for (id, left) in saidOfPills {
            said[id]?.x = left.x
            said[id]?.y = left.y
            said[id]?.container = left.container
        }
        func keep(_ id: ShapeID, _ key: String) {
            guard var state = DrawnState.of(id, in: copy.file, registry: registry) else { return }
            if let then = before?.shapes[id.description]?.wrote, let shape = editor.file.record(id), let now = DrawnState.of(id, in: editor.file, registry: registry) {
                var carried = CGPoint.zero
                if let holder = shape.container, now.container == state.container, let was = editor.file.record(holder)?.box, let after = copy.file.record(holder)?.box {
                    carried = CGPoint(x: after.minX - was.minX, y: after.minY - was.minY)
                }
                state = state.keeping(then, before: now, of: shape, reading: registry.boardCodec, said: said[id] ?? DrawnState.Said(), carried: carried)
            }
            state.rows = writtenRows[id]
            record.shapes[id.description] = DrawingRecord.Shape(key: key, wrote: state)
            record.shapes[id.description]?.said = saidPlaces[id] ?? before?.shapes[id.description]?.said
            record.shapes[id.description]?.gave = gave[id] ?? before?.shapes[id.description]?.gave
        }
        for node in document.nodes { if let id = ids[node.key] { keep(id, node.key) } }
        // A pill under the key of the edge that makes it (no share), before any edge that shares it: what a later apply checks
        // a sharer's arrow against.
        let makersFirst = document.edges.filter { $0.pill != nil && $0.pill?.share == nil } + document.edges.filter { !($0.pill != nil && $0.pill?.share == nil) }
        for edge in makersFirst {
            guard let row = edges[edge.index] else { continue }
            if let arrow = row.arrow { keep(arrow, RecordKey.edge(edgeKeys[edge.index])) }
            if let pill = (edge.pill?.share == nil ? ownPills[edge.index] : nil) ?? row.standIn, !isPersons(pill), record.shapes[pill.description] == nil { keep(pill, RecordKey.pill(edgeKeys[edge.index])) }
        }
        // A pill left standing (locked) stays the drawing's; one left for an arrow a person drew is the person's from then on.
        var theirArrows: [BoardID: Set<ShapeID>] = [:]
        for (text, shape) in before?.shapes ?? [:] where shape.key.hasPrefix(RecordKey.pill("")) {
            guard let uuid = UUID(uuidString: text), record.shapes[text] == nil, let board = copy.file.board(containing: ShapeID(uuid)) else { continue }
            if theirArrows[board] == nil {
                let context = ShapeContext(document: copy.file[board], registry: registry)
                let others = copy.file[board].shapes.filter { record.shapes[$0.id.description] == nil && before?.shapes[$0.id.description] == nil }
                theirArrows[board] = Set(others.flatMap { $0.boundShapes(in: context) })
            }
            if theirArrows[board]?.contains(ShapeID(uuid)) == false { keep(ShapeID(uuid), shape.key) }
        }
        // What a draw run joined stays the drawing's, as it is now, while the file holds it.
        for (text, shape) in before?.shapes ?? [:] {
            guard let uuid = UUID(uuidString: text), RecordKey.isJoined(shape.key, ShapeID(uuid)), record.shapes[text] == nil else { continue }
            keep(ShapeID(uuid), shape.key)
        }
        let name = name, records = records
        copy.transact(on: copy.board, DrawStyle.stepName) { transaction in
            transaction.byAgent = true
            records.write(name, record, &transaction)
        }
    }

    /// What the document says of each shape of the drawing: its node's, its edge's arrow's, and of a pill's what its maker's
    /// `place.pill` does.
    private func whatIsSaid(on copy: CanvasEditor, edges: [Int: DrawChange]) -> [ShapeID: DrawnState.Said] {
        var all: [ShapeID: DrawnState.Said] = [:]
        for node in document.nodes {
            guard let id = ids[node.key] else { continue }
            var said = DrawnState.Said()
            said.props = Set(node.props.keys)
            said.rows = (writtenRows[id] ?? [:]).mapValues(Set.init)
            said.kind = true
            let held = self.held[node.key] ?? []
            said.board = !held.contains(.in)
            said.container = node.container != nil && !held.contains(.in)
            said.x = node.place?.at != nil && !held.contains(.at)
            said.y = said.x
            said.size = (node.place?.size != nil || node.props[LanguageKey.size.rawValue] != nil) && !held.contains(.size)
            all[id] = said
        }
        for edge in document.edges {
            guard let row = edges[edge.index] else { continue }
            if let arrow = row.arrow {
                var said = DrawnState.Said()
                said.props = Set(edge.props.keys)
                if edge.bend != nil { said.props.insert(Self.bendKey) }
                all[arrow] = said
            }
            if let spec = edge.pill, spec.share == nil, let pill = ownPills[edge.index] ?? row.standIn {
                var said = DrawnState.Said()
                said.board = true
                said.container = spec.container != nil
                said.x = spec.at != nil
                said.y = said.x
                if spec.size != nil, let record = copy.file.record(pill), let keys = registry.standIns.cardKeys(record.kind) {
                    said.props = [keys.look]
                    said.size = true
                }
                all[pill] = said
            }
        }
        return all
    }

    // MARK: Saying it

    private mutating func note(_ result: DrawResult, about: [Subject]) {
        attributes += result.attributes
        for row in result.changes {
            guard row.line >= 1, row.line <= about.count else { continue }
            switch about[row.line - 1] {
            case .node(let key):
                if row.from == nil, row.id == ids[key]?.description { nodeRows[key, default: []].append(row) }
            case .edge(let index):
                if row.from != nil || row.arrow != nil { edgeRows[index] = row }
            }
        }
        for warning in result.warnings {
            // A count of the shapes past the twenty a run said is of one phase's, whose issues a later phase may mend: what the
            // drawing's shapes have is said at the end (`sayIssues`), and a query lists every issue.
            if warning.countsMore { continue }
            let subject = warning.line.flatMap { $0 >= 1 && $0 <= about.count ? about[$0 - 1] : nil }
            var key: String?, edge: Int?
            switch subject {
            case .node(let found)?: key = found
            case .edge(let index)?: edge = index
            case nil: break
            }
            let message = keyed(warning.message)
            let said = "\(key ?? "")|\(edge.map(String.init) ?? "")|\(message)"
            guard !warned.contains(said) else { continue }
            warned.insert(said)
            warnings.append((warning.about, DocumentResult.Warning(key: key, edge: edge, message: message, severity: warning.severity.rawValue,
                                                                   attribute: warning.attribute, hint: warning.hint)))
        }
    }

    /// A run's refusal as the document's: each problem with the key of its line's node, or its edge's place.
    private func refusal(_ error: DrawError, about: [Subject]) -> DocumentError {
        let each = error.errors.isEmpty ? [error] : error.errors
        return DocumentError(each.map { problem in
            var key: String?, edge: Int?
            if let line = problem.line, line >= 1, line <= about.count {
                switch about[line - 1] {
                case .node(let found): key = found
                case .edge(let index): edge = index
                }
            }
            return DocumentError.Refusal(key: key, edge: edge, reason: problem.reason, message: keyed(problem.message),
                                         hint: problem.hint.map(keyed), column: problem.column, length: problem.length)
        })
    }

    /// A message with each id it names of the document's shapes said as that node's key.
    private func keyed(_ message: String) -> String { Draw.keyed(message, keysByID) }

    private var keysByID: [ShapeID: String] {
        if let made = reversed.keys { return made }
        let found = keys(of: ids)
        reversed.keys = found
        return found
    }

    private func verdicts(copy: CanvasEditor, current: [ShapeID: DrawnState], edges: [Int: DrawChange], dryRun: Bool) -> DocumentResult {
        var nodes: [DocumentResult.NodeVerdict] = []
        for node in document.nodes {
            guard let id = ids[node.key] else { continue }
            let rows = nodeRows[node.key] ?? []
            let did = made.contains(id) ? "created" : settledAttributes.contains(id) || rows.contains(where: { $0.did != .unchanged }) ? "updated" : "unchanged"
            var overrode: [String]?
            if let then = before?.shapes[id.description]?.wrote, let now = current[id], let shape = editor.file.record(id),
               let after = DrawnState.of(id, in: copy.file, registry: registry) {
                let theirs = now.changes(since: then, of: shape, reading: registry.boardCodec), ours = Set(after.changes(from: now))
                let both = theirs.filter(ours.contains)
                if !both.isEmpty { overrode = both }
            }
            nodes.append(DocumentResult.NodeVerdict(key: node.key, did: did, id: dryRun && made.contains(id) ? nil : id.description,
                                                    at: copy.frame(inFile: id), overrode: overrode, problems: problems[node.key]))
        }
        let edgeVerdicts = document.edges.compactMap { edge -> DocumentResult.EdgeVerdict? in
            guard let row = edges[edge.index] else { return nil }
            let did = switch row.did {
            case .connected, .created: "created"
            case .unchanged: movedPills.contains(edge.index) || row.arrow.map(settledAttributes.contains) == true ? "updated" : "unchanged"
            default: "updated"
            }
            let fresh = row.did == .connected
            return DocumentResult.EdgeVerdict(edge: edge.index, from: edge.from, to: edge.to, did: did,
                                              id: dryRun && fresh ? nil : row.arrow?.description, via: row.via)
        }
        // Only what went: a pill a person's arrow holds stays.
        let deleted = deletes.filter { gone in (document.node(gone.key).map { ids[$0.key] != gone.id } ?? true) && copy.file.record(gone.id) == nil }
            .map { DocumentResult.Deleted(key: $0.key, id: $0.id.description) }
        let board = top.owner.flatMap { copy.file.record($0) }.flatMap { registry.drawNaming?.name($0, registry) }
        var result = DocumentResult(drawing: name, dryRun: dryRun ? true : nil, on: DrawBoardSaid(board: top.description, title: board),
                                    nodes: nodes, edges: edgeVerdicts, deleted: deleted, warnings: warnings.map(\.said))
        // What the file answers once the drawing is in it is said then (`laterIssues`); nothing comes after a dry run, whose copy
        // answers here and now.
        if !drawnIssues.isEmpty, registry.drawCheck != nil || registry.drawLateReporting != nil {
            let keyOf = keysByID, after = DocumentAftermath(drawn: drawnIssues, keyed: { Draw.keyed($0, keyOf) })
            if dryRun { result.warnings += after.late(in: copy) } else { result.aftermath = after }
        }
        return result
    }
}

private final class Reversed {
    var keys: [ShapeID: String]?
}

extension DrawError {
    /// The name a value wrote that this is about (`DrawTextLookup`): what a document's run puts off when it names a node not
    /// written yet.
    var lookedFor: String? {
        get { lookedForName }
        set { lookedForName = newValue }
    }
}
