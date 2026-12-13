import Canvas

// What a name says of a shape: first the values its givers define (as a row writes them, then by letters and digits, then by key;
// or by key first, in a formula that is kept), then one of its own that nothing defines, then its rows (a row a formula's names
// bind to an arrow is that row whatever it is called now), then what the arrow that led there has, then the words every shape
// answers to. So a type's formula reads the same value on each of its shapes, whatever one of them has besides. A value comes
// before a row, and both before the words, so a value called `title` is the shape's value and a word of the language it is also
// called needs `me.'today'`.

/// What the names of a formula are read by: the shapes some of them mean, and whether a name is first a value's key.
struct FormulaBinding {
    let shapes: [String: ShapeID]
    let order: FormulaText.NameOrder

    /// A name as the formula writes it.
    func key(_ written: String) -> NameKey {
        NameKey(written: written, plain: FormulaWords.plain(written), bound: shapes[written], order: order)
    }
}

/// A value of a shape a name reads.
struct ValueRef {
    let slot: String
    let label: String
    /// Nil for a value of the shape's own that no giver defines.
    let kind: FormulaKind?
}

/// Shapes by what is read of them, in the order each was first come by.
private struct Gathered<Key: Equatable> {
    private(set) var groups: [(key: Key, shapes: [ShapeID])] = []
    /// How many shapes there may be of one.
    let most: Int

    mutating func add(_ shape: ShapeID, to key: Key) {
        // Most of a step's shapes are asked the same; a step that asks for more than a few things asks them of a few shapes.
        if let place = groups.lastIndex(where: { $0.key == key }) { return groups[place].shapes.append(shape) }
        var shapes: [ShapeID] = []
        if groups.isEmpty { shapes.reserveCapacity(most) }
        shapes.append(shape)
        groups.append((key, shapes))
    }
}

/// What a name read off a shape is.
enum Resolution {
    case value(String)
    case row(FormulaNames.Row)
    /// A value of the arrow that led here.
    case along(slot: String, arrow: ShapeID)
    /// The arrow that led here, as a shape.
    case arrow(ShapeID)
    /// A value of the shape and of the arrow that led here both: which is meant has to be said.
    case both(shape: String, arrow: String)
    case list(FormulaList)
    case title
    case color
}

/// What a name says of one thing it is read off.
enum Meant {
    case nothing
    case resolved(Resolution, of: ShapeID)
    /// What a group holds by that name.
    case members([FormulaValue])

    var isNothing: Bool { if case .nothing = self { true } else { false } }

    /// Whether it is the arrow's that led there, or the arrow itself.
    var isAlong: Bool {
        switch self {
        case .resolved(.along, _), .resolved(.arrow, _): true
        default: false
        }
    }
}

/// Which value or row of a shape a name is. Pure: it reads nothing but the names a shape answers to.
enum FormulaLookup {
    /// A key as a row words it, in lower case: split at `_`, `-`, spaces and a step from lower case (or a digit) to upper, so `averageOrder`,
    /// `average_order` and `average-order` are all `average order`. A run of capitals stays one word and ends before a capital that starts a
    /// lower-case one (`postalURL` is `postal url`, `HTTPServer` is `http server`); digits stay with the word before them (`address2`). A key that
    /// has nothing but separators is as written.
    static func worded(_ key: String) -> String {
        let characters = Array(key)
        var words: [String] = [], current = ""
        func flush() {
            if !current.isEmpty { words.append(current.lowercased()) }
            current = ""
        }
        for (place, character) in characters.enumerated() {
            if character == "_" || character == "-" || character.isWhitespace {
                flush()
                continue
            }
            if character.isUppercase, !current.isEmpty {
                let before = characters[place - 1], isFollowedByLower = place + 1 < characters.count && characters[place + 1].isLowercase
                if before.isLowercase || before.isNumber || (before.isUppercase && isFollowedByLower) { flush() }
            }
            current.append(character)
        }
        flush()
        return words.isEmpty ? key : words.joined(separator: " ")
    }

    /// Which value the givers define a name is.
    static func value(named key: NameKey, in names: FormulaNames) -> ValueRef? {
        let values = names.values
        func place(of written: KeyPath<FormulaNames.Value, String>, _ plain: KeyPath<(label: String, key: String), String>) -> Int? {
            values.firstIndex { $0[keyPath: written] == key.written }
                ?? (key.plain.isEmpty ? nil : names.plainValues.firstIndex { $0[keyPath: plain] == key.plain })
        }
        let found = switch key.order {
        case .labelsFirst: place(of: \.label, \.label) ?? place(of: \.key, \.key)
        case .keysFirst: place(of: \.key, \.key) ?? place(of: \.label, \.label)
        }
        return found.map { ValueRef(slot: values[$0].key, label: values[$0].label, kind: values[$0].kind) }
    }

    /// Which of a shape's own values, none of them defined, a name is: as its row words it or as its key says.
    static func value(named key: NameKey, ofItsOwn keys: [String]) -> ValueRef? {
        let found = keys.first { $0 == key.written || worded($0) == key.written } ?? (key.plain.isEmpty ? nil : keys.first { FormulaWords.plain($0) == key.plain })
        return found.map { ValueRef(slot: $0, label: worded($0), kind: nil) }
    }

    /// The row of a shape a formula's names bind a name to: the one an arrow declares, whatever the row is called now. Of two rows
    /// one arrow declares (a step's `after` and `before`), the one still called so.
    static func boundRow(named key: NameKey, in names: FormulaNames) -> FormulaNames.Row? {
        guard let arrow = key.bound else { return nil }
        let declared = names.rows.indices.filter { names.rows[$0].declared.contains(arrow) }
        return (row(named: key, among: declared, in: names) ?? declared.first).map { names.rows[$0] }
    }

