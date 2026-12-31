import AppKit
import Canvas
import Observation
import Queries
import Selection
import Topology

/// What's lit for the shape hovered, one per editor: everything a light's step leads to from the shape,
/// and on from there, each shape fading with its distance and how the reach divides, and the rest of the
/// board dimmed. It is the service the plugin registers (`editor.reach`): it follows the hover, asks the
/// engine and hands the core the outlines (`outlines`). It never writes the document, and keeps
/// nothing a commit must follow but what it matched and where that is drawn.
///
/// **The subject and the keys.** The shape hovered is the subject: what the pointer is over on the
/// canvas (`editor.hovered`, which the select tool and any plugin that shows shapes set), else the
/// shape whose row it's on when the canvas doesn't show it (`editor.hoveredElsewhere`, a row of a
/// board nested under its owner's); none while the pointer is on a part of a shape that another plugin
/// answers to (`editor.hoveredSpot`: a worked-out value) or while what is shown is the only light (`editor.isHoverHeld`: a formula being
/// written), which lights what that part is about. Where the pointer is on a row of the shape that stands alone
/// (`editor.hoveredRow`: an API's endpoint), the row is the subject, and what it lights is its own chain, row to row (Queries'
/// walk, `LayeredWalk`): going from row to row of one shape is going from subject to subject, as from shape to shape. Where the
/// pointer is on what is drawn for several shapes (`editor.hoveredShapes`: a line for twelve arrows, seen from afar), or on a container
/// that is seen as what it holds (`editor.shapesSeen(as:)`: a frame whose cards' arrows end at its border), they are the
/// subject together, named by the first: the reach is from every one, and none of them is lit. They are
/// watched with the keys held (`editor.modifiersHeld`) of those some light names, a look a turn after any
/// changes. The lights shown are those whose keys are the ones held of the keys some light names: a plain
/// hover shows the lights with none, ⌥ those with ⌥. Every light is asked whatever is held, so a key pressed or let go only works out again what
/// shows from the answers there are, asking nothing.
///
/// **Told.** A caller can have a reach lit that nobody is hovering (`reach(of:downstream:upstream:)`, then `light`, until `darken`):
/// kept by `ToldLight`, landed and ringed as a hover's is, never dimming, and shown in the pin's place; a hover that lights something
/// is shown in its place while it lasts (`outlines`).
///
/// **Held.** The reach can be held on one subject and its keys (`hold`, a pin's: `PinState`), which stands in the hover's place until it is let
/// go of (`letGo`): nothing hovered meanwhile is lit, other keys held show their own lights while they are, and what shows stays through
/// presses, pans and another board, where it is asked for again and comes in whole, the pills there for what it is of and for what it
/// lights with it (`ReachLanding`). What it is held on is ringed (`ReachStyle.pinned`). It
/// is never held on what leads nowhere: whoever holds it hears each answer (`heldAnswered`) and lets go.
///
/// **Asking.** A new subject asks twice at once, each in one batch, each text given `:scope`, bound to the
/// subject: the lights' one hop (`light.lit`, in the edge view `.resolved` and, where some shape stands
/// in for others, in `.literal` too: a reference's own arrows count, and so does what it stands for,
/// since the resolved view reads an arrow into a pill as one into the shape and the literal view as
/// drawn; with no stand-in the views are the same edges, so one is asked, and each light keeps the union
/// of its views), which shows as hop 1 as soon as it lands, and each light's reach (`queries.reaches`, the
/// resolved view, which the engine reads both views through), whose walk takes longer and is what the
/// rest and the pulse show. Each answer says the rows it came in at too. A new ask lets go of any still
/// running. Either answer is landed off the main actor (`ReachLanding`) from the file as it is, and the
/// main actor swaps the landing in; until it lands what shows stays as it was, and a request the engine
/// refuses (a shape gone, say) lights nothing, a reach that failed showing the one hop in its place.
///
/// **Where it is drawn.** A matched shape on the board shown is outlined itself; one on another board
/// is outlined as the shape on the board shown that holds it (`file.shape(on:holding:)`: a subboard's
/// card, at any depth), and one on a board above is left out. The subject is never lit, nor, where the
/// subject isn't on the board shown, its own card, which Selection outlines faintly instead (it's where
/// the subject is). A shape matched by several lights shown is in each, in a ring of its own for each:
/// its first light's is the first ring, the next light's the next (`ReachLanding`). A row the reach came in
/// at is marked in its shape, beside the shape's ring.
///
/// **The timing.** Each new subject shows its hop 1 at once; once the pointer has rested on it
/// (`ReachStyle.rest`) the board dims and the rest of its reach comes in a hop at a time, each at its
/// own strength (the pulse, settled at once with Reduce Motion), and the dim stays as the pointer goes
/// from shape to shape, each showing its hop 1 until it rests. ⌥ held or let go shows the other pole's
/// hop 1 at once and its pulse after the rest. With nothing hovered the dim and the lights stay
/// `ReachStyle.release`, then go (`ReachStyle.handOver` later where the pointer is on a part another plugin
/// answers to, which dims the board in its place); the shape left, hovered again meanwhile, keeps what it
/// showed. A drag
/// hides it all; held, only the dim waits, for a drag that changes the board or a shape edited.
/// Something typed lets go of the hover until the pointer moves, as the pointer itself is hidden while a person types.
///
/// **Asking again.** A change to the edges that touches the shape or a shape a light matched (a
/// commit's or a provide's: `topology.follow`; an arrow hovered is an edge, which a change lists by
/// its ends, never by the arrow), a commit that names the shape (other than by moving it: an arrow
/// whose record changed, an end it had none at bound), adds a shape (a name outlives its shape, so a
/// mention of one deleted before the hover lights it when it comes back, and no edge changed), or
/// names a shape matched or drawn as a card, reaches another board or replaces the document, asks
/// again once commits have stopped for `ReachStyle.settle`, keeping the pulse where it is. Another
/// board shown lets go. What shows is worked out when an answer lands, the pulse steps or the keys
/// change, never per frame, and a frame costs handing the core what's kept.
@MainActor
public final class ReachState {
    unowned let editor: CanvasEditor
    let lights: [NeighborLight]
    private let lightKeys: [Modifiers]
    private let choosing: Modifiers
    let settings: ReachSettings
    /// Each light's color at each ring step, a ring's and a row's, made once, so a group made again compares equal.
    private var colors: [Tint: NSColor] = [:]

