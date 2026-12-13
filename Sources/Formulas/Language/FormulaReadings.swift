import Canvas

// What each of a formula's names is, from the names alone: a row, a value, a word of every shape's. A row may be called something
// else later and a value's field given another label, so whoever keeps a formula keeps what each is (`FormulaIndex.bound`): a row
// by an arrow that declares it, and a value by its key. What it reads is then written as it is called now, for a person.

/// A name of a formula, with what is known of what it is read off.
struct FormulaReading {
    let name: String
    let range: Range<Int>
    let place: FormulaNameUse.Place
    /// Nothing where what it is read off may be any shape.
    let off: KnownNames
}

/// What a name is of shapes of one kind. Two are the same where they are one row or one value, whatever those are called.
enum FormulaSense {
    case row(FormulaNames.Row)
    case value(key: String, label: String)
    /// What the word says of every shape.
    case word(FormulaWord)
    /// Nothing of theirs: something of the arrow that leads there, if anything.
    case nothing

    init(of name: NameKey, at place: FormulaNameUse.Place, in names: FormulaNames) {
        let meaning = name.meaning(in: names), word = name.word
        if place != .step, word == .me || word == .today {
            // The language's own, whatever a shape has that is called so, but after a dot.
            self = .nothing
        } else if let row = meaning.boundRow ?? (meaning.value == nil ? meaning.row : nil) {
            self = .row(row)
        } else if let value = meaning.value {
            self = .value(key: value.slot, label: value.label)
        } else if let word, FormulaWord.answered.contains(word) {
            self = .word(word)
        } else {
            self = .nothing
        }
    }
}

extension FormulaSense: Equatable {
    static func == (a: FormulaSense, b: FormulaSense) -> Bool {
        switch (a, b) {
        case (.row(let a), .row(let b)): a.declared == b.declared && a.searches == b.searches
        case (.value(let a, _), .value(let b, _)): a == b
        case (.word(let a), .word(let b)): a == b
        case (.nothing, .nothing): true
        default: false
        }
    }
}

extension FormulaTyper {
    /// The names of a formula, in the order they are written, but those of the groups a value holds. A key says whose formula it is;
    /// nil for one that is nobody's.
    func readings(of tree: FormulaTree, for key: FormulaNamesKey?) throws(FormulaHalt) -> [FormulaReading] {
        var shape = KnownNames(names: [], isWhole: true)
        if let key { shape = KnownNames(names: [try names(for: key)], isWhole: true) }
        return try FormulaStack.run(levels: tree.root.depth) { [shape] () throws(FormulaHalt) in
            var readings: [FormulaReading] = []
            try collect(tree.root, off: shape, .shape, shape: shape, into: &readings)
            return readings
        }
    }

    private func collect(_ node: FormulaNode, off item: KnownNames, _ place: FormulaNameUse.Place, shape: KnownNames,
                         into readings: inout [FormulaReading]) throws(FormulaHalt) {
        switch node.content {
        case .constant, .query:
            break
        case .name(let name):
            readings.append(FormulaReading(name: name, range: node.range, place: place, off: item))
        case .path(let root, let steps):
            try collect(root, off: item, place, shape: shape, into: &readings)
            var current = try type(root, item: item, shape: shape)
            for step in steps {
                switch step.kind {
                case .name(let name): if !current.isValue { readings.append(FormulaReading(name: name, range: step.range, place: .step, off: current.known)) }
                case .test(let part), .each(let part): try collect(part, off: current.known, .item, shape: shape, into: &readings)
                }
                current = try self.step(current, step, shape: shape)
            }
        case .not(let part), .minus(let part):
            try collect(part, off: item, place, shape: shape, into: &readings)
        case .binary(_, let left, let right):
            try collect(left, off: item, place, shape: shape, into: &readings)
            try collect(right, off: item, place, shape: shape, into: &readings)
        case .call(let call):
            for (index, argument) in call.arguments.enumerated() {
                if call.name == "sort", index == 1, let list = call.arguments.first {
                    try collect(argument, off: type(list, item: item, shape: shape).known, .item, shape: shape, into: &readings)
                } else {
                    try collect(argument, off: item, place, shape: shape, into: &readings)
                }
            }
        }
    }
}

extension Typed {
    /// What is known of the names of what a part gives: nothing where it isn't shapes, nor whether it has any where that can't be told.
    var known: KnownNames {
        switch self {
        case .shapes(let known): known
        case .value: .unknown
        case .unknown: .untold
        }
    }

    /// Whether it is a value, whose members (a group's) nobody names but it.
    var isValue: Bool { if case .value = self { true } else { false } }
}
