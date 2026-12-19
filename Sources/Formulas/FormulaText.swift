import Canvas
import CanvasRPC
import Foundation

/// A formula: its text, and what its names mean. As it is kept (`FormulaIndex.bound(_:for:)`) it goes on meaning the shapes and the
/// values it was written about, whatever they are called now, and a copy of a board points at its own copies.
public struct FormulaText: Hashable, Sendable {
    /// What a name is read as first, where it is one value's key and what another is called.
    public enum NameOrder: Hashable, Sendable {
        /// A value's key, then what one is called: a formula as it is kept, and one written beside the keys (a type's JSON, a
        /// script). No rename changes a key, so one that is kept goes on reading what it read, whatever that value and the others
        /// are called later.
        case keysFirst
        /// What a value is called, then a key: a formula as a person writes and reads it, who sees what the rows say.
        case labelsFirst
    }

    /// The formula, as written, with no `=` before it.
    public var text: String
    /// The shape a name means, by the name as the text writes it: a title in a query's braces, written as that query's head is
    /// (`QueryState.bindNames(in:)`), and a relationship's row, by one of the arrows that declare it.
    public var names: [String: ShapeID]
    public var order: NameOrder

    public init(_ text: String, names: [String: ShapeID] = [:], order: NameOrder = .keysFirst) {
        self.text = text
        self.names = names
        self.order = order
    }
}

extension FormulaText {
    /// How a formula says a name: as its row spells it, run together where a word of it means something else (`total and tax` is
    /// `totalAndTax`), and in quotes after a dot where even that wouldn't be read (`me.'2026 budget'`, or `'2026 budget'` where it
    /// stands after a dot already).
    public static func saying(_ name: String, afterDot: Bool = false) -> String {
        (afterDot ? FormulaNameUse.Place.step : .shape).writing(name)?.text ?? name
    }

    /// What a value kept under this key is called where nothing calls it otherwise, by every row and every formula: `averageOrder` is `average order`,
    /// `postalURL` is `postal url`.
    public static func words(ofKey key: String) -> String { FormulaLookup.worded(key) }
}

extension FormulaText: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) {
        for id in names.values { body(id) }
    }

    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> FormulaText {
        FormulaText(text, names: names.mapValues { rename($0) ?? $0 }, order: order)
    }
}

/// What fills a shape's own value under one name: its formula, and a later one left half written, which stands beside it and
/// works nothing out.
public struct KeptFormula: Hashable, Sendable {
    /// Read by key first, as all that is kept is: whoever keeps one a person wrote binds it (`FormulaIndex.bound(_:for:)`). Nil where
    /// all there is is a draft.
    public private(set) var formula: FormulaText?
    /// The text left as it was typed, which doesn't read yet; nil for none.
    public var draft: String?

    public init(_ formula: FormulaText? = nil, draft: String? = nil) {
        self.formula = formula.map { FormulaText($0.text, names: $0.names) }
        self.draft = draft
    }

    var isEmpty: Bool { formula == nil && draft == nil }
}

extension KeptFormula: Codable {
    private enum Key: String, CodingKey, CaseIterable { case formula, names, draft }

    /// What can't be read of it is left out, never refused; a board then keeps the shape's formulas as they were written.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        decoder.noteUnknownMembers(besides: Key.self)
        func held<T: Decodable>(_: T.Type, _ key: Key) -> T? {
            guard container.contains(key), (try? container.decodeNil(forKey: key)) != true else { return nil }
            let value = try? container.decode(T.self, forKey: key)
            if value == nil { decoder.noteUnread(key) }
            return value
        }
        let text = held(String.self, .formula), written = held([String: String].self, .names) ?? [:]
        let names = written.compactMapValues { UUID(uuidString: $0).map { ShapeID($0) } }
        if names.count != written.count { decoder.noteUnread(Key.names) }
        self.init(text.map { FormulaText($0, names: names) }, draft: held(String.self, .draft))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encodeIfPresent(formula?.text, forKey: .formula)
        if let names = formula?.names, !names.isEmpty { try container.encode(names.mapValues { $0.rawValue.uuidString }, forKey: .names) }
        try container.encodeIfPresent(draft, forKey: .draft)
    }
}

/// The formulas a shape holds of its own, by what each fills: a value's name (`cost`), or a property's, after a `$` (`$color`). One begun
/// before its value had a name is under none (`""`): a draft, which works nothing out.
public struct ShapeFormulas: Hashable, Sendable {
    /// Holds no entry with neither a formula nor a draft, and no formula that fills nothing: every way in drops them.
    public private(set) var bySlot: [String: KeptFormula]

    public init(_ bySlot: [String: KeptFormula] = [:]) {
        self.bySlot = Dictionary(uniqueKeysWithValues: bySlot.compactMap { slot, kept in Self.held(kept, in: slot).map { (slot, $0) } })
    }

    public subscript(slot: String) -> KeptFormula? {
        get { bySlot[slot] }
        set { bySlot[slot] = newValue.flatMap { Self.held($0, in: slot) } }
    }

    private static func held(_ kept: KeptFormula, in slot: String) -> KeptFormula? {
        let held = slot.isEmpty ? KeptFormula(draft: kept.draft) : kept
        return held.isEmpty ? nil : held
    }

    public var isEmpty: Bool { bySlot.isEmpty }
}

extension ShapeFormulas: Codable {
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([String: KeptFormula].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bySlot)
    }
}

extension ShapeFormulas: SchemaDescribed {
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "additionalProperties": [
            "type": "object",
            "properties": ["formula": ["type": "string"], "names": ["type": "object", "additionalProperties": ["type": "string", "format": "uuid"]],
                           "draft": ["type": "string"]],
            "additionalProperties": false,
        ]]
    }
}

extension ShapeFormulas: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) {
        for kept in bySlot.values { kept.formula?.forEachNamedShape(body) }
    }

    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> ShapeFormulas {
        ShapeFormulas(bySlot.mapValues { KeptFormula($0.formula?.renamingShapes(rename), draft: $0.draft) })
    }
}

/// The formulas a shape holds of its own: none on a shape that has none. The plugin that keeps named values opts kinds in.
public enum FormulasProperty {}

extension FormulasProperty: ShapeProperty {
    public static let key: PropertyKey = "formulas"
    public static var defaultValue: ShapeFormulas? { nil }
    public static var keywords: PropertyKeywords<ShapeFormulas> {
        PropertyKeywords().description("What works out the shape's own values, by name.")
    }
    public static func isNone(_ formulas: ShapeFormulas) -> Bool { formulas.isEmpty }
}
