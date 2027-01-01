import AppKit
import Canvas
import Draw
import Geometry
import Grouping
import LineRows
import Selection

/// Per editor: the copyability rules, gathered once (the registry is frozen), and what copying,
/// cutting and pasting do. Plugins reach them through `CanvasEditor`'s members below.
///
/// What goes on the pasteboard is a small file (`BoardCodec`): the copied shapes back to front, each
/// kind at its version, so a paste into a newer app migrates them as opening a board would; and
/// under each copied shape that owns a board (`BoardOwning`), what it holds, and so on down, under
/// the original ids. A copied shape is bound only to shapes copied with it: copying lets go of the
/// rest (`ShapeReferencing`), as tldraw's copy does, on each board; its names (`ShapeNaming`) are
/// kept.
///
/// A cut marks what it puts there as a cut's: a token beside the shapes, in the same write, which
/// any later write clears (a copy writes none, nor does any other app). Pasted, what a cut took
/// moves: each shape keeps its id if nothing in the file goes by it (`CanvasFile.isUnused`), so
/// whatever names it (a mention) names it again, on whatever board it lands. The first paste's
/// shapes hold the ids, so pasting again copies; undoing that paste frees them.
///
/// A container copied (`ShapeContaining`: a frame) takes what it holds, at any depth, as an owner
/// takes its board: each copy keeps the container it's in among what's copied, and one whose
/// container isn't copied is in none. A paste puts its copies in the containers they came in, then
/// settles what it put down by the in-or-out rule (`Transaction.settle`), where it lands. Copies
/// that shared a group (Grouping's) are a group of their own, under a new id, on each board, and a
/// group only one of them was in is none of theirs (`BoardGroups.copied`); a shape a cut moves
/// keeps its groups, as it keeps its id.
@MainActor
final class ClipboardState {
    /// This app's shapes on a pasteboard.
    static let shapesType = NSPasteboard.PasteboardType("com.example.InfiniteCanvas.shapes")
    /// The mark of a cut, beside the shapes: a token, fresh each cut. An app that doesn't know it
    /// pastes copies.
    static let cutType = NSPasteboard.PasteboardType("com.example.InfiniteCanvas.cut")

    private unowned let editor: CanvasEditor
    let pasteboard: NSPasteboard
    /// Each kind's rule (`ShapeCopyability`), found once.
    private let rules: [ShapeKind: @MainActor (AnyShapeRecord) -> Bool]
    private let codec: BoardCodec
    /// This app's shapes on the pasteboard, and where they came from, as of its change count when it was last read: an empty file
    /// for none this app can read, and whether the pasteboard holds this app's data at all (then nothing else is read).
    private var content: (changeCount: Int, file: CanvasFile, source: PasteSource, isApps: Bool)?
    /// What the readers (`PasteReaders`) have read of the pasteboard, as of its change count and the kits the file had on (whose readers
    /// are asked) when it was first asked: each reader's reading once, by its place among them.
    private var readings: (changeCount: Int, kits: Set<KitID>, content: PasteContent, results: [Int: PasteResult?])?

    /// Where what a paste puts down came from.
    enum PasteSource {
        /// This app's shapes, copied: pasted as copies, each naming its original (`CopiedFrom`).
        case copied
        /// This app's shapes, cut: pasted as the shapes themselves, under the ids nothing in the file goes by.
        case cut
        /// What another app put there, read by a plugin's reader (`PasteReaders`) into shapes: new shapes, no copies.
        case read
    }

    init(editor: CanvasEditor, pasteboard: NSPasteboard) {
        self.editor = editor
        self.pasteboard = pasteboard
        rules = editor.registry.contributionByKind(to: ShapeCopyability.self)
        codec = BoardCodec(registry: editor.registry)
    }

    /// Never a shape the board keeps aside; otherwise the kind's own rule, else one for every kind,
    /// else copyable.
    func isCopyable(_ record: AnyShapeRecord) -> Bool { !record.isOpaque && (rules[record.kind]?(record) ?? true) }

    /// The shapes of `ids` that can be copied, back to front, each once, with what the containers
    /// among them hold (a frame's contents), at any depth, that can be copied.
    private func copyable(_ ids: [ShapeID]) -> [AnyShapeRecord] {
        let document = editor.document, kinds = editor.registry.containingKinds
        var indices: Set<Int> = []
        for id in Set(ids) {
            guard let index = document.index(of: id), isCopyable(document.shapes[index]) else { continue }
            indices.insert(index)
            guard !kinds.isEmpty else { continue }
            for held in document.descendants(of: id, containingKinds: kinds) {
                if let at = document.index(of: held), isCopyable(document.shapes[at]) { indices.insert(at) }
            }
        }
        return indices.sorted().map { document.shapes[$0] }
    }

    /// `records`, from `document`, each in the container it's in there only if that's one of them
    /// too: a copy is in the container it was copied with, and in none if that one isn't copied, so
    /// what's written is whole, and holds no container a board doesn't need.
    private func keepingContainers(_ records: [AnyShapeRecord], of document: CanvasDocument) -> [AnyShapeRecord] {
        let kinds = editor.registry.containingKinds
        var copied: Set<ShapeID>?
        return records.map { record in
            guard let named = record.container else { return record }
            let ids = copied ?? Set(records.map(\.id))
            copied = ids
            let kept = document.container(of: record, containingKinds: kinds).flatMap { ids.contains($0) ? $0 : nil }
            return kept == named ? record : record.copy(as: record.id, container: kept)
        }
    }

