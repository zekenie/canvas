import AppKit
import Geometry

/// A box kind whose shapes may be laid out at another size than the box they store: larger (a note
/// with rows no record holds) or smaller (a note drawn small while it holds nothing). The laid-out
/// frame has the stored box's origin and the size the kind answers, as it answers it (or, for a kind that
/// answers an anchor, the box's anchor point kept in place: a shape drawn about its middle grows and shrinks
/// both ways, and the point it stays on is the stored one); the core takes
/// the box's own size for an answer that isn't finite and above zero on both sides. Everything that asks how much room the
/// shape takes goes by it (`ShapeContext.frame(of:)`); the kind's geometry, outline and editing
/// frame are it unless the kind says otherwise. A kind that holds shapes (`ShapeContaining`) can't
/// be one: a container's edge is its box.
///
/// The size must follow from the shape's record but for where it is, and from its layout inputs
/// (`context.layoutInput(_:of:)`), and from nothing else: the editor keeps it until a commit changes
/// the shape other than by moving it, or `editor.shapesDidChangeLayout` names it. Conform in an
/// extension, like every capability.
public protocol LaidOutBox: ShapeDefinition where Props: BoxShapeProps {
    func laidOutSize(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGSize
    /// The point of the stored box that stays where it is when the box takes the laid-out size, in unit
    /// coordinates of the box: (0, 0), the default, its top-left corner; (0.5, 0.5) its middle, so the laid-out frame
    /// is centered on the box. Kept with the size, so it follows from the same things the size does.
    func laidOutAnchor(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPoint
}

extension LaidOutBox {
    public func laidOutAnchor(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPoint { .zero }

    public func geometry(of shape: ShapeRecord<Props>, in context: ShapeContext) -> ShapeGeometry {
        let frame = context.frame(of: shape, laidOutBy: self)
        return ShapeGeometry(outline: frame.polygon, bounds: frame)
    }
}

/// A kind whose shapes make room below them as they grow: when a step writes one taller (a table gaining a row), the
/// shapes below it in its container (or on the board) that its new bottom reaches move down by as much, in the same
/// step, so the gap they had stays; a container they would hang out of grows, and each pushes in its turn
/// (`Transaction.makeRoom()`, MakingRoom.swift). The same to the right where a step widens one to fit what it says
/// (`Transaction.widenedByWords(_:)`), never where a width is given by hand. How tall it is, for this, is its frame at rest:
/// laid out without what a plugin sets for it while it's handled (`editor.setLayoutInput`: an editing view's waiting line),
/// so only a write pushes. A best effort with clear limits, never a layout engine: read-only shapes stop it, and shrinking
/// pulls nothing back, but as something of the shape closes in place (`opened(_:)`), which gives back the room opening it took.
/// Conform in an extension, like every capability.
public protocol MakesRoomAsItGrows: ShapeDefinition {
    /// What of a shape is open in place, by whatever its kind calls it (a file's headings, a mirror's body); none for one that's closed, and
    /// by default. A step that changes it opens or closes something: the room it makes then, and while anything is open, is given back as
    /// the shape closes, so what's below it is where it was (GivingRoom.swift). What's open and in no value of the shape is said by who
    /// turns it (`Transaction.turnedInPlace(_:isOpen:)`).
    func opened(_ shape: ShapeRecord<Props>) -> Set<String>
    /// How much room, world units, a push from this shape's growth leaves clear between its new bottom and the top of a
    /// shape it moves (a shape it reaches anyway), where the gap they had is less: what the shape shows below its rows while
    /// it's edited (a waiting line) and what sits above the shape below (its title's pill), so neither covers the other as rows
    /// are typed (UX walk 3 apis-1). By default none: the gap they had is kept, as ever.
    var roomKeptBelow: CGFloat { get }
    /// The same beside it: how much room a push from its widening leaves clear between its new right edge and the left edge of a
    /// shape it moves, where the gap they had is less, so an arrow between them can be read. By default none: the gap they had
    /// is kept, as ever, and a shape comes no nearer than `Style.roomReach`.
    var roomKeptBeside: CGFloat { get }
}

extension MakesRoomAsItGrows {
    public func opened(_ shape: ShapeRecord<Props>) -> Set<String> { [] }
    public var roomKeptBelow: CGFloat { 0 }
    public var roomKeptBeside: CGFloat { 0 }

    func erasedOpened(_ record: AnyShapeRecord) -> Set<String> { record.typed(as: Props.self).map(opened) ?? [] }
}

/// A box kind whose shapes are as wide as what they hold reads whole at rest (a table's columns, an API's paths, a class's methods,
/// each its line's width). The one place that says how wide: a write that changes what such a shape holds widens it to this,
/// never narrower (`Transaction.widenToReadWhole(_:most:)`: a line's commit, a menu's change of an endpoint's method, a key column
/// made for a table), and so does `canvas draw` for a shape it makes or writes at no size (`Registry.widened(toReadWhole:in:most:)`),
/// so what an agent draws reads as what a person types. Conform in an extension.
public protocol ReadsWhole: ShapeDefinition {
    /// How wide `shape` is for what it holds to read whole, over `context` (the board as the write leaves it: the one written, which a
    /// shape widened on another board isn't on); nil for no width of its own.
    func wholeWidth(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGFloat?
}

extension ReadsWhole {
    func erasedWholeWidth(of record: AnyShapeRecord, in context: ShapeContext) -> CGFloat? {
        record.typed(as: Props.self).flatMap { wholeWidth(of: $0, in: context) }
    }
}

extension Registry {
    /// `record` as wide as its kind says what it holds reads whole (`ReadsWhole`), where it's narrower, and no wider than `most`
    /// says of the box it would be (by default, no limit); nil where it's wide enough already, or its kind has no such width. Only
    /// ever wider: a shape the person widened keeps its width. What the kind works out from its width (`derived(_:)`) is the
    /// caller's to work out, where it keeps it.
    @MainActor public func widened(toReadWhole record: AnyShapeRecord, in context: ShapeContext, most: (CGRect) -> CGFloat = { _ in .infinity }) -> AnyShapeRecord? {
        guard let kind = definition(for: record.kind) as? any ReadsWhole, var box = record.box,
              let whole = kind.erasedWholeWidth(of: record, in: context)?.rounded(.up), whole > box.width else { return nil }
        let width = min(whole, most(CGRect(origin: box.origin, size: CGSize(width: whole, height: box.height))))
        guard width > box.width else { return nil }
        box.size.width = width
        var wider = record
        wider.box = box
        return wider
    }
}

/// A kind whose shapes grow to fit what's written into them (a note's text) and make room below them as they do, as
/// `MakesRoomAsItGrows` kinds do, but only for an agent's write (`Transaction.byAgent`: `canvas draw`), never when a person
/// types: typing in a note must not push what is below it, as adding a row to a table does. Conform in an extension.
public protocol MakesRoomWhenWritten: ShapeDefinition {}

/// A kind whose shapes show another shape of the file in their place (a stand-in that shows its original, as a mirror
/// does), drawing it with `RenderContext.drawShape(inFile:through:standingIn:)`: what it shows and where, so the core can
/// edit it there (`editor.beginEditing(_:through:at:clickCount:)`: the shown shape's own editor laid over it at the
/// stand-in's scale, writing the shape wherever it is), and find what it shows under a point (`editor.shownShape(at:in:)`).
/// A container shown so shows what it holds too, through the same transform. Answer from the shape and its layout, as
/// its geometry does; conform in an extension.
public protocol ShowingShapes: ShapeDefinition {
    /// The shape it shows in its place now, nil for none: a shape of the file, on any board, the board shown included.
    func shownShape(of shape: ShapeRecord<Props>, in context: ShapeContext) -> ShapeID?
    /// Where it draws what it shows: the transform from the shown shape's world units into those of the board `shape` is
    /// on (a scale and a move), nil while it shows nothing there (zoomed out, gone, not its to show).
    func shownTransform(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGAffineTransform?
}

/// Edited in place: from an editing placement, or by any plugin that calls `editor.beginEditing`
/// (Selection's double-click and Return, unless the kind is edited only as it's put down: `opensByEditing`). The view is laid over the shape's editing frame (a box
/// kind's box; a kind without one says where, an arrow its label's), with bounds in world units
/// so AppKit scales it with the zoom. A shape shown in another's place (`ShowingShapes`) is edited
/// there too (`editor.beginEditing(_:through:at:clickCount:)`): its view laid over where the stand-in
/// draws it, at the stand-in's scale, its writes going to it on whichever board it is
/// (`EditContext.update`, `transaction.update(inFile:)`).
public protocol Editable: ShapeDefinition {
    func makeEditingView(for shape: ShapeRecord<Props>, context: EditContext<Props>) -> EditingView
    /// Where the editing view goes while the shape is edited, in world units: looked at again as the
    /// shape or the camera changes, so it may grow with what's typed (an arrow's label). A box kind's
    /// is its box. Nil leaves the view where it was.
    func editingFrame(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGRect?
    /// Whether a shape whose editing ends with `props` is thrown away (a pill left empty, as a text
    /// shape is in tldraw). Asked by `endEditing` as the session ends by the person's own doing
    /// (Escape, a click elsewhere, another shape edited), after the view has saved what it holds and
    /// before the editing step closes: a true answer deletes the shape inside that step, so a shape
    /// placed and discarded nets to nothing and no step is left. Not asked when an undo, redo, board
    /// switch, command or draw ends the session: that action owns the open step, and an undo may be
    /// taking the shape away itself. Default false.
    func discardsWhenEditingEnds(_ props: Props) -> Bool
    /// The same, of the shape where it is on its board: for a kind whose answer goes by more than its props (a note put down in a
    /// container's line and left empty goes, and stays anywhere else). `isNew`: whether it was put down in the step this editing is
    /// of, not there before. By default what its props say.
    func discardsWhenEditingEnds(_ shape: ShapeRecord<Props>, isNew: Bool, in context: ShapeContext) -> Bool
    /// What the step an editing session opens is called ("Edit Reference"), as a menu says Undo Edit
    /// Reference. Nil is "Typing". A step an action holds open (a placement's "Add ...") keeps the
    /// action's name.
    var editingStepName: String? { get }
    /// Whether the shape can be edited where a stand-in shows it (`editor.beginEditing(_:through:)`): its editing view writes
    /// through `EditContext.update` and reads `EditContext.shape`, which reach it on whichever board it is. A kind whose editor
    /// reads and writes only the board shown (the rows written as lines) answers false, and is never edited through a mirror
    /// (`beginEditing(_:through:)` returns false, so what asks first, Return on a mirror, finds nothing to open). Default true.
    var editsThroughStandIn: Bool { get }
    /// Whether opening a shape of the kind edits it: Return, a double-click, a click on the only one selected. False for a kind
    /// edited only as it's put down, where opening one means something else or nothing: a frame's name is typed as it lands, and
    /// Return on it goes into it. What opens shapes asks it (Selection's `canOpen`); `editor.beginEditing` doesn't. Default true.
    var opensByEditing: Bool { get }
    /// Whether a shape that can't be changed, locked or on a read-only board, opens where it's pressed all the same, for its words
    /// to be read and copied there: the view is then one that writes nothing. `point` is the press in world units, nil for none.
    /// Default false: editing it is refused.
    func opensToRead(_ shape: ShapeRecord<Props>, at point: CGPoint?, in context: ShapeContext) -> Bool
}

extension Editable {
    public func discardsWhenEditingEnds(_ props: Props) -> Bool { false }
    public func discardsWhenEditingEnds(_ shape: ShapeRecord<Props>, isNew _: Bool, in _: ShapeContext) -> Bool { discardsWhenEditingEnds(shape.props) }
    public var editingStepName: String? { nil }
    public var editsThroughStandIn: Bool { true }
    public var opensByEditing: Bool { true }
    public func opensToRead(_ shape: ShapeRecord<Props>, at point: CGPoint?, in context: ShapeContext) -> Bool { false }
}

extension Editable where Props: BoxShapeProps {
    public func editingFrame(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGRect? { shape.frame }
}

extension Editable where Self: LaidOutBox {
    public func editingFrame(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGRect? { context.frame(of: shape) }
}

@MainActor
public struct EditingView {
    public let view: NSView
    public let firstResponder: NSResponder
    public init(view: NSView, firstResponder: NSResponder) {
        self.view = view
        self.firstResponder = firstResponder
    }
}

/// An editing view's way back into the document.
@MainActor
public struct EditContext<Props: ShapeProps> {
    public let shapeID: ShapeID
    /// Where editing began, in world units: the press `editor.beginEditing(_:at:)` was given, so a
    /// view can put its selection there (the character pressed). Nil when what began it didn't say
    /// (Return, a placement): the view chooses, as it always has.
    public let startPoint: CGPoint?
    /// How many clicks that press was: 2 for a double-click (Selection's), where a text view selects
    /// the word pressed; else 1.
    public let startClickCount: Int
    weak var editor: CanvasEditor?

    init(shapeID: ShapeID, startPoint: CGPoint?, startClickCount: Int, editor: CanvasEditor) {
        self.shapeID = shapeID
        self.startPoint = startPoint
        self.startClickCount = startClickCount
        self.editor = editor
    }

    /// Changes the shape in a transaction, on whichever board it is (edited through a stand-in, it's on another:
    /// `transaction.update(inFile:)`). Does nothing once the shape is gone. While the shape is being edited, what it
    /// commits is the editing session's undo step ("Typing"), made on the board shown.
    public func update(_ change: (inout Props) -> Void) {
        editor?.transact(nil, coalescing: nil, origin: .editing) { $0.update(inFile: shapeID) { $0.modify(as: Props.self) { change(&$0.props) } } }
    }

    /// Changes the shape's added values (or anything else of the file a view's commit is for) in a transaction, as
    /// `update` changes its props: part of the editing session's step, which `name` names where nothing else has (a
    /// group the session began in, an earlier commit of it), as a menu says Undo Name Relationship Type. The shape is
    /// `transaction.update(inFile: shapeID) { … }`'s to change: it's on another board while it's edited through a
    /// stand-in. Does nothing once the session has ended.
    public func transact(_ name: String? = nil, _ body: (inout Transaction) -> Void) {
        guard let editor, editor.editingShapeID == shapeID else { return }
        editor.transact(name, coalescing: nil, origin: .editing) { body(&$0) }
    }

    /// Ends this editing session: nothing once it has ended, or another has begun, so a view may
    /// end it a turn later (as the keyboard leaves it).
    public func end() {
        guard let editor, editor.editingShapeID == shapeID else { return }
        editor.endEditing()
    }

    /// Ends this editing session, taking away the shape it was put down with: Escape with nothing typed in a shape that is only
    /// there to be named. In the session's step, so one just placed nets to nothing and leaves none. A shape that holds anything,
    /// on its board or in it, stays, as `end()` leaves it.
    public func endTakingBack() {
        guard let editor, editor.editingShapeID == shapeID else { return }
        editor.endEditing(takingBack: true)
    }

    /// The shape as it is now: what something other than typing wrote shows here (a language
    /// model's answer landing). It reads the document, which an observation hears change with
    /// every commit, so a view that waits for one write observes what says it's coming instead.
    /// Nil once it's gone.
    public var shape: ShapeRecord<Props>? { editor?.shape(inFile: shapeID)?.typed(as: Props.self) }

    /// Where the editing view is laid over the shape now (`Editable.editingFrame`), in world units:
    /// the origin of the view's coordinates. In the shape's own board's world units, which, edited through a stand-in,
    /// aren't the board shown's (`editor.editingFrame` is where the view is there). Nil once the shape is gone.
    public var frame: CGRect? { editor?.editingFrame(of: shapeID) }

    /// Brings `rect` into view (a caret's, where text is typed past the window's edge: a note
    /// growing downward with what's typed), moving the camera at once, by as little as it takes, into
    /// the part of the view the host leaves clear, 16 points in from its edges; no zoom, and no undo
    /// step. `rect` is in the editing view's coordinates: world units, with the shape's editing frame
    /// at their origin, as the view's bounds are. Nothing while a press is under way. With `skippingNudges`, a rect already
    /// wholly in the clear view is left where it is when the pan would be under `Style.leastKeepInViewPan`: for what a
    /// pick or a step to another line changes at once, which a few points of pan would only move the board for; never for a
    /// caret typed toward the edge, which is followed by each character.
    public func keepInView(_ rect: CGRect, skippingNudges: Bool = false) { editor?.keepInView(rect, of: shapeID, skippingNudges: skippingNudges) }

    /// The pointer is on part of the view that has a popover (its anchor in the view's coordinates,
    /// as `keepInView`'s rect is), or on nothing that has one (nil), as `editor.hoverPopover` hears
    /// it from the select tool over the canvas, which doesn't hear the pointer over the editing
    /// view. Nothing once this session has ended.
    public func hoverPopover(_ popover: CanvasPopover?) {
        guard let editor, editor.editingShapeID == shapeID else { return }
        guard let popover, let box = editor.editingFrame(of: shapeID) else {
            editor.hoverPopover(nil)
            return
        }
        var inWorld = popover
        inWorld.anchor = editor.shownOnBoard(popover.anchor.offsetBy(dx: box.minX, dy: box.minY))
        editor.hoverPopover(inWorld)
    }
}

extension EditContext {
    /// One of the editor's services, as the detail panel's, the table of contents' and adornments'
    /// contexts lend them: what an editing view needs besides its own shape (a completion list's
    /// candidates). Nil if no installed plugin registers it, or the editor is gone.
    public func service<S: EditorService>(_: S.Type) -> S? { editor?.service(S.self) }

    /// The editor's registry, for what the shape's kind says of itself (its symbol, how its title looks). Nil once the editor is gone.
    public var registry: Registry? { editor?.registry }
}

/// Moved by its own rules instead of by its frame when a `TranslatingSession` moves it (a kind
/// without a box needs this to move at all; one with both uses this). When the drag starts, the
/// core calls `beginTranslation` once for each such shape, all in one transaction that commits
/// before the first move. On every drag event it then runs the returned translation, inside that
/// event's single transaction, after every moving box has moved. Escape puts every moved shape
/// back as it was before `beginTranslation`.
public protocol CustomTranslation: ShapeDefinition {
    /// `moving` is every shape being moved, this one included. A change made in `transaction`
    /// (arrows make bound ends precise) commits on its own, before anything moves.
    func beginTranslation(of shape: ShapeRecord<Props>, movingWith moving: Set<ShapeID>,
                          in transaction: inout Transaction) -> ShapeTranslation<Props>
}

/// One shape's part in one translation: `move(delta, &shape, shapes)` runs on every drag event.
/// - `delta`: world units the pointer has moved since the press;
/// - `shape`: the record as it is now (after `beginTranslation` and earlier moves);
/// - `shapes`: the document mid-transaction, with this event's boxes already moved.
@MainActor
public struct ShapeTranslation<Props: ShapeProps> {
    let move: @MainActor (CGPoint, inout ShapeRecord<Props>, ShapeContext) -> Void
    public init(_ move: @escaping @MainActor (_ delta: CGPoint, _ shape: inout ShapeRecord<Props>, _ shapes: ShapeContext) -> Void) {
        self.move = move
    }
}

/// Props that hold something following from the rest, which the kind's own setters keep in step
/// (a note's height, which its setters fit to its text). A shape made from properties
/// written somewhere else, `Registry.shape(_:properties:)`, or given some of its own that way,
/// `shape(_:setting:)` (the command line's `draw`), goes through `derive` before anything else is
/// done with it, so it's in step as the setters would have left it, and so does one handed to
/// `registry.derived(_:)` (`draw`'s width alone, at the new width). A board read doesn't (a shape
/// is as it was saved), nor does a paste, nor anything a person does.
public protocol DerivedProps: ShapeDefinition {
    func derive(_ props: inout Props)
}

/// A box kind whose shapes take a frame they're given their own way, rather than as their box: what a
/// resize by hand (Selection's handles) and `canvas draw`'s `size:` give one goes through
/// `registry.sized(_:to:giving:in:)`, so the two agree. `size` writes the shape as it's given `frame`,
/// the frame it's to be laid out in, `giving` the ways the frame says (a side's handle gives one, the
/// other being as the shape is), over `context`, the shapes as the writer has them: a note takes the
/// width, keeps a height it's given as the least it is, and is as tall as its words need past it, and
/// a relationship type's pill, whose size is its name's, takes the frame as its box. A `LaidOutBox`
/// kind that adopts it is resized on the frame it's laid out in; one that doesn't is never resized by
/// hand. Conform in an extension.
public protocol CustomSizing: ShapeDefinition where Props: BoxShapeProps {
    func size(_ shape: inout ShapeRecord<Props>, to frame: CGRect, giving: SizeAxes, in context: ShapeContext)
    /// Whether the shape is resized by hand: false for one whose size isn't its own to give (a
    /// relationship type's pill, as big as its name). Default true.
    func isResizable(_ shape: ShapeRecord<Props>, in context: ShapeContext) -> Bool
    /// The ways a resize by hand gives its size: both by default; a kind whose height is its rows' gives only its width, and
    /// is resized by its corners alone (Selection's handles), so no handle sits at a side's middle, where a row's line ends.
    func resizedAxes(of shape: ShapeRecord<Props>) -> SizeAxes
}

extension CustomSizing {
    public func isResizable(_ shape: ShapeRecord<Props>, in context: ShapeContext) -> Bool { true }
    public func resizedAxes(of shape: ShapeRecord<Props>) -> SizeAxes { .both }
}

/// A box kind whose shapes are another size in a line (`ShapeContaining.contentLine`: an inbox) than anywhere else: what one is as it
/// comes into a line from somewhere else, however it comes (made there, let go on it, moved, pasted, drawn). Asked once, as the step
/// that brought it in finishes, and `canvas draw` asks the same before it places anything (`registry.fitted(_:to:)`), so the two agree.
/// Never of a shape already in the line, one that's read-only, or one whose size the step gives (`Transaction.givesSize(_:)`). A kind
/// leaves one whose size somebody chose as it is. Where it writes the frame says nothing: the line stands it. Conform in an extension.
public protocol FitsLines: ShapeDefinition where Props: BoxShapeProps {
    func fit(_ shape: inout ShapeRecord<Props>, to line: ContentLine)
}

/// Which ways a frame given to a shape gives its size (`CustomSizing`): its width, its height, or both.
public struct SizeAxes: OptionSet, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let width = SizeAxes(rawValue: 1)
    public static let height = SizeAxes(rawValue: 2)
    public static let both: SizeAxes = [.width, .height]
}

/// Painted relative to another shape instead of by document order, so bringing it to front means
/// nothing. A connector stays just above the shapes it joins (or, bound to their rows, just below the
/// lower of them: `paintsBelowAnchor`; or behind the board's shapes: `paintsBehind`); a label, above its host.
public protocol PaintOrderAnchored: ShapeDefinition {
    /// Paint just above this shape; nil (or a shape that isn't there) paints above everything.
    /// It must follow from the shape's own props and the document's order (which shapes there
    /// are, and where), not other shapes' props: the editor works the paint order out again only
    /// when the stack, or this shape, changes.
    func paintAnchor(of shape: ShapeRecord<Props>, in document: CanvasDocument) -> ShapeID?

    /// Painted just below its anchor instead of just above (false, by default): a connector bound to rows of cards
    /// (a key), under the lower of the cards it joins, so a card it passes covers it. As `paintAnchor`, it must follow
    /// from the shape's own props and the document's order.
    func paintsBelowAnchor(_ shape: ShapeRecord<Props>, in document: CanvasDocument) -> Bool

    /// The shapes it joins, for one painted behind the board's shapes, its anchor unasked; nil, by default, for one that isn't:
    /// a connector whose line gives way to every card it passes. It goes above every container lower in the stack than the
    /// higher of those shapes (every container, with none), whose surface would hide it, and just below the first shape over
    /// those that is no container. A card lower in the stack than one of those containers is still under it.
    func paintsBehind(_ shape: ShapeRecord<Props>) -> [ShapeID]?

    /// The shapes whose containment its anchor follows (none, by default): a connector under a card's container (a key, just
    /// above the database of its end) names its ends, so a commit that puts one of them, or a container holding one, into or out
    /// of a container places it again, and a commit that moves any other shape's containment keeps the paint list.
    func paintAnchorFollowsContainment(of shape: ShapeRecord<Props>) -> [ShapeID]
}

extension PaintOrderAnchored {
    public func paintsBelowAnchor(_ shape: ShapeRecord<Props>, in document: CanvasDocument) -> Bool { false }
    public func paintsBehind(_ shape: ShapeRecord<Props>) -> [ShapeID]? { nil }
    public func paintAnchorFollowsContainment(of shape: ShapeRecord<Props>) -> [ShapeID] { [] }
}

/// Drawn more simply zoomed out: how a shape shows in place of `render` while the canvas draws
/// skeletons (the camera's zoom under the editor's `skeletonZoom`, 35%, where text no longer
/// reads). A skeleton is what the shape is and where, less than the real view: its fills, and
/// bars where its text would be (`RenderContext.fillSkeletonText`), never text, shadows or images
/// of its own. The shape being edited is never drawn as one (its editing view is over it). A kind
/// without this gets the default, its geometry in one neutral gray
/// (`RenderContext.drawSkeleton(of:color:)`, which a skeleton may draw too, in a color of its own).
///
/// Zoomed out, a frame draws thousands, so keep it cheap: a few fills, costing about the same
/// whatever the shape holds; read the shape, its geometry (kept from frame to frame:
/// `context.shapes.geometry(of:)`), `context.zoom`, and at most what's already kept for it (a
/// board's preview, `drawBoardPreview`; what its plugin keeps of the shape), never anything that parses or
/// lays out text (a line's bar is as long as its text's columns, `SkeletonText`, say, not as its
/// measured width).
/// While skeletons are drawn, its outline (selected, hovered, the hint) is its kept geometry's, in
/// place of `indicatorPath`, which is what the default skeleton fills; a kind whose skeleton isn't
/// that outlines it its own way (`CustomSkeletonOutline`).
public protocol CustomSkeleton: ShapeDefinition {
    func renderSkeleton(_ shape: ShapeRecord<Props>, in context: RenderContext)
}

/// A skeleton outlined its own way while skeletons are drawn (selected, hovered, the hint), in
/// place of its kept geometry's outline: a kind whose skeleton isn't that says how it's outlined
/// (an arrow's arc, where its kept geometry is only three points, its start, middle and end). Found
/// once per kind, so every other kind's shape is outlined without being asked. Not asked for a
/// shape only a few pixels across, outlined by its bounds as the default skeleton is drawn. ⌘A
/// zoomed out outlines every shape in view each frame, so it costs what the skeleton does: made
/// from the shape and its kept geometry (`context.geometry(of:)`), nothing worked out again. And
/// it's stroked, where a rect's outline is filled as a ring for a fraction of that: leave it out
/// for a skeleton that differs from a rect geometry only by corners rounded a pixel or two at
/// these zooms.
public protocol CustomSkeletonOutline: CustomSkeleton {
    /// What `renderSkeleton` draws, so the outline and the skeleton agree; nil for its kept
    /// geometry's outline, as a kind without this has.
    func skeletonIndicatorPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath?
}

/// A kind drawn as a line (an arrow), saying how wide: what the core covers a tinted outline
/// (`Outlines.tinted`, a plugin's own colors) of such a shape to. An open shape's outline is a
/// couple of view points along its middle, wider than the line where the line is thin on screen and
/// a stripe down the middle of it where it's thick (an arrow's 3.5 units are 7 view points at 200%).
/// With this the core strokes a tinted outline of an open shape of the kind, drawn in full, as
/// wide as the line is on screen and a point more, round, so it covers the line and what the line
/// is drawn with (an arrow's heads are part of its outline); zoomed out, where shapes are
/// skeletons, it's the plain width. Only tinted outlines cover: the selection's and a hover's stay
/// as thin as they are. A kind whose outline has more in it than the line (an arrow's has the frame
/// round its words) says the line by itself too, for a tinted outline that lights only that
/// (`TintedOutlines.linesAlone`), and for one in dashes, which stands in for the line. Found once per
/// kind (`registry.strokedShapes`), so no other kind's shape is asked.
public protocol StrokedShape: ShapeDefinition {
    /// How wide `render` strokes the shape's line, in world units: what its outline is stroked to
    /// cover, so it follows the shape's own line (an arrow says its stroke width, whatever its
    /// props). Asked each frame of each tinted shape of the kind in view, so read the shape and
    /// nothing worked out again.
    func lineWidth(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGFloat

    /// The line and what it's drawn with (an arrow's heads), without what else the shape's outline has;
    /// its outline (`indicatorPath`), for a kind that says nothing.
    func linePath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath

    /// The line alone, from its start to its end, whole where its words lie on it and without its heads: what something that goes
    /// along it (a pen's ink) goes by. `linePath`, for a kind that says nothing.
    func bodyPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath

    /// What the line is drawn with at its ends (an arrow's heads), each a subpath; none, for a kind that says nothing.
    func endsPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath
}

extension StrokedShape {
    public func linePath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath { indicatorPath(of: shape, in: context) }
    public func bodyPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath { linePath(of: shape, in: context) }
    public func endsPath(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGPath { CGMutablePath() }
}

/// Props bound to other shapes (a connector's ends, a label's host). Every kind whose props are
/// bound to a shape adopts it, since the core and plugins keep those bindings right through it:
/// deleting a shape lets go of it in every shape bound to it, and a copy is bound to the copies of
/// the shapes its original was bound to and lets go of the rest (pasting). A binding's shape must
/// be on the board. A name that may outlive its shape (a mention in text) is a value instead,
/// `ShapeNaming`, which a copy renames and a deletion never looks for; a kind whose props only
/// name shapes doesn't adopt this. A kind that holds shapes' ids with neither goes on holding one
/// once its shape is gone, and a copy goes on holding the original's. A kind whose props hold no
/// shape's id needs nothing.
public protocol ShapeReferencing: ShapeDefinition {
    /// The props, with every shape they're bound to passed through `map`: bound to the shape `map`
    /// returns instead, or, where it returns nil, let go of as though that shape were being deleted
    /// (an arrow's end stays where it's drawn: where it is in `context`, which still has the shape).
    /// Nil when it can't let go of one: a shape `context` doesn't have, which it can't tell how to
    /// do without (an arrow can't tell where that end is drawn). A deletion then leaves the props
    /// as they were, and a copy leaves the shape out.
    func remappingReferences(of shape: ShapeRecord<Props>, _ map: (ShapeID) -> ShapeID?, in context: ShapeContext) -> Props?
    /// The parts of shapes it's bound to (an arrow's end at a row), each with its shape: what a part taken out or moved
    /// reaches (`Transaction.removeParts`, `moveParts`). None unless the kind binds parts.
    func boundParts(of shape: ShapeRecord<Props>) -> [PartAddress]
    /// The props with every part it's bound to passed through `move`: bound to where `move` says instead (a part of
    /// another shape on the board, or a shape as a whole, part nil). Nil when nothing changed, as for a kind that binds
    /// no part.
    func movingParts(of shape: ShapeRecord<Props>, _ move: (PartAddress) -> PartAddress) -> Props?
}

extension ShapeReferencing {
    public func boundParts(of shape: ShapeRecord<Props>) -> [PartAddress] { [] }
    public func movingParts(of shape: ShapeRecord<Props>, _ move: (PartAddress) -> PartAddress) -> Props? { nil }
}

/// Each shape of this kind takes the shapes bound to it (`ShapeReferencing`: an arrow's ends) along: deleting it
/// deletes them, but a read-only one, which lets go where it's drawn as it does for any kind; and copying it
/// copies those bound only to shapes copied with it (`ShapeContext.takenAlong(by:)`). Nothing to implement: a
/// kind adopts it in an extension, and the core's deletion and Clipboard's copy do the rest. A kind that
/// doesn't keeps tldraw's rule (an arrow bound to a deleted shape stays, free at that end), so a concern that
/// wants its shapes' arrows to go with them opts in, and no other kind's delete changes. What a delete took
/// along is the transaction's to say (`Transaction.deletedAlong`), so its step is named for it.
public protocol TakesBoundShapes: ShapeDefinition {}

/// Each shape of this kind has parts other shapes may one day address: its rows (a table's columns). The one source
/// of what they are: a picker, a pill, Find and VoiceOver read them here, so they say a row alike. Pure, from the
/// record, so it's read for a shape on any board. Where each is drawn is the kind's geometry's
/// (`ShapeGeometry.parts`), worked out with the rest. Conform in an extension.
public protocol PartedShape: ShapeDefinition {
    /// Its parts, in reading order: each one's id (the shape's own, kept by a copy), name, kind word, lead and
    /// whether it stands alone.
    func parts(of shape: ShapeRecord<Props>) -> [PartName]
    /// The props with these parts taken out, the rest as they were: what a writer that names rows by their ids alone takes a
    /// row out with (`canvas draw`'s `delete "orders".legacy_note`), which then hands them to `Transaction.removeParts`. Nil
    /// (the default) when it has none of them, or the kind's parts are taken out only by its own writer.
    func removing(_ parts: Set<PartID>, from shape: ShapeRecord<Props>) -> Props?
    /// Whether every shape of this kind is all its one row (`PartName.isItsShape`: an endpoint taken out of its API), a fact of the
    /// kind, so what shows or follows the shape as a whole as that row asks the kind and reads no parts of any other. False by default.
    var isAllItsOneRow: Bool { get }
}

extension PartedShape {
    public var isAllItsOneRow: Bool { false }
    public func removing(_ parts: Set<PartID>, from shape: ShapeRecord<Props>) -> Props? { nil }
}

/// A kind whose shapes have places a hover tells apart that are no rows of theirs: a page's sections, each with what its words
/// point to. A pointer on one hovers it (`editor.hoveredRow`), an edge at one is followed from it and marked on it
/// (`Registry.standsAlone(part:of:)`), and nothing else hears of them: they are no `PartedShape`'s, so nothing lists, names, binds,
/// mentions or draws them. Each is where the kind's geometry says (`ShapeGeometry.parts`), with no arrow's end there
/// (`PartFrame.isConnectable` false).
public protocol PointedShape: ShapeDefinition {
    /// The places, in reading order: each one's id (from what it says, so it's found again), name and kind word.
    func pointedRows(of shape: ShapeRecord<Props>) -> [PartName]
}

/// Each shape of this kind owns a board, one under the board it's on: kept in the file under its id
/// (`BoardID(owner:)`, `CanvasFile.children`), not in its props. The core keeps a board with the
/// shape whose id keys it, whatever that shape's kind; this says which kinds' shapes own theirs, so
/// which boards are there to show. Its schema says so (`x-canvas-board`).
public protocol BoardOwning: ShapeDefinition {}

/// Each shape of this box kind contains shapes on its own board (a frame): a shape it holds names it
/// as its container (`AnyShapeRecord.container`, set in a transaction, `setContainer`), which isn't
/// in any schema. Nothing to implement: the core moves what a container holds with it, paints it
/// above it, holds it read-only while the container is, lets go of it into the container's own
/// container when the container is deleted, and keeps what's put down from sitting across a
/// container's edge (`Transaction.settle`). Only box kinds hold, and are held.
public protocol ShapeContaining: ShapeDefinition where Props: BoxShapeProps {
    /// Whether one put down or resized takes in what it lands on (`Transaction.settle(container:)`). One that doesn't
    /// keeps what's already in it in or out as that does, and leaves every other shape where it is. True by default.
    var takesInWhatItLandsOn: Bool { get }
    /// What of its box its contents are kept out of (a line of buttons along its foot): what's put down in it comes to
    /// rest clear of these as it does of its edge, and it grows to keep them clear. None by default.
    var contentInsets: ContentInsets { get }
    /// The room kept round what's put down in it, for a kind in which nothing put down lies on what's there already: one that would
    /// goes to the nearest place that's clear, and the container grows to hold it where that's past it. Such a container takes what's let go
    /// on it whatever its size, and grows to it. Nil by default: they may overlap.
    var contentSpacing: ContentSpacing? { get }
    /// The line its contents stand in, one under another from its top, for a kind that puts them in order rather than leaving
    /// them where they're put: the front-most at the top, so their order is the stack's and nothing else is kept. It's as big as
    /// the line, no more and no less, takes what's let go on it whatever its size, and each step that touches it puts the line
    /// right again (`Transaction.makeRoom()`). Nil by default: they lie where they're put.
    var contentLine: ContentLine? { get }
}

extension ShapeContaining {
    public var takesInWhatItLandsOn: Bool { true }
    public var contentInsets: ContentInsets { .none }
    public var contentSpacing: ContentSpacing? { nil }
    public var contentLine: ContentLine? { nil }
}

/// The room round a shape that's moved clear of the others in its container (`ShapeContaining.contentSpacing`), in world units.
public struct ContentSpacing: Hashable, Sendable {
    /// Between two side by side, and between one and another over it.
    public var beside: CGFloat
    public var below: CGFloat
    /// Over each, where its name stands: on another, that covers it too.
    public var over: CGFloat
    /// Between it and the container's sides, past what the container keeps its contents out of (`ShapeContaining.contentInsets`).
    public var edges: ContentInsets

    public init(beside: CGFloat, below: CGFloat, over: CGFloat = 0, edges: ContentInsets = .none) {
        self.beside = beside
        self.below = below
        self.over = over
        self.edges = edges
    }
}

/// Strips along the sides of a container's box that its contents are kept out of, in world units
/// (`ShapeContaining.contentInsets`).
public struct ContentInsets: Hashable, Sendable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }

    public static let none = ContentInsets()
}
