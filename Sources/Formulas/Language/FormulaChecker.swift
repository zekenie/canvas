import Canvas

// What is wrong with a formula before any shape is asked, from the names alone: a name nothing is called, a name the shapes at the
// far end of a row lack, a choice a field never is, shapes where a number goes, a test that is no yes or no. A slip is one for every
// shape the formula is for: what only some shapes do is not a slip, and a name some shape has of its own is no slip.

public struct FormulaChecker: Sendable {
    public let functions: FormulaFunctionTable

    public init(functions: FormulaFunctionTable = .standard) {
        self.functions = functions
    }

    /// The first slip of a formula for the shapes of a key, or nil. A formula that doesn't read is its slip.
    ///
    /// - Throws: `.notReady` where the world isn't ready to say what the names are. Never a problem.
    public func problem(in formula: FormulaText, for key: FormulaNamesKey, in world: any FormulaWorld) throws(FormulaHalt) -> FormulaProblem? {
        let tree: FormulaTree
        do {
            tree = try FormulaTree(reading: formula.text)
        } catch {
            return error
        }
        return try problem(in: formula, reading: tree, for: key, in: world)
    }

    /// The same of one whose text has been read, as `tree`.
    public func problem(in formula: FormulaText, reading tree: FormulaTree, for key: FormulaNamesKey, in world: any FormulaWorld) throws(FormulaHalt) -> FormulaProblem? {
        if let slip = functions.firstSlip(in: tree) { return slip }
        return try FormulaStack.run(levels: tree.root.depth) { () throws(FormulaHalt) in
            let check = FormulaCheck(tree: tree, bound: FormulaBinding(shapes: formula.names, order: formula.order), world: world)
            let shape = KnownNames(names: [try check.typer.names(for: key)], isWhole: true)
            return try check.visit(tree.root, item: shape, isShape: true, shape: shape)
        }
    }
}

private final class FormulaCheck {
    let tree: FormulaTree
    let bound: FormulaBinding
    let world: any FormulaWorld
    let typer: FormulaTyper

    init(tree: FormulaTree, bound: FormulaBinding, world: any FormulaWorld) {
        self.tree = tree
        self.bound = bound
        self.world = world
        typer = FormulaTyper(world: world, bound: bound)
    }

    private func slip(_ message: String, hint: String? = nil, at range: Range<Int>, wanting wanted: FormulaProblem.Wanted? = nil) -> FormulaProblem {
        FormulaProblem(.slip, short: "doesn’t read", message: message, hint: hint, range: range, wanted: wanted)
    }

    private func written(_ range: Range<Int>) -> String { String(Array(tree.text)[range]) }

    /// Looks for the first slip in a part, in the order the formula is worked out. `item` is what is known of what a bare name is
    /// read off (the formula's own shape where `isShape`, else what a step works on), `shape` of the formula's own.
    func visit(_ node: FormulaNode, item: KnownNames, isShape: Bool, shape: KnownNames) throws(FormulaHalt) -> FormulaProblem? {
        switch node.content {
        case .constant, .query:
            return nil
        case .name(let name):
            return try checkName(node, name, item: item, isShape: isShape)
        case .path(let root, let steps):
            if let slip = try visit(root, item: item, isShape: isShape, shape: shape) { return slip }
            var current = try typer.type(root, item: item, shape: shape)
            for step in steps {
                switch step.kind {
                case .name(let name):
                    if let slip = try checkStep(step.range, name, on: current) { return slip }
                case .test(let test):
                    if let slip = try visit(test, item: current.known, isShape: false, shape: shape) { return slip }
                    if let slip = try checkTest(test, item: current.known, shape: shape) { return slip }
                case .each(let each):
                    if let slip = try visit(each, item: current.known, isShape: false, shape: shape) { return slip }
                }
                current = try typer.step(current, step, shape: shape)
            }
            return nil
        case .not(let part):
            if let slip = try visit(part, item: item, isShape: isShape, shape: shape) { return slip }
            return try checkTest(part, item: item, shape: shape)
        case .minus(let part):
            if let slip = try visit(part, item: item, isShape: isShape, shape: shape) { return slip }
            return try checkNumber(part, item: item, shape: shape)
        case .binary(let op, let left, let right):
            // What a choice is written as is said before what the words in it are called, as a formula is worked out.
            if op == .equal || op == .notEqual {
                if let slip = try checkChoice(left, beside: right, item: item, shape: shape) { return slip }
                if let slip = try checkChoice(right, beside: left, item: item, shape: shape) { return slip }
            }
            if let slip = try visit(left, item: item, isShape: isShape, shape: shape) { return slip }
            if let slip = try visit(right, item: item, isShape: isShape, shape: shape) { return slip }
            switch op {
            case .and, .or:
                if let slip = try checkTest(left, item: item, shape: shape) { return slip }
                return try checkTest(right, item: item, shape: shape)
            case .add, .subtract, .multiply, .divide:
                if let slip = try checkNumber(left, item: item, shape: shape) { return slip }
                return try checkNumber(right, item: item, shape: shape)
            default:
                return nil
            }
        case .call(let call):
            for (index, argument) in call.arguments.enumerated() {
                let slip: FormulaProblem?
                if call.name == "sort", index == 1, let list = call.arguments.first {
                    slip = try visit(argument, item: typer.type(list, item: item, shape: shape).known, isShape: false, shape: shape)
                } else {
                    slip = try visit(argument, item: item, isShape: isShape, shape: shape)
                }
                if let slip { return slip }
            }
            if call.name == "any" || call.name == "all" {
                for argument in call.arguments { if let slip = try checkTest(argument, item: item, shape: shape) { return slip } }
            }
            if call.name == "if", let test = call.arguments.first, let slip = try checkTest(test, item: item, shape: shape) { return slip }
            let wanted: FormulaWanted? = switch call.name {
            case "sum", "avg", "min", "max", "round", "abs", "date": .number
            case "year", "month", "day": .day
            default: nil
            }
            if let wanted {
                for argument in call.arguments { if let slip = try checkNumber(argument, item: item, shape: shape, wanting: wanted) { return slip } }
            }
            return nil
        }
    }