    func canCopy(_ ids: [ShapeID]) -> Bool {
        ids.contains { id in editor.document[id].map(isCopyable) ?? false }
    }

    /// `records`, each shape they're bound to (`ShapeReferencing`) or name (`ShapeNaming`) renamed
    /// by `rename` if it's one of them; otherwise a binding is let go of, and a name is renamed by
    /// `naming` (a shape copied with them on another board of the tree), else kept. A record whose
    /// kind can't let go of a shape it's bound to (one `context` doesn't have) is left out, and
    /// then so may be those bound to it.
    private func carry(_ records: [AnyShapeRecord], renaming rename: (ShapeID) -> ShapeID, naming: (ShapeID) -> ShapeID? = { _ in nil },
                       in context: ShapeContext) -> [AnyShapeRecord] {
        var kept = Set(records.map(\.id))
        restart: while true {
            var carried: [AnyShapeRecord] = []
            for record in records where kept.contains(record.id) {
                guard let remapped = record.remappingReferences({ kept.contains($0) ? rename($0) : nil },
                                                                naming: { kept.contains($0) ? rename($0) : naming($0) }, in: context) else {
                    kept.remove(record.id)
                    continue restart          // those carried already may name it
                }
                carried.append(remapped)
            }
            return carried
        }
    }

    /// Whether the shape's board is one the app shows: its kind owns boards (`BoardOwning`). A board
    /// any other shape has in the file is kept there, never copied or pasted.
    private func ownsBoard(_ record: AnyShapeRecord) -> Bool { editor.registry.boardOwningKinds.contains(record.kind) }

    /// The boards under `owner`, breadth first, by owner: on each, the shapes `keeping` keeps,
    /// carried on their board, and under each of those that owns a board, what it holds. A shape
    /// left out takes the boards under it with it. `isWhole` is whether nothing was left out: no
    /// shape, and no board of a shape that doesn't own boards.
    private func boards(under owner: AnyShapeRecord, reading board: (ShapeID) -> CanvasDocument,
                        keeping: (AnyShapeRecord) -> Bool) -> (boards: [ShapeID: CanvasDocument], isWhole: Bool) {
        var boards: [ShapeID: CanvasDocument] = [:], isWhole = true
        var owners = [owner], next = 0
        while next < owners.count {
            let owner = owners[next]
            next += 1
            let document = board(owner.id)
            guard !document.shapes.isEmpty else { continue }
            guard ownsBoard(owner) else {
                isWhole = false
                continue
            }
            let kept = keepingContainers(carry(document.shapes.filter(keeping), renaming: { $0 },
                                               in: ShapeContext(document: document, registry: editor.registry)), of: document)
            if kept.count != document.shapes.count { isWhole = false }
            guard !kept.isEmpty else { continue }
            boards[owner.id] = CanvasDocument(shapes: kept)
            owners += kept
        }
        return (boards, isWhole)
    }

    /// The copyable shapes of `ids` as a small file, with what those that own boards hold and what the
    /// containers among them hold, and those of them copied whole (with everything under them: a
    /// container is whole without what it holds, which a deletion leaves); nil with none.
    /// The shapes of a kind that takes bound shapes (`TakesBoundShapes`) among them take along what is bound only to
    /// shapes copied (`ShapeContext.takenAlong(by:)`: an arrow from one copied table to another, selected or not),
    /// which is `along`, those that can be copied; a cut does not ask for them: the core's deletion takes the ones bound to a shape that really goes.
    private func gather(_ ids: [ShapeID]) -> (file: CanvasFile, copied: [ShapeID], whole: Set<ShapeID>, along: Set<ShapeID>)? {
        var records = copyable(ids)
        let document = editor.document
        let along = Set(editor.shapeContext.takenAlong(by: Set(records.map(\.id))).compactMap { id in document[id].flatMap { isCopyable($0) ? id : nil } })
        if !along.isEmpty {
            records = (records + along.compactMap { document[$0] }).sorted { (document.index(of: $0.id) ?? 0) < (document.index(of: $1.id) ?? 0) }
        }
        let copied = keepingContainers(carry(records, renaming: { $0 }, in: editor.shapeContext), of: editor.document).map(editor.asCopied)
        guard !copied.isEmpty else { return nil }
        var children: [ShapeID: CanvasDocument] = [:], whole: Set<ShapeID> = []
        for record in copied {
            let under = boards(under: record, reading: { editor.contents(of: BoardID(owner: $0)) }, keeping: isCopyable)
            children.merge(under.boards.mapValues { CanvasDocument(shapes: $0.shapes.map(editor.asCopied)) }) { old, _ in old }
            if under.isWhole { whole.insert(record.id) }
        }
        return (CanvasFile(root: CanvasDocument(shapes: copied), children: children), copied.map(\.id), whole, along)
    }

