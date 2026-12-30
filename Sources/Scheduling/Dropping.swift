import Canvas
import CoreGraphics

// Which slot a shape takes where it's left. Its top says it, for one that has a time (and for a move that isn't the pointer's); the
// pointer, for one dragged that has none; and its middle, for one a tool puts down.

extension Hours {
    /// The slot a shape left at `frame` takes, `minutes` long: its top says the quarter hour, and its middle has to be over the lane or over
    /// what stands beside it at that time (`others`). Nil off the hours.
    public func slot(at frame: CGRect, lasting minutes: Int, beside others: [Taken] = []) -> Slot? {
        guard let slot = slot(atHeight: frame.minY, less: HourScale.inset, lasting: minutes) else { return nil }
        return holds(frame.midX, during: slot, beside: others) ? slot : nil
    }

    /// The slot of `minutes` that starts on the quarter hour nearest what is `inset` above `y`; nil for a height off the hours. A quarter
    /// hour above the first line still means the first hour.
    func slot(atHeight y: CGFloat, less inset: CGFloat = 0, lasting minutes: Int) -> Slot? {
        guard isDrawn(at: y) else { return nil }
        let slot = Slot.starting(at: minute(at: y - inset), minutes: minutes)
        return slot.start < shown.lowerBound * 60 ? slot.moved(toStartAt: CGFloat(shown.lowerBound * 60)) : slot
    }

    /// The slot a shape put down with its middle at height `y` takes, as long as one is until it's said: from the half hour that point is
    /// in, or from the end of what ends between that half hour's start and the point, so a click just under a meeting starts as it ends.
    func slot(putAt y: CGFloat, beside others: [Taken]) -> Slot? {
        guard isDrawn(at: y) else { return nil }
        let point = minute(at: y)
        let half = max(Int((point / 30).rounded(.down)) * 30, shown.lowerBound * 60)
        let ends = (taken + others).map(\.slot.end).filter { $0 > half && CGFloat($0) <= point }
        return Slot(start: min(ends.max() ?? half, Slot.day - Slot.usual), minutes: Slot.usual)
    }

    /// The slot of one new to the hours put at `x`: no longer than till what is next (`upToNext`, of `there`; `others` with none said), or, off
    /// to the right of that, the whole of it, beside that. `isBeside`: just right of what stands there counts too. Nil off the hours.
    func newSlot(_ slot: Slot, at x: CGFloat, beside others: [Taken], next there: [Taken]? = nil, isBeside: Bool) -> Slot? {
        [upToNext(slot, beside: there ?? others), slot].first { holds(x, during: $0, beside: others) || isBeside && self.isBeside(x, during: $0, beside: others) }
    }

    /// The slot of one new to the hours, whose length nobody has said: an hour's, or till what is next, where something starts in that
    /// hour. Not where something is on already as it starts, which it lies beside, so it may lie beside the next too; nor for less than a
    /// quarter hour.
    func upToNext(_ slot: Slot, beside others: [Taken]) -> Slot {
        let there = taken + others
        guard !there.contains(where: { $0.slot.start <= slot.start && $0.slot.end > slot.start }),
              let next = there.map(\.slot.start).filter({ $0 > slot.start && $0 < slot.end }).min(), next - slot.start >= Slot.step else { return slot }
        return Slot(start: slot.start, end: next)
    }

    /// The slot a drag from height `press` to height `end` draws, down or up: each end on the quarter hour nearest it or the edge of what is
    /// there, whichever is nearer, within the hours drawn, a quarter hour at least.
    func slot(from press: CGFloat, to end: CGFloat, beside others: [Taken]) -> Slot {
        let first = shown.lowerBound * 60, last = shown.upperBound * 60
        let edges = (taken + others).flatMap { [$0.slot.start, $0.slot.end] }
        func nearest(_ y: CGFloat) -> Int {
            let minute = minute(at: y), quarter = Int((minute / CGFloat(Slot.step)).rounded()) * Slot.step
            let near = edges.min { abs(CGFloat($0) - minute) < abs(CGFloat($1) - minute) }
            let found = near.map { abs(CGFloat($0) - minute) < abs(CGFloat(quarter) - minute) ? $0 : quarter } ?? quarter
            return min(max(found, first), last)
        }
        let from = nearest(press), to = nearest(end)
        if abs(to - from) >= Slot.step { return Slot(start: min(from, to), end: max(from, to)) }
        // It grows from the press, toward the pointer, where there is room.
        return end >= press && from + Slot.step <= last || from - Slot.step < first
            ? Slot(start: from, minutes: Slot.step) : Slot(start: from - Slot.step, minutes: Slot.step)
    }

    private func isDrawn(at y: CGFloat) -> Bool { y >= lane.minY - HourScale.hour / 4 && y < lane.maxY }

    /// Whether `x` is on the hours for a shape at `slot`: over the lane, or over what stands there at that time.
    func holds(_ x: CGFloat, during slot: Slot, beside others: [Taken]) -> Bool {
        x >= lane.minX && x <= reach(during: slot, beside: others)
    }

