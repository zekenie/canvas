import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Queries
import QueryLanguage
import TestKit
import Topology

// What the kept answers are held to. Each formula of the file is worked out once over the file as it is, reading for every other
// what the service says that one came to, and has to come to what the service says it came to itself: where each is right by what
// the rest say, all are. What is in a loop is held to what a loop is: what a formula read, and what that read, leads back to it.
// The names, the lists and the queries are found here by looking through every shape, with none of the graph's own code.

@MainActor
final class PlainAnswers {
    /// What reads something, or is read.
    private enum Node: Hashable {
        case cell(ShapeID, String)
        case formula(ShapeID, String, FormulaSource)
        /// A part of formulas that is the same for every shape.
        case part(FormulaText)
    }

    /// A formula that fills a slot.
    private struct Layer {
        let source: FormulaSource
        let text: FormulaText
        /// What the service says it came to; nil for nothing yet.
        let claim: FormulaAnswer.Outcome?
        /// What it says of it, where it says it of this one.
        var answer: FormulaAnswer?

        var isInLoop: Bool { if case .problem(let problem)? = claim { problem.kind == .loop } else { false } }
    }

    private struct Cell {
        var typed: FormulaValue?
        var layers: [Layer] = []
        var given = FormulaValue.blank
        /// Whether a formula that comes to nothing gives way to the next.
        var givesWay = false

        /// The layer that shows; nil where what is typed or given does.
        var showing: Int? { typed == nil ? layers.firstIndex { !(givesWay && $0.claim == .value(.blank)) } : nil }

        /// Those that stand under what shows.
        var covered: ArraySlice<Layer> { typed != nil ? layers[...] : layers[(showing.map { $0 + 1 } ?? layers.count)...] }

        /// Those it looks at: the first, and each next where those before gave way to it. One in a loop, which is the cell's own loop,
        /// reads as nothing and gives way as that.
        var looked: [Layer] {
            guard typed == nil else { return [] }
            let last = layers.firstIndex { !(givesWay && ($0.claim == .value(.blank) || $0.isInLoop)) }
            return Array(layers[...(last ?? layers.count - 1)])
        }
    }

    /// What something waits for: whose trouble it is, and what is said of it; nothing for one in a loop.
    private struct Trouble {
        let shape: ShapeID
        let line: String?
    }

    /// What one formula came to here, before loops are known.
    private struct Worked {
        var value = FormulaValue.blank
        var problem: FormulaProblem?
        var trouble: Trouble?
        var emptyRow: String?
        var lacks: [FormulaLack] = []
    }

    let today: FormulaDay
    private let editor: CanvasEditor
    private let index: FormulaIndex
    private let evaluator = FormulaEvaluator()
    private let checker = FormulaChecker()

    private var records: [ShapeID: AnyShapeRecord] = [:]
    private var order: [ShapeID] = []
    private var places: [ShapeID: Int] = [:]
    private var parents: [ShapeID: ShapeID] = [:]
    private var links: [(id: ShapeID, from: ShapeID, to: ShapeID)] = []
    private var types: [ShapeID] = []

    private var made: [FormulaNamesKey: FormulaNames] = [:]
    private var edges: [Node: [Node]] = [:]
    private var reached: [Node: Set<Node>] = [:]
    private var parts: [FormulaText: Worked] = [:]
    private var refusals: [FormulaText: FormulaProblem] = [:]
    private var called: [String: [FormulaKind]] = [:]
    private lazy var ends = Goods.ends(in: editor)

    /// How many answers of each sort there were, to hold that what is checked has them all.
    private(set) var met: [String: Int] = [:]

    /// What the formula being worked out has read, and the first trouble it came to.
    private var reads: [Node] = []
    private var trouble: Trouble?
    /// The part being worked out, if one is.
    private var working: FormulaText?

    init(_ editor: CanvasEditor, today: FormulaDay = decemberDay) {
        self.editor = editor
        self.today = today
        index = editor.formulas!
        let topology = editor.topology!.snapshot()
        topology.forEachShape { record, _ in
            places[record.id] = order.count
            order.append(record.id)
            records[record.id] = record
            parents[record.id] = topology.parent(of: record.id)
        }
        for id in order {
            guard let link = records[id]?.props as? Link, let from = link.from, let to = link.to, records[from] != nil, records[to] != nil else { continue }
            for start in standing(for: from) { for end in standing(for: to) { links.append((id, start, end)) } }
        }
        types = order.filter { records[$0]?[Recipes.self] != nil }
    }

    /// What a link that ends at a shape ends at: what a buoy stands for, each once, where it stands for anything; the shape else.
    private func standing(for id: ShapeID) -> [ShapeID] {
        guard let buoy = records[id]?.props as? Buoy else { return [id] }
        var found: [ShapeID] = []
        for shape in buoy.stands.map(\.shape) {
            if let record = records[shape], !record.isOpaque, !isKind(shape, Buoy.kind), record[Flagged.self] != true, !found.contains(shape) { found.append(shape) }
        }
        return found.isEmpty ? [id] : found
    }

