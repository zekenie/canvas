import Canvas
import CanvasRPC
import Foundation
import Formulas

// A small world for tests, written out by hand: types with fields, relationships with rows, shapes with values typed on them and
// formulas of their own, frames that hold shapes, arrows between them, titles. Queries are answered by closures that tests give.
// A value shows what is typed, else the shape's own formula, else its type's, as a note does.

typealias Values = [(String, FormulaValue)]

final class TestBoard: FormulaWorld {
    struct Field {
        var key: String
        var label: String?
        var kind: FormulaKind
        var formula: String?
    }

    struct TypeDefinition {
        var title: String
        var color: String?
        var colorFormula: String?
        var fields: [Field]
        var note: String
    }

    struct Relation {
        var title: String
        var from: String
        var to: String
        var fromRow: String?
        var toRow: String?
        var fields: [Field]
    }

    struct Shape {
        var title: String
        var isFrame = false
        var isTypeNote: String?
        var container: String?
        var types: [String] = []
        var own: [(key: String, value: FormulaValue)] = []
        var formulas: [String: String] = [:]
        var declared: [String] = []
    }

    struct Arrow {
        var from: String
        var to: String
        var type: String?
        var declares: String?
        var own: [(key: String, value: FormulaValue)] = []
    }

    var today = FormulaDay(year: 2026, month: 12, day: 12)
    private(set) var types: [String: TypeDefinition] = [:]
    private(set) var relations: [String: Relation] = [:]
    private(set) var relationOrder: [String] = []
    private(set) var shapes: [(key: String, shape: Shape)] = []
    private(set) var arrows: [(key: String, arrow: Arrow)] = []
    private var ids: [String: ShapeID] = [:]
    private var keys: [ShapeID: String] = [:]
    /// What a query in braces finds, by its text, for the shape the formula is for.
    var queries: [String: (String?) -> [String]] = [:]
    /// What was read of the world, to hold what a run asks for at once.
    var asks: [String] = []
    private var running: [String] = []

    // MARK: Building

    func id(_ key: String) -> ShapeID {
        if let id = ids[key] { return id }
        let id = ShapeID(UUID())
        ids[key] = id
        keys[id] = key
        return id
    }

    func key(_ id: ShapeID) -> String { keys[id] ?? "?" }

    func type(_ key: String, _ title: String, color: String? = nil, colorFormula: String? = nil, fields: [Field], note: String) {
        types[key] = TypeDefinition(title: title, color: color, colorFormula: colorFormula, fields: fields, note: note)
        shapes.append((note, Shape(title: title, isTypeNote: key)))
    }

    func relation(_ key: String, _ title: String, from: String, to: String, fromRow: String? = nil, toRow: String? = nil, fields: [Field] = [], declaredBy arrow: String) {
        relations[key] = Relation(title: title, from: from, to: to, fromRow: fromRow, toRow: toRow, fields: fields)
        relationOrder.append(key)
        arrows.append((arrow, Arrow(from: types[from]?.note ?? "", to: types[to]?.note ?? "", declares: key)))
    }

    func note(_ key: String, _ title: String, in container: String? = nil, types: [String] = [], own: Values = [], formulas: [String: String] = [:], declared: [String] = []) {
        shapes.append((key, Shape(title: title, container: container, types: types, own: own.map { ($0.0, $0.1) }, formulas: formulas, declared: declared)))
    }

    func frame(_ key: String, _ title: String, in container: String? = nil, types: [String] = [], own: Values = [], formulas: [String: String] = [:]) {
        shapes.append((key, Shape(title: title, isFrame: true, container: container, types: types, own: own.map { ($0.0, $0.1) }, formulas: formulas)))
    }

    func arrow(_ key: String, from: String, to: String, type: String? = nil, own: Values = []) {
        arrows.append((key, Arrow(from: from, to: to, type: type, own: own.map { ($0.0, $0.1) })))
    }

