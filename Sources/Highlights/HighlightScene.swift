import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors

/// One highlight at one moment, as its style draws it: worked out once a frame, however many parts of the frame ask.
@MainActor
struct HighlightScene {
    /// Another for each moment and each view: what a look works out for one is kept by it.
    let id: Int
    /// Unowned, as the editor's `HighlightState` keeps the last scene: held, the two would keep each other once the window closed, and the
    /// editor would go as the next frame let go of that scene, in the middle of what still reads it.
    unowned let editor: CanvasEditor
    let shown: ShownHighlight
    let clock: HighlightClock
    /// Where each target is on the board shown, in their order; nil for one that nothing there is or stands for.
    let places: [HighlightPlace?]
    /// The appearance it is drawn in.
    let isDark: Bool

    var highlight: Highlight { shown.highlight }
    var zoom: CGFloat { editor.camera.zoom }
    /// The first of them that is somewhere in the view: what the words stand beside.
    var first: (index: Int, place: HighlightPlace)? {
        places.enumerated().lazy.compactMap { index, place in place.flatMap { $0.isInView ? (index, $0) : nil } }.first
    }
}

/// How a style of highlight is drawn. What it draws is a function of the scene, and what it keeps (a line worked out once for a size) of
/// what it is given: nothing it does tells it that time goes by.
@MainActor
protocol HighlightLook: AnyObject {
    /// How long it takes to go, in milliseconds.
    var leaves: Double { get }
    /// It takes over from one that is going (`before`, as it stands now) for what `places` point at: what that one holds of it, it may keep.
    func follow(_ before: HighlightScene, at places: [HighlightPlace?])
    /// When everything it does is done, in milliseconds since the view came to rest: a still frame from then on.
    func settles(_ scene: HighlightScene) -> Double
    /// When what it leads to is lit.
    func lights(_ scene: HighlightScene) -> Double
    /// When all of it is there to be seen, in milliseconds since the view came to rest: its time on its own counts from then.
    func reads(_ scene: HighlightScene) -> Double
    /// On what shapes lie on, under every card and arrow (`OverlaySpace.floor`), world units.
    func drawOnFloor(_ scene: HighlightScene, in context: OverlayContext)
    /// The shapes it paints on, and what it paints on one, over its own words and under what lies over it (`ShapePaint`).
    func painted(_ scene: HighlightScene) -> Set<ShapeID>
    func paint(_ id: ShapeID, _ scene: HighlightScene, in context: OverlayContext)
    /// Over the board, in view points: its words.
    func drawOver(_ scene: HighlightScene, in cg: CGContext)
    /// On the minimap.
    func draw(_ scene: HighlightScene, in minimap: MinimapContext)
    /// The label at the view's edge for something out of the view (`view`, view points) called `name`: where it goes, clear of `occupied`,
    /// which it joins, and how it is drawn. One on another board (nil) has only its size: those stand side by side (`labels(of:)`).
    func label(_ name: String, for view: CGRect?, in editor: CanvasEditor, clearOf occupied: inout [CGRect]) -> EdgeLabel
}

extension HighlightLook {
    func follow(_ before: HighlightScene, at places: [HighlightPlace?]) {}
    func reads(_ scene: HighlightScene) -> Double { 0 }
    func drawOnFloor(_ scene: HighlightScene, in context: OverlayContext) {}
    func painted(_ scene: HighlightScene) -> Set<ShapeID> { [] }
    func paint(_ id: ShapeID, _ scene: HighlightScene, in context: OverlayContext) {}
}

/// The label at the view's edge as a style has it.
struct EdgeLabel {
    /// How the pointer is on it.
    enum Touch { case none, hovered, pressed }

    /// What a click is on, in view points, and which way the thing lies: radians, clockwise from the right; nil for one on another board.
    var rect: CGRect
    let angle: CGFloat?
    private let drawing: @MainActor (_ scene: HighlightScene, _ touch: Touch, _ rect: CGRect, _ cg: CGContext) -> Void

    init(rect: CGRect, angle: CGFloat?, draw: @escaping @MainActor (_ scene: HighlightScene, _ touch: Touch, _ rect: CGRect, _ cg: CGContext) -> Void) {
        (self.rect, self.angle, drawing) = (rect, angle, draw)
    }

    @MainActor
    func draw(_ scene: HighlightScene, _ touch: Touch, _ cg: CGContext) { drawing(scene, touch, rect, cg) }

    /// The app's own pill for what is out of the view (`EdgePill`), led by what `lead` draws and in `colors`.
    @MainActor
    static func pill(_ name: String, lead: EdgePill.Lead, for view: CGRect?, in editor: CanvasEditor, clearOf occupied: inout [CGRect],
                     colors: @escaping @MainActor (_ isDark: Bool, Touch) -> EdgePill.Look) -> EdgeLabel {
        let pill = EdgePill(lead: lead, name: name, hasWay: view != nil)
        let (rect, angle) = view.map { EdgeLayout.place(pill.size, for: $0, in: editor.clearView.rect, clearOf: &occupied) } ?? (CGRect(origin: .zero, size: pill.size), nil)
        return EdgeLabel(rect: rect, angle: angle) { scene, touch, rect, cg in
            cg.setAlpha(ramp(scene.clock.since, 0, HighlightsStyle.labelAppears) * scene.clock.stays(scene.shown.look.leaves))
            pill.draw(in: rect, angle: angle, look: colors(scene.isDark, touch), cg)
        }
    }

    /// The same for what is lit on another board, whatever the style: in the words' gray, led by a dot in each light's color. It comes with them.
    @MainActor
    static func board(_ name: String, _ lights: [NSColor]) -> EdgeLabel {
        let dots = EdgePill.Lead.drawn { cg in
            let side = HighlightsStyle.labelDot, step = side + 1
            for (index, color) in lights.enumerated() {
                cg.setFillColor(color.cgColor)
                cg.fillEllipse(in: CGRect(x: (CGFloat(index) - CGFloat(lights.count - 1) / 2) * step - side / 2, y: -side / 2, width: side, height: side))
            }
        }
        let pill = EdgePill(lead: dots, name: name, hasWay: false)
        return EdgeLabel(rect: CGRect(origin: .zero, size: pill.size), angle: nil) { scene, touch, rect, cg in
            cg.setAlpha(ramp(scene.clock.since - scene.shown.look.lights(scene), 0, HighlightsStyle.labelAppears) * scene.clock.stays(scene.shown.look.leaves))
            pill.draw(in: rect, angle: nil, look: EdgePill.Look(fill: HighlightsStyle.labelFill(touch), ink: .white), cg)
        }
    }
}
