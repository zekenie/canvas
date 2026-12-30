import AppKit
import Canvas
import Geometry
import Selection

/// Gives a shape the time it's put at. A commit's shapes are only noted as it lands, and worked out as its step closes (a drag's release,
/// a paste), so a drag over the hours writes nothing and the whole of it is one step: the slot it's left over, the place that time gives it,
/// and, off the hours or on a board without any, none. One a tool puts down is given its time as it lands (`fit`).
@MainActor
final class SchedulingService {
    unowned let editor: CanvasEditor
    /// The kinds that can be planned, asked of every shape a commit changed.
    private let schedulable: Set<ShapeKind>
    /// The shapes the step under way has put somewhere, and what each was as the step found it.
    private var pending: [ShapeID: Pending] = [:]
    /// What a drag is over, kept from its first frame to its last.
    private var preview: (board: BoardID, hours: Hours, others: [Hours.Taken])?
    /// Every box the drag under way moved, among which is the one that was pressed, and where it put each (`landed(_:_:)`).
    private var moved: [ShapeID: CGPoint] = [:]
    /// Those with no time that were just beside the hours as they were pressed, till the pointer leaves that place: one parked there
    /// can be nudged.
    private var parked: [ShapeID: Bool] = [:]
    /// Those `fit` has written a time on, till the commit that puts them down is heard.
    private var fitted: Set<ShapeID> = []
    /// Where in what holds it each planned shape was as that first took it along. A container carries it from there, and not from where
    /// it lies, which goes by the quarter hour and by what else is at its time: many small moves come to what one would, and some of them
    /// undone, to what the rest would.
    /// A step undone or redone is where one of these had it.
    private var homes: [ShapeID: [Home]] = [:]
    /// When each container was last put down, moved or resized, counted in commits since one first carried a shape: of two that a carried
    /// shape lies in, the later has it.
    private var shaped: [ShapeID: Int] = [:]
    private var commits = 0
    private let containing: Set<ShapeKind>
    private var isSettling = false

    /// A place in a container: good while that is as big as it was and where it was, and the shape at the height it was.
    private struct Home {
        let holder: ShapeID
        let size: CGSize
        var corner: CGPoint
        var height: CGFloat
        /// From the container's corner to the shape's.
        var at: CGPoint
        /// Where across the shape lay, and how far aside of that the container has gone without it: what says whether it is still on the
        /// hours, which may have it beside something at its time and not at its place.
        var lay: CGFloat
        var aside: CGFloat = 0
        /// Where a container that carried it had it, not where it was put itself: it may lie elsewhere.
        var isKept = false

        /// Where a shape at `origin` lies in one with that box.
        init(holder: ShapeID, _ box: CGRect, of origin: CGPoint) {
            (self.holder, size, corner, height, at, lay) = (holder, box.size, box.origin, origin.y, origin - box.origin, origin.x)
        }
    }
    /// How many steps back a shape's places are kept.
    private static let homesKept = 100

    /// A shape's place in what holds it, where that was, and how far the board's own rules have nudged that since.
    private struct Ride {
        var home: Home
        var corner: CGPoint
        var nudged = CGPoint.zero
    }

    private struct Pending {
        let before: AnyShapeRecord?
        let board: BoardID?
        let byAgent: Bool
        /// Moved by a pointer: what gives a shape a time it didn't have.
        var dragged = false
        /// Put down by a tool: its time is written where it lands (`fit`), and never judged from where it lies.
        var placed = false
        /// Moved only because what holds it was, or came with it.
        var carried = false
        /// What held it as the step found it, or as it came: what may carry it.
        var ride: Ride?
        /// Where it was last put, which is what says its time: never where the board's own rules moved it on to (nudged in from a frame's
        /// edge). Nil for one they alone moved, or nothing did: it keeps its time, and goes back to its place.
        var put: CGPoint?
    }

    private struct Settle: Hashable {}

    init(editor: CanvasEditor) {
        self.editor = editor
        schedulable = Set(editor.registry.kinds.filter { editor.registry.properties(for: $0).contains(SlotProperty.key) })
        containing = editor.registry.containingKinds
    }

    func isSchedulable(_ kind: ShapeKind) -> Bool { schedulable.contains(kind) }

