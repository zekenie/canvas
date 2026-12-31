import Canvas

// What a part gives, from the names alone and no shape: shapes (of names known, where a row says what is at its far end), a value
// of some kind, or what can't be told. It is what the check says a slip from, and what a message names a value by: `orders` are
// shapes, and `orders.total?` is the number among their values.
//
// What can't be told is never guessed: a shape at the far end of a row may be more than the row says (an order that is a rush
// order as well, with a field of its own called so), so a name read off one is of the kinds any value called so has in the file.

/// What is known of the names of the shapes a name is read off.
struct KnownNames {
    /// What they answer to, one for each kind of shape they may be; none where that isn't known.
    let names: [FormulaNames]
    /// Whether they answer to nothing else but values of their own: shapes at hand, and the one a formula is for.
    var isWhole = false
    /// Whether they may be no shapes at all: what a list holds may be groups, and what a group has is nobody's to list.
    var mayBeGroups = false

    static let unknown = KnownNames(names: [])
    static let untold = KnownNames(names: [], mayBeGroups: true)
}

enum Typed {
    /// Shapes, with what is known of their names.
    case shapes(KnownNames)
    /// One value, of this kind, called so where a name read it.
    case value(FormulaKind, label: String?)
    case unknown

    var kind: FormulaKind? {
        if case .value(let kind, _) = self { kind } else { nil }
    }

    /// The values of these shapes that are of the kind wanted: what a message offers where shapes were given.
    func labels(_ wanted: FormulaWanted) -> [String] {
        guard case .shapes(let known) = self else { return [] }
        var labels: [String] = []
        for names in known.names { for value in names.values where value.kind == wanted.kind && !labels.contains(value.label) { labels.append(value.label) } }
        return labels
    }

    /// What one of several things is: what they all are, else what can't be told.
    static func oneOf(_ types: [Typed]) -> Typed {
        guard var result = types.first else { return .unknown }
        for type in types.dropFirst() {
            switch (result, type) {
            case (.shapes(let a), .shapes(let b)): result = .shapes(a.names.isEmpty || b.names.isEmpty ? .unknown : KnownNames(names: a.names + b.names))
            case (.value(let a, let label), .value(let b, _)):
                guard let kind = a.joined(with: b) else { return .unknown }
                result = .value(kind, label: label)
            default: return .unknown
            }
        }
        return result
    }
}

/// What goes where a formula was given shapes instead, which are never it: one of their values is.
public enum FormulaWanted: Hashable, Sendable {
    case number, day

    public var kind: FormulaKind { self == .number ? .number : .day }

    func takes(_ value: FormulaValue) -> Bool { self == .number ? value.isNumber : value.asDay != nil }

    /// What is said of shapes given so, with the names of those of their values that would do, the likeliest first.
    func slip(_ said: String, isOne: Bool, of names: [String], at range: Range<Int>) -> FormulaProblem {
        let what = switch self {
        case .number: isOne ? "a shape, not a number" : "shapes, not numbers"
        case .day: isOne ? "a shape, not a date" : "shapes, not dates"
        }
        return FormulaProblem(.slip, short: "doesn’t read", message: "“\(said)” is \(what).", hint: names.first.map { "\(said).\(FormulaText.saying($0, afterDot: true))" },
                              range: range, options: names, wanted: .value(self))
    }
}

extension FormulaKind {
    /// The kind of what is of one or the other; nil where they have none in common.
    func joined(with other: FormulaKind) -> FormulaKind? {
        switch (self, other) {
        case (.any, _), (_, .any): nil
        case (.choice(let a), .choice(let b)): .choice(a + b.filter { !a.contains($0) })
        case (.choice, .text), (.text, .choice): .text
        default: self == other ? self : nil
        }
    }
}

final class FormulaTyper {
    private let world: any FormulaWorld
    let bound: FormulaBinding
    private var kept: [FormulaNamesKey: FormulaNames] = [:]
    private var keptKinds: [String: [FormulaKind]] = [:]

    init(world: any FormulaWorld, bound: FormulaBinding) {
        self.world = world
        self.bound = bound
    }

