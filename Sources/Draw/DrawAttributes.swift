import Canvas
import CanvasRPC
import DrawScript

// An attribute a script writes that is no property by itself: it writes part of one, or one of several, as the plugin that owns them
// says (Types' `formulas:`, which sets the formulas of a type's fields in its `schema`, and a shape's own on any other). Every kind that
// holds one of them has the attribute, beside its own, the kind an edge draws too: a script, a style, a measure and a document write it as
// they write any, and `canvas kinds` lists it.
//
// It is written twice, over the same value both times: as its statement is read, which refuses what can't be written before
// anything is drawn and says how the shape is laid out, and once more when all the run drew is in the file (`settle`), since what
// it means may be what the run draws: a name that is a row an arrow of the script gives. An edge's is written first as its arrow is
// made (`connection(for:)`), which is where what that arrow holds is known.
//
// And the order a script names members in, which a JSON value has not: a plugin that keeps one beside the values is told it
// (`DrawOrders`; Types' `fieldOrder`).

/// What an attribute's plugin is given to write it.
@MainActor
public struct DrawAttributeContext {
    /// The editor the script draws on: its file as it is before the run as a statement is read, and with all of the run in it the
    /// second time. Read-only: what is written is what is answered.
    public let editor: CanvasEditor
    public let shape: ShapeID
    /// The shape's kind, which a new shape has before it is in the file.
    public var kind: ShapeKind { state.kind }
    /// The value as the script has it: JSON says its members in an order the value has not kept.
    public let text: String
    fileprivate let state: AttributeState

    /// What one of the attribute's properties holds with the rest of the statement written; nil for nothing.
    public func held(_ key: PropertyKey) -> JSONValue? { state.held[key.rawValue].flatMap { $0 == .null ? nil : $0 } }
    /// What it held before the statement; nil for nothing, and for a new shape.
    public func before(_ key: PropertyKey) -> JSONValue? { state.before[key.rawValue].flatMap { $0 == .null ? nil : $0 } }
    /// What the statement writes to it by its own name, as written (an attribute that stands in its place too); nil for nothing.
    public func written(_ key: PropertyKey) -> JSONValue? { state.written[key.rawValue] }
}

/// What an attribute's plugin makes of it: what its properties hold then, and what to say of what was written, which is said of the
/// second writing alone, once all the run drew is there to be read.
public struct DrawAttributeWritten: Sendable {
    /// `.null` for nothing. One it leaves out stays as the rest of the statement has it.
    public var values: [PropertyKey: JSONValue]
    public var warnings: [DrawIssue]

    public init(_ values: [PropertyKey: JSONValue], warnings: [DrawIssue] = []) {
        self.values = values
        self.warnings = warnings
    }
}

/// What the properties an attribute writes hold as it is written: with the rest of the statement, before it, and as the statement itself
/// writes them.
struct AttributeState {
    let kind: ShapeKind
    var held: JSONObject = [:]
    var before: JSONObject = [:]
    var written: JSONObject = [:]
}

/// An attribute that writes part of a property, or one of several. Only the sugar makes one (`registrar.drawAttribute`).
@MainActor
public struct DrawAttribute {
    let name: String
    let properties: [String]
    /// The one kind that has it; nil for every kind that holds one of its properties.
    let kind: ShapeKind?
    let schema: JSONObject
    let describes: String
    let write: @MainActor (JSONValue, DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten
}

/// The attributes that are no property by themselves: at most one plugin for each name.
public enum DrawAttributes {}

extension DrawAttributes: KeyedExtensionPoint {
    public typealias Contribution = DrawAttribute
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of attribute: DrawAttribute, for _: ShapeTarget) -> [AnyHashable] {
        [DrawPointKey(name: "draw attribute \(attribute.name)")]
    }
    public static func summary(of attribute: DrawAttribute, for _: ShapeTarget) -> String {
        "draw attribute \(attribute.name) → \(attribute.properties.joined(separator: " or "))\(attribute.kind.map { " of \($0.rawValue)" } ?? "")"
    }