    /// Puts copies of the copyable shapes of `ids` on the pasteboard, in place of what was there,
    /// with what those that own boards hold, and what the containers among them hold, marked as a
    /// cut's if `cut`. Returns the shapes copied, back to front, and those of them copied whole; with
    /// none, the pasteboard is left as it was.
    private func copyReportingWhole(_ ids: [ShapeID], cut: Bool) -> (copied: [ShapeID], whole: Set<ShapeID>, along: Set<ShapeID>) {
        guard let gathered = gather(ids) else { return ([], [], []) }
        let file = gathered.file
        let data: Data
        do {
            data = try codec.encode(file)
        } catch {
            assertionFailure("copied shapes don't encode: \(error)")
            return ([], [], [])
        }
        pasteboard.clearContents()
        pasteboard.setData(data, forType: Self.shapesType)
        if cut { pasteboard.setString(UUID().uuidString, forType: Self.cutType) }
        content = (pasteboard.changeCount, file, cut ? .cut : .copied, true)
        return (gathered.copied, gathered.whole, gathered.along)
    }

    /// Puts copies of the copyable shapes of `ids` on the board as a paste puts them, without the
    /// pasteboard (it is not touched), selected, `offset` from where they are, in one step,
    /// "Duplicate". Returns the copies, back to front (those not in another copy's container); none
    /// for nothing that can be copied, or a container that takes nothing. `carried`: a drag takes them from there.
    @discardableResult
    func duplicate(_ ids: [ShapeID], offset: CGPoint, carried: Bool) -> [ShapeID] {
        guard let gathered = gather(ids) else { return [] }
        return place(gathered.file, source: .copied, named: "Duplicate", at: nil, offsetBy: offset, carried: carried)
    }

    /// Puts copies of the copyable shapes of `ids` on the pasteboard, in place of what was there.
    /// Returns the shapes copied, back to front; with none, the pasteboard is left as it was.
    @discardableResult
    func copy(_ ids: [ShapeID]) -> [ShapeID] { copyReportingWhole(ids, cut: false).copied }

    /// The shapes of the board a copy of `ids` would take, back to front, which Copy as Image draws;
    /// nil when none of them can be copied. The pasteboard is not touched.
    func shapes(copying ids: [ShapeID]) -> [ShapeID]? { gather(ids)?.copied }

    /// Copies, marked as a cut's, then deletes what it copied whole, in one transaction: what can't
    /// be copied stays, and so does a shape holding a board where something couldn't be (their ids
    /// are in use, so a paste copies them). A container goes with what it holds that was copied;
    /// what it holds that couldn't be stays, let go of (the core's deletion).
    func cut(_ ids: [ShapeID]) {
        let copied = copyReportingWhole(ids, cut: true), whole = copied.whole
        guard !whole.isEmpty else { return }
        // What went with what was cut, so the step says it ("Cut Table and 3 Arrows"): what the delete took besides (an arrow to
        // a table not cut, one between tables cut) and what a container held that left with it. The shapes the copy took along
        // are not asked for: the core's deletion takes the ones bound to a shape that really goes (a read-only shape refused, or
        // one that owns a board holding one, stays, and its arrows with it).
        let document = editor.document
        let asked = Set(ids).intersection(whole)
        let along = copied.along.subtracting(ids)
        editor.transact("Cut") { tx in
            tx.delete(whole.subtracting(along))
            var counts = tx.deletedAlong
            for id in whole.subtracting(asked).subtracting(along) where tx.document[id] == nil {
                guard let kind = document[id]?.kind else { continue }
                if let at = counts.firstIndex(where: { $0.kind == kind }) { counts[at].count += 1 } else { counts.append(KindCount(kind: kind, count: 1)) }
            }
            tx.stepName = DeleteSteps.name("Cut", asked: asked.filter { tx.document[$0] == nil }.compactMap { document[$0]?.kind }, along: counts, in: editor.registry)
        }
        editor.hovered = nil
    }

    /// This app's shapes as they're on the pasteboard: less those this app can't read (a kind it doesn't install, a newer version of
    /// one, a board format it doesn't know) and those that can't do without them; and under each that owns a board here, what it
    /// holds, read the same way; and whether a cut put it there. Nil when the pasteboard holds none of this app's data at all.
    /// Read again only when the pasteboard has changed.
    private func appShapes() -> (file: CanvasFile, source: PasteSource)? {
        let changeCount = pasteboard.changeCount
        if let content, content.changeCount == changeCount {
            return content.isApps ? (content.file, content.source) : nil
        }
        var file = CanvasFile(), source = PasteSource.copied
        let data = pasteboard.data(forType: Self.shapesType)
        if let data, let board = try? codec.decode(data) {
            let readable = { (record: AnyShapeRecord) in !record.isOpaque }
            let root = carry(board.file.root.shapes.filter(readable), renaming: { $0 },
                             in: ShapeContext(document: board.file.root, registry: editor.registry))
            var children: [ShapeID: CanvasDocument] = [:]
            for record in root {
                children.merge(boards(under: record, reading: { board.file[BoardID(owner: $0)] }, keeping: readable).boards) { old, _ in old }
            }
            file = CanvasFile(root: CanvasDocument(shapes: root), children: children)
            source = pasteboard.string(forType: Self.cutType) != nil ? .cut : .copied
        }
        content = (changeCount, file, source, data != nil)
        return data == nil ? nil : (file, source)
    }

    /// What the pasteboard holds besides this app's shapes, read once a change of it (or of the kits on, which pick the readers).
    private func pasteContent() -> PasteContent {
        let changeCount = pasteboard.changeCount, kits = editor.kits
        if let readings, readings.changeCount == changeCount, readings.kits == kits { return readings.content }
        let content = PasteContent.reading(pasteboard)
        readings = (changeCount, kits, content, [:])
        return content
    }