    // MARK: Holding the answers to it

    /// Every way in which the service's answers are not what the file says.
    func check() -> [String] {
        var wrong: [String] = []
        var worked: [(shape: ShapeID, slot: String, layer: Layer, came: Worked)] = []
        for id in order {
            let slots = slots(of: id), sources = index.sources(of: id)
            for name in Set(sources.keys).union(index.answers(of: id).keys) where !slots.contains(name) { wrong.append("\(called(id)) \(name) has an answer and no formula") }
            for slot in slots {
                let cell = cell(slot, of: id)
                let shows = cell.showing.map { cell.layers[$0].source }
                if sources[slot] != shows { wrong.append("\(called(id)) \(slot) shows \(words(sources[slot])), not \(words(shows))") }
                if index.covered(of: id, slot).map(\.source) != cell.covered.map(\.source) { wrong.append("\(called(id)) \(slot) covers \(index.covered(of: id, slot).map(\.source))") }
                edges[.cell(id, slot)] = cell.looked.map { .formula(id, slot, $0.source) }
                for layer in cell.layers {
                    if layer.claim == nil { wrong.append("\(called(id)) \(slot) (\(words(layer.source))) was never worked out") }
                    worked.append((id, slot, layer, workOut(layer, slot, on: id)))
                }
            }
        }
        for one in worked {
            let expected = outcome(of: one.came, as: .formula(one.shape, one.slot, one.layer.source), source: one.layer.source)
            met[sort(of: expected), default: 0] += 1
            if let answer = one.layer.answer, answer.outcome == expected, answer.emptyRow != (expected == .value(.blank) ? one.came.emptyRow : nil) {
                wrong.append("\(called(one.shape)) \(one.slot) = \(one.layer.text.text)\n        is nothing for want of \(answer.emptyRow ?? "nothing"), and should be for want of \(one.came.emptyRow ?? "nothing")")
            }
            guard one.layer.claim != nil, one.layer.claim != expected else { continue }
            wrong.append("\(called(one.shape)) \(one.slot) (\(words(one.layer.source))) = \(one.layer.text.text)\n        is said to be \(words(one.layer.claim))\n        and should be \(words(expected))")
        }
        for type in types {
            for value in names(for: FormulaNamesKey([type])).values where value.giver == type && value.formula != nil {
                // What can be told before any shape is asked, else what working it out found on the first of its shapes by their ids.
                let slip = check(value.formula!, for: FormulaNamesKey([type])) ?? worked
                    .filter { $0.slot == value.key && $0.layer.source == .giver(type) && loop(through: .formula($0.shape, $0.slot, $0.layer.source)) == nil }
                    .sorted { $0.shape.rawValue.uuidString < $1.shape.rawValue.uuidString }
                    .lazy.compactMap { $0.came.trouble == nil && $0.came.problem?.isOfTheFormula == true ? $0.came.problem : nil }.first
                // As it is written, and with what was meant besides.
                let key = FormulaNamesKey([type]), expected = check(value.formula!, for: key)?.unhinted, written = index.problem(with: value.formula!, for: key)?.unhinted
                if written != expected { wrong.append("\(called(type)) \(value.key) = \(value.formula!.text)\n        is written as \(words(written.map { .problem($0) }))\n        and should be as \(words(expected.map { .problem($0) }))") }
                wrong += misworded(value.formula!, of: type).map { "\(called(type)) \(value.key) = \(value.formula!.text) \(value.formula!.names)\n        \($0)" }
                let said = index.problem(ofGiver: type, value.key)
                if said != slip { wrong.append("\(called(type)) \(value.key) = \(value.formula!.text)\n        is said to be \(said?.line ?? "right")\n        and should be \(slip?.line ?? "right")") }
            }
        }
        return wrong
    }

    /// In what way a type's formula that is kept means another thing once it has been read in the words of now and kept from those:
    /// for the shapes of each list of types with this one it comes to the same, and what is wrong with either is with the other.
    private func misworded(_ kept: FormulaText, of type: ShapeID) -> [String] {
        var shapes: [FormulaNamesKey: [ShapeID]] = [FormulaNamesKey([type]): []]
        for id in order { if let key = records[id].flatMap(Goods.key), key.givers.contains(type) { shapes[key, default: []].append(id) } }
        for (key, shapes) in shapes {
            let worded = index.worded(kept, for: key), again = index.bound(worded, for: key)
            if (index.problem(with: worded, for: key) == nil) != (index.problem(with: kept, for: key) == nil) {
                return ["is worded as \(worded.text) \(worded.names), which has \(index.problem(with: worded, for: key)?.line ?? "no slip")"]
            }
            guard again != kept else { continue }
            met["worded", default: 0] += 1
            for shape in [nil] + shapes.map(Optional.some) {
                let means = comes(kept, for: key, on: shape), then = comes(again, for: key, on: shape)
                if then != means {
                    return ["is worded as \(worded.text) \(worded.names) and kept from that as \(again.text) \(again.names), which comes to \(then), not \(means), on \(shape.map(called) ?? "none")"]
                }
            }
        }
        return []
    }

