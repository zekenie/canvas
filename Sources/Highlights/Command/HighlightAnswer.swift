import Canvas
import Draw
import Find
import Neighbors
import Queries
import Topology

/// What `canvas highlight` came to: what is pointed at, what the person sees of it, and what it leads to, where that was asked for. A shape is
/// said as a query's row says it, so one can be asked about next.
struct HighlightAnswer: Encodable, Sendable {
    struct Shown: Encodable, Sendable {
        var shows: String
        var showsPath: [String]
    }

    /// Something pointed at: its shape, and which part of it where it isn't the whole.
    struct Thing: Encodable, Sendable {
        var shape: QueryRow
        var row: String?
        var words: String?

        private enum Key: String, CodingKey { case row, words }

        func encode(to encoder: any Encoder) throws {
            try shape.encode(to: encoder)
            var part = encoder.container(keyedBy: Key.self)
            try part.encodeIfPresent(row, forKey: .row)
            try part.encodeIfPresent(words, forKey: .words)
        }
    }

    /// Where the view is, or is headed.
    enum View: String, Encodable, Sendable {
        case moved, stayed, label, later
    }

    /// What it leads to one way.
    struct Reach: Encodable, Sendable {
        /// How many there are, listed or not.
        var count: Int
        /// The first of them.
        var nearest: [Reached]
        /// How many of them can't be seen from the board it is shown on; none where all can.
        var elsewhere: Int?
    }

    struct Reached: Encodable, Sendable {
        var shape: QueryRow
        /// How many arrows away.
        var steps: Int
        /// Its rows that the arrows are at, where they are at rows.
        var rows: [String]?

        private enum Key: String, CodingKey { case steps, rows }

        func encode(to encoder: any Encoder) throws {
            try shape.encode(to: encoder)
            var more = encoder.container(keyedBy: Key.self)
            try more.encode(steps, forKey: .steps)
            try more.encodeIfPresent(rows, forKey: .rows)
        }
    }

    /// The board the window shows now.
    var board: Shown
    var highlighted: [Thing]
    var style: HighlightStyle?
    var view: View?
    var downstream: Reach?
    var upstream: Reach?
    /// What the person doesn't see as asked, and why.
    var notes: [String]?
}

extension HighlightAnswer {
    /// What `highlight` came to as it was shown, `outcome`; nil as it is taken down.
    @MainActor
    init(_ highlight: Highlight?, _ outcome: HighlightState.Outcome?, in editor: CanvasEditor) async {
        board = Shown(shows: editor.board.description, showsPath: editor.boardPath.map(\.description))
        highlighted = []
        guard let highlight else { return }
        let file = editor.file, targets = highlight.targets, reach = highlight.reach
        let nearest = [reach?.down, reach?.up].flatMap { $0?.things.prefix(HighlightsStyle.mostNearest) ?? [] }
        let rows = await Self.rows(of: targets.map(\.shape) + nearest, in: editor)
        highlighted = targets.compactMap { target in
            guard let row = rows[target.shape] else { return nil }
            return Thing(shape: row, row: target.row.flatMap { Self.names(of: [$0], on: target.shape, in: editor)?.first }, words: target.words?.words)
        }
        guard let outcome else { return }
        style = highlight.style
        let (view, why) = Self.view(outcome)
        self.view = view
        // The rest is as it is on the board of the first.
        let home = targets.first.flatMap { file.board(containing: $0.shape) } ?? editor.board
        var notes = (why.map { [$0] } ?? []) + Self.notes(on: targets.filter { file.board(containing: $0.shape) != home }, from: home, in: editor)
        if let reach {
            let unseen = Set(await reach.elsewhere(from: home, in: file, editor.topology?.snapshot()).flatMap(\.things)), it = targets.count == 1 ? "it" : "them"
            if reach.downstream != nil {
                downstream = Self.reach(reach.down, unseen, rows, in: editor)
                if reach.down.things.isEmpty { notes.append("no arrow leads on from \(it), so nothing more is lit") }
            }
            if reach.upstream != nil {
                upstream = Self.reach(reach.up, unseen, rows, in: editor)
                if reach.up.things.isEmpty { notes.append("no arrow leads to \(it), so nothing more is lit") }
            }
            if !unseen.isEmpty {
                notes.append(unseen.count == 1 ? "1 of what is lit is on another board: a label at the view's edge leads there"
                    : "\(unseen.count) of what is lit are on other boards: labels at the view's edge lead there")
            }
        }
        self.notes = notes.isEmpty ? nil : notes
    }

