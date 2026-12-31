import Adornments
import AppKit
import Canvas
import Formulas
import Geometry
import Palette

// What is lit, as the canvas, the values and the overlays have it: worked out from a look's reach when it lands, and faded between.

/// Something lit, and how much of it shows while it comes or goes.
struct Showing<Content: Equatable>: Equatable {
    var content: Content
    var alpha: CGFloat = 1
}

/// What a look's reach comes to on the board shown: the shapes the dim keeps, the arrows and outlines drawn, the values lit and the
/// titles read. With nothing in it the board is as it is.
struct Shown: Equatable {
    /// The shapes the dim keeps, and how strongly: shapes at their strength, arrows no fainter than `FacesStyle.arrowFloor`.
    var focus: [ShapeID: CGFloat] = [:]
    /// How strongly the rest of the board is drawn: 1 is as it is, 0 as quiet as the dim makes it.
    var rest: CGFloat = 1
    var arrows: [ShapeID: Showing<FormulaReach.Arrow>] = [:]
    /// Shapes with nothing to give that no arrow led to: their outline dashed.
    var apart: [ShapeID: Showing<Bool>] = [:]
    /// The shapes whose titles were read, and how strongly.
    var titles: [ShapeID: Showing<CGFloat>] = [:]
    var marks: [FormulaCell: FormulaMark] = [:]

    /// What shows `progress` of the way to another, 0 to 1: every strength between where it was and where it goes. The values are
    /// lit as they will be, and a left-out arrow is dashed as it comes and whole as it goes, since its dashes stand in for its line.
    func fading(to next: Shown, _ progress: CGFloat) -> Shown {
        func between(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * progress }
        func fading<Content>(_ from: [ShapeID: Showing<Content>], _ to: [ShapeID: Showing<Content>],
                             _ content: (Content, Content) -> Content = { $1 }) -> [ShapeID: Showing<Content>] {
            var faded = to
            for (id, coming) in to {
                let was = from[id]
                faded[id] = Showing(content: was.map { content($0.content, coming.content) } ?? coming.content, alpha: between(was?.alpha ?? 0, coming.alpha))
            }
            for (id, going) in from where to[id] == nil { faded[id] = Showing(content: going.content, alpha: between(going.alpha, 0)) }
            return faded
        }
        var now = next
        now.rest = between(rest, next.rest)
        for (id, strength) in next.focus { now.focus[id] = between(focus[id] ?? rest, strength) }
        for (id, strength) in focus where next.focus[id] == nil { now.focus[id] = between(strength, next.rest) }
        now.arrows = fading(arrows, next.arrows) { was, coming in
            guard was.isLeftOut == coming.isLeftOut, was.isLoop == coming.isLoop else { return coming }
            return FormulaReach.Arrow(strength: between(was.strength, coming.strength), isLeftOut: coming.isLeftOut, isLoop: coming.isLoop)
        }
        for (id, arrow) in now.arrows where arrow.content.isLeftOut { now.arrows[id] = next.arrows[id] }
        now.apart = fading(apart, next.apart)
        now.titles = fading(titles, next.titles, between)
        return now
    }
}

/// What is lit coming or going: from what showed to what will, over `FacesStyle.fade`.
struct Fade {
    let from: Shown
    let start: Duration
}

/// The pill and the counts, kept while nothing they were worked out from changes.
struct Kept {
    struct Key: Equatable {
        let revision: Int
        let layout: Int
        let camera: Camera
        let viewport: CGRect
        let only: Range<Int>?
        let landed: Int
    }

    let key: Key
    let pill: PillState?
    let counts: [FarSide: Int]
}

/// The pill as it is drawn now.
struct PillState {
    let content: PillContent
    let layout: PillLayout
    let placement: PillPlacement
    let tint: AdornmentTint?
    let only: Range<Int>?
}

@MainActor
extension FormulaLooking {
    // MARK: Composing

    /// What a landed look shows on the board shown. A shape on another board is lit as the card on this board that holds it, where
    /// there is one, and left out where there is none.
    func compose(_ landed: Landed) -> Shown {
        // A formula being written dims the rest of the board less, and nothing where it reads nothing.
        var shown = Shown(rest: landed.look.origin == .writing ? (landed.reach.shapes.isEmpty ? 1 : FacesStyle.writingRest) : 0)
        let file = editor.file, board = editor.board, document = editor.document
        func card(for id: ShapeID) -> ShapeID? { document[id] != nil ? id : file.shape(on: board, holding: id) }
        for (id, shape) in landed.reach.shapes {
            guard let card = card(for: id) else { continue }
            shown.focus[card] = max(shown.focus[card] ?? 0, shape.strength)
            if shape.isApart { shown.apart[card] = Showing(content: true) }
        }
        for (id, arrow) in landed.reach.arrows where document[id] != nil {
            shown.arrows[id] = Showing(content: arrow)
            shown.focus[id] = max(FacesStyle.arrowFloor, arrow.strength)
        }
        for (cell, mark) in landed.reach.cells {
            guard cell.slot == ReachNames.titleSlot else {
                shown.marks[cell] = mark
                continue
            }
            guard mark.part != .left, let card = card(for: cell.shape) else { continue }
            shown.titles[card] = Showing(content: max(shown.titles[card]?.content ?? 0, mark.strength))
        }
        return shown
    }

