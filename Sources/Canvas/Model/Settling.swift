import CoreGraphics
import Geometry

/// What settling shapes did (`Transaction.settle(_:)`).
public enum Settlement: Equatable, Sendable {
    /// Each shape it nudged, by how far it moved (world units): what was put down, what that holds,
    /// and what rode with it; empty when nothing needed nudging. What `CanvasEditor.glide` takes.
    case settled(nudges: [ShapeID: CGPoint])
    /// A read-only container (a locked frame) would have taken what was put down, or a place that judges
    /// what it takes (`registrar.admission`) refused it: nothing changed, and services hear it was
    /// refused (`EditorService.didRefuseChanges`), so what refused shakes: the container, or the shapes
    /// the judge named.
    case refused(by: Set<ShapeID>)

    /// What it nudged: none for a refusal.
    public var nudges: [ShapeID: CGPoint] {
        if case .settled(let nudges) = self { return nudges }
        return [:]
    }

    /// How far inside a container's edge what's nudged in comes to rest, and how far outside one
    /// what's nudged out, in world units: the edge stays clear to grab. A resize keeps a shape in a
    /// container this far inside its edge too (Selection's).
    public static var gap: CGFloat { Style.containerGap }

    /// `frame` moved the least way to lie `gap` inside `edge` (a container's box), where it fits there,
    /// else as it is: how a shape that takes the place of others keeps the container it's in, where the
    /// in-or-out rule, which judges by area, would put one mostly outside out. Transform's turned shapes
    /// and `place(_:taking:)`'s new owner go by it.
    public static func kept(_ frame: CGRect, inside edge: CGRect) -> CGRect {
        let room = edge.insetBy(dx: gap, dy: gap)
        guard !room.isNull, frame.width <= room.width, frame.height <= room.height else { return frame }
        return CGRect(x: min(max(frame.minX, room.minX), room.maxX - frame.width),
                      y: min(max(frame.minY, room.minY), room.maxY - frame.height), width: frame.width, height: frame.height)
    }
}

// The in-or-out rule: nothing sits across a container's edge. A shape put down (dropped, placed,
// pasted, drawn) is judged by area: if more than half of its box is inside a container, it goes in
// that one (where containers nest, the innermost holding most of it that it fits in), nudged fully in
// if it hangs over the edge, to `Style.containerGap` inside it, so the edge stays clear to grab;
// otherwise it's in none of them, and nudged fully out of any it reaches into, as far outside. Shapes
// put down together from one container are judged as one, by their summed area, and nudged together
// by one translation, so their arrangement holds; those from different containers, container by
// container. A group that doesn't fit the container holding most of it is judged shape by shape, and a
// shape too big for a container can't be in it, but one that grows (below). Read-only shapes are never nudged, and stay where they
// are in or out. In a container whose kind says so (`ShapeContaining.contentSpacing`) nothing put down lies
// on what's there: it stays where it was let go if that's clear, else goes to the nearest place that is. Such a container grows, and
// takes what's put down on it whatever its size: more than half of as much of it as could be over the container puts it in, it is
// never nudged up or left past it, and the container grows down and right to hold it. One whose kind keeps a line
// (`contentLine`) takes what's let go on it whatever its size too, though it covers it whole, and stands it in the line where its middle
// lies: nothing in it is nudged, as the line says where each goes (LiningUp.swift).
extension Transaction {
    /// Settles shapes put down (a drag's drop, a placement, a paste, a draw) by the in-or-out rule:
    /// each goes into the container holding most of it, or out of every container, nudged fully in or
    /// fully out if it hangs over an edge. They're judged together by the container each was in (as
    /// a drag's selection may come from two); what they hold goes with them, and a shape that can't
    /// be in a container (an arrow) rides with them when all of them are judged as one, so what was
    /// put down together keeps its arrangement. Then each container among them takes in what it
    /// lands on (`settle(container:)`). Read-only shapes stay as they are. A read-only container (a
    /// locked frame) takes nothing: if any of them would go into one, nothing changes, services hear
    /// that container refused, and the answer names it, for the caller to send them back (a drop) or
    /// report it. So with a place that judges what it takes (`registrar.admission`): those whose place
    /// changes (into a container, or onto the board from one; a shape new here, onto either) are asked
    /// about together, with what each carries, and a refusal changes nothing, the shapes the judge names
    /// noted refused and named in the answer. Joining a container raises a shape just above what it
    /// holds (`setContainer`). In a container that keeps what it holds apart (`ShapeContaining.contentSpacing`)
    /// what would lie on something there goes to the nearest place that's clear, together, and the container
    /// grows to hold it where it has none: not with `apart` false, for copies put on what they're copies of,
    /// which the caller moves next. Nothing happens without a `ShapeContaining` kind installed. O(the board).
    public mutating func settle(_ ids: some Sequence<ShapeID>, apart: Bool = true) -> Settlement { settle(ids, takingIn: true, apart: apart) }

