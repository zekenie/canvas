import Canvas
import CoreGraphics
import Formulas

/// From what a formula read to how strongly each shape, value and arrow of it is lit. A level is one formula worked out for one
/// shape (`FormulaWorking`: what each part of it read); adding it lights what it read at full strength, and tells which of those
/// were themselves worked out from something, so the caller works those out too and adds them a level fainter. Knows no editor: a
/// working, the tree of the text it was told by and two questions about names are all it reads.
@MainActor
public struct ReachWalk {
    /// One formula worked out for one shape, and how strongly that shape is lit.
    public struct Level {
        public let shape: ShapeID
        /// The slot the formula fills: the answer's cell is lit as the answer. Nil where the shape's own answer isn't what is looked
        /// at (a giver's formula, whose shapes are all lit by what they read).
        public let slot: String?
        public let tree: FormulaTree
        /// The order the formula's names are read in (`FormulaText.order`).
        public let order: FormulaText.NameOrder
        public let working: FormulaWorking
        public let strength: CGFloat
        public let depth: Int

        public init(shape: ShapeID, slot: String?, tree: FormulaTree, order: FormulaText.NameOrder, working: FormulaWorking, strength: CGFloat = 1, depth: Int = 0) {
            self.shape = shape
            self.slot = slot
            self.tree = tree
            self.order = order
            self.working = working
            self.strength = strength
            self.depth = depth
        }
    }

    /// A value that was read and is worked out from something itself.
    public struct Deeper: Hashable, Sendable {
        public let shape: ShapeID
        public let slot: String
        public let strength: CGFloat
    }

    /// Which slot of a shape a name in a formula stands for, by the order the formula's names are read in (`ReachNames.slot`).
    let slot: @MainActor (ShapeID, String, FormulaText.NameOrder) -> String?
    /// Whether a formula gives a value of a shape, for it to be followed.
    let givesFormula: @MainActor (ShapeID, String) -> Bool

    public init(slot: @escaping @MainActor (ShapeID, String, FormulaText.NameOrder) -> String?, givesFormula: @escaping @MainActor (ShapeID, String) -> Bool) {
        self.slot = slot
        self.givesFormula = givesFormula
    }

    /// Lights what `level` read in `reach`.
    ///
    /// - Parameters:
    ///   - only: the range of one name in the formula, which is asked about: what the other names read steps back (×0.3), and what
    ///     this one left out is lit as left out whatever else read it.
    ///   - isNear: only what the formula read itself: what that was worked out from isn't followed.
    /// - Returns: the values that were read, are given by a formula and are worth following.
    public func add(_ level: Level, only: Range<Int>? = nil, isNear: Bool = false, to reach: inout FormulaReach) -> [Deeper] {
        let me = level.shape, strength = level.strength
        reach.raise(me, FormulaReach.Shape(strength: strength))
        if let slot = level.slot { reach.raise(FormulaCell(me, slot), FormulaMark(.answer, strength: strength)) }
        let references = References(level.tree)
        func asks(_ range: Range<Int>) -> Bool { only.map { range.lowerBound < $0.upperBound && range.upperBound > $0.lowerBound } ?? true }
        var deeper: [Deeper] = []
        // The parts nobody asks about first, so what a part asked about says wins where they meet.
        for (_, read) in level.working.reads.enumerated().sorted(by: { (asks($0.element.range) ? 1 : 0, $0.offset) < (asks($1.element.range) ? 1 : 0, $1.offset) }) {
            guard let reference = references.at(read.range), !references.isSortKey(read.range) else { continue }
            if let name = read.name, ReachNames.plain(name) == ReachNames.todayName, slot(me, name, level.order) == nil { continue }
            let asked = only != nil && asks(read.range)
            let on = strength * (asks(read.range) ? 1 : FacesStyle.away)
            var turned = Set(read.turnedAway.compactMap(\.item.via))
            let gave = reference.call.flatMap { ReachCalls.gives.contains($0.call.name) ? ReachCalls.gave(by: $0.call, argument: $0.argument, items: read.items, in: level.working, isWhole: level.tree.root.content == .call($0.call)) : nil }
            let isCounted = reference.call.map { ReachCalls.counts.contains($0.call.name) } ?? false
            // One that has no value of that name adds nothing, and its arrow says so.
            for without in read.without {
                guard let shape = without.shape else { continue }
                reach.raise(shape, FormulaReach.Shape(strength: FacesStyle.leftOut * on, isLeftOut: true, isApart: without.via == nil), asked: asked)
                if without.value != nil {
                    for slot in slots(of: reference.node, on: shape, named: without.name.isEmpty ? nil : without.name, in: level) {
                        reach.raise(FormulaCell(shape, slot), FormulaMark(.left, strength: on), asked: asked)
                    }
                }
                if let via = without.via {
                    turned.insert(via)
                    reach.raise(arrow: via, FormulaReach.Arrow(strength: on, isLeftOut: true), asked: asked)
                }
            }
            for (index, item) in read.items.enumerated() {
                let (of, slots) = cells(of: item, node: reference.node, me: me, in: level)
                let given = gave?.contains(index) ?? true, st = on * (given ? 1 : FacesStyle.away)
                reach.raise(of, FormulaReach.Shape(strength: st), asked: asked)
                // What one shape gave is one value: the 6 that was added, and not the 3 it came from on the same shape.
                if level.depth == 0 || of != me {
                    for slot in isCounted && item.value.isShape ? [ReachNames.titleSlot] : slots {
                        reach.raise(FormulaCell(of, slot), FormulaMark(.read, strength: st), asked: asked)
                    }
                }
                if let via = item.via { reach.raise(arrow: via, FormulaReach.Arrow(strength: st), asked: asked) }
                if level.depth == 0 { reach.readCount += 1 }
                if given, !isNear, level.depth < FacesStyle.deepest, of != me {
                    for slot in slots where slot != ReachNames.titleSlot && givesFormula(of, slot) {
                        deeper.append(Deeper(shape: of, slot: slot, strength: st * FacesStyle.keeps))
                    }
                }
            }
            // Arrows walked on the way to what was read, and what a test turned away, with the value that did it.
            for arrow in read.arrows where !turned.contains(arrow) && !(reach.arrows[arrow].map { !$0.isLeftOut } ?? false) {
                reach.raise(arrow: arrow, FormulaReach.Arrow(strength: on), asked: asked)
            }
            for away in read.turnedAway {
                guard let shape = away.item.shape else { continue }
                reach.raise(shape, FormulaReach.Shape(strength: FacesStyle.leftOut * on, isLeftOut: true), asked: asked)
                guard level.depth == 0 else { continue }
                for use in level.tree.names where away.test.contains(use.range.lowerBound) && away.test.contains(use.range.upperBound - 1) {
                    if let slot = slot(shape, use.name, level.order) { reach.raise(FormulaCell(shape, slot), FormulaMark(.left, strength: on), asked: asked) }
                }
                if let via = away.item.via { reach.raise(arrow: via, FormulaReach.Arrow(strength: on, isLeftOut: true), asked: asked) }
            }
        }
        return deeper
    }