    // MARK: Time

    /// Shows something else: the values at once, the rest from what the board shows now, a frame at a time, or at once with Reduce
    /// Motion and where the board it was on has gone (`atOnce`).
    func show(_ next: Shown, atOnce: Bool = false) {
        // What a fade starts from; where there is none nothing asks the editor, which may be telling this very service of a change.
        let now = atOnce ? nil : showing
        // What somebody else lit (a list's row tried on the board) stays lit.
        light?.marks = (light?.marks ?? [:]).filter { shown.marks[$0.key] != $0.value }.merging(next.marks) { $1 }
        shown = next
        steady = nil
        faded = nil
        fade = now.flatMap { now in
            reducesMotion() || (now.focus == next.focus && now.rest == next.rest && now.arrows == next.arrows && now.titles == next.titles)
                ? nil : Fade(from: now, start: editor.scheduler.now)
        }
        editor.setNeedsDisplay()
        drive()
    }

    /// What the board shows now: on its way to `shown` while that fades. With nothing lit yet it is what another light dims the
    /// board to (a hover's reach), which this one's dim comes from, so the board is never whole between them.
    var showing: Shown {
        guard let fade else {
            if shown.rest == 1, let dim = editor.boardDim { return Shown(focus: dim.focus, rest: dim.rest) }
            return shown
        }
        let progress = elapsed(since: fade.start)
        // A frame asks for it from each overlay and from the core: worked out once for each moment of the fade.
        if let faded, faded.progress == progress { return faded.shown }
        let made = fade.from.fading(to: shown, progress * progress * (3 - 2 * progress))
        faded = (progress, made)
        return made
    }

    /// How much of `FacesStyle.fade` has gone by since something began, 0 to 1.
    private func elapsed(since start: Duration) -> CGFloat { min(1, max(0, CGFloat((editor.scheduler.now - start) / FacesStyle.fade))) }

    /// How far the pill has opened, 0 to 1, by an ease-out.
    var pillOpening: CGFloat {
        guard let openedAt, !reducesMotion() else { return 1 }
        let left = 1 - elapsed(since: openedAt)
        return 1 - left * left
    }

    /// A frame at a time while something moves: the fade, and the pill opening.
    private func drive() {
        guard frame == nil, fade != nil || pillOpening < 1 else { return }
        frame = editor.scheduler.schedule(after: FacesStyle.fadeFrame) { [weak self] in
            guard let self, editorIfOpen != nil else { return }
            frame = nil
            if let fade, elapsed(since: fade.start) >= 1 { self.fade = nil }
            editor.setNeedsDisplay()
            drive()
        }
    }

    // MARK: What the core draws

    /// The dim, the arrows and the outlines, as of now.
    var outlines: Outlines {
        if fade == nil, let steady { return steady }
        guard fade != nil || shown.rest < 1 else { return Outlines() }
        let now = showing
        let made = Outlines(tinted: tinted(now), dim: Dimming(focus: now.focus, rest: now.rest, dimsAdornments: true))
        if fade == nil { steady = made }
        return made
    }

    /// The arrows in the purple of what led to an answer, wider the more it did and no stronger than it; those left out thin, gray and
    /// dashed; a loop's red; and the outline of a shape no arrow led to, dashed.
    private func tinted(_ shown: Shown) -> [TintedOutlines] {
        struct Line: Hashable {
            enum Look: Int { case led, loop, left, apart }
            let look: Look
            /// The strength and the alpha, in steps, so the lines of one answer are a few groups.
            let strength: Int
            let alpha: Int
        }
        let steps = CGFloat(FacesStyle.lineSteps)
        var groups: [Line: [ShapeID]] = [:]
        func add(_ id: ShapeID, _ look: Line.Look, strength: CGFloat = 1, alpha: CGFloat) {
            let line = Line(look: look, strength: Int((strength * steps).rounded()), alpha: Int((alpha * steps).rounded()))
            if line.alpha > 0 { groups[line, default: []].append(id) }
        }
        for (id, arrow) in shown.arrows {
            let look = arrow.content
            if look.isLoop { add(id, .loop, alpha: arrow.alpha) } else if look.isLeftOut { add(id, .left, alpha: 1) } else {
                add(id, .led, strength: look.strength, alpha: arrow.alpha)
            }
        }
        for (id, apart) in shown.apart { add(id, .apart, alpha: apart.alpha) }
        // The faintest first, so where lines cross the one that matters more lies over.
        return groups.sorted { ($0.key.look.rawValue, $0.key.strength, $0.key.alpha) < ($1.key.look.rawValue, $1.key.strength, $1.key.alpha) }.map { line, ids in
            let strength = CGFloat(line.strength) / steps, alpha = CGFloat(line.alpha) / steps
            return switch line.look {
            case .led:
                TintedOutlines(color: FacesStyle.led(strength).fading(to: alpha), shapes: ids, width: FacesStyle.arrowWidth + FacesStyle.arrowSpread * strength,
                               linesAlone: true)
            case .loop:
                TintedOutlines(color: FacesStyle.loop.fading(to: alpha), shapes: ids, width: FacesStyle.arrowWidth + FacesStyle.arrowSpread, linesAlone: true)
            case .left: TintedOutlines(color: FacesStyle.left, shapes: ids, width: FacesStyle.leftWidth, dashed: true)
            case .apart: TintedOutlines(color: FacesStyle.apartColor.fading(to: alpha), shapes: ids, width: FacesStyle.leftWidth, dashed: true)
            }
        }
    }