    /// What is hovered, as the last look found it, or what the reach is held on; and what the reach shown is of: that, or what was left
    /// while the release waits.
    private var hovered: Hovered?
    private var shownFor: Hovered?
    /// What the reach is held on in the hover's place, if anything (`hold`).
    private(set) var held: Held?
    /// Told as each answer for what it is held on lands: whoever holds it asks what was found (`finds`).
    var heldAnswered: (@MainActor () -> Void)?
    /// Where the pointer was as something was last typed: what it is on there is hovered again once it moves. Nil once it has.
    private var typedUnder: Resting?
    /// The session that changed the board while the reach is held: the dim waits for it to end.
    private weak var changing: (any Session)?
    /// The shape hovered, or the row of it; the first of several hovered as one; what the reach is held on, while it is.
    public var subject: PartAddress? { hovered?.place }
    /// What the reach shown is of, as `subject` says it.
    public var showing: PartAddress? { shownFor?.place }
    /// The keys held of `choosing`, as the last look found them.
    private var keys: Modifiers = []
    /// The one-hop answer for `showing`, landed.
    private var oneHop: ReachLanding?
    /// The reach for `showing`, landed.
    private var reach: ReachLanding?
    /// Whether the pointer has rested on the subject with these keys.
    private var rested = false
    /// Whether the board is dimmed: a hover rested, and nothing has been let go of since.
    public private(set) var dims = false
    /// Whether this subject's pulse has begun, and the step it's at (`ReachStyle.settledStep` settled).
    private var pulseBegun = false
    public private(set) var pulseStep = 0
    private var shown = Outlines()
    /// What `shown` was made from, so the same isn't made twice.
    private var composedFrom: Composed?
    /// The levels `lineTint` judges a drawn line by, and what they were made from: made once a line is asked about.
    private var levels: (from: Composed, levels: LineLevels)?
    private var composedLanding: ReachLanding?
    private var landings = 0

    private var asking: Task<Void, Never>?
    private var reaching: Task<Void, Never>?
    private var turn: ScheduledTask?
    private var resting: ScheduledTask?
    private var releasing: ScheduledTask?
    private var pulsing: ScheduledTask?
    private var settling: ScheduledTask?
    private var following: TopologyFollowing?
    /// The told light (`light`), made with the reach.
    private(set) lazy var toldLight = ToldLight(editor: editor, reach: self)
    /// The one-hop answer of the ask under way, by light, once it is worked out: what a light whose reach failed shows in its place.
    private var oneHopFound: (subject: PartAddress, found: [ReachFound])?
    /// Whether the edges changed while an ask was out: the answer may be older than the edges, so it is asked again once it lands.
    private var changedWhileAsking = false
    /// Whether an ask was due for a shape being let go of: made only if the pointer comes back to it before it goes.
    private var changedWhileLeaving = false