    private func note(_ changes: ChangeSet) {
        guard !isSettling else { return }
        // A step put back is what it was.
        if changes.restoredStep || changes.replacedDocument {
            if changes.replacedDocument { (homes, shaped) = ([:], [:]) }
            return forget()
        }
        // What came from outside the file says where it goes itself. It can land while a step is open (a name being typed), so what
        // that step put somewhere still waits; only what a drag is over is read again.
        if changes.fromOutside { return preview = nil }
        if !editor.undoHistory.willFinish(Settle()) { forget() }
        // An agent can write to another board while a person drags on this one.
        let dragging = editor.session != nil && !changes.byAgent
        var known: [BoardID: Bool] = [:]
        /// Whether a time means anything there. Asked of each board once a commit, as a drag of thousands of shapes is a commit an event.
        func hasHours(_ board: BoardID?) -> Bool {
            guard let board else { return false }
            if let has = known[board] { return has }
            let has = preview?.board == board || editor.hours(on: board) != nil
            known[board] = has
            return has
        }
        commits += 1
        // A drag of thousands of shapes that no day has to do with is a commit an event: each is asked its kind, and no more.
        var ids = changes.changed
        for more in [changes.added, changes.removed, changes.elsewhere] where !more.isEmpty { ids.formUnion(more) }
        for id in ids {
            let now = editor.file.record(id)
            guard let kind = (now ?? changes.before(id))?.kind else { continue }
            if !homes.isEmpty, containing.contains(kind), changes.before(id)?.box != now?.box { shaped[id] = now == nil ? nil : commits }
            guard isSchedulable(kind) else { continue }
            let before = changes.before(id), from = changes.board(before: id), to = editor.file.board(containing: id)
            // With no time, and nowhere that gives one, there's nothing to work out.
            guard pending[id] != nil || before?[SlotProperty.self] != nil || now?[SlotProperty.self] != nil || hasHours(from) || hasHours(to) else { continue }
            let put = now.flatMap { landed($0, changes) }
            if pending[id] == nil {
                guard before == nil || put != nil || changes.displaced[id] != nil || before?[SlotProperty.self] != now?[SlotProperty.self]
                    || (homes[id] != nil && before?.container != now?.container) else { continue }
                pending[id] = Pending(before: before, board: from, byAgent: changes.byAgent, ride: ride(before, now, put: put, changes))
            }
            if let put { pending[id]?.put = put }
            if fitted.remove(id) != nil { pending[id]?.placed = true }
            if let now {
                // By what held it before: one that a container put down over it took in stays where it was, and one that lay mostly out of
                // the container that moved, where the hours had it, went with it all the same.
                let holder = (before ?? now).container
                let carried = holder.map { holder in
                    changes.moved.contains(holder) || changes.added.contains(holder)
                        || editor.file.board(containing: holder).map { $0 != changes.board(before: holder) } ?? false
                } ?? false
                if carried || put != nil { pending[id]?.carried = carried }
                if carried {
                    if let by = holder.flatMap({ changes.displaced[$0] }), let ride = pending[id]?.ride { pending[id]?.ride?.nudged = ride.nudged + by }
                } else if let put {
                    // Put somewhere itself, which is its place from now on.
                    pending[id]?.ride = now.container.flatMap { ride(in: $0, at: put) }
                }
            }
            if dragging, put != nil { pending[id]?.dragged = true }
        }
        guard !pending.isEmpty else { return }
        if dragging, editor.pressPointer != nil {
            for id in changes.changed.union(changes.added) {
                guard let now = editor.document[id], let put = landed(now, changes), !(now.container.map { changes.moved.contains($0) } ?? false) else { continue }
                moved[id] = put
            }
            trackParked()
        }
        if !editor.undoHistory.finishing(Settle(), { [weak self] in self?.settle() }) { forget() }
    }

    /// Where a commit put a shape it added or moved, but for how far the board's own rules moved it on (`ChangeSet.displaced`); nil if they
    /// alone moved it, or it is where it was.
    private func landed(_ now: AnyShapeRecord, _ changes: ChangeSet) -> CGPoint? {
        guard let origin = now.box?.origin else { return nil }
        let put = changes.displaced[now.id].map { origin - $0 } ?? origin
        guard let before = changes.before(now.id)?.box?.origin, changes.board(before: now.id) == editor.file.board(containing: now.id) else { return put }
        return changes.displaced[now.id] == nil ? (put == before ? nil : put) : (put.distance(to: before) < 0.001 ? nil : put)
    }

