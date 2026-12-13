import AppKit
import Canvas
import Observation
import Palette

// What is lit while somebody looks at an answer. Which values are, and how much, is said here by whoever works it out; each is
// drawn lit by the plugin that draws the value, in one look (`FormulaMarkLook`), so nobody draws another's words over again.

/// What a value has to do with the answer somebody looks at, and how much.
public struct FormulaMark: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        /// The answer itself.
        case answer
        /// Read for it.
        case read
        /// Turned away by a test, or with nothing to give.
        case left
        /// One of a loop's, or the one the answer waits for.
        case trouble
        /// An answer standing quietly while the formula that gives it is emptied: it is kept until Return takes it away.
        case faint
    }

    public let part: Part
    /// 1 where it is all of it; less the further it is from the answer, or the less it had to do with it.
    public let strength: CGFloat

    public init(_ part: Part, strength: CGFloat = 1) {
        self.part = part
        self.strength = strength
    }
}

/// The id of the part of a shape that is the pill saying the formula of an answer (`ShapePart.id`, which follows the answer's own).
public struct FormulaPillStop: Hashable, Sendable {
    public let answer: FormulaCell
    public init(_ answer: FormulaCell) { self.answer = answer }
}

/// The pill that says the formula of the answer the keys are on, where a shape's parts take it in after the answer.
public struct FormulaPillPlace: Sendable {
    public let answer: FormulaCell
    /// Where it stands, in world units.
    public let rect: CGRect
    /// What VoiceOver says of it: `Formula of average order, avg(orders.total)`.
    public let title: String

    public init(answer: FormulaCell, rect: CGRect, title: String) {
        self.answer = answer
        self.rect = rect
        self.title = title
    }
}

/// The values lit on the board, and the one the keyboard is on (`editor.formulaLight`).
@MainActor
@Observable
public final class FormulaLight {
    @ObservationIgnored private weak var editor: CanvasEditor?

    /// What is lit: set by whoever lights it, read by whoever draws a value (`CanvasEditor.formulaMark(of:)`). The canvas is drawn
    /// again as it changes; a view over the canvas observes it.
    public var marks: [FormulaCell: FormulaMark] = [:] {
        didSet { if marks != oldValue { editor?.setNeedsDisplay() } }
    }

    /// The value that has the keyboard where the canvas doesn't know of it: a row of a note being edited. Set by whoever has the
    /// rows; a shape's part says its own (`ShapePart`, whose id is the `FormulaCell`).
    public var focused: FormulaCell?

    /// Goes over what the formula of the answer looked at reads, one name at a time, as the pointer on a name in it does. Set by
    /// whoever lights the board.
    @ObservationIgnored public var steps: (@MainActor (_ offset: Int) -> Bool)?

    /// What Return on an answer that has the keyboard, or a press on its part, does: it says whether there was something to do. Set by
    /// whoever lights the board, which knows what an answer leads to (the arrow that closes a loop).
    @ObservationIgnored public var presses: (@MainActor (_ cell: FormulaCell) -> Bool)?

    /// What the pill of the answer says, the formula that gives it: the stop after the answer that Return opens (`pillWords(of:)`).
    /// Nil where the answer has no pill to open (no formula to say, a loop that an arrow closes). Set by whoever lights the board.
    @ObservationIgnored public var pillSays: (@MainActor (_ cell: FormulaCell) -> String?)?

    /// Opens the formula the pill of an answer says, over the pill, as a press on the pill does; false where nobody writes it.
    @ObservationIgnored public var opensPill: (@MainActor (_ cell: FormulaCell, _ closed: @escaping @MainActor (FormulaOpeningClose) -> Void) -> Bool)?

    /// The pill of the answer the keys are on in a shape, as it stands now; nil for none. Set by whoever lights the board.
    @ObservationIgnored public var pillPlace: (@MainActor (_ shape: ShapeID) -> FormulaPillPlace?)?

    /// The keyboard is on the pill of the answer `focused` is, which draws it has the keyboard. Set by whoever has the rows; a shape's
    /// part says its own (`FormulaPillStop`).
    public var pillFocused = false {
        didSet { if pillFocused != oldValue { editor?.setNeedsDisplay() } }
    }

    /// Opens a value or a formula to be written over where it stands (`open(_:)`). Set by whoever has the field they are written in.
    @ObservationIgnored public var opens: (@MainActor (FormulaOpening) -> Bool)?

    /// What is being written, and the room its field takes; nil while no field is open. Set by whoever has the field; whoever draws the
    /// words it is over is told (`onWriting(_:)`).
    public var writing: FormulaWriting? {
        didSet {
            guard writing != oldValue else { return }
            for shape in Set([oldValue, writing].compactMap { $0?.cell.shape }) { for body in writingListeners { body(shape) } }
            editor?.setNeedsDisplay()
        }
    }

    @ObservationIgnored var writingListeners: [@MainActor (ShapeID) -> Void] = []

    init(editor: CanvasEditor) { self.editor = editor }

    /// What ← and → do on an answer that has the keyboard (-1 and 1). False where there is no name that way: the key goes on.
    public func step(by offset: Int) -> Bool { steps?(offset) ?? false }

