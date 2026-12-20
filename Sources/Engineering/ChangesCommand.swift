import Automation
import Canvas
import CanvasRPC
import Foundation
import Titles
import Topology

// `canvas changes apply` and `canvas changes discard`: what Apply Changes and Discard Changes do of a board in the app, for an agent, which
// would otherwise write every marked row again to take its mark off. Of every board of the file, or of the shapes it names and what's inside
// them (a subboard's board too). Worked out on a copy of the file (`editor.rehearsal()`), a board at a time, by the app's own
// (`CanvasEditor.settle`), and taken in as one step: the whole of it lands or none does, the window stays where it is, and a dry run is
// the same run, not taken in.

extension PluginID {
    public static let engineeringCommands: PluginID = "engineering-commands"
}

/// `canvas changes`. A plugin value of its own, in no kit, for a list that has `AutomationPlugin` and the kit's (`EngineeringPlugin`).
public struct EngineeringCommandsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .engineeringCommands }

    public func register(into registrar: inout PluginRegistrar) {
        let canvas = RPC.commandName
        registrar.automationCommand(
            "changes", "Make the changes marked on a board so, or take them back.",
            discussion: """
                For a change proposed on the board (rows, cards and arrows marked added, removed or modified: diff: in a script, a +, - or ~ \
                before a row). apply makes it so: what's marked removed goes, with the arrows at it, and every mark comes off the rest. discard \
                takes it back: what's marked added goes, a modified row says what it said before, and what was to go stays. Of every board of the \
                file, or with --shape of the shapes named, what's inside them (a frame's, a database's or a subboard's) and the arrows between \
                them. It's one step of the app's undo, without moving the window. What's locked stays as it is, marks and all, and is said. The \
                result has a row for each shape it changed or deleted, a card's with the marked rows it was about.
                """,
            params: ChangesParams.self, positionals: ["outcome"],
            examples: [
                CommandExample("\(canvas) changes apply", "Make everything marked in the file so."),
                CommandExample(#"\#(canvas) changes apply --shape "RefundsService" --shape "refunds""#, "What's marked on those two, and the arrows between them."),
                CommandExample("\(canvas) changes discard --dry-run", "Say what taking it all back would do, changing nothing."),
            ]
        ) { params, context throws(AutomationError) in
            try changes(params, in: context)
        }
    }
}

struct ChangesParams: SchemaDefined {
    enum Outcome: String, SchemaCases, Codable, Hashable, Sendable {
        case apply, discard
        var schemaTitle: String { rawValue.capitalized }
        var diff: DiffOutcome { self == .apply ? .applied : .discarded }
    }

    static let properties = Properties<ChangesParams>(title: "changes") {
        Property("outcome", \.outcome).required().keywords(["x-value-name": "apply|discard"])
            .description("apply: what's marked is made so. discard: it's taken back.")
        Property("shape", \.shapes).keywords(["x-value-name": "name"])
            .description("Only what's marked of this shape, and inside it: its title, a path, or #<id> for one with none. Give it again for each.")
        Property("dryRun", \.dryRun).description("Work everything out and say what would happen, changing nothing.")
    }
    var outcome = Outcome.apply
    var shapes: [String] = []
    var dryRun = false
}

/// What `canvas changes` did: a row a shape, in the boards' order, and what it left as it was.
struct ChangesResult: Encodable, Sendable {
    enum Did: String, Encodable, Sendable { case updated, deleted }

    struct Row: Encodable, Sendable {
        var did: Did
        var kind: String
        var title: String?
        var id: String
        /// The title of the shape whose board it's on, or its `#<id>`; none for the top board.
        var on: String?
        /// An arrow's ends, as a draw's row says them.
        var from, fromRow, to, toRow: String?
        /// The marked rows of a card it changed, as a script writes them.
        var rows: [String]?
    }

    var changes: [Row] = []
    var counts: [String: Int] { Dictionary(changes.map { ($0.did.rawValue, 1) }, uniquingKeysWith: +) }
    var warnings: [String] = []
    var dryRun: Bool?

    private enum CodingKeys: String, CodingKey { case changes, counts, warnings, dryRun }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(changes, forKey: .changes)
        try container.encode(counts, forKey: .counts)
        try container.encode(warnings, forKey: .warnings)
        try container.encodeIfPresent(dryRun, forKey: .dryRun)
    }
}

@MainActor
func changes(_ params: ChangesParams, in context: AutomationContext) throws(AutomationError) -> ChangesResult {
    let editor = try context.board(), outcome = params.outcome.diff
    let chosen = params.shapes.isEmpty ? nil : Set(try context.shapes(named: params.shapes))
    // What's being pressed or dragged on the board shown would be undone under it, or take this back with it.
    guard params.dryRun || (editor.session == nil && !editor.undoHistory.isPressHeld) else { throw .busy }
    var run = ChangesRun(chosen, outcome, of: editor)
    if params.dryRun {
        run.result.dryRun = true
        return run.result
    }
    // What's typed in a card it's about lands first, as it does before a draw.
    if let editing = editor.editingShapeID, run.touched.contains(editing) {
        editor.endEditing(discarding: false)
        run = ChangesRun(chosen, outcome, of: editor)
    }
    guard editor.adopt(run.copy, named: DiffStyle.step(outcome)) else { throw .busy }
    return run.result
}