    /// What holds a shape a step is about to change, or brings, and its place there: the one kept, where it still says the shape's time, or
    /// where it lies.
    private func ride(_ before: AnyShapeRecord?, _ now: AnyShapeRecord?, put: CGPoint?, _ changes: ChangeSet) -> Ride? {
        guard let before else {
            guard let now, let holder = now.container, let put else { return nil }
            let nudge = changes.displaced[holder] ?? .zero
            guard var ride = ride(in: holder, at: put + nudge) else { return nil }
            ride.corner = ride.corner - nudge
            return ride
        }
        guard let holder = before.container, let origin = before.box?.origin,
              let box = (changes.before(holder) ?? editor.file.record(holder))?.box else { return nil }
        let kept = (homes[before.id] ?? []).filter { $0.holder == holder && $0.size == box.size && $0.corner == box.origin && $0.height == origin.y }
        if before[SlotProperty.self] != nil, var home = kept.last(where: { $0.lay == origin.x }) ?? kept.last {
            if home.lay != origin.x { (home.lay, home.aside) = (origin.x, 0) }
            return Ride(home: home, corner: box.origin)
        }
        return Ride(home: Home(holder: holder, box, of: origin), corner: box.origin)
    }

    private func ride(in holder: ShapeID, at origin: CGPoint) -> Ride? {
        guard let box = editor.file.record(holder)?.box else { return nil }
        return Ride(home: Home(holder: holder, box, of: origin), corner: box.origin)
    }

    /// Where what carried a shape has it, as that was put and not as it was nudged: down, at its place there; across, as far from where it
    /// lay as that has gone.
    private func ridden(_ item: Pending) -> CGPoint? {
        guard item.carried, let ride = item.ride, let corner = editor.file.record(ride.home.holder)?.box?.origin else { return nil }
        let put = corner - ride.nudged
        return CGPoint(x: ride.home.lay + ride.home.aside + put.x - ride.corner.x, y: put.y + ride.home.at.y)
    }

    /// The shape where its time is judged: where it was put, or what holds it had it, or, if nobody put it anywhere, where it was.
    private func lying(_ now: AnyShapeRecord, _ item: Pending) -> AnyShapeRecord {
        var lying = now
        if let put = item.put {
            lying.box?.origin = ridden(item) ?? put
        } else if let origin = item.before?.box?.origin {
            lying.box?.origin = origin
        }
        return lying
    }

    /// A shape about to be put down with its time written on it.
    func isTimed(_ id: ShapeID) { fitted.insert(id) }

    private func place(_ ids: [ShapeID]) {
        for id in ids { pending[id]?.placed = true }
    }

    private func forget() {
        pending = [:]
        preview = nil
        moved = [:]
        parked = [:]
    }

    // MARK: As the step closes