    /// Where the view is, and why the person doesn't see it at once, where they don't.
    private static func view(_ outcome: HighlightState.Outcome) -> (View, why: String?) {
        switch outcome {
        case .moves: (.moved, nil)
        case .stays: (.stayed, nil)
        case .labelled: (.label, "they are typing or dragging, so the view stayed: a label at its edge leads there")
        case .inTurn(let count): (.later, "it follows the \(count == 1 ? "one" : "\(count)") before it, each seen for a moment")
        case .whenSeen: (.later, "their window can't be seen now: it plays when they look")
        }
    }

    /// What was found one way: `unseen` are those a label leads to, `rows` the shapes as they are said.
    @MainActor
    private static func reach(_ found: ToldReach.Found, _ unseen: Set<ShapeID>, _ rows: [ShapeID: QueryRow], in editor: CanvasEditor) -> Reach {
        let nearest = found.things.prefix(HighlightsStyle.mostNearest).compactMap { id in
            rows[id].map { row in
                let cameInAt = found.rows.keys.lazy.filter { $0.shape == id }.compactMap(\.part)
                return Reached(shape: row, steps: found.shapes[id] ?? 1, rows: names(of: cameInAt, on: id, in: editor))
            }
        }
        let elsewhere = found.things.count { unseen.contains($0) }
        return Reach(count: found.things.count, nearest: nearest, elsewhere: elsewhere == 0 ? nil : elsewhere)
    }

    /// What is marked, on the board of the first of what is pointed at, for those that are on others.
    @MainActor
    private static func notes(on away: [HighlightTarget], from home: BoardID, in editor: CanvasEditor) -> [String] {
        func said(_ targets: [HighlightTarget]) -> String {
            let names = targets.map { quoted(HighlightWords.name(of: $0, in: editor)) }, most = 3
            guard names.count > 1 else { return names.first ?? "" }
            return names.count > most ? "\(names.prefix(most).joined(separator: ", ")) and \(names.count - most) more"
                : "\(names.dropLast().joined(separator: ", ")) and \(names[names.count - 1])"
        }
        let marked = away.filter { !editor.standIns(for: $0, on: home).isEmpty }, unseen = away.filter { !marked.contains($0) }
        return (marked.isEmpty ? [] : ["\(said(marked)) \(marked.count == 1 ? "is" : "are") on another board than the first: a reference there, or the card that holds it, is marked instead"])
            + (unseen.isEmpty ? [] : ["\(said(unseen)) can't be seen from the first one's board: a label at the view's edge leads there"])
    }

    /// Shapes as a query's rows say them: what each is, what it is called, and the board it is on.
    @MainActor
    private static func rows(of ids: [ShapeID], in editor: CanvasEditor) async -> [ShapeID: QueryRow] {
        var seen: Set<ShapeID> = []
        let ids = ids.filter { editor.file.record($0) != nil && seen.insert($0).inserted }
        let found = ids.isEmpty ? nil : try? await editor.queries?.run(QueryRequest(ids.map { "#\($0)" }.joined(separator: ", "), limit: ids.count, properties: .none)).rows
        let rows = Dictionary((found ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(uniqueKeysWithValues: ids.compactMap { id in
            guard let record = editor.file.record(id) else { return nil }
            var row = rows[id] ?? QueryRow(id: id, kind: record.kind, board: editor.file.board(containing: id) ?? .root)
            row.at = nil
            row.title = row.title ?? HighlightWords.name(of: HighlightTarget(id), in: editor)
            return (id, row)
        })
    }

    /// What some rows of a shape are called, in its order; nil for none.
    @MainActor
    private static func names(of rows: some Sequence<PartID>, on shape: ShapeID, in editor: CanvasEditor) -> [String]? {
        let wanted = Set(rows)
        guard !wanted.isEmpty, let parts = editor.file.record(shape).flatMap(editor.registry.parts(of:)) else { return nil }
        let names = parts.filter { wanted.contains($0.id) }.map(\.name)
        return names.isEmpty ? nil : names
    }
}