    /// What a formula that is nobody's yet comes to on a shape, in a word where that is nothing to show: what is wrong with it. On no
    /// shape, only whether it is right.
    func comes(_ formula: FormulaText, for key: FormulaNamesKey, on shape: ShapeID?) -> String {
        (reads, trouble) = ([], nil)
        if let slip = formula.slip { return "\(slip.kind)" }
        if let slip = try! checker.problem(in: formula, for: key, in: self) { return "\(slip.kind)" }
        guard let shape else { return "right" }
        let evaluation = try! evaluator.evaluate(formula, for: shape, in: self)
        return evaluation.value.map { $0.shown() } ?? "\(evaluation.problem!.kind)"
    }

    private func sort(of outcome: FormulaAnswer.Outcome) -> String {
        switch outcome {
        case .value(.blank): "blank"
        case .value: "value"
        case .problem(let problem): "\(problem.kind)"
        }
    }

    /// What a formula comes to, now that what it read and what that read are known.
    private func outcome(of came: Worked, as node: Node, source: FormulaSource) -> FormulaAnswer.Outcome {
        if let loop = loop(through: node) {
            let names = loop.map(title(inWords:))
            let most = 4, said = names.count > most + 1 ? Array(names.prefix(most)) + ["\(names.count - most) more"] : names
            let message = names.count > 1 ? "\(said.dropLast().joined(separator: ", ")) and \(said[said.count - 1]) wait for each other." : "\(names[0]) waits for itself."
            return .problem(FormulaProblem(.loop, short: "loops", message: message, shapes: loop))
        }
        if let trouble = came.trouble { return waits(for: trouble.shape, trouble.line) }
        guard let problem = came.problem else { return .value(came.value) }
        if case .giver(let giver) = source, problem.isOfTheFormula { return waits(for: giver, problem.line) }
        return .problem(problem)
    }

    private func waits(for shape: ShapeID, _ line: String?) -> FormulaAnswer.Outcome {
        let name = title(inWords: shape)
        return .problem(FormulaProblem(.waits, short: "waits for \(name)", message: line.map { "\(name): \($0)" } ?? "\(name) is in a loop.", shapes: [shape]))
    }

    // MARK: Cells

    private func takesTint(_ record: AnyShapeRecord) -> Bool { record.kind == Chore.kind || record.kind == Corral.kind }

    /// The slots formulas fill on a shape.
    private func slots(of id: ShapeID) -> [String] {
        guard let record = records[id], let key = Goods.key(of: record) else { return [] }
        let names = names(for: key), own = (record[FormulasProperty.self]?.bySlot ?? [:]).filter { $0.value.formula != nil }
        var slots = Set(names.values.filter { $0.formula != nil }.map(\.key)).union(own.keys.filter { !$0.hasPrefix("$") })
        if takesTint(record), names.targets[TintFormulas.kept]?.formula != nil || own[TintFormulas.kept] != nil { slots.insert(TintFormulas.kept) }
        // What holds a tint keeps picks too.
        if takesTint(record) { slots.formUnion(own.keys.filter(PickFormulas.takes)) }
        for giver in key.givers { slots.formUnion((records[giver]?[Recipes.self]?.checks ?? [:]).keys.map { Goods.check + $0 }) }
        return slots.sorted()
    }

    /// The formulas a shape's types check it by under one name.
    private func checks(_ slot: String, for key: FormulaNamesKey) -> [(FormulaSource, FormulaText)] {
        key.givers.compactMap { giver in records[giver]?[Recipes.self]?.checks[String(slot.dropFirst(Goods.check.count))].map { (.giver(giver), FormulaText($0)) } }
    }

    private func cell(_ slot: String, of id: ShapeID) -> Cell {
        var cell = Cell()
        guard let record = records[id], let key = Goods.key(of: record) else { return cell }
        let names = names(for: key), isTint = slot == TintFormulas.kept
        if slot.hasPrefix(Goods.check) {
            cell.givesWay = true
            cell.layers = checks(slot, for: key).map { source, formula in
                let answer = index.answer(of: id, slot, from: source)
                return Layer(source: source, text: formula, claim: answer?.outcome, answer: answer)
            }
            return cell
        }
        guard !slot.hasPrefix("$") || (isTint || PickFormulas.takes(slot)) && takesTint(record) else { return cell }
        var formulas: [(FormulaSource, FormulaText)] = []
        if let own = record[FormulasProperty.self]?[slot]?.formula { formulas.append((.own, own)) }
        if isTint {
            cell.givesWay = true
            cell.typed = record[Tint.self].map { .text($0) }
            if let target = names.targets[slot] {
                if let formula = target.formula, let giver = target.giver { formulas.append((.giver(giver), formula)) }
                cell.given = target.given
            }
        } else {
            let value = names.values.first { $0.key == slot }
            if let json = record[Typed.self]?.values[slot], !FormulaValue(json).isBlank {
                cell.typed = value.map { fits(FormulaValue(json), $0.kind) } ?? true ? FormulaValue(json) : .blank
            }
            if let value, let formula = value.formula { formulas.append((.giver(value.giver), formula)) }
            // Yes or no with nothing typed is no.
            if value?.kind == .yesNo { cell.given = .yes(false) }
        }
        // What the service says each came to. It says it of the one that shows and those under it: any before those gave way, having
        // come to nothing.
        let shown = cell.typed == nil && index.sources(of: id)[slot] != nil
        let said: [FormulaAnswer?] = (shown ? [index.answer(of: id, slot)] : []) + index.covered(of: id, slot)
        let gaveWay = formulas.count - said.count
        cell.layers = formulas.enumerated().map { place, formula in
            let answer = place < gaveWay ? nil : said[place - gaveWay]
            return Layer(source: formula.0, text: formula.1, claim: place < gaveWay ? (cell.givesWay ? .value(.blank) : nil) : answer?.outcome, answer: answer)
        }
        return cell
    }