    private func settle() {
        let items = pending, grab = grab(), parked = parked
        forget()
        var writes: [(id: ShapeID, board: BoardID, slot: Slot?)] = [], boards: [BoardID: Hours] = [:], toJudge: Set<BoardID> = []
        // Those that have no time any more and are their own size again, and what each had.
        var lost: [BoardID: [Lost]] = [:]
        // Those a person moved or gave a time, and where each lay as the step closed; and those a container carried.
        var acted: [(id: ShapeID, board: BoardID, origin: CGPoint?)] = [], rode: [Ridden] = []
        // Those that settling a container that had carried them let go of (the arrow keys' settles in a commit of its own), whether or not
        // another they lie in has them now; one put down over them since takes them.
        var letGo: [(id: ShapeID, board: BoardID, holder: ShapeID)] = []
        // Those whose place in what holds them is another from now on.
        var placed: [ShapeID] = []
        defer {
            for id in placed {
                guard let now = editor.file.record(id), let holder = now.container, let origin = now.box?.origin, let box = editor.file.record(holder)?.box else { continue }
                keep(Home(holder: holder, box, of: origin), of: id)
            }
        }
        func arrange(_ board: BoardID) { if boards[board] == nil { boards[board] = editor.hours(on: board) } }
        func lose(_ id: ShapeID, _ slot: Slot, on board: BoardID, _ item: Pending, _ now: AnyShapeRecord) {
            let from = (item.before ?? now).box?.origin ?? .zero
            lost[board, default: []].append(Lost(id: id, slot: slot, from: from, item: item))
        }
        for (id, item) in items.sorted(by: { $0.key.description < $1.key.description }) {
            let was = item.before?[SlotProperty.self]
            guard let now = editor.file.record(id), let board = editor.file.board(containing: id) else {
                if was != nil, let from = item.board { arrange(from) }
                homes[id] = nil
                continue
            }
            // Escape, and a drop that was refused, leave it as it was. One a frame's edge nudged back there was put elsewhere.
            guard now != item.before || board != item.board || isJudged(now, item, on: board) else { continue }
            let slot = now[SlotProperty.self]
            // One the board's own rules alone moved keeps its place in what holds it. The ones before are for the step undone.
            if homes[id] != nil, (item.put != nil && !item.carried) || slot != was || board != item.board { placed.append(id) }
            if item.carried, item.before == nil || slot == was, let ride = item.ride, editor.file.board(containing: ride.home.holder) == board {
                rode.append(Ridden(id: id, board: board, ride: ride, item: item))
            } else if item.put == nil, slot != nil, slot == was, let home = item.ride?.home, home.isKept, now.container != home.holder,
                      editor.file.board(containing: home.holder) == board, editor.file.record(home.holder)?.box?.size == home.size,
                      now.container.map({ shaped[$0, default: 0] <= shaped[home.holder, default: 0] }) ?? true {
                letGo.append((id, board, home.holder))
            }
            if was != nil, let from = item.board, from != board { arrange(from) }
            guard let hours = editor.hours(on: board) else {
                if let slot {
                    writes.append((id, board, nil))
                    if item.before == nil || board != item.board { lose(id, slot, on: board, item, now) }
                }
                continue
            }
            if slot == nil, let was { lose(id, was, on: board, item, now) }
            // A new one that took shapes of this board onto its own (Create Subboard) was given its time by what made it.
            let gathered = item.before == nil && items.contains { other, was in
                was.before != nil && was.board == board && editor.file.board(containing: other)?.owner == id
            }
            if !gathered, isJudged(now, item, on: board) {
                toJudge.insert(board)
            } else if item.before.map({ slot != was || board != item.board || now.box?.origin != $0.box?.origin }) ?? (slot != nil) {
                // A time given, taken, carried to another day, or kept though the shape was moved aside: the shape goes where it says.
                if slot != nil || was != nil { boards[board] = hours }
            }
            if rode.last?.id != id, item.put != nil || slot != was, !item.byAgent, item.dragged || item.before.map({ $0.container == now.container }) ?? true {
                // Where its time puts it may be out of the frame it was let go in, or in another, unless this step asked for the one it is in
                // (Move To; an agent's script says so itself). One whose time was written is where that put it already.
                acted.append((id, board, slot != was ? nil : now.box?.origin))
            }
        }
        for board in toJudge.sorted(by: { $0.description < $1.description }) {
            guard let hours = editor.hours(on: board) else { continue }
            let still = Hours.taken(by: editor.contents(of: board).shapes.filter { items[$0.id] == nil })
            for (now, taken) in verdicts(items, on: board, in: hours, beside: still, grab: grab, parked: parked) {
                let slot = now[SlotProperty.self]
                if taken != slot { writes.append((now.id, board, taken)) }
                if taken == nil, let slot, let item = items[now.id] { lose(now.id, slot, on: board, item, now) }
                if slot != nil || taken != nil { boards[board] = hours }
            }
        }
        guard !writes.isEmpty || !boards.isEmpty || !letGo.isEmpty else { return }
        isSettling = true
        defer { isSettling = false }
        let nudges = editor.transact(on: editor.undoHistory.openBoard ?? editor.board, "Move") { transaction in
            // What a container carries goes with it, locked or not, and its time with where it is.
            transaction.continuing = Set(rode.map(\.id))
            for write in writes { transaction.update(write.id, on: write.board) { $0[SlotProperty.self] = write.slot } }
            for one in rode where !one.item.byAgent { stay(one, in: &transaction) }
            for one in letGo { transaction.keep([one.id], in: one.holder, on: one.board) }
            var nudges: [ShapeID: CGPoint] = [:]
            for (board, ones) in lost.sorted(by: { $0.key.description < $1.key.description }) {
                nudges.merge(free(ones, on: board, hasHours: boards[board] != nil, in: &transaction)) { $0 + $1 }
            }
            for (board, hours) in boards.sorted(by: { $0.key.description < $1.key.description }) { transaction.placeScheduled(on: board, in: hours) }
            for (board, ones) in Dictionary(grouping: acted, by: \.board).sorted(by: { $0.key.description < $1.key.description }) {
                let there = transaction.contents(of: board)
                let ids = ones.filter { one in
                    guard boards[board] != nil, let now = there[one.id], now[SlotProperty.self] != nil else { return false }
                    return one.origin == nil || now.box?.origin != one.origin
                }.map(\.id)
                if !ids.isEmpty { transaction.rejoin(ids, on: board) }
            }
            return nudges
        }
        editor.glide(nudges ?? [:])
        for one in rode {
            let home = one.ride.home
            guard let now = editor.file.record(one.id), now[SlotProperty.self] != nil, now.container == home.holder, let origin = now.box?.origin,
                  let box = editor.file.record(home.holder)?.box else { continue }
            var kept = Home(holder: home.holder, box, of: origin)
            kept.at = home.at - one.ride.nudged
            kept.isKept = true
            // Where the hours laid it across anew, that is where it is.
            if origin.x == home.lay { kept.aside = (ridden(one.item)?.x ?? origin.x) - origin.x }
            // The place it was carried from too, for the step undone.
            if homes[one.id] == nil { keep(home, of: one.id) }
            keep(kept, of: one.id)
        }
    }