    /// `settle(_:apart:)`, a container among them taking in what it lands on only with `takingIn`: not where it isn't
    /// staying (a duplicate, still over what it is a copy of), nor before it is as big as it will be (a placement fits one
    /// first: `settlePlaced`). One that goes in a line takes in nothing: it lies where the pointer left it, over what makes way for it.
    public mutating func settle(_ ids: some Sequence<ShapeID>, takingIn: Bool, apart: Bool = true) -> Settlement {
        let kinds = registry.containingKinds
        guard !kinds.isEmpty else { return .settled(nudges: [:]) }
        let put = Set(ids).compactMap { document.index(of: $0) }.sorted().map { document.shapes[$0] }.filter { !holds($0) }
        let putIDs = Set(put.map(\.id))
        // Judged: what can be in a container, but what's in another of them (it goes with that one).
        var judged: [AnyShapeRecord] = [], riders: [ShapeID] = []
        for record in put {
            guard record.box != nil else {
                riders.append(record.id)
                continue
            }
            if record.namesContainer, document.containers(of: record.id, containingKinds: kinds).contains(where: putIDs.contains) { continue }
            judged.append(record)
        }
        guard !judged.isEmpty else { return .settled(nudges: [:]) }
        var excluded = putIDs
        for record in judged { excluded.formUnion(document.descendants(of: record.id, containingKinds: kinds)) }
        let sites = ContainerRule.sites(containerIDs(excluding: excluded), excluding: [], in: document, of: registry, lettingGo: judged)
        // Grouped by the container each was in, in the order they come; each worked out before
        // anything changes, so a refusal changes nothing.
        var origins: [ShapeID?] = [], groups: [ShapeID?: [AnyShapeRecord]] = [:]
        for record in judged {
            let origin = document.container(of: record, containingKinds: kinds)
            if groups[origin] == nil { origins.append(origin) }
            groups[origin, default: []].append(record)
        }
        // By the frames they are laid out in (a note grown by its type is as big as it looks), read
        // from one context before anything changes.
        var frames: [ShapeID: CGRect] = [:]
        do {
            let context = shapes
            for record in judged { frames[record.id] = context.frame(of: record) }
        }
        var plans: [(members: [ShapeID], verdict: ContainerRule.Verdict)] = []
        for origin in origins {
            let members = groups[origin]!
            let boxes = members.map { frames[$0.id]! }
            if let verdict = verdict(for: boxes, together: true, among: sites) {
                plans.append((members.map(\.id), verdict))
            } else {
                for (member, box) in zip(members, boxes) {
                    plans.append(([member.id], verdict(for: [box], together: false, among: sites)!))
                }
            }
        }
        for plan in plans {
            guard let target = plan.verdict.target, let holder = document[target], holds(holder) else { continue }
            refused.insert(target)
            return .refused(by: [target])
        }
        if registry.judgesAdmission {
            let coming = plans.flatMap { plan in
                plan.members.compactMap { document[$0] }.map { ($0, to: plan.verdict.target.map(ShapePlace.container) ?? .board(board)) }
            }
            if let shaking = refusal(of: coming) { return .refused(by: shaking) }
        }
        var nudges: [ShapeID: CGPoint] = [:], stood: Set<ShapeID> = []
        for plan in plans {
            if let target = plan.verdict.target, document[target].flatMap({ registry.contentLine(of: $0) }) != nil {
                stood.formUnion(plan.members)
                join(plan.members, target)
                stand(plan.members, in: target, from: plan.members.map { frames[$0]! })
                continue
            }
            let clear = apart ? cleared(plan.members, from: plan.members.map { frames[$0]! }, plan.verdict) : nil
            let delta = clear?.delta ?? plan.verdict.delta
            join(plan.members, plan.verdict.target)
            if let clear, let target = plan.verdict.target { grow(target, toHold: clear.held, inset: 0) }
            guard delta != .zero else { continue }
            for id in displaced(Set(plan.members + (plans.count == 1 ? riders : [])), by: delta) {
                nudges[id] = (nudges[id] ?? .zero) + delta
            }
        }
        // A container put down takes in what it lands on.
        for record in judged where takingIn && registry.isContainer(record) {
            for (id, delta) in settle(container: record.id, takingIn: !stood.contains(record.id)) { nudges[id] = (nudges[id] ?? .zero) + delta }
        }
        return .settled(nudges: nudges)
    }

