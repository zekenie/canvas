import Canvas
import Connections
import Draw
import LineRows
import Mentions
import TextEditing
import Titles
import Topology

// The file's tables, classes, APIs and databases by name: what a key's `→` that names a table, an API's path that names a table's
// and a call that names whose it is are found by. Shared by the kit's parts. What can be called, written or read is asked of the kinds'
// ports, so a kind added is among them with nothing said of it here.

/// The file's tables, classes, APIs and databases by name: the lists kept until the file changes (`editor.revision`), so a keystroke
/// on a board of thousands of shapes reads a list. Nearest first: one in the shape's own container (a table's database, `billing`
/// beside `shop` on one board), then out from it, then on its board, then any other.
@MainActor
final class KitNames {
    unowned let editor: CanvasEditor
    private var revision = -1
    private var keptTables: [(id: ShapeID, name: String, board: BoardID)] = []
    /// The classes, the APIs, the tables and the databases by what a person calls each (`Called`), so a name typed is looked up, not
    /// looked for, however many the file has.
    private var keptCalled: [Called: [(id: ShapeID, name: String)]] = [:]
    private var keptCallables: [Callable] = []
    private var callablesRevision = -1
    /// What is written or read as a whole (a table), each with its kind.
    private var keptStores: [(id: ShapeID, name: String, board: BoardID, kind: ShapeKind)] = []
    /// The kinds a person calls by name: the kit's cards with rows, a database and a state.
    private let named: [ShapeKind]
    /// What a call may end at by the kinds' ports: their rows, a shape as a whole, or both.
    private let takesCalls: [ShapeKind: (rows: Bool, whole: Bool)]
    /// The relations besides calls that may end at a shape of each kind as a whole, by their ports.
    private let stores: [ShapeKind: Set<ChannelID>]

    /// Something of the file that can be called: an endpoint, a class's method, or a class as a whole.
    struct Callable {
        let address: PartAddress
        let board: BoardID
        /// What it's called alone: `POST /v1/refunds`, `create`, `RefundsService`.
        let name: String
        /// What the shape it's a row of is called, "" for a class as a whole.
        let shape: String
        /// Whether its name is read after its shape's wherever it's listed (a method, `RefundsService.create`).
        let isReadWithShape: Bool
        /// What its kind is called ("class"), which a list says after a shape that's called as a whole.
        let kindWord: String

        /// As a line writes it: `Stripe API.POST /v1/refunds`, `RefundsService.create`, `RefundsService`.
        var written: String { shape.isEmpty ? name : "\(shape).\(name)" }
        /// As a list says it, and what it says after.
        var label: String { isReadWithShape ? written : name }
        var detail: String { shape.isEmpty ? kindWord : isReadWithShape ? "" : shape }
    }

    /// What a person calls one of a kind: its name in small letters, an API's without its "API" (`Stripe` of `Stripe API`).
    private struct Called: Hashable {
        var kind: ShapeKind
        var name: String

        init(_ kind: ShapeKind, _ name: String) {
            self.kind = kind
            let small = name.lowercased()
            self.name = kind == API.kind && small.hasSuffix(" api") ? String(small.dropLast(4)) : small
        }
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        let registry = editor.registry
        // Not a kind that stands for others (a reference): its ports are theirs.
        let kinds = registry.kinds.filter { !registry.standIns.kinds.contains($0) }
        named = kinds.filter { registry.definition(for: $0) is any KitRowsCard || $0 == Database.kind || $0 == MachineState.kind }
        func ending(_ channel: ChannelID, at kind: ShapeKind) -> (rows: Bool, whole: Bool)? {
            let rows = registry.takesOnParts(kind, channel, as: .target), whole = registry.takesAsWhole(kind, channel, as: .target)
            return rows || whole ? (rows, whole) : nil
        }
        takesCalls = Dictionary(uniqueKeysWithValues: kinds.compactMap { kind in ending(Calls.id, at: kind).map { (kind, $0) } })
        stores = Dictionary(uniqueKeysWithValues: kinds.compactMap { kind in
            let relations = Set([Writes.id, Reads.id].filter { ending($0, at: kind)?.whole == true })
            return relations.isEmpty ? nil : (kind, relations)
        })
    }