    private func keep(_ home: Home, of id: ShapeID) { homes[id] = ((homes[id] ?? []) + [home]).suffix(Self.homesKept) }

    /// One that a container carried in the step.
    private struct Ridden {
        let id: ShapeID
        let board: BoardID
        let ride: Ride
        let item: Pending
    }

    /// One that lost its time in the step, the time it had, and where it was before.
    private struct Lost {
        let id: ShapeID
        let slot: Slot
        let from: CGPoint
        let item: Pending
    }

    /// Keeps what a container carried in it, and, with no time to say where, at its place there.
    private func stay(_ one: Ridden, in transaction: inout Transaction) {
        let there = transaction.contents(of: one.board), home = one.ride.home
        guard let now = there[one.id], let corner = there[home.holder]?.box?.origin else { return }
        let wasOut = now.container != home.holder
        if wasOut { transaction.keep([one.id], in: home.holder, on: one.board) }
        guard now[SlotProperty.self] == nil, let lies = now.box?.origin else { return }
        // What the container's bottom or right edge nudged back goes where it was: that grows down and right to hold it.
        let place = corner + home.at
        let put = wasOut || home.isKept ? place : CGPoint(x: max(lies.x, place.x), y: max(lies.y, place.y))
        if put != lies { transaction.update(one.id, on: one.board) { $0.box?.origin = put } }
    }

    /// Lays down shapes that have no time any more, as big as they are now. On the day, those a drag let go in no container are put down
    /// again from where they were let go, clear of each other, and one a command put aside is in what it lies in there; on a board with no
    /// hours, they are laid clear of everything. The rest, in a container, make room in it. How far each was nudged.
    private func free(_ ones: [Lost], on board: BoardID, hasHours: Bool, in transaction: inout Transaction) -> [ShapeID: CGPoint] {
        let ones = ones.sorted { ($0.slot.start, $0.from.x, $0.from.y, $0.id.description) < ($1.slot.start, $1.from.x, $1.from.y, $1.id.description) }
        var nudges: [ShapeID: CGPoint] = [:], held = ones.filter { !$0.item.byAgent }
        if hasHours {
            let there = transaction.contents(of: board), loose = held.filter { !$0.item.carried && (!$0.item.dragged || there[$0.id]?.container == nil) }
            let dropped = loose.filter(\.item.dragged), sent = loose.filter { !$0.item.dragged }.map(\.id), ids = dropped.map(\.id)
            for one in dropped { if let put = one.item.put { transaction.update(one.id, on: board) { $0.box?.origin = put } } }
            if !ids.isEmpty {
                transaction.clearGrown(ids, on: board, onlyEachOther: true)
                nudges = transaction.settle(ids, on: board).nudges
            }
            if !sent.isEmpty { transaction.rejoin(sent, on: board) }
            held.removeAll { ids.contains($0.id) || sent.contains($0.id) }
        } else {
            transaction.clearGrown(ones.map(\.id), on: board)
        }
        if !held.isEmpty {
            transaction.grew(Dictionary(held.map { ($0.id, HourScale.size(of: $0.slot)) }, uniquingKeysWith: { first, _ in first }), on: board)
            transaction.makeRoom()
        }
        return nudges
    }

    // MARK: Which slot it lies at

    /// Whether where a shape lies says its time: it was moved or put down, on the day it was on, with nothing written to say when.
    private func isJudged(_ now: AnyShapeRecord, _ item: Pending, on board: BoardID) -> Bool {
        let slot = now[SlotProperty.self]
        if item.placed { return false }
        if let before = item.before {
            guard slot == before[SlotProperty.self], board == item.board, let put = item.put, put != before.box?.origin else { return false }
        } else if slot != nil, item.byAgent {
            return false
        }
        return slot != nil || (item.dragged && !item.carried)
    }

