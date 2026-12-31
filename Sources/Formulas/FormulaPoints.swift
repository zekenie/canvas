import Canvas
import CanvasRPC

// What the engine takes from the plugins that own a meaning: what names a shape answers to and what is typed under them
// (`FormulaNamings`, from the plugin that keeps named values), the properties that take a formula under a name of their own
// (`FormulaTargets`, each from the plugin that owns the property), and what givers check their shapes by (`FormulaChecks`).

struct FormulaPointKey: Hashable {
    let name: String
}

// MARK: Names

/// Who says what names shapes answer to, and what is typed under them. Only the sugar makes one (`registrar.formulaNames`).
public struct FormulaNaming: Sendable {
    let givers: @MainActor (CanvasEditor) -> [ShapeID]
    let key: @Sendable (AnyShapeRecord) -> FormulaNamesKey?
    let names: @MainActor (FormulaNamesKey, CanvasEditor) -> FormulaNames
    let typed: @Sendable (AnyShapeRecord, String) -> JSONValue?
    let typedKeys: @Sendable (AnyShapeRecord) -> [String]
}

/// What names shapes for formulas: at most one plugin.
public enum FormulaNamings {}

extension FormulaNamings: KeyedExtensionPoint {
    public typealias Contribution = FormulaNaming
    public static var owner: PluginID { .formulas }
    public static func uniqueKeys(of _: FormulaNaming, for _: ShapeTarget) -> [AnyHashable] { [FormulaPointKey(name: label)] }
    public static func summary(of _: FormulaNaming, for _: ShapeTarget) -> String { label }
    static let label = "formula names"
}

extension PluginRegistrar {
    /// What shapes answer to in formulas, and what is typed on them.
    ///
    /// - Parameters:
    ///   - givers: every shape of the file that gives names, whether any takes them yet: a formula of one is checked before any shape
    ///     has it, and a value one gives is a name formulas may read.
    ///   - key: what the shape shares its names with: its givers, read off its record alone, on any thread. Nil for a shape no
    ///     formula fills anything on (a type's own note).
    ///   - names: the names of a key as the file has them now. Asked once for each key, and again once the plugin says they may have
    ///     changed (`editor.formulas?.namesDidChange()`).
    ///   - typed: what is typed on a shape under a key; nil for nothing. On any thread.
    ///   - typedKeys: the keys something is typed under on a shape, in the order its rows have. On any thread.
    public mutating func formulaNames(givers: @escaping @MainActor (CanvasEditor) -> [ShapeID],
                                      key: @escaping @Sendable (AnyShapeRecord) -> FormulaNamesKey?,
                                      names: @escaping @MainActor (FormulaNamesKey, CanvasEditor) -> FormulaNames,
                                      typed: @escaping @Sendable (AnyShapeRecord, String) -> JSONValue?,
                                      typedKeys: @escaping @Sendable (AnyShapeRecord) -> [String]) {
        contribute(FormulaNaming(givers: givers, key: key, names: names, typed: typed, typedKeys: typedKeys), to: FormulaNamings.self)
    }
}

// MARK: Properties

/// A property that takes a formula under a name every shape has, besides the values people name: a color, written `$color` where a
/// giver or a shape says its formula and read as `color` in any formula. The plugin that owns the property says what a shape holds
/// itself and what an answer must be; it reads answers back from `editor.formulas` and hears of them by `onChange`.
///
/// A property may have **many slots** on a shape, one for each thing the shape keeps a formula for: `$pick:` and what tells each
/// apart. They are the shape's own alone (no giver fills one), and none is read by a name.
public protocol FormulaTarget: Sendable {
    /// As a formula reads it: `color`. Its slot is `$` and this.
    static var name: String { get }
    /// Whether a shape has a slot for each of many things, `$name:` and what tells it apart, and none called `$name` alone.
    static var hasManySlots: Bool { get }
    /// Whether several things may be the answer, as a list, where otherwise they are a problem (`2 values where one fits`). A
    /// shape that is an answer stays a shape in the list.
    static var holdsSeveral: Bool { get }
    /// What one of its slots is called where a person is told of it: its pill, VoiceOver, an issue of it.
    func caption(of slot: String) -> String
    /// What the shape holds itself, which comes before any formula; nil for nothing.
    func typed(on record: AnyShapeRecord) -> FormulaValue?
    /// What is wrong with an answer as a value of this property; nil for nothing.
    func problem(with answer: FormulaValue) -> FormulaProblem?
    /// The same where what is wrong depends on what the file holds (a color it has no name for). Asked with the file as the run took
    /// it up; what it goes by that is no shape's, it says when it has changed (`FormulaIndex.targetsDidChange()`).
    func problem(with answer: FormulaValue, in file: CanvasFile) -> FormulaProblem?
    /// An answer with nothing wrong with it as the property holds it, for what is written in more than one way (`Red` is the color `red`):
    /// what shows, what a query tests and what another formula reads.
    func canonical(_ answer: FormulaValue, in file: CanvasFile) -> FormulaValue
    /// Whether the shape, drawn in full as it is now, says itself what is wrong with a slot's formula, at the words it's about: then nothing round
    /// the whole shape says it too. Asked as it's drawn.
    @MainActor func isTroubleSaid(of slot: String, on record: AnyShapeRecord, in editor: CanvasEditor) -> Bool
}