    /// The file's boards, the one shown first: the order every list is in.
    private var boards: [BoardID] {
        let shown = editor.board
        return [shown] + editor.file.everyBoard.filter { $0 != shown }.sorted { ($0.owner?.description ?? "") < ($1.owner?.description ?? "") }
    }

    private func read() {
        guard revision != editor.revision else { return }
        revision = editor.revision
        let file = editor.file, registry = editor.registry, named = Set(named)
        keptTables = []
        keptCalled = [:]
        keptStores = []
        for board in boards {
            for record in file[board].shapes {
                let kind = record.kind
                guard named.contains(kind) || stores[kind] != nil, let name = registry.title(of: record) else { continue }
                if kind == DatabaseTable.kind { keptTables.append((record.id, name, board)) }
                if stores[kind] != nil { keptStores.append((record.id, name, board, kind)) }
                if named.contains(kind) { keptCalled[Called(kind, name), default: []].append((record.id, name)) }
            }
        }
    }

    /// What can be called in the file, of the shapes that have a name, the board shown's first: each API's endpoints, an endpoint
    /// standing alone (its name as its API's), and each class with its methods after it. Every row of every one of them, so it's read when
    /// a call is typed and not with the names.
    private var callables: [Callable] {
        guard callablesRevision != editor.revision else { return keptCallables }
        callablesRevision = editor.revision
        let file = editor.file, registry = editor.registry
        keptCallables = []
        for board in boards {
            for record in file[board].shapes {
                guard let takes = takesCalls[record.kind], let name = registry.title(of: record) else { continue }
                let kindWord = registry.label(of: record.kind).name.lowercased()
                // Itself where it's called as a whole, then its rows that stand alone.
                if takes.whole {
                    keptCallables.append(Callable(address: PartAddress(record.id), board: board, name: name, shape: "", isReadWithShape: false, kindWord: kindWord))
                }
                for part in takes.rows ? registry.parts(of: record) ?? [] : [] where part.standsAlone {
                    keptCallables.append(Callable(address: PartAddress(record.id, part: part.id), board: board, name: part.name, shape: name,
                                                  isReadWithShape: part.isReadWithShape, kindWord: kindWord))
                }
            }
        }
        return keptCallables
    }

    /// Every table of the file that has a name, the board shown's first, then the root's, then the others': what an API's path
    /// segment offers.
    var tables: [(id: ShapeID, name: String, board: BoardID)] {
        read()
        return keptTables
    }

    /// What `relation` (writes, reads) may end at in the file, of the shapes that have a name, in the same order: its tables.
    func stores(on relation: ChannelID) -> [(id: ShapeID, name: String, board: BoardID)] {
        read()
        return keptStores.filter { stores[$0.kind]?.contains(relation) == true }.map { ($0.id, $0.name, $0.board) }
    }

    /// What a call from `row` of `shape` may go to: all that can be called but the row itself, and the shape it's a row of as a whole.
    /// What its line offers and what its words name are both of these.
    func callables(from row: PartID?, of shape: ShapeID) -> [Callable] {
        callables.filter { $0.address.shape != shape || $0.address.part != nil && $0.address.part != row }
    }

    /// Of `candidates`, the one nearest `shape`: the one in the innermost of `shape`'s containers that holds any of them (its table's
    /// database first), else one on its board, else one on the board shown, each tie by id, so it's the same wherever it's asked.
    func nearest(_ candidates: [ShapeID], to shape: ShapeID) -> ShapeID? {
        guard candidates.count > 1 else { return candidates.first }
        let file = editor.file, kinds = editor.registry.containingKinds
        let board = file.board(containing: shape)
        let chain = board.map { file[$0].containers(of: shape, containingKinds: kinds) } ?? []
        func rank(_ id: ShapeID) -> Int {
            guard let board, file.board(containing: id) == board else { return file.board(containing: id) == editor.board ? chain.count + 1 : chain.count + 2 }
            let theirs = file[board].containers(of: id, containingKinds: kinds)
            return chain.firstIndex(where: theirs.contains) ?? chain.count
        }
        return candidates.map { (id: $0, rank: rank($0)) }.min { ($0.rank, $0.id.description) < ($1.rank, $1.id.description) }?.id
    }