    func update(_ key: String, _ change: (inout Shape) -> Void) {
        guard let index = shapes.firstIndex(where: { $0.key == key }) else { return }
        change(&shapes[index].shape)
    }

    func setType(_ key: String, field: String, _ change: (inout Field) -> Void) {
        guard let index = types[key]?.fields.firstIndex(where: { $0.key == field }) else { return }
        change(&types[key]!.fields[index])
    }

    func setArrowValues(_ key: String, _ values: Values) {
        guard let index = arrows.firstIndex(where: { $0.key == key }) else { return }
        arrows[index].arrow.own = values.map { ($0.0, $0.1) }
    }

    func addField(_ key: String, _ field: Field) { types[key]?.fields.append(field) }

    func appendArrow(_ key: String, _ arrow: Arrow) { arrows.append((key, arrow)) }

    func shape(_ key: String) -> Shape? { shapes.first { $0.key == key }?.shape }

    func field(_ key: String, _ kind: FormulaKind, label: String? = nil, formula: String? = nil) -> Field {
        Field(key: key, label: label, kind: kind, formula: formula)
    }

    // MARK: Names

    private func isArrow(_ key: String) -> Bool { arrows.contains { $0.key == key } }

    private func label(of field: Field) -> String { field.label ?? TestNames.worded(field.key) }

    func key(of shape: String) -> FormulaNamesKey {
        FormulaNamesKey((self.shape(shape)?.types ?? []).compactMap { types[$0] }.map { id($0.note) })
    }

    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames {
        // Latest first: of two types that give one name, the one given last wins.
        let typeKeys = key.givers.compactMap { giver in types.first { $0.value.note == self.key(giver) }?.key }
        var values: [FormulaNames.Value] = [], seen: Set<String> = []
        for typeKey in typeKeys.reversed() {
            guard let type = types[typeKey] else { continue }
            for field in type.fields where seen.insert(field.key).inserted {
                values.append(FormulaNames.Value(key: field.key, label: label(of: field), kind: field.kind, giver: id(type.note), formula: field.formula.map { FormulaText($0) }))
            }
        }
        var rows: [FormulaNames.Row] = []
        for typeKey in typeKeys {
            for relationKey in relationOrder {
                guard let relation = relations[relationKey] else { continue }
                let declared = arrows.filter { $0.arrow.declares == relationKey }.map { id($0.key) }
                if relation.to == typeKey, let from = types[relation.from] {
                    let search = FormulaNames.Row.Search(query: ":is-a(#\(relationKey)):ends-at(:scope)", nearIsStart: false)
                    rows.append(FormulaNames.Row(label: relation.toRow ?? from.title.lowercased(), declared: declared, searches: [search], far: [FormulaNamesKey([id(from.note)])]))
                }
                if relation.from == typeKey, let to = types[relation.to] {
                    let search = FormulaNames.Row.Search(query: ":is-a(#\(relationKey)):starts-at(:scope)", nearIsStart: true)
                    rows.append(FormulaNames.Row(label: relation.fromRow ?? relation.title.lowercased(), declared: declared, searches: [search], far: [FormulaNamesKey([id(to.note)])]))
                }
            }
        }
        var targets: [String: FormulaNames.Target] = [:]
        if let colored = typeKeys.reversed().first(where: { types[$0]?.color != nil || types[$0]?.colorFormula != nil }), let type = types[colored] {
            targets["$color"] = FormulaNames.Target(giver: id(type.note), formula: type.colorFormula.map { FormulaText($0) }, given: type.color.map { .text($0) } ?? .blank)
        }
        return FormulaNames(title: typeKeys.last.flatMap { types[$0]?.title }, values: values, rows: rows, targets: targets)
    }

