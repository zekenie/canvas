import AppKit
import Geometry

/// Every shape in `ids` follows the pointer from where it was when the drag began, in one
/// transaction per drag event (tldraw's Translating, without cloning). While ⇧ is held, it keeps to
/// one axis, the one the pointer has come further along since the press (tldraw's), and stays where
/// it began along the other; pressing or letting go of ⇧ takes effect at once. Boxes move
/// by their frame; `CustomTranslation` kinds by their own rules, after the boxes; anything else
/// stays put. What a container moved holds (`ShapeContaining`: a frame) moves with it, at any depth,
/// read-only or not, once whether it's in `ids` or not. Read-only shapes stay put too (and what's in
/// them), and the rest move without them (as tldraw's translating leaves locked shapes out); once
/// the pointer is past the drag threshold, services hear that they were refused, once. Where the
/// pointer puts them is the translation adjuster's to change, if a plugin claims it
/// (`registrar.translationAdjuster`: Snapping's snaps them to other shapes), and it draws what it
/// shows with the session. Escape puts back what the drag moved, and only that: a box's origin, a
/// `CustomTranslation` kind's whole record from before its begin. Placing a shape starts one; so may
/// any tool (dragging a selection).
///
/// A shape may take what's dragged instead of having it laid over it (`registrar.translationTaker`: Moving's, a card that
/// keeps it on its board). Past the drag threshold each event asks for one before anything else: while there is one, it is
/// lit (`editor.dropTargetID`), the shapes follow the pointer, and what would say where they'd be laid down (the hint, the
/// adjuster and what it draws) says nothing. Let go over it, they go back where they were and are then put there, in the
/// press's step, so undoing it puts back the board as it was before the drag; if they can't be, they stay back and the press
/// leaves no step. Shapes just placed are never taken.
///
/// Where nothing takes them, something may be made of them (`registrar.translationMaker`: Scheduling's, a block on a day's
/// empty hours, round what's let go there). It's asked next, in the same way: while it would (`editor.makesOnDrop`), it draws
/// where, and nothing says where they'd be laid down; let go, they go back where they were and it's made of them, in the
/// press's step.
///
/// With containers about, past the drag threshold, each drag event outlines the container what's
/// dragged would go into (the hint), unless it's read-only or would refuse it (`registrar.admission`,
/// asked as a try); and the release settles what was dropped
/// (`Transaction.settle`: in or out, nudged fully in or out across an edge), in the press's step, a
/// container dropped taking in what it lands on (`settle(container:)`), and what's nudged glides there
/// (`CanvasEditor.glide`). A read-only container (a locked frame) takes nothing: dropped into one,
/// what was dragged goes back where it was, gliding from where it was dropped, and the press leaves
/// no step. So with a place that refuses what comes into it (`registrar.admission`), what the refusal
/// names shaking.
///
/// A plugin may have a part of a shape take what's dragged over it instead (`registrar.dropTarget`), before any shape
/// takes it and before anything is made of it: it lights, the
/// container hint doesn't show, and the release puts what was dragged back where it was and has it taken, in the press's
/// step. A session made with `takesDrops` false (copies, shapes just put down) only moves.
@MainActor
public final class TranslatingSession {
    private let origin: CGPoint                                  // world units, at the press
    private let before: [AnyShapeRecord]                         // for Escape, from before any begin
    private let custom: Set<ShapeID>                             // moved by their own rules
    /// What moves of what was asked for, but what's carried in a container that moves: what's
    /// dropped (settled) at the release.
    private let roots: [ShapeID]
    /// What moves only because a container that moves holds it: read-only or not, it goes along.
    private let carried: Set<ShapeID>
    /// Each box, where it was when the drag began, and the pointer's offset from it.
    private let frames: [(id: ShapeID, start: CGPoint, grabOffset: CGPoint)]
    private let moves: [@MainActor (CGPoint, inout Transaction) -> Void]
    /// The read-only shapes left where they are, until services hear of them.
    private var refused: Set<ShapeID>
    private let adjuster: (any TranslationAdjuster)?
    /// Says which shape would take what's dragged; nil for a placement's.
    private let taker: (any TranslationTaker)?
    /// Makes something of what's dragged, where nothing takes it; nil for a placement's.
    private let maker: (any TranslationMaker)?
    /// The last drag event's pointer, to move again from when held keys change.
    private var last: Pointer?
    /// How far the last drag event moved what moves, in world units.
    private var moved = CGPoint.zero
    /// Whether the pointer has gone past the drag threshold from the press: a release before that is
    /// a click, which settles nothing.
    private var isPastThreshold = false
    /// The containers on the board what's dragged could go into, found at the first event past the
    /// threshold: nil until then, empty without any.
    private var sites: [ShapeID]?
    /// The container outlined as the hint (`editor.hintedShapeID`).
    private var hinted: ShapeID?
    /// Where in the hinted container's line what's dragged would stand (`ShapeContaining.contentLine`), as the mark drawn there: its
    /// ends, in world units. Nil where that keeps no line.
    @_spi(Host) public private(set) var mark: (from: CGPoint, to: CGPoint)?
    /// Whether what moves is a placement's, new to the file (`PlacingSession`): it leaves no place, as
    /// what judges what a place takes is told.
    private let arePlaced: Bool
    /// The container last found under what's dragged, and whether it would take it, asked once each
    /// time it changes (`editor.admits`).
    private var judged: (target: ShapeID, admits: Bool)?
    /// Whether a part of a shape may take what's dragged (`registrar.dropTarget`).
    private let takesDrops: Bool
    /// Whether something would take it, were it let go now.
    private var isOverDrop = false
    /// Whether the release was refused (a read-only container, a place that refuses what comes in, a shape that would take them
    /// and couldn't): what was dragged went
    /// back and the press leaves no step of its own. Read after `end`, by a session that carries copies.
    public private(set) var endWasRefused = false