    /// The table called `name` nearest `shape` (`nearest`) on its board, else on another board a pill can stand for as it is
    /// (`FarVerdicts`: a public one, not a private one, which typing never makes public); what a key's `→` names. The first in
    /// the board order of two alike on other boards, a reachable one over one that is not. Nil where none can be reached, so a
    /// key to it stays plain words and the row commits.
    func tableNamed(_ name: String, besides shape: ShapeID) -> ShapeID? { reached(titled(name, among: tables), from: shape) }

    /// The same of what `relation` may end at: what its line names after `writes` or `reads`. One that can't be reached where no other can
    /// be, so the line is refused, its words kept, never emptied without a word.
    func storeNamed(_ name: String, on relation: ChannelID, besides shape: ShapeID) -> ShapeID? {
        let alike = titled(name, among: stores(on: relation))
        return reached(alike, from: shape) ?? alike.first?.id
    }

    /// Those of `shapes` called `name`, as `canvas draw` finds a table by its title: with its whitespace folded.
    private func titled(_ name: String, among shapes: [(id: ShapeID, name: String, board: BoardID)]) -> [(id: ShapeID, board: BoardID)] {
        let folded = TitleProperty.folded(name) ?? name
        return shapes.filter { $0.name == folded }.map { ($0.id, $0.board) }
    }

    /// Every shape a person may mean by `name` typed at `shape`: of each kind that's called by name, the one `owner` finds.
    func owners(called name: String, near shape: ShapeID) -> [ShapeID] { named.compactMap { owner(called: name, $0, near: shape) } }

    /// The class, API, table or database a person means by `name` typed at `shape`: the nearest (`nearest`) called exactly so, else
    /// called so but for its capitals, and an API with its "API" or without it (`Stripe` of `Stripe API`, never of `Stripes`), on any
    /// board, whatever it takes to reach it there (a private one is there too). A state is one only where it's in what `shape` is in, its
    /// frame, or loose on its board, or joined to it by moves, or beside one that is: a `failed` elsewhere is another machine's.
    func owner(called name: String, _ kind: ShapeKind, near shape: ShapeID) -> ShapeID? {
        read()
        let folded = TitleProperty.folded(name) ?? name
        var alike = keptCalled[Called(kind, folded)] ?? []
        if kind == MachineState.kind {
            let beside = alike.filter { isBeside($0.id, shape) }
            if beside.isEmpty, !alike.isEmpty {
                let machine = machine(of: shape)
                alike.removeAll { state in !machine.contains { $0 == state.id || isBeside(state.id, $0) } }
            } else {
                alike = beside
            }
        }
        let exact = alike.filter { $0.name == folded }
        return nearest((exact.isEmpty ? alike : exact).map(\.id), to: shape)
    }

    /// The states of the board joined to `id` by moves, either way and through others, itself among them: one machine, whatever holds each.
    private func machine(of id: ShapeID) -> Set<ShapeID> {
        var found: Set<ShapeID> = [id], next = [id]
        while let state = next.popLast(), let topology = editor.topology {
            for edge in topology.edges(of: state, .either) where edge.isConnection {
                let other = edge.source == state ? edge.target : edge.source
                if editor.document[other]?.kind == MachineState.kind, found.insert(other).inserted { next.append(other) }
            }
        }
        return found
    }

    private func isBeside(_ id: ShapeID, _ shape: ShapeID) -> Bool {
        editor.document[id] != nil && editor.shapeContext.container(of: id) == editor.shapeContext.container(of: shape)
    }

