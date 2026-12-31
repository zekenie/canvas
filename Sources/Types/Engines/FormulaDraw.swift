import Canvas
import CanvasRPC
import Colors
import Draw
import Formulas
import Mentions
import Queries
import Topology

extension PluginID {
    public static let agentFormulas: PluginID = "agent-formulas"
}

/// Formulas as agents write them and read what they came to: `formulas:` in `canvas draw`, a type's for all its shapes and any other
/// shape's for it alone, the `computed` member of a draw's rows and a query's, a shape's `formulas` in its row as a script writes them,
/// the values a query's tests read, and the query word `:typed-over` (`FormulaQueries.swift`). After Types and Formulas, so a list
/// without Formulas leaves it out.
public struct AgentFormulasPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .agentFormulas }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.drawAttribute(FormulasProperty.key.rawValue, writing: TypeSchemaProperty.key, FormulasProperty.key, FieldValuesProperty.key, ColorProperty.key,
                                schema: FormulaDraw.schema, describes: "a formula for each value; on a type, for every shape of it") { value, context throws(DrawError) in
            try context.held(TypeSchemaProperty.key) == nil ? FormulaDraw.writtenOnOne(value, context) : FormulaDraw.writtenOnType(value, context)
        }
        registrar.drawLateReports(members: [FormulaAnswersSaid.member], applies: { drawn, editor in FormulaAnswersSaid.applies(to: drawn, in: editor) },
                                  { shapes, editor in FormulaAnswersSaid.reports(of: shapes, in: editor) })
        registrar.queryShownValues(of: FieldValuesProperty.key.rawValue, member: FormulaAnswersSaid.member,
                                   prepare: { $0.formulas?.table ?? FormulaAnswerTable() },
                                   members: { record, table, name in FormulaQueries.values(of: record.id, in: table, name: name) },
                                   properties: { registry in FormulaQueries.properties(in: registry) },
                                   property: { record, table, attribute in FormulaQueries.property(attribute, of: record.id, in: table) },
                                   isArriving: { editor in editor.formulas.map { $0.isBusy && ($0.hasFormulas || FormulaAnswersSaid.isGiven(in: editor)) } ?? false })
        registrar.queryReading(of: FormulasProperty.key.rawValue) { FormulaQueries.written($0) }
        registrar.service { FormulaQueries(editor: $0) }
        registrar.queryPseudoClass("typed-over", "it has a value or a formula of its own where a type of it gives a formula; a name, for that value alone",
                                   example: #":typed-over("total")"#, optionalArgument: "name", reads: .file,
                                   prepare: { preparation, name in TypedOver(types: preparation.fact(FormulaTypes.self), name: name) },
                                   matches: { shape, typed in typed.isTrue(of: shape.record) ? .yes : .no })
    }
}

/// `formulas: {"averageOrder": "avg(orders.total)"}`: the formulas of a type's fields, set in its schema, field by field, or those of one
/// shape's own values, each in the place of what was typed there.
@MainActor
public enum FormulaDraw {
    static let schema: JSONObject = ["type": "object", "additionalProperties": ["type": ["string", "null"]],
                                     "description": "What works out a value, by its name: on a type, a field's on every shape of it; on any other shape, its own alone. null takes one off."]

    /// The reason a formula that doesn't read is refused for.
    static let badFormula = "bad_formula"
    private static let invalidValue = "invalid_value"

