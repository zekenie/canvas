import Canvas
import Formulas

/// What a formula read, by shape, as `--why` says it: the shapes whose values were taken, each with the values read off it and those
/// the tests it passed read, and the shapes that gave nothing, each with the values a test turned it away by. A shape read anywhere
/// is not left out. A formula may read the whole file, so this is made off the main actor, and only the first of each are kept.
struct WhatWasRead: Sendable {
    /// A shape and what was read of it, in the order it was read, by the names the formula says. A name may say a value of the arrow
    /// that led there, so a shape two arrows led to is here once for each.
    struct Entry: Sendable {
        let shape: ShapeID
        fileprivate(set) var via: ShapeID?
        private(set) var values: [Value] = []

        fileprivate init(_ shape: ShapeID, via: ShapeID?) {
            self.shape = shape
            self.via = via
        }

        /// What a name gave in one part of the formula, `value` nil for one a test read: another part that reads it reads the same.
        fileprivate mutating func add(_ name: String, _ value: FormulaValue?, in part: Range<Int>, through: [String] = []) {
            if let known = values.firstIndex(where: { $0.name == name }) {
                if values[known].part == part, let value { values[known].read.append(value) }
            } else {
                values.append(Value(name: name, through: through, part: part, read: value.map { [$0] } ?? []))
            }
        }
    }

    struct Value: Sendable {
        let name: String
        /// The names that led to it, the nearest first: in `shipping.city`, the value of the shape's that holds it.
        let through: [String]
        fileprivate let part: Range<Int>
        /// What was read, several where the shape holds a list; none for what a test read, which is what the shape shows.
        fileprivate(set) var read: [FormulaValue]
    }

    /// The first of them, and how many there are.
    struct Entries: Sendable {
        let first: [Entry]
        let count: Int
    }

    let read: Entries
    let leftOut: Entries

    @concurrent
    static func reading(_ workings: [(working: FormulaWorking, tree: FormulaTree, shape: ShapeID?)], most: Int) async -> [WhatWasRead] {
        workings.map { WhatWasRead($0.working, of: $0.tree, for: $0.shape, most: most) }
    }

    /// What the working of `tree` for `me` read, the first `most` shapes of each kind.
    init(_ working: FormulaWorking, of tree: FormulaTree, for me: ShapeID?, most: Int) {
        // What a `sort` goes by is no reference of the tree: it puts the answer in order, and no answer is read from it.
        let references = Dictionary(tree.references.map { ($0.range, Reference($0.node)) }, uniquingKeysWith: { first, _ in first })
        var taken = Collected(most: most), turned = Collected(most: most)
        for part in working.reads {
            guard let reference = references[part.range] else { continue }
            for item in part.items {
                if case .shape(let shape) = item.value {
                    taken.add(shape, via: item.via) { entry in for name in reference.tested { entry.add(name, nil, in: part.range) } }
                } else if let shape = item.shape ?? (reference.isToday ? nil : me) {
                    taken.add(shape, via: item.via) { entry in
                        if let name = reference.name { entry.add(name, item.value, in: part.range, through: reference.through) }
                        for name in reference.workedFrom { entry.add(name, nil, in: part.range) }
                    }
                }
            }
        }
        for part in working.reads {
            guard let reference = references[part.range] else { continue }
            for without in part.without {
                guard let shape = without.shape, !taken.has(shape) else { continue }
                turned.add(shape, via: without.via) { entry in if let value = without.value, let name = without.step == nil ? reference.name : without.name { entry.add(name, value, in: part.range) } }
            }
            for away in part.turnedAway {
                guard let shape = away.item.shape, !taken.has(shape) else { continue }
                turned.add(shape, via: away.item.via) { entry in for name in reference.tests[away.test] ?? [] { entry.add(name, nil, in: part.range) } }
            }
        }
        (read, leftOut) = (taken.entries, turned.entries)
    }

