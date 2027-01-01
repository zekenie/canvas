import Geometry
import CanvasRPC
import CoreGraphics

/// What a step did to a file: on the board it was made on (`board`), shape by shape, each touched
/// shape's whole record before and after (nil: it wasn't there), its stacking key, metadata, added
/// and kept values included, opaque (kept aside) or not; and every other board it reached, whole
/// (`boards`: those a deletion took with the shapes that owned them, those a paste brought, those a
/// move took shapes onto, the root among them, those Delete Hidden Shapes deleted from), with the
/// entries of the file it couldn't read as boards that it took or replaced (`unreadableBoards`), and
/// the file's own values it changed (`fileValues`: `FileProperty`).
/// Undo puts the `before` side back (`inverted`), and redo the `after` one: `CanvasDocument.apply`
/// for the board's shapes, `CanvasFile.apply` for all of it.
///
/// It's the one type that holds a change's before and after, so what builds on them (an agent's
/// change, a change from another copy of the board) grows here.
public struct DocumentDelta: Equatable, Sendable {
    /// One shape's record before and after. Never both nil, and never equal.
    public struct Change: Equatable, Sendable {
        public let before: AnyShapeRecord?
        public let after: AnyShapeRecord?

        public init(before: AnyShapeRecord?, after: AnyShapeRecord?) {
            self.before = before
            self.after = after
        }
    }

    /// A board's shapes before and after, whole: empty where the file had no such board (a board
    /// with no shapes isn't kept). Never equal.
    public struct WholeBoard: Equatable, Sendable {
        public let before: CanvasDocument
        public let after: CanvasDocument

        public init(before: CanvasDocument, after: CanvasDocument) {
            self.before = before
            self.after = after
        }
    }

    /// An entry of the file's `unreadableBoards` before and after (nil: not there). Never equal.
    public struct UnreadableBoard: Equatable, Sendable {
        public let before: JSONValue?
        public let after: JSONValue?

        public init(before: JSONValue?, after: JSONValue?) {
            self.before = before
            self.after = after
        }
    }

    /// One of the file's values (`FileProperty`) before and after: nil where the file held none, so
    /// read the default. Never equal.
    public struct FileValue: Equatable, Sendable {
        let before: (any AddedValue)?
        let after: (any AddedValue)?

        init(before: (any AddedValue)?, after: (any AddedValue)?) {
            self.before = before
            self.after = after
        }

        /// A property's value before and after (a default is a value the file doesn't hold).
        public init<P: FileProperty>(_: P.Type, before: P.Value, after: P.Value) {
            self.init(before: before == P.defaultValue ? nil : Boxed(value: before), after: after == P.defaultValue ? nil : Boxed(value: after))
        }

        /// The property's value before the change: the default if the file held none, or if this isn't
        /// that property's change.
        public func before<P: FileProperty>(_: P.Type) -> P.Value { (before as? Boxed<P.Value>)?.value ?? P.defaultValue }
        /// The property's value after the change.
        public func after<P: FileProperty>(_: P.Type) -> P.Value { (after as? Boxed<P.Value>)?.value ?? P.defaultValue }

        public static func == (a: Self, b: Self) -> Bool { FileValues.same(a.before, b.before) && FileValues.same(a.after, b.after) }
    }

    /// The board the step was made on, whose shapes `changes` are: the one it's undone and redone on.
    public let board: BoardID
    public private(set) var changes: [ShapeID: Change]
    /// Every other board the step reached, whole, by its id: never `board`.
    public private(set) var boards: [BoardID: WholeBoard]
    /// The entries that didn't read as boards it took or replaced, by key.
    public private(set) var unreadableBoards: [String: UnreadableBoard]
    /// The file's values it changed (`FileProperty`), by key: the file's, whatever board the step
    /// was made on.
    public private(set) var fileValues: [PropertyKey: FileValue]

    /// Changes whose sides are equal are left out.
    public init(_ changes: [ShapeID: Change] = [:], on board: BoardID = .root, boards: [BoardID: WholeBoard] = [:],
                unreadableBoards: [String: UnreadableBoard] = [:], fileValues: [PropertyKey: FileValue] = [:]) {
        precondition(boards[board] == nil, "a delta's own board is changed shape by shape")
        self.board = board
        self.changes = changes.filter { $0.value.before != $0.value.after }
        self.boards = boards.filter { $0.value.before != $0.value.after }
        self.unreadableBoards = unreadableBoards.filter { $0.value.before != $0.value.after }
        self.fileValues = fileValues.filter { !FileValues.same($0.value.before, $0.value.after) }
    }

