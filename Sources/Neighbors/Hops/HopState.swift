import AppKit
import Canvas
import Geometry
import Keyboard
import Observation
import Queries
import Selection
import TableOfContents
import Topology

/// Where a number goes.
public struct Hop: Equatable, Sendable {
    /// 1 to 9, the digit that goes there with ⌘ held.
    public let number: Int
    /// What it selects: a shape, or, where it's only what's nearest, what a click there would (a group whole).
    public let shapes: [ShapeID]
    /// What it's called, with its board's name where that isn't the board shown.
    public let name: String
    /// Whether it's on another board, which going there shows.
    public let isElsewhere: Bool
    /// What it's drawn in: its first light's, of the lights the numbers follow, or, for what's only nearest, plain.
    public let color: NSColor
}

/// The numbers ⌘ shows, one per editor (`editor.hops`): with ⌘ held, what's beside the selected shape has a number each, 1 to 9, and the
/// digit selects it, ⌘ still held, so the board is walked by numbers with no pointer.
///
/// **What's numbered.** The shapes the lights with `hops` find, one step from the shape selected last (all of a group selected whole),
/// each in its first light's color: what the person sees it joined to. They are asked in the literal view of the edges, so an arrow into
/// a stand-in goes to the stand-in, there on the board, and then in the resolved one, where what a shape numbered already stands for is
/// left out: what's joined on another board alone comes last, named with its board. Where nothing on the board is joined to it, what's
/// nearest (`editor.nearestStops`: the nearest each way, then the nearest in view), as with nothing selected. Never more than nine, the
/// nearest; the rest of those joined are lit with no number. In reading order, as Tab reads the board.
///
/// **When.** ⌘ held alone for `HopStyle.delay`, on the canvas, with nothing under way and nothing edited; asked as ⌘ goes down, so a digit
/// pressed sooner goes too, and one pressed before the answer waits for it (`waiting`), as do several. Once a number has been gone to, the
/// next ones show as soon as they land while ⌘ is held. A press, or a zoom by hand (⌘ and a scroll), puts them away until ⌘ is held
/// again. Going back (⌘[) moves the selection, so what's beside that is numbered.
///
/// **Going.** One step back each (`editor.navigate`), however near, brought into view by the least pan; to a shape on another board as
/// following a link does (`editor.goTo`).
///
/// Nothing but the keys held is watched while ⌘ is up, so the selection moving costs nothing then. A commit while it's held asks again
/// once they stop. What's drawn is in `HopLayout` and `HopOverlay`; while they show, their outlines are drawn in place of a hover's.
@MainActor
public final class HopState {
    private unowned let editor: CanvasEditor
    private let lights: [NeighborLight]

    /// Where hops are from.
    private struct Place: Equatable {
        var board: BoardID
        var selection: [ShapeID]
    }

    private struct Seen: Equatable {
        var isHeld = false
        var place: Place?
        var isPressing = false
        var zoom = 0
    }

    private struct Landing {
        var place: Place
        var hops: [Hop]
        var outlines: Outlines
    }

    private var seen = Seen()
    /// Whether ⌘ has been held long enough, or a number has been gone to since it went down.
    private var isReady = false
    /// Whether a press or a zoom put the numbers away until ⌘ is held again.
    private var isSpent = false
    private var landing: Landing?
    /// What the last ask was of, answered or not.
    private var askedOf: Place?
    /// The digits pressed before their answer landed, in order.
    private var waiting: [Int] = []
    private var isHoldingKeys = false
    /// What VoiceOver was last told, not to say it again as a commit's answer lands the same.
    private var said: String?

    private var asking: Task<Void, Never>?
    private var turn: ScheduledTask?
    private var showing: ScheduledTask?
    private var settling: ScheduledTask?

    init(editor: CanvasEditor, lights: [NeighborLight]) {
        self.editor = editor
        self.lights = lights
        look()
    }

    /// The numbers showing, none while none do.
    public var shown: [Hop] { isShowing ? landing?.hops ?? [] : [] }

    /// Where each of `shown` is drawn, in view points, in the same order (`HopLayout`); one whose shape is gone, until what's beside the
    /// selection is asked again, left out. While the camera is on its way somewhere, they are laid out for where it's headed, and each
    /// shape's number rides with it there; the pills at the edge, which stand still, come once it has arrived.
    public var marks: [HopMark] {
        let context = editor.shapeContext, camera = editor.camera, target = editor.cameraTarget
        let items = shown.compactMap { hop -> HopLayout.Item? in
            let shape = hop.isElsewhere ? nil : context.bounds(of: hop.shapes).map { target.toView($0) }
            return hop.isElsewhere || shape != nil ? HopLayout.Item(hop: hop, shape: shape, dock: HopOverlay.dockSize(of: hop)) : nil
        }
        let marks = HopLayout.marks(items, in: editor.clearView)
        guard camera != target else { return marks }
        return zip(items, marks).compactMap { item, mark in
            guard !mark.isDocked, let shape = item.shape else { return nil }
            let now = camera.toView(target.toWorld(shape))
            var mark = mark
            mark.rect = mark.rect.offsetBy(dx: now.minX - shape.minX, dy: now.minY - shape.minY)
            return mark
        }
    }

