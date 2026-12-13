import Canvas

// What is said when a formula can't be worked out: what a name is not, shapes where a number goes, a choice that is none. Each
// says what is wrong, and what was probably meant.

extension FormulaRun {
    /// What a shape's values and rows are called, for what a message offers.
    private func names(of subject: FormulaSubject) -> [String] {
        var result = subject.names.values.map(\.label)
        result += subject.own.map(FormulaLookup.worded)
        result += subject.names.rows.map(\.label)
        return result
    }

    /// A name that says nothing of a shape the formula reads it off (not the formula's own), written at `place`: of several kinds of
    /// shape, none of them has it.
    func lacks(_ entry: Entry, _ key: NameKey, range: Range<Int>, frame: Frame, at place: FormulaNameUse.Place) throws(FormulaHalt) -> FormulaHalt {
        guard case .shape(let shape) = entry.value else {
            return halt("\(entry.value.quoted()) has no “\(key.written)”.", at: range)
        }
        let all = frame.among.compactMap { $0.value.shapeID }
        try prefetchSubjects(all + [shape])
        func kind(_ shape: ShapeID) throws(FormulaHalt) -> FormulaNames? {
            if let far = frame.far, far.names.count == 1 { return far.names[0] }
            return try subject(shape)?.names
        }
        let here = try kind(shape)
        var mixed = false
        for other in all where try kind(other) != here { mixed = true; break }
        let who: String
        if all.count > 1, here?.title == nil || mixed {
            who = "None of them"
        } else if let title = here?.title {
            who = FormulaWords.article(of: title)
        } else {
            who = try title(of: shape) ?? "This shape"
        }
        let isNone = who == "None of them"
        var hint: String?
        if place == .item, let me, me != shape, try answers(Entry(.shape(me), shape: me), key) {
            hint = Self.mine(key.written)
        } else {
            var candidates: [String] = []
            for other in all.isEmpty ? [shape] : all {
                guard let subject = try subject(other) else { continue }
                for name in names(of: subject) where !candidates.contains(name) { candidates.append(name) }
            }
            hint = FormulaSuggestion.meant(by: key.written, among: candidates, at: place)
        }
        return halt("\(who) has \(isNone ? FormulaWords.article(before: key.written) : "no") “\(key.written)”.", hint: hint, at: range, wanting: .name)
    }

    /// A name read off an item, as it is written to be read off the formula's own shape.
    static func mine(_ name: String) -> String { "me." + FormulaText.saying(name, afterDot: true) }

    /// A name that says nothing of the formula's own shape, written at `place`. A shape of that title is what was meant, where one is
    /// called so and can stand there.
    func nothingCalled(_ key: NameKey, range: Range<Int>, at place: FormulaNameUse.Place) throws(FormulaHalt) -> FormulaHalt {
        if place != .step, let shape = try world.shape(writtenAs: key.written) { return halt("Nothing is called “\(key.written)”.", hint: shape, at: range, wanting: .name) }
        var candidates: [String] = []
        if let me, let subject = try subject(me) { candidates = names(of: subject) }
        return halt("Nothing is called “\(key.written)”.", hint: FormulaSuggestion.meant(by: key.written, among: candidates, at: place), at: range, wanting: .name)
    }

    /// A name read where the formula is for no shape.
    func readFromShape(_ key: NameKey, range: Range<Int>) throws(FormulaHalt) -> FormulaHalt {
        let isWord = key.word != nil && key.word != .today
        var isKnown = isWord
        if !isKnown { isKnown = try isValueSomewhere(key.written) }
        if !isKnown { isKnown = try isRowSomewhere(key.written) }
        if isKnown {
            return .problem(FormulaProblem(.slip, short: "doesn’t read", message: "“\(key.written)” is read from a shape.", range: range,
                                           advice: "put a query before the formula, to say which shapes"))
        }
        return halt("Nothing is called “\(key.written)”.", hint: FormulaSuggestion.nearest(to: key.written, among: FormulaWord.offered), at: range)
    }

    // MARK: Shapes where a number goes

    /// Shapes are never numbers: a shape has values, each with a name. Handed shapes where a number or a day goes, a formula asks which
    /// and offers the values that are one.
    func which(_ shapes: [Entry], _ node: FormulaNode, wanting wanted: FormulaWanted = .number) throws(FormulaHalt) -> FormulaHalt {
        let said = written(node.range), names = shapes.isEmpty ? try likely(node, wanted) : try values(of: shapes, wanted)
        var isOne = shapes.count == 1 && !FormulaWord.several.contains(where: { $0.rawValue == FormulaWords.plain(said) })
        if isOne { isOne = !(try isMany(node)) }
        return .problem(wanted.slip(said, isOne: isOne, of: names, at: node.range))
    }