extension FormulaTarget {
    /// What a formula that fills it is kept under: `$color`, and, of many, what each begins with before its `:`.
    public static var slot: String { "$" + name }

    public static var hasManySlots: Bool { false }
    public static var holdsSeveral: Bool { false }

    /// Whether a formula kept under `slot` fills this property: `$color`, or one of many, `$pick:a`.
    public static func takes(_ slot: String) -> Bool {
        guard hasManySlots else { return slot == self.slot }
        return slot.hasPrefix(self.slot + ":") && slot.utf8.count > self.slot.utf8.count + 1
    }

    public func caption(of _: String) -> String { Self.name }

    public func problem(with answer: FormulaValue, in _: CanvasFile) -> FormulaProblem? { problem(with: answer) }
    public func canonical(_ answer: FormulaValue, in _: CanvasFile) -> FormulaValue { answer }
    @MainActor public func isTroubleSaid(of _: String, on _: AnyShapeRecord, in _: CanvasEditor) -> Bool { false }
}

/// The properties that take a formula, on the kinds that hold them.
public enum FormulaTargets {}

extension FormulaTargets: KeyedExtensionPoint {
    public typealias Contribution = any FormulaTarget
    public static var owner: PluginID { .formulas }
    public static var scope: PointScope { .scoped }
    public static func uniqueKeys(of target: any FormulaTarget, for shapes: ShapeTarget) -> [AnyHashable] {
        [FormulaTargetKey(name: type(of: target).name, shapes: shapes)]
    }
    public static func summary(of target: any FormulaTarget, for shapes: ShapeTarget) -> String {
        "formula \(type(of: target).slot)\(type(of: target).hasManySlots ? ":…" : "") → \(shapes)"
    }
}

private struct FormulaTargetKey: Hashable {
    let name: String
    let shapes: ShapeTarget
}

extension ScopedRegistrar {
    /// The shapes of the kinds the scope reaches take a formula for this property:
    /// `registrar.forShapes(holding: ColorProperty.self) { $0.takesFormula(ColorFormulas()) }`.
    public mutating func takesFormula(_ target: some FormulaTarget) {
        contribute(target, to: FormulaTargets.self)
    }
}

// MARK: Checks

/// What a plugin has the givers of some names check their shapes by. Only the sugar makes one (`registrar.formulaChecks`).
public struct FormulaChecking: Sendable {
    let checks: @MainActor (FormulaNamesKey, CanvasEditor) -> [FormulaNames.Check]
}

/// What givers check their shapes by, besides the values they give them.
public enum FormulaChecks {}

extension FormulaChecks: ExtensionPoint {
    public typealias Contribution = FormulaChecking
    public static var owner: PluginID { .formulas }
    public static func summary(of _: FormulaChecking, for _: ShapeTarget) -> String { "formula checks" }
}

extension PluginRegistrar {
    /// What the shapes of a key are checked by, as the file has it now: each check worked out on each of those shapes, and kept as
    /// the answers are. Asked as the key's names are, and again once the plugin says they may have changed
    /// (`editor.formulas?.namesDidChange()`).
    public mutating func formulaChecks(_ checks: @escaping @MainActor (FormulaNamesKey, CanvasEditor) -> [FormulaNames.Check]) {
        contribute(FormulaChecking(checks: checks), to: FormulaChecks.self)
    }
}