    /// Whether a typed value is one its field can be read as: words where a number or a day goes read as nothing.
    private func fits(_ value: FormulaValue, _ kind: FormulaKind) -> Bool {
        switch kind {
        case .number: if case .number = value { true } else { false }
        case .day: if case .day = value { true } else { false }
        case .yesNo, .text, .choice, .any: true
        }
    }

    /// What a cell shows, as a formula that reads it takes it.
    private func value(in slot: String, of id: ShapeID) -> FormulaValue {
        let cell = cell(slot, of: id)
        reads.append(.cell(id, slot))
        edges[.cell(id, slot)] = cell.looked.map { .formula(id, slot, $0.source) }
        if let typed = cell.typed { return typed }
        guard let showing = cell.showing else { return cell.given }
        switch cell.layers[showing].claim {
        case .value(let value)?: return value
        case .problem(let problem)?:
            if trouble == nil { trouble = trouble(with: problem, of: id) }
            return .blank
        case nil: return .blank
        }
    }

    /// What something that reads a value with this problem waits for: the trouble at the root of it.
    private func trouble(with problem: FormulaProblem, of id: ShapeID) -> Trouble {
        switch problem.kind {
        case .loop: return Trouble(shape: id, line: nil)
        case .waits:
            let name = title(inWords: problem.shapes[0])
            return Trouble(shape: problem.shapes[0], line: problem.message == "\(name) is in a loop." ? nil : String(problem.message.dropFirst(name.count + 2)))
        case .slip, .unfinished, .value, .unfit: return Trouble(shape: id, line: problem.line)
        }
    }

    // MARK: Formulas

    /// Works a formula out once, over what the service says the rest came to.
    private func workOut(_ layer: Layer, _ slot: String, on shape: ShapeID) -> Worked {
        let key = records[shape].flatMap(Goods.key) ?? FormulaNamesKey([])
        (reads, trouble) = ([], nil)
        var worked = Worked()
        if let slip = layer.text.slip ?? check(layer.text, for: key) {
            worked.problem = slip
        } else {
            let evaluation = try! evaluator.evaluate(layer.text, for: shape, in: self, allowsSeveral: PickFormulas.takes(slot))
            worked.value = evaluation.value ?? .blank
            worked.emptyRow = evaluation.emptyRow
            worked.problem = evaluation.problem ?? unfit(worked.value, slot, names(for: key))
        }
        worked.trouble = trouble
        edges[.formula(shape, slot, layer.source)] = reads
        return worked
    }

    /// What is wrong with a formula for every shape of a key: its names, and any query in it that can be asked of no shape.
    private func check(_ formula: FormulaText, for key: FormulaNamesKey) -> FormulaProblem? {
        if let slip = try! checker.problem(in: formula, for: key, in: self) { return slip }
        guard let tree = try? FormulaTree(reading: formula.text) else { return nil }
        return tree.queries.first { matches($0.text, names: formula.names, scope: order.first) == nil }.map { query in
            let refusal = refusal(of: FormulaText(query.text, names: formula.names)), start = query.range.lowerBound + 1
            return refusal.at(refusal.range.map { start + $0.lowerBound ..< start + $0.upperBound } ?? query.range)
        }
    }

    private func unfit(_ answer: FormulaValue, _ slot: String, _ names: FormulaNames) -> FormulaProblem? {
        guard !answer.isBlank else { return nil }
        if slot == TintFormulas.kept { return TintFormulas().problem(with: answer) }
        if slot.hasPrefix(Goods.check) {
            if case .yes = answer { return nil }
            return FormulaProblem(.slip, short: "isn’t yes or no", message: Goods.refusal)
        }
        return names.values.first { $0.key == slot }.flatMap { $0.kind.problem(answer: answer, label: $0.label) }
    }

    // MARK: Loops