    public var isEmpty: Bool { changes.isEmpty && boards.isEmpty && unreadableBoards.isEmpty && fileValues.isEmpty }
    /// The shapes it changed on its board.
    public var shapeIDs: Set<ShapeID> { Set(changes.keys) }

    /// The same change the other way: each shape's `after` back to its `before`, each board's too.
    public var inverted: DocumentDelta {
        DocumentDelta(changes.mapValues { Change(before: $0.after, after: $0.before) }, on: board,
                      boards: boards.mapValues { WholeBoard(before: $0.after, after: $0.before) },
                      unreadableBoards: unreadableBoards.mapValues { UnreadableBoard(before: $0.after, after: $0.before) },
                      fileValues: fileValues.mapValues { FileValue(before: $0.after, after: $0.before) })
    }

    /// It with these shapes' changes in place of its own.
    func replacing(_ changes: [ShapeID: Change]) -> DocumentDelta {
        DocumentDelta(changes, on: board, boards: boards, unreadableBoards: unreadableBoards, fileValues: fileValues)
    }

    /// This change with `later`, made after it, as one.
    func then(_ later: DocumentDelta) -> DocumentDelta {
        DocumentDelta(changes.merging(later.changes) { Change(before: $0.before, after: $1.after) }, on: board,
                      boards: boards.merging(later.boards) { WholeBoard(before: $0.before, after: $1.after) },
                      unreadableBoards: unreadableBoards.merging(later.unreadableBoards) { UnreadableBoard(before: $0.before, after: $1.after) },
                      fileValues: fileValues.merging(later.fileValues) { FileValue(before: $0.before, after: $1.after) })
    }

    /// Collects a step as its commits happen: each shape's record from before the first commit that
    /// touched it (constant time per shape a commit names), and each other board as it was before
    /// the first commit that reached it (a copy that costs nothing: a board is a value); then, once
    /// the step is over, each one as it ends (`delta(now:)`), leaving out those that end where they
    /// began. A shape added and changed is added; added and deleted, not there; changed and changed
    /// back, not there; changed and deleted, deleted from what it first was. Boards likewise, and each
    /// of the file's values a commit names, from before the first that did.
    public struct Builder: Sendable {
        /// The board the step is made on.
        public let board: BoardID
        /// Each touched shape's first record before, nil if it wasn't there.
        fileprivate var before: [ShapeID: AnyShapeRecord?] = [:]
        /// Each other board reached, as it was before the first commit that reached it.
        fileprivate var boardsBefore: [BoardID: CanvasDocument] = [:]
        /// The file's entries that didn't read as boards, before the step's first commit.
        private var unreadableBefore: [String: JSONValue]?
        /// Each of the file's values a commit named, as the file held it before the first that did
        /// (`held` nil: it held none).
        fileprivate var fileValuesBefore: [PropertyKey: Held] = [:]

        fileprivate struct Held: Sendable {
            let held: (any AddedValue)?
        }

        /// The file's values no step holds (`FileProperty.isUndone` false), passed over.
        private let outsideUndo: Set<PropertyKey>

        public init(board: BoardID = .root, outsideUndo: Set<PropertyKey> = []) {
            self.board = board
            self.outsideUndo = outsideUndo
        }

        /// A commit on the builder's board is about to take the file from `old` to what `changes`
        /// says: notes the record of each shape it names on the board, and each other board it names
        /// (`boardsAdded`, `boardsRemoved`, `boardsChanged`), and each of the file's values it names
        /// (`fileValues`), as no earlier commit did. (It takes the file, never the board alone, so no
        /// step can leave out the boards it reached.)
        public mutating func willCommit(_ changes: ChangeSet, from old: CanvasFile) {
            let document = old[board]
            for id in changes.shapeIDs where before.index(forKey: id) == nil { before[id] = .some(document[id]) }
            for other in changes.boardsReached where boardsBefore.index(forKey: other) == nil {
                precondition(other != board, "a commit reaches boards other than its own")
                boardsBefore[other] = old[other]
            }
            if unreadableBefore == nil { unreadableBefore = old.unreadableBoards }
            for key in changes.fileValues where !outsideUndo.contains(key) && fileValuesBefore.index(forKey: key) == nil {
                fileValuesBefore[key] = Held(held: old.fileValues[key])
            }
        }

