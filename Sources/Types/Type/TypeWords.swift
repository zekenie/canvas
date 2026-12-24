import Canvas
import Colors
import Mentions

// The words a kind's shapes say what a type holds in, as Types reads and writes them without knowing
// the kind: a note's text, an arrow's label, a subboard's description. A kind hands them over once, through
// `typeWords(_:drawnIn:fitting:)` (a key path to its `MentionText`, where it draws them, and what
// writing them changes besides: a note's height), and Types reads, writes and highlights them
// through `TypeWords` alone. Nothing in Types names a note.

// Types' id is here, under the points it owns (this one and `TypeRowsPlaces`), not beside
// `TypesPlugin`, which every part of the module is under.
extension PluginID {
    public static let types: PluginID = "types"
}

/// Each kind's words (`TypeWordsContribution`), one per kind: what the sync writes a type's schema
/// from and back, where its highlights are drawn, and where a popover's words are found.
public enum TypeWords {}

extension TypeWords: KeyedExtensionPoint {
    public typealias Contribution = TypeWordsContribution
    public static var owner: PluginID { .types }
    public static func uniqueKeys(of _: TypeWordsContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: TypeWordsContribution, for target: ShapeTarget) -> String { "type words → \(target)" }

    /// A kind that can be a type says what it holds in words: `canBeType()` needs `typeWords`, but for one whose shapes are
    /// always types, which writes its schema itself (`isAlwaysType(color:)`) and has none. An
    /// instance of types needs none (a frame has no words), but one that fills its fields from its words
    /// (`autofill`, which `typeable()` opts a kind into unless it says it has none) does. The mark of a
    /// relationship type needs `schema`, and a kind that relates (`relating()`, `endRule`) is an
    /// instance of types: it holds `is` and `fieldValues`.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for kind in registry.kinds {
            let properties = registry.properties(for: kind)
            if registry.contributions(to: TypeWords.self, for: kind).isEmpty {
                if properties.contains(TypeSchemaProperty.key), !registry.isAlwaysType(kind) { throw .invalid(point: "TypeWords", reason: "\(kind) holds schema but has no typeWords") }
                if properties.contains(AutofillProperty.key) { throw .invalid(point: "TypeWords", reason: "\(kind) holds autofill but has no typeWords") }
            }
            if properties.contains(RelationshipProperty.key), !properties.contains(TypeSchemaProperty.key) {
                throw .invalid(point: "TypeWords", reason: "\(kind) holds relationship but not schema")
            }
            if properties.contains(RelationshipKeys.endRule), !properties.contains(IsAProperty.key) || !properties.contains(RelationshipKeys.fieldValues) {
                throw .invalid(point: "TypeWords", reason: "\(kind) holds endRule but not both is and fieldValues")
            }
        }
    }
}

/// The kinds whose shapes are always types (`isAlwaysType(color:)`): each says what it holds in its props, and keeps its schema
/// saying the same by a rule of its own (`keepsPropsInStep`), with no words and no model. Owner Types.
public enum AlwaysTypes {}

extension AlwaysTypes: KeyedExtensionPoint {
    public typealias Contribution = AlwaysTypeContribution
    public static var owner: PluginID { .types }
    public static func uniqueKeys(of _: AlwaysTypeContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: AlwaysTypeContribution, for target: ShapeTarget) -> String { "always a type → \(target)" }
}

/// A kind that is always a type: only the sugar makes one.
public struct AlwaysTypeContribution: Sendable {
    /// What its types' names are in where a type holds no color of its own.
    let color: ShapeColor
}

/// One kind's words, read and written as any shape's: only the sugar makes one.
@MainActor
public struct TypeWordsContribution {
    /// The shape's words; nil for a shape of another kind.
    public let words: @MainActor (AnyShapeRecord) -> MentionText?
    /// Where the shape draws them, as its render draws them (nil: not drawn now). Given the context
    /// the shape is in, for a kind whose words are placed against the shapes around it (an arrow's
    /// label).
    public let placement: @MainActor (AnyShapeRecord, ShapeContext) -> MentionTextPlacement?
    /// Writes the shape's words in a transaction, and fits the shape to them as the kind fits it.
    public let write: @MainActor (inout Transaction, ShapeID, MentionText) -> Void