    static func row(named key: NameKey, in names: FormulaNames) -> FormulaNames.Row? {
        row(named: key, among: names.rows.indices, in: names).map { names.rows[$0] }
    }

    /// As written first, then by letters and digits.
    private static func row(named key: NameKey, among rows: some Collection<Int>, in names: FormulaNames) -> Int? {
        rows.first { names.rows[$0].label == key.written } ?? (key.plain.isEmpty ? nil : rows.first { names.plainRows[$0] == key.plain })
    }
}

extension FormulaRun {
    /// What a name says of a shape, reached by an arrow or not; nil where it says nothing of it. A shape formulas read no names of
    /// (a type's own note) says what every shape does.
    func resolution(of key: NameKey, on shape: ShapeID, via: ShapeID?) throws(FormulaHalt) -> Resolution? {
        let subject = try subject(shape) ?? Self.unnamed, meaning = key.meaning(in: subject.names)
        if let row = meaning.boundRow { return .row(row) }
        var along: ValueRef?
        if let via, let arrow = try self.subject(via) { along = key.value(in: arrow) }
        if let field = key.value(in: subject) {
            if along != nil, let via {
                return .both(shape: subject.names.title ?? "this shape", arrow: try self.subject(via)?.names.title ?? "its arrow")
            }
            return .value(field.slot)
        }
        if let row = meaning.row { return .row(row) }
        if let along, let via { return .along(slot: along.slot, arrow: via) }
        switch key.word {
        case .arrow?: if let via { return .arrow(via) }
        case .inside?: return .list(.inside)
        case .parent?: return .list(.parent)
        case .incoming?: return .list(.incoming)
        case .outgoing?: return .list(.outgoing)
        case .from? where subject.isArrow: return .list(.from)
        case .to? where subject.isArrow: return .list(.to)
        case .title?: return .title
        case .color?: return .color
        default: break
        }
        return nil
    }

    private static let unnamed = FormulaSubject(names: FormulaNames())

    /// What a name says of an item: of a shape as `resolution` says, of a group if it has a member so called.
    func meaning(of key: NameKey, on item: Entry) throws(FormulaHalt) -> Meant {
        switch item.value {
        case .shape(let shape): return try resolution(of: key, on: shape, via: item.via).map { .resolved($0, of: shape) } ?? .nothing
        case .group(let members):
            let found = members.sorted { $0.key < $1.key }.filter { FormulaWords.plain($0.key) == key.plain }
            return found.isEmpty ? .nothing : .members(found.flatMap { Self.flatten($0.value) })
        default: return .nothing
        }
    }

    /// Whether it says anything.
    func answers(_ item: Entry, _ key: NameKey) throws(FormulaHalt) -> Bool { !(try meaning(of: key, on: item).isNothing) }

    /// A name that says one thing of a shape and another of the arrow that led to it: which is meant has to be said.
    func checkIsOne(_ meant: Meant, _ key: NameKey, at range: Range<Int>) throws(FormulaHalt) {
        guard case .resolved(.both(let here, let there), _) = meant else { return }
        throw halt("“\(key.written)” is on \(here) and on \(there).", hint: "arrow.\(key.written)", at: range)
    }

    /// Reads what a name means of each of some things, and says what was found, by which of them, in their order: a step's reads
    /// together, in the order the first of each is come by, so what a formula reads, and the first trouble it comes to, are the same
    /// each time.
    func read(_ meanings: [Meant], found: (Int, Found) -> Void) throws(FormulaHalt) {
        var slots = Gathered<String>(most: meanings.count), lists = Gathered<FormulaList>(most: meanings.count), titled: [ShapeID] = []
        for meant in meanings {
            guard case .resolved(let resolution, let shape) = meant else { continue }
            switch resolution {
            case .value(let slot): slots.add(shape, to: slot)
            case .row(let row): lists.add(shape, to: .row(row))
            case .along(let slot, let arrow): slots.add(arrow, to: slot)
            case .arrow, .both: break
            case .list(let list): lists.add(shape, to: list)
            case .title: titled.append(shape)
            case .color: slots.add(shape, to: FormulaNames.colorSlot)
            }
        }
        for group in slots.groups { try prefetchValues(in: group.key, of: group.shapes) }
        for group in lists.groups { try prefetchItems(group.key, of: group.shapes) }
        try prefetchTitles(titled)

        func tell(_ place: Int, _ value: FormulaValue) {
            switch value {
            case .blank: break
            case .list(let values): for value in values { tell(place, value) }
            case .shape(let shape): found(place, .shape(shape, via: nil))
            default: found(place, .value(value))
            }
        }
        for (place, meant) in meanings.enumerated() {
            switch meant {
            case .nothing: break
            case .members(let values): for value in values { found(place, .value(value)) }
            case .resolved(let resolution, let shape):
                switch resolution {
                case .value(let slot): tell(place, try value(in: slot, of: shape))
                case .along(let slot, let arrow): tell(place, try value(in: slot, of: arrow))
                case .row(let row): for item in try items(.row(row), of: shape) { found(place, .shape(item.shape, via: item.via)) }
                case .list(let list): for item in try items(list, of: shape) { found(place, .shape(item.shape, via: item.via)) }
                case .arrow(let arrow): found(place, .shape(arrow, via: nil))
                case .both: break
                case .title: if let title = try title(of: shape) { found(place, .value(.text(title))) }
                case .color: tell(place, try value(in: FormulaNames.colorSlot, of: shape))
                }
            }
        }
    }

    /// A value as the items it holds: a list is its values, a blank none.
    static func flatten(_ value: FormulaValue) -> [FormulaValue] {
        switch value {
        case .blank: []
        case .list(let items): items.flatMap(flatten)
        default: [value]
        }
    }
}
