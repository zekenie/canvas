import Canvas
import Draw
import Titles

// The file's tables, classes, APIs and databases by name: what a key's `→` that names a table, an API's path that names a table's
// and a call that names whose it is are found by. Shared by the kit's parts.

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
    }

    private func read() {
        guard revision != editor.revision else { return }
        revision = editor.revision
        let file = editor.file, registry = editor.registry, shown = editor.board
        let boards = [shown] + file.everyBoard.filter { $0 != shown }.sorted { ($0.owner?.description ?? "") < ($1.owner?.description ?? "") }
        keptTables = []
        keptCalled = [:]
        for board in boards {
            for record in file[board].shapes {
                switch record.kind {
                case DatabaseTable.kind, CodeClass.kind, API.kind, Database.kind:
                    guard let name = registry.title(of: record) else { continue }
                    if record.kind == DatabaseTable.kind { keptTables.append((record.id, name, board)) }
                    keptCalled[Called(record.kind, name), default: []].append((record.id, name))
                default: continue
                }
            }
        }
    }

    /// Every table of the file that has a name, the board shown's first, then the root's, then the others': what an API's path
    /// segment offers.
    var tables: [(id: ShapeID, name: String, board: BoardID)] {
        read()
        return keptTables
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
    func tableNamed(_ name: String, besides shape: ShapeID) -> ShapeID? {
        read()
        // As `canvas draw` finds a table by its title: with its whitespace folded.
        let folded = TitleProperty.folded(name) ?? name
        return reached(keptTables.filter { $0.name == folded }.map { ($0.id, $0.board) }, from: shape)
    }

    /// The class, API, table or database a person means by `name` typed at `shape`: the nearest (`nearest`) called exactly so, else
    /// called so but for its capitals, and an API with its "API" or without it (`Stripe` of `Stripe API`, never of `Stripes`), on any
    /// board, whatever it takes to reach it there (a private one is there too).
    func owner(called name: String, _ kind: ShapeKind, near shape: ShapeID) -> ShapeID? {
        read()
        let folded = TitleProperty.folded(name) ?? name
        let alike = keptCalled[Called(kind, folded)] ?? [], exact = alike.filter { $0.name == folded }
        return nearest((exact.isEmpty ? alike : exact).map(\.id), to: shape)
    }

    /// Of shapes called alike, the nearest `shape` on its board, else the first on another board a pill can stand for as it is.
    private func reached(_ named: [(id: ShapeID, board: BoardID)], from shape: ShapeID) -> ShapeID? {
        let board = editor.file.board(containing: shape)
        let here = named.filter { $0.board == board }.map(\.id)
        if let nearest = nearest(here, to: shape) { return nearest }
        guard !named.isEmpty else { return nil }
        let verdicts = FarVerdicts(editor)
        return named.first { found in
            switch verdicts.verdict(of: found.id) {
            case .here, .reads: true
            case .fulfils, .cannot: false
            }
        }?.id
    }
}

extension KitNames: EditorService {}