    /// `origin` is where the drag began, in world units. Every `beginTranslation` runs now, and then
    /// the translation adjuster's and the taker's `begin`, if a plugin claims them.
    public convenience init(ids: [ShapeID], from origin: CGPoint, takesDrops: Bool = true, in editor: CanvasEditor) {
        self.init(ids: ids, from: origin, arePlaced: false, takesDrops: takesDrops, in: editor)
    }

    /// `arePlaced`: what moves is a placement's, just put down (`PlacingSession`).
    init(ids: [ShapeID], from origin: CGPoint, arePlaced: Bool, takesDrops: Bool, in editor: CanvasEditor) {
        self.arePlaced = arePlaced
        self.takesDrops = takesDrops
        let document = editor.document, registry = editor.registry, kinds = registry.containingKinds
        var seen: Set<ShapeID> = []
        let asked = ids.filter { seen.insert($0).inserted }.compactMap { document[$0] }
        let held = Set(asked.lazy.filter { editor.isReadOnly($0.id) }.map(\.id))
        let free = asked.filter { !held.contains($0.id) }, freeIDs = Set(free.map(\.id))
        // A shape asked for inside another that moves is carried by it.
        let roots = free.filter { record in
            kinds.isEmpty || !record.namesContainer
                || !document.containers(of: record.id, containingKinds: kinds).contains(where: freeIDs.contains)
        }
        var carried: Set<ShapeID> = [], carriedOrder: [ShapeID] = []
        if !kinds.isEmpty, document.namesContainers {
            for root in roots {
                for id in document.descendants(of: root.id, containingKinds: kinds) where carried.insert(id).inserted { carriedOrder.append(id) }
            }
        }
        let rootIDs = Set(roots.map(\.id))
        let before = roots + carriedOrder.filter { !rootIDs.contains($0) }.compactMap { document[$0] }
        let moving = Set(before.map(\.id))
        var frames: [(id: ShapeID, start: CGPoint, grabOffset: CGPoint)] = []
        var custom: Set<ShapeID> = []
        editor.lifted = moving
        // Every begin in one transaction, committed before the first move. For boxes alone
        // nothing changes, so nothing commits.
        let moves = editor.transact("Move") { tx in
            tx.carrying = carried
            return before.compactMap { record -> (@MainActor (CGPoint, inout Transaction) -> Void)? in
                if let definition = registry.definition(for: record.kind) as? any CustomTranslation {
                    custom.insert(record.id)
                    return definition.erasedBeginTranslation(of: record, movingWith: moving, in: &tx)
                }
                if let box = record.box { frames.append((record.id, box.origin, origin - box.origin)) }
                return nil
            }
        }
        self.origin = origin
        self.before = before
        self.custom = custom
        self.roots = roots.map(\.id)
        self.carried = carried
        self.frames = frames
        self.moves = moves
        self.refused = held.subtracting(carried)
        let start = TranslationStart(ids: before.map(\.id), origin: origin)
        adjuster = before.isEmpty ? nil : registry.translationAdjuster?(editor, start)
        taker = before.isEmpty || arePlaced ? nil : registry.translationTaker?(editor, start)
        maker = before.isEmpty || arePlaced ? nil : registry.translationMaker?(editor, start)
    }
}