        /// Takes in what `later` noted on the same board: of what both did, the first is this one's.
        mutating func take(_ later: Builder) {
            before.merge(later.before) { first, _ in first }
            boardsBefore.merge(later.boardsBefore) { first, _ in first }
            unreadableBefore = unreadableBefore ?? later.unreadableBefore
            fileValuesBefore.merge(later.fileValuesBefore) { first, _ in first }
        }

        /// Whether a commit has reached `other` (noted it whole): a step that holds a board takes in
        /// whatever happens to it until it closes.
        public func holds(_ other: BoardID) -> Bool { boardsBefore.index(forKey: other) != nil }

        /// Whether a commit put `id` on the board, where it wasn't as the step began.
        func adds(_ id: ShapeID) -> Bool { before[id].map { $0 == nil } ?? false }

        /// Whether any commit has touched a shape, reached a board or named one of the file's values.
        public var isHolding: Bool { !before.isEmpty || !boardsBefore.isEmpty || !fileValuesBefore.isEmpty }

        /// Whether `delta(now:)` would have a change: a touched shape's record, another board reached
        /// the entries that didn't read as boards or one of the file's values differ from their first.
        /// Stops at the first.
        public func hasChanges(now: CanvasFile) -> Bool {
            let document = now[board]
            return before.contains { id, first in first != document[id] }
                || boardsBefore.contains { other, first in first != now[other] }
                || unreadableBefore.map { $0 != now.unreadableBoards } == true
                || fileValuesBefore.contains { key, first in !FileValues.same(first.held, now.fileValues[key]) }
        }

        /// Every touched shape's first record and its record in `now`, those that differ, with each
        /// other board reached, the entries that didn't read as boards, and the file's values, that
        /// changed.
        public func delta(now: CanvasFile) -> DocumentDelta {
            var boards: [BoardID: WholeBoard] = [:]
            for (other, first) in boardsBefore { boards[other] = WholeBoard(before: first, after: now[other]) }
            var unreadable: [String: UnreadableBoard] = [:]
            if let unreadableBefore, unreadableBefore != now.unreadableBoards {
                for key in Set(unreadableBefore.keys).union(now.unreadableBoards.keys) {
                    unreadable[key] = UnreadableBoard(before: unreadableBefore[key], after: now.unreadableBoards[key])
                }
            }
            var values: [PropertyKey: FileValue] = [:]
            for (key, first) in fileValuesBefore { values[key] = FileValue(before: first.held, after: now.fileValues[key]) }
            return DocumentDelta(shapeChanges(now: now[board]), on: board, boards: boards, unreadableBoards: unreadable, fileValues: values)
        }

        private func shapeChanges(now: CanvasDocument) -> [ShapeID: Change] {
            var changes: [ShapeID: Change] = [:]
            for (id, first) in before {
                let last = now[id]
                if first != last { changes[id] = Change(before: first, after: last) }
            }
            return changes
        }
    }
}

/// What a commit from outside the file wrote (`CanvasEditor.fromOutside(_:)`), as what is kept from before it takes it in. There is one
/// rule, for the whole file as it was at some moment (`taken(into:)`): a shape is as the outside has it, on the board the outside put it
/// on, wherever that file has it, and keeps what somebody had changed of it; one the outside made is there, one it took out isn't, and
/// one somebody made since still comes with the step that made it. A state kept to put back (`FileState`) is such a file, and a step is
/// what differs between two of them (`DocumentDelta.takingIn(_:from:to:)`), so what the outside wrote is nobody's change, and no step
/// holds a shape on a board it is no longer on.
@MainActor
struct OutsideNews {
    /// A shape it wrote: where it was and as what, and where it is and as what; nil: not in the file.
    private struct Wrote {
        var was: (board: BoardID, record: AnyShapeRecord)?
        var now: (board: BoardID, record: AnyShapeRecord)?
    }

    /// A file with the news in it, and what of it isn't as it was for that.
    struct Taken {
        var file: CanvasFile
        fileprivate(set) var shapes: Set<ShapeID>
        fileprivate(set) var boards: Set<BoardID>
    }