    // MARK: What a reference reads

    /// Where a thing one item stands for is: a shape's title, or the value of that name on the shape it was read off, or the values a
    /// `.( )` was worked out from.
    private func cells(of item: FormulaWorking.Item, node: FormulaNode, me: ShapeID, in level: Level) -> (ShapeID, [String]) {
        if case .shape(let shape) = item.value { return (shape, [ReachNames.titleSlot]) }
        let of = item.shape ?? me
        return (of, slots(of: node, on: of, named: nil, in: level))
    }

    /// The slots a reference stands for on a shape it read: those a `.( )` at its end names, else the name the reference ends with.
    private func slots(of node: FormulaNode, on shape: ShapeID, named name: String?, in level: Level) -> [String] {
        func named(_ name: String) -> [String] { slot(shape, name, level.order).map { [$0] } ?? [] }
        if let name { return named(name) }
        switch node.content {
        case .name(let name):
            return named(name)
        case .path(let root, let steps):
            if case .each(let part)? = steps.last?.kind {
                var found: [String] = []
                for use in level.tree.names where part.range.contains(use.range.lowerBound) && use.range.upperBound <= part.range.upperBound {
                    if let slot = slot(shape, use.name, level.order), !found.contains(slot) { found.append(slot) }
                }
                return found
            }
            for step in steps.reversed() {
                if case .name(let name) = step.kind { return named(name) }
            }
            if case .name(let name) = root.content { return named(name) }
            return []
        default:
            return []
        }
    }
}

extension FormulaValue {
    fileprivate var isShape: Bool { if case .shape = self { true } else { false } }
}

/// A formula's references with the function each is directly an argument of, and which are what a `sort` goes by.
private struct References {
    struct Reference {
        let node: FormulaNode
        let call: (call: FormulaNode.Call, argument: Int)?
    }

    private var found: [Range<Int>: Reference] = [:]
    private var sortKeys: [Range<Int>] = []

    init(_ tree: FormulaTree) {
        var calls: [Range<Int>: (call: FormulaNode.Call, argument: Int)] = [:], keys: [Range<Int>] = []
        func visit(_ node: FormulaNode, _ call: (call: FormulaNode.Call, argument: Int)?) {
            if let call { calls[node.range] = call }
            switch node.content {
            case .constant, .name, .query: break
            case .path(let root, let steps):
                visit(root, nil)
                for step in steps {
                    switch step.kind {
                    case .name: break
                    case .each(let part), .test(let part): visit(part, nil)
                    }
                }
            case .not(let part), .minus(let part): visit(part, nil)
            case .binary(_, let left, let right): visit(left, nil); visit(right, nil)
            case .call(let call):
                for (index, argument) in call.arguments.enumerated() {
                    if call.name == "sort", index > 0 { keys.append(argument.range) }
                    visit(argument, (call, index))
                }
            }
        }
        visit(tree.root, nil)
        sortKeys = keys
        for reference in tree.references { found[reference.range] = Reference(node: reference.node, call: calls[reference.range]) }
    }

    func at(_ range: Range<Int>) -> Reference? { found[range] }

    func isSortKey(_ range: Range<Int>) -> Bool {
        sortKeys.contains { $0.lowerBound <= range.lowerBound && range.upperBound <= $0.upperBound }
    }
}