    /// What a reader of `role` reads of the pasteboard: the first in plugin order (`PasteReaders`, a reader whose plugin's kit is
    /// off never asked) that reads something, and what it read. Each reader reads once a change of the pasteboard.
    private func reading(_ role: PasteReader.Role) -> (name: String, result: PasteResult)? {
        let content = pasteContent()
        for (place, entry) in editor.contributions(to: PasteReaders.self).enumerated() where entry.value.role == role {
            let reader = entry.value
            if let sniff = reader.sniff, !sniff(content) { continue }
            let result: PasteResult?
            if let known = readings?.results[place] {
                result = known
            } else {
                result = reader.read(content, editor)
                readings?.results[place] = .some(result)
            }
            if let result, !result.isEmpty { return (reader.name, result) }
        }
        return nil
    }

    /// What a paste would put down: this app's shapes if the pasteboard holds any (and nothing else, when it holds some this app
    /// can't read), else what the first recognizing reader on in the file reads of it.
    private func pasteable() -> (name: String?, result: PasteResult, source: PasteSource)? {
        if let app = appShapes() {
            return app.file.root.shapes.isEmpty ? nil : (nil, .shapes(app.file), app.source)
        }
        return reading(.recognizing).map { ($0.name, $0.result, .read) }
    }

    /// Whether a paste would put anything down: rows, this app's shapes, or a recognizing reader that sniffs what is there.
    var hasShapes: Bool {
        if RowsPasteboard.holdsRows(pasteboard) { return true }
        if let app = appShapes() { return !app.file.root.shapes.isEmpty }
        let readers = editor.contributions(to: PasteReaders.self).filter { $0.value.role == .recognizing }
        guard !readers.isEmpty else { return false }
        let content = pasteContent()
        for entry in readers {
            guard let sniff = entry.value.sniff else { return reading(.recognizing) != nil }
            if sniff(content) { return true }
        }
        return false
    }

    /// Whether a plain reader reads something of the pasteboard (Paste as Note).
    var hasPlainReading: Bool { reading(.plain) != nil }

    /// The shapes on the pasteboard, on top of the board, then selected (tldraw's paste). They land
    /// centered on `point` (world units) when there is one (the context menu's Paste, at its
    /// click); else where they were copied from if any of them would be in view there, and
    /// otherwise centered in the view. A shape that owns a board goes in with what it holds, all
    /// the way down, and a container with what it holds, each in the container it came in.
    ///
    /// What a copy put there pastes as copies, with new ids, each copy's `CopiedFrom` naming its
    /// original. What a cut put there moves: each shape keeps its id if nothing in the file goes by
    /// it (`isUnused`: the shapes a cut took, until they're pasted), and its `CopiedFrom` stays as
    /// it was, since it's the same shape; the rest are copies. Either way one map renames every id
    /// on every board of what's pasted: a binding or a name (`ShapeNaming`) of a shape pasted with
    /// it names that shape as pasted, a name of anything else is kept, and a container is the
    /// container as pasted.
    ///
    /// Where it lands, what's pasted is put down as one, by the in-or-out rule
    /// (`Transaction.settle`): into the container holding most of it, nudged in across its edge, or
    /// out of those it reaches into, gliding there; what's selected is what isn't in another shape
    /// pasted with it. A read-only container (a locked frame) takes nothing: a paste it would take
    /// puts nothing down, and services hear the container refused (it shakes). What a cut took is
    /// moved, not made, to what judges what a place takes (`Transaction.treatAsMoved`), so a place that
    /// refuses a drop refuses its paste the same way.
    ///
    /// What a reader read from text lands centered on `point`, else in the middle of the view: it was
    /// copied from nowhere on the board.
    ///
    /// What a reader gave as a draw program (`DrawPut`) is put down by Draw instead: the shapes the file has by kind and title
    /// are restated, the nearest first, the rest made, landing beside the selection (centered on `point` for a click or the
    /// pointer), selected, in one step, "Paste" and the reader's name.
    func paste(centeredAt point: CGPoint? = nil) {
        if RowsPasteboard.holdsRows(pasteboard) {
            pasteRows(at: point)
            return
        }
        guard let (name, result, source) = pasteable() else {
            // Paste was lit by a reader's sniff (cheap, so it can say yes to text that reads as nothing): a key that does nothing says so.
            if hasShapes { editor.announce("Nothing to paste", priority: .low) }
            return
        }
        switch result {
        case .shapes(let file):
            place(file, source: source, named: "Paste", at: point ?? (source == .read ? viewMiddle : nil), offsetBy: nil)
        case .put(let program):
            putDown(program, at: point.map(PutSite.centered) ?? .beside(editor.selectedShapeIDs), named: "Paste \(name ?? "")")
        }
    }

    /// Rows on the pasteboard, put down: after the last row selected inside a shape that takes them (Selection's items), else
    /// out on their own, the kind's take-out, at a click's point or beside the selection (in view with none), selected,
    /// its name typed. A cut's rows move (`pasteRows`). Nothing for rows this app can't read.
    private func pasteRows(at point: CGPoint?) {
        guard let payload = RowsPasteboard.read(from: pasteboard, registry: editor.registry) else {
            editor.announce("Nothing to paste", priority: .low)
            return
        }
        editor.endEditing()
        if point == nil, let selection = editor.selectedItems, let record = editor.document[selection.shape],
           record.kind == payload.carrier.kind, let moving = editor.registry.rowMoving(of: record.kind) {
            // After the last row selected: before the row that follows it.
            let order = moving.rowIDs(of: record) ?? [], selected = Set(selection.acting.compactMap { $0.base as? PartID })
            let last = order.lastIndex { selected.contains($0) }
            let before = last.flatMap { $0 + 1 < order.count ? order[$0 + 1] : nil }
            if last != nil {
                editor.pasteRows(payload, to: .into(selection.shape, before: before))
                return
            }
        }
        editor.pasteRows(payload, to: point.map { .board(origin: $0) } ?? .beside(editor.selectedShapeIDs))
    }

