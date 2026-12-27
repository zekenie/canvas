import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors
import Palette
import Selection

/// The highlights of one editor (`editor.highlights`): what an agent points out to the person for a moment.
///
/// **One at a time.** A new one takes over from the one that is on, which goes as the view leaves it; asked for in a row, each is seen for
/// `HighlightsStyle.seen` before the next (`show`), so naming three things one after another leads the person through them.
///
/// **The view** moves only when it has to (`ViewLanding`), and never under the person's hands: while they type or drag, it stays where it is,
/// and a label at its edge leads there (`labels`), by a click or a key (`go`). On another board, that board is shown, at the thing at once.
/// Back returns to where a run of highlights began. A window nobody can see waits: what was asked last plays when they look.
///
/// **It goes** with the person's next click on the board, their next edit, Escape, the next highlight, or once it has been on screen for
/// `HighlightsStyle.stays`: whatever they do, what waits its turn is dropped too. What was under way as it came (a drag, a text being typed)
/// is no answer to it. Scrolling, zooming and going to another board keep it.
///
/// It is nobody's selection, writes nothing in the file and is no undo step. Everything drawn of it is a function of the time
/// (`HighlightScene`), asked for every `HighlightsStyle.frame` while something of it moves and not once more when it is still.
@MainActor
public final class HighlightState {
    unowned let editor: CanvasEditor
    private let settings: HighlightSettings
    /// Those drawn now: the last is the one that is on, unless it is going too; those before it are on their way out.
    private(set) var showing: [ShownHighlight] = []
    private var waiting: [(highlight: Highlight, asked: Duration)] = []

    /// What the person was doing as the one that is on came: its end is no answer to it.
    private var underWay: (editing: ShapeID?, session: ObjectIdentifier?)
    /// Where a run of highlights began, for Back, and where the last of them left the view: a person who moved it since ends the run.
    var run: (start: NavigationStart?, board: BoardID, camera: Camera)?
    var standIns = HighlightStandIns()

    private var frame: ScheduledTask?
    private var turn: ScheduledTask?
    private var ending: ScheduledTask?
    private var coming: ScheduledTask?
    /// How long it still stays, and since when that counts; nil while the window can't be seen.
    private var staying: (left: Duration, since: Duration?) = (HighlightsStyle.stays, nil)
    private var kept: (key: FrameKey, scenes: [HighlightScene])?
    private var made = 0
    private var wasDark = false

    init(editor: CanvasEditor, settings: HighlightSettings) {
        self.editor = editor
        self.settings = settings
    }

    /// What is on; nil when nothing is.
    public var current: Highlight? { on?.highlight }

    /// The one that is on: not one on its way out.
    var on: ShownHighlight? { showing.last.flatMap { $0.leaves == nil ? $0 : nil } }

    // MARK: Showing

    /// What the person sees of a highlight as it is asked for.
    public enum Outcome: Sendable, Equatable {
        /// The view is on its way there.
        case moves
        /// It was in view.
        case stays
        /// They are typing or dragging, so the view stays; a label at its edge leads there.
        case labelled
        /// This many are seen before it.
        case inTurn(Int)
        /// Their window can't be seen: it plays when they look.
        case whenSeen
    }

    /// Points something out: now, or once the one that is on has been seen.
    @discardableResult
    public func show(_ highlight: Highlight) -> Outcome {
        let now = editor.scheduler.now
        waiting.removeAll { now - $0.asked > HighlightsStyle.stale }
        waiting.append((highlight, now))
        guard editor.isOnScreen else { return .whenSeen }
        if let seen, now < seen {
            takeTurns()
            return .inTurn(waiting.count)
        }
        return next() ?? .stays
    }

    /// Takes down what is on and what waits; what was on, nil for nothing.
    @discardableResult
    public func dismiss() -> Highlight? {
        let was = current ?? waiting.first?.highlight
        waiting = []
        run = nil
        turn?.cancel()
        turn = nil
        leave()
        return was
    }

    /// Begins the first of those that wait which is still there.
    @discardableResult
    private func next() -> Outcome? {
        while !waiting.isEmpty {
            let highlight = waiting.removeFirst().highlight
            guard let outcome = begin(highlight) else { continue }
            takeTurns()
            return outcome
        }
        return nil
    }

    /// When the one that is on will have been seen: the view at rest, and all of it there for a moment.
    private var seen: Duration? {
        guard let on, let scene = lastScenes.last else { return nil }
        return on.arrives + .milliseconds(on.look.reads(scene)) + HighlightsStyle.seen
    }