    /// The shapes something goes round by, in file order; nil for what doesn't lead back to itself.
    private func loop(through node: Node) -> [ShapeID]? {
        let below = reach(from: node)
        guard below.contains(node) else { return nil }
        let round = below.filter { reach(from: $0).contains(node) }
        let shapes = Set(round.compactMap { node -> ShapeID? in if case .cell(let shape, _) = node { shape } else { nil } })
        return shapes.sorted { places[$0, default: 0] < places[$1, default: 0] }
    }

    private func reach(from node: Node) -> Set<Node> {
        if let kept = reached[node] { return kept }
        var found: Set<Node> = [], next = edges[node] ?? []
        while let node = next.popLast() { if found.insert(node).inserted { next += edges[node] ?? [] } }
        reached[node] = found
        return found
    }

    // MARK: Looking through the file

    private func title(of id: ShapeID) -> String? {
        guard let record = records[id] else { return nil }
        return Goods.folded((record.props as? Tile)?.label ?? record[Caption.self])
    }

    /// As the app says it in a sentence about another.
    private func title(inWords id: ShapeID) -> String {
        if let title = title(of: id) { return title }
        guard let record = records[id] else { return "A shape" }
        return "An untitled \(editor.registry.label(of: record.kind).name.lowercased())"
    }

    private func isKind(_ id: ShapeID, _ kind: ShapeKind) -> Bool { records[id]?.kind == kind }

    /// Whether a shape is of one of `types`, or of a type that is, however far.
    private func isOf(_ id: ShapeID, _ types: [ShapeID]) -> Bool {
        var met: Set<ShapeID> = [], next = records[id]?[Sorts.self] ?? []
        while let type = next.popLast() { if met.insert(type).inserted { next += records[type]?[Sorts.self] ?? [] } }
        return types.contains(where: met.contains)
    }

    private func isInside(_ id: ShapeID, _ test: (ShapeID) -> Bool) -> Bool {
        var place = parents[id]
        while let next = place {
            if test(next) { return true }
            place = parents[next]
        }
        return false
    }