    /// Paste as Note (⌥⇧⌘V): what the first plain reader on in the file reads of the pasteboard, put down beside the selection,
    /// selected, in one step, "Paste as Note". Nothing for a pasteboard no plain reader reads.
    func pasteAsNote() {
        guard let (_, result) = reading(.plain) else { return }
        switch result {
        case .shapes(let file): place(file, source: .read, named: "Paste as Note", at: viewMiddle, offsetBy: nil)
        case .put(let program): putDown(program, at: .beside(editor.selectedShapeIDs), named: "Paste as Note")
        }
    }

    /// Draw puts `program` down at `site` in one step, `name`, not an agent's; what lands is selected (what isn't in another shape
    /// landed with it) and announced. A put that is refused (a board or container that takes nothing, a value that can't be
    /// written) leaves no step and changes nothing.
    private func putDown(_ program: DrawPut, at site: PutSite, named name: String) {
        editor.endEditing()
        let landed: [ShapeID]
        let before = editor.revision, existing = editor.document
        do {
            landed = try editor.undoHistory.group(name) { try Draw.put(program, at: site, in: editor, step: name) }
        } catch {
            // Refused as a shape paste is: said, and the shapes it was beside shake (a locked frame that would take it).
            if case .beside(let ids) = site, !ids.isEmpty { editor.refuseChanges(to: Set(ids)) }
            editor.announce((error as? DrawError)?.message ?? "Nothing was pasted")
            return
        }
        guard !landed.isEmpty else {
            // Restated only shapes of other boards: it did something, and says so.
            if editor.revision != before { editor.announce("Pasted into shapes on other boards", priority: .low) }
            return
        }
        let kinds = editor.registry.containingKinds, document = editor.document
        // What it made and what it changed are selected, and said; a paste that changed nothing selects all it found, and says so.
        // A shape counts as changed where its record did, or where a shape the put changed or made is bound to it (a key re-aimed or
        // added lives on its arrow, never on the table's record).
        let bound = shapes(of: landed, boundByChangesFrom: existing)
        let made = landed.filter { existing[$0] == nil }
        let changed = landed.filter { id in existing[id].map { differs($0, from: document[id]) || bound.contains(id) } ?? false }
        let touched = made + changed, shown = touched.isEmpty ? landed : touched
        let inside = Set(shown)
        editor.selectedShapeIDs = shown.filter { id in !(document.container(of: id, containingKinds: kinds).map(inside.contains) ?? false) }
        // A block wider than the view (a schema of forty tables) is brought into it; one in view leaves the camera alone, unless the
        // view is so far out it lands as a sketch: then the view zooms in to fit it, no closer than 100%.
        if case .beside(let ids) = site { editor.revealIfOffscreen(shown, keeping: ids, zoomingIn: true) } else { editor.revealIfOffscreen(shown, zoomingIn: true) }
        guard !touched.isEmpty || editor.revision != before else {
            editor.announce(ClipboardStyle.nothingChanged, priority: .low)
            return
        }
        // Changes none of the shapes it found says (a pill on another board): said without counting what didn't change.
        guard !touched.isEmpty else { return editor.announce(ClipboardStyle.updated, priority: .low) }
        editor.announce(pastedSummary(made: made, changed: changed, labels: program.labels), priority: .low)
    }

    /// Whether `now` is not `old`, a move of its box aside: a shape only the push moved (one that grew above it in the same paste,
    /// `makeRoom`) is not one the paste changed.
    private func differs(_ old: AnyShapeRecord, from now: AnyShapeRecord?) -> Bool {
        var old = old
        if let origin = now?.box?.origin, old.box != nil { old.box?.origin = origin }
        return old != now
    }

    /// Which of `shapes` a shape that changed since `old`, was made or was taken away is bound to first (an arrow of a key added,
    /// re-aimed or let go: the shape it starts from, which its kind lists first; the shape it points to is not what changed),
    /// by what its kind says (`remappingReferences`), the shape before and after.
    private func shapes(of shapes: [ShapeID], boundByChangesFrom old: CanvasDocument) -> Set<ShapeID> {
        let wanted = Set(shapes), document = editor.document, context = editor.shapeContext
        var found: Set<ShapeID> = []
        func visit(_ record: AnyShapeRecord) {
            var first: ShapeID?
            _ = record.remappingReferences({ id in
                first = first ?? id
                return id
            }, in: context)
            if let first, wanted.contains(first) { found.insert(first) }
        }
        for record in document.shapes where !wanted.contains(record.id) && old[record.id].map({ differs($0, from: record) }) ?? true {
            visit(record)
            if let was = old[record.id] { visit(was) }
        }
        for was in old.shapes where document[was.id] == nil { visit(was) }
        return found
    }