    /// The type's schema with each formula written in its field, and the rest of it as it is. A name the type has no field for
    /// becomes one, last, in the order the script says them: the field a type it builds on has, to be filled its own way here, else
    /// one of the kind the formula most likely comes to. `null` takes a formula off, and the field stays. What a name in a formula
    /// means is kept with it (`FormulaIndex.bound`), and goes on being what it was where the formula was there.
    static func writtenOnType(_ value: JSONValue, _ context: DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten {
        let properties = context.editor.formulaTargetSlots
        let given = try given(value, as: context.text) { refusal(of: $0, named: $1, properties: properties) }
        guard let held = context.held(TypeSchemaProperty.key)?.stringValue else { return DrawAttributeWritten([:]) }
        var writer = Writer(context: context, held: held), refusals: [DrawError] = []
        for (name, formula) in given {
            do throws(DrawError) {
                try writer.write(formula, named: name)
            } catch {
                refusals.append(error)
            }
        }
        guard refusals.isEmpty else { throw DrawError.several(refusals) }
        // The type's text as it was, where what is held aside in it only stands in another order.
        let before = context.before(TypeSchemaProperty.key)?.stringValue
        var text = before.flatMap { says($0, theSameAs: writer.text) ? $0 : nil } ?? writer.text
        // The color the statement gives the type goes on being what its `$color` says, beside the formula it may have.
        if let color = context.held(ColorProperty.key)?.stringValue.flatMap(ShapeColor.init), let said = TypeColorDirective.text(text, saying: color) { text = said }
        return DrawAttributeWritten([TypeSchemaProperty.key: .string(text)], warnings: writer.warnings)
    }

    /// The shape's own formulas with each of these set, and what was typed under its name taken away, but where the statement itself
    /// types that. A name is a value's it has, by its key or what it is called, else a new one's; `null` takes a formula off.
    static func writtenOnOne(_ value: JSONValue, _ context: DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten {
        let properties = context.editor.formulaTargetSlots
        let record = context.editor.shape(inFile: context.shape), index = context.editor.formulas
        let isValued = context.editor.registry.properties(for: context.kind).contains(FieldValuesProperty.key)
        let given = try given(value, as: context.text) { formula, name -> DrawError? in
            // One of a property's many slots is its own where the shape's kind takes it.
            let many = index?.target(name, of: context.kind).map { type(of: $0).hasManySlots } == true
            if !isValued, !name.hasPrefix("$"), formula != .null {
                return DrawError("\(name): it holds no values, so a formula has nothing to fill", reason: invalidValue)
            }
            return refusal(of: formula, named: name, properties: many ? properties.union([name]) : properties)
        }
        var formulas = kept(context.held(FormulasProperty.key)), warnings: [DrawIssue] = []
        let before = kept(context.before(FormulasProperty.key))
        let names = record.flatMap { index?.key(of: $0) }, theirs = record.flatMap { context.editor.fieldBook?.fields(of: $0).fields.map(\.field) } ?? []
        let typed = context.held(FieldValuesProperty.key)?.objectValue ?? [:], types = context.written(FieldValuesProperty.key)?.objectValue ?? [:]
        // Its own values are read off the statement, never off the file: a first writing may have made one there of a name that a type
        // the run draws turns out to have.
        let own = Set(typed.keys).union(formulas.bySlot.keys.filter(SchemaDirectives.isField)).subtracting(theirs.map(\.name)).sorted().map { ChainField(name: $0, schema: .null) }
        let fields = theirs + own
        var left = typed, said: [String: String] = [:], refusals: [DrawError] = []
        var recolors = false
        for (name, text) in given {
            let isProperty = name.hasPrefix("$")
            let found = isProperty ? nil : fields.first { $0.name == name } ?? field(called: name, in: theirs) ?? field(called: name, in: own)
            let key = found?.name ?? (isProperty || isKey(name) ? name : SchemaFields.key(forName: name) ?? name)
            if let other = said.updateValue(name, forKey: key) {
                refusals.append(twice(name, other, as: key))
                continue
            }
            guard let text else {
                if formulas[key] == nil, let issue = nothingToTakeOff(name, key, names.flatMap { index?.names(for: $0) }, in: fields) { warnings.append(issue) }
                formulas[key] = nil
                continue
            }
            // A color set by hand gives way to a formula, as a value typed does.
            if name == TypeColorDirective.key, context.written(ColorProperty.key) == nil { recolors = true }
            var formula = FormulaText(text, names: (formulas[key] ?? before[key])?.formula?.names ?? [:])
            if let index, let names {
                formula = index.bound(FormulaText(text, names: meant(by: text, before: formula.names, index, for: names)), for: names)
                if let problem = index.problem(with: formula, for: names) { warnings.append(warning(of: problem, named: name)) }
            }
            formulas[key] = KeptFormula(formula)
            if types[key] ?? .null == .null { left[key] = nil }
        }
        guard refusals.isEmpty else { throw DrawError.several(refusals) }
        var values: [PropertyKey: JSONValue] = [FormulasProperty.key: formulas.isEmpty ? .null : (try? JSONValue(encoding: formulas)) ?? .null]
        if left != typed { values[FieldValuesProperty.key] = left.isEmpty ? .null : .object(left) }
        if recolors, context.held(ColorProperty.key) != nil { values[ColorProperty.key] = .null }
        return DrawAttributeWritten(values, warnings: warnings)
    }

    private static func kept(_ value: JSONValue?) -> ShapeFormulas {
        (try? value?.decode(ShapeFormulas.self)) ?? ShapeFormulas()
    }

    /// The formulas a statement gives, by name in the order it says them, nil for one it takes off; every one that can't be is a refusal
    /// of its own.
    private static func given(_ value: JSONValue, as text: String,
                              refusing: (JSONValue, String) -> DrawError?) throws(DrawError) -> [(name: String, formula: String?)] {
        let key = FormulasProperty.key.rawValue
        guard let given = value.objectValue else {
            throw DrawError("\(key): takes a formula for each value", reason: invalidValue, hint: "\(key): {\"<name>\": \"<formula>\"}; null in a formula's place takes it off")
        }
        let names = (try? JSONReader.read(text))?.members?.map(\.key) ?? given.keys.sorted()
        let refusals = names.compactMap { refusing(given[$0] ?? .null, $0) }
        guard refusals.isEmpty else { throw DrawError.several(refusals) }
        return names.map { ($0, given[$0]?.stringValue) }
    }

    /// Two names of one statement that are one value's.
    private static func twice(_ name: String, _ other: String, as key: String) -> DrawError {
        DrawError(other == name ? "\(name) is given two formulas" : "\"\(other)\" and \"\(name)\" are one value, \(key), given two formulas", reason: invalidValue, hint: "leave one out")
    }

    /// What to say of a formula taken off a shape that has none of its own there: a type of it gives it, or the shape has nothing so
    /// called. Nil for a value with no formula.
    private static func nothingToTakeOff(_ name: String, _ key: String, _ names: FormulaNames?, in fields: [ChainField]) -> DrawIssue? {
        let property = FormulasProperty.key.rawValue
        if key.hasPrefix("$") {
            return names?.targets[key]?.formula == nil ? nil
                : DrawIssue("\(name): a type of it gives that formula, so it stays", field: property, hint: "take it off there, or give this shape one of its own")
        }
        if names?.values.contains(where: { $0.key == key && $0.formula != nil }) == true {
            return DrawIssue("\(name): a type of it gives that formula, so it stays", field: property, hint: "take it off there, or give this shape one of its own")
        }
        return fields.contains { $0.name == key } ? nil : DrawIssue("\(name): it has no value called that, so nothing was taken off", field: property, hint: nil)
    }

    /// The shapes a formula's names meant, less each that is called something else by now where another is called what the name
    /// says: a script says a name as it is today.
    public static func meant(by formula: String, before: [String: ShapeID], _ index: FormulaIndex, for names: FormulaNamesKey) -> [String: ShapeID] {
        guard !before.isEmpty else { return before }
        let today = index.bound(FormulaText(formula), for: names).names
        guard before.contains(where: { name, shape in today[name].map { $0 != shape } ?? false }) else { return before }
        let called = index.worded(FormulaText(formula, names: before), for: names).names
        return before.filter { name, shape in today[name] == nil || called[name] == shape }
    }

    fileprivate static func warning(of problem: FormulaProblem, named name: String) -> DrawIssue {
        DrawIssue("\(name): \(problem.message)", field: FormulasProperty.key.rawValue, hint: problem.offer)
    }

    /// Whether a name is written as a key is, and not as words.
    private static func isKey(_ name: String) -> Bool {
        name.first?.isLetter == true && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    /// The field a name says: by its key, then by what it is called, as names are told apart in a formula.
    nonisolated static func field(called name: String, in fields: [ChainField]) -> ChainField? {
        if let field = fields.first(where: { $0.name == name }) { return field }
        let key = SchemaFields.key(forName: name), plain = OwnValues.plain(name)
        return fields.first { $0.name == key } ?? (plain.isEmpty ? nil : fields.first { OwnValues.plain(FieldName.words(of: $0)) == plain })
    }

    /// Why one can't be written, whatever the type is; nil for nothing.
    private static func refusal(of formula: JSONValue, named name: String, properties: Set<String>) -> DrawError? {
        if name.hasPrefix("$"), !properties.contains(name) {
            let hint = properties.isEmpty ? "name the value it fills" : "name the value it fills, or \(properties.sorted().joined(separator: ", ")) for a property"
            return DrawError("\(name): a name that starts with $ is no value, and a formula fills a value", reason: invalidValue, hint: hint)
        }
        guard name.hasPrefix("$") || SchemaFields.key(forName: name) != nil else {
            return DrawError("\"\(name)\" is no name for a value: it has no letter or digit in it", reason: invalidValue)
        }
        switch formula {
        case .null: return nil
        case .string(let text): return unreadable(text, named: name)
        default:
            return DrawError("\(name): \(formula.compactText) is no formula", reason: invalidValue, hint: "write it as text: \"\(name)\": \"avg(orders.total)\"")
        }
    }

    /// The refusal of a formula that can't be read, `name` what the script calls it by; nil for one that reads.
    public static func unreadable(_ formula: String, named name: String) -> DrawError? {
        do {
            _ = try FormulaTree(reading: formula)
            return nil
        } catch {
            return DrawError("\(name): \(error.message)", reason: badFormula, hint: error.offer, statement: formula,
                             column: error.range.map { $0.lowerBound + 1 }, length: error.range.map { max($0.count, 1) })
        }
    }

    /// Whether two texts of a schema say the same: their members in order, but for those held aside (`$formulas`, `$color`), which
    /// stand in no order.
    private static func says(_ a: String, theSameAs b: String) -> Bool {
        if a == b { return true }
        guard let a = try? JSONReader.read(a), let b = try? JSONReader.read(b) else { return false }
        func parts(_ root: JSONNode) -> (root: [SchemaMember], fields: [SchemaMember], aside: [String: SchemaValue]) {
            let members = SchemaValue(root).members ?? [], properties = members.first { $0.key == "properties" }?.value.members ?? []
            return (members.filter { $0.key != "properties" }, properties.filter { SchemaDirectives.isField($0.key) },
                    Dictionary(properties.filter { !SchemaDirectives.isField($0.key) }.map { ($0.key, $0.value) }, uniquingKeysWith: { _, last in last }))
        }
        let one = parts(a), other = parts(b)
        return one.root == other.root && one.fields == other.fields && one.aside == other.aside
    }

    /// One statement's formulas on their way into a type.
    @MainActor
    private struct Writer {
        /// The type's schema so far.
        private(set) var text: String
        private(set) var warnings: [DrawIssue] = []
        /// What the script calls each field it has written, by the field's key.
        private var said: [String: String] = [:]
        /// What the formulas said before, with the shapes their names meant.
        private let before: [String: FormulaText]
        /// The fields the types this one builds on give it.
        private let inherited: [Resolved.Field]
        private let shape: ShapeID
        /// Nil where nothing of the type is in the file yet.
        private let names: FormulaNamesKey?
        private let index: FormulaIndex?
        private let types: TypeIndex?

        init(context: DrawAttributeContext, held: String) {
            text = held
            var before: [String: FormulaText] = [:]
            for text in [held, context.before(TypeSchemaProperty.key)?.stringValue].compactMap({ $0 }) {
                guard let level = ChainLevel(schema: text) else { continue }
                for field in level.fields { if let formula = field.formula { before[field.name] = formula } }
                for (slot, kept) in level.directiveFormulas { if let formula = kept.formula { before[slot] = formula } }
            }
            self.before = before
            shape = context.shape
            types = context.editor.types
            inherited = types.flatMap { context.editor.fieldBook?.fields(types: $0.graph.parents(of: context.shape)).fields } ?? []
            names = types?.isType(context.shape) == true ? FormulaNamesKey([context.shape]) : nil
            index = context.editor.formulas
        }

        /// Writes the formula in the field called `name`, or takes that field's off for nil.
        mutating func write(_ formula: String?, named name: String) throws(DrawError) {
            if name.hasPrefix("$") { return try writeProperty(formula, named: name) }
            let schema = TypeSchemaProperty.key.rawValue
            guard let root = try? JSONReader.read(text), root.isObject, let level = ChainLevel(schema: text) else {
                throw DrawError("its \(schema) isn't a JSON object, so it has no fields to fill", reason: FormulaDraw.invalidValue)
            }
            let own = level.fields, theirs = inherited.filter { theirs in !own.contains { $0.name == theirs.field.name } }
            let found = FormulaDraw.field(called: name, in: own + theirs.map(\.field))
            if let found {
                if let other = said.updateValue(name, forKey: found.name) { throw FormulaDraw.twice(name, other, as: found.name) }
            }
            let giver = found.flatMap { found in theirs.first { $0.field.name == found.name }?.source }
            guard let formula else { return takeOff(found, named: name, givenBy: giver) }
            if let found, !FormulaKinds.takes(found) {
                throw DrawError("\(name): no formula fills a field that holds several values or fields of its own", reason: FormulaDraw.invalidValue,
                                hint: "give what it comes to a field of its own")
            }
            let key: String
            if let found {
                key = found.name
                if giver != nil, let repeated = SchemaFields.repeating(found, in: SchemaValue(root)) { text = repeated.pretty }
            } else if let added = SchemaFields.adding(name, kind: kind(of: FormulaText(formula), named: name), to: SchemaValue(root), isKey: FormulaDraw.isKey(name)) {
                key = added.key
                text = added.schema.pretty
                said[key] = name
            } else {
                throw DrawError("its \(schema) has no list of fields to add \(name) to", reason: FormulaDraw.invalidValue)
            }
            text = TypeFormulaBook.text(text, setting: KeptFormula(kept(formula, in: key, named: name)), ofField: key) ?? text
        }

        /// The formula of a property the type's shapes take one for (`$color`), kept in the member the type holds it in.
        private mutating func writeProperty(_ formula: String?, named name: String) throws(DrawError) {
            let schema = TypeSchemaProperty.key.rawValue
            guard let formula else {
                if ChainLevel(schema: text)?.directiveFormulas[name] == nil { warn("\(name): it has none, so nothing was taken off", hint: nil) }
                text = TypeFormulaBook.text(text, setting: KeptFormula(), ofDirective: name) ?? text
                return
            }
            if let other = said.updateValue(name, forKey: name) { throw FormulaDraw.twice(name, other, as: name) }
            guard let written = TypeFormulaBook.text(text, setting: KeptFormula(kept(formula, in: name, named: name)), ofDirective: name) else {
                throw DrawError("its \(schema) isn't a JSON object, so it has no member for \(name)", reason: FormulaDraw.invalidValue)
            }
            text = written
        }

        private mutating func takeOff(_ field: ChainField?, named name: String, givenBy giver: ShapeID?) {
            if let field, let giver {
                guard field.formula != nil else { return }
                warn("\(name): \(types?.name(of: giver) ?? "a type it builds on") gives that formula, so it stays", hint: "take it off there, or give the field one here")
            } else if let field {
                text = TypeFormulaBook.text(text, setting: KeptFormula(), ofField: field.name) ?? text
            } else {
                let fields = ChainLevel(schema: text)?.fields.filter { $0.formula != nil }.map(\.name) ?? []
                warn("\(name): it has no field called that, so nothing was taken off", hint: fields.isEmpty ? nil : "its formulas fill \(fields.joined(separator: ", "))")
            }
        }

        /// The formula as the field keeps it, with the shapes its names mean.
        private mutating func kept(_ formula: String, in field: String, named name: String) -> FormulaText {
            guard let index, let names else { return FormulaText(formula, names: before[field]?.names ?? [:]) }
            let kept = index.bound(FormulaText(formula, names: FormulaDraw.meant(by: formula, before: before[field]?.names ?? [:], index, for: names)), for: names)
            if let problem = index.problem(with: kept, for: names) { warn("\(name): \(problem.message)", hint: problem.offer) }
            return kept
        }

        private mutating func warn(_ message: String, hint: String?) {
            warnings.append(DrawIssue(message, field: FormulasProperty.key.rawValue, hint: hint))
        }

        /// The kind of field a formula is given: that of the field of its name a type this one builds on has, else what the formula most
        /// likely comes to, else text.
        private func kind(of formula: FormulaText, named name: String) -> DefinedKind {
            let inherited = names.flatMap { index?.names(for: $0) }?.values.first { $0.key == name && $0.giver != shape }?.kind
            return DefinedKind(inherited ?? index?.likelyKind(of: formula, for: names ?? FormulaNamesKey([]))) ?? .text
        }
    }
}

extension FormulaDraw {
    /// What a type's row calls a shape of it: its title, or, of an arrow, the titles at its ends, as a draw's rows say one; and what they are put in order by.
    public static func called(_ record: AnyShapeRecord, in editor: CanvasEditor) -> (order: String, members: JSONObject) {
        func title(_ id: ShapeID) -> String { editor.shape(inFile: id).flatMap { editor.registry.mentionAppearance(of: $0)?.label } ?? "" }
        guard let edge = editor.topology?.edges(carriedBy: record.id, view: .recorded).first(where: \.isConnection) else {
            let title = title(record.id)
            return (title, ["title": .string(title)])
        }
        let from = title(edge.source), to = title(edge.target)
        return (from + " " + to, ["from": .string(from), "to": .string(to)])
    }
}

extension DrawError {
    /// Every refusal of one value, the first as itself.
    public static func several(_ refusals: [DrawError]) -> DrawError {
        guard refusals.count > 1, let first = refusals.first else { return refusals.first ?? DrawError("nothing was written", reason: "internal") }
        return DrawError(first.message, reason: first.reason, hint: first.hint, statement: first.statement, column: first.column, length: first.length, errors: refusals)
    }
}

/// What formulas came to, as a row says it, `"computed": {"averageOrder": 48.5}`, and what is wrong with one that its words alone
/// didn't show.
@MainActor
enum FormulaAnswersSaid {
    static let member = "computed"
    /// How many of a type's shapes its row names.
    private static let named = 5

    /// Whether a run's rows have any to say: a shape it draws has a formula, is a type that gives one, or is of one that does.
    static func applies(to drawn: [AnyShapeRecord], in editor: CanvasEditor) -> Bool {
        guard let formulas = editor.formulas else { return false }
        // Many shapes of a run are of the same types.
        var given: [FormulaNamesKey: Bool] = [:]
        return drawn.contains { record in
            if record[FormulasProperty.self] != nil || gives(record) { return true }
            guard let types = formulas.key(of: record) else { return false }
            let isGiven = given[types] ?? (formulas.names(for: types)?.values.contains { $0.formula != nil } ?? false)
            given[types] = isGiven
            return isGiven
        }
    }

    /// Whether a type of the file gives a formula.
    static func isGiven(in editor: CanvasEditor) -> Bool {
        editor.types?.types.contains { editor.shape(inFile: $0).map(gives) ?? false } ?? false
    }

    private static func gives(_ type: AnyShapeRecord) -> Bool { type[TypeSchemaProperty.self]?.text.contains(TypeFormulaBook.keyword) ?? false }

    static func reports(of shapes: [ShapeID], in editor: CanvasEditor) -> [ShapeID: DrawShapeReport] {
        var reports: [ShapeID: DrawShapeReport] = [:]
        for id in shapes {
            guard let record = editor.shape(inFile: id) else { continue }
            if let schema = record[TypeSchemaProperty.self] {
                let level = ChainLevel(schema: schema.text)
                var given = level?.fields.compactMap { field in field.formula.map { (name: field.name, formula: $0) } } ?? []
                given += (level?.directiveFormulas ?? [:]).compactMap { slot, kept in
                    editor.formulaTargetSlots.contains(slot) ? kept.formula.map { (name: slot, formula: $0) } : nil
                }.sorted { $0.name < $1.name }
                let came = answers(given: given.map(\.name), by: id, in: editor)
                // Once its shapes have been asked: some slips only show on one.
                let slips = given.compactMap { name, formula in
                    slip(editor.formulas?.problem(ofGiver: id, name), of: formula, named: name, for: FormulaNamesKey([id]), in: editor)
                }
                if !came.isEmpty || !slips.isEmpty { reports[id] = DrawShapeReport(warnings: slips, members: came.isEmpty ? [:] : [member: .object(came)]) }
            } else {
                let shown = answers(on: record, in: editor), computed = shown.came
                let wrong = shown.problems.sorted { $0.key < $1.key }, problems = wrong.compactMap { problem(of: $0.key, $0.value) }
                let own = record[FormulasProperty.self], names = own == nil ? nil : editor.formulas?.key(of: record)
                let slips = own == nil ? [] : wrong.compactMap { key, problem in slip(problem, of: own?[key]?.formula, named: key, for: names, in: editor) }
                guard !computed.isEmpty || !problems.isEmpty || !slips.isEmpty else { continue }
                reports[id] = DrawShapeReport(warnings: slips, problems: problems, members: computed.isEmpty ? [:] : [member: .object(computed)])
            }
        }
        return reports
    }

    /// What the formulas of a shape came to, its values' and its properties' (`$color`), and what is wrong with those that came to nothing.
    private static func answers(on record: AnyShapeRecord, in editor: CanvasEditor) -> (came: JSONObject, problems: [String: FormulaProblem]) {
        let shown = editor.fieldBook?.shown(of: record)
        var came = shown?.values.values.filter { shown?.isWorkedOut($0.key) == true } ?? [:], problems = shown?.problems ?? [:]
        // A property's many slots are the ones the shape has formulas of its own in.
        let own = record[FormulasProperty.self]?.bySlot.keys.filter { $0.hasPrefix("$") } ?? []
        for slot in editor.formulaTargetSlots.union(own) {
            guard let answer = editor.formulas?.answer(of: record.id, slot) else { continue }
            if let problem = answer.problem { problems[slot] = problem } else if let value = answer.value, !value.isBlank { came[slot] = value.json }
        }
        return (came, problems)
    }

    /// What to warn of in a formula once its shapes have been asked: a slip its names alone don't show. One they do was said as it was
    /// written (`FormulaDraw`).
    private static func slip(_ problem: FormulaProblem?, of formula: FormulaText?, named key: String, for names: FormulaNamesKey?, in editor: CanvasEditor) -> DrawIssue? {
        guard let problem, problem.kind == .slip, let formula, let names, let formulas = editor.formulas, formulas.problem(with: formula, for: names) == nil else { return nil }
        return FormulaDraw.warning(of: problem, named: key)
    }

    /// What a shape's row says of a formula that has no answer for what its own values are, or for a loop it is in. One that waits for
    /// another shape, or for its type's formula to be mended, has nothing wrong of its own.
    nonisolated static func problem(of key: String, _ problem: FormulaProblem) -> ShapeProblem? {
        switch problem.kind {
        case .value, .unfit, .loop: ShapeProblem(field: key, path: FieldPath().key(key).pointer, class: "wrong", message: problem.message)
        case .slip, .unfinished, .waits: nil
        }
    }

    /// What a type's formulas came to, by field: how many shapes each shows on, how many of those it has no answer for, the first of
    /// the others, and the first it has something wrong to say of, in the order of what each is called. Those whose answers are still
    /// on their way are counted apart (`pending`): a formula that has not come to anything yet is none that came to nothing.
    private static func answers(given fields: [String], by type: ShapeID, in editor: CanvasEditor) -> JSONObject {
        guard !fields.isEmpty, let formulas = editor.formulas, let instances = editor.types?.allInstances(of: type) else { return [:] }
        let shapes = instances.compactMap { id in
            editor.shape(inFile: id).map { (called: FormulaDraw.called($0, in: editor), id: id, record: $0, sources: formulas.sources(of: id), shown: answers(on: $0, in: editor)) }
        }.sorted { ($0.called.order, $0.id.description) < ($1.called.order, $1.id.description) }
        var said: JSONObject = [:]
        let isArriving = formulas.isBusy
        for field in fields {
            let pending = isArriving ? shapes.count { $0.sources[field] == nil && formulas.held(in: field, on: $0.record) == nil } : 0
            var count = 0, blank = 0, first: [JSONValue] = [], wrong: [JSONValue] = []
            for shape in shapes where shape.sources[field] == .giver(type) || isBlank(field, by: type, on: shape.record, in: editor) {
                count += 1
                if let answer = shape.shown.came[field] {
                    if first.count < named { first.append(.object(shape.called.members.merging(["answer": answer]) { $1 })) }
                    continue
                }
                blank += 1
                if wrong.count < named, let problem = shape.shown.problems[field].flatMap({ problem(of: field, $0) }) {
                    wrong.append(.object(shape.called.members.merging(["message": .string(problem.message)]) { $1 }))
                }
            }
            var members: JSONObject = ["shapes": .number(Double(count)), "blank": .number(Double(blank)), "first": .array(first)]
            if !wrong.isEmpty { members["wrong"] = .array(wrong) }
            if pending > 0 { members["pending"] = .number(Double(pending)) }
            said[field] = .object(members)
        }
        return said
    }

    /// Whether a type's formula of a property comes to nothing on a shape that says nothing of its own there: the property is the next of what
    /// gives it one (a color, the type's own), so nobody's formula shows in it.
    private static func isBlank(_ slot: String, by type: ShapeID, on record: AnyShapeRecord, in editor: CanvasEditor) -> Bool {
        guard let target = editor.registry.contributions(to: FormulaTargets.self, for: record.kind).first(where: { Swift.type(of: $0).slot == slot }),
              target.typed(on: record) == nil, let formulas = editor.formulas, formulas.sources(of: record.id)[slot] == nil,
              let names = formulas.key(of: record).flatMap(formulas.names(for:)) else { return false }
        return names.targets[slot]?.giver == type
    }
}
