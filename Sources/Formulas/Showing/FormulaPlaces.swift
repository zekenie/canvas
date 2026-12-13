import Canvas
import CoreGraphics

// Where the values formulas fill stand on the board. Whoever draws a shape's values says where each is (a note's rows, a frame's
// tab, the foot of a subboard's card), and whatever is about values (what lights where an answer came from, what is said of one)
// finds them here, knowing no kind.

/// A value a shape shows, or the formula it gives its shapes.
public struct FormulaCell: Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        /// What the slot shows on this shape: an answer, or what is typed.
        case value
        /// The formula this shape, a giver, has for the slot of each of its shapes, where the giver shows it.
        case formula
        /// What a value of the shape's own is called, where its name is drawn beside it. (A name a giver gives is changed at the giver, so it
        /// has no place.)
        case name
        /// What the giver's formula comes to, struck out beside what the shape says of its own over it.
        case covered
        /// On a giver: how many of its shapes say something of their own over the formula of the slot.
        case overs
        /// On a giver: what it says of the slot for each of its shapes, its name and its kind, with a formula or without. Nothing of it is written
        /// there; a formula being written may name it.
        case field
        /// Where the shape's next value goes: nothing stands there yet, so the slot is `""`. What is faint there while the shape is pointed
        /// at is drawn by whoever writes values, not by whoever draws them.
        case new
    }

    public let shape: ShapeID
    /// `averageOrder`, `$color`; `$title` for what the shape is called.
    public let slot: String
    public let content: Content

    public init(_ shape: ShapeID, _ slot: String, _ content: Content = .value) {
        self.shape = shape
        self.slot = slot
        self.content = content
    }
}

/// Where one stands on its shape, as it is drawn.
public struct FormulaPlace: Hashable, Sendable {
    public let slot: String
    public let content: FormulaCell.Content
    /// World units: around its words, as the box of a lit one is drawn (`FormulaMarkLook`). Of a place for the next value, round the line
    /// it would take.
    public let rect: CGRect
    /// How large its words are, in world units: what is written over them starts as large. A row's words, where nothing says.
    public let wordsSize: CGFloat
    /// How far inside `rect` its words begin, in world units: what is written over them begins where they do.
    public let wordsInset: CGFloat
    /// Of a place for the next value: the hairline that opens the first row under a shape's words, which stands with the line it
    /// leads; nil where there is none.
    public let rule: CGRect?

    public init(_ slot: String, _ rect: CGRect, _ content: FormulaCell.Content = .value, wordsSize: CGFloat = 14, wordsInset: CGFloat = FormulaMarkLook.padding,
                rule: CGRect? = nil) {
        self.slot = slot
        self.rect = rect
        self.content = content
        self.wordsSize = wordsSize
        self.wordsInset = wordsInset
        self.rule = rule
    }
}

/// Who says where the values of a kind's shapes stand. Only the sugar makes one (`formulaPlaces`).
@MainActor
public struct FormulaPlacing {
    let places: @MainActor (CanvasEditor, AnyShapeRecord) -> [FormulaPlace]
}

/// Where shapes show their values, by the plugins that draw them.
public enum FormulaPlaces {}

extension FormulaPlaces: ExtensionPoint {
    public typealias Contribution = FormulaPlacing
    public static var owner: PluginID { .formulas }
    public static var scope: PointScope { .scoped }
    public static func summary(of _: FormulaPlacing, for shapes: ShapeTarget) -> String { "formula places → \(shapes)" }
}

extension ScopedRegistrar {
    /// Where the shapes of the kinds the scope reaches show the values formulas fill, typed ones too (a formula reads those), as
    /// they are drawn in full. Asked of the shape under the pointer as it moves, so it is read off what the last drawing laid out;
    /// and of those lit. `registrar.forShapes(holding: FieldValuesProperty.self) { $0.formulaPlaces { editor, note in … } }`.
    public mutating func formulaPlaces(_ places: @escaping @MainActor (CanvasEditor, AnyShapeRecord) -> [FormulaPlace]) {
        contribute(FormulaPlacing(places: places), to: FormulaPlaces.self)
    }
}

extension CanvasEditor {
    /// Where a shape on the board shown draws the values formulas fill; nothing for one drawn as a skeleton.
    public func formulaPlaces(of record: AnyShapeRecord) -> [FormulaPlace] {
        guard !drawsSkeleton(of: record.id) else { return [] }
        return registry.contributions(to: FormulaPlaces.self, for: record.kind).flatMap { $0.places(self, record) }
    }

    /// Where one value stands; nil where its shape doesn't show it.
    public func formulaPlace(of cell: FormulaCell) -> CGRect? { formulaPlace(for: cell)?.rect }

    /// The same, with how large its words are.
    public func formulaPlace(for cell: FormulaCell) -> FormulaPlace? {
        document[cell.shape].flatMap { record in formulaPlaces(of: record).first { $0.slot == cell.slot && $0.content == cell.content } }
    }
}