    /// Settles shapes on another board of the file, in this transaction: `settle(_:)`'s rule there,
    /// against that board as this transaction leaves it (`contents(of:)`), so what a move took there
    /// (`move(_:to:)`) is put down as a drop or a placement puts it down on the board shown, a
    /// container among it taking in what it lands on. What this transaction brought there (moved, or
    /// in with its owner) isn't held, as what it adds here isn't. A refusal (`.refused(by:)`) changes
    /// nothing there and is noted in `refusedShapes`, as `settle(_:)`'s is, so a caller in
    /// `editor.transactWhole` drops the whole move and says so, as Transform drops a turn.
    /// The nudges are on that board, where nothing glides. On this transaction's own board it's
    /// `settle(_:)`; a board the editor couldn't show once this transaction commits settles nothing.
    /// `board` can't be one going with a shape this transaction deleted. O(that board).
    @discardableResult
    public mutating func settle(_ ids: some Sequence<ShapeID>, on board: BoardID) -> Settlement {
        guard board != self.board else { return settle(ids) }
        guard var there = transaction(on: board) else { return .settled(nudges: [:]) }
        let settlement = there.settle(ids)
        placedElsewhere.formUnion(there.changes.changed)
        take(there)
        return settlement
    }

    /// Settles what a container was resized, moved or drawn onto, by the in-or-out rule: each shape
    /// in it that hangs over its edge, and each shape at its level (in the container it's in, or on
    /// the board) that it reaches, judged one by one (`settle(_:)`'s rule), so the container takes in
    /// what's mostly inside it and nudges out what's mostly outside, and keeps what's in it that
    /// hangs over its edge, nudged in, unless it's mostly outside, when it leaves. Read-only shapes
    /// stay as they are, in or out, and so does a shape a read-only container would take. The
    /// container itself isn't judged: one put down, or grown across its own container's edge,
    /// settles first (`settle(_:)`). A shape a place that judges what it takes refuses
    /// (`registrar.admission`, asked about each whose place would change, alone) stays as it is too,
    /// heard by no one, as one a read-only container would take does. Returns what it nudged, by how
    /// far (world units), what they hold included. A shape in `leaving` isn't judged: it stays where it is, in what it's in,
    /// as one put where a program said does. A container whose kind takes nothing in (`ShapeContaining.takesInWhatItLandsOn`)
    /// judges only what's in it, as any does without `takingIn` (one just put in a line, which covers nothing where it will stand), and
    /// one that keeps a line (`contentLine`) nothing in it, as it's as big as they are. O(the board).
    @discardableResult
    public mutating func settle(container id: ShapeID, leaving: Set<ShapeID> = [], takingIn: Bool = true) -> [ShapeID: CGPoint] {
        let kinds = registry.containingKinds
        guard let holder = document[id], registry.isContainer(holder), let edge = holder.box, let room = registry.contentRoom(of: holder) else { return [:] }
        let takesIn = takingIn && registry.takesInWhatItLandsOn(holder.kind)
        let level = document.container(of: holder, containingKinds: kinds)
        // Judged by the frames they are laid out in, whose sizes are kept: one context reads them
        // (let go before anything changes), and each is put at its origin as it is by then.
        var judged: [ShapeID] = [], sizes: [ShapeID: CGSize] = [:]
        do {
            let context = shapes
            for member in registry.contentLine(of: holder) == nil ? document.contents(of: id, containingKinds: kinds) : [] {
                if let record = document[member], let box = context.frame(of: record), !room.contains(box), !holds(record), !leaving.contains(member) {
                    judged.append(member)
                    sizes[member] = box.size
                }
            }
            if takesIn {
                document.shapes.forEach { record in
                    // One its own size that it lies mostly over (what it was copied from, with no room to clear it) isn't its to move.
                    guard record.id != id, let box = context.frame(of: record), ContainerRule.overlap(box, edge) > 0,
                          box.size != edge.size || ContainerRule.overlap(box, edge) * 2 <= ContainerRule.area(box),
                          document.container(of: record, containingKinds: kinds) == level, !holds(record), !leaving.contains(record.id) else { return }
                    judged.append(record.id)
                    sizes[record.id] = box.size
                }
            }
        }
        guard !judged.isEmpty else { return [:] }
        // The containers, as they are: worked out again only once a container judged has moved or
        // joined another (what's raised into a container rises once, at the end).
        var sites = ContainerRule.sites(containerIDs(excluding: []), excluding: [], in: document, of: registry)
        var nudges: [ShapeID: CGPoint] = [:], joined: [ShapeID: [ShapeID]] = [:]
        for shape in judged {
            // As the board is by now: one judged before may have moved, or taken it in.
            guard let record = document[shape], let origin = record.box?.origin, let size = sizes[shape] else { continue }
            let box = CGRect(origin: origin, size: size)
            let isContainer = registry.isContainer(record)
            var others = sites
            if isContainer {
                let excluded = Set([shape] + document.descendants(of: shape, containingKinds: kinds))
                others.removeAll { excluded.contains($0.id) }
            }
            guard let verdict = verdict(for: [box], together: false, among: others) else { continue }
            // A read-only container takes nothing new, one this transaction put down too (a locked
            // frame's copy, pasted: copies are locked).
            if let target = verdict.target, target != document.container(of: record, containingKinds: kinds),
               let into = document[target], isReadOnly(into) { continue }
            // So does a place that refuses it, silently.
            if registry.judgesAdmission, refusal(of: [(record, to: verdict.target.map(ShapePlace.container) ?? .board(board))], noting: false) != nil { continue }
            if name(verdict.target, for: shape), let target = verdict.target { joined[target, default: []].append(shape) }
            if verdict.delta != .zero {
                for id in displaced([shape], by: verdict.delta) { nudges[id] = (nudges[id] ?? .zero) + verdict.delta }
            }
            if isContainer { sites = ContainerRule.sites(containerIDs(excluding: []), excluding: [], in: document, of: registry) }
        }
        for (target, shapes) in joined { raise(shapes, into: target) }
        return nudges
    }

