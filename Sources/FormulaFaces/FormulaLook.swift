import Canvas
import Formulas

/// What is looked at: a value that a formula gives, or the formula a type gives its shapes, and by what.
public struct FormulaLook: Hashable, Sendable {
    public enum Origin: Hashable, Sendable {
        /// The pointer rested on it: it lets go as the pointer leaves the shape, its pill and its answer.
        case pointer
        /// It has the keyboard: it lets go as the focus moves off.
        case keys
        /// It is being written: the field tells what it reads (`FormulaLooking.try(_:)`), and it lets go as the field closes.
        case writing
    }

    public let cell: FormulaCell
    public let origin: Origin
    /// One name of the formula, asked about alone (the range it stands at); nil for the whole.
    public var only: Range<Int>?

    /// What is being written, for a look that is the field's.
    public var trial: FormulaTrial?

    public init(_ cell: FormulaCell, by origin: Origin, only: Range<Int>? = nil) {
        self.cell = cell
        self.origin = origin
        self.only = only
    }

    init(_ trial: FormulaTrial) {
        cell = trial.cell
        origin = .writing
        only = trial.only
        self.trial = trial
    }
}

/// A formula being written, tried on the shape it is for: what it reads on that shape is lit as it is where an answer is rested on.
public struct FormulaTrial: Hashable, Sendable {
    /// The value it fills on the shape it is tried on: `""` for a value that has no name yet.
    public var cell: FormulaCell
    /// What it is, as the field has it; nil where it is emptied, which lights nothing.
    public var formula: FormulaText?
    /// One name of it, the caret in it: what the others read steps back.
    public var only: Range<Int>?
    /// The type whose formula it is, lit with the shape it is tried on.
    public var giver: ShapeID?
    /// What is kept as answers while it stands emptied: shown faint.
    public var faint: [FormulaCell]

    public init(_ cell: FormulaCell, formula: FormulaText?, only: Range<Int>? = nil, giver: ShapeID? = nil, faint: [FormulaCell] = []) {
        self.cell = cell
        self.formula = formula
        self.only = only
        self.giver = giver
        self.faint = faint
    }
}

extension PluginID {
    public static let formulaFaces: PluginID = "formula-faces"
    public static let formulaIssues: PluginID = "formula-issues"
}