    /// The slot each shape of `items` that is judged by where it lies on `board` takes, nil off the hours: what the release writes and
    /// the drag outlines. `still` is what is in slots there and not of `items`. The judged are taken left to right, and one counts
    /// beside those after it only once found on the hours, never for where it was dragged or pasted to with a time it may not keep.
    /// `grab` is how far into the pressed shape the pointer is, under a pointer's drag (`parked`: those it's beside for nothing).
    private func verdicts(_ items: [ShapeID: Pending], on board: BoardID, in hours: Hours, beside still: [Hours.Taken],
                          grab: CGPoint?, parked: [ShapeID: Bool]) -> [(now: AnyShapeRecord, slot: Slot?)] {
        var still = still, judged: [(now: AnyShapeRecord, item: Pending)] = []
        for (id, item) in items {
            guard editor.file.board(containing: id) == board, let record = editor.file.record(id) else { continue }
            let now = lying(record, item)
            if isJudged(now, item, on: board) {
                judged.append((now, item))
            } else if board == item.board, let before = item.before {
                // One whose time was written is where that put it.
                still += Hours.taken(by: [before[SlotProperty.self] == now[SlotProperty.self] ? now : record])
            }
        }
        // What one new to the hours stops at: never what is dragged there with it, whose time is only being found.
        let there = still
        func corner(_ record: AnyShapeRecord) -> (CGFloat, CGFloat, String) {
            (record.box?.minX ?? 0, record.box?.minY ?? 0, record.id.description)
        }
        return judged.sorted { corner($0.now) < corner($1.now) }.map { now, item in
            // Where it stood itself, so one beside the others stays on the hours.
            var stood: CGFloat?
            if board == item.board, item.before?[SlotProperty.self] != nil, let x = item.before?.box?.minX { stood = x + HourScale.lane }
            let slot = item.dragged && !item.carried && grab != nil
                ? pointed(now, grab: grab!, in: hours, beside: still, next: there, stood: stood, parked: parked[now.id] == true)
                : left(now, in: hours, next: there, beside: stood.map { still + [Hours.Taken(slot: Slot(start: 0, end: Slot.day), maxX: $0)] } ?? still)
            // It reaches over where one moved along with it stands beside it, as two side by side do.
            if let slot, let x = now.box?.minX { still.append(Hours.Taken(slot: slot, maxX: x + HourScale.lane + HourScale.gap + HourScale.lane / 2)) }
            return (now, slot)
        }
    }

    /// The slot a shape takes where it lies, by its top and its middle.
    private func left(_ now: AnyShapeRecord, in hours: Hours, next there: [Hours.Taken], beside: [Hours.Taken]) -> Slot? {
        guard let frame = frame(of: now) else { return nil }
        let was = now[SlotProperty.self], slot = hours.slot(at: frame, lasting: was?.minutes ?? Slot.usual, beside: beside)
        return was == nil ? slot.flatMap { hours.newSlot($0, at: frame.midX, beside: beside, next: there, isBeside: false) } : slot
    }

    /// The same under a pointer's drag: each shape goes by the point of it that the pointer is at in the one pressed (`grab`), which
    /// has to be over the lane or what stands there, or just beside that. One with no time starts on the quarter hour nearest the
    /// point (`newSlot`); one with a time, on the one its top is nearest.
    private func pointed(_ now: AnyShapeRecord, grab: CGPoint, in hours: Hours, beside others: [Hours.Taken], next there: [Hours.Taken],
                         stood: CGFloat?, parked: Bool) -> Slot? {
        guard let origin = now.box?.origin else { return nil }
        guard let was = now[SlotProperty.self] else {
            return newSlot(at: origin + grab, in: hours, beside: others, next: there, parked: parked)
        }
        guard let slot = hours.slot(atHeight: origin.y, less: HourScale.inset, lasting: was.minutes) else { return nil }
        let x = origin.x + grab.x
        if hours.holds(x, during: slot, beside: others) || stood.map({ x >= hours.lane.minX && x <= $0 }) == true { return slot }
        // It is as wide as the lane: it is still there while its own middle is, however far to the side it is held.
        if hours.holds(origin.x + HourScale.lane / 2, during: slot, beside: others) { return slot }
        return !parked && hours.isBeside(x, during: slot, beside: others) ? slot : nil
    }

    /// The slot what has no time takes with the pointer at `point`: from the quarter hour nearest it, an hour or till what is next there
    /// (`next`; `others` with none said). Nil off the hours and what stands at that time, but for just beside that, unless it's `parked`.
    func newSlot(at point: CGPoint, in hours: Hours, beside others: [Hours.Taken], next there: [Hours.Taken]? = nil, parked: Bool = false) -> Slot? {
        hours.slot(atHeight: point.y, lasting: Slot.usual).flatMap { hours.newSlot($0, at: point.x, beside: others, next: there, isBeside: !parked) }
    }