    /// What a query finds, by looking at every shape; nil for one that can't be asked.
    private func matches(_ query: String, names: [String: ShapeID], scope: ShapeID?) -> [ShapeID]? {
        func all(_ test: (ShapeID) -> Bool) -> [ShapeID] { order.filter(test) }
        func id(in text: Substring) -> ShapeID? { UUID(uuidString: String(text)).map { ShapeID($0) } }
        /// The shapes written in the query after `start` and before `end`, by id or by title: that one while it is there, else every
        /// one called so. Nil for a query that isn't so written, and none where there is none.
        func written(_ start: String, _ end: String) -> [ShapeID]? {
            guard query.hasPrefix(start), query.hasSuffix(end) else { return nil }
            let said = query.dropFirst(start.count).dropLast(end.count)
            if said.hasPrefix("#") { return id(in: said.dropFirst()).flatMap { records[$0] == nil ? nil : [$0] } ?? [] }
            guard said.hasPrefix("\""), said.hasSuffix("\"") else { return nil }
            // As a query writes a title: a quote and a backslash each after a backslash.
            let title = said.dropFirst().dropLast().components(separatedBy: "\\\\").map { $0.replacingOccurrences(of: "\\", with: "") }.joined(separator: "\\")
            if let bound = names[title], records[bound] != nil { return [bound] }
            return all { self.title(of: $0) == title }
        }
        func holds(_ place: ShapeID, atAnyDepth: Bool) -> Bool {
            order.contains { isKind($0, Chore.kind) && (atAnyDepth ? isInside($0) { $0 == place } : parents[$0] == place) }
        }
        switch query {
        case "link:starts-at(:scope)": return scope.map { scope in links.filter { $0.from == scope }.map(\.id).eachOnce }
        case ":edge-to(:scope, wire):east":
            return scope.map { scope in all { id in (records[id]?.box?.minX ?? 0) > 200 && links.contains { $0.from == id && $0.to == scope } } }
        case ":edge-to(:scope, wire):namesake":
            guard let namesakes = matches("chore:namesake", names: names, scope: scope) else { return nil }
            return matches(":edge-to(:scope, wire)", names: names, scope: scope)?.filter(namesakes.contains)
        case ":edge-to(:scope, wire):kin":
            guard let kin = matches(":kin", names: names, scope: scope) else { return nil }
            return scope.map { scope in kin.filter { id in links.contains { $0.from == id && $0.to == scope } } }
        case "corral:has(chore)": return all { isKind($0, Corral.kind) && holds($0, atAnyDepth: true) }
        case ":scope:has(> chore)": return scope.map { holds($0, atAnyDepth: false) ? [$0] : [] }
        case "chore:not(:inside(corral))": return all { isKind($0, Chore.kind) && !isInside($0) { isKind($0, Corral.kind) } }
        case "chore[caption^=A]", "chore[caption^=T]":
            let start = query.contains("=A") ? "A" : "T"
            return all { isKind($0, Chore.kind) && title(of: $0)?.hasPrefix(start) ?? false }
        case ":edge-to(corral, wire)": return all { id in links.contains { $0.from == id && isKind($0.to, Corral.kind) } }
        case ":downstream-of(:scope, wire)":
            return scope.map { scope in
                var found: Set<ShapeID> = [], next = [scope]
                while let at = next.popLast() { for link in links where link.from == at && found.insert(link.to).inserted { next.append(link.to) } }
                return all { found.contains($0) }
            }
        // A type of edge nobody declares can be asked while the file has one.
        case ":edge-to(*, flag)":
            let flagged = order.filter { records[$0].map(Goods.isFlagged) ?? false }
            return flagged.isEmpty ? nil : flagged.filter { records[$0]?[Sorts.self]?.first.map { records[$0] != nil } ?? false }
        case "chore:inside(:scope)": return matches(":scope chore", names: names, scope: scope)
        case "chore": return all { isKind($0, Chore.kind) }
        case "tile": return all { isKind($0, Tile.kind) }
        case "corral > chore": return all { isKind($0, Chore.kind) && parents[$0].map { isKind($0, Corral.kind) } ?? false }
        case "corral chore": return all { isKind($0, Chore.kind) && isInside($0) { isKind($0, Corral.kind) } }
        case "pocket chore": return all { isKind($0, Chore.kind) && isInside($0) { isKind($0, Pocket.kind) } }
        case ":scope": return scope.map { [$0] }
        case ":scope chore": return scope.map { scope in all { isKind($0, Chore.kind) && isInside($0) { $0 == scope } } }
        case "chore:heavy": return all { ((records[$0]?.props as? Chore)?.estimate ?? 0) >= 5 }
        // One only the main actor answers, and a kind there is none of.
        case "chore:audited", "zebra": return nil
        case ":is-of(:scope)": return scope.map { scope in all { isOf($0, [scope]) } }
        case ":edge-to(:scope, wire):is-of(*)":
            return matches(":edge-to(:scope, wire)", names: names, scope: scope)?.filter { isOf($0, order) }
        case ":kin": return all { id in (records[id]?[Sorts.self] ?? []).contains { types.contains($0) && title(of: $0)?.hasPrefix("A") ?? false } }
        case "chore:namesake": return all { id in isKind(id, Chore.kind) && title(of: id).map { title in types.contains { self.title(of: $0) == title } } ?? false }
        case "corral:has(> chore)": return all { id in isKind(id, Corral.kind) && order.contains { parents[$0] == id && isKind($0, Chore.kind) } }
        case "chore:not(:edge-to(*, wire))": return all { id in isKind(id, Chore.kind) && !links.contains { $0.from == id } }
        case "[caption^=A]": return all { title(of: $0)?.hasPrefix("A") ?? false }
        case "link:ends-at(:scope)": return scope.map { scope in links.filter { $0.to == scope }.map(\.id).eachOnce }
        case ":edge-to(:scope, wire)": return scope.map { scope in all { id in links.contains { $0.from == id && $0.to == scope } } }
        case ":edge-from(:scope, wire)": return scope.map { scope in all { id in links.contains { $0.to == id && $0.from == scope } } }
        case "chore:east": return all { isKind($0, Chore.kind) && (records[$0]?.box?.minX ?? 0) > 200 }
        case ":scope:dangling(flag)":
            guard order.contains(where: { records[$0].map(Goods.isFlagged) ?? false }) else { return nil }
            return scope.map { scope in [scope].filter { id in records[id].map { Goods.isFlagged($0) && $0[Sorts.self]?.first.map { records[$0] == nil } ?? false } ?? false } }
        case "link:dangling(wire)":
            return all { id in
                guard let link = records[id]?.props as? Link, let from = link.from, let to = link.to else { return false }
                return records[from] == nil || records[to] == nil
            }
        default: break
        }
        if let others = written("corral:not(", ") chore") {
            return others.isEmpty ? nil : all { isKind($0, Chore.kind) && isInside($0) { isKind($0, Corral.kind) && !others.contains($0) } }
        }
        if let types = written(":edge-to(", ", sort)") { return types.isEmpty ? nil : all { records[$0]?[Sorts.self]?.contains { types.contains($0) } ?? false } }
        if let types = written(":is-of(", ")") { return types.isEmpty ? nil : all { isOf($0, types) } }
        if let types = written("link:is-of(", "):ends-at(:scope)") {
            return types.isEmpty ? nil : matches("link:ends-at(:scope)", names: names, scope: scope)?.filter { isOf($0, types) }
        }
        if let ends = written(":edge-to(", ", wire)") { return ends.isEmpty ? nil : all { id in links.contains { $0.from == id && ends.contains($0.to) } } }
        if let others = written("link:not(:ends-at(", "))") { return others.isEmpty ? nil : all { id in isKind(id, Link.kind) && !links.contains { $0.id == id && others.contains($0.to) } } }
        if let others = written("chore:not(", ")") { return others.isEmpty ? nil : all { isKind($0, Chore.kind) && !others.contains($0) } }
        if let places = written("chore:inside(", ")") {
            // Only where one of them holds shapes.
            guard places.contains(where: { isKind($0, Corral.kind) || isKind($0, Pocket.kind) }) else { return nil }
            return all { isKind($0, Chore.kind) && isInside($0) { places.contains($0) } }
        }
        if query.hasPrefix(":sorted-as(\""), query.hasSuffix("\")") {
            let name = String(query.dropFirst(12).dropLast(2)), named = Set(types.filter { title(of: $0) == name })
            return all { (records[$0]?[Sorts.self] ?? []).contains { named.contains($0) } }
        }
        if let these = written("", "") { return these.isEmpty ? nil : these }
        fatalError("The plain answers know no query \(query)")
    }