    /// The names that say a value of the kind wanted on these shapes, the one most of them have first.
    func values(of entries: [Entry], _ wanted: FormulaWanted) throws(FormulaHalt) -> [String] {
        let shapes = entries.compactMap { $0.value.shapeID }
        try prefetchSubjects(shapes)
        var counts: [String: Int] = [:], order: [String] = []
        func count(_ label: String) {
            if counts[label] == nil { order.append(label) }
            counts[label, default: 0] += 1
        }
        for shape in shapes {
            guard let subject = try subject(shape) else { continue }
            for value in subject.names.values {
                if value.kind == .any ? wanted.takes(world.glance(at: value.key, of: shape)) : value.kind == wanted.kind { count(value.label) }
            }
            for name in subject.own where wanted.takes(world.glance(at: name, of: shape)) { count(FormulaLookup.worded(name)) }
        }
        let ranked = order.enumerated().sorted { a, b in
            let (x, y) = (counts[a.element] ?? 0, counts[b.element] ?? 0)
            return x != y ? x > y : a.offset < b.offset
        }
        return ranked.map(\.element)
    }

    /// What a part would find, where it finds nothing: the values of what a row leads to; where nothing says what that is, the numbers
    /// the file has.
    private func likely(_ node: FormulaNode, _ wanted: FormulaWanted) throws(FormulaHalt) -> [String] {
        guard let me, let subject = try subject(me) else { return [] }
        let own = KnownNames(names: [subject.names], isWhole: true)
        let type = try typer.type(node, item: own, shape: own)
        if case .shapes(let known) = type, known.names.isEmpty { return wanted == .number ? world.numberNames() : [] }
        return type.labels(wanted)
    }

    /// Whether what was written can only ever be shapes, so it is a slip where a number goes even while there are none.
    func isShapely(_ node: FormulaNode) throws(FormulaHalt) -> Bool {
        var last: FormulaNode?, name: String?
        if case .path(let root, let steps) = node.content {
            if let step = steps.last(where: { if case .test = $0.kind { false } else { true } }) {
                if case .name(let written) = step.kind { name = written } else { return false }
            } else {
                last = root
            }
        } else {
            last = node
        }
        if let last {
            switch last.content {
            case .query: return true
            case .name(let written): name = written
            default: return false
            }
        }
        guard let name else { return false }
        if try isValueSomewhere(name) { return false }
        if let word = FormulaWord(rawValue: FormulaWords.plain(name)), FormulaWord.shapes.contains(word) { return true }
        return try isRowSomewhere(name)
    }

    /// Whether what was written can find several, however many it found this time.
    private func isMany(_ node: FormulaNode) throws(FormulaHalt) -> Bool {
        var name: String?
        switch node.content {
        case .name(let written): name = written
        case .path(_, let steps):
            if let step = steps.last(where: { if case .name = $0.kind { true } else { false } }), case .name(let written) = step.kind { name = written }
        case .query(let text):
            if !FormulaNode.isTitle(query: text) { return true }
        default: break
        }
        if let name, try isRowSomewhere(name) { return true }
        return false
    }

    // MARK: Choices

    /// A choice is written in quotes, and is one the field has: `region = East` says what was meant and `region = "Wset"` what the
    /// field never is.
    func checkChoice(_ left: FormulaNode, _ right: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) {
        func mayBeWritten(_ node: FormulaNode) -> Bool {
            switch node.content {
            case .name, .constant(.text): true
            default: false
            }
        }
        guard mayBeWritten(left) || mayBeWritten(right) else { return }
        // Of every kind of shape among the items: what is no choice of one may be another's.
        var kinds: [FormulaNames] = [], seen: Set<ObjectIdentifier> = []
        let items = frames.compactMap(\.item)
        for item in items {
            guard let shape = item.value.shapeID, let subject = try subject(shape) else { return }
            if seen.insert(ObjectIdentifier(subject.names)).inserted { kinds.append(subject.names) }
        }
        let item = KnownNames(names: kinds, isWhole: true)
        var shape = item
        if let me, let subject = try subject(me) { shape = KnownNames(names: [subject.names], isWhole: true) }
        for (side, other) in [(left, right), (right, left)] where mayBeWritten(other) {
            guard case .value(.choice(let choices), let label?) = try typer.type(side, item: item, shape: shape) else { continue }
            let problem = try typer.choiceSlip(other, written: written(other.range), choices: choices, label: label) { key throws(FormulaHalt) in
                for item in items where try self.answers(item, key) { return true }
                return false
            }
            guard let problem else { continue }
            // One that has a value of its own so called may say anything.
            if case .name(let name) = side.content {
                let key = key(name)
                for item in items {
                    if let shape = item.value.shapeID, let subject = try subject(shape), let value = key.value(in: subject), value.kind == nil { return }
                }
            }
            throw .problem(problem)
        }
    }
}
