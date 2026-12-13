import Canvas
import CanvasRPC
import Formulas
import Queries

/// One formula worked out for the shapes a query found, or for none, and what each answer is said to be.
@MainActor
final class Calculation {
    /// A shape a row is for; nil for the one row of a formula that is for none.
    struct Subject {
        let id: ShapeID
        let title: String?
    }

    /// A shape's row: its answer, or the problem its values gave it, and with `--why` what it read.
    struct Row {
        let members: [String: JSON]
        /// The formula's own slip, which no answer follows from.
        let slip: FormulaProblem?
    }

    /// The most things one row lists: the shapes read, those left out, and the things of an answer that is a list. How many there are
    /// is said beside them where there are more.
    static let most = 100
    /// How many are explained at once: each may have read the whole file, and is let go of with the others.
    private static let explained = 32

    private let editor: CanvasEditor
    private let index: FormulaIndex
    private let formula: FormulaText
    private let tree: FormulaTree
    private let isWhy: Bool
    /// What is asked again of every row: a formula may read the same shapes for each.
    private var titles: [ShapeID: String?] = [:]
    private var slots: [FormulaText.NameOrder: [ShapeID: [String: String?]]] = [:]
    private var names: [FormulaNamesKey: FormulaNames?] = [:]

    init(of formula: FormulaText, read tree: FormulaTree, isWhy: Bool, in editor: CanvasEditor, by index: FormulaIndex) {
        self.formula = formula
        self.tree = tree
        self.isWhy = isWhy
        self.editor = editor
        self.index = index
    }

    /// The row of each shape, nil for one that went before it was answered. Nil once the run is taken back or the file has gone.
    func rows(for subjects: [Subject?]) async -> [Row?]? {
        var rows: [Row?] = []
        let step = isWhy ? Self.explained : max(subjects.count, 1)
        for start in stride(from: 0, to: subjects.count, by: step) {
            let some = Array(subjects[start ..< min(start + step, subjects.count)])
            // Where a formula for no shape is wrong is told by working every part of it out in its place.
            guard let evaluations = await index.workings(some.map { FormulaAsk(formula, on: $0?.id, allowsSeveral: true, isExplained: isWhy || $0 == nil) }),
                  let reasons = isWhy ? await reasons(for: evaluations, of: some) : some.map({ _ in [:] }) else { return nil }
            for (index, subject) in some.enumerated() {
                let isThere = subject.map { editor.shape(inFile: $0.id) != nil } ?? true
                rows.append(isThere ? row(of: subject, evaluations[index], reasons[index]) : nil)
            }
        }
        return rows
    }

    /// The slip a run of many found, told with exactly where it is: a part that reads nothing of a shape is worked out apart, and
    /// wrong as a whole.
    func placed(_ slip: FormulaProblem, on subject: Subject?) async -> FormulaProblem {
        guard let subject, !isWhy else { return slip }
        let again = await index.workings([FormulaAsk(formula, on: subject.id, allowsSeveral: true)])?.first?.problem
        return again?.message == slip.message ? again ?? slip : slip
    }

    private func row(of subject: Subject?, _ evaluation: FormulaEvaluation, _ reasons: [String: JSON]) -> Row {
        var members: [String: JSON] = [:], slip: FormulaProblem?
        if let subject {
            members = CalculateWire.members(of: subject.id, title: subject.title)
        }
        switch evaluation.outcome {
        case .value(let value):
            members["answer"] = json(value)
            if case .list(let things) = value, things.count > Self.most { members["answerCount"] = .number(Double(things.count)) }
        case .problem(let problem):
            members["problem"] = .string(problem.line)
            if problem.kind == .slip || problem.kind == .unfinished { slip = problem }
        }
        // The loop a value is in is told by the formula that fills it.
        if reasons["problem"] != nil { members["answer"] = nil }
        return Row(members: members.merging(reasons) { _, reason in reason }, slip: slip)
    }

    // MARK: Why

    /// The formula a value's name stands for on a shape, whose it is, and whether something typed stands over it.
    private struct Filling {
        let slot: String
        let formula: FormulaText
        let from: ShapeID
        let isUnderTyped: Bool
    }

    /// What each of some answers was read from and what was left out and, for the name of a value, the formula that fills it and whose
    /// it is: then what that read.
    private func reasons(for evaluations: [FormulaEvaluation], of subjects: [Subject?]) async -> [[String: JSON]]? {
        var reasons: [[String: JSON]] = subjects.map { _ in [:] }, workings = evaluations.map(\.working)
        var trees = subjects.map { _ in tree }, orders = subjects.map { _ in formula.order }
        var fillings: [(place: Int, filling: Filling, shape: ShapeID)] = []
        for (place, subject) in subjects.enumerated() {
            guard let subject, let (filling, isTyped) = filling(on: subject.id) else { continue }
            if isTyped { reasons[place]["typed"] = .bool(true) }
            if let filling { fillings.append((place, filling, subject.id)) }
        }
        guard let filled = await index.workings(fillings.map { FormulaAsk($0.filling.formula, filling: $0.filling.slot, on: $0.shape) }) else { return nil }
        for ((place, filling, _), evaluation) in zip(fillings, filled) {
            var told: [String: JSON] = ["formula": .string(filling.formula.text), "from": .string(title(of: filling.from) ?? filling.from.description)]
            if let problem = evaluation.problem { told["problem"] = .string(problem.line) }
            if filling.isUnderTyped {
                if let value = evaluation.value { told["answer"] = json(value) }
                reasons[place]["typedOver"] = .object(told)
            } else {
                reasons[place] = told
                workings[place] = evaluation.working
                orders[place] = filling.formula.order
                if let tree = try? FormulaTree(reading: filling.formula.text) { trees[place] = tree }
            }
        }
        let told = workings.indices.compactMap { place in workings[place].map { (place, (working: $0, tree: trees[place], shape: subjects[place]?.id)) } }
        for ((place, _), read) in zip(told, await WhatWasRead.reading(told.map(\.1), most: Self.most)) {
            reasons[place]["read"] = .array(said(read.read, orders[place]))
            if read.read.count > Self.most { reasons[place]["readCount"] = .number(Double(read.read.count)) }
            if read.leftOut.count > 0 { reasons[place]["leftOut"] = .array(said(read.leftOut, orders[place])) }
            if read.leftOut.count > Self.most { reasons[place]["leftOutCount"] = .number(Double(read.leftOut.count)) }
        }
        return reasons
    }

