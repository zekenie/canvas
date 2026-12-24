import Canvas
import CoreGraphics
import Formulas

// What a kind that shows a type's rows lays itself out with, and where it draws them. Types provides the
// extent (`RowBook`) and draws the rows; the kind says only where they go, as `typeWords` says where its
// words are, so Types names no kind.

/// The room a shape's rows take: what a kind that shows them lays itself out with. The rows read at whatever width the shape
/// has and never widen it, so giving a shape a type moves nothing beside it; a row that says a formula takes the lines its words
/// need there, so the height depends on the width (`height(at:)`).
public struct RowsExtent: Hashable, Sendable {
    /// How tall they are with every row one line, all of them, the fold included.
    public var height: CGFloat
    /// The words over them have a line, however empty they are: the shape is being edited, so its caret sits above the
    /// rows rather than under them.
    public var wordsLine: Bool
    /// The rows that say a formula, whose lines depend on the width: each with the name of its row, in row order.
    public var formulas: [FormulaRowWords]

    public init(height: CGFloat, wordsLine: Bool = false, formulas: [FormulaRowWords] = []) {
        self.height = height
        self.wordsLine = wordsLine
        self.formulas = formulas
    }

    /// How tall they are in a block `width` wide: the height with every row one line, and what each formula's lines add.
    @MainActor
    public func height(at width: CGFloat) -> CGFloat {
        formulas.reduce(height) { $0 + FormulaRows.layout(of: $1, at: width).extra }
    }
}

extension ShapeRecord {
    /// Whether the shape holds what a row can stand for: a schema, types, values or formulas of its own. A look at four properties, so
    /// what draws a skeleton asks it before it works out where rows would go.
    public var mayShowRows: Bool {
        self[TypeSchemaProperty.self] != nil || self[IsAProperty.self] != nil || self[FieldValuesProperty.self] != nil || self[FormulasProperty.self] != nil
    }
}

public enum TypeRows {
    /// The room a shape's rows take, as the shape's layout input (`context.layoutInput`): nil for a
    /// shape with no rows. Types provides it (`RowBook`), for the kinds that say where their rows go
    /// (`typeRows(drawnIn:)`).
    public static let extent = LayoutInputKey<RowsExtent>("type-rows")
}

/// Where each kind draws its rows: one contribution a kind. Owner Types.
public enum TypeRowsPlaces {}

extension TypeRowsPlaces: KeyedExtensionPoint {
    public typealias Contribution = TypeRowsContribution
    public static var owner: PluginID { .types }
    public static func uniqueKeys(of _: TypeRowsContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: TypeRowsContribution, for target: ShapeTarget) -> String { "type rows → \(target)" }

    /// A kind that says where rows go has shapes that are types or instances of them: it holds `schema`
    /// or `is`.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for kind in registry.kinds where !registry.contributions(to: TypeRowsPlaces.self, for: kind).isEmpty {
            let properties = registry.properties(for: kind)
            if !properties.contains(TypeSchemaProperty.key) && !properties.contains(IsAProperty.key) {
                throw .invalid(point: "TypeRowsPlaces", reason: "\(kind) says where its rows go but holds neither schema nor is")
            }
        }
    }
}

/// Where a shape that has no rows has the room they would take: the paper, and where the rows would start, under the words.
public struct BareRows: Equatable, Sendable {
    /// The shape as laid out, world units.
    public var paper: CGRect
    /// Where its first row would start, at the width its rows would have; no height.
    public var block: CGRect

    public init(paper: CGRect, block: CGRect) {
        self.paper = paper
        self.block = block
    }
}

/// One kind's rows: only the sugar makes one.
@MainActor
public struct TypeRowsContribution {
    /// Where the shape's rows are drawn, world units; nil while it has none. The rect the kind's layout
    /// gives them, as laid out now.
    public let place: @MainActor (AnyShapeRecord, ShapeContext) -> CGRect?
    /// Where the rows of a shape that has none would start, given whether its words are being edited (which keep a line of their own).
    public let bare: @MainActor (AnyShapeRecord, ShapeContext, _ isEdited: Bool) -> BareRows?

    init<P: ShapeProps>(_: P.Type, drawnIn: @escaping @MainActor (ShapeRecord<P>, ShapeContext) -> CGRect?,
                        starting: @escaping @MainActor (ShapeRecord<P>, ShapeContext, Bool) -> BareRows?) {
        place = { record, context in record.typed(as: P.self).flatMap { drawnIn($0, context) } }
        bare = { record, context, edited in record.typed(as: P.self).flatMap { starting($0, context, edited) } }
    }
}

extension ShapeRegistrar {
    /// This kind draws a type's rows, in the rect `drawnIn` gives (a note: `NoteLayout.block`), as
    /// `typeWords(drawnIn:)` says where its words are. Only such a kind is given `TypeRows.extent`: an
    /// arrow says nothing, so it has no rows. The kind's render calls `context.drawTypeRows`.
    ///
    /// `starting` says where the rows of a shape that has none would start, for the line that adds a value there.
    ///
    ///     note.typeRows(drawnIn: { shape, context in NoteLayout(shape, in: context).block },
    ///                   starting: { shape, context, isEdited in NoteLayout.bare(shape, in: context, isEdited: isEdited) })
    public mutating func typeRows(drawnIn: @escaping @MainActor (ShapeRecord<Definition.Props>, ShapeContext) -> CGRect?,
                                  starting: @escaping @MainActor (ShapeRecord<Definition.Props>, ShapeContext, Bool) -> BareRows? = { _, _, _ in nil }) {
        contribute(TypeRowsContribution(Definition.Props.self, drawnIn: drawnIn, starting: starting), to: TypeRowsPlaces.self)
    }
}

extension Registry {
    /// Where a kind draws its rows (`typeRows(drawnIn:)`); nil for a kind that says nowhere.
    public func typeRows(of kind: ShapeKind) -> TypeRowsContribution? {
        contributions(to: TypeRowsPlaces.self, for: kind).first
    }
}