    /// Puts each of `ids` in the container it lies in by the in-or-out rule, or in none, where something other than a place put it
    /// (the time it has, on a day's hours): nothing is nudged, so it stays there though it hangs over an edge. Read-only shapes
    /// stay as they are, and a read-only container and a place that refuses it (`registrar.admission`) take nothing, silently,
    /// as `settle(container:)`'s do. O(the board).
    public mutating func rejoin(_ ids: some Sequence<ShapeID>) {
        let kinds = registry.containingKinds
        guard !kinds.isEmpty else { return }
        for id in ids {
            guard let record = document[id], !holds(record), let box = shapes.frame(of: record) else { continue }
            let within = Set([id] + document.descendants(of: id, containingKinds: kinds))
            let free = containerIDs(excluding: within).filter { document[$0].map { !isReadOnly($0) } ?? false }
            let target = ContainerRule.target(of: [box], among: ContainerRule.sites(free, excluding: [], in: document, of: registry))
            guard target != document.container(of: record, containingKinds: kinds) else { continue }
            if registry.judgesAdmission, refusal(of: [(record, to: target.map(ShapePlace.container) ?? .board(board))], noting: false) != nil { continue }
            join([id], target)
        }
    }

    /// `rejoin(_:)` on another board of the file, as `settle(_:on:)` is.
    public mutating func rejoin(_ ids: some Sequence<ShapeID>, on board: BoardID) {
        guard board != self.board else { return rejoin(ids) }
        guard var there = transaction(on: board) else { return }
        there.rejoin(ids)
        take(there)
    }