    init<P: ShapeProps>(_: P.Type, words: WritableKeyPath<P, MentionText>,
                        drawnIn: @escaping @MainActor (ShapeRecord<P>, ShapeContext) -> MentionTextPlacement?,
                        fitting: @escaping @MainActor (inout P) -> Void) {
        self.words = { $0.typed(as: P.self)?.props[keyPath: words] }
        placement = { record, context in record.typed(as: P.self).flatMap { drawnIn($0, context) } }
        write = { transaction, id, text in
            transaction.update(id, as: P.self) { shape in
                shape.props[keyPath: words] = text
                fitting(&shape.props)
            }
        }
    }
}

extension ShapeRegistrar {
    /// This kind's words, where a type's are said: the text at `words`, drawn where `drawnIn` says
    /// (the placement its render draws, so highlights and popovers fall on its words), and what a
    /// write of them changes besides (`fitting`: a note's height, fitted to its text). Types reads
    /// and writes them through this alone.
    ///
    ///     note.typeWords(\.text, drawnIn: { $0.mentionTexts.first }, fitting: { StickyNoteDefinition().derive(&$0) })
    public mutating func typeWords(_ words: WritableKeyPath<Definition.Props, MentionText>,
                                   drawnIn: @escaping @MainActor (ShapeRecord<Definition.Props>) -> MentionTextPlacement?,
                                   fitting: @escaping @MainActor (inout Definition.Props) -> Void = { _ in }) {
        typeWords(words, drawnIn: { shape, _ in drawnIn(shape) }, fitting: fitting)
    }

    /// `typeWords` for a kind that draws its words against the shapes around it (an arrow's label,
    /// on its body): `drawnIn` is given the context to ask for their geometry.
    ///
    ///     arrow.typeWords(\.text, drawnIn: { arrow, shapes in shapes.geometry(of: arrow.id)?.label.map { ArrowLabels.placement(of: arrow.props.text, in: $0) } })
    public mutating func typeWords(_ words: WritableKeyPath<Definition.Props, MentionText>,
                                   drawnIn: @escaping @MainActor (ShapeRecord<Definition.Props>, ShapeContext) -> MentionTextPlacement?,
                                   fitting: @escaping @MainActor (inout Definition.Props) -> Void = { _ in }) {
        contribute(TypeWordsContribution(Definition.Props.self, words: words, drawnIn: drawnIn, fitting: fitting), to: TypeWords.self)
    }

    /// This kind's shapes can be types: each may hold a JSON Schema (`TypeSchemaProperty`), which
    /// `/is-a type` gives it and its words are kept in step with, and a type's color is written in it
    /// as its `$color` as it's written (`TypeColorDirective`), and whether its shapes fill their fields
    /// from their words as its `$autofill` (`TypeAutofillDirective`: the `autofill` that `typeable()`
    /// opts the kind into). Needs `typeWords`.
    public mutating func canBeType() {
        optIn(to: TypeSchemaProperty.self)
        keepsInStep(TypeColorDirective.keep)
        keepsInStep(TypeAutofillDirective.keep)
    }

    /// This kind's shapes are types, always: each holds a JSON Schema that says what its props do, kept so by a rule of the
    /// kind's own (`keepsPropsInStep`, declared before this, so a type's `$color` is written in the schema it wrote). So it has no
    /// `typeWords`, no model keeps it in step, and nothing makes it a type or takes that back (`/is-a type`, Remove Type). Its types'
    /// names are all in `color`, never one an id says, but for a type with a color of its own.
    public mutating func isAlwaysType(color: ShapeColor) {
        contribute(AlwaysTypeContribution(color: color), to: AlwaysTypes.self)
        canBeType()
    }

    /// This kind's shapes may be built on types (`is`: what `/is-a` gives one, `extends` in code), and hold no values for them,
    /// which `typeable()`'s do: a kind that is always a type.
    public mutating func buildsOnTypes() { optIn(to: IsAProperty.self) }
}

extension Registry {
    /// The words of a kind that has them (`typeWords`); nil for any other.
    public func typeWords(of kind: ShapeKind) -> TypeWordsContribution? {
        contributions(to: TypeWords.self, for: kind).first
    }

    /// Whether the kind's shapes can be types (`canBeType()`).
    public func canBeType(_ kind: ShapeKind) -> Bool {
        properties(for: kind).contains(TypeSchemaProperty.key)
    }

    /// Whether the kind's shapes are always types (`isAlwaysType(color:)`): what makes a shape a type, and takes that back, leaves them be.
    public func isAlwaysType(_ kind: ShapeKind) -> Bool { alwaysTypeColor(of: kind) != nil }

    /// What the names of a kind's types are in, for one that is always a type; nil for any other, whose types' ids say.
    func alwaysTypeColor(of kind: ShapeKind) -> ShapeColor? { contributions(to: AlwaysTypes.self, for: kind).first?.color }
}