extension AutomationError {
    fileprivate static var busy: AutomationError { AutomationError("someone is changing this board", reason: "busy", hint: "try again in a moment") }
}

/// What's marked of `chosen` (nil: of the file) made so, or taken back, on a copy of the file.
@MainActor
private struct ChangesRun {
    let copy: CanvasEditor
    var result = ChangesResult()
    /// Every shape it changed, deleted or would have.
    private(set) var touched: Set<ShapeID> = []

    init(_ chosen: Set<ShapeID>?, _ outcome: DiffOutcome, of editor: CanvasEditor) {
        copy = editor.rehearsal()
        // Named as the file has them: on the copy, what goes takes its arrows' ends with it.
        let namer = ShapeNamer(editor: editor)
        var locked: [String] = []
        for board in editor.showableBoards where editor.file[board].shapes.contains(where: \.isMarked) {
            guard copy.showBoard(board) else { continue }
            let scope = MarkedScope(chosen, in: copy), before = copy.document, about = Set(scope.shapes)
            let refused = copy.settle(scope, outcome)
            // A locked arrow is refused by the transaction itself: it's as it was.
            locked += before.shapes.filter { refused.contains($0.id) || about.contains($0.id) && copy.document[$0.id] == $0 }.map(namer.said)
            touched.formUnion(about)
            for record in before.shapes {
                let now = copy.document[record.id]
                // What else a card's growth or its going moved is no change of what's marked.
                guard now == nil || now != record && about.contains(record.id) else { continue }
                touched.insert(record.id)
                result.changes.append(namer.row(of: record, on: board, did: now == nil ? .deleted : .updated))
            }
        }
        if !locked.isEmpty { result.warnings.append("\(locked.joined(separator: ", ")) can't be changed (locked, or in something that is), so what's marked there stays") }
        if touched.isEmpty { result.warnings.append(chosen == nil ? "nothing in the file is marked" : "nothing of what --shape names is marked") }
    }
}

/// What the rows of a result call things.
@MainActor
private struct ShapeNamer {
    let editor: CanvasEditor

    func row(of record: AnyShapeRecord, on board: BoardID, did: ChangesResult.Did) -> ChangesResult.Row {
        var row = ChangesResult.Row(did: did, kind: record.kind.rawValue, title: title(of: record), id: record.id.description)
        row.on = board.owner.map { owner in editor.file.record(owner).flatMap(title(of:)) ?? "#\(owner)" }
        if editor.registry.isConnection(record.kind) {
            let ends = record.ends(in: editor.registry).map(end)
            if ends.count == 2 { (row.from, row.fromRow, row.to, row.toRow) = (ends[0].shape, ends[0].row, ends[1].shape, ends[1].row) }
        } else if did == .updated, let lines = DiffCards.lines(of: record, in: editor)?.markedLines(of: record), !lines.isEmpty {
            row.rows = lines
        }
        return row
    }

    /// A shape as a sentence calls it: an arrow by its ends.
    func said(_ record: AnyShapeRecord) -> String {
        guard editor.registry.isConnection(record.kind) else { return title(of: record).map { "\"\($0)\"" } ?? "#\(record.id)" }
        let ends = record.ends(in: editor.registry).map(end)
        return ends.count == 2 ? "the arrow from \"\(ends[0].shape)\" to \"\(ends[1].shape)\"" : "#\(record.id)"
    }

    private func title(of record: AnyShapeRecord) -> String? { editor.registry.title(of: record).flatMap { $0.isEmpty ? nil : $0 } }

    /// An end's shape, or what a pill there stands for, and its row.
    private func end(_ address: PartAddress) -> (shape: String, row: String?) {
        let id = editor.topology?.directTarget(of: address.shape) ?? address.shape
        guard let record = editor.shape(inFile: id) else { return ("#\(id)", nil) }
        let part = address.part ?? editor.topology?.directPart(of: address.shape)
        let row = part.flatMap { part in editor.registry.parts(of: record)?.first { $0.id == part }?.name }
        return (title(of: record) ?? "#\(id)", row.flatMap { $0.isEmpty ? nil : $0 })
    }
}

extension DiffedLines {
    /// The marked rows of a card as a script writes them, what a modified one was after it.
    fileprivate func markedLines(of record: AnyShapeRecord) -> [String] {
        let rows = record.typed(as: API.self).map { api in
            // An endpoint by its whole path, as a script names it.
            zip(api.props.endpoints, APIGroups.fullPaths(in: api.props.endpoints)).map { row, path -> any Diffed in
                guard case .endpoint(var endpoint) = row else { return row }
                endpoint.write(path: path)
                return endpoint
            }
        } ?? self.rows(of: record)
        return rows.filter { $0.diff != nil }.map { row in DiffLines.written(row.said, row.diff) + (row.was.map { " (was \($0))" } ?? "") }
    }
}
