import AppKit
import CoreGraphics
import Geometry

/// A card's view that says what VoiceOver calls the card as it is now, for one whose name changes while it shows
/// (the command bar's, with what is typed): asked as VoiceOver asks, in place of `CanvasCard.accessibilityLabel`,
/// which is what it is called as it opens.
@MainActor
public protocol CardAccessibilityLabeling: AnyObject {
    var cardAccessibilityLabel: String? { get }
}

/// A plugin's view shown under a rect of the board: sized in view points, following the camera, taking
/// clicks and keys. A row of a plugin's that holds more than a row can show opens into one.
/// The core knows nothing of what is in it: the host (`CanvasView`) frames the view and gives it the
/// keyboard, and the editor closes it as the person goes on to something else. One shows at a time
/// (`CanvasEditor.card`), over the editing view and everything else the canvas hosts but a popover.
@MainActor
public struct CanvasCard {
    /// What it is about, as its plugin knows it. Also the coalescing key of its undo step.
    public let id: AnyHashable
    /// The shape it hangs from, if one: it closes when that shape leaves the board or is drawn as a skeleton
    /// (unless it `showsZoomedOut`).
    public let shape: ShapeID?
    /// The rect it hangs from, world units: under it, or over it (`placement`).
    public internal(set) var anchor: CGRect
    /// How it stands by that rect now: asked each time it is laid out, so what grows with the zoom can say so.
    public var placement: Placement { place() }
    private let place: @MainActor () -> Placement
    /// The plugin's view. The host frames it; it pads and scrolls itself.
    public let view: NSView
    /// What gets the keyboard as it shows. Nil: the keyboard stays where it is.
    public let firstResponder: NSResponder?
    /// What gets the keyboard back as it closes, if it had it: a line of the editing view that opened it (a row's, whose field
    /// moves among its rows). Nil, or one no longer in the window: the editing view's first responder, else the canvas.
    public let returnsKeyboardTo: NSResponder?
    /// The step its commits are, from show to close (`transact(coalescing: id)`). Nil: it holds none.
    public internal(set) var stepName: String?
    /// Shown inside a press (or any action): the step that action made stays open when it ends, as the
    /// card's, so what the card commits is part of it, one Undo for both, after the card closes.
    /// The step keeps the action's name, or the card's where the action named nothing (the menu would read a bare "Undo"). A press
    /// that commits something as the card opens (a list's first row tried on the board) needs it, or the step closes at the release,
    /// taking what the card does back with it. Needs a `stepName`; a card shown outside an action is as any card.
    public let adoptsPress: Bool
    /// Not about what a shape draws (the command bar, which acts on the selection): it shows and stays
    /// at any zoom. False: refused, and closed `.skeleton`, while its shape is drawn as a skeleton (with
    /// no shape, while the board is), since every other card shows what a shape holds, which a skeleton
    /// shows none of.
    public let showsZoomedOut: Bool
    /// What VoiceOver calls it ("Fields of Checkout"); the host names its box with it. Nil: "Card".
    public internal(set) var accessibilityLabel: String?
    /// The size it wants, in view points, no larger than `room`. Asked each time it is laid out.
    public let size: @MainActor (_ room: CGSize) -> CGSize
    /// Whether a press at a world point on the canvas, outside the card, is one its plugin takes (a click on the board that writes into a
    /// field): the card stays up. Asked without side effects, as the press arrives.
    public let claimsPress: (@MainActor (_ world: CGPoint) -> Bool)?
    /// A press it claimed: what its plugin does with it. The press goes no further, so no tool hears it.
    public let pressed: (@MainActor (_ world: CGPoint) -> Void)?
    /// Shapes not on the board drawn while it shows, over the board's shapes as a drag's are (`Session.ghosts`): the connection a drag
    /// let go of, which the list it opened may yet finish. One bound to a shape of the board is drawn at it. Asked each frame; each under
    /// an id none of the board's has.
    public let ghosts: @MainActor () -> [AnyShapeRecord]
    /// Where it is, beside the rect it hangs from.
    public enum Placement: Equatable, Sendable {
        /// Under it, left edges together, in the bubble every card has: over it where there is more room there.
        case under
        /// Laid over it, as a field over the words it changes: its left edge `leading` view points before the rect's, its first `line` view
        /// points (a line of text with the box round it) centered on the rect, and whatever more there is of it below that. No bubble:
        /// the view draws its own box, to its edges.
        case over(leading: CGFloat, line: CGFloat)
    }