    /// From the corner of the shape pressed to the pointer, among what the drag moved: the frontmost under it, else the nearest.
    private func grab() -> CGPoint? {
        guard let point = editor.pressPointer?.world, !moved.isEmpty else { return nil }
        let context = editor.shapeContext
        var found: (distance: CGFloat, front: Int, corner: CGPoint)?
        for (id, put) in moved {
            guard let record = editor.document[id], let size = context.frame(of: record)?.size, let front = editor.document.index(of: id) else { continue }
            let frame = CGRect(origin: put, size: size)
            let distance = hypot(max(frame.minX - point.x, point.x - frame.maxX, 0), max(frame.minY - point.y, point.y - frame.maxY, 0))
            if found.map({ (distance, -front) < ($0.distance, -$0.front) }) ?? true { found = (distance, front, frame.origin) }
        }
        return found.map { point - $0.corner }
    }

    /// Notes which of those dragged with no time began just beside the hours, and lets each go as the pointer leaves that place.
    private func trackParked() {
        let going = pending.filter { id, item in
            item.dragged && !item.placed && !item.carried && parked[id] != false && editor.document[id]?[SlotProperty.self] == nil
        }
        guard !going.isEmpty, let grab = grab(), let over = surroundings() else { return }
        for (id, item) in going {
            guard let origin = item.put else { continue }
            func isBeside(_ corner: CGPoint) -> Bool {
                let point = corner + grab
                guard let slot = newSlot(at: point, in: over.hours, beside: over.others) else { return false }
                return over.hours.isBeside(point.x, during: slot, beside: over.others)
            }
            // A copy was nowhere before the drag.
            if parked[id] == nil { parked[id] = item.before?.box.map { isBeside($0.origin) } ?? false }
            if parked[id] == true, !isBeside(origin) { parked[id] = false }
        }
    }

    /// Where a shape is for what it takes: its box's corner, as long as its slot while it has one.
    private func frame(of record: AnyShapeRecord) -> CGRect? {
        record.box.map { CGRect(origin: $0.origin, size: record[SlotProperty.self].map(HourScale.size) ?? $0.size) }
    }

    // MARK: While it's dragged

    /// Whether what a drag moves shows the time it would take: any the pointer moves, and of what a container carries those with a time (a
    /// copy's from the start).
    private func isOutlined(_ id: ShapeID, _ item: Pending) -> Bool {
        item.dragged && (!item.carried || (item.before ?? editor.document[id])?[SlotProperty.self] != nil)
    }

    /// The slots the shapes under the pointer would take, each outlined with its times; nothing while a card would take them, a block
    /// be made of them, or they'd go back (over a locked frame).
    func drawPreview(in context: OverlayContext) {
        guard editor.session != nil, editor.dropTargetID == nil, !editor.makesOnDrop, !editor.refusesDrop, pending.contains(where: { isOutlined($0.key, $0.value) }),
              let over = surroundings() else { return }
        var outlined = over.others
        var slots = verdicts(pending, on: over.board, in: over.hours, beside: over.others, grab: grab(), parked: parked)
            .compactMap { now, slot -> Slot? in
                guard let item = pending[now.id], isOutlined(now.id, item) else { return nil }
                return slot
            }
        // A tool's, still under its press: what the release will write, but for one going into a container.
        if editor.hintedShapeID == nil {
            for (id, item) in pending where item.placed && item.dragged {
                guard let now = editor.document[id], let frame = frame(of: now),
                      let slot = put(frame, in: over.hours, beside: over.others, byPointer: true) else { continue }
                slots.append(slot)
            }
        }
        for slot in slots {
            let frame = over.hours.frame(of: slot, beside: outlined)
            // Two over one time are outlined side by side, as they will lie.
            outlined.append(Hours.Taken(slot: slot, maxX: frame.maxX))
            SlotOutline.draw(slot, in: frame, context)
        }
    }

    /// The hours of the board shown, and what is in slots there that isn't being moved.
    private func surroundings() -> (board: BoardID, hours: Hours, others: [Hours.Taken])? {
        let board = editor.board
        if preview?.board != board {
            guard let hours = editor.hours(on: board) else { return nil }
            preview = (board, hours, Hours.taken(by: editor.document.shapes.filter { pending[$0.id] == nil }))
        }
        return preview
    }

    // MARK: Put down by a tool

    /// The slot a tool gives a shape it puts down at `frame`, by its middle. `byPointer`: put where the pointer is, so just beside
    /// what stands there counts too. Put down anywhere else (Insert in the middle of the view), it has a time only where it lies on
    /// the hours, top and middle.
    private func put(_ frame: CGRect, in hours: Hours, beside others: [Hours.Taken], byPointer: Bool) -> Slot? {
        guard byPointer || hours.slot(at: frame, lasting: Slot.usual, beside: others) != nil,
              let slot = hours.slot(putAt: frame.midY, beside: others) else { return nil }
        return hours.newSlot(slot, at: frame.midX, beside: others, isBeside: byPointer)
    }