    /// Whether an answer is on its way, or a look or an ask is due: what a test waits out.
    public var isAsking: Bool { asking != nil || turn != nil || settling != nil }

    /// What the canvas draws in place of a hover's outlines while the numbers show; nil while they don't.
    var outlines: Outlines? { isShowing ? landing?.outlines : nil }

    private var isShowing: Bool {
        seen.isHeld && isReady && !isSpent && editor.canStepSelection && editor.hasKeyboard && landing.map { $0.place == here } == true
    }

    private var here: Place { Place(board: editor.board, selection: editor.selectedShapeIDs) }

    // MARK: Going

    /// ⌘ and a digit: goes to what has the number, once what's beside the selection is known; nothing where no shape has it.
    public func hop(to number: Int) {
        catchUp()
        guard editor.canStepSelection else { return }
        waiting.append(number)
        if landing?.place == here { goOn() } else if askedOf != here || asking == nil { ask() }
        holdOrPassKeys()
    }

    /// The keys pressed after a digit that waits for its answer wait with it (⌘3 then ⌘↓: into what 3 is), and run once none does.
    private func holdOrPassKeys() {
        guard waiting.isEmpty == isHoldingKeys else { return }
        isHoldingKeys = !waiting.isEmpty
        if isHoldingKeys { editor.holdKeys() } else { editor.passHeldKeys() }
    }

    /// Goes to each number waiting, in turn, as far as the answers there are say; the next is asked for.
    private func goOn() {
        while let landing, landing.place == here, !waiting.isEmpty {
            let number = waiting.removeFirst()
            guard editor.canStepSelection else { return waiting.removeAll() }
            guard let hop = landing.hops.first(where: { $0.number == number }) else { continue }
            go(to: hop)
        }
        if !waiting.isEmpty { ask() }
    }

    private func go(to hop: Hop) {
        guard hop.isElsewhere || hop.shapes.contains(where: editor.isSelectable) else { return }
        // To the middle of the view, in view already or not: what's beside it is then round it, and a board seen from too far out to
        // read comes close enough.
        editor.goTo(hop.shapes, centering: true)
        // With ⌘ let go already, the next hold waits its moment as any does.
        isReady = seen.isHeld
        // What's gone to by a number is no way around by hand: the look it brings takes it as it is.
        seen.place = here
        seen.zoom = editor.zoomPercentage
        if seen.isHeld, waiting.isEmpty { ask() }
    }

    // MARK: Looking