    #if DEBUG
    /// How many times the engine was asked (debug builds): each ask is a one-hop batch and a reach batch.
    public private(set) var asked = 0
    /// How many one-hop queries the asks have batched (debug builds): each light, in each edge view
    /// that can differ, so one for each with no stand-in in the file and two with one.
    public private(set) var requested = 0
    /// How many reach requests the asks batched (debug builds): one a light.
    public private(set) var reachRequested = 0
    /// How many answers were landed (debug builds), each off the main actor.
    public private(set) var landed = 0
    /// How many of them were worked out on the main thread (debug builds): none should be.
    public private(set) var landedOnMain = 0
    /// How many times what shows was worked out into new outlines (debug builds): a drag's every
    /// event, which only moves shapes, works out nothing.
    public private(set) var composed = 0
    #endif

    /// What the reach is of.
    struct Hovered: Equatable {
        var place: PartAddress
        /// The shapes hovered as one, the place's the first; the place's alone otherwise.
        var shapes: [ShapeID]
        /// What it is seen as, where it is a container seen from afar: followed with it.
        var seenAs: [ShapeID] = []
        /// Every shape the reach is from.
        var all: [ShapeID] { shapes + seenAs }

        /// With what it is seen as, where it is a container seen from afar.
        @MainActor func together(in editor: CanvasEditor) -> Hovered {
            guard place.part == nil, shapes.count == 1 else { return self }
            return Hovered(place: place, shapes: shapes, seenAs: editor.shapesSeen(as: place.shape))
        }
    }

    /// A pointer that rests: where on the canvas, or off it (a list's row) on what.
    private struct Resting: Equatable {
        var point: CGPoint?
        var place: PartAddress?

        init(at point: CGPoint?, on place: PartAddress?) {
            self.point = point
            // Over the canvas it is where the pointer is that says it moved, whatever comes and goes under it.
            self.place = point == nil ? place : nil
        }
    }

    /// What the reach is held on, and the keys whose lights it shows.
    struct Held: Equatable {
        var subject: Hovered
        var keys: Modifiers
    }

    private struct Tint: Hashable {
        var light: Int
        var step: Int
        var isRow = false
    }

    private struct Composed: Equatable {
        var landing: Int
        var keys: Modifiers
        var step: Int
        var dims: Bool
        var isHeld: Bool
    }

    init(editor: CanvasEditor, lights: [NeighborLight], settings: ReachSettings) {
        self.editor = editor
        self.lights = lights
        self.settings = settings
        lightKeys = lights.map(\.keys)
        choosing = lights.reduce([]) { $0.union($1.keys) }
        following = editor.topology?.follow { [weak self] change in self?.edgesChanged(change) }
        let (now, held) = watch()
        keys = held
        // A shape hovered as the state is made is its subject, so it rests, dims and is let go of as any is.
        hovered = now
        if let now { begin(now) }
    }

    /// Whether an answer is on its way, a look at the hover or an ask after commits is due: what a test waits out.
    public var isAsking: Bool { asking != nil || reaching != nil || turn != nil || toldLight.isBusy }

    /// Whether the reach for the shape shown has landed.
    public var hasReach: Bool { reach != nil && reach?.subject == showing }

    /// Returns once no answer is on its way.
    public func landed() async {
        while asking != nil || reaching != nil || toldLight.isBusy {
            if let asking { await asking.value }
            if let reaching { await reaching.value }
            await toldLight.landed()
        }
    }

    // MARK: The subject