    // MARK: What the overlays draw

    /// Whether there is anything for the overlays to draw: what is lit, or what is fading from it.
    var isShowing: Bool { landed != nil || fade != nil }

    /// The pill, where it stands now; nil where there is none to say or no room on the canvas for one (zoomed out).
    var pill: PillState? { current.pill }

    /// What was read past the window's edges, counted.
    var counts: [FarSide: Int] { current.counts }

    /// The pill and the counts for what is lit, the camera and the layout as they are, kept while none of those changes.
    private var current: Kept {
        // The name asked about is the pill's at once, though what it read is still being worked out.
        let only = look?.cell == landed?.look.cell ? look?.only : landed?.look.only
        let key = Kept.Key(revision: editor.revision, layout: editor.layoutRevision, camera: editor.camera, viewport: editor.unobscuredViewport,
                           only: only, landed: landedCount)
        if let kept, kept.key == key { return kept }
        let made = Kept(key: key, pill: makePill(only: only), counts: makeCounts())
        kept = made
        return made
    }

    private func makePill(only: Range<Int>?) -> PillState? {
        guard let landed, let content = landed.pill else { return nil }
        let viewport = editor.unobscuredViewport, shape = landed.look.cell.shape
        let unit = editor.pillUnit(for: shape)
        // What the pill is laid out in is its own points, a view point each at 100% and as many fewer as the chips are bigger.
        let width = viewport.isEmpty ? CGFloat.greatestFiniteMagnitude : viewport.width / (unit * editor.camera.zoom) - 2 * FacesStyle.pillMargin
        // Laid out again only where it is another pill, or another width: moving the view changes neither.
        let layout = laidOut.flatMap { $0.landed == landedCount && $0.width == width ? $0.layout : nil } ?? PillLayout.make(content, maxWidth: width)
        laidOut = (landedCount, width, layout)
        guard let placement = editor.pillPlacement(for: shape, size: layout.size, unit: unit, answer: editor.formulaPlace(of: landed.look.cell), stood: stood) else { return nil }
        if placement.side != .after { stood = placement.side }
        let tint = content.giver.flatMap { giver in editor.adornmentFrames(of: shape).first { $0.tag == AdornmentTag(giver) }?.label.tint }
        return PillState(content: content, layout: layout, placement: placement, tint: tint, only: only)
    }
}

/// The formula's pill as it is on the board now, for whoever reads what is shown.
public struct FormulaPillInfo: Equatable, Sendable {
    public enum Side: Hashable, Sendable {
        case after, above, below
    }

    /// What it says: the formula as it is written, or why there is no answer.
    public let text: String
    /// Where it stands, in world units.
    public let rect: CGRect
    public let side: Side
    /// Where each name it says stands in the formula, where there is more than one.
    public let names: [Range<Int>]
    /// It says why there is no answer, in red.
    public let isMessage: Bool
}

@MainActor
extension FormulaLooking {
    /// The pill, where it stands now; nil where there is none.
    public var pillInfo: FormulaPillInfo? {
        guard let pill else { return nil }
        return FormulaPillInfo(text: pill.content.voice.words, rect: pill.placement.rect, side: pill.placement.side, names: pill.content.names,
                               isMessage: pill.content.voice.isMessage)
    }

    /// What was read past each edge of the window, counted.
    public var farCounts: [FarSide: Int] { counts }

    /// What the look came to, as it was worked out: how strongly each shape, value and arrow is lit.
    public var reach: FormulaReach? { landed?.reach }

    /// The shapes whose titles are ringed, and how strongly.
    public var readTitles: [ShapeID: CGFloat] { showing.titles.mapValues(\.content) }
}