    private func candidates(_ known: KnownNames) -> [String] {
        known.names.flatMap { $0.values.map(\.label) + $0.rows.map(\.label) }
    }

    /// A bare name: one the shape, or the items a test works on, answer to; else one some shape has of its own.
    private func checkName(_ node: FormulaNode, _ name: String, item: KnownNames, isShape: Bool) throws(FormulaHalt) -> FormulaProblem? {
        let key = bound.key(name)
        if key.word == .me || key.word == .today || FormulaTyper.answers(item, key) { return nil }
        guard isShape else { return try lacking(name, at: node.range, of: item, as: .item) }
        return try world.isValueSomewhere(name) ? nil : nothingCalled(name, at: node.range, of: item, as: .shape)
    }

    /// A shape called so is what was meant, where there is one and it can stand there.
    private func nothingCalled(_ name: String, at range: Range<Int>, of shape: KnownNames, as place: FormulaNameUse.Place) throws(FormulaHalt) -> FormulaProblem {
        let titled = place == .step ? nil : try world.shape(writtenAs: name)
        return slip("Nothing is called “\(name)”.", hint: titled ?? FormulaSuggestion.meant(by: name, among: candidates(shape), at: place), at: range, wanting: .name)
    }

    /// A name after a dot, on what came before it.
    private func checkStep(_ range: Range<Int>, _ name: String, on current: Typed) throws(FormulaHalt) -> FormulaProblem? {
        guard case .shapes(let known) = current, !FormulaTyper.answers(known, bound.key(name)) else { return nil }
        return try lacking(name, at: range, of: known, as: .step)
    }

    /// A name none of the shapes it is read off has, and no shape of the file has either.
    private func lacking(_ name: String, at range: Range<Int>, of known: KnownNames, as place: FormulaNameUse.Place) throws(FormulaHalt) -> FormulaProblem? {
        if known.mayBeGroups { return nil }
        if try world.isValueSomewhere(name) { return nil }
        if try world.isRowSomewhere(name) { return nil }
        if known.isWhole { return try nothingCalled(name, at: range, of: known, as: place) }
        let who: String
        if known.names.count == 1, let title = known.names[0].title {
            who = "\(FormulaWords.article(of: title)) has no"
        } else {
            who = "None of them has \(FormulaWords.article(before: name))"
        }
        return slip("\(who) “\(name)”.", hint: FormulaSuggestion.meant(by: name, among: candidates(known), at: place), at: range, wanting: .name)
    }

    /// A value that is one of some choices beside what is none of them.
    private func checkChoice(_ side: FormulaNode, beside other: FormulaNode, item: KnownNames, shape: KnownNames) throws(FormulaHalt) -> FormulaProblem? {
        guard case .value(.choice(let choices), let label?) = try typer.type(side, item: item, shape: shape) else { return nil }
        return try typer.choiceSlip(other, written: written(other.range), choices: choices, label: label) { key throws(FormulaHalt) in
            if FormulaTyper.answers(item, key) { return true }
            if try self.world.isValueSomewhere(key.written) { return true }
            return try self.world.isRowSomewhere(key.written)
        }
    }

    /// A part where a test goes: yes or no, not a number, a day or words.
    private func checkTest(_ node: FormulaNode, item: KnownNames, shape: KnownNames) throws(FormulaHalt) -> FormulaProblem? {
        let kind: String
        switch try typer.type(node, item: item, shape: shape).kind {
        case .number?: kind = "a number"
        case .day?: kind = "a date"
        case .text?, .choice?: kind = "text"
        default: return nil
        }
        let said = written(node.range)
        return slip("“\(said)” is \(kind), not yes or no.", hint: "\(said) != blank", at: node.range)
    }

    /// A part where a number or a day goes: shapes are never either, a shape has values and each has a name.
    private func checkNumber(_ node: FormulaNode, item: KnownNames, shape: KnownNames, wanting wanted: FormulaWanted = .number) throws(FormulaHalt) -> FormulaProblem? {
        let type = try typer.type(node, item: item, shape: shape)
        guard case .shapes(let known) = type else { return nil }
        let names = known.names.isEmpty && wanted == .number ? world.numberNames() : type.labels(wanted)
        return wanted.slip(written(node.range), isOne: node.isOneShape, of: names, at: node.range)
    }
}