    /// Why a query can't be asked, in the engine's own words, which say a shape kept by its title by that.
    private func refusal(of query: FormulaText) -> FormulaProblem {
        if let kept = refusals[query] { return kept }
        let queries = editor.queries!, bound = query.names.filter { records[$0.value] != nil }
        var text = query.text
        for (title, id) in bound { text = text.replacingOccurrences(of: "\"\(title)\"", with: "#\(id.rawValue.uuidString)") }
        let message = try? awaitResult { [text] () async -> String in
            do throws(QueryError) {
                _ = try queries.checkStored(text, binding: .scope)
                _ = try await queries.run(QueryRequest(text))
                return "nothing: it can be asked"
            } catch {
                return error.message
            }
        }
        var said = message ?? ""
        for (title, id) in bound { said = said.replacingOccurrences(of: "#\(id.rawValue.uuidString)", with: title) }
        let problem = FormulaProblem(.slip, short: "doesn’t read", message: said, range: place(in: query.text))
        refusals[query] = problem
        return problem
    }

    /// What a query can't be asked by: the title in it, the id, or the kind it is. Nil for a word that reads the editor, said of the
    /// whole.
    private func place(in query: String) -> Range<Int>? {
        let characters = Array(query)
        if query == ":edge-to(*, flag)" { return 12 ..< 16 }
        if query == ":scope:dangling(flag)" { return 17 ..< 21 }
        if let start = characters.firstIndex(of: "\""), let end = characters.lastIndex(of: "\"") { return start ..< end + 1 }
        guard let start = characters.firstIndex(of: "#") else { return query.contains(":audited") ? nil : 0 ..< characters.count }
        return start ..< (characters[start...].firstIndex { ",)".contains($0) } ?? characters.count)
    }

    // MARK: In words

    private func called(_ id: ShapeID) -> String { "\(title(of: id) ?? records[id]?.kind.rawValue ?? "gone") #\(id.rawValue.uuidString.suffix(3))" }

    private func words(_ source: FormulaSource?) -> String {
        switch source {
        case nil: "no formula"
        case .own?: "its own"
        case .giver(let giver)?: "\(called(giver))’s"
        }
    }

    private func words(_ outcome: FormulaAnswer.Outcome?) -> String {
        switch outcome {
        case nil: "nothing yet"
        case .value(let value)?: "\(value)"
        case .problem(let problem)?:
            "\(problem.kind): \(problem.short) | \(problem.line)\(problem.range.map { " at \($0)" } ?? "") \(problem.shapes.map(called)) \(problem.options)"
        }
    }
}

// MARK: The world one formula is worked out over

extension PlainAnswers: @MainActor FormulaWorld {
    func names(for key: FormulaNamesKey) -> FormulaNames {
        if let kept = made[key] { return kept }
        let names = Goods.names(of: key, in: editor)
        made[key] = names
        return names
    }

    func subjects(_ shapes: [ShapeID]) -> [FormulaSubject?] {
        shapes.map { id in
            guard let record = records[id], let key = Goods.key(of: record) else { return nil }
            let names = names(for: key), given = Set(names.values.map(\.key))
            let typed = (record[Typed.self]?.values.keys.sorted() ?? []).filter { !given.contains($0) }
            let filled = (record[FormulasProperty.self]?.bySlot ?? [:]).filter { $0.value.formula != nil && !$0.key.hasPrefix("$") }.keys.sorted()
            return FormulaSubject(names: names, own: typed + filled.filter { !given.contains($0) && !typed.contains($0) }, isArrow: record.kind == Link.kind,
                                  isOpenPlace: record.kind == Corral.kind)
        }
    }

    func values(in slot: String, of shapes: [ShapeID]) -> [FormulaValue] { shapes.map { value(in: slot, of: $0) } }