    private var wrote: [ShapeID: Wrote] = [:]
    /// Those in the file now, each after the shape that owns the board it is on.
    private let there: [ShapeID]
    private let boards: Set<BoardID>
    let fileValues: [PropertyKey: (any AddedValue)?]
    private let registry: Registry
    private let layout: LayoutSource?

    /// What a commit on `board` wrote, from the file before it and after it, for the history's steps.
    init(from old: CanvasFile, to new: CanvasFile, on board: BoardID, _ changes: ChangeSet, registry: Registry, layout: LayoutSource?) {
        var written = [board: changes.shapeIDs]
        for other in changes.boardsReached { written[other] = ChangeSet(from: old[other], to: new[other]).shapeIDs }
        self.init(written, old: { old[$0] }, new: new, fileValues: changes.fileValues, registry: registry, layout: layout)
    }

    /// The shapes written on each board, the boards as they were (`old`) and the file as it is now.
    init(_ written: [BoardID: Set<ShapeID>], old: (BoardID) -> CanvasDocument, new: CanvasFile, fileValues keys: Set<PropertyKey>,
         registry: Registry, layout: LayoutSource?) {
        self.registry = registry
        self.layout = layout
        boards = Set(written.keys)
        fileValues = Dictionary(uniqueKeysWithValues: keys.map { ($0, new.fileValues[$0]) })
        var wrote: [ShapeID: Wrote] = [:]
        for (board, ids) in written {
            let before = old(board), now = new[board]
            for id in ids {
                if let record = before[id] { wrote[id, default: Wrote()].was = (board, record) }
                if let record = now[id] { wrote[id, default: Wrote()].now = (board, record) }
            }
        }
        let depths = Dictionary(uniqueKeysWithValues: written.keys.map { ($0, new.path(to: $0)?.count ?? 0) })
        there = wrote.compactMap { id, one in one.now.map { (id, depths[$0.board] ?? 0) } }.sorted { ($0.1, $0.0.description) < ($1.1, $1.0.description) }.map(\.0)
        self.wrote = wrote
        // As it was, let go of what left its board, so that isn't read as somebody's own change to it.
        for board in written.keys {
            let leaving = written[board]!.filter { wrote[$0]?.was?.board == board && wrote[$0]?.now?.board != board }
            for (id, record) in lettingGo(of: leaving, on: old(board), of: board, among: written[board]!, to: { wrote[$0]?.now?.board }) {
                self.wrote[id]?.was?.record = record
            }
        }
    }

    /// Takes it into a whole file kept from before the commit.
    func taken(into file: CanvasFile) -> Taken {
        var taken = Taken(file: file, shapes: [], boards: [])
        // The board each shape it wrote goes on, where that is another than the file has it on; and those that go out of the file.
        var places: [ShapeID: BoardID] = [:], gone: Set<ShapeID> = [], leaving: [BoardID: Set<ShapeID>] = [:]
        for (id, one) in wrote where one.now == nil {
            guard let held = file.board(containing: id) else { continue }
            gone.insert(id)
            leaving[held, default: []].insert(id)
        }
        func place(of id: ShapeID) -> BoardID? { gone.contains(id) ? nil : places[id] ?? file.board(containing: id) }
        /// Whether the file has a board, and wouldn't have it under `id` itself.
        func has(_ board: BoardID, for id: ShapeID) -> Bool {
            var board = board, met: Set<BoardID> = []
            while let owner = board.owner {
                guard owner != id, met.insert(board).inserted, let next = place(of: owner) else { return false }
                board = next
            }
            return true
        }
        for id in there {
            guard let one = wrote[id], let now = one.now, one.was?.board != now.board, has(now.board, for: id) else { continue }
            let held = file.board(containing: id)
            // One made since isn't in it; one the outside put on a board it hasn't stays where it is.
            guard held != now.board, held != nil || one.was == nil else { continue }
            places[id] = now.board
            if let held { leaving[held, default: []].insert(id) }
        }

        var written: [BoardID: [ShapeID: AnyShapeRecord?]] = [:]
        for (board, ids) in leaving {
            for id in ids { written[board, default: [:]][id] = .some(nil) }
        }
        // What stays on a board lets go of what leaves it, and what leaves it of what stays.
        var free: [ShapeID: AnyShapeRecord] = [:]
        for (board, ids) in leaving {
            for (id, record) in lettingGo(of: ids, on: file[board], of: board, to: place(of:)) {
                free[id] = record
                if !ids.contains(id) { written[board, default: [:]][id] = .some(record) }
            }
        }
        for id in there {
            guard let one = wrote[id], let now = one.now, let board = place(of: id) else { continue }
            var record = now.record
            if let held = file.board(containing: id), let was = one.was, let kept = free[id] ?? file[held][id] {
                record = kept.takingIn(now.record, over: was.record)
                // Where it is in the stack, and in what, are the board's it is on.
                if board != held { (record.stackingKey, record.container) = (now.record.stackingKey, now.record.container) }
                if board != now.board { (record.stackingKey, record.container) = (kept.stackingKey, kept.container) }
            }
            if let container = record.container, place(of: container) != board { record.container = nil }
            written[board, default: [:]][id] = .some(record)
        }
        for (board, records) in written {
            taken.boards.insert(board)
            taken.shapes.formUnion(records.keys)
        }
        taken.file.set(written.map { board, records in
            let (document, changes) = file[board].with(records)
            return (board, document, changes)
        })
        let under = taken.file.subtree(ownedBy: gone)
        taken.boards.formUnion(under)
        taken.shapes.formUnion(taken.file.shapeIDs(on: under))
        taken.file.removeBoards(under)
        for (key, value) in fileValues where key != RoomTaken.key { taken.file.fileValues[key] = value }
        if fileValues.keys.contains(RoomTaken.key) { letGoOfPlaced(in: &taken.file) }
        return taken
    }