extension TranslatingSession: Session {
    /// The canvas scrolls at its edges while it runs.
    public var scrollsAtEdges: Bool { true }

    public func drag(_ pointer: Pointer, in editor: CanvasEditor) {
        last = pointer
        if !isPastThreshold, pointer.view.distance(to: editor.camera.toView(origin)) > Style.dragThreshold { isPastThreshold = true }
        // A click on a read-only shape (a lone box follows the pointer from the press) isn't a try
        // to move it; a drag is.
        if !refused.isEmpty, isPastThreshold {
            let ids = refused
            refused = []
            editor.refuseChanges(to: ids)
        }
        guard !before.isEmpty else { return }
        // First, so what a commit of the move says is heard with it as it is.
        var target = isPastThreshold ? taker?.target(for: pointer, in: editor) : nil
        if editor.dropTargetID != target { editor.dropTargetID = target }
        if target != nil, editor.lookForDropTarget == nil {
            editor.lookForDropTarget = { [weak self, unowned editor] in
                guard let self, var pointer = last else { return nil }
                pointer.world = editor.camera.toWorld(pointer.view)
                return taker?.target(for: pointer, in: editor)
            }
        }
        let makes = isPastThreshold && target == nil && maker?.makes(for: pointer, in: editor) == true
        if editor.makesOnDrop != makes { editor.makesOnDrop = makes }
        // Laid down nowhere: taken, or made into something.
        let isTaken = target != nil || makes
        var delta = pointer.world - origin
        // ⇧ keeps it to the axis the pointer has come further along; along the other it stays.
        let axis: TranslationAxis? = pointer.modifiers.contains(.shift) ? (abs(delta.x) < abs(delta.y) ? .y : .x) : nil
        delta = axis?.keeping(delta) ?? delta
        var moved = isTaken ? delta : adjuster?.adjust(delta, along: axis, for: pointer, in: editor) ?? delta
        moved = axis?.keeping(moved) ?? moved
        self.moved = moved
        editor.transact("Move") { tx in
            tx.carrying = carried
            for frame in frames {
                // On an axis the adjuster leaves alone, `pointer.world − grabOffset`, not `start +
                // delta`: the two differ in the last bit for some fractional points. This is the
                // POC's box drag, and Characterization pins it. On an axis it changes, exactly what
                // it says, from where the box began: a box snapped to an edge lands on it. On the
                // axis ⇧ holds still, where it began.
                let follows = pointer.world - frame.grabOffset
                tx.moveBox(frame.id, to: CGPoint(x: axis == .y ? frame.start.x : (moved.x == delta.x ? follows.x : frame.start.x + moved.x),
                                                 y: axis == .x ? frame.start.y : (moved.y == delta.y ? follows.y : frame.start.y + moved.y)))
            }
            for move in moves { move(moved, &tx) }
        }
        // Asked of where the shapes now are. A part of a shape that takes what's dragged comes before a shape that does.
        let drop = isPastThreshold ? offer(pointer, in: editor) : nil
        // What a drop lit goes dark, its part with it, even where the shape is next lit as a container.
        if isOverDrop, drop == nil { clearHint(in: editor) }
        isOverDrop = drop != nil
        guard let drop else {
            if isTaken { clearHint(in: editor) } else if isPastThreshold { outlineTarget(in: editor) }
            return
        }
        target = nil
        if editor.dropTargetID != target { editor.dropTargetID = target }
        if editor.makesOnDrop { editor.makesOnDrop = false }
        light(drop, in: editor)
    }