    /// What a put did, for VoiceOver: the kinds it made and the kinds whose shapes it changed, by their labels ("Pasted 2 Tables and
    /// API, updated Table"), a kind the put names itself (`DrawPut.labels`) by that. A shape it restated as it was isn't counted.
    private func pastedSummary(made: [ShapeID], changed: [ShapeID], labels: [String: String]) -> String {
        let registry = editor.registry
        func counts(_ ids: [ShapeID]) -> String {
            var order: [ShapeKind] = [], counts: [ShapeKind: Int] = [:]
            for kind in ids.compactMap({ editor.document[$0]?.kind }) {
                if counts[kind] == nil { order.append(kind) }
                counts[kind, default: 0] += 1
            }
            return DeleteSteps.list(order.map { kind in
                let label = labels[kind.rawValue] ?? registry.label(of: kind).name
                return counts[kind] == 1 ? label : "\(counts[kind]!) \(DeleteSteps.plural(label))"
            })
        }
        switch (made.isEmpty, changed.isEmpty) {
        case (false, true): return "Pasted \(counts(made))"
        case (true, false): return "Updated \(counts(changed))"
        default: return "Pasted \(counts(made)), updated \(counts(changed))"
        }
    }

    /// The middle of what the view shows of the board, clear of what the window covers, in world units; nil
    /// before the view has a size.
    private var viewMiddle: CGPoint? {
        let view = editor.unobscuredViewport
        return view.isEmpty ? nil : editor.camera.toWorld(view).center
    }

    /// Puts `file`'s shapes down, as `paste` describes: centered on `point`, else where they were copied from
    /// if in view, else centered in the view; or, with `fixed` (a duplicate's), settled where they are and then
    /// moved by it; `carried`, a drag is about to take them, so in a line they stay where they are put (`Transaction.willCarry`).
    /// Returns the selected copies.
    @discardableResult
    private func place(_ file: CanvasFile, source: PasteSource, named name: String, at point: CGPoint?, offsetBy fixed: CGPoint?,
                       carried isCarried: Bool = false) -> [ShapeID] {
        let shapes = Array(file.root.shapes)
        guard !shapes.isEmpty else { return [] }
        editor.endEditing()
        let target = editor.file, kinds = editor.registry.containingKinds
        var ids: [ShapeID: ShapeID] = [:]
        for board in file.everyBoard {
            for record in file[board].shapes { ids[record.id] = source == .cut && target.isUnused(record.id) ? record.id : ShapeID() }
        }
        // A read-only container a paste would go in refuses it whole (`transactWhole`): nothing is put
        // down, no step is left, and the container shakes.
        let outcome = editor.transactWhole(name) { transaction -> (selected: [ShapeID], nudges: [ShapeID: CGPoint]) in
            // What a cut took comes back moved, not made: a place refuses it as it refuses a drop.
            transaction.treatAsMoved(ids.lazy.filter { $0.key == $0.value }.map(\.key))
            let carried = carry(shapes, renaming: { ids[$0]! }, naming: { ids[$0] }, in: transaction.shapes)
            let groups = copiedGroups(of: carried, renaming: ids)
            for record in carried {
                transaction.insert(pasted(record, as: ids[record.id]!, renaming: ids, groups: groups, copy: source != .read),
                                   contents: pastedBoards(under: record.id, in: file, renaming: ids, copies: source != .read))
            }
            for record in shapes where stoodInLine(record, in: file) { transaction.givesSize(ids[record.id]!) }
            let placed = shapes.compactMap { ids[$0.id] }.filter { transaction.document[$0] != nil }
            if isCarried { transaction.willCarry(placed) }
            let centered = point.flatMap { point in transaction.shapes.bounds(of: placed).map { point - $0.center } }
            // A paste moves what it puts down before it settles it; a duplicate settles it where it is (a
            // container's copy lies over its original and doesn't take it in, the copies go in the
            // containers their originals are in, and nothing that merely lies there comes along) and then
            // moves it beside the original.
            if fixed == nil, let offset = centered ?? offset(placing: placed, in: transaction.shapes), offset != .zero {
                transaction.translate(Set(placed), by: offset)
            }
            guard case .settled(let nudges) = transaction.settle(placed, takingIn: fixed == nil, apart: fixed == nil) else { throw Transaction.Refused() }
            if let fixed, fixed != .zero { transaction.translate(Set(placed), by: fixed) }
            let pastedIDs = Set(placed), document = transaction.document
            let tops = placed.filter { id in !(document.container(of: id, containingKinds: kinds).map(pastedIDs.contains) ?? false) }
            return (tops, nudges)
        }
        guard let pasting = outcome else { return [] }
        editor.selectedShapeIDs = pasting.selected
        editor.glide(pasting.nudges)
        return pasting.selected
    }

    /// Whether a shape on its way down was in a container's line, one that came with it in `file` or the one its original stands in: it
    /// is the size it was there, so the line it goes in, as it comes, has none to give it (`FitsLines`).
    private func stoodInLine(_ record: AnyShapeRecord, in file: CanvasFile) -> Bool {
        if let holder = record.container.flatMap({ file.root[$0] }) { return editor.registry.contentLine(of: holder) != nil }
        return editor.shapeContext.lineHolder(of: record.id) != nil
    }