    /// The formula the pill of this answer says, which is a stop after the answer (Tab, then Return); nil where there is none.
    public func pillWords(of cell: FormulaCell) -> String? { pillSays?(cell) }

    /// Return on the pill stop of an answer: its formula opened over the pill, `closed` told how it ended.
    public func openPill(of cell: FormulaCell, closed: @escaping @MainActor (FormulaOpeningClose) -> Void = { _ in }) -> Bool {
        opensPill?(cell, closed) ?? false
    }

    /// What Return does on this answer: false where nobody has anything to do with it.
    public func press(_ cell: FormulaCell) -> Bool { presses?(cell) ?? false }
}

extension FormulaLight: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        if let cell = focused, editor.shape(inFile: cell.shape) == nil { focused = nil }
    }
}

extension CanvasEditor {
    /// What is lit while somebody looks at an answer; nil without `FormulasPlugin`.
    public var formulaLight: FormulaLight? { service(FormulaLight.self) }

    /// How a value is lit; nil for one that isn't.
    public func formulaMark(of cell: FormulaCell) -> FormulaMark? { formulaLight?.marks[cell] }
}

/// How a lit value looks: the box round its words, and what the words are drawn in over it. In the units of the words, which it
/// grows and shrinks with.
@MainActor
public struct FormulaMarkLook {
    public let fill: CGColor?
    public let line: CGColor
    public let lineWidth: CGFloat
    /// What the words are drawn in; nil for their own ink.
    public let ink: CGColor?
    /// What the quiet ones are (`=`, `no orders`); nil for their own.
    public let quietInk: CGColor?

    /// The purple of what led to an answer, on a light ground and on a dark one: what points to a shape is lit in it too.
    nonisolated static let light = RGB(hex: 0x8C21A4)
    nonisolated static let dark = RGB(hex: 0xB851FD)
    public nonisolated static let tone = Tone(light: light, dark: dark)
    public static let color = NSColor(tone)

    /// How far the box stands out from the words, to each side.
    public nonisolated static let padding: CGFloat = 4
    public static let corner: CGFloat = 4
    private static let outline: CGFloat = 1.5

    /// - Parameters:
    ///   - isBlank: the value is nothing, and says so (`no orders`): its box is let through, so the words stay quiet.
    ///   - onDark: what it stands on is dark. A note's paper never is, whatever the appearance.
    public init(_ mark: FormulaMark, isBlank: Bool = false, onDark: Bool = false) {
        let purple = onDark ? Self.dark : Self.light
        switch mark.part {
        case .answer where isBlank && !onDark:
            (fill, line, lineWidth) = (Self.light.faded(0.1), Self.light.cgColor, Self.outline)
            (ink, quietInk) = (nil, Self.paperInk.faded(0.72))
        case .answer:
            (fill, line, lineWidth) = (Self.light.cgColor, Self.light.cgColor, 0)
            (ink, quietInk) = (CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0.82))
        case .read:
            let strength = mark.strength >= 0.99 ? 1 : max(0.45, mark.strength)
            (fill, line, lineWidth) = (purple.faded((onDark ? 0.22 : 0.13) * strength), purple.faded(strength), Self.outline)
            (ink, quietInk) = (nil, nil)
        case .left:
            (fill, line, lineWidth) = (nil, (onDark ? RGB(white: 1) : Self.paperInk).faded(0.45), 1)
            (ink, quietInk) = (nil, nil)
        case .trouble:
            let red = RGB(hex: onDark ? 0xFF6B60 : 0xDD2222)
            (fill, line, lineWidth) = (red.faded(0.08), red.cgColor, Self.outline)
            (ink, quietInk) = (nil, nil)
        case .faint:
            let ground = onDark ? RGB(white: 1) : Self.paperInk
            (fill, line, lineWidth) = (nil, CGColor(gray: 0, alpha: 0), 0)
            (ink, quietInk) = (ground.faded(Self.faintInk), ground.faded(Self.faintInk))
        }
    }

    private static let paperInk = RGB(white: 0.12)
    /// How much of its ink an answer keeps while its formula is emptied.
    private static let faintInk: CGFloat = 0.35

    /// Draws the box, its line just outside `rect`: the words' own with `padding` to each side, as a place gives it
    /// (`FormulaPlace.rect`).
    public func draw(around rect: CGRect, corner: CGFloat = Self.corner, in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        if let fill {
            cg.addPath(CGPath(roundedRect: rect, cornerWidth: min(corner, rect.width / 2, rect.height / 2),
                              cornerHeight: min(corner, rect.width / 2, rect.height / 2), transform: nil))
            cg.setFillColor(fill)
            cg.fillPath()
        }
        guard lineWidth > 0 else { return }
        let outer = rect.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2), round = corner + lineWidth / 2
        cg.addPath(CGPath(roundedRect: outer, cornerWidth: min(round, outer.width / 2, outer.height / 2),
                          cornerHeight: min(round, outer.width / 2, outer.height / 2), transform: nil))
        cg.setStrokeColor(line)
        cg.setLineWidth(lineWidth)
        cg.strokePath()
    }
}

extension RGB {
    fileprivate func faded(_ alpha: CGFloat) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}