    /// Keeps shapes in `container`, a container on `board` this step moved, which took them along: settling it (`settle(_:)`) judges
    /// each by where it lay, and those that something other than a place put there (the time they have, on a day's hours) lay out of it
    /// for no act of anybody's. Nudged nowhere, and nothing is asked, as they were in it.
    public mutating func keep(_ ids: some Sequence<ShapeID>, in container: ShapeID, on board: BoardID) {
        guard board == self.board else {
            guard var there = transaction(on: board) else { return }
            there.keep(ids, in: container, on: board)
            return take(there)
        }
        guard document[container].map({ registry.isContainer($0) }) == true else { return }
        let kinds = registry.containingKinds, holders = Set([container] + document.containers(of: container, containingKinds: kinds))
        join(ids.filter { id in !holders.contains(id) && document[id].map { document.container(of: $0, containingKinds: kinds) != container } ?? false }, container)
    }

    /// Where what's put down in a container that keeps what it holds apart goes, from `boxes`, where it was let go, when what the
    /// verdict nudged it to lies on something there or past the room: how far, and what the container is grown to hold. Nil when
    /// it's clear as it is, in the room.
    private func cleared(_ members: [ShapeID], from boxes: [CGRect], _ verdict: ContainerRule.Verdict) -> (delta: CGPoint, held: CGRect)? {
        guard let target = verdict.target, let holder = document[target], let spacing = registry.contentSpacing(of: holder.kind),
              let room = registry.contentRoom(of: holder) else { return nil }
        let context = shapes, put = Set(members)
        let there = document.contents(of: target, containingKinds: registry.containingKinds).compactMap { id in
            put.contains(id) ? nil : document[id].flatMap { $0.box == nil ? nil : context.frame(of: $0) }
        }
        let union = boxes.reduce(CGRect.null) { $0.union($1) }, edges = spacing.edges
        let nudged = union.offsetBy(dx: verdict.delta.x, dy: verdict.delta.y)
        let clear = ContainerRule.clearPlace(for: boxes, nudged: verdict.delta, among: there, in: room, keeping: spacing)
        guard let place = clear ?? (room.contains(nudged) ? nil : nudged.origin) else { return nil }
        return (place - union.origin, CGRect(origin: place, size: CGSize(width: union.width + edges.right, height: union.height + edges.bottom)))
    }

    /// The containers on this board that could take something, but `excluded`: back to front.
    private func containerIDs(excluding excluded: Set<ShapeID>) -> [ShapeID] {
        let kinds = registry.containingKinds
        var found: [ShapeID] = []
        document.shapes.forEach { if kinds.contains($0.kind) && !$0.isOpaque && !excluded.contains($0.id) { found.append($0.id) } }
        return found
    }

    /// The rule over `boxes` among `sites`, the containers on the board as they are.
    private func verdict(for boxes: [CGRect], together: Bool, among sites: [ContainerRule.Site]) -> ContainerRule.Verdict? {
        ContainerRule.verdict(for: boxes, together: together, among: sites,
                              ancestors: { document.containers(of: $0, containingKinds: registry.containingKinds) })
    }
}

/// The in-or-out rule as geometry over boxes (world units), pure: where boxes put down together go,
/// and how far they're nudged. What `Transaction.settle` applies, and what a drag outlines as it goes
/// (`TranslatingSession`).
enum ContainerRule {
    /// A container something put down could go into, as the board is now.
    struct Site {
        let id: ShapeID
        let box: CGRect
        /// Where it keeps its contents (`Registry.contentRoom`): the box, for one whose kind keeps them out of none of it.
        let room: CGRect
        /// How many containers it's in.
        let depth: Int
        /// Where it is in the stack: of two as deep, the one in front wins.
        let index: Int
        /// Whether it grows to hold what's let go on it, however big (`ShapeContaining.contentSpacing`): asked of what's put down
        /// alone, a container settling what's in it going by what fits.
        var grows = false
        /// Whether it keeps a line (`ShapeContaining.contentLine`), which takes what's let go with its middle over it too, however little
        /// of it that is: where the middle lies is where in the line it goes.
        var isLine = false
        /// Whether what's let go over all of it goes in it all the same: one that keeps a line, however small it is, takes anything,
        /// but a container put down on it, which it goes in instead.
        var takesWhatCovers = false
    }