    /// The next of those that wait begins once the one that is on has been seen.
    private func takeTurns() {
        turn?.cancel()
        turn = nil
        guard !waiting.isEmpty, editor.isOnScreen else { return }
        let left = seen.map { $0 - editor.scheduler.now } ?? .zero
        turn = editor.scheduler.schedule(after: max(left, .zero)) { [weak self] in
            self?.turn = nil
            self?.next()
        }
    }

    private func begin(_ highlight: Highlight) -> Outcome? {
        guard let first = highlight.targets.first(where: { editor.file.record($0.shape) != nil }),
              let board = editor.file.board(containing: first.shape) else { return nil }
        leave()
        let isLater = run.map { $0.board == editor.board && $0.camera == editor.cameraTarget } ?? false
        let start = isLater ? run?.start : editor.navigationStart
        let shown = ShownHighlight(highlight, began: editor.scheduler.now, from: board == editor.board ? editor.camera : nil)
        underWay = (editor.editingShapeID, editor.session.map(ObjectIdentifier.init))
        standIns = HighlightStandIns()
        // What it takes over it takes from where the person sees it, before the view goes.
        let places = places(of: highlight).map(\.drawn)
        for scene in lastScenes { shown.look.follow(scene, at: places) }
        let outcome = bring(shown, on: board, isLater: isLater, start: start)
        run = (start, editor.board, editor.cameraTarget)
        showing.append(shown)
        editor.announce(HighlightWords.said(highlight, in: editor))
        stay()
        tick()
        editor.canvasButtonsDidChange()
        return outcome
    }

    /// The one that is on begins to go.
    private func leave() {
        guard let on else { return }
        on.leaves = editor.scheduler.now
        if on.isLit { editor.reach?.darken() }
        ending?.cancel()
        ending = nil
        tick()
        editor.canvasButtonsDidChange()
    }

    // MARK: The view

    /// Whether the person's hands are on the board: the view doesn't move under them.
    private var isBusy: Bool { editor.isTyping || editor.session != nil || editor.undoHistory.isPressHeld }

    /// Brings the view to what is pointed at, if it isn't comfortably in it.
    private func bring(_ shown: ShownHighlight, on board: BoardID, isLater: Bool, start: NavigationStart?) -> Outcome {
        if board != editor.board {
            guard !isBusy, editor.canShow(board) else {
                shown.wasSeen = false
                return .labelled
            }
            navigating(from: start) {
                guard editor.showBoard(board) else { return }
                if let camera = landing(shown.highlight).camera() { editor.camera = camera }
            }
            return .moves
        }
        guard let camera = landing(shown.highlight, isLater: isLater).camera() else { return .stays }
        guard !isBusy else {
            shown.wasSeen = places(of: shown.highlight).contains { $0.drawn?.isInView == true }
            return shown.wasSeen ? .stays : .labelled
        }
        move(shown, to: camera, from: start)
        return .moves
    }

    /// Where the view comes to rest for a highlight on the board shown: for all of it and what is one step from it, or `first` before the rest.
    func landing(_ highlight: Highlight, first: HighlightTarget? = nil, isLater: Bool = false) -> ViewLanding {
        var targets = highlight.targets
        if let first { targets = [first] + targets.filter { $0 != first } }
        let things = targets.compactMap { place(of: $0, in: highlight)?.thing }
        // What is on a board that a card here holds is where the card is.
        let near = [highlight.reach?.down, highlight.reach?.up].compactMap { $0 }.flatMap { $0.shapes.filter { $0.value <= 1 }.keys }
            .compactMap { editor.file.shape(on: editor.board, holding: $0) }
        return landing(on: things, with: near, isLater: isLater)
    }

    /// The same for some things on it, the first of them first, and the shapes that go `with` them.
    func landing(on things: [CGRect], with shapes: [ShapeID], isLater: Bool = false) -> ViewLanding {
        let bounds = (things + [editor.shapeContext.bounds(of: Set(shapes))].compactMap { $0 }).reduce(CGRect.null) { $0.union($1) }
        return ViewLanding(from: editor.cameraTarget, clear: editor.clearView, targets: things, bounds: bounds, isLater: isLater)
    }