    /// `record` under `id`: under its own, the shape itself, moved; under a new one, a copy, naming
    /// the shape it's a copy of (with `copy`: not a shape a reader read, which is a copy of nothing), in the
    /// groups `groups` gives it (`copiedGroups`). In the container it came in, as pasted (`ids`), if one.
    private func pasted(_ record: AnyShapeRecord, as id: ShapeID, renaming ids: [ShapeID: ShapeID],
                        groups: [ShapeID: [String]], copy: Bool) -> AnyShapeRecord {
        var shape = record.copy(as: id, container: record.container.flatMap { ids[$0] })
        if id != record.id {
            if copy { shape.meta[CopiedFrom.self] = CopySource(shape: record.id) }
            if let path = groups[record.id] { shape[GroupsProperty.self] = path }
        }
        return shape
    }

    /// The groups the copies among `records` (one board's, those `ids` gives new ids) are in, by the
    /// id each was copied from: those two or more of them share, under new ids, and none that only
    /// one is in (`BoardGroups.copied`). A shape that keeps its id isn't among them.
    private func copiedGroups(of records: [AnyShapeRecord], renaming ids: [ShapeID: ShapeID]) -> [ShapeID: [String]] {
        var paths: [ShapeID: [String]] = [:]
        for record in records where ids[record.id] != record.id {
            if let path = record[GroupsProperty.self], !path.isEmpty { paths[record.id] = path }
        }
        guard !paths.isEmpty else { return [:] }
        return BoardGroups.copied(paths) { UUID().uuidString }
    }

    /// The boards under `owner` in `file` as pasted, each under its owner's id as pasted (`ids`),
    /// their shapes naming each other as pasted.
    private func pastedBoards(under owner: ShapeID, in file: CanvasFile, renaming ids: [ShapeID: ShapeID], copies: Bool) -> [ShapeID: CanvasDocument] {
        var boards: [ShapeID: CanvasDocument] = [:]
        var owners = [owner], next = 0
        while next < owners.count {
            let owner = owners[next]
            next += 1
            guard let board = file.children[owner] else { continue }
            let carried = carry(Array(board.shapes), renaming: { ids[$0]! }, naming: { ids[$0] },
                                in: ShapeContext(document: board, registry: editor.registry))
            let groups = copiedGroups(of: carried, renaming: ids)
            boards[ids[owner]!] = CanvasDocument(shapes: carried.map { pasted($0, as: ids[$0.id]!, renaming: ids, groups: groups, copy: copies) })
            owners += carried.map(\.id)
        }
        return boards
    }

    /// How far to move just-pasted shapes: nowhere if any of them is in view (touching counts, as
    /// tldraw's does; a straight line's bounds have no height), or the view has no size to tell;
    /// else so they're centered in it.
    private func offset(placing ids: [ShapeID], in shapes: ShapeContext) -> CGPoint? {
        let size = editor.viewportSize
        guard size.width > 0, size.height > 0, let bounds = shapes.bounds(of: ids) else { return nil }
        let view = editor.camera.toWorld(CGRect(origin: .zero, size: size))
        guard !ids.contains(where: { shapes.bounds(of: [$0])?.touches(view) == true }) else { return nil }
        return view.center - bounds.center
    }
}

extension ClipboardState: EditorService {}

extension CanvasEditor {
    var clipboard: ClipboardState? { service(ClipboardState.self) }

    /// The rows selected inside the shape a key, the menu bar or a right-click copies (Selection's items): their ids, and the
    /// shape.
    private func selectedRows(for subject: CommandSubject) -> (rows: [PartID], shape: ShapeID)? {
        guard let selection = selectedItems, subject.shapes == [selection.shape] else { return nil }
        let rows = selection.acting.compactMap { $0.base as? PartID }
        return rows.isEmpty ? nil : (rows, selection.shape)
    }

    /// ⌘C with rows selected inside the shape: the rows on the pasteboard, with the arrows they start. Whether it took the key.
    func copySelectedRows(for subject: CommandSubject) -> Bool {
        guard let (rows, shape) = selectedRows(for: subject) else { return false }
        copyRows(rows, of: shape)
        return true
    }

    /// ⌘X with rows selected inside the shape: the rows on the pasteboard as a cut's, taken out with every arrow bound to them,
    /// one step that counts them ("Cut Columns and 2 Arrows"). Whether it took the key.
    func cutSelectedRows(for subject: CommandSubject) -> Bool {
        guard session == nil, let (rows, shape) = selectedRows(for: subject) else { return false }
        cutRows(rows, of: shape)
        return true
    }

    /// Whether the shape is there and its kind's rule (`ShapeCopyability`) lets it be copied.
    /// Without the Clipboard plugin, false.
    public func isCopyable(_ id: ShapeID) -> Bool {
        guard let record = document[id], let clipboard else { return false }
        return clipboard.isCopyable(record)
    }

    /// Whether some of these shapes can be copied: what Copy, Cut and Duplicate act on.
    public func canCopy(_ ids: [ShapeID]) -> Bool { clipboard?.canCopy(ids) ?? false }

    /// Whether ⌘V would paste anything: the pasteboard holds this app's shapes, some of which it
    /// can read, or something a recognizing reader on in the file sniffs (`PasteReaders`), nothing is under way, and the
    /// board shown takes shapes (not a locked subboard's, `isBoardReadOnly`).
    public var canPaste: Bool { session == nil && !isBoardReadOnly && clipboard?.hasShapes == true }

    /// Puts copies of the selected shapes that can be copied beside them, as ⌘D does (`duplicateBeside`).
    public func duplicateSelection() { duplicateBeside(selectedShapeIDs) }