    struct Verdict: Equatable {
        /// The container it goes into; nil for none (the board, or the container that holds them all).
        var target: ShapeID?
        /// How far it's nudged, in or out.
        var delta: CGPoint
    }

    /// `ids`' containers as `document` has them now, but `excluded`: those with a box. `lettingGo`: what's being put down, where
    /// something is; nil for a container settling what it reaches.
    @MainActor static func sites(_ ids: [ShapeID], excluding excluded: Set<ShapeID>, in document: CanvasDocument, of registry: Registry,
                                 lettingGo put: [AnyShapeRecord]? = nil) -> [Site] {
        let holdsNone = put.map { !$0.contains(where: registry.isContainer) } ?? false
        return ids.compactMap { id in
            guard !excluded.contains(id), let index = document.index(of: id), let box = document.shapes[index].box,
                  let room = registry.contentRoom(of: document.shapes[index]) else { return nil }
            let isLine = registry.contentLine(of: document.shapes[index]) != nil
            return Site(id: id, box: box, room: room, depth: document.containers(of: id, containingKinds: registry.containingKinds).count, index: index,
                        grows: put != nil && (isLine || registry.contentSpacing(of: document.shapes[index].kind) != nil),
                        isLine: isLine, takesWhatCovers: isLine && holdsNone)
        }
    }

    /// Where `boxes` go, and how far they're nudged: into the innermost of `sites` holding more than
    /// half their summed area that their union fits in, nudged fully in if they hang over its edge;
    /// then clear of each other site they reach into, but that one and those it's in (`ancestors`),
    /// by the shortest way out of them all that keeps them in it (straight out of one, or out of one
    /// and then of the next it would reach into; none, and they stay). Put down `together`
    /// (several), a union that doesn't fit the innermost site holding most of it is nil: judged one
    /// by one instead (`splits`).
    static func verdict(for boxes: [CGRect], together: Bool, among sites: [Site], ancestors: (ShapeID) -> [ShapeID]) -> Verdict? {
        let union = boxes.reduce(CGRect.null) { $0.union($1) }
        let holding = majority(of: boxes, among: sites)
        if together, splits(boxes, among: sites) { return nil }
        let target = holding.first { fits(union, in: $0) }
        let into = target.map { nudge(union, into: $0.room, growing: $0.grows) } ?? .zero
        let kept = target.map { Set([$0.id] + ancestors($0.id)) } ?? []
        let others = sites.filter { !kept.contains($0.id) }
        /// The other sites the boxes reach into, moved by `offset`, each with the boxes that do.
        func reached(_ offset: CGPoint) -> [(site: Site, boxes: CGRect)] {
            others.compactMap { site in
                let reaching = boxes.lazy.map { $0.offsetBy(dx: offset.x, dy: offset.y) }.filter { reaches($0, into: site.box) }
                    .reduce(CGRect.null) { $0.union($1) }
                return reaching.isNull ? nil : (site, reaching)
            }
        }
        func ways(from offset: CGPoint) -> [CGPoint] {
            reached(offset).flatMap { out($0.boxes, of: $0.site.box).map { CGPoint(x: offset.x + $0.x, y: offset.y + $0.y) } }
        }
        guard !reached(into).isEmpty else { return Verdict(target: target?.id, delta: into) }
        let straight = ways(from: into)
        let candidates = straight + straight.flatMap { ways(from: $0) }
        let clear = candidates.filter { offset in
            reached(offset).isEmpty && (target.map { stays(union.offsetBy(dx: offset.x, dy: offset.y), in: $0) } ?? true)
        }
        let shortest = clear.min { hypot($0.x - into.x, $0.y - into.y) < hypot($1.x - into.x, $1.y - into.y) }
        return Verdict(target: target?.id, delta: shortest ?? into)
    }

    /// The site `boxes` go into, as one: the innermost holding more than half their summed area that
    /// their union fits in; nil for none.
    static func target(of boxes: [CGRect], among sites: [Site]) -> ShapeID? {
        let union = boxes.reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull else { return nil }
        return majority(of: boxes, among: sites).first { fits(union, in: $0) }?.id
    }