    /// The shapes in the order they were first met, and what was read of the first of them.
    private struct Collected {
        private struct Way: Hashable {
            let shape: ShapeID, via: ShapeID
        }

        let most: Int
        private var count = 0
        /// The first place of each shape, whether an arrow led to what is there, and the place of each by its arrow.
        private var places: [ShapeID: (place: Int, hasArrow: Bool)] = [:]
        private var ways: [Way: Int] = [:]
        private var first: [Entry] = []

        init(most: Int) { self.most = most }

        var entries: Entries { Entries(first: first, count: count) }

        func has(_ shape: ShapeID) -> Bool { places[shape] != nil }

        mutating func add(_ shape: ShapeID, via: ShapeID?, _ read: (inout Entry) -> Void) {
            let place = place(of: shape, via: via)
            if place < most { read(&first[place]) }
        }

        /// Where a shape is, or goes: what no arrow led to is with the first of it one did.
        private mutating func place(of shape: ShapeID, via: ShapeID?) -> Int {
            let known = places[shape]
            guard let via else { return known?.place ?? make(shape, via: nil) }
            let way = Way(shape: shape, via: via)
            if let place = ways[way] { return place }
            if let known, !known.hasArrow {
                places[shape] = (known.place, true)
                ways[way] = known.place
                if known.place < most { first[known.place].via = via }
                return known.place
            }
            let place = make(shape, via: via)
            ways[way] = place
            return place
        }

        private mutating func make(_ shape: ShapeID, via: ShapeID?) -> Int {
            defer { count += 1 }
            if places[shape] == nil { places[shape] = (count, via != nil) }
            if count < most { first.append(Entry(shape, via: via)) }
            return count
        }
    }
}

/// What a part of a formula that reads shapes (a name, a query, or either with steps) says of those it ends at.
private struct Reference {
    /// The name its values were read by; nil where it ends at shapes, or in a `.( )`.
    private(set) var name: String?
    /// The names before it, the nearest first.
    private(set) var through: [String] = []
    /// The values of a shape that went into the one read off it beside the one the name says: those a `.( )` at the end names, and
    /// those the tests before the last step read.
    private(set) var workedFrom: [String] = []
    /// The values the tests at the end read of the shapes it ends at.
    private(set) var tested: [String] = []
    /// What each test reads of a shape, by where it stands.
    private(set) var tests: [Range<Int>: [String]] = [:]
    /// The day it is, which is no shape's.
    let isToday: Bool

    init(_ node: FormulaNode) {
        guard case .path(let root, let steps) = node.content else {
            if case .name(let name) = node.content { self.name = name }
            isToday = node.isToday
            return
        }
        isToday = root.isToday
        if case .name(let name) = root.content { self.name = name }
        for step in steps {
            switch step.kind {
            case .name(let name):
                if let before = self.name { through.insert(before, at: 0) }
                (self.name, workedFrom, tested) = (name, tested, [])
            case .each(let part): (name, workedFrom, tested) = (nil, part.itemNames + tested, [])
            case .test(let part):
                tests[part.range] = part.itemNames
                tested += part.itemNames
            }
        }
    }
}

extension FormulaNode {
    fileprivate var isToday: Bool { if case .name(let name) = content { name.lowercased() == "today" } else { false } }

    /// The names that are read of the item this part is worked out for, not of what they lead to, nor of the shape of the formula.
    fileprivate var itemNames: [String] {
        switch content {
        case .constant, .query: []
        case .name(let name): name.lowercased() == "me" ? [] : [name]
        case .path(let root, _): root.itemNames
        case .not(let part), .minus(let part): part.itemNames
        case .binary(_, let left, let right): left.itemNames + right.itemNames
        // What a `sort` goes by is read of each thing it sorts.
        case .call(let call): (call.name == "sort" ? call.arguments.prefix(1) : call.arguments[...]).flatMap(\.itemNames)
        }
    }
}