    private func watch() -> (Hovered?, Modifiers) {
        let (hovered, held) = withObservationTracking { () -> (Hovered?, Modifiers) in
            let onCanvas = editor.hoveredShapes, row = editor.hoveredRow, elsewhere = editor.hoveredElsewhere
            let spot = editor.hoveredSpot, isHeld = editor.isHoverHeld
            let place = row ?? (onCanvas.first ?? elsewhere).map { PartAddress($0) }
            let hovered = place.map { Hovered(place: $0, shapes: row == nil && onCanvas.count > 1 ? onCanvas : [$0.shape]) }
            // The pointer's moves are heard only while one is waited for.
            if typedUnder != nil, typedUnder != Resting(at: editor.observedPointerOverCanvas, on: place) { typedUnder = nil }
            return (spot == nil && !isHeld && typedUnder == nil ? hovered : nil, editor.modifiersHeld.intersection(choosing))
        } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.hoverWillChange() }
        }
        // What a container is seen as goes by the camera: asked outside what is watched, or every pan would be a look.
        return (hovered?.together(in: editor), held)
    }

    private func hoverWillChange() {
        guard turn == nil else { return }
        turn = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self else { return }
            turn = nil
            look()
        }
    }

    private func look() {
        let (pointed, down) = watch()
        let next = held?.subject ?? pointed, now = held.map { shown(holding: $0.keys, down: down) } ?? down
        // What is on its way out goes as it was, whatever keys come up meanwhile.
        let rekeyed = next != nil && now != keys
        if rekeyed { keys = now }
        if next == hovered {
            if rekeyed { restart() }
            return
        }
        hovered = next
        guard let next else {
            // Let go of: what shows stays a moment, then goes.
            resting?.cancel()
            resting = nil
            releasing?.cancel()
            releasing = editor.scheduler.schedule(after: ReachStyle.release + (editor.hoveredSpot == nil ? .zero : ReachStyle.handOver)) { [weak self] in
                self?.releasing = nil
                self?.stop()
            }
            return
        }
        releasing?.cancel()
        releasing = nil
        if next == shownFor {
            // Back on the shape left before it went: as it was, resting again if it hadn't.
            if rekeyed { restart() } else if !rested { rest() }
            if changedWhileLeaving { ask(about: next.place) }
            return
        }
        begin(next)
    }

    /// A look now, not on the turn it may be waiting for.
    private func lookNow() {
        turn?.cancel()
        turn = nil
        look()
    }

    /// Something was typed: what is hovered is let go of, and nothing is hovered where the pointer is until it moves.
    private func typed() {
        let place = editor.hoveredRow ?? (editor.hovered ?? editor.hoveredElsewhere).map { PartAddress($0) }
        typedUnder = Resting(at: editor.pointerOverCanvas, on: place)
        if hovered != nil { hoverWillChange() }
    }

    // MARK: Holding

    /// What shows now, as something to hold: what is hovered, or was a moment ago while its lights are still up.
    func shownNow() -> Hovered? {
        if turn != nil { lookNow() }
        return shownFor
    }

    /// Holds the reach on `next` in the hover's place, as it shows now if it is what is shown, until `letGo`.
    func hold(_ next: Held) {
        guard next != held else { return }
        let before = shownFor, wasElsewhere = isHeldFromElsewhere
        held = next
        changing = nil
        lookNow()
        // The hover's answer was landed with no pills: a new subject is asked about as it begins, the same one is asked about again.
        if shownFor == before, !wasElsewhere, isHeldFromElsewhere { ask(about: next.subject.place) }
        compose()
    }

    /// Lets go of what the reach is held on: what is hovered then has it again, or nothing, and it goes as the pointer leaving would have it.
    func letGo() {
        guard held != nil else { return }
        let before = shownFor, wasElsewhere = isHeldFromElsewhere
        held = nil
        lookNow()
        // Still hovered (its row is, elsewhere): a hover's lights leave the pills out.
        if wasElsewhere, let subject, shownFor == before { ask(about: subject) }
        compose()
    }

    /// Whether the lights with `keys` found anything for what is shown, on any board; nil until an answer says.
    func finds(_ keys: Modifiers) -> Bool? {
        if let reach, hasReach { return reach.found.contains(keys) }
        guard let oneHop, oneHop.subject == showing else { return nil }
        // What one hop finds the reach will too; that it finds nothing is the reach's to say, unless none is coming.
        return oneHop.found.contains(keys) ? true : reaching == nil ? false : nil
    }

    /// The keys whose lights show while it is held with `own`: those down, where some light is shown by just them, and its own otherwise, or
    /// while ⌘ is down too, which makes them another key's.
    private func shown(holding own: Modifiers, down: Modifiers) -> Modifiers {
        lightKeys.contains(down) && !down.isEmpty && !editor.modifiersHeld.contains(.command) ? down : own
    }

    /// A new subject: its hop 1 as soon as it lands, the rest after the rest.
    private func begin(_ next: Hovered) {
        // An answer landed for the same place with other shapes is another's.
        if next.place == showing { (oneHop, reach) = (nil, nil) }
        shownFor = next
        rested = false
        pulseBegun = false
        pulseStep = 0
        pulsing?.cancel()
        pulsing = nil
        rest()
        ask(about: next.place)
    }

    /// Other keys on the same subject: the other pole's hop 1 at once, its pulse after the rest.
    private func restart() {
        rested = false
        pulseBegun = false
        pulseStep = 0
        pulsing?.cancel()
        pulsing = nil
        if subject != nil { rest() }
        compose()
    }

    private func rest() {
        resting?.cancel()
        resting = editor.scheduler.schedule(after: ReachStyle.rest) { [weak self] in
            guard let self else { return }
            resting = nil
            guard subject != nil else { return }
            rested = true
            dims = true
            beginPulse()
            compose()
        }
    }

    // MARK: The pulse

    /// Once rested with the reach landed: a hop at a time, or settled at once with no pulse or less motion.
    private func beginPulse() {
        guard rested, !pulseBegun, hasReach else { return }
        pulseBegun = true
        if !ReachStyle.pulses || settings.reducesMotion() {
            pulseStep = ReachStyle.settledStep
            return
        }
        pulseStep = 0
        stepPulse()
    }

    private func stepPulse() {
        pulsing = editor.scheduler.schedule(after: ReachStyle.pulseStep) { [weak self] in
            guard let self else { return }
            pulsing = nil
            pulseStep += 1
            compose()
            if pulseStep < ReachStyle.settledStep { stepPulse() }
        }
    }

    // MARK: Asking

    private func edgesChanged(_ change: TopologyChange) {
        toldLight.edgesChanged(change)
        guard let shownFor else { return }
        if asking != nil || reaching != nil { changedWhileAsking = true }
        guard !change.touched.isDisjoint(with: shownFor.all) || !change.touched.isDisjoint(with: reach?.matched ?? [])
            || !change.touched.isDisjoint(with: oneHop?.matched ?? []) else { return }
        askSoon()
    }

    /// Asks again once commits have stopped for a moment: one ask for a run of them.
    private func askSoon() {
        settling?.cancel()
        settling = editor.scheduler.schedule(after: ReachStyle.settle) { [weak self] in
            guard let self else { return }
            settling = nil
            guard let showing else { return }
            if subject != nil { return ask(about: showing) }
            // One let go of shows nothing new on its way out (an arrow drawn by keys from under a pointer left there), and one deleted
            // nothing at all.
            if editor.shape(inFile: showing.shape) == nil { stop() } else { changedWhileLeaving = true }
        }
    }

    /// Asks the one hop and the reach of every light for `place`, each in one batch, and lands each
    /// off the main actor. What shows stays until they land.
    private func ask(about place: PartAddress) {
        guard let queries = editor.queries, let topology = editor.topology, !lights.isEmpty else { return stop() }
        asking?.cancel()
        reaching?.cancel()
        changedWhileAsking = false
        changedWhileLeaving = false
        oneHopFound = nil
        let views: [EdgeView] = topology.hasStandIns ? [.resolved, .literal] : [.resolved], starts = starts(of: place)
        var hops: [QueryMatchRequest] = []
        hops.reserveCapacity(lights.count * views.count * starts.count)
        for light in lights {
            let text = light.lit(":scope")
            for start in starts { for view in views { hops.append(QueryMatchRequest(text, steppingFrom: start, edges: view)) } }
        }
        let reaches = lights.map {
            QueryReachRequest(step: $0.query(":scope"), between: $0.between?(":scope"), starts: starts,
                              strength: { hop, share in ReachStyle.strength(hop: hop, share: ReachStyle.counted(share, from: place)) })
        }
        #if DEBUG
        asked += 1
        requested += hops.count
        reachRequested += reaches.count
        #endif
        let count = views.count * starts.count, keys = lightKeys, others = shownFor?.all.dropFirst() ?? [], seenAs = shownFor?.seenAs ?? []
        let joined = place.part == nil ? joined(by: starts, topology) : []
        // Neither task holds the state across an `await`: each takes it again (`self?`) when it resumes, so a window closed
        // while an answer is on its way lets the editor and its services go, and what resumes finds nothing to land on.
        asking = Task { [weak self, queries] in
            let answers = await queries.matches(hops)
            guard !Task.isCancelled else { return }
            let found = keys.indices.map { Self.merged(answers[$0 * count ..< ($0 + 1) * count]) }
            guard let ground = self?.answered(oneHop: found, for: place) else { return }
            let landing = await Self.land(found, keys: keys, subject: place, with: others, seenAs: seenAs, joining: joined, on: ground)
            guard !Task.isCancelled else { return }
            self?.tookOneHop(landing)
        }
        reaching = Task { [weak self, queries] in
            let answers = await queries.reaches(reaches)
            guard !Task.isCancelled else { return }
            var found = answers.map { answer -> ReachFound? in
                guard case .success(let reach) = answer else { return nil }
                return ReachFound(reach, from: place)
            }
            // A reach that failed (too slow, a refusal) shows what the one hop did: every light's when all failed (and no pulse), a
            // failed light's alone otherwise.
            if found.contains(where: { $0 == nil }) {
                if let asking = self?.asking { await asking.value }
                guard !Task.isCancelled else { return }
                let failed = found.indices.filter { found[$0] == nil }
                if failed.count == found.count {
                    self?.reachFailed()
                    return
                }
                if let hop = self?.oneHopFound, hop.subject == place {
                    for index in failed { found[index] = hop.found[index] }
                }
            }
            guard let ground = self?.ground else { return }
            let landing = await Self.land(found, keys: keys, subject: place, with: others, seenAs: seenAs, joining: joined, on: ground)
            guard !Task.isCancelled else { return }
            self?.tookReach(landing)
        }
    }

    /// The shapes at the ends of the arrows among `starts`, as they're drawn (a pill, not what it stands for), with all a container
    /// of them holds on the board shown: the dim leaves them as they are while the arrow is pointed at, whichever end is lit.
    private func joined(by starts: [PartAddress], _ topology: TopologyIndex) -> [ShapeID] {
        var ends = starts.flatMap { start in
            topology.edges(carriedBy: start.shape, view: .literal).filter(\.isConnection).flatMap { [$0.source, $0.target] }
        }
        var joined: [ShapeID] = []
        while let id = ends.popLast() {
            joined.append(id)
            if editor.document[id] != nil { ends += topology.children(of: id).filter { editor.document[$0] != nil } }
        }
        return joined
    }

    /// What is followed from `place`: itself, and what is hovered with it; and, for a line drawn for several connections (a closed
    /// group's), each of them.
    private func starts(of place: PartAddress) -> [PartAddress] {
        guard place.part == nil else { return [place] }
        let shapes = shownFor?.all ?? [place.shape]
        guard editor.hasHiddenShapes, case let known = Set(shapes) else { return shapes.map { PartAddress($0) } }
        let drawn = editor.shapesDrawnByOthers.filter { known.contains($0.value) && !known.contains($0.key) }.keys.sorted { $0.description < $1.description }
        return (shapes + drawn).map { PartAddress($0) }
    }

    /// What a landing reads: the file, the board shown, the shapes there drawn as part of another, each with that one, and, held from
    /// another board, what stands for what. Values, taken on the main actor.
    typealias Ground = (file: CanvasFile, board: BoardID, drawnBy: [ShapeID: ShapeID], standIns: TopologySnapshot?)
    private var ground: Ground { (editor.file, editor.board, editor.shapesDrawnByOthers, isHeldFromElsewhere ? editor.topology?.snapshot() : nil) }

    /// Whether what it is held on is on another board than the one shown: what stands for it, and for what it lights, is lit here.
    private var isHeldFromElsewhere: Bool {
        guard let held, editor.topology?.hasStandIns == true else { return false }
        return editor.file.board(containing: held.subject.place.shape) != editor.board
    }

    /// The one-hop answer is in: kept, so a light whose reach fails can show it, and the file to land it on.
    private func answered(oneHop found: [ReachFound], for place: PartAddress) -> Ground {
        oneHopFound = (place, found)
        return ground
    }

    private func tookOneHop(_ landing: ReachLanding) {
        asking = nil
        oneHop = landing
        took(landing)
        askAgainIfEdgesChanged()
        if held != nil { heldAnswered?() }
    }

    private func tookReach(_ landing: ReachLanding) {
        reaching = nil
        reach = landing
        took(landing)
        beginPulse()
        compose()
        askAgainIfEdgesChanged()
        if held != nil { heldAnswered?() }
    }

    /// Every light's reach failed: the one hop stays, and no pulse runs.
    private func reachFailed() {
        reaching = nil
        // An older reach of the shape shown is older than the edges now: it goes, and the one hop shows.
        if reach != nil {
            reach = nil
            composedFrom = nil
            compose()
        }
        askAgainIfEdgesChanged()
        if held != nil { heldAnswered?() }
    }

    /// Once both answers are in: if the edges changed while they were out, they may be older than the edges, so ask again soon.
    private func askAgainIfEdgesChanged() {
        guard changedWhileAsking, asking == nil, reaching == nil else { return }
        changedWhileAsking = false
        askSoon()
    }

    private func took(_ landing: ReachLanding) {
        landings += 1
        #if DEBUG
        landed += 1
        if landing.madeOnMainThread { landedOnMain += 1 }
        #endif
        compose()
    }

    /// What a light matched in its views: each shape once, the first view's first, and each row come in at.
    private static func merged<Refusal: Error>(_ answers: ArraySlice<Result<QueryMatches, Refusal>>) -> ReachFound {
        // One set for them all, made once a second answer differs: a frame hovered from afar asks from every shape in it.
        var ids: [ShapeID] = [], seen: Set<ShapeID> = [], parts: Set<PartAddress> = []
        for case .success(let answer) in answers where !answer.ids.isEmpty {
            parts.formUnion(answer.parts)
            if ids.isEmpty {
                ids = answer.ids
            } else if answer.ids != ids {
                if seen.isEmpty { seen = Set(ids) }
                ids += answer.ids.filter { seen.insert($0).inserted }
            }
        }
        return ReachFound(oneHop: ids, parts: Array(parts))
    }

    @concurrent
    nonisolated static func land(_ found: [ReachFound?], keys: [Modifiers], subject: PartAddress, with others: ArraySlice<ShapeID>,
                                         seenAs: [ShapeID], joining joined: [ShapeID] = [], on ground: Ground,
                                         keepsHops: Bool = false) async -> ReachLanding {
        ReachLanding.land(found, keys: keys, subject: subject, with: others, file: ground.file, board: ground.board, drawnBy: ground.drawnBy,
                          standIns: ground.standIns, seenAs: seenAs, joining: joined, keepsHops: keepsHops)
    }

    // MARK: What shows

    /// What the canvas draws for what is shown, from the best answer landed for it: its reach once
    /// rested at the pulse's step, else hop 1; the dim while the board dims.
    private func compose() {
        guard showing != nil else { return }
        let whole = hasReach ? reach : nil, hop = oneHop?.subject == showing ? oneHop : nil
        // Rested, the reach at the pulse's step; before, hop 1 of whichever answer landed.
        let (landing, step) = rested && whole != nil ? (whole, pulseStep) : (hop ?? whole, 0)
        guard let landing else { return }
        let from = Composed(landing: landings, keys: keys, step: step, dims: dims, isHeld: held != nil)
        guard from != composedFrom else { return }
        composedFrom = from
        composedLanding = landing
        #if DEBUG
        composed += 1
        #endif
        let lit = landing.shown[keys]
        let tinted = tinted(lit, step: step)
        // A shape that reaches nothing leaves the board as it is: there is nothing to pick out but its own pills, where it is held elsewhere.
        var dim: Dimming?
        if dims, !tinted.isEmpty || !landing.subjectPills.isEmpty {
            dim = Dimming(focus: lit?.focus[step] ?? landing.subjectFocus)
        }
        let pinned = held.map { rings(of: $0.subject, in: landing) } ?? []
        // What is hovered then isn't what the lights are of, wherever that is.
        show(Outlines(tinted: tinted + pinned, outlinesSubject: held != nil, dim: dim))
    }

    /// The rings and marked rows of what some lights light, at a step of the pulse: a hover's, a pin's and a told light's.
    func tinted(_ lit: ReachLanding.Shown?, step: Int) -> [TintedOutlines] {
        var tinted: [TintedOutlines] = []
        let last = ReachLanding.lastTier(atStep: step)
        for group in lit?.groups ?? [] where group.tier <= last {
            let width = ReachStyle.width(ReachStyle.strength(ofStep: group.step))
            if !group.shapes.isEmpty {
                tinted.append(TintedOutlines(color: color(Tint(light: group.light, step: group.step)), shapes: group.shapes, ring: group.ring, width: width))
            }
            if !group.parts.isEmpty {
                tinted.append(TintedOutlines(color: color(Tint(light: group.light, step: group.step, isRow: true)), shapes: [], parts: group.parts))
            }
        }
        return tinted
    }

    /// What the reach is held on, ringed where it is drawn on the board shown (the card that holds it, for one on a board under it, and
    /// each pill for it), and the row of it marked, in a mirror of its shape too: last, so the minimap has it over what is lit.
    private func rings(of subject: Hovered, in landing: ReachLanding) -> [TintedOutlines] {
        let drawn = landing.subjectsDrawn.prefix(subject.shapes.count).filter { editor.document[$0] != nil }, ringed = drawn + landing.subjectPills
        guard !ringed.isEmpty else { return [] }
        var rings = [TintedOutlines(color: ReachStyle.pinned, shapes: ringed, width: ReachStyle.width(1))]
        if let row = subject.place.part {
            let on = (drawn == [subject.place.shape] ? drawn : []) + landing.subjectPills
            if !on.isEmpty { rings.append(TintedOutlines(color: ReachStyle.pinned, shapes: [], parts: on.map { PartAddress($0, part: row) })) }
        }
        return rings
    }

    private func color(_ tint: Tint) -> NSColor {
        if let made = colors[tint] { return made }
        let light = lights[tint.light].color
        let made = tint.isRow ? ReachStyle.rowColor(light, step: tint.step) : ReachStyle.color(light, step: tint.step)
        colors[tint] = made
        return made
    }

    /// What a line a plugin draws is lit in, by what shows now (`CanvasEditor.lineTint`): the told light's where that shows.
    func lineTint(from source: ShapeID, at sourceParts: [PartID], to target: ShapeID, at targetParts: [PartID]) -> NSColor? {
        let now = outlines
        guard !now.tinted.isEmpty else { return nil }
        let judged: LineLevels
        if now.tinted == shown.tinted, let composedFrom, let composedLanding {
            if levels?.from != composedFrom {
                levels = (composedFrom, LineLevels(composedLanding, keys: composedFrom.keys, step: composedFrom.step, lights: lights))
            }
            judged = levels!.levels
        } else if let told = toldLight.levels(by: lights) {
            judged = told
        } else {
            return nil
        }
        return judged.lit(from: source, at: sourceParts, to: target, at: targetParts).map { color(Tint(light: $0.light, step: $0.step)) }
    }

    private func show(_ next: Outlines) {
        guard next != shown else { return }
        shown = next
        editor.setNeedsDisplay()
    }

    /// Lets go of everything, what it is held on too: nothing shows until a shape is hovered again.
    func stop() {
        for task in [asking, reaching] { task?.cancel() }
        for task in [resting, releasing, pulsing, settling] { task?.cancel() }
        asking = nil
        reaching = nil
        resting = nil
        releasing = nil
        pulsing = nil
        settling = nil
        held = nil
        changing = nil
        shownFor = nil
        oneHop = nil
        oneHopFound = nil
        changedWhileAsking = false
        changedWhileLeaving = false
        reach = nil
        rested = false
        dims = false
        pulseBegun = false
        pulseStep = 0
        composedFrom = nil
        if shown != Outlines() { show(Outlines()) }
    }

    /// What the core draws. With no told light, the pointer's and the pin's (`ownOutlines`). With one, it, but for a hover that
    /// lights something; none while something else is the only light.
    var outlines: Outlines {
        guard toldLight.covers else { return ownOutlines }
        if editor.isHoverHeld { return Outlines() }
        if held == nil, editor.session == nil, !shown.tinted.isEmpty { return shown }
        return toldLight.shown
    }

    /// Whether a told light has the canvas, as a pin has: the numbers don't take its place.
    var isToldShowing: Bool { toldLight.covers }

    /// The pointer's and the pin's: none while a session runs (a drag). Held, all of it through a press, a marquee and a pan, and all but the dim
    /// while the board is changed by hand (a drag's shapes and what they are dropped on, a shape edited); none while something else is the
    /// only light.
    private var ownOutlines: Outlines {
        guard held != nil else { return editor.session == nil ? shown : Outlines() }
        if editor.isHoverHeld { return Outlines() }
        let isChanging = editor.editingShapeID != nil || changing.map { $0 === editor.session } == true
        guard isChanging else { return shown }
        var undimmed = shown
        undimmed.dim = nil
        return undimmed
    }

    // MARK: Commits

    /// Whether a commit calls for the reach again: it names the shape other than by moving it, adds a
    /// shape, names a shape matched or drawn as a card, reaches another board or replaces the document.
    func needsAnswer(_ changes: ChangeSet, about shapes: [ShapeID], after landings: [ReachLanding]) -> Bool {
        if changes.replacedDocument || !changes.boardsReached.isEmpty || !changes.added.isEmpty { return true }
        if shapes.contains(where: { changes.elsewhere.contains($0) || (changes.changed.contains($0) && !changes.moved.contains($0)) }) { return true }
        for landing in landings {
            if names(changes, in: landing.matched) || names(changes, in: landing.cards) { return true }
        }
        return false
    }

    private func names(_ changes: ChangeSet, in shapes: Set<ShapeID>) -> Bool {
        !changes.removed.isDisjoint(with: shapes) || !changes.elsewhere.isDisjoint(with: shapes)
            || !changes.changed.intersection(shapes).isSubset(of: changes.moved)
    }

}