    func subjects(_ shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaSubject?] {
        asks.append("subjects \(shapes.count)")
        var result: [FormulaSubject?] = []
        for id in shapes {
            let key = self.key(id)
            if let arrow = arrows.first(where: { $0.key == key })?.arrow {
                let fields = (arrow.type.flatMap { relations[$0] }?.fields ?? [])
                let values = fields.map { FormulaNames.Value(key: $0.key, label: label(of: $0), kind: $0.kind, giver: id) }
                result.append(FormulaSubject(names: FormulaNames(title: arrow.type.flatMap { relations[$0]?.title }, values: values), own: arrow.own.map(\.key), isArrow: true))
                continue
            }
            guard let shape = self.shape(key), shape.isTypeNote == nil else {
                result.append(nil)
                continue
            }
            let names = try names(for: self.key(of: key))
            let named = Set(names.values.map(\.key))
            var own: [String] = []
            for entry in shape.own where !named.contains(entry.key) && !own.contains(entry.key) { own.append(entry.key) }
            for formula in shape.formulas.keys.sorted() where !named.contains(formula) && !own.contains(formula) && !formula.hasPrefix("$") { own.append(formula) }
            result.append(FormulaSubject(names: names, own: own, isOpenPlace: shape.isFrame))
        }
        return result
    }

    // MARK: Values

    func values(in slot: String, of shapes: [ShapeID]) throws(FormulaHalt) -> [FormulaValue] {
        asks.append("values \(slot) \(shapes.count)")
        return shapes.map { shown(key($0), slot).value }
    }

    /// What a shape shows in a slot, and what is wrong with it where it shows nothing.
    func shown(_ shape: String, _ slot: String) -> (value: FormulaValue, problem: FormulaProblem?) {
        if let arrow = arrows.first(where: { $0.key == shape })?.arrow {
            return (arrow.own.first { $0.key == slot }.map { $0.value } ?? .blank, nil)
        }
        guard let record = self.shape(shape), record.isTypeNote == nil else { return (.blank, nil) }
        let typeKeys = record.types.reversed()
        let field = typeKeys.lazy.compactMap { self.types[$0]?.fields.first { $0.key == slot } }.first
        // What was typed stands over every formula, unless it isn't of the field's kind: then it reads as blank.
        if let typed = record.own.first(where: { $0.key == slot })?.value, !typed.isBlank {
            if let problem = field?.kind.problem(typed: typed) { return (.blank, problem) }
            return (typed, nil)
        }
        var formula = record.formulas[slot]
        var rest: FormulaValue = .blank
        if formula == nil {
            if slot == "$color" {
                let type = typeKeys.compactMap { types[$0] }.first { $0.color != nil || $0.colorFormula != nil }
                formula = type?.colorFormula
                rest = type?.color.map { .text($0) } ?? .blank
            } else {
                formula = field?.formula
            }
        } else if slot == "$color" {
            rest = typeKeys.compactMap { types[$0]?.color }.first.map { .text($0) } ?? .blank
        }
        guard let formula else { return (rest, nil) }
        let name = "\(shape) \(slot)"
        guard !running.contains(name) else { return (.blank, nil) }
        running.append(name)
        defer { running.removeLast() }
        let evaluation = try? FormulaEvaluator().evaluate(FormulaText(formula), for: id(shape), in: self)
        switch evaluation?.outcome {
        case .value(let value)?:
            var answer = value
            if answer.isBlank { answer = rest }
            if let field, let problem = field.kind.problem(answer: answer, label: label(of: field)) { return (.blank, problem) }
            return (answer, nil)
        case .problem(let problem)?:
            return (.blank, problem)
        case nil:
            return (.blank, nil)
        }
    }

    func glance(at slot: String, of shape: ShapeID) -> FormulaValue {
        shown(key(shape), slot).value
    }

    // MARK: Lists