    /// A shape a tool put down on a day's hours, written with the time it was put at and set where that lies, right of whatever is
    /// there: the others at its time are laid out with it as its step closes. Nil for any other.
    func fit(_ fit: PlacementFit) -> AnyShapeRecord? {
        guard isSchedulable(fit.record.kind), fit.record[SlotProperty.self] == nil, case .board(let board) = fit.place,
              let hours = editor.hours(on: board), let frame = fit.context.frame(of: fit.record) else { return nil }
        let others = Hours.taken(by: fit.context.document.shapes.filter { $0.id != fit.record.id })
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        let byPointer = editor.pressPointer != nil || editor.isPointerOverCanvas && middle.distance(to: editor.pointerWorldLocation) < 1
        guard let slot = put(frame, in: hours, beside: others, byPointer: byPointer) else { return nil }
        var record = fit.record
        record[SlotProperty.self] = slot
        record.box?.origin = hours.frame(of: slot, beside: others).origin
        fitted.insert(record.id)
        return record
    }

    // MARK: By a command

    /// Gives every one of `ids` that can have one the time typed, keeping its length where only a start was, and puts them on the hours. With
    /// one among them that can't (a note), all of them go in a block at that time (`isForBlock`).
    func schedule(_ ids: [ShapeID], at text: String) {
        let board = editor.board
        guard let hours = editor.hours(on: board) else { return }
        /// Where nobody has said how long, and it had no time, it stops at what is next.
        func new(_ slot: Slot, but moving: Set<ShapeID>) -> Slot {
            Slot.saysEnd(text) ? slot : hours.upToNext(slot, beside: others(but: moving))
        }
        if makesBlocks, isForBlock(ids) {
            guard let slot = Slot.typed(text).map({ new($0, but: Set(ids)) }), makeBlock(at: slot, taking: ids) else { return }
            editor.revealIfOffscreen(editor.selectedShapeIDs)
            return editor.announce(slot.times())
        }
        var given: [ShapeID: Slot] = [:], refused: Set<ShapeID> = []
        for id in ids {
            guard let record = editor.document[id], isSchedulable(record.kind) else { continue }
            let was = record[SlotProperty.self]
            guard let slot = Slot.typed(text, lasting: was?.minutes ?? Slot.usual) else { continue }
            if editor.isReadOnly(id) { refused.insert(id) } else { given[id] = was == nil ? new(slot, but: Set(ids)) : slot }
        }
        if !refused.isEmpty { editor.refuseChanges(to: refused) }
        guard !given.isEmpty else { return }
        editor.transact("Schedule") { transaction in
            for (id, slot) in given { transaction.update(id) { $0[SlotProperty.self] = slot } }
            transaction.placeScheduled(on: board, in: hours)
        }
        // What was put on the hours from across the board is brought to where it shows.
        editor.revealIfOffscreen(Array(given.keys))
        if let slot = ids.lazy.compactMap({ given[$0] }).first { editor.announce(slot.times()) }
    }

    func unschedule(_ ids: [ShapeID], leftward: Bool = false, named name: String = "Unschedule") {
        let board = editor.board, hours = editor.hours(on: board)
        let slotted = ids.filter { editor.document[$0]?[SlotProperty.self] != nil }
        guard !slotted.isEmpty else { return }
        // Each as big as it will be with no time, which only laying it out says.
        let going = slotted.compactMap { id -> (id: ShapeID, start: Int, size: CGSize)? in
            guard var bare = editor.document[id], let slot = bare[SlotProperty.self] else { return nil }
            bare[SlotProperty.self] = nil
            guard let size = editor.shapeContext.layingOut(with: [bare]).frame(of: bare)?.size else { return nil }
            return (id, slot.start, size)
        }
        editor.transact(name) { transaction in
            var aside: [CGRect] = []
            // The earliest nearest the hours.
            for one in going.sorted(by: { ($0.start, $0.id.description) < ($1.start, $1.id.description) }) {
                if let frame = transaction.unschedule(one.id, on: board, in: hours, size: one.size, past: aside, leftward: leftward) { aside.append(frame) }
            }
            if let hours { transaction.placeScheduled(on: board, in: hours) }
        }
        editor.revealIfOffscreen(slotted)
        if slotted.contains(where: { editor.document[$0]?[SlotProperty.self] == nil }) { editor.announce(SchedulingStyle.unscheduled) }
    }
}

extension SchedulingService: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) { note(changes) }
    func didPlace(_ ids: [ShapeID], in editor: CanvasEditor) { place(ids) }
}

extension CanvasEditor {
    var scheduling: SchedulingService? { service(SchedulingService.self) }
}