    /// Where `boxes` put down together go, as `Transaction.settle` judges them: as one, or, where together they don't fit what holds
    /// most of them, each by itself.
    static func targets(of boxes: [CGRect], among sites: [Site]) -> Set<ShapeID?> {
        guard splits(boxes, among: sites) else { return [target(of: boxes, among: sites)] }
        return Set(boxes.map { target(of: [$0], among: sites) })
    }

    /// Whether `boxes` put down together are judged one by one: they're several, and either don't fit the innermost site holding
    /// most of them, or none holds most of them though one that grows holds some of them, so what was let go on it goes in.
    private static func splits(_ boxes: [CGRect], among sites: [Site]) -> Bool {
        guard boxes.count > 1 else { return false }
        if let innermost = majority(of: boxes, among: sites).first {
            return !fits(boxes.reduce(CGRect.null) { $0.union($1) }, in: innermost)
        }
        let growing = sites.filter(\.grows)
        return !growing.isEmpty && boxes.contains { !majority(of: [$0], among: growing).isEmpty }
    }

    /// The sites holding more than half of `boxes`' summed area (or, for boxes with none, their
    /// middle), innermost first: the deepest, then the one in front. Not one their union covers
    /// whole: over all of a container, they're over it, not in it, as they're not across its edge
    /// (`reaches`), so a container's copy pasted on it stays beside it, not in it.
    ///
    /// Of a box bigger than a site that grows, only as much counts as could be over the site at once: half of a note far
    /// taller than it can never be on it, though the whole of it is let go there.
    static func majority(of boxes: [CGRect], among sites: [Site]) -> [Site] {
        let union = boxes.reduce(CGRect.null) { $0.union($1) }
        let holding = sites.filter { site in
            // Over all of one that grows is one box over it, not several with it between them.
            guard site.takesWhatCovers || !(site.grows ? boxes : [union]).contains(where: { $0.contains(site.box) }) else { return false }
            // Its middle over a line, and some of it: not two let go on either side of one.
            if site.isLine, !union.isNull, site.box.contains(CGPoint(x: union.midX, y: union.midY)), boxes.contains(where: { $0.intersects(site.box) }) { return true }
            let total = boxes.reduce(0) { $0 + (site.grows ? min($1.width, site.box.width) * min($1.height, site.box.height) : area($1)) }
            guard total > 0 else { return !union.isNull && site.box.contains(CGPoint(x: union.midX, y: union.midY)) }
            return boxes.reduce(0) { $0 + overlap($1, site.box) } * 2 > total
        }
        return innermostFirst(holding)
    }

    /// The deepest, then the one in front.
    static func innermostFirst(_ sites: [Site]) -> [Site] { sites.sorted { ($0.depth, $0.index) > ($1.depth, $1.index) } }

    /// `frame` moved inside the innermost of `sites` it fits in, as what goes in a container is nudged in; as it
    /// is where it fits in none. For a shape whose container is known some other way than by its area: where it
    /// was asked for with a click (`editor.insert(_:at:)`).
    static func kept(_ frame: CGRect, in sites: [Site]) -> CGRect {
        guard let site = innermostFirst(sites).first(where: { fits(frame, in: $0) }) else { return frame }
        let delta = nudge(frame, into: site.room)
        return frame.offsetBy(dx: delta.x, dy: delta.y)
    }