    /// Held keys changed mid-drag: the move is made again where the pointer is, without its moving,
    /// with an adjuster, a taker or a maker, which may read them (⌘ lets Snapping's shapes follow the pointer exactly, and lays
    /// them over a card), or when ⇧ came or went (it keeps to an axis, or stops).
    public func modifiersChanged(_ modifiers: Modifiers, in editor: CanvasEditor) {
        guard var pointer = last, adjuster != nil || taker != nil || maker != nil || modifiers.contains(.shift) != pointer.modifiers.contains(.shift) else { return }
        pointer.world = editor.camera.toWorld(pointer.view)
        pointer.modifiers = modifiers
        drag(pointer, in: editor)
    }

    /// The release, past the drag threshold, settles what was dropped (in the press's step, as it
    /// ends after this), and what that nudges glides there; a read-only container refusing it sends
    /// what was dragged back, gliding from where it was dropped, and the press comes to nothing. Over a shape that takes
    /// them, or where something is made of them, they're put there instead, from where they were before the drag.
    public func end(_ pointer: Pointer, in editor: CanvasEditor) {
        clearHint(in: editor)
        editor.lookForDropTarget = nil
        editor.lifted = []
        // Asked again: what was lit may have gone, or changed, since the pointer last moved.
        if isPastThreshold, let drop = offer(pointer, in: editor) {
            editor.dropTargetID = nil
            return letGo(on: drop, in: editor)
        }
        if let target = editor.dropTargetID, let taker {
            putBack(in: editor)
            if !taker.put(into: target, in: editor) {
                endWasRefused = true
                glideBack(in: editor)
            }
            editor.dropTargetID = nil
            return
        }
        if editor.makesOnDrop, let maker {
            putBack(in: editor)
            if !maker.make(in: editor) {
                endWasRefused = true
                glideBack(in: editor)
            }
            editor.makesOnDrop = false
            return
        }
        guard !roots.isEmpty, !editor.registry.containingKinds.isEmpty else { return }
        let roots = roots
        // A click may have moved it a hair: in a line it stands where it did. What changed meanwhile in a line it carried is put right too.
        guard isPastThreshold else { return editor.standLinesUp(holding: before.map(\.id)) }
        let settlement = editor.transact("Move") { transaction in
            let settlement = transaction.settle(roots)
            if case .settled = settlement { transaction.standLinesUp(holding: carried, on: editor.board) }
            return settlement
        }
        switch settlement {
        case .settled(let nudges):
            editor.glide(nudges)
        case .refused:
            endWasRefused = true
            sendBack(in: editor)
        }
    }

    /// Let go on what takes them: back where they were, then taken. A shape that can't change takes nothing: they go
    /// back all the same, and it's heard refused.
    private func letGo(on drop: DropTarget, in editor: CanvasEditor) {
        sendBack(in: editor)
        if let why = drop.refusal {
            endWasRefused = true
            return editor.refuseChanges(to: Set(roots), saying: [why])
        }
        guard !editor.isReadOnly(drop.shape) else {
            endWasRefused = true
            return editor.refuseChanges(to: [drop.shape])
        }
        editor.transact("Move") { tx in
            tx.stepName = drop.step
            drop.take(&tx)
        }
    }