    /// What `words` typed in the line of a call from `row` of `shape` name, found as a relation's table is (`storeNamed`), of what that call
    /// may go to: its shape's name, a dot and its own, or its own name alone, called exactly so, else but for its capitals. Where they name
    /// nothing it may go to, the row itself or what can't be reached, if they name one, so the line is refused, its words kept.
    func callable(named words: String, from row: PartID?, of shape: ShapeID) -> PartAddress? {
        let folded = words.split(whereSeparator: \.isWhitespace).joined(separator: " "), small = folded.lowercased()
        let offered = callables(from: row, of: shape)
        let tiers: [(Callable) -> Bool] = [{ $0.written == folded }, { $0.name == folded }, { $0.written.lowercased() == small }, { $0.name.lowercased() == small }]
        for tier in tiers {
            let alike = offered.filter(tier)
            if let found = reached(alike.map { ($0.address.shape, $0.board) }, from: shape) { return alike.first { $0.address.shape == found }?.address }
        }
        // Its own class is nothing a method calls.
        return tiers.lazy.compactMap { tier in self.callables.first { tier($0) && $0.address != PartAddress(shape) } }.first?.address
    }

    /// Of shapes called alike, the nearest `shape` on its board, else the first on another board a pill can stand for as it is.
    private func reached(_ alike: [(id: ShapeID, board: BoardID)], from shape: ShapeID) -> ShapeID? {
        let board = editor.file.board(containing: shape)
        let here = alike.filter { $0.board == board }.map(\.id)
        if let nearest = nearest(here, to: shape) { return nearest }
        guard !alike.isEmpty else { return nil }
        let verdicts = FarVerdicts(editor)
        return alike.first { verdicts.reads($0.id) }?.id
    }

    /// `found` as a line's list offers it beside `shape`: only what a line can go to as it is (`FarVerdicts.reads`); two that would say
    /// the same each with where it is after it (Mentions' place: `billing`, a board's name), so a pick is of the one picked; and of
    /// those that say the same still, the one typing would bind (`nearest`). What a key's `→` and a relation's line both list by.
    func offered(_ found: [(id: ShapeID, offer: LineOffer)], near shape: ShapeID) -> [LineOffer] {
        // Each shape is asked of once, however many of its rows are offered.
        let verdicts = FarVerdicts(editor), shapes = Set(found.map(\.id)), read = shapes.filter(verdicts.reads)
        var found = read.count == shapes.count ? found : found.filter { read.contains($0.id) }
        /// Those of `places` in the list that say the same as another does.
        func alike(_ places: [Int]) -> [[Int]] {
            var said: [Said: [Int]] = [:]
            for place in places { said[Said(found[place].offer.completion), default: []].append(place) }
            return said.values.filter { $0.count > 1 }
        }
        let same = alike(Array(found.indices)).flatMap { $0 }
        guard !same.isEmpty else { return found.map(\.offer) }
        let places = Dictionary(uniqueKeysWithValues: Set(same.map { found[$0].id }).map { ($0, editor.mentions?.place(ofShape: $0)?.text ?? "") })
        for index in same {
            let detail = found[index].offer.completion.detail, place = places[found[index].id] ?? ""
            guard !place.isEmpty, !detail.hasSuffix(place) else { continue }
            found[index].offer.completion.detail = detail.isEmpty ? place : "\(detail) · \(place)"
        }
        var dropped: Set<Int> = []
        for group in alike(same) {
            let kept = nearest(group.map { found[$0].id }, to: shape)
            dropped.formUnion(group.filter { found[$0].id != kept })
        }
        return found.indices.filter { !dropped.contains($0) }.map { found[$0].offer }
    }

    /// What an offer says in a list, and what a pick of it writes.
    private struct Said: Hashable {
        let label, detail, insert: String

        init(_ completion: CaretCompletion) {
            (label, detail, insert) = (completion.label, completion.detail, completion.insert)
        }
    }
}

extension FarVerdicts {
    /// Whether a line can go to `shape` as it is: one on the board shown, or one a pill can stand for (a public one, not a private one,
    /// which typing never makes public).
    func reads(_ shape: ShapeID) -> Bool {
        switch verdict(of: shape) {
        case .here, .reads: true
        case .fulfils, .cannot: false
        }
    }
}

extension KitNames: EditorService {}