    /// Where the union of `boxes`, put down together in a container, goes so none of them lies on `there`, what it holds already: nil
    /// where they're clear once nudged by `nudge`, however near. Else where they were let go, if they're clear there but for hanging
    /// over the room's right or its foot; else the nearest place to that with `spacing` round it, in the room or past its right or its
    /// foot, where the container grows to it: what's let go is never sent far where a short way does it.
    static func clearPlace(for boxes: [CGRect], nudged nudge: CGPoint, among there: [CGRect], in room: CGRect, keeping spacing: ContentSpacing) -> CGPoint? {
        /// With what stands over it.
        func whole(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: box.minY - spacing.over, width: box.width, height: box.height + spacing.over) }
        let taken = there.map(whole)
        func isClear(_ offset: CGPoint) -> Bool {
            !boxes.contains { box in taken.contains { overlap(whole(box).offsetBy(dx: offset.x, dy: offset.y), $0) > 0 } }
        }
        guard !isClear(nudge) else { return nil }
        let union = boxes.reduce(CGRect.null) { $0.union($1) }, edges = spacing.edges
        let letGo = CGPoint(x: max(0, nudge.x), y: max(0, nudge.y))
        if isClear(letGo) { return union.origin + letGo }
        let left = room.minX + edges.left, top = room.minY + edges.top
        // A place is against what's there or where it was let go, along each axis; those of a short way first.
        let kept = there.map { $0.insetBy(dx: -spacing.beside, dy: -spacing.below) }
        func places(_ start: CGFloat, from low: CGFloat, by ends: [CGFloat]) -> [CGFloat] {
            ([max(start, low), low] + ends.filter { $0 >= low }).sorted { abs($0 - start) < abs($1 - start) }
        }
        let across = places(union.minX, from: left, by: kept.flatMap { [$0.minX - union.width, $0.maxX] })
        let down = places(union.minY, from: top, by: kept.flatMap { [$0.minY - union.height, $0.maxY] })
        var found: CGPoint?, best = CGFloat.infinity
        for x in across where abs(x - union.minX) < best {
            for y in down {
                let away = hypot(x - union.minX, y - union.minY)
                guard away < best else { break }
                // Less a hair, or one against another would be on it.
                let place = CGRect(origin: CGPoint(x: x, y: y), size: union.size).insetBy(dx: 0.01, dy: 0.01)
                if !kept.contains(where: { overlap($0, place) > 0 }) { (found, best) = (CGPoint(x: x, y: y), away) }
            }
        }
        return found
    }

    /// Whether `union` can be in `site`: no wider and no taller than where it keeps its contents, nor as big as the site
    /// itself, which would cover it whole (a container's copy let go a little way off it is beside it, not in it). One that
    /// grows takes any size but its own.
    static func fits(_ union: CGRect, in site: Site) -> Bool {
        (union.size != site.box.size || site.takesWhatCovers) && (site.grows || union.width <= site.room.width && union.height <= site.room.height)
    }

    /// Whether `union`, moved, is still where `site` keeps its contents: inside its room, or, for one that grows, not past its
    /// top or its left.
    private static func stays(_ union: CGRect, in site: Site) -> Bool {
        site.grows ? union.minX >= site.room.minX && union.minY >= site.room.minY : site.room.contains(union)
    }

    /// How far to move `union`, which fits in `box`, so it's inside it: along an axis it hangs over,
    /// to `Style.containerGap` inside the edge (centered, where that's too tight); along one it
    /// doesn't, nowhere. With `growing`, along an axis it's too big for, only in from the top or left edge: the rest is grown to.
    static func nudge(_ union: CGRect, into box: CGRect, growing: Bool = false) -> CGPoint {
        func along(_ low: CGFloat, _ high: CGFloat, within min: CGFloat, _ max: CGFloat) -> CGFloat {
            guard low < min || high > max else { return 0 }
            let gap = Style.containerGap
            guard high - low <= max - min - 2 * gap else { return growing ? Swift.max(0, min + gap - low) : (min + max) / 2 - (low + high) / 2 }
            return low < min ? min + gap - low : max - gap - high
        }
        return CGPoint(x: along(union.minX, union.maxX, within: box.minX, box.maxX), y: along(union.minY, union.maxY, within: box.minY, box.maxY))
    }

    /// The four ways to move `union` clear of `box`, to `Style.containerGap` outside it: left, right,
    /// up and down.
    static func out(_ union: CGRect, of box: CGRect) -> [CGPoint] {
        let gap = Style.containerGap
        return [CGPoint(x: box.minX - gap - union.maxX, y: 0), CGPoint(x: box.maxX + gap - union.minX, y: 0),
                CGPoint(x: 0, y: box.minY - gap - union.maxY), CGPoint(x: 0, y: box.maxY + gap - union.minY)]
    }

    /// Whether a box reaches into a container's: they overlap, and it doesn't cover the container
    /// whole (a shape over all of a small container is over it, not across its edge).
    static func reaches(_ box: CGRect, into container: CGRect) -> Bool { overlap(box, container) > 0 && !box.contains(container) }

    /// The area two rects share: none for rects that only touch.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let width = min(a.maxX, b.maxX) - max(a.minX, b.minX), height = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        return width > 0 && height > 0 ? width * height : 0
    }

    static func area(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}