    /// Whether `x` is just right of what stands at that time, where a shape put there would lie: as far as the middle of one.
    func isBeside(_ x: CGFloat, during slot: Slot, beside others: [Taken]) -> Bool {
        let reach = reach(during: slot, beside: others)
        return x > reach && x <= reach + HourScale.gap + HourScale.lane / 2 && (taken + others).contains { $0.slot.overlaps(slot) }
    }

    private func reach(during slot: Slot, beside others: [Taken]) -> CGFloat {
        (taken + others).filter { $0.slot.overlaps(slot) }.reduce(lane.maxX) { max($0, $1.maxX) }
    }
}

extension Hours {
    /// What those of `records` in slots take, where they lie.
    static func taken(by records: some Sequence<AnyShapeRecord>) -> [Taken] {
        records.compactMap { record in
            guard let slot = record[SlotProperty.self], let box = record.box else { return nil }
            return Taken(slot: slot, maxX: box.minX + HourScale.lane)
        }
    }
}

extension Transaction {
    /// Lays in a column those of `ids`, shapes that came onto `board` or off its hours and are their own size again, that now lie on
    /// something there or on each other: in the order given, down from where the first of them landed, each clear of everything on the
    /// board (or, with `onlyEachOther`, of the rest of them, where a person let them go over what they liked). One that lies clear stays
    /// where it landed, and so does one in a container, which makes room (`grew(_:on:)`), or one that can't change.
    mutating func clearGrown(_ ids: [ShapeID], on board: BoardID, onlyEachOther: Bool = false) {
        let document = contents(of: board)
        let context = shapes.layingOut(with: Array(document.shapes))
        let free = ids.filter { document[$0].map { $0.container == nil } == true && !isReadOnly($0, on: board) }
        var frames: [ShapeID: CGRect] = [:], others: [CGRect] = []
        for record in document.shapes {
            guard record.box != nil, let frame = context.frame(of: record) else { continue }
            if free.contains(record.id) { frames[record.id] = frame } else if !onlyEachOther { others.append(frame) }
        }
        let lying = free.filter { id in
            guard let frame = frames[id] else { return false }
            return others.contains { $0.intersects(frame) } || frames.contains { $0.key != id && $0.value.intersects(frame) }
        }
        guard let first = lying.first.flatMap({ frames[$0]?.origin }) else { return }
        others += frames.filter { !lying.contains($0.key) }.values
        var top = first.y
        for id in lying {
            guard var frame = frames[id] else { continue }
            frame.origin = CGPoint(x: first.x, y: top)
            while let foot = others.lazy.filter({ $0.intersects(frame) }).map(\.maxY).max() { frame.origin.y = foot + SchedulingStyle.columnGap }
            others.append(frame)
            top = frame.maxY + SchedulingStyle.columnGap
            if frame.origin != frames[id]?.origin { update(id, on: board) { $0.box?.origin = frame.origin } }
        }
    }

    /// The shapes in slots on a board, and how far right each reaches.
    func scheduled(on board: BoardID, but excluded: Set<ShapeID> = []) -> [Hours.Taken] {
        Hours.taken(by: contents(of: board).shapes.filter { !excluded.contains($0.id) })
    }

    /// Takes a shape's time away and sets it down clear of the hours, at the height it was: right of everything at that time, or left of
    /// the hours' labels. `size` is how big it is with no time. It goes on past any of `aside`, those set down before it, that it would
    /// lie on; answers where it was set down, nil for one that stays as it was.
    mutating func unschedule(_ id: ShapeID, on board: BoardID, in hours: Hours?, size: CGSize, past aside: [CGRect], leftward: Bool) -> CGRect? {
        guard let record = contents(of: board)[id], let slot = record[SlotProperty.self], var origin = record.box?.origin else { return nil }
        if let hours {
            if leftward {
                origin.x = hours.lane.minX - HourScale.labels - size.width
            } else {
                // As long as it is with no time, so nothing under its foot is covered either.
                let room = Slot(start: slot.start, minutes: max(Int(size.height / HourScale.hour * 60), slot.minutes))
                let reach = (hours.taken + scheduled(on: board, but: [id])).filter { $0.slot.overlaps(room) }.reduce(hours.lane.maxX) { max($0, $1.maxX) }
                origin.x = reach + HourScale.gap * 2
            }
            while let under = aside.first(where: { $0.intersects(CGRect(origin: origin, size: size)) }) {
                origin.x = leftward ? under.minX - HourScale.gap * 2 - size.width : under.maxX + HourScale.gap * 2
            }
        }
        let stays = isReadOnly(id, on: board)
        // Asked of one that can't change too, which is refused, and shakes.
        update(id, on: board) {
            $0[SlotProperty.self] = nil
            $0.box?.origin = origin
        }
        return stays ? nil : CGRect(origin: origin, size: size)
    }
}