    func names(for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaNames {
        if let names = kept[key] { return names }
        let names = try world.names(for: key)
        kept[key] = names
        return names
    }

    /// The kinds of the values called so, whoever gives them.
    func kinds(called name: String) throws(FormulaHalt) -> [FormulaKind] {
        if let kinds = keptKinds[name] { return kinds }
        let kinds = try world.kinds(called: name)
        keptKinds[name] = kinds
        return kinds
    }

    /// What the shapes at the far end of a row are known to answer to.
    func far(of row: FormulaNames.Row) throws(FormulaHalt) -> KnownNames {
        var result: [FormulaNames] = []
        for key in row.far { result.append(try names(for: key)) }
        return KnownNames(names: result)
    }

    /// What a part gives where a bare name is read off a shape `item` is known of, and `me` is one of `shape`'s.
    func type(_ node: FormulaNode, item: KnownNames, shape: KnownNames) throws(FormulaHalt) -> Typed {
        switch node.content {
        case .constant(let value):
            switch value {
            case .number: return .value(.number, label: nil)
            case .day: return .value(.day, label: nil)
            case .text: return .value(.text, label: nil)
            case .yes: return .value(.yesNo, label: nil)
            default: return .unknown
            }
        case .name(let written):
            let key = bound.key(written)
            switch key.word {
            case .me?: return .shapes(shape)
            case .today?: return .value(.day, label: nil)
            default: return try lookup(key, in: item)
            }
        case .query:
            return .shapes(.unknown)
        case .path(let root, let steps):
            var current = try type(root, item: item, shape: shape)
            for step in steps { current = try self.step(current, step, shape: shape) }
            return current
        case .not:
            return .value(.yesNo, label: nil)
        case .minus:
            return .value(.number, label: nil)
        case .binary(let op, let left, let right):
            switch op {
            case .or, .and, .equal, .notEqual, .less, .lessOrEqual, .greater, .greaterOrEqual: return .value(.yesNo, label: nil)
            case .join: return .value(.text, label: nil)
            default:
                let l = try type(left, item: item, shape: shape).kind, r = try type(right, item: item, shape: shape).kind
                return l == .number && r == .number ? .value(.number, label: nil) : .unknown
            }
        case .call(let call):
            switch call.name {
            case "sum", "avg", "count", "round", "abs", "year", "month", "day": return .value(.number, label: nil)
            case "any", "all", "contains": return .value(.yesNo, label: nil)
            case "join": return .value(.text, label: nil)
            case "date": return .value(.day, label: nil)
            case "sort", "take":
                guard let list = call.arguments.first else { return .unknown }
                return try type(list, item: item, shape: shape)
            case "first", "last", "unique":
                var types: [Typed] = []
                for argument in call.arguments { types.append(try type(argument, item: item, shape: shape)) }
                return Typed.oneOf(types)
            default: return .unknown
            }
        }
    }

    /// What a step after something gives.
    func step(_ current: Typed, _ step: FormulaNode.Step, shape: KnownNames) throws(FormulaHalt) -> Typed {
        if case .test = step.kind { return current }
        guard case .shapes(let known) = current else { return .unknown }
        switch step.kind {
        case .name(let written): return try lookup(bound.key(written), in: known)
        case .each(let each): return try type(each, item: known, shape: shape)
        case .test: return current
        }
    }

    /// What a name is on shapes of these names: their value, their row, or a word every shape answers to.
    private func lookup(_ key: NameKey, in known: KnownNames) throws(FormulaHalt) -> Typed {
        var found: [Typed] = [], isRow = false
        for names in known.names {
            let meaning = key.meaning(in: names)
            if let row = meaning.boundRow { return .shapes(try far(of: row)) }
            if let value = meaning.value {
                found.append(.value(value.kind ?? .any, label: value.label))
            } else if let row = meaning.row {
                found.append(.shapes(try far(of: row)))
                isRow = true
            }
        }
        // A key names all its givers give: only where they give nothing of the name may the shape have a value of its own so called.
        if known.isWhole, !found.isEmpty {
            let type = Typed.oneOf(found)
            return type.isAnything ? .unknown : type
        }
        let elsewhere = try kinds(called: key.written)
        if found.isEmpty, try world.isRowSomewhere(key.written) { return .unknown }
        if !found.isEmpty || !elsewhere.isEmpty {
            // Some may have a value called so where the others have a row, or only what every shape has.
            if key.word != nil || (isRow && !elsewhere.isEmpty) { return .unknown }
            let type = Typed.oneOf(found + elsewhere.map { .value($0, label: key.written) })
            return type.isAnything ? .unknown : type
        }
        guard let word = key.word else { return .unknown }
        if FormulaWord.lists.contains(word) { return .shapes(.unknown) }
        return word == .title ? .value(.text, label: nil) : .unknown
    }

    /// Whether names say anything by this name: a value, a row, or a word every shape answers to.
    static func answers(_ known: KnownNames, _ key: NameKey) -> Bool {
        for names in known.names {
            let meaning = key.meaning(in: names)
            if meaning.value != nil || meaning.row != nil { return true }
        }
        return key.word.map { FormulaWord.answered.contains($0) } ?? false
    }

    // MARK: Choices

    /// What is wrong with comparing a value that is one of these choices with the other side, which is `written` so: a bare word that is
    /// one of them (a choice is written in quotes), or words that are none. What is wrong with words is in their quotes, and so is what
    /// was meant, where that is words too.
    func choiceSlip(_ other: FormulaNode, written: String, choices: [FormulaValue], label: String,
                    isAnswered: (NameKey) throws(FormulaHalt) -> Bool) throws(FormulaHalt) -> FormulaProblem? {
        switch other.content {
        case .name(let name):
            let key = bound.key(name)
            guard let choice = choices.first(where: { FormulaWords.plain($0.shown()) == key.plain }), try !isAnswered(key) else { return nil }
            let hint = if case .text(let text) = choice { FormulaPrinter.titled(text) } else { FormulaPrinter.constant(choice) }
            return FormulaProblem(.slip, short: "doesn’t read", message: "“\(name)” is a choice.", hint: hint, range: other.range)
        case .constant(.text(let text)) where !text.isEmpty:
            guard !choices.contains(where: { $0.isSame(as: .text(text)) }) else { return nil }
            let near = FormulaSuggestion.nearest(to: text, among: choices.map { $0.shown() }), choice = choices.first { $0.shown() == near }
            var hint = choice.map(FormulaPrinter.constant), range = other.range
            if let (quote, words) = Self.quoted(written) {
                // Words go where the words are, the quotes round them as they stand; a choice that is none takes the place of the quotes too.
                var isWords = choice == nil
                if case .text(let meant)? = choice { (hint, isWords) = (FormulaPrinter.inside(quote, meant), true) }
                if isWords { range = range.lowerBound + words.lowerBound..<range.lowerBound + words.upperBound }
            }
            return FormulaProblem(.slip, short: "doesn’t read", message: "\(label) is never “\(text)”.", hint: hint, range: range)
        default:
            return nil
        }
    }

    /// The quote that opens words written in quotes, in brackets or not, and where in what is written the words stand.
    private static func quoted(_ written: String) -> (quote: Character, words: Range<Int>)? {
        let characters = Array(written)
        guard let open = characters.firstIndex(where: { "\"'“‘".contains($0) }), let close = characters.lastIndex(where: { "\"'”’".contains($0) }), open < close else { return nil }
        return (characters[open], open + 1..<close)
    }
}

extension FormulaTyper {
    /// What a formula most likely comes to for shapes of these names: what its names say, and where they say nothing, what its
    /// operators and functions are for. It is a guess where `type(_:item:shape:)` tells nothing, so it makes a new value's kind and
    /// never a slip. A shape is its title. Nil where nothing tells.
    func likelyKind(of tree: FormulaTree, for key: FormulaNamesKey) throws(FormulaHalt) -> FormulaKind? {
        try FormulaStack.run(levels: tree.root.depth) { () throws(FormulaHalt) in
            let shape = KnownNames(names: [try self.names(for: key)], isWhole: true)
            return try self.likelyKind(tree.root, item: shape, shape: shape)
        }
    }