    /// Where the formula asked is the name of a value: the formula that fills it on a shape, or stands under what is typed there, and
    /// whether something is typed. Nil for any other formula, and a name that is no value of the shape's.
    private func filling(on shape: ShapeID) -> (Filling?, isTyped: Bool)? {
        guard case .name(let name) = tree.root.content, let record = editor.shape(inFile: shape),
              let slot = slot(of: name, on: shape, formula.order), slot != FormulaNames.titleSlot else { return nil }
        let isTyped = index.held(in: slot, on: record) != nil
        guard let source = index.source(of: shape, slot), let formula = index.formula(of: shape, slot, from: source) else { return (nil, isTyped) }
        let from = if case .giver(let giver) = source { giver } else { shape }
        return (Filling(slot: slot, formula: formula, from: from, isUnderTyped: isTyped), isTyped)
    }

    /// A shape two arrows led to is said once for each where the arrows say something, and once where they say nothing.
    private func said(_ entries: WhatWasRead.Entries, _ order: FormulaText.NameOrder) -> [JSON] {
        var seen: Set<JSON> = []
        return entries.first.map { entry($0, order) }.filter { seen.insert($0).inserted }
    }

    /// A shape read, with the values read off it by their keys, and those read off the arrow that led to it under `arrow`. One whose
    /// key is a member every shape has is under `values`.
    private func entry(_ read: WhatWasRead.Entry, _ order: FormulaText.NameOrder) -> JSON {
        var own: [String: JSON] = [:], along: [String: JSON] = [:]
        for value in read.values {
            if let slot = slot(of: value.name, on: read.shape, order) {
                put(value, from: slot, of: read.shape, into: &own)
            } else if let arrow = read.via, let slot = slot(of: value.name, on: arrow, order) {
                put(value, from: slot, of: arrow, into: &along)
            } else if let holder = value.through.lazy.compactMap({ self.slot(of: $0, on: read.shape, order) }).first {
                put(value, from: holder, of: read.shape, into: &own, isWhole: true)
            }
        }
        var members = said(own, of: read.shape)
        if let arrow = read.via, !along.isEmpty { members[CalculateWire.Member.arrow.rawValue] = .object(said(along, of: arrow)) }
        return .object(members)
    }

    /// `isWhole` for a value that was read inside the one in the slot, which is said whole.
    private func put(_ value: WhatWasRead.Value, from slot: String, of shape: ShapeID, into values: inout [String: JSON], isWhole: Bool = false) {
        let key = slot.hasPrefix("$") ? String(slot.dropFirst()) : slot
        guard slot != FormulaNames.titleSlot, values[key] == nil else { return }
        let shown = value.read.isEmpty || isWhole ? self.value(of: shape, slot) : value.read.count == 1 ? value.read[0] : .list(value.read)
        if !shown.isBlank { values[key] = json(shown) }
    }

    private func said(_ values: [String: JSON], of shape: ShapeID) -> [String: JSON] {
        let apart = values.filter { CalculateWire.Member(rawValue: $0.key) != nil }
        var members = values.merging(CalculateWire.members(of: shape, title: title(of: shape))) { _, shape in shape }
        if !apart.isEmpty { members[CalculateWire.Member.values.rawValue] = .object(apart) }
        return members
    }

    // MARK: The file

    /// What a shape shows in a slot: what is typed, else what a formula came to.
    private func value(of shape: ShapeID, _ slot: String) -> FormulaValue {
        if let record = editor.shape(inFile: shape), let value = index.value(in: slot, on: record) { return value }
        // A yes or no that nothing says is no.
        return names(of: shape)?.values.first { $0.key == slot }?.kind == .yesNo ? .yes(false) : .blank
    }

    /// The slot a name stands for on a shape, in a formula whose names are read in `order`.
    private func slot(of name: String, on shape: ShapeID, _ order: FormulaText.NameOrder) -> String? {
        if let known = slots[order]?[shape]?[name] { return known }
        let slot = editor.shape(inFile: shape).flatMap { record in
            FormulaNames.slot(of: name, in: names(of: shape), typedKeys: index.typedKeys(of: record) + index.sources(of: shape).keys.sorted(), order: order)
        }
        slots[order, default: [:]][shape, default: [:]][name] = .some(slot)
        return slot
    }

    private func names(of shape: ShapeID) -> FormulaNames? {
        guard let key = editor.shape(inFile: shape).flatMap(index.key(of:)) else { return nil }
        if let known = names[key] { return known }
        let made = index.names(for: key)
        names[key] = .some(made)
        return made
    }

    private func title(of shape: ShapeID) -> String? {
        if let known = titles[shape] { return known }
        let title = editor.queries?.title(of: shape)
        titles[shape] = .some(title)
        return title
    }

    /// A value as the answer says it: a list its first things.
    private func json(_ value: FormulaValue) -> JSON {
        if case .list(let things) = value, things.count > Self.most { return CalculateWire.json(.list(Array(things.prefix(Self.most))), title: title(of:)) }
        return CalculateWire.json(value, title: title(of:))
    }
}