    /// Sends the view there, and says when it arrives.
    func move(_ shown: ShownHighlight, to camera: Camera, from start: NavigationStart?) {
        let from = editor.camera, size = editor.viewportSize, now = editor.scheduler.now
        guard from.zoom > 0, size.width > 0, size.height > 0 else { return }
        if settings.reducesMotion() {
            let picture = editor.pictureOfView()
            navigating(from: start) { editor.camera = camera }
            guard let picture else { return }
            shown.travel = ViewTravel(to: camera, began: now, duration: HighlightsStyle.dissolves, seam: ViewSeam(picture: picture, size: size, way: nil))
        } else {
            let way = ViewWay(from: from, to: camera, view: size, dots: CanvasEditor.dotSpacing)
            var travel = ViewTravel(to: camera, began: now, duration: way.duration)
            var along: @MainActor (CGFloat) -> Camera = way.camera, seen: (@MainActor (CGFloat) -> Camera)?
            if case .folds = way.kind {
                if let picture = editor.pictureOfView() {
                    travel.seam = ViewSeam(picture: picture, size: size, way: way)
                    seen = way.seen
                } else {
                    // With nothing to show of the view left (a test's editor, which no view draws), it goes all the way.
                    along = way.seen
                }
            }
            navigating(from: start) { editor.animateCamera(to: camera, duration: .milliseconds(way.duration), along: along, seen: seen) }
            shown.travel = travel
        }
        shown.arrives = shown.travel?.ends ?? now
    }

    /// Going somewhere, as one step back to `start`.
    func navigating(from start: NavigationStart?, _ body: () -> Void) {
        if let start { editor.navigate(from: start, body) } else { body() }
    }

    // MARK: Time

    /// Starts its time on screen again, from when the view is at rest.
    func stay() {
        staying = (HighlightsStyle.stays, nil)
        count()
    }

    /// Counts its time on screen, or stops: it stays as long as it could be seen for.
    private func count() {
        ending?.cancel()
        ending = nil
        let now = editor.scheduler.now
        if let since = staying.since { staying = (staying.left - max(now - since, .zero), nil) }
        guard let on, editor.isOnScreen else { return }
        let from = max(on.arrives, now)
        staying.since = from
        ending = editor.scheduler.schedule(after: from + staying.left - now) { [weak self] in
            self?.ending = nil
            self?.leave()
        }
    }

    /// A frame of it: what has gone is let go of, and the next asked for while something moves.
    func tick() {
        frame?.cancel()
        frame = nil
        kept = nil
        let now = editor.scheduler.now
        for shown in showing {
            guard let travel = shown.travel else { continue }
            if now >= travel.ends {
                shown.travel = nil
            } else if editor.cameraTarget != travel.to {
                // The person took the view before it got there: it plays from now, wherever that is.
                shown.travel = nil
                shown.arrives = min(shown.arrives, now)
            }
        }
        showing.removeAll { $0.isGone(at: now) }
        editor.setNeedsDisplay()
        var moves = showing.contains { $0.leaves != nil || $0.travel != nil }
        if let on, let scene = lastScenes.last {
            // What it leads to is lit once they see what that is.
            if let reach = on.highlight.reach, on.wasSeen {
                if scene.clock.since >= on.look.lights(scene) { light(reach, for: on) } else { moves = true }
                moves = moves || !on.elsewhere.isEmpty && scene.clock.since < on.look.lights(scene) + HighlightsStyle.labelAppears
            }
            moves = moves || scene.clock.since < on.look.settles(scene)
        }
        guard moves else {
            editor.canvasButtonsDidChange()
            return
        }
        frame = editor.scheduler.schedule(after: HighlightsStyle.frame) { [weak self] in self?.tick() }
    }

    private func light(_ reach: ToldReach, for shown: ShownHighlight) {
        guard !shown.isLit else { return }
        shown.isLit = true
        editor.reach?.light(reach) { [weak self, weak shown] elsewhere in
            shown?.leads(elsewhere)
            self?.tick()
        }
    }

    // MARK: What is drawn

    /// Whether anything is, what is on its way out included.
    var isShowing: Bool { !showing.isEmpty }

    private struct FrameKey: Equatable {
        let board: BoardID
        let camera: Camera
        let revision: Int
        let layout: Int
        let isDark: Bool
    }

    /// Those drawn now, each as it stands at this moment: worked out once between two frames, unless the view or the board changed.
    func scenes(isDark: Bool = NSAppearance.currentDrawing().isDark) -> [HighlightScene] {
        guard !showing.isEmpty else { return [] }
        let key = FrameKey(board: editor.board, camera: editor.camera, revision: editor.revision, layout: editor.layoutRevision, isDark: isDark)
        if let kept, kept.key == key { return kept.scenes }
        wasDark = isDark
        let now = editor.scheduler.now, isReduced = settings.reducesMotion()
        let scenes = showing.map { shown in
            made += 1
            let places = places(of: shown.highlight).map(\.drawn)
            if shown === on { comeUpon(shown, at: places) }
            return HighlightScene(id: made, editor: editor, shown: shown, clock: shown.clock(at: now, isReduced: isReduced), places: places, isDark: isDark)
        }
        kept = (key, scenes)
        return scenes
    }

