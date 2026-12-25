import Canvas
import CoreGraphics

// What the arrows of a board join, for the lines drawn for them from afar (`ArrowLevels`): the two shapes each arrow bound at both ends
// goes between, the containers each shape is in, and how tall what the arrows in a container point at is. It is kept shape by shape, so
// a commit costs what it names: a shape no arrow ends at, in nothing and holding nothing, a look; any other, the arrows at it and at
// what is in it, and the containers round those.

/// An arrow bound at both ends.
struct ArrowJoin: Equatable {
    let start: ShapeID
    let end: ShapeID
    let startsAtRow: Bool
    let endsAtRow: Bool
    /// Whether it goes to its end, and whether it goes to its start: by its heads, a key by the end it names.
    let goesForth: Bool
    let goesBack: Bool
    /// Where it is in the stack.
    let order: StackingKey
}

@MainActor
struct ArrowJoins {
    /// What of a shape decides how the arrows at it are drawn, but where it is.
    private struct Place: Equatable {
        /// The shape it names as its container, one or not.
        let named: ShapeID?
        let isContainer: Bool
        /// Its shorter side: how tall what an arrow at it as a whole points at is.
        let height: CGFloat

        @MainActor
        init(of record: AnyShapeRecord, frame: CGRect, in registry: Registry) {
            (named, isContainer, height) = (record.container, registry.isContainer(record), min(frame.width, frame.height))
        }
    }
    /// How many arrows end at a shape's rows, and how many at it as a whole.
    private struct Ends {
        var rows = 0
        var whole = 0
    }

    /// What may be otherwise once some shapes have been read again.
    struct Changes {
        /// The arrows that may go between other things.
        var arrows: Set<ShapeID> = []
        /// The shapes that may be elsewhere, or hold containers where they held none.
        var shapes: Set<ShapeID> = []
        /// The boxes of the containers among them, as they were and as they are: what ran over the one may run over the other.
        var ground: [CGRect] = []
    }

    private(set) var all: [ShapeID: ArrowJoin] = [:]
    /// Where each container is.
    private(set) var boxes: [ShapeID: CGRect] = [:]
    /// How tall what the arrows in each container point at is, world units: a row as a row is, a whole shape as its shorter side, and the
    /// middle one of them all for the container. None for one they point at nothing in.
    private(set) var grains: [ShapeID: CGFloat] = [:]

    private var places: [ShapeID: Place] = [:]
    private var ends: [ShapeID: Ends] = [:]
    /// The container each shape names, and the shapes each arrow joins, both ways round.
    private var naming = ReverseIndex()
    private var joining = ReverseIndex()
    /// How many containers name each shape as theirs.
    private var nested: [ShapeID: Int] = [:]
    /// The containers a shape is in, the outermost first, as asked for since they last changed.
    private var containers: [ShapeID: [ShapeID]] = [:]
    /// How many ends of arrows in each container point at something of each height.
    private var heights: [ShapeID: [CGFloat: Int]] = [:]

    init() {}

    /// Reads a whole board.
    init(of editor: CanvasEditor) {
        let shapes = editor.shapeContext
        var changes = Changes(), round: Set<ShapeID> = []
        places.reserveCapacity(editor.document.shapes.count)
        for record in editor.document.shapes {
            if record.kind == Arrow.kind {
                if let join = Self.join(of: record, in: shapes) { put(join, for: record.id) }
            } else if let frame = shapes.frame(of: record) {
                let place = Place(of: record, frame: frame, in: editor.registry)
                if place.isContainer { boxes[record.id] = frame }
                put(place, for: record.id, in: &changes)
            }
        }
        for id in ends.keys { weigh(id, by: 1, in: &round) }
        for container in round { grains[container] = grain(of: container) }
    }

    /// Whether a shape is on the board, with a box to end at.
    func isPlaced(_ id: ShapeID) -> Bool { places[id] != nil }

    /// Whether a shape holds containers.
    func holdsContainers(_ id: ShapeID) -> Bool { nested[id] != nil }

    /// The containers a shape is in, the outermost first.
    mutating func containers(of id: ShapeID) -> [ShapeID] {
        if let known = containers[id] { return known }
        guard var next = places[id]?.named else { return [] }
        var found: [ShapeID] = []
        while next != id, let place = places[next], place.isContainer, !found.contains(next) {
            found.append(next)
            guard let named = place.named else { break }
            next = named
        }
        found.reverse()
        containers[id] = found
        return found
    }