    private func watch() -> Seen {
        withObservationTracking {
            guard editor.modifiersHeld == .command else { return Seen() }
            return Seen(isHeld: true, place: here, isPressing: editor.session != nil, zoom: editor.zoomPercentage)
        } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.willChange() }
        }
    }

    private func willChange() {
        guard turn == nil else { return }
        turn = editor.scheduler.schedule(after: .zero) { [weak self] in
            self?.turn = nil
            self?.look()
        }
    }

    /// A look that's due happens now: a key is pressed before the turn it waits for.
    private func catchUp() {
        guard let turn else { return }
        turn.cancel()
        self.turn = nil
        look()
    }

    private func look() {
        let next = watch(), before = seen
        guard next != before else { return }
        seen = next
        editor.setNeedsDisplay()
        guard next.isHeld else { return letGo() }
        if !before.isHeld {
            isSpent = false
            showing = editor.scheduler.schedule(after: HopStyle.delay) { [weak self] in
                self?.showing = nil
                self?.isReady = true
                self?.didShow()
            }
        } else if next.place == before.place, next.zoom != before.zoom {
            putAway()
        }
        if next.isPressing { putAway() }
        // Somewhere else by another way: a digit still waiting was for what was here.
        if before.isHeld, next.place != before.place { waiting.removeAll() }
        if !isSpent, askedOf != next.place { ask() }
        holdOrPassKeys()
    }

    private func putAway() {
        isSpent = true
        showing?.cancel()
        showing = nil
    }

    private func letGo() {
        showing?.cancel()
        showing = nil
        isReady = false
        said = nil
        // A digit pressed as ⌘ was let go still goes, once its answer lands.
        if waiting.isEmpty { drop() }
    }

    /// Lets go of what was asked and what was found.
    private func drop() {
        asking?.cancel()
        settling?.cancel()
        (asking, settling, landing, askedOf) = (nil, nil, nil, nil)
    }

    private func didShow() {
        editor.setNeedsDisplay()
        let shown = shown
        guard !shown.isEmpty else { return }
        let words = shown.map { "\($0.number) \($0.name)" }.joined(separator: HopStyle.spokenSeparator)
        guard words != said else { return }
        said = words
        editor.announce(words, priority: .low)
    }

    // MARK: Asking

    private func ask() {
        asking?.cancel()
        asking = nil
        settling?.cancel()
        settling = nil
        let place = here
        askedOf = place
        guard let last = place.selection.last, let queries = editor.queries, let topology = editor.topology, !lights.isEmpty else {
            return land(Found(), from: [], at: place)
        }
        let starts = editor.selectionUnit(of: last), views: [EdgeView] = topology.hasStandIns ? [.literal, .resolved] : [.literal]
        // Each light's shapes, in each view, then what runs between.
        var requests: [QueryMatchRequest] = [], kinds: [(light: Int, view: Int?)] = []
        for (index, light) in lights.enumerated() {
            for start in starts {
                for (view, edges) in views.enumerated() {
                    guard let hops = light.hops else { continue }
                    requests.append(QueryMatchRequest(hops(":scope"), scope: start, edges: edges))
                    kinds.append((index, view))
                }
                if let between = light.between {
                    requests.append(QueryMatchRequest(between(":scope"), scope: start, edges: .literal))
                    kinds.append((index, nil))
                }
            }
        }
        asking = Task { [weak self, queries] in
            let answers = await queries.matches(requests)
            guard !Task.isCancelled else { return }
            var found = Found()
            for (answer, kind) in zip(answers, kinds) {
                guard case .success(let matches) = answer else { continue }
                switch kind.view {
                case nil: found.between.append((kind.light, matches.ids))
                case 0: found.drawn.append((kind.light, matches.ids))
                default: found.resolved.append((kind.light, matches.ids))
                }
            }
            self?.land(found, from: starts, at: place)
            self?.holdOrPassKeys()
        }
    }

    /// What the lights found, each with its light: joined as it's drawn, joined through stand-ins, and what runs between.
    private struct Found {
        var drawn: [(light: Int, ids: [ShapeID])] = []
        var resolved: [(light: Int, ids: [ShapeID])] = []
        var between: [(light: Int, ids: [ShapeID])] = []
    }

    /// One shape joined to where the hops are from, and the lights it's in, in order.
    private struct Joined {
        var id: ShapeID
        var lights: [Int]
    }

    private func land(_ found: Found, from starts: [ShapeID], at place: Place) {
        asking = nil
        // The person went elsewhere while it was out: the look that brings asks for there.
        guard place == here else {
            if !waiting.isEmpty { waiting.removeAll() }
            if !seen.isHeld { drop() }
            return
        }
        landing = Landing(place: place, hops: [], outlines: Outlines())
        let (local, elsewhere) = joined(found, from: starts)
        var near: [[ShapeID]] = local.map { [$0.id] }
        if local.isEmpty {
            near = editor.nearestStops(HopStyle.most - min(elsewhere.count, HopStyle.mostKeptElsewhere))
        } else if local.count > HopStyle.most {
            near = nearest(HopStyle.most, of: near, to: starts)
        }
        let color = Dictionary(local.map { ($0.id, lights[$0.lights[0]].color) }, uniquingKeysWith: { first, _ in first })
        var hops: [Hop] = []
        for shapes in editor.inReadingOrder(near, shapes: { $0 }) {
            hops.append(Hop(number: hops.count + 1, shapes: shapes, name: name(of: shapes), isElsewhere: false,
                            color: shapes.first.flatMap { color[$0] } ?? HopStyle.nearest))
        }
        for shape in elsewhere.prefix(HopStyle.most - hops.count) {
            let name = [name(of: [shape.id]), boardName(of: shape.id)].compactMap { $0 }.joined(separator: HopStyle.boardSeparator)
            hops.append(Hop(number: hops.count + 1, shapes: [shape.id], name: name, isElsewhere: true, color: lights[shape.lights[0]].color))
        }
        landing = Landing(place: place, hops: hops, outlines: outlines(of: local, between: found.between, nearest: local.isEmpty ? near : []))
        editor.setNeedsDisplay()
        if !waiting.isEmpty { goOn() }
        if !seen.isHeld, waiting.isEmpty { return drop() }
        if isReady { didShow() }
    }

    /// The shapes found, each once with its lights: those on the board shown, and those on others the app can show. What a shape
    /// found as it's drawn stands for is it, and none of them is where the hops are from, or what that stands for.
    private func joined(_ found: Found, from starts: [ShapeID]) -> (here: [Joined], elsewhere: [Joined]) {
        var all: [Joined] = [], index: [ShapeID: Int] = [:], skipped = Set(starts)
        func add(_ id: ShapeID, _ light: Int) {
            guard !skipped.contains(id) else { return }
            if let at = index[id] {
                if !all[at].lights.contains(light) { all[at].lights.append(light) }
            } else {
                index[id] = all.count
                all.append(Joined(id: id, lights: [light]))
            }
        }
        for (light, ids) in found.drawn { for id in ids { add(id, light) } }
        if let topology = editor.topology, !found.resolved.isEmpty {
            for id in starts + all.map(\.id) { skipped.formUnion(topology.forwards(of: id).filter { index[$0] == nil }) }
        }
        for (light, ids) in found.resolved { for id in ids { add(id, light) } }
        let file = editor.file, board = editor.board
        var here: [Joined] = [], elsewhere: [Joined] = []
        for shape in all {
            guard let on = file.board(containing: shape.id) else { continue }
            if on == board {
                if editor.isSelectable(shape.id), editor.shapeContext.bounds(of: [shape.id]) != nil { here.append(shape) }
            } else if editor.canShow(on) {
                elsewhere.append(shape)
            }
        }
        return (here, elsewhere)
    }

    /// The `count` of `stops` with the least space between them and `starts`, by their bounds.
    private func nearest(_ count: Int, of stops: [[ShapeID]], to starts: [ShapeID]) -> [[ShapeID]] {
        guard let from = editor.shapeContext.bounds(of: starts) else { return Array(stops.prefix(count)) }
        func away(_ shapes: [ShapeID]) -> CGFloat {
            guard let bounds = editor.shapeContext.bounds(of: shapes) else { return .infinity }
            let x = max(bounds.minX - from.maxX, from.minX - bounds.maxX, 0), y = max(bounds.minY - from.maxY, from.minY - bounds.maxY, 0)
            return hypot(x, y)
        }
        return Array(stops.map { (stop: $0, away: away($0)) }.sorted { $0.away < $1.away }.map(\.stop).prefix(count))
    }

    /// Every shape joined, numbered or not, with what runs between, as a hover draws one step; what's only nearest, in a ring of its own.
    private func outlines(of local: [Joined], between: [(light: Int, ids: [ShapeID])], nearest: [[ShapeID]]) -> Outlines {
        var tinted: [TintedOutlines] = []
        let drawnBy = editor.shapesDrawnByOthers, width = ReachStyle.width(1)
        for (index, light) in lights.enumerated() {
            for ring in lights.indices {
                let shapes = local.filter { $0.lights.firstIndex(of: index) == ring }.map(\.id)
                if !shapes.isEmpty { tinted.append(TintedOutlines(color: light.color, shapes: shapes, ring: ring, width: width)) }
            }
            var lines: [ShapeID] = [], seen: Set<ShapeID> = []
            for (of, ids) in between where of == index {
                for id in ids where editor.document[id] != nil {
                    let drawn = drawnBy[id] ?? id
                    if seen.insert(drawn).inserted { lines.append(drawn) }
                }
            }
            if !lines.isEmpty { tinted.append(TintedOutlines(color: light.color, shapes: lines, width: width)) }
        }
        if !nearest.isEmpty { tinted.append(TintedOutlines(color: HopStyle.nearest, shapes: nearest.flatMap { $0 }, width: HopStyle.nearestRing)) }
        return Outlines(tinted: tinted)
    }

    // MARK: Names

    /// What the table of contents calls the first of them, with how many more there are.
    private func name(of shapes: [ShapeID]) -> String {
        guard let first = shapes.first, let record = editor.shape(inFile: first) else { return "" }
        let name = editor.tableOfContents?.name(of: record) ?? editor.registry.label(of: record.kind).name
        return shapes.count > 1 ? "\(name) + \(shapes.count - 1)" : name
    }

    /// What the board a shape is on is called: its owner's name, or the file's.
    private func boardName(of id: ShapeID) -> String? {
        guard let board = editor.file.board(containing: id) else { return nil }
        guard let owner = editor.owner(of: board) else { return editor.rootName.isEmpty ? NeighborStyle.rootName : editor.rootName }
        return name(of: [owner.id])
    }
}

extension HopState: EditorService {
    /// What's beside the selection may have changed: asked again once commits have stopped, while ⌘ is held.
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard seen.isHeld, !isSpent, askedOf != nil else { return }
        settling?.cancel()
        settling = editor.scheduler.schedule(after: HopStyle.settle) { [weak self] in
            self?.settling = nil
            self?.ask()
        }
    }

    /// The view narrowed as a hop's shape was fitted in it (the inspector sliding in), and the core fitted it again: no zoom by hand.
    public func viewWasKept(from old: Camera, to new: Camera, in editor: CanvasEditor) {
        if seen.isHeld { seen.zoom = editor.zoomPercentage }
    }

    /// Another board: the look the switch brings asks about there, and nothing is kept for the one left.
    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {}
}