    /// Called once, after it is taken down and the keyboard is back where it was. Closed because a commit took
    /// its shape (`.shapeGone`), it's called as that commit is delivered, so it may not change the file: a
    /// write in answer waits a turn (`editor.scheduler`).
    public let didClose: @MainActor (CanvasCardClosing) -> Void

    public init<ID: Hashable & Sendable>(id: ID, about shape: ShapeID? = nil, anchor: CGRect, placement: @autoclosure @escaping @MainActor () -> Placement = .under, view: NSView,
                                         firstResponder: NSResponder? = nil, returnsKeyboardTo: NSResponder? = nil, stepName: String? = nil,
                                         adoptsPress: Bool = false, showsZoomedOut: Bool = false, accessibilityLabel: String? = nil,
                                         size: @escaping @MainActor (CGSize) -> CGSize,
                                         claimsPress: (@MainActor (CGPoint) -> Bool)? = nil, pressed: (@MainActor (CGPoint) -> Void)? = nil,
                                         ghosts: @escaping @MainActor () -> [AnyShapeRecord] = { [] },
                                         didClose: @escaping @MainActor (CanvasCardClosing) -> Void = { _ in }) {
        self.id = AnyHashable(id)
        self.shape = shape
        self.anchor = anchor
        place = placement
        self.view = view
        self.firstResponder = firstResponder
        self.returnsKeyboardTo = returnsKeyboardTo
        self.stepName = stepName
        self.adoptsPress = adoptsPress
        self.showsZoomedOut = showsZoomedOut
        self.accessibilityLabel = accessibilityLabel
        self.size = size
        self.claimsPress = claimsPress
        self.pressed = pressed
        self.ghosts = ghosts
        self.didClose = didClose
    }
}

/// Why a card closed.
public enum CanvasCardClosing: Sendable, Equatable {
    /// `closeCard()`, by its plugin.
    case asked
    /// Another card was shown.
    case replaced
    /// A press on the canvas or anywhere in the window, outside it and the rect it hangs from.
    case pressedElsewhere
    /// Editing began or ended.
    case editing
    /// Another board shown, or a file put in place.
    case board
    /// Undo or redo.
    case undo
    /// Its shape is drawn as a skeleton now.
    case skeleton
    /// A commit took its shape off the board.
    case shapeGone
    /// Its anchor is out of the view.
    case leftView
}

extension CanvasEditor {
    /// The card showing, if one is: what the host shows.
    public var card: CanvasCard? { shownCard }

    /// Shows it, in place of any other (which hears `.replaced`, before this one shows), and the host is
    /// told once. False, showing
    /// nothing and leaving any card showing as it is: its shape is not on the board shown, or, for a
    /// card that doesn't show zoomed out (`showsZoomedOut`), is drawn as a skeleton (`drawsSkeleton(of:)`);
    /// with no shape, while `drawsSkeletons`. A shape being edited is drawn in full at any zoom, so a
    /// card on it shows.
    ///
    /// With a `stepName` its commits are one undo step from now until it closes: commit with
    /// `transact(nil, coalescing: card.id)`, outside any action (inside a press or a group a commit is
    /// that action's). A card shown inside a press (a face's click) holds the step for what is
    /// committed after the release, as a step of its own; one that `adoptsPress` holds the press's step
    /// itself, open past the release, so the press's changes and the card's are one Undo, once the card
    /// closes (while it has the keyboard, the Undo is its text field's). A commit from anywhere else
    /// ends that step and is a step of its own; the card's next commit makes another by the same name.
    @discardableResult
    public func showCard(_ card: CanvasCard) -> Bool {
        if let shape = card.shape {
            guard document[shape] != nil, card.showsZoomedOut || !drawsSkeleton(of: shape) else { return false }
        } else if drawsSkeletons, !card.showsZoomedOut {
            return false
        }
        letWaitingShapesGo()
        // The one it replaces is taken down without telling the host, which hears of the new one.
        if let old = shownCard {
            shownCard = nil
            showsBoardCard = false
            undoHistory.letGo()
            old.didClose(.replaced)
        }
        shownCard = card
        showsBoardCard = card.shape == nil
        if let name = card.stepName { undoHistory.keep(card.id, named: name, adopting: card.adoptsPress) }
        delegate?.editorCardDidChange(self)
        setNeedsDisplay()
        return true
    }

