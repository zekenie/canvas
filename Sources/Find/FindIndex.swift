import Canvas
import FuzzyMatching
import Foundation

/// One text of a shape, as the index keeps it: whose it is (`source`, the contribution's place in
/// the kind's list), which of its texts (`field`), what it says, and that folded for searching.
struct IndexedText: Sendable {
    let source: Int
    let field: String
    let text: String
    /// Where it's another shape's words (`FindableText.borrowed`).
    let borrowed: [Range<Int>]
    let folded: FoldedText

    /// What a search finds in it: nothing that's another shape's.
    func hits(of search: TextSearch, isCancelled: () -> Bool = { false }) -> [TextHit] {
        let hits = search.hits(in: folded, isCancelled: isCancelled)
        guard !borrowed.isEmpty else { return hits }
        return hits.filter { hit in !borrowed.contains { $0.lowerBound <= hit.range.lowerBound && hit.range.upperBound <= $0.upperBound } }
    }
}

/// A shape's texts, and its board.
struct IndexedShape: Sendable {
    let board: BoardID
    let texts: [IndexedText]
}

/// Every text every shape shows on every board the editor can show (none kept aside), folded once,
/// for a search per keystroke to run off the main actor (`entries` is a value, handed over whole).
/// Built on the first ⌘F, a slice of the main actor at a time (`FindStyle.buildSlice`, on the
/// editor's scheduler), so opening Find on a big file drops no frame; until then a commit costs one
/// test. Built, each commit reads again only what it removed, added, changed other than
/// by moving, touched elsewhere, or a contribution's `affected` names; a file put in place reads
/// everything again. Never keeps file order: what's searched is ordered as it's searched (`FindSearch`).
@MainActor
final class FindIndex {
    private unowned let editor: CanvasEditor
    /// Each kind's contributions, found once (the registry is frozen).
    private var contributions: [ShapeKind: [(source: Int, value: FindableTextsContribution)]] = [:]
    /// Every contribution that names shapes a commit changes the texts of without changing them.
    private let affecting: [FindableTextsContribution]
    private(set) var entries: [ShapeID: IndexedShape] = [:]
    /// Not started (no ⌘F yet), building (`pending` left to read), or built.
    private(set) var phase = Phase.idle
    /// The shapes left to read, as the build walked the file; each is read as it is when its turn
    /// comes (a commit meanwhile reads what it changes as it's heard).
    private var pending: [ShapeID] = []
    private var slice: ScheduledTask?
    /// Told what changed in the index once it's built (or building): the shapes whose texts it read
    /// again, or dropped; nil for everything (read afresh).
    var didChange: (@MainActor (Set<ShapeID>?) -> Void)?
    /// Told the build is done.
    var didBuild: (@MainActor () -> Void)?
    /// The slices the last build took, and the longest's and all of them's thread CPU, nanoseconds.
    private(set) var slices = 0
    private(set) var longestSlice: UInt64 = 0
    private(set) var totalBuild: UInt64 = 0
    #if DEBUG
    /// How many records have been read (debug builds): a move reads none.
    private(set) var recordsRead = 0
    #endif

    enum Phase: Equatable {
        case idle, building, built
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        affecting = editor.registry.contributions(to: FindableTexts.self).compactMap { $0.value.affected == nil ? nil : $0.value }
    }

    var isBuilt: Bool { phase == .built }

    // MARK: Building

    /// Starts the build, if it hasn't started: the first slice runs now.
    func start() {
        guard phase == .idle else { return }
        rebuild()
    }

    /// Reads everything afresh, in slices.
    private func rebuild() {
        slice?.cancel()
        slice = nil
        entries = [:]
        phase = .building
        slices = 0
        longestSlice = 0
        totalBuild = 0
        pending = walk()
        buildSlice()
    }

    /// Every shape on a board the editor can show (`editor.showableBoards`), in no particular order. Ids
    /// only: what's read is read in its slice.
    private func walk() -> [ShapeID] {
        editor.withoutObservingDocument {
            var ids: [ShapeID] = []
            for board in editor.showableBoards {
                for record in editor.contents(of: board).shapes where !record.isOpaque { ids.append(record.id) }
            }
            return ids
        }
    }

    /// Reads what's pending for a slice's time, then asks for the next turn, until none is left.
    private func buildSlice() {
        slice = nil
        guard phase == .building else { return }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let budget = FindStyle.buildSlice.nanoseconds
        let (file, document) = editor.withoutObservingDocument { (editor.file, editor.document) }
        let board = editor.board
        var done = 0
        while let id = pending.popLast() {
            if let found = file.board(containing: id) {
                let record = found == board ? document[id] : file[found][id]
                if let record { read(record, on: found) } else { entries[id] = nil }
            }
            done += 1
            // The clock read every 16 shapes: reading it costs what reading a short note does.
            if done % 16 == 0, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start >= budget { break }
        }
        let spent = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
        slices += 1
        longestSlice = max(longestSlice, spent)
        totalBuild += spent
        guard pending.isEmpty else {
            slice = editor.scheduler.schedule(after: .zero) { [weak self] in self?.buildSlice() }
            return
        }
        phase = .built
        didBuild?()
    }