    /// Copies the shapes of `ids` that can be copied beside them, `ClipboardStyle.duplicateOffset` view
    /// points down and right, selected, in one step, "Duplicate": what `.duplicate` does to its shapes.
    /// Nothing mid-gesture or on a board that takes no shapes.
    public func duplicateBeside(_ ids: [ShapeID]) {
        guard session == nil else { return }
        let step = ClipboardStyle.duplicateOffset / camera.zoom
        duplicate(ids, offsetBy: CGPoint(x: step, y: step))
    }

    /// Copies the shapes of `ids` that can be copied on the board, selected, `offset` (world units) from
    /// where they are, in one step, "Duplicate", and returns the copies. The pasteboard is not touched.
    /// Allowed mid-gesture, for a drag with ⌥ that carries copies (`carried`); none for a board that takes nothing.
    @discardableResult
    public func duplicate(_ ids: [ShapeID], offsetBy offset: CGPoint = .zero, carried: Bool = false) -> [ShapeID] {
        guard !isBoardReadOnly else { return [] }
        return clipboard?.duplicate(ids, offset: offset, carried: carried) ?? []
    }

    /// ⌘C: puts copies of the selected shapes that can be copied on the pasteboard.
    public func copySelection() { copy(selectedShapeIDs) }

    /// ⌘X: copies the selected shapes that can be copied, then deletes those copied whole (`cut`).
    /// Does nothing mid-gesture.
    public func cutSelection() { cut(selectedShapeIDs) }

    /// Copies the shapes of `ids` that can be copied, and returns them, back to front. Shapes they're
    /// bound to that aren't copied with them are let go of in the copy (an arrow's end stays where
    /// it is drawn); a shape that can't let go of one (it can't find it) isn't copied. Names
    /// (`ShapeNaming`: a mention) are kept. A shape that owns a board is copied with what the board
    /// holds that can be copied, all the way down.
    @discardableResult
    public func copy(_ ids: [ShapeID]) -> [ShapeID] { clipboard?.copy(ids) ?? [] }

    /// Copies the shapes of `ids` that can be copied, as a cut, then deletes those copied whole, in
    /// one transaction: a shape whose board, or a board under it, holds one that couldn't be copied
    /// stays. Pasted, what it deleted moves back in under the ids it had (see `paste`). Shapes bound
    /// to what it deletes let go of it here, and a move doesn't bind them again; names of it (a
    /// mention) are kept, and name it again once it's pasted. Does nothing mid-gesture.
    public func cut(_ ids: [ShapeID]) {
        guard session == nil else { return }
        clipboard?.cut(ids)
    }

    /// ⌘V: puts down what's on the pasteboard, selected: what was copied as copies, with new ids
    /// (see `CopiedFrom`); what was cut moved, each shape under the id it had, unless something in
    /// the file goes by it now (a shape an earlier paste put there), where it's a copy. Ends
    /// editing; does nothing mid-gesture, on a board that takes no shapes (`isBoardReadOnly`), or
    /// with nothing on the pasteboard it can paste.
    public func paste() {
        guard canPaste else { return }
        clipboard?.paste()
    }

    /// The context menu's Paste: as ⌘V, but what's put down lands centered on `point` (world
    /// units), where the menu was asked for, wherever it was copied from.
    public func paste(centeredAt point: CGPoint) {
        guard canPaste else { return }
        clipboard?.paste(centeredAt: point)
    }

    /// Whether Paste as Note would put anything down: a plain reader on in the file reads the pasteboard, nothing is under way,
    /// and the board shown takes shapes.
    public var canPasteAsNote: Bool { session == nil && !isBoardReadOnly && clipboard?.hasPlainReading == true }

    /// ⌥⇧⌘V: what a plain reader reads of the pasteboard (StickyNotes': any text, or a text file's, one note), put down beside the
    /// selection, selected, in one step, "Paste as Note". Ends editing; nothing mid-gesture, on a board that takes no shapes, or
    /// with nothing a plain reader reads.
    public func pasteAsNote() {
        guard canPasteAsNote else { return }
        clipboard?.pasteAsNote()
    }

    /// ⇧⌘V: as ⌘V, but what's put down lands centered on the pointer (`pointerWorldLocation`) while it's
    /// over the canvas (`isPointerOverCanvas`, and inside the view); otherwise as ⌘V pastes.
    public func pasteAtPointer() {
        guard canPaste else { return }
        let view = CGRect(origin: .zero, size: viewportSize)
        if isPointerOverCanvas, view.contains(camera.toView(pointerWorldLocation)) {
            paste(centeredAt: pointerWorldLocation)
        } else {
            paste()
        }
    }

    /// Whether Copy as Image has anything to draw: some selected shape can be copied, or, with nothing
    /// selected, some shape of the board shown can.
    public var canCopyAsImage: Bool {
        guard let clipboard else { return false }
        return clipboard.canCopy(selectedShapeIDs.isEmpty ? document.shapes.map(\.id) : selectedShapeIDs)
    }

    /// The shapes Copy as Image draws, back to front: those a copy of the selection would take (what
    /// the containers among them hold too), or, with nothing selected, every shape of the board shown
    /// that can be copied (so what the board keeps aside, and a kind that is `uncopyable`, aren't
    /// drawn). None with none. The pasteboard is not touched.
    public func imageShapes() -> [ShapeID] {
        clipboard?.shapes(copying: selectedShapeIDs.isEmpty ? document.shapes.map(\.id) : selectedShapeIDs) ?? []
    }
}
