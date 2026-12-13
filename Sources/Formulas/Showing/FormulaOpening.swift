import Canvas
import CoreGraphics

// Writing a value or a formula where it stands. Whoever draws a shape's values hands a press on one, or Return, or a key typed on
// one, to whoever has the field they are written in (`FormulaLight.open(_:)`), neither knowing the other, and hears how that closed, to
// take the keyboard on from there. While a field is open over what somebody draws, they leave it the room it takes (`FormulaWriting`).

/// What stands somewhere, pressed: a value, a formula or a name to be written over, the next value of a shape to be given, a struck-out
/// answer to go back to, or how many shapes say something of their own, to go over them (`FormulaCell.Content`).
public struct FormulaOpening {
    /// What of a value is opened.
    public enum Part: Hashable, Sendable {
        /// What the slot shows, to be typed over: a value for this shape alone, or `=` and a formula for it.
        case value
        /// The formula that fills the slot: the shape's own, else the one its giver has for all of its shapes.
        case formula
    }

    public let cell: FormulaCell
    public let part: Part
    /// The words it is written over, in world units; nil for where the cell's place is (`formulaPlace(of:)`).
    public let rect: CGRect?
    /// What was typed on it, which starts the writing in place of what it says: `=`, `4`. Nil for what it says, all of it selected.
    public let typed: String?
    /// Called once it has closed, with the keyboard back where it was.
    public let closed: @MainActor (FormulaOpeningClose) -> Void

    public init(_ cell: FormulaCell, part: Part = .value, over rect: CGRect? = nil, typed: String? = nil,
                closed: @escaping @MainActor (FormulaOpeningClose) -> Void = { _ in }) {
        self.cell = cell
        self.part = part
        self.rect = rect
        self.typed = typed
        self.closed = closed
    }
}

/// How the writing ended, and so where the keyboard goes.
public enum FormulaOpeningClose: Hashable, Sendable {
    /// Return: it is kept, and the keyboard is on it; on the next place for a value where one was added.
    case kept
    /// Escape.
    case escaped
    /// Tab, to the stop after it, or ⇧Tab, to the one before.
    case tabbed(back: Bool)
    /// A press elsewhere, or whatever else took it away.
    case left
}

/// What is being written where it stands. Whoever draws those words draws none under the field, and leaves it its room where what is below
/// them can move down: a formula on a type's row takes the lines it needs as it is typed.
public struct FormulaWriting: Hashable, Sendable {
    public let cell: FormulaCell
    /// How tall the field is, in world units.
    public let height: CGFloat

    public init(_ cell: FormulaCell, height: CGFloat) {
        self.cell = cell
        self.height = height
    }
}

extension FormulaLight {
    /// Opens what stands in a cell. False where nothing comes of it: no plugin writes values, the shape is read-only, or it has no such
    /// value.
    public func open(_ opening: FormulaOpening) -> Bool { opens?(opening) ?? false }

    /// Calls `body` with the shape as what is being written on it opens, takes more room or less, and closes.
    public func onWriting(_ body: @escaping @MainActor (ShapeID) -> Void) { writingListeners.append(body) }
}