    /// What was open in a file kept from before the commit gives back what it had pushed by then, but for what the outside put somewhere or
    /// took out (`Transaction.letGoOfPlaced`): the value as it is now says it only of what's open now.
    private func letGoOfPlaced(in file: inout CanvasFile) {
        let now = (fileValues[RoomTaken.key] as? Boxed<TakenRoom>)?.value ?? RoomTaken.defaultValue
        var room = file.fileValues[RoomTaken.self]
        for (id, one) in wrote where one.now.map({ $0.record.box?.origin != one.was?.record.box?.origin }) ?? true {
            room.letGo(id) { now.holds(id, pushedBy: $0) }
        }
        room.tidy { wrote[$0].map { $0.now != nil } ?? true }
        file.fileValues[RoomTaken.self] = room
    }

    /// The file as it is, which has it.
    func taken(already file: CanvasFile) -> Taken { Taken(file: file, shapes: Set(wrote.keys), boards: boards) }

    /// The records of a board (those of `ids`, or all) that change as `leaving` go from it: each lets go of those it is bound to, or in,
    /// that don't go where it does (`place`), one that stays of one that leaves, and the other way about, as `Transaction.move` has them.
    private func lettingGo(of leaving: Set<ShapeID>, on document: CanvasDocument, of board: BoardID, among ids: Set<ShapeID>? = nil,
                           to place: (ShapeID) -> BoardID?) -> [ShapeID: AnyShapeRecord] {
        guard !leaving.isEmpty else { return [:] }
        let context = ShapeContext(document: document, registry: registry, camera: Camera(), index: ShapeIndex(), layout: layout)
        var changed: [ShapeID: AnyShapeRecord] = [:]
        func look(_ record: AnyShapeRecord) {
            var now = record
            func isParted(from other: ShapeID) -> Bool { (leaving.contains(other) || leaving.contains(record.id)) && place(other) != place(record.id) }
            if let container = record.container, isParted(from: container) { now.container = nil }
            if registry.referencingKinds.contains(record.kind), !record.isOpaque, record.boundShapes(in: context).contains(where: isParted) {
                now = now.remappingReferences({ isParted(from: $0) ? nil : $0 }, naming: { $0 }, in: context) ?? now
            }
            if now != record { changed[record.id] = now }
        }
        if let ids { ids.forEach { document[$0].map(look) } } else { document.shapes.forEach(look) }
        return changed
    }
}

extension CanvasDocument {
    /// It with these shapes as given (put in, written over, or taken out: nil), and what changed for that.
    fileprivate func with(_ records: [ShapeID: AnyShapeRecord?]) -> (CanvasDocument, ChangeSet) {
        let delta = DocumentDelta(Dictionary(uniqueKeysWithValues: records.map { id, now in (id, DocumentDelta.Change(before: self[id], after: now)) }))
        var document = self
        document.apply(delta)
        return (document, ChangeSet(delta))
    }

