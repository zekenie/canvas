import AppKit
import Palette

/// The core's UI constants. Sizes are view points unless noted.
@MainActor
public enum Style {
    static let canvasBackground = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 0.11, alpha: 1) : NSColor(white: 0.965, alpha: 1)
    }
    static let gridDot = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.16)
    }
    /// World-space distance between grid dots at 100% zoom.
    static let gridSpacing: CGFloat = 24
    /// Grid dots never get closer than this on screen; the grid coarsens instead.
    static let minGridSpacingOnScreen: CGFloat = 16
    static let gridDotDiameter: CGFloat = 2
    // The grid's tiles (`DotGrid`). Sizes in device pixels.
    /// A copy of a tile lands on a quarter of a pixel: within an eighth of where its dots are.
    nonisolated static let gridSubpixelSteps = 4
    /// A tile holds at most this many dots a side, and is at most `gridLargestTile` pixels a side.
    nonisolated static let gridMostDotsPerSide = 16
    nonisolated static let gridLargestTile: CGFloat = 512
    /// What a frame whose tiles are made afresh spends, in microseconds (measured into an RGBA
    /// bitmap on Retina): on each dot filled into a tile, each pixel of a tile made (its first draw
    /// reads all of it), and each copy drawn. What a tile's size is chosen by: a small one is quick
    /// to make but needs many copies, a big one the other way round, and one of many variants is
    /// made many times.
    nonisolated static let gridDotCost = 1.0
    nonisolated static let gridTilePixelCost = 0.00076
    nonisolated static let gridCopyCost = 2.0

    static let shapeShadow = NSColor(white: 0, alpha: 0.25)
    /// The shadow's blur, which is as far as it reaches past the shape's edge, times the zoom in the
    /// context's base space: on screen view points, so 6 world units; in a 2× bitmap pixels, half that.
    static let shapeShadowBlur: CGFloat = 6
    /// How far past the view, in world units, a shape is still drawn: a shadow (6 units of blur)
    /// of one just out of view shows at the edge.
    static let drawingPad: CGFloat = 40
    /// Shapes waiting to be placed (`editor.placeLater`) are drawn at this opacity, the overlays'
    /// decorations of them too (`OverlayContext.drawingPending`): there, but not yet put down.
    static let pendingOpacity: CGFloat = 0.45
    /// A drag's ghosts (`Session.ghosts`: rows dragged, as a card of their own) are drawn at this opacity: a card at the
    /// pointer as the frames draw it, opaque, so the rows it passes over don't show through its own.
    static let ghostOpacity: CGFloat = 1
    /// How much of a shape a dim (`Outlines.dim`) leaves of one it doesn't keep, on the dark canvas and on the light: the light
    /// canvas shows more of what's dimmed, since a faint shape on it still reads, and on the dark one a shape is too bright
    /// to be left at as much.
    static let dimmedOpacityDark: CGFloat = 0.30
    static let dimmedOpacityLight: CGFloat = 0.45
    /// How many steps from the dimmed opacity to full a kept shape's strength is drawn in: a layer each.
    static let dimBands = 10
    /// A kept shape at or over this strength is drawn as it is (a layer for a hair's difference isn't worth its cost).
    static let dimFullStrength: CGFloat = 0.995
    /// How long the camera must be still before a frame draws the dim again: while it moves (a pan, a pinch, a slide, an
    /// animation) the board is drawn as it is with no dim, the outlines as ever. The dim's transparency layers, a pass of
    /// Core Animation's each, cost a frame half again what 60 Hz leaves it (measured on screen: panning with a reach's dim
    /// held about 41 frames a second where the hover alone held 59), and a board in motion is not read for what it dims.
    /// Long enough to span a gesture's frames (a trackpad's scroll and a flung slide's events come some 16 ms apart; a notched
    /// wheel's come as the person turns it, so with the dim shown it blinks out and back between notches), short enough that the
    /// dim is back before it's missed.
    static let dimCameraRest: Duration = .milliseconds(150)

    // Skeletons: shapes as they show zoomed out (`CustomSkeleton`).
    /// Below this zoom a frame draws shapes as skeletons (`CanvasEditor.skeletonZoom`): a note's
    /// 16-point text is under 6 points on
    /// screen, which reads as texture, not words. No hysteresis: the level is the zoom's.
    static let skeletonZoom: CGFloat = 0.35
    /// The default skeleton's fill (and an open one's line): a muted gray on the light canvas, and
    /// as far from the dark canvas in the dark. A board preview's silhouettes are this gray too
    /// (`boardPreview`), since they're the same thing: shapes with nothing of their own.
    static let skeleton = NSColor(name: nil) {
        $0.isDark ? NSColor(srgbRed: 0.44, green: 0.46, blue: 0.48, alpha: 1) : NSColor(srgbRed: 0.6, green: 0.62, blue: 0.64, alpha: 1)
    }
    /// Greeked text: where a skeleton's text would be, over a shape's light body (a note's yellow,
    /// a card's white), which is the same in both appearances. Translucent, so a bar takes its
    /// surface's hue; a little stronger in the dark, where the default skeleton it may lie on is
    /// darker.
    static let skeletonText = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 0, alpha: 0.26) : NSColor(white: 0, alpha: 0.2)
    }
    /// An open shape's skeleton line, in view points: a line stays this wide however far out, as
    /// the minimap's and a preview's do (an arrow's 3.5 units are a third of a point at 10%), and
    /// it's about as wide as an arrow's own just below `skeletonZoom`, so nothing jumps there.
    static let skeletonLineWidth: CGFloat = 1

    // Interaction and outlines. The values follow tldraw.
    static let accent = NSColor.controlAccentColor
    static let indicatorWidth: CGFloat = 1.5
    /// A faint outline (`Outlines.faintShapes`: a hover) is wider and lighter than the others, so
    /// it's easy to see (over a yellow note too) but doesn't read as selected. Not tldraw's, which
    /// strokes a hover like the selection.
    static let faintIndicatorWidth: CGFloat = 2.5
    static let faintIndicatorOpacity: CGFloat = 0.6
    /// The words by the pointer while files hover over the canvas, in view points.
    static var captionFont: NSFont { .systemFont(ofSize: 12) }
    static let captionPadding = CGSize(width: 8, height: 4)
    static let captionRadius: CGFloat = 5
    static let captionOffset = CGPoint(x: 14, y: 18)
    /// The hinted shape's lit part (`editor.hintedPart`, a row a connection would end on, T3's lit row): its rect this far
    /// inside, rounded this much, stroked this wide (view points) and filled faintly, in the hint's color.
    static let hintedPartInset: CGFloat = 2
    /// A part read with its shape, as VoiceOver and the lists say it: "id in customers".
    static func partInShape(_ part: String, _ shape: String) -> String { "\(part) in \(shape)" }
    static let hintedPartRadius: CGFloat = 5
    static let hintedPartWidth: CGFloat = 2
    static let hintedPartFillOpacity: CGFloat = 0.16
    /// The mark in a container's line (`ShapeContaining.contentLine`) where what's dragged would stand: a ring this far across its
    /// middle and a line this wide, in view points, in the hint's color.
    static let lineMarkRing: CGFloat = 3
    static let lineMarkWidth: CGFloat = 2
    /// How much shows of a shape dragged over one it's painted behind, which would take it.
    static let carriedOpacity: CGFloat = 0.5
    /// The light on the shape that would take what's dragged (`editor.dropTargetID`), over it and what's dragged: its outline
    /// stroked this wide (view points), in the hint's color, and filled faintly.
    static let dropTargetWidth: CGFloat = 3
    static let dropTargetFillOpacity: CGFloat = 0.16
    /// A row lit in a tinted group's color (`TintedOutlines.parts`): its rect as far inside and as round as the hinted one's,
    /// stroked thinner and filled fainter, since several may be lit at once and each has words to read.
    static let tintedPartWidth: CGFloat = 1.5
    static let tintedPartFillOpacity: CGFloat = 0.12
    /// A faint outline beside tinted ones (`Outlines.tinted`) is stronger than alone: it's the shape
    /// they're about (the one hovered, when they're a hover's lights), and has to read above them.
    static let tintedFaintIndicatorOpacity: CGFloat = 0.85
    /// A tinted outline (`Outlines.tinted`: a plugin's own color) is opaque, and a little wider than
    /// the selection's line, so where it lies with it (ring 0) it shows on either side of it.
    static let tintedIndicatorWidth: CGFloat = 2
    /// The gap between one ring of tinted outlines and the next, in view points: a shape in two
    /// groups has its second ring a line and this further out than its first
    /// (`TintedOutlines.ring`), so both show. With the line it makes a ring 4 view points past the
    /// last, so the rings' centers are 4, 8 and 12 off a closed shape, whole pixels at 1× and 2×.
    static let tintedRingGap: CGFloat = 2
    /// How far apart the rings of tinted outlines stand, in view points: a line and a gap.
    static var tintedRingPitch: CGFloat { tintedIndicatorWidth + tintedRingGap }
    /// A tinted outline of an open shape drawn as a line (`StrokedShape`: an arrow) covers the line,
    /// as wide as it's drawn on screen and this much wider, in view points, so the shape's own line
    /// isn't left to show along the middle of it.
    static let tintedCoverPad: CGFloat = 1
    /// A dashed tinted outline (`TintedOutlines.dashed`): the length of a dash and of the gap after it, in view points, the same
    /// at every zoom.
    static let dashOn: CGFloat = 4
    static let dashOff: CGFloat = 3
    /// How far a closed shape's outline (the selection's, a hover's, the hint) stands off its edge,
    /// in view points, for every kind alike: the line is drawn this far outside the shape, corners
    /// concentric, a gap of the canvas between the two, so it never lies over a border or a shadow
    /// of the shape's own and reads the same on every kind. Not tldraw's, whose outlines are on the
    /// edge (`CanvasEditor.outlineStandoff`, host API, 0 outlines each shape on its own path, as the
    /// proof of concept did). An open shape (an arrow) has no inside to stand off, so keeps the line
    /// on its own path, and zoomed out, where shapes are skeletons, an outline is a ring on its
    /// frame.
    public static let outlineStandoff: CGFloat = 4
    public static let dragThreshold: CGFloat = 4

    /// Releasing a modifier takes effect this much later, so letting go of it and the mouse
    /// together doesn't undo what it did.
    static let modifierReleaseDelay: Duration = .milliseconds(150)

    // The camera's slide after a flung hand drag (tldraw's slideCamera). Speeds are view points
    // per millisecond.
    /// A release slower than this doesn't slide.
    static let cameraSlideMinSpeed: CGFloat = 0.1
    /// Release speeds are clamped to this (the slide itself starts at no more than 1).
    static let cameraSlideMaxSpeed: CGFloat = 2
    /// The speed lost every frame.
    static let cameraSlideFriction: CGFloat = 0.09
    /// The slide stops once its speed would drop under this.
    static let cameraSlideStopSpeed: CGFloat = 0.01
    /// A slide frame's length.
    static let cameraSlideFrameMilliseconds: CGFloat = 16
    static var cameraSlideFrame: Duration { .milliseconds(Int(cameraSlideFrameMilliseconds)) }

    /// A board shown for the first time fits its shapes with this much margin in all (half on each
    /// side), no closer than 100%; so does Zoom to Fit, as close as the zoom goes.
    static let firstVisitInset: CGFloat = 64
    /// How long the zoom commands ease the camera (tldraw's animationMediumMs).
    static let zoomDuration: Duration = .milliseconds(320)
    /// How long the camera keeps a view (a fit, `animateCamera(toFit:…)`; a rect in view,
    /// `keepInViewWhileSettling`) as the view around it settles: long enough for a panel the selection
    /// shows (the inspector) to come in over the canvas. How long a view kept eases the camera when it
    /// moves it while the camera's own move is under way; and when what the host covers changes
    /// (`coveredEdges`), as long as the host's panes take to come in, so the board moves with the pane.
    static let viewSettle: Duration = .milliseconds(600)
    static let keptViewDuration: Duration = .milliseconds(120)
    static let coveredEdgesDuration: Duration = .milliseconds(200)
    /// How far a pan by the keys moves the view (`CanvasEditor.pan`), in view points, the same on
    /// screen at any zoom; a page (⇧, Page Up and Down) is this much of the view's clear part.
    static let panStep: CGFloat = 50
    static let panPage: CGFloat = 0.8
    /// How long a pan by the keys eases the camera: a held key's repeats each go on from where the
    /// last was headed, eased out, so the view glides rather than steps.
    static let panDuration: Duration = .milliseconds(160)
    /// How long the pointer stays on what a popover is about before it shows (`hoverPopover`), and
    /// how soon after one goes another shows at once.
    static let popoverDelay: Duration = .milliseconds(500)
    static let popoverWarmth: Duration = .milliseconds(500)

    // Containers (`ShapeContaining`: a frame), and what's put down across their edges.
    /// How far inside a container's edge a shape nudged in ends, and how far outside one nudged out,
    /// in world units (`Transaction.settle`): the edge stays clear to grab.
    nonisolated static let containerGap: CGFloat = 16
    /// How near the bottom of a shape that grows (`MakesRoomAsItGrows`) may come to the top of one below it before it
    /// pushes that one down, in world units (`Transaction.makeRoom()`): twice the containers' gap, which clears what is
    /// drawn over a shape's top edge (a title's row reaches 27 world units above it at 100%).
    nonisolated static var roomReach: CGFloat { containerGap * 2 }
    /// The most shapes one step's push moves, and containers it grows (`Transaction.makeRoom()`): past that it leaves
    /// the rest where they are, for the person.
    nonisolated static let roomMoves = 200
    /// The glide (`CanvasEditor.glide`): a shape settling nudged in or out, or a refused drop going
    /// back, eases there from where it was drawn over this long, a frame every `glideFrame`...
    static let glideDuration: Duration = .milliseconds(250)
    static let glideFrame: Duration = .milliseconds(16)
    /// ...going a little past where it lands and back (an ease out with this much overshoot, the
    /// usual 1.70158 going a tenth past; this, about a twentieth).
    static let glideOvershoot: CGFloat = 1.2

    // Scrolling at the canvas's edges while a drag that asks for it runs (tldraw's EdgeScrollManager
    // and its options). Milliseconds and view points.
    /// How near an edge (or past it) the pointer scrolls the canvas: at the edge fully, half as fast
    /// halfway in.
    /// How far in from the edges of the view (view points) an editing view's caret is kept
    /// (`EditContext.keepInView`).
    static let keepInViewMargin: CGFloat = 16
    /// The least pan (view points, either way) that brings what an editing view keeps in view the margin in from the edges when
    /// all of it is in the clear view already: a few points move every shape on the board and show nothing the person can't see
    /// (UX walk 5 firstminute-5-2: a key's pick widened its line 4 points into the margin, and the board jumped 4 points).
    static let leastKeepInViewPan: CGFloat = 8
    static let edgeScrollDistance: CGFloat = 8
    /// How long the pointer stays there before it scrolls, and then how long the speed eases in.
    static let edgeScrollDelay: CGFloat = 200
    static let edgeScrollEaseDuration: CGFloat = 200
    /// View points a 60 Hz frame at full speed.
    static let edgeScrollSpeed: CGFloat = 25
    /// A view narrower (or shorter) than this scrolls across (or up and down) this much slower.
    static let edgeScrollSmallView: CGFloat = 1000
    static let edgeScrollSmallViewFactor: CGFloat = 0.612

    // Pictures of boards: the minimap's, and boards' previews (`BoardPreviews`). Sizes in pixels.
    /// A shape under this many pixels across is drawn as its bounds (`Silhouettes`).
    static let detailedSilhouette: CGFloat = 4
    /// A preview's silhouette of a shape with no tint (no color of its own and none its kind's: an
    /// arrow with no color): the default skeleton's gray (`skeleton`), as the minimap's are on a
    /// light canvas, and darker in the dark, for an owner's dark body.
    static let boardPreview = skeleton
    /// How far a preview's tints are taken toward that gray, their lightness and their chroma alike,
    /// their hue kept (`RGB.muted(by:toward:)`): at full strength a tint is a symbol's color, which
    /// shouted from a card at a tenth of its board (the owner: "colors too bright"), and at 45% it
    /// still did ("even more muted?"). At 70% every color is a dusty one about as heavy as a shape
    /// with none, blue, green, red, purple and yellow still apart in both appearances, where at 80%
    /// the warm ones ran into one beige and fading them over the card went murky in the dark.
    static let previewTintMuting = 0.7
    /// No preview's picture is larger on either side; a board's longest side is drawn this long.
    static let previewSide: CGFloat = 256
    /// An open shape's line in a preview, in the picture's pixels, or the screen's where it's drawn as
    /// paths.
    static let previewLineWidth: CGFloat = 1.5
    /// How many previews are kept, the one drawn longest ago going first: 256 KB of picture each at
    /// most (four bytes a pixel, for its colors), and their paths, some 80 bytes a shape.
    static let keptPreviews = 64
    /// A preview's paths are in cells of a grid over its board, about this many shapes to a cell
    /// and at most this many cells a side, so a frame draws only those in view.
    static let previewCellShapes = 32
    static let previewCellsAcross = 16
    /// How many shapes a frame draws as paths, over all the previews drawn larger than their pictures
    /// (some 2 µs a shape, measured); those in view past it draw their pictures.
    static let previewPathShapes = 1_000
    /// A preview's rect narrower or shorter than this on screen, in view points, shows none: there's
    /// nothing to see, and a board zoomed out over many owners asks for no builds.
    static let previewSmallestSide: CGFloat = 16
    /// How long building previews may take in a frame (as the minimap's tiles do); what doesn't fit
    /// waits for the next. Ten cards in view cost a frame 6 to 10 ms on a loaded machine before any
    /// build (most of it the canvas itself, drawn with nothing on it), so this leaves room under 16 ms.
    static let previewFrameBudget: Duration = .milliseconds(2)
    /// A frame builds at least this many shapes' worth, whatever it has left; a step builds at most
    /// the other, so what a shape costs is measured often.
    static let previewChunks: ClosedRange<Int> = 16...512
    /// A guess at what a shape costs a preview, until previews have measured it, and how much each
    /// step moves the guess toward what it took. Seconds.
    static let initialPreviewCost = 2e-6
    static let previewCostLearning = 0.25
    /// Up to this many shapes selected, the shapes VoiceOver sees past its limit are those nearest any
    /// of them (`accessibleShapes(limit:)`); past it, those nearest the middle of them.
    static let accessibleNearestSelected = 32
}