    // MARK: Reading a shape

    /// Reads a shape's texts into the index (none: out of it).
    private func read(_ record: AnyShapeRecord, on board: BoardID) {
        #if DEBUG
        recordsRead += 1
        #endif
        guard !record.isOpaque else {
            entries[record.id] = nil
            return
        }
        let texts = texts(of: record)
        entries[record.id] = texts.isEmpty ? nil : IndexedShape(board: board, texts: texts)
    }

    /// A shape's texts as its contributions give them now, folded: what `read` keeps, and what `ShapeWords` looks in.
    func texts(of record: AnyShapeRecord) -> [IndexedText] {
        let context = FindContext(editor: editor)
        var texts: [IndexedText] = []
        for (source, contribution) in contributions(for: record.kind) {
            for text in contribution.texts(record, context) where !text.text.isEmpty {
                texts.append(IndexedText(source: source, field: text.field, text: text.text, borrowed: text.borrowed, folded: FoldedText(text.text)))
            }
        }
        return texts
    }

    /// A kind's contributions, its own and those whose scope reaches it, found once.
    func contributions(for kind: ShapeKind) -> [(source: Int, value: FindableTextsContribution)] {
        if let known = contributions[kind] { return known }
        let registry = editor.registry
        guard registry.definition(for: kind) != nil else { return [] }
        let found = registry.contributions(to: FindableTexts.self, for: kind)
            .enumerated().map { (source: $0.offset, value: $0.element) }
        contributions[kind] = found
        return found
    }

    /// The contribution a shape's text came from.
    func contribution(_ source: Int, of kind: ShapeKind) -> FindableTextsContribution? {
        let all = contributions(for: kind)
        return all.indices.contains(source) ? all[source].value : nil
    }

    // MARK: Upkeep

    /// Follows a commit, once every service has it (`documentDidSettle`): nothing before the first ⌘F;
    /// afterwards what it changed, and what the contributions' `affected` say it changed the texts of.
    func hear(_ changes: ChangeSet) {
        guard phase != .idle else { return }
        let context = FindContext(editor: editor)
        var affected = Set<ShapeID>()
        for contribution in affecting { affected.formUnion(contribution.affected?(changes, context) ?? []) }
        guard !changes.shapeIDs.isEmpty || !changes.elsewhere.isEmpty || !affected.isEmpty else { return }
        let (document, file) = editor.withoutObservingDocument { (editor.document, editor.file) }
        let owning = editor.registry.boardOwningKinds
        var showable: [BoardID: Bool] = [:]
        var touched = Set<ShapeID>()
        func follow(_ id: ShapeID, elsewhere: Bool = false) {
            guard touched.insert(id).inserted else { return }
            if !elsewhere, let shown = document[id] { return read(shown, on: editor.board) }
            guard let board = file.board(containing: id) else {
                entries[id] = nil
                return
            }
            let shows = showable[board] ?? file.canShow(board, boardOwningKinds: owning)
            showable[board] = shows
            if shows, let record = file[board][id] { read(record, on: board) } else { entries[id] = nil }
        }
        for id in changes.removed { follow(id) }
        for id in changes.added where !changes.moved.contains(id) { follow(id) }
        for id in changes.changed where !changes.moved.contains(id) { follow(id) }
        // A commit that only took boards (a subboard's deletion) hands over every shape they held,
        // all gone: only those indexed need dropping, whichever is fewer to go through.
        let onlyTook = !changes.replacedDocument && changes.boardsAdded.isEmpty && changes.boardsChanged.isEmpty
        if onlyTook, entries.count < changes.elsewhere.count {
            for id in entries.keys where changes.elsewhere.contains(id) && file.board(containing: id) == nil {
                entries[id] = nil
                touched.insert(id)
            }
        } else {
            for id in changes.elsewhere { follow(id, elsewhere: true) }
        }
        for id in affected { follow(id) }
        // A shape still waiting for the build is read as its turn comes, as it is then.
        didChange?(touched)
    }

    /// Reads these shapes' texts again with no commit to say they changed (a value a formula works out landed): the same as a
    /// commit that changed them. Nothing before the first ⌘F.
    func readAgain(_ ids: Set<ShapeID>) {
        guard phase != .idle, !ids.isEmpty else { return }
        let (document, file) = editor.withoutObservingDocument { (editor.document, editor.file) }
        let owning = editor.registry.boardOwningKinds
        for id in ids {
            guard let board = file.board(containing: id), file.canShow(board, boardOwningKinds: owning),
                  let record = board == editor.board ? document[id] : file[board][id] else {
                entries[id] = nil
                continue
            }
            read(record, on: board)
        }
        didChange?(ids)
    }

    /// Another board is shown: nothing, the index is the file's; but a file put in place is read
    /// again.
    func boardDidChange(_ change: BoardChange) {
        guard change.isFileReplaced, phase != .idle else { return }
        rebuild()
        didChange?(nil)
    }
}