extension ReachState: EditorService {
    /// A commit may call for a new answer (`needsAnswer`): asked again once commits have stopped, so a
    /// run of them is one ask. It works out nothing itself; what shows is worked out when the answer
    /// lands. Any other commit, a drag's every event and a keystroke in a note among them, costs a look
    /// at its change set. One made while a person types is what they typed (`typed`).
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if held != nil { changing = editor.session }
        if editor.isTyping, editor.session == nil, !changes.byAgent, !changes.byItself, !changes.restoredStep { typed() }
        toldLight.documentDidChange(changes)
        guard let shownFor, needsAnswer(changes, about: shownFor.all, after: [oneHop, reach].compactMap { $0 }) else { return }
        askSoon()
    }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        toldLight.documentDidSettle(changes)
    }

    /// The lines of shapes it found are drawn otherwise, with no commit (a fold opened under the pointer: a line for several is each
    /// one's again): asked again as for a commit, so what is lit is what is drawn.
    public func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        toldLight.shapesDidChangeLayout(ids)
        guard showing != nil, !ids.isDisjoint(with: reach?.matched ?? oneHop?.matched ?? []) else { return }
        askSoon()
    }

    /// Another board: what was lit was for the board left. The hover is let go of with the switch, and
    /// the look it brings finds nothing. Keeps nothing per board, so the switch's change set is never
    /// worked out. What it is held on it keeps, its lights to be asked for where they are drawn here (`boardDidSettle`): nothing new was
    /// asked about, so they come in whole.
    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        let kept = held
        hovered = nil
        stop()
        toldLight.boardDidChange()
        guard let kept, editor.shape(inFile: kept.subject.place.shape) != nil else { return }
        held = kept
        (hovered, shownFor) = (kept.subject, kept.subject)
        keys = kept.keys
        (rested, dims, pulseBegun, pulseStep) = (true, true, true, ReachStyle.settledStep)
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if let held { ask(about: held.subject.place) }
        toldLight.boardDidSettle()
    }
}

extension ReachLanding {
    /// The dim's focus with nothing lit: what is hovered, as it's drawn on the board shown, or stood for there.
    var subjectFocus: [ShapeID: CGFloat] { Dictionary((subjectsDrawn + subjectPills + seenPills + joinedDrawn).map { ($0, 1) }, uniquingKeysWith: { first, _ in first }) }
}