    func items(_ list: FormulaList, of shapes: [ShapeID]) -> [[FormulaItem]] {
        shapes.map { id in
            let items: [FormulaItem] = switch list {
            case .inside: order.filter { parents[$0] == id && !isKind($0, Link.kind) }.map { FormulaItem($0) }
            case .parent: parents[id].map { [FormulaItem($0)] } ?? []
            case .incoming: links.filter { $0.to == id }.map { FormulaItem($0.from, via: $0.id) }
            case .outgoing: links.filter { $0.from == id }.map { FormulaItem($0.to, via: $0.id) }
            case .from: links.filter { $0.id == id }.map { FormulaItem($0.from) }.eachOnce
            case .to: links.filter { $0.id == id }.map { FormulaItem($0.to) }.eachOnce
            case .row(let row): items(of: row, for: id)
            }
            return items.sorted { (places[$0.shape, default: 0], $0.via.flatMap { places[$0] } ?? 0) < (places[$1.shape, default: 0], $1.via.flatMap { places[$0] } ?? 0) }
        }
    }

    /// The links of the row's relationship that have the shape at the row's end.
    private func items(of row: FormulaNames.Row, for id: ShapeID) -> [FormulaItem] {
        let declared = ends.filter { row.declared.contains($0.link) }
        guard let relationship = declared.first?.relationship else { return [] }
        let found = links.filter { records[$0.id]?[Sorts.self]?.contains(relationship) == true }.flatMap { link in
            var items: [FormulaItem] = []
            if link.from == id, declared.contains(where: \.isStart) { items.append(FormulaItem(link.to, via: link.id)) }
            if link.to == id, declared.contains(where: { !$0.isStart }) { items.append(FormulaItem(link.from, via: link.id)) }
            return items
        }
        // An arrow from a shape to itself is at it once.
        var seen: Set<FormulaItem> = []
        return found.filter { seen.insert($0).inserted }
    }

    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) throws(FormulaHalt) -> [ShapeID] {
        guard let found = matches(query, names: names, scope: shape) else { throw .problem(refusal(of: FormulaText(query, names: names))) }
        return found
    }

    func titles(of shapes: [ShapeID]) -> [String?] { shapes.map(title(of:)) }

    func isValueSomewhere(_ name: String) -> Bool { !kinds(called: name).isEmpty }

    /// What each type says a value called so is, and anything where a shape has one that no type of its own says.
    func kinds(called name: String) -> [FormulaKind] {
        let plain = TestNames.plain(name)
        if let kept = called[plain] { return kept }
        var kinds: [FormulaKind] = []
        for type in types {
            for value in names(for: FormulaNamesKey([type])).values where TestNames.plain(value.label) == plain || TestNames.plain(value.key) == plain {
                if !kinds.contains(value.kind) { kinds.append(value.kind) }
            }
        }
        let isOwn = order.contains { id in
            guard let subject = subjects([id])[0] else { return false }
            return subject.own.contains { TestNames.plain($0) == plain }
        }
        if isOwn, !kinds.contains(.any) { kinds.append(.any) }
        called[plain] = kinds
        return kinds
    }

    func isRowSomewhere(_ name: String) -> Bool {
        types.contains { names(for: FormulaNamesKey([$0])).rows.contains { TestNames.plain($0.label) == TestNames.plain(name) } }
    }

    func closedAnswer(of part: FormulaClosedPart, names: [String: ShapeID]) throws(FormulaHalt) -> FormulaPartAnswer? {
        let text = FormulaText(part.text, names: names)
        // The part itself, as it is worked out.
        if working == text { return nil }
        reads.append(.part(text))
        let came = worked(part: text)
        if let problem = came.problem { throw .problem(problem.at(part.range)) }
        if trouble == nil { trouble = came.trouble }
        return came.trouble == nil ? FormulaPartAnswer(came.value, lacks: came.lacks) : FormulaPartAnswer(.blank)
    }

    /// What a part comes to on its own, worked out once.
    private func worked(part: FormulaText) -> Worked {
        if let kept = parts[part] { return kept }
        let outer = (reads, trouble, working)
        (reads, trouble, working) = ([], nil, part)
        defer { (reads, trouble, working) = outer }
        let evaluation = try! evaluator.evaluate(part, for: nil, in: self, allowsSeveral: true)
        var worked = Worked(value: evaluation.value ?? .blank, problem: evaluation.problem, lacks: evaluation.lacks)
        if trouble != nil { worked = Worked(trouble: trouble) }
        edges[.part(part)] = reads
        parts[part] = worked
        return worked
    }
}

private extension FormulaProblem {
    /// Whether it is the formula's own, the same for every shape.
    var isOfTheFormula: Bool { kind == .slip || kind == .unfinished }

    func at(_ range: Range<Int>) -> FormulaProblem {
        FormulaProblem(kind, short: short, message: message, hint: hint, range: range, shapes: shapes, options: options, advice: advice, wanted: wanted)
    }

    /// Without what was probably meant.
    var unhinted: FormulaProblem {
        FormulaProblem(kind, short: short, message: message, range: range, shapes: shapes, options: options, advice: advice, wanted: wanted)
    }
}

private extension FormulaText {
    /// What is wrong with a text that doesn't read.
    var slip: FormulaProblem? {
        do throws(FormulaProblem) {
            _ = try FormulaTree(reading: text)
            return nil
        } catch {
            return error
        }
    }
}

extension Array where Element: Hashable {
    fileprivate var eachOnce: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