    /// Takes the card down, if one shows: `didClose(.asked)`.
    public func closeCard() { closeCard(.asked) }

    /// The host's, and the editor's own, with the reason: the keyboard is given back, the step it held
    /// closed, and then the plugin hears, last, so it acts on a settled editor.
    @_spi(Host) public func closeCard(_ reason: CanvasCardClosing) {
        guard let card = shownCard else { return }
        shownCard = nil
        showsBoardCard = false
        undoHistory.letGo()
        delegate?.editorCardDidChange(self)
        setNeedsDisplay()
        card.didClose(reason)
    }

    /// The card showing is under `anchor` now (its row moved). Nothing, for the same rect; closes it if
    /// that is out of the view.
    public func moveCard(to anchor: CGRect) {
        guard var card = shownCard, card.anchor != anchor else { return }
        card.anchor = anchor
        shownCard = card
        cardFollowsCamera()
        if shownCard != nil { delegate?.editorCardDidChange(self) }
    }

    /// Its content wants another size: the host lays it out again.
    public func cardDidResize() {
        guard shownCard != nil else { return }
        delegate?.editorCardDidChange(self)
    }

    /// What VoiceOver calls the card showing is another now (its row was renamed): the host names its box again. Nothing, for
    /// the same label.
    public func setCardLabel(_ label: String?) {
        guard var card = shownCard, card.accessibilityLabel != label else { return }
        card.accessibilityLabel = label
        shownCard = card
        delegate?.editorCardDidChange(self)
    }

    /// The step the card holds from now: nil holds none. Changing it closes the step it held.
    public func setCardStep(_ name: String?) {
        guard var card = shownCard else { return }
        undoHistory.letGo()
        card.stepName = name
        shownCard = card
        if let name { undoHistory.keep(card.id, named: name) }
    }

    /// Whether a press at a world point is on the rect the card hangs from: that rect is the card's own
    /// ground, so the press doesn't close it, and the plugin that showed it hears its own click.
    func pressIsOnCard(_ world: CGPoint) -> Bool { shownCard?.anchor.contains(world) == true }

    /// Whether the card takes a press at a world point outside it: its plugin says so (`claimsPress`).
    @_spi(Host) public func cardClaimsPress(at world: CGPoint) -> Bool { shownCard?.claimsPress?(world) == true }

    /// The camera, the zoom level or the view moved, or the card's anchor did: the card closes when
    /// its shape is drawn as a skeleton (but one that `showsZoomedOut`), or its anchor is out of the view, as the caret list closes
    /// when its anchor leaves the visible text. An empty viewport (a test that gave no size) closes
    /// nothing. The anchor is judged where the camera is headed (`cameraTarget`), as a reveal judges the shapes it brings
    /// into view: a card opened on a shape the camera is gliding to stays open through the glide. Asked while a change is
    /// delivered (a service moved the card), it waits for the change to be over, since a card closing is a plugin writing what
    /// it took in, which nothing may do then.
    func cardFollowsCamera() {
        cardFollowAsked = isDelivering
        guard !cardFollowAsked, let card = shownCard else { return }
        if !card.showsZoomedOut, card.shape.map(drawsSkeleton(of:)) ?? drawsSkeletons { return closeCard(.skeleton) }
        let view = unobscuredViewport
        if !view.isEmpty, !view.intersects(cameraTarget.toView(card.anchor)) { closeCard(.leftView) }
    }
}