    func items(_ list: FormulaList, of shapes: [ShapeID]) throws(FormulaHalt) -> [[FormulaItem]] {
        asks.append("items \(shapes.count)")
        return shapes.map { id in
            let key = self.key(id)
            switch list {
            case .inside:
                return self.shapes.filter { $0.shape.container == key }.map { FormulaItem(self.id($0.key)) }
            case .parent:
                return self.shape(key)?.container.map { [FormulaItem(self.id($0))] } ?? []
            case .incoming:
                return arrows.filter { $0.arrow.to == key && $0.arrow.declares == nil }.map { FormulaItem(self.id($0.arrow.from), via: self.id($0.key)) }
            case .outgoing:
                return arrows.filter { $0.arrow.from == key && $0.arrow.declares == nil }.map { FormulaItem(self.id($0.arrow.to), via: self.id($0.key)) }
            case .from:
                return arrows.first { $0.key == key }.map { [FormulaItem(self.id($0.arrow.from))] } ?? []
            case .to:
                return arrows.first { $0.key == key }.map { [FormulaItem(self.id($0.arrow.to))] } ?? []
            case .row(let row):
                guard let declaring = row.declared.first, let relation = arrows.first(where: { $0.key == self.key(declaring) })?.arrow.declares,
                      let isStart = row.searches.first?.nearIsStart else { return [] }
                return arrows.filter { $0.arrow.type == relation && (isStart ? $0.arrow.from : $0.arrow.to) == key }
                    .map { FormulaItem(self.id(isStart ? $0.arrow.to : $0.arrow.from), via: self.id($0.key)) }
            }
        }
    }

    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] {
        asks.append("found")
        // A kind's name on its own finds the shapes of that kind: the test board has notes and frames.
        if queries[query] == nil, !query.isEmpty, query.allSatisfy({ $0.isLetter || $0 == "-" }) {
            return shapes.filter { !$0.shape.isFrame && $0.shape.isTypeNote == nil }.map { id($0.key) }
        }
        guard let answer = queries[query] else {
            throw .problem(FormulaProblem(.slip, short: "doesn’t read", message: "The query \(query) isn’t one the test board answers."))
        }
        return answer(shape.map { key($0) }).map { id($0) }
    }

    func titles(of shapes: [ShapeID]) throws(FormulaHalt) -> [String?] {
        asks.append("titles \(shapes.count)")
        return shapes.map { id in
            let key = self.key(id)
            return self.shape(key)?.title ?? arrows.first { $0.key == key }.flatMap { $0.arrow.type.flatMap { relations[$0]?.title } }
        }
    }

    func isValueSomewhere(_ name: String) throws(FormulaHalt) -> Bool {
        let wanted = TestNames.plain(name)
        for entry in shapes where entry.shape.isTypeNote == nil {
            guard let subject = try subjects([id(entry.key)])[0] else { continue }
            for value in subject.names.values where TestNames.plain(value.label) == wanted || TestNames.plain(value.key) == wanted { return true }
            for own in subject.own where TestNames.plain(own) == wanted { return true }
        }
        let defined = types.values.flatMap(\.fields) + relations.values.flatMap(\.fields)
        return defined.contains { TestNames.plain(label(of: $0)) == wanted || TestNames.plain($0.key) == wanted }
            || arrows.contains { $0.arrow.own.contains { TestNames.plain($0.key) == wanted } }
    }

    func kinds(called name: String) throws(FormulaHalt) -> [FormulaKind] {
        let wanted = TestNames.plain(name)
        var result: [FormulaKind] = []
        func add(_ kind: FormulaKind) { if !result.contains(kind) { result.append(kind) } }
        let defined = types.sorted { $0.key < $1.key }.flatMap(\.value.fields) + relations.sorted { $0.key < $1.key }.flatMap(\.value.fields)
        for field in defined where TestNames.plain(label(of: field)) == wanted || TestNames.plain(field.key) == wanted { add(field.kind) }
        let declared = Set(result.isEmpty ? [] : defined.map(\.key))
        for entry in shapes where entry.shape.isTypeNote == nil {
            let own = entry.shape.own.map(\.key) + entry.shape.formulas.keys
            for key in own where TestNames.plain(key) == wanted && !(declared.contains(key) && !entry.shape.types.isEmpty) { add(.any) }
        }
        return result
    }

    func isRowSomewhere(_ name: String) throws(FormulaHalt) -> Bool {
        let wanted = TestNames.plain(name)
        for relation in relations.values {
            let to = relation.toRow ?? types[relation.from]?.title.lowercased() ?? "", from = relation.fromRow ?? relation.title.lowercased()
            if TestNames.plain(to) == wanted || TestNames.plain(from) == wanted { return true }
        }
        return false
    }

    func numberNames() -> [String] {
        var counts: [String: Int] = [:], order: [String] = []
        for entry in shapes where entry.shape.isTypeNote == nil {
            let named = types.values.flatMap { $0.fields }
            for own in entry.shape.own where own.value == own.value.numberOnly || named.contains(where: { $0.key == own.key && $0.kind == .number }) {
                let name = TestNames.worded(own.key)
                if counts[name] == nil { order.append(name) }
                counts[name, default: 0] += 1
            }
        }
        return order.enumerated().sorted { counts[$0.element]! != counts[$1.element]! ? counts[$0.element]! > counts[$1.element]! : $0.offset < $1.offset }.map(\.element)
    }

    func shapes(called title: String) -> [ShapeID] {
        shapes.filter { $0.shape.isTypeNote == nil && TestNames.plain($0.shape.title) == TestNames.plain(title) }.map { id($0.key) }
    }

    // MARK: What a test asks

    /// What a formula comes to for a shape, written as a person writes it: its problem as the app words it, or
    /// the answer as shown.
    func says(_ shape: String, _ formula: String) -> String {
        do {
            let evaluation = try FormulaEvaluator().evaluate(FormulaText(formula, order: .labelsFirst), for: id(shape), in: self)
            switch evaluation.outcome {
            case .problem(let problem): return "! " + problem.line
            case .value(let value): return value.shown(today: today, title: { self.shape(self.key($0))?.title })
            }
        } catch {
            return "not ready"
        }
    }

    /// A formula worked out, in full: for a shape or for none, as it was kept, with what it read where asked.
    func evaluate(_ shape: String?, _ formula: FormulaText, explaining: Bool = false, several: Bool = false, functions: FormulaFunctionTable = .standard) -> FormulaEvaluation {
        do {
            return try FormulaEvaluator(functions: functions).evaluate(formula, for: shape.map { id($0) }, in: self, allowsSeveral: several, isExplaining: explaining)
        } catch {
            return FormulaEvaluation(outcome: .problem(FormulaProblem(.slip, short: "not ready", message: "not ready")), working: nil)
        }
    }

    /// As a person writes it.
    func evaluate(_ shape: String?, _ text: String, explaining: Bool = false, several: Bool = false) -> FormulaEvaluation {
        evaluate(shape, FormulaText(text, order: .labelsFirst), explaining: explaining, several: several)
    }

    /// What a shape shows in a slot, as the app shows it: the answer, or why there is none.
    func shows(_ shape: String, _ slot: String) -> String {
        let (value, problem) = shown(shape, slot)
        if let problem { return "! " + problem.short + " | " + problem.message }
        return value.shown(today: today)
    }
}

extension FormulaValue {
    /// Itself where it is a number, else blank.
    var numberOnly: FormulaValue {
        if case .number = self { self } else { .blank }
    }
}

enum TestNames {
    static func plain(_ name: String) -> String {
        var result = ""
        for character in name.lowercased() where character.isLetter || character.isNumber { result.append(character) }
        return result
    }

    static func worded(_ key: String) -> String {
        var result = "", previous: Character?
        for character in key {
            if character.isUppercase, let previous, previous.isLowercase || previous.isNumber {
                result.append(" ")
                result.append(contentsOf: character.lowercased())
            } else {
                result.append(character)
            }
            previous = character
        }
        return result
    }
}