    /// A name a script can write before a colon, none of the language's own, and none a kind that would have it holds itself, but for a
    /// property the attribute writes: it stands in that one's place.
    public static func check(_ registry: Registry) throws(RegistryError) {
        for attribute in registry.contributions(to: DrawAttributes.self).map(\.value) {
            func refuse(_ reason: String) -> RegistryError { .invalid(point: "DrawAttributes", reason: "attribute \(attribute.name): \(reason)") }
            guard isScriptKey(attribute.name) else { throw refuse("a key is a word a script can write before a colon") }
            guard LanguageKey(rawValue: attribute.name) == nil else { throw refuse("the language keeps \(attribute.name): for itself") }
            guard !attribute.properties.contains(attribute.name) || attribute.properties.count > 1 else { throw refuse("it is the property it writes") }
            for kind in registry.kinds {
                let properties = registry.schema(for: kind)?.json["properties"]?.objectValue ?? [:]
                guard properties[attribute.name] == nil || attribute.properties.contains(attribute.name) || !attribute.isFor(kind, holding: properties) else {
                    throw refuse("\(kind.rawValue) has a property called that")
                }
            }
        }
    }
}

extension DrawAttribute {
    /// Whether a kind with these properties has it: one that holds any of those it writes, or the one kind it is for.
    func isFor(_ kind: ShapeKind, holding held: JSONObject) -> Bool {
        (self.kind == nil || self.kind == kind) && properties.contains { held[$0] != nil }
    }
}

extension PluginRegistrar {
    /// Gives the shapes of every kind that holds one of the properties `keys` an attribute called `name` in `canvas draw`, which writes
    /// part of one of them, or several. It may have the name of one it writes, and then stands in its place. `schema` is what a value of
    /// it is, by which one is read and listed, and `describes` what it takes, in a few words, which `canvas kinds` says after its type. A
    /// value that is something else is `write`'s to refuse.
    ///
    /// `write` gets the value as the script wrote it and answers what those properties hold then (`.null` for nothing, the ones it
    /// leaves alone left out), or throws a refusal, with every problem in its `errors` when there are several; draw says each on the
    /// statement's line. It is asked as the statement is read, after whatever the statement writes to the properties themselves, and
    /// again, over the same value, once all the run drew is in the file, in the run's one step: what it answers then is what is kept,
    /// and its warnings what is said. Asked again of what it wrote before, it answers the same, so a script run again is
    /// `unchanged`. At most one plugin gives an attribute of a name. `of` is the one kind that has it, for properties of a kind's own,
    /// whose names another kind may give something else.
    public mutating func drawAttribute(_ name: String, writing keys: PropertyKey..., of kind: ShapeKind? = nil, schema: JSONObject, describes: String,
                                       write: @escaping @MainActor (JSONValue, DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten) {
        contribute(DrawAttribute(name: name, properties: keys.map(\.rawValue), kind: kind, schema: schema, describes: describes, write: write), to: DrawAttributes.self)
    }
}

extension Registry {
    /// The attributes plugins give that are no property by themselves, by name.
    @MainActor var drawAttributes: [String: DrawAttribute] {
        Dictionary(contributions(to: DrawAttributes.self).map { ($0.value.name, $0.value) }, uniquingKeysWith: { first, _ in first })
    }
}

// MARK: The order of members

/// What keeps the order a script names the members of some attributes in, beside their values. Only the sugar makes one
/// (`registrar.drawOrder`).
@MainActor
public struct DrawOrdering {
    let attributes: [String]
    let keep: @MainActor (inout AnyShapeRecord, _ texts: [String], _ before: AnyShapeRecord?, CanvasEditor) -> Void
}

/// What keeps the order of members: at most one plugin for each attribute.
public enum DrawOrders {}

extension DrawOrders: KeyedExtensionPoint {
    public typealias Contribution = DrawOrdering
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of ordering: DrawOrdering, for _: ShapeTarget) -> [AnyHashable] {
        ordering.attributes.map { DrawPointKey(name: "draw order \($0)") }
    }
    public static func summary(of ordering: DrawOrdering, for _: ShapeTarget) -> String {
        "draw order of \(ordering.attributes.joined(separator: " and "))"
    }
}