    /// Whether any of `ids` is another here than in `other`.
    fileprivate func differs(from other: CanvasDocument, in ids: Set<ShapeID>) -> Bool { ids.contains { self[$0] != other[$0] } }
}

extension DocumentDelta {
    /// The step over a file that always had what `news` brought: from the file before it to the file after it, each with the news in it.
    /// They differ in what the step changed and in what the news did to either, and nothing else is looked at.
    @MainActor
    func takingIn(_ news: OutsideNews, from before: OutsideNews.Taken, to after: OutsideNews.Taken) -> DocumentDelta {
        let touched = before.shapes.union(after.shapes), first = before.file[board], last = after.file[board]
        var changes: [ShapeID: Change] = [:], boards: [BoardID: WholeBoard] = [:]
        for id in touched.union(self.changes.keys) { changes[id] = Change(before: first[id], after: last[id]) }
        for other in self.boards.keys { boards[other] = WholeBoard(before: before.file[other], after: after.file[other]) }
        for other in before.boards.union(after.boards) where other != board && boards[other] == nil {
            let first = before.file[other], last = after.file[other]
            if first.differs(from: last, in: touched) { boards[other] = WholeBoard(before: first, after: last) }
        }
        return DocumentDelta(changes, on: board, boards: boards, unreadableBoards: unreadableBoards,
                             fileValues: fileValues.reduce(into: [:]) { values, one in
                                 let isNews = news.fileValues.index(forKey: one.key) != nil
                                 values[one.key] = isNews ? FileValue(before: before.file.fileValues[one.key], after: after.file.fileValues[one.key]) : one.value
                             })
    }
}

extension DocumentDelta.Builder {
    /// The same of a step under way: what it noted from before it, from the file before it with the news in it, `before`, and as it is by
    /// now, `after`.
    @MainActor
    mutating func takeIn(_ news: OutsideNews, from before: OutsideNews.Taken, to after: OutsideNews.Taken) {
        let touched = before.shapes.union(after.shapes), first = before.file[board], last = after.file[board]
        for id in self.before.keys { self.before[id] = .some(first[id]) }
        for id in touched where self.before.index(forKey: id) == nil && first[id] != last[id] { self.before[id] = .some(first[id]) }
        for other in boardsBefore.keys { boardsBefore[other] = before.file[other] }
        for other in before.boards.union(after.boards) where other != board && !holds(other) && before.file[other].differs(from: after.file[other], in: touched) {
            boardsBefore[other] = before.file[other]
        }
        for key in news.fileValues.keys where fileValuesBefore.index(forKey: key) != nil { fileValuesBefore[key] = Held(held: before.file.fileValues[key]) }
    }
}

extension ChangeSet {
    /// What applying `delta` does: shapes that come are added, those that go removed, the rest
    /// changed (props, metadata, added values or stacking key); the stack changed if a shape came,
    /// went or changed its key. A changed shape whose box moved, and nothing else, is `moved`, as a
    /// drag's commits say, so undoing or redoing a drag costs services what the drag did. A board
    /// that comes whole is added, one that goes removed, the rest changed, and the shapes that differ
    /// on them are `elsewhere`. The file's values it changes are `fileValues`.
    public init(_ delta: DocumentDelta) {
        self.init()
        fileValues = Set(delta.fileValues.keys)
        for (id, change) in delta.changes {
            switch (change.before, change.after) {
            case (nil, _?):
                added.insert(id)
                reordered = true
            case (_?, nil):
                removed.insert(id)
                reordered = true
            case (let before?, let after?):
                changed.insert(id)
                if before.stackingKey != after.stackingKey {
                    reordered = true
                } else if let from = before.box, let to = after.box, from.size == to.size, from.origin != to.origin {
                    var only = before
                    only.box?.origin = to.origin
                    if only == after { moved.insert(id) }
                }
            case (nil, nil):
                break
            }
        }
        for (board, change) in delta.boards {
            for record in change.after.shapes where change.before[record.id] != record { elsewhere.insert(record.id) }
            for record in change.before.shapes where change.after[record.id] == nil { elsewhere.insert(record.id) }
            if change.before.shapes.isEmpty {
                boardsAdded.insert(board)
            } else if change.after.shapes.isEmpty {
                boardsRemoved.insert(board)
            } else {
                boardsChanged.insert(board)
            }
        }
    }
}