    /// One they were too busy to be brought to plays, and lights what it leads to, as they come upon it themselves: the thing itself, not
    /// what stands for it on another board.
    private func comeUpon(_ shown: ShownHighlight, at places: [HighlightPlace?]) {
        guard !shown.wasSeen, editor.isOnScreen,
              zip(shown.highlight.targets, places).contains(where: { target, place in place?.shape == target.shape && place?.isInView == true }) else { return }
        shown.wasSeen = true
        shown.start(at: editor.scheduler.now, from: nil)
        // This may be asked in the middle of a frame.
        coming = editor.scheduler.schedule(after: .zero) { [weak self, weak shown] in
            self?.coming = nil
            guard let self, let shown, shown === on else { return }
            stay()
            tick()
            takeTurns()
            editor.canvasButtonsDidChange()
        }
    }

    /// The same in the appearance last drawn in, for what is asked outside a drawing.
    var lastScenes: [HighlightScene] { scenes(isDark: wasDark) }

    /// Where a target is on the board shown.
    enum Place {
        case drawn(HighlightPlace)
        /// Where one before it already is: several arrows in one line, or two things on a board one card holds.
        case again
        case elsewhere

        var drawn: HighlightPlace? { if case .drawn(let place) = self { place } else { nil } }
        var isElsewhere: Bool { if case .elsewhere = self { true } else { false } }
    }

    func places(of highlight: Highlight) -> [Place] {
        var seen: Set<HighlightTarget> = []
        return highlight.targets.map { target in
            let standIn = standIns.standIn(for: target, of: highlight.targets, in: editor)
            guard let place = editor.place(of: target, standIn: standIn) else { return .elsewhere }
            return seen.insert(HighlightTarget(place.shape, (standIn ?? target).part)).inserted ? .drawn(place) : .again
        }
    }

    func place(of target: HighlightTarget, in highlight: Highlight) -> HighlightPlace? {
        editor.place(of: target, standIn: standIns.standIn(for: target, of: highlight.targets, in: editor))
    }
}

extension HighlightState: EditorService {
    /// The person did something on the board: it was seen, and what waited is no longer wanted.
    private func personActed() {
        if on != nil || !waiting.isEmpty { dismiss() }
    }

    /// A press on one of its own labels goes there.
    public func boardWasPressed(in editor: CanvasEditor) {
        if editor.pressedButton?.base is HighlightButton { return }
        personActed()
    }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !showing.isEmpty || !waiting.isEmpty else { return }
        kept = nil
        standIns.settle(in: editor)
        if let on, !on.highlight.targets.contains(where: { editor.file.record($0.shape) != nil }) { leave() }
        guard !changes.byAgent, !changes.byItself, !changes.replacedDocument else { return }
        // A text they were typing, or a drag they were at, as it came goes on.
        if let editing = underWay.editing, editor.editingShapeID == editing { return }
        if let session = underWay.session, editor.session.map(ObjectIdentifier.init) == session { return }
        personActed()
    }

    /// Escape takes it down before it goes out of what is selected, unless it has a press or a text to end.
    public func cancelWasPressed(in editor: CanvasEditor) -> Bool {
        guard on != nil || !waiting.isEmpty, editor.session == nil, editor.editingShapeID == nil, !editor.undoHistory.isPressHeld else { return false }
        dismiss()
        return true
    }

    public func onScreenDidChange(in editor: CanvasEditor) {
        count()
        // Off it, the turn of the next is let go of too: it waits for them to look.
        if on == nil, editor.isOnScreen { next() } else { takeTurns() }
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        guard !showing.isEmpty else { return }
        // What it leads to is lit on this one next, and then said to be elsewhere from here.
        for shown in showing { (shown.wordsSpot, shown.elsewhere) = (nil, []) }
        tick()
        editor.canvasButtonsDidChange()
    }
}

/// What highlights read of their surroundings: the system's, unless a test says.
@MainActor
public final class HighlightSettings {
    public static let app = HighlightSettings()

    /// Whether the system asks for less motion.
    public var reducesMotion: @MainActor () -> Bool

    public init(reducesMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.reducesMotion = reducesMotion
    }
}

extension CanvasEditor {
    /// What is pointed out to the person now; nil without `HighlightsPlugin`.
    public var highlights: HighlightState? { service(HighlightState.self) }
}