    /// What was dragged back where it was, gliding from where it was let go.
    private func sendBack(in editor: CanvasEditor) {
        putBack(in: editor)
        glideBack(in: editor)
    }

    /// Lights what would take what's dragged, in place of any container's hint. A read-only one isn't lit.
    private func light(_ drop: DropTarget, in editor: CanvasEditor) {
        // Let go here they'd go back, taken or not.
        defer { editor.refusesDrop = true }
        guard drop.refusal == nil, !editor.isReadOnly(drop.shape) else { return clearHint(in: editor) }
        if drop.shape != editor.hintedShapeID { hint(drop.shape, in: editor) }
        editor.hintedPart = drop.part
    }

    private func offer(_ pointer: Pointer, in editor: CanvasEditor) -> DropTarget? {
        // Only what is still on the board: a shape may be deleted by something else as it's dragged.
        let roots = takesDrops ? roots.filter { editor.document[$0] != nil } : []
        guard !roots.isEmpty else { return nil }
        for target in editor.contributions(to: CorePoints.DropTargets.self) {
            guard let drop = target.value(editor, roots, pointer) else { continue }
            guard editor.document[drop.shape] != nil, !roots.contains(drop.shape), !carried.contains(drop.shape) else { return nil }
            return drop
        }
        return nil
    }

    /// Escape (tldraw): every shape back where it was before the drag. A box's origin only, so
    /// what else changed while it moved stays (a plugin writing the shape meanwhile, as a schema
    /// card's sync does); a kind moved by its own rules, its whole record from before
    /// `beginTranslation`, which may change more than where it is (an arrow's precise ends).
    /// It's let go first, so a line it came from or carried is stood up as it goes back, for what changed in it meanwhile.
    public func cancel(in editor: CanvasEditor) -> Bool {
        clearHint(in: editor)
        (editor.dropTargetID, editor.lookForDropTarget, editor.makesOnDrop, editor.lifted) = (nil, nil, false, [])
        putBack(in: editor)
        return true
    }

    /// No guides over what would take what's dragged, as let go there it goes back, nor over a line, which says where it stands: where it
    /// lines up says nothing.
    public func draw(in context: OverlayContext) {
        if let mark { return Self.draw(mark, in: context) }
        if context.editor.makesOnDrop { maker?.draw(in: context) } else if !isOverDrop, context.editor.dropTargetID == nil { adjuster?.draw(in: context) }
    }

    /// The mark in a line: a ring where it starts and a line across from it, as a list on the Mac marks where a row would go.
    private static func draw(_ mark: (from: CGPoint, to: CGPoint), in context: OverlayContext) {
        let unit = 1 / context.zoom, radius = Style.lineMarkRing * unit
        context.cg.setStrokeColor(Style.accent.cgColor)
        context.cg.setLineWidth(Style.lineMarkWidth * unit)
        context.cg.strokeEllipse(in: CGRect(center: CGPoint(x: mark.from.x + radius, y: mark.from.y), size: CGSize(width: radius * 2, height: radius * 2)))
        context.cg.move(to: CGPoint(x: mark.from.x + radius * 2, y: mark.from.y))
        context.cg.addLine(to: mark.to)
        context.cg.strokePath()
    }

    /// What the drag moved, back where it was before it (Escape's, and a refused drop's).
    private func putBack(in editor: CanvasEditor) {
        editor.transact("Move") { tx in
            tx.carrying = carried
            for record in before {
                if custom.contains(record.id) {
                    tx.update(record.id) { $0 = record }
                } else if let origin = record.box?.origin {
                    tx.update(record.id) { $0.box?.origin = origin }
                }
            }
        }
    }