extension PluginRegistrar {
    /// Keeps the order a statement names the members of `attributes` in. `keep` gets the shape as the statement leaves it, to write the
    /// order on; the attributes' values as the script has them, in the order written; the shape as it was, nil for a new one; and the editor,
    /// whose file is as it is before the run. It is asked of a statement that writes one of them, of an edge's arrow too.
    /// At most one plugin keeps the order of an attribute.
    public mutating func drawOrder(of attributes: String...,
                                   keep: @escaping @MainActor (inout AnyShapeRecord, _ texts: [String], _ before: AnyShapeRecord?, CanvasEditor) -> Void) {
        contribute(DrawOrdering(attributes: attributes, keep: keep), to: DrawOrders.self)
    }
}

extension Drawing {
    /// Tells what keeps the order of members how a statement names them.
    func keepOrder(of written: [Attribute], in record: inout AnyShapeRecord, was before: AnyShapeRecord?) {
        for ordering in registry.contributions(to: DrawOrders.self).map(\.value) {
            let texts = written.filter { ordering.attributes.contains($0.key) }.map(\.value.written)
            if !texts.isEmpty { ordering.keep(&record, texts, before, namesBeyond ?? editor) }
        }
    }
}

// MARK: Writing them

/// An attribute that writes part of a property, as a statement gives it.
struct GivenAttribute {
    let attribute: DrawAttribute
    let value: JSONValue
    let text: String
    /// Where a message says it is from: ` (from style done)`.
    var from = ""
}

/// An attribute as a statement wrote it, kept to be written again.
struct AttributeWriting {
    let line: Int
    /// The shape, as a message says it.
    let name: String
    let shape: ShapeID
    let attribute: DrawAttribute
    let value: JSONValue
    let text: String
    var state: AttributeState
    /// What its properties held once it was written as the statement was read.
    var wrote: JSONObject = [:]
    /// Whether the shape could change as the run began: one that can't now was made so by the run (a new one its statement locks),
    /// which goes on writing it.
    let isOpen: Bool

    /// What its properties hold once it is written, by name: those of its own it says, and no others.
    @MainActor
    func written(in editor: CanvasEditor) throws(DrawError) -> (values: JSONObject, warnings: [DrawIssue]) {
        let written = try attribute.write(value, DrawAttributeContext(editor: editor, shape: shape, text: text, state: state))
        let values = written.values.filter { attribute.properties.contains($0.key.rawValue) }
        return (JSONObject(values.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first }), written.warnings)
    }
}

extension Drawing {
    /// The attributes of a statement that are no property by themselves, each written over what the rest of the statement sets
    /// (`settings`, joined already) or the shape holds (`holds`), and put in `settings` as their properties' values. `before` is the shape
    /// as it was, nil for a new one, and `written` what the statement writes to the properties by their own names.
    func write(_ given: [GivenAttribute], to shape: ShapeID, of kind: ShapeKind, called name: String, holds: JSONObject, before: AnyShapeRecord?, written: JSONObject,
               into settings: inout JSONObject, _ statement: Statement) throws(DrawError) -> [AttributeWriting] {
        let stored = before?.propertiesJSON ?? [:]
        var writings: [AttributeWriting] = []
        // One that stands in the place of a property it writes is that property's own name, to the others.
        let standing = JSONObject(given.lazy.filter { $0.attribute.properties.contains($0.attribute.name) }.map { ($0.attribute.name, $0.value) }) { _, last in last }
        for one in given {
            var state = AttributeState(kind: kind)
            for property in one.attribute.properties {
                state.held[property] = settings[property] ?? holds[property]
                state.before[property] = stored[property]
                state.written[property] = written[property] ?? (property == one.attribute.name ? nil : standing[property])
            }
            var writing = AttributeWriting(line: statement.line, name: name, shape: shape, attribute: one.attribute, value: one.value, text: one.text,
                                           state: state, isOpen: before.map { !target.isReadOnly($0) } ?? true)
            do throws(DrawError) {
                writing.wrote = try writing.written(in: namesBeyond ?? editor).values
                settings.merge(writing.wrote) { _, new in new }
            } catch {
                throw collected((error.errors.isEmpty ? [error] : error.errors).map { $0.said("\(name): \($0.message)\(one.from)", on: statement) })
            }
            writings.append(writing)
        }
        return writings
    }
}