    private func likelyKind(_ node: FormulaNode, item: KnownNames, shape: KnownNames) throws(FormulaHalt) -> FormulaKind? {
        switch node.content {
        case .binary(let op, let left, let right) where [.add, .subtract, .multiply, .divide].contains(op):
            guard op == .add || op == .subtract else { return .number }
            let days = [try likelyKind(left, item: item, shape: shape), try likelyKind(right, item: item, shape: shape)].map { $0 == .day }
            return days[0] && days[1] && op == .subtract ? .number : days.contains(true) ? .day : .number
        case .call(let call) where call.name == "min" || call.name == "max":
            for argument in call.arguments where try likelyKind(argument, item: item, shape: shape) == .day { return .day }
            return .number
        case .call(let call) where call.name == "if":
            var kinds: [FormulaKind] = []
            for answer in call.arguments.dropFirst() { if let kind = try likelyKind(answer, item: item, shape: shape) { kinds.append(kind) } }
            guard let first = kinds.first else { return nil }
            return kinds.dropFirst().reduce(first) { $0?.joined(with: $1) }
        default:
            switch try type(node, item: item, shape: shape) {
            case .value(.any, _), .unknown: return nil
            case .value(let kind, _): return kind
            case .shapes: return .text
            }
        }
    }
}

extension Typed {
    /// A value of any kind, which tells nothing.
    fileprivate var isAnything: Bool { if case .value(.any, _) = self { true } else { false } }
}

extension FormulaNode {
    /// Whether it leads to one shape at most, by what is written: the shape itself, the place it is in, an arrow's end, a query that is
    /// a title, or what takes one of several.
    var isOneShape: Bool {
        func leadsToOne(_ name: String, _ words: Set<FormulaWord>) -> Bool {
            FormulaWord(rawValue: FormulaWords.plain(name)).map { words.contains($0) } ?? false
        }
        switch content {
        case .name(let name):
            return leadsToOne(name, [.me, .parent, .from, .to, .arrow])
        case .query(let text):
            return Self.isTitle(query: text)
        case .call(let call):
            return ["first", "last"].contains(call.name)
        case .path(let root, let steps):
            return root.isOneShape && steps.allSatisfy { step in
                switch step.kind {
                case .test: true
                case .name(let name): leadsToOne(name, [.parent, .from, .to, .arrow])
                case .each: false
                }
            }
        default: return false
        }
    }

    /// Whether a query is a title alone, in quotes.
    static func isTitle(query: String) -> Bool {
        let text = query.trimmingWhitespace()
        guard let quote = text.first, quote == "\"" || quote == "'", text.count >= 2, text.last == quote else { return false }
        return !text.dropFirst().dropLast().contains(quote)
    }
}