    /// What was put back glides there from where it was let go.
    private func glideBack(in editor: CanvasEditor) {
        let back = CGPoint(x: -moved.x, y: -moved.y)
        editor.glide(Dictionary(before.map { ($0.id, back) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Outlines the container what's dragged would go into (the hint), as the board is now: by the
    /// in-or-out rule over what was asked for that moves, judged by the container each came from as
    /// the release judges them, among the containers that don't move; none for a read-only one, none
    /// for one that would refuse it (`editor.admits`, asked once each time the container under it
    /// changes), none where the groups would go different ways, or none at all. The containers are
    /// found once, so each event costs what they are, not the board.
    private func outlineTarget(in editor: CanvasEditor) {
        let kinds = editor.registry.containingKinds
        guard !kinds.isEmpty else { return }
        let document = editor.document
        if sites == nil {
            let moving = Set(before.map(\.id))
            var found: [ShapeID] = []
            document.shapes.forEach { if kinds.contains($0.kind) && !$0.isOpaque && !moving.contains($0.id) { found.append($0.id) } }
            sites = found
        }
        guard let sites, !sites.isEmpty else { return }
        // Judged as the release settles them: by the container each came from, the hint showing
        // where they'd go only when every group would go there.
        var groups: [ShapeID?: [CGRect]] = [:]
        let context = editor.shapeContext
        for id in roots {
            guard let record = document[id], let box = context.frame(of: record) else { continue }
            groups[document.container(of: record, containingKinds: kinds), default: []].append(box)
        }
        let found = ContainerRule.sites(sites, excluding: [], in: document, of: editor.registry, lettingGo: roots.compactMap { document[$0] })
        let targets = groups.values.reduce(into: Set<ShapeID?>()) { $0.formUnion(ContainerRule.targets(of: $1, among: found)) }
        var target = targets.count == 1 ? targets.first! : nil, refuses = targets.contains { $0.map { editor.isReadOnly($0) } ?? false }
        if let id = target, editor.isReadOnly(id) { target = nil }
        if let id = target, editor.registry.judgesAdmission {
            if judged?.target != id { judged = (id, editor.admits(roots, into: .container(id), areNew: arePlaced)) }
            if judged?.admits == false { (target, refuses) = (nil, true) }
        }
        editor.refusesDrop = refuses
        setMark(in: target, for: roots.compactMap(context.frame(of:)), reading: context, in: editor)
        guard target != hinted else { return }
        hint(target, in: editor)
    }

    /// Marks where in `target`'s line shapes with these frames would stand, as the release puts them (`Transaction.stand`).
    private func setMark(in target: ShapeID?, for frames: [CGRect], reading context: ShapeContext, in editor: CanvasEditor) {
        let was = mark
        mark = target.flatMap { editor.document[$0] }.flatMap { StandingLine(in: $0, leaving: Set(roots), reading: context) }.map { line in
            line.mark(at: line.place(ofMiddle: frames.reduce(CGRect.null) { $0.union($1) }.midY))
        }
        if was?.from != mark?.from || was?.to != mark?.to { editor.setNeedsDisplay() }
    }

    /// Lights what would take what's dragged, and has what lies behind it drawn over it, or it would go out of sight just where it's let go.
    private func hint(_ target: ShapeID?, in editor: CanvasEditor) {
        hinted = target
        editor.hintedShapeID = target
        guard let target = editor.hintedShapeID else { return }
        editor.carriedOverHint = editor.inPaintOrder(roots + [target]).prefix { $0.id != target }.map(\.id)
    }

    /// Takes the hint down: the drag is over (and a placement's that ends it its own way).
    func clearHint(in editor: CanvasEditor) {
        editor.refusesDrop = false
        mark = nil
        guard hinted != nil else { return }
        if editor.hintedShapeID == hinted { editor.hintedShapeID = nil }
        hinted = nil
    }
}

/// A shape just placed (`editor.place`), or shapes placed together (`editor.placeLater`), while the press
/// that placed them lasts: they follow the pointer as a `TranslatingSession` moves them (snapping, ⇧
/// keeping them to an axis), whatever the placement, and on the release they settle
/// (`Transaction.settle`: into the container holding most of them, or out, nudged across an edge, gliding
/// there; a container placed takes in what it lands on), new to whatever judges what a place takes, are
/// fitted to where they land (`registrar.placementFit`) and settled again, and an editing placement's one shape is edited
/// (a click's at once, as far as anyone can tell), where it is, with no glide. A read-only container (a
/// locked frame) takes nothing: placed into one, they're taken away, as Escape takes them, and services
/// hear the container refused (it shakes). Escape takes them away again and puts back what the undo
/// participants kept before the press (what was selected, which placing replaced), so the press comes to
/// nothing, where a drag's Escape puts what it moved back. Only that: what others committed during the
/// press stays.
@MainActor
final class PlacingSession {
    private let ids: [ShapeID]
    private let move: TranslatingSession
    private let edits: Bool
    /// Whether the placement may make them another kind where they land (`Placement.kindIsOpen`).
    private let kindIsOpen: Bool
    private let before: [ObjectIdentifier: any Sendable]
    /// The kind the one shape was put down as, to name the step for what it landed as.
    private let kind: ShapeKind?

    init(_ ids: [ShapeID], from point: CGPoint, edits: Bool, kindIsOpen: Bool, restoring before: [ObjectIdentifier: any Sendable],
         in editor: CanvasEditor) {
        self.ids = ids
        self.edits = edits && ids.count == 1
        self.kindIsOpen = kindIsOpen
        self.before = before
        kind = ids.count == 1 ? ids.first.flatMap { editor.document[$0]?.kind } : nil
        move = TranslatingSession(ids: ids, from: point, arePlaced: true, takesDrops: false, in: editor)
    }
}

extension PlacingSession: Session {
    var scrollsAtEdges: Bool { true }

    func drag(_ pointer: Pointer, in editor: CanvasEditor) { move.drag(pointer, in: editor) }

    func end(_ pointer: Pointer, in editor: CanvasEditor) {
        move.clearHint(in: editor)
        editor.lifted = []
        let ids = ids, kindIsOpen = kindIsOpen, registry = editor.registry
        // Settled, new as they were put down, and fitted to where they land (`registrar.placementFit`).
        let settlement = registry.containingKinds.isEmpty && !registry.fitsPlacements ? Settlement.settled(nudges: [:]) : editor.transact { transaction in
            transaction.placing = Set(ids)
            let settled = transaction.settlePlaced(ids, kindIsOpen: kindIsOpen)
            if kindIsOpen, let id = ids.first, let was = kind { transaction.nameStepForLanding(of: id, putDownAs: was, tools: registry.tools) }
            return settled
        }
        switch settlement {
        case .refused:
            takeAway(in: editor)
        case .settled(var nudges):
            // Its editing view is laid out where it is.
            if edits, let id = ids.first { nudges[id] = nil }
            editor.glide(nudges)
            // Open to the kind where it lands asks for, it's said now, as what it landed as (`put` says every other).
            if kindIsOpen, let id = ids.first { editor.sayPlaced(id) }
            if edits, let id = ids.first { editor.beginEditing(id) }
        }
    }

    func cancel(in editor: CanvasEditor) -> Bool {
        move.clearHint(in: editor)
        takeAway(in: editor)
        return true
    }

    func modifiersChanged(_ modifiers: Modifiers, in editor: CanvasEditor) { move.modifiersChanged(modifiers, in: editor) }

    func draw(in context: OverlayContext) { move.draw(in: context) }

    /// The shapes gone, and what the participants kept before the press back: the press comes to
    /// nothing.
    private func takeAway(in editor: CanvasEditor) {
        editor.transact { $0.takeBack(Set(ids)) }
        editor.undoHistory.restore(before)
    }
}

/// A drag that moves shapes (a `TranslatingSession`), as it begins: what the plugin that adjusts it is given
/// (`registrar.translationAdjuster`), and those that say what takes what it moves (`registrar.translationTaker`) and what is made of
/// it (`registrar.translationMaker`).
public struct TranslationStart: Sendable {
    /// What it moves, in the order it was given, then what the containers among them hold, which goes
    /// with them, back to front: read-only shapes are left out (they stay put), but for what a
    /// container carries.
    public let ids: [ShapeID]
    /// Where it was pressed, in world units: each drag event's delta is how far the pointer has come
    /// from here.
    public let origin: CGPoint
}

/// The axis a drag that moves shapes keeps to while ⇧ is held (`TranslatingSession`): `.x`, it moves
/// only side to side; `.y`, only up and down.
public enum TranslationAxis: Sendable, Hashable {
    case x, y

    /// `delta` along this axis alone: zero across it.
    public func keeping(_ delta: CGPoint) -> CGPoint {
        self == .x ? CGPoint(x: delta.x, y: 0) : CGPoint(x: 0, y: delta.y)
    }
}

/// Where a drag that moves shapes (`TranslatingSession`) puts them, if not under the pointer: made
/// as the drag begins by the plugin that claims it (`registrar.translationAdjuster`; Snapping's,
/// which snaps what moves to other shapes), and kept for as long as the drag lasts.
@MainActor
public protocol TranslationAdjuster: AnyObject {
    /// How far to move the shapes on this drag event, in world units, given how far the pointer has
    /// come since the press (`delta`): `delta` itself to leave them following the pointer. On an axis
    /// given back as it came, boxes follow the pointer exactly as they would with no adjuster; on one
    /// it changes, each box moves by exactly what it returns from where it began. While ⇧ keeps the
    /// drag to one axis, `axis` says which, `delta` is zero across it, and what it gives back across it
    /// is ignored: what moves stays there, so it neither moves nor guides that way. Asked again, with
    /// the same pointer, when held keys change.
    func adjust(_ delta: CGPoint, along axis: TranslationAxis?, for pointer: Pointer, in editor: CanvasEditor) -> CGPoint
    /// Draws what it shows while the drag runs (guides), in world units, above the world overlays.
    func draw(in context: OverlayContext)
}

/// Which shape takes what a drag moves (`TranslatingSession`), let go over it: made as the drag begins by the plugin that
/// claims it (`registrar.translationTaker`; Moving's, whose shapes are the cards that keep what's dropped on their boards), and
/// kept for as long as the drag lasts.
@MainActor
public protocol TranslationTaker: AnyObject {
    /// The shape that would take what's dragged with the pointer here, or nil for none: they're laid down where they are, as
    /// with no taker. Asked on every drag event past the drag threshold, and again, with the same pointer, when held keys change, so it
    /// goes by what is under the pointer (`editor.shape(at:where:)`), never every shape of the board, and asks whether a shape
    /// takes them once each time the shape changes.
    func target(for pointer: Pointer, in editor: CanvasEditor) -> ShapeID?
    /// The release, over the shape it last answered: what was dragged is back where it was before the drag, and is put there now, in
    /// the press's step. Whether it was: false leaves them where they were.
    func put(into target: ShapeID, in editor: CanvasEditor) -> Bool
}

/// What is made of what a drag moves (`TranslatingSession`), let go where nothing takes it (`TranslationTaker`): made as the drag
/// begins by the plugin that claims it (`registrar.translationMaker`; Scheduling's, which puts a block round what's let go on a
/// day's empty hours), and kept for as long as the drag lasts.
@MainActor
public protocol TranslationMaker: AnyObject {
    /// Whether something would be made of what's dragged, let go with the pointer here. Asked on every drag event past the drag
    /// threshold with nothing there to take it, and again when held keys change: keep it cheap, as a taker's `target` is.
    func makes(for pointer: Pointer, in editor: CanvasEditor) -> Bool
    /// The release, where it last answered yes: what was dragged is back where it was before the drag, and is made into it now, in
    /// the press's step. Whether it was: false leaves them where they were.
    func make(in editor: CanvasEditor) -> Bool
    /// Draws what would be made while it would, in world units, above the world overlays.
    func draw(in context: OverlayContext)
}