    /// Reads these shapes again, and says what may be otherwise for it.
    mutating func read(_ ids: Set<ShapeID>, in editor: CanvasEditor) -> Changes {
        let shapes = editor.shapeContext
        var changes = Changes(shapes: ids), news: [(id: ShapeID, place: Place?, join: ArrowJoin?)] = []
        // Those that came, went, name another container, or are one now or no longer; and what is to be weighed again.
        var rehoused: [ShapeID] = [], weighed: Set<ShapeID> = []
        for id in ids {
            let record = editor.document[id], isArrow = record?.kind == Arrow.kind
            let frame = isArrow ? nil : record.flatMap(shapes.frame(of:)), was = places[id]
            let place = record.flatMap { record in frame.map { Place(of: record, frame: $0, in: editor.registry) } }
            if was?.isContainer == true || place?.isContainer == true {
                let box = place?.isContainer == true ? frame : nil
                changes.ground += [boxes[id], box].compactMap { $0 }
                boxes[id] = box
            }
            let joined = all[id], join = isArrow ? record.flatMap { Self.join(of: $0, in: shapes) } : nil
            guard place != was || join != joined else { continue }
            news.append((id, place, join))
            if place?.named != was?.named || place?.isContainer != was?.isContainer { rehoused.append(id) }
            if place?.height != was?.height { weighed.insert(id) }
            for join in [joined, join] { if let join { weighed.formUnion([join.start, join.end]) } }
        }
        guard !news.isEmpty else { return changes }
        let moved = withContents(rehoused)
        weighed.formUnion(moved)
        // Out of the containers they were in, and into those they are in now.
        var round: Set<ShapeID> = []
        for id in weighed { weigh(id, by: -1, in: &round) }
        for (id, place, join) in news {
            if place != places[id] { put(place, for: id, in: &changes) }
            guard join != all[id] else { continue }
            put(join, for: id)
            changes.arrows.insert(id)
        }
        for id in moved {
            containers[id] = nil
            changes.arrows.formUnion(joining.by[id] ?? [])
        }
        for id in weighed { weigh(id, by: 1, in: &round) }
        for container in round { grains[container] = grain(of: container) }
        return changes
    }

    private mutating func put(_ place: Place?, for id: ShapeID, in changes: inout Changes) {
        for (place, count) in [(places[id], -1), (place, 1)] {
            guard let place, place.isContainer, let outer = place.named else { continue }
            let now = (nested[outer] ?? 0) + count
            nested[outer] = now > 0 ? now : nil
            changes.shapes.insert(outer)
        }
        places[id] = place
        naming.set(place?.named.map { [$0] } ?? [], for: id)
    }

    private mutating func put(_ join: ArrowJoin?, for id: ShapeID) {
        for (join, count) in [(all[id], -1), (join, 1)] {
            guard let join else { continue }
            for (shape, isRow) in [(join.start, join.startsAtRow), (join.end, join.endsAtRow)] {
                var now = ends[shape] ?? Ends()
                if isRow { now.rows += count } else { now.whole += count }
                ends[shape] = now.rows + now.whole > 0 ? now : nil
            }
        }
        all[id] = join
        joining.set(join.map { [$0.start, $0.end] } ?? [], for: id)
    }

    private static func join(of record: AnyShapeRecord, in shapes: ShapeContext) -> ArrowJoin? {
        guard let order = record.stackingKey, let arrow = record.typed(as: Arrow.self)?.props,
              let start = arrow.start.binding, let end = arrow.end.binding else { return nil }
        let detail = shapes.geometry(of: record.id)?.arrowDetail, drawn = detail?.drawn(arrow) ?? arrow
        let isMarked = detail?.mark(at: .start) != nil || detail?.mark(at: .end) != nil
        return ArrowJoin(start: start.shapeID, end: end.shapeID, startsAtRow: start.part != nil, endsAtRow: end.part != nil,
                         goesForth: isMarked || drawn.endArrowhead, goesBack: !isMarked && drawn.startArrowhead, order: order)
    }

    /// These shapes, with all that is in them at any depth.
    private func withContents(_ shapes: [ShapeID]) -> Set<ShapeID> {
        var found = Set(shapes), next = shapes
        while let shape = next.popLast() {
            for inner in naming.by[shape] ?? [] where found.insert(inner).inserted && places[inner]?.isContainer == true { next.append(inner) }
        }
        return found
    }

    /// Counts what the arrows at a shape point at in each of the containers it is in, or takes it out of them.
    private mutating func weigh(_ id: ShapeID, by sign: Int, in round: inout Set<ShapeID>) {
        guard let ends = ends[id], let place = places[id] else { return }
        for container in containers(of: id) {
            round.insert(container)
            for (height, count) in [(ArrowStyle.rowHeight, ends.rows), (place.height, ends.whole)] where count > 0 {
                let now = (heights[container]?[height] ?? 0) + count * sign
                heights[container, default: [:]][height] = now > 0 ? now : nil
            }
        }
    }

    private mutating func grain(of container: ShapeID) -> CGFloat? {
        guard let counts = heights[container], !counts.isEmpty else {
            heights[container] = nil
            return nil
        }
        var before = counts.values.reduce(0, +) / 2
        return counts.sorted { $0.key < $1.key }.first { _, count in
            before -= count
            return before < 0
        }?.key
    }
}