/// What writing attributes again came to.
struct AttributesSettled {
    /// The shapes it changed.
    var changed: Set<ShapeID> = []
    var warnings: [DrawWarning] = []
}

/// Writes each attribute again, now that all the run drew is in `editor`'s file, as part of the step under way, and says what there
/// is to say of it. `makesRoom`: as the run's own (`DrawOptions.makesRoom`), off for a document's. `also` writes whatever keeps what the
/// shapes hold, in the same transaction, where any changed.
@MainActor
func settle(_ writings: [AttributeWriting], in editor: CanvasEditor, makesRoom: Bool = true,
            also: (Set<ShapeID>, inout Transaction) -> Void = { _, _ in }) -> AttributesSettled {
    var settled = AttributesSettled()
    var values: [BoardID: [ShapeID: JSONObject]] = [:]
    // Two attributes may write parts of one property: the later was written over what the earlier made of it, and is again.
    var over: [ShapeID: [String: (first: JSONValue, now: JSONValue)]] = [:]
    let open = Set(writings.lazy.filter(\.isOpen).map(\.shape))
    for var writing in writings {
        for (property, earlier) in over[writing.shape] ?? [:] where writing.state.held[property] == earlier.first { writing.state.held[property] = earlier.now }
        guard let board = editor.file.board(containing: writing.shape), let now = editor.file.record(writing.shape) else { continue }
        let written: (values: JSONObject, warnings: [DrawIssue])
        do throws(DrawError) {
            written = try writing.written(in: editor)
        } catch {
            // What was written as the statement was read stays, and the run, drawn by now, says why this didn't.
            for refusal in error.errors.isEmpty ? [error] : error.errors {
                settled.warnings.append(DrawWarning(line: writing.line, writing.name, issue: DrawIssue(refusal.message, field: writing.attribute.name, hint: refusal.hint),
                                                    about: writing.shape))
            }
            continue
        }
        for issue in written.warnings { settled.warnings.append(DrawWarning(line: writing.line, writing.name, issue: issue, about: writing.shape)) }
        for (property, value) in written.values { over[writing.shape, default: [:]][property] = (writing.wrote[property] ?? .null, value) }
        let held = now.propertiesJSON ?? [:]
        for (property, value) in written.values {
            if value == held[property] ?? .null {
                values[board]?[writing.shape]?.removeValue(forKey: property)
            } else {
                values[board, default: [:]][writing.shape, default: [:]][property] = value
            }
        }
    }
    for (board, shapes) in values.sorted(by: { $0.key.description < $1.key.description }) {
        let changed = editor.transact(on: board, DrawStyle.stepName) { transaction in
            transaction.byAgent = true
            transaction.makesRoom = makesRoom
            transaction.continuing = open
            var changed: Set<ShapeID> = []
            for (id, settings) in shapes {
                guard let now = transaction.document[id], let made = try? editor.registry.shape(now, setting: settings), made != now else { continue }
                transaction.update(id) { $0 = made }
                if transaction.document[id] == made { changed.insert(id) }
            }
            if !changed.isEmpty { also(changed, &transaction) }
            return changed
        }
        settled.changed.formUnion(changed ?? [])
    }
    return settled
}
