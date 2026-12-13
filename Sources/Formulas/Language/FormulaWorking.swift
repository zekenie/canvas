import Canvas

// What a formula read to come to its answer, by part: the shapes it took a value of, the ones a test turned away, the ones with
// nothing to give, and the arrows that led to them. It is what resting on an answer shows, and what `canvas calculate --why` says.

public struct FormulaWorking: Hashable, Sendable {
    /// A value read, the shape it is of, and the arrow that led to it.
    public struct Item: Hashable, Sendable {
        public let value: FormulaValue
        /// The shape: the value itself for a shape, the shape a value was read off for any other; nil for what is of none.
        public let shape: ShapeID?
        public let via: ShapeID?
    }

    /// A shape a test turned away, and the test.
    public struct TurnedAway: Hashable, Sendable {
        public let item: Item
        /// The test, the part between the brackets.
        public let test: Range<Int>
    }

    /// A shape that had nothing to give by a name: no value of that name, a blank, or words where numbers go.
    public struct Without: Hashable, Sendable {
        public let shape: ShapeID?
        public let via: ShapeID?
        /// The name, and where in the formula it stands; empty and nil where it was left out as words among numbers.
        public let name: String
        public let step: Range<Int>?
        public let value: FormulaValue?
    }

    /// What one part of the formula read: a name, a query in braces, or either with steps.
    public struct Read: Hashable, Sendable {
        public let range: Range<Int>
        /// The name it starts from, where it starts from one.
        public let name: String?
        /// How many steps follow it.
        public let steps: Int
        /// What came of it, in the order of its shapes.
        public let items: [Item]
        public let turnedAway: [TurnedAway]
        public let without: [Without]
        /// The arrows that led to what was read or left out, each once.
        public let arrows: [ShapeID]
    }

    /// A stretch of the formula as written, or what a part that read comes to there.
    public struct Piece: Hashable, Sendable {
        public let text: String
        /// The part whose values this stands in for.
        public let reference: Range<Int>?
    }

    /// Each part that read, in the order it was read.
    public let reads: [Read]
    public let outcome: FormulaAnswer.Outcome

    /// What the part at this range read.
    public func read(at range: Range<Int>) -> Read? {
        reads.first { $0.range == range }
    }

    /// The working of a formula, told by the text it was written from (read as `tree`): where each part stands there, and by the
    /// names that has.
    func back(by rewriting: FormulaRewriting, in tree: FormulaTree, coming outcome: FormulaAnswer.Outcome) -> FormulaWorking {
        let references = Dictionary(tree.references.map { ($0.range, $0.node) }, uniquingKeysWith: { first, _ in first })
        let names = Dictionary(tree.names.map { ($0.range, $0.name) }, uniquingKeysWith: { first, _ in first })
        return FormulaWorking(reads: reads.map { read in
            let range = rewriting.back(read.range), start = references[range]?.start
            return Read(range: range, name: start == nil ? read.name : start?.name, steps: start?.steps ?? read.steps, items: read.items,
                        turnedAway: read.turnedAway.map { TurnedAway(item: $0.item, test: rewriting.back($0.test)) },
                        without: read.without.map { without in
                            let step = without.step.map(rewriting.back)
                            return Without(shape: without.shape, via: without.via, name: step.flatMap { names[$0] } ?? without.name, step: step, value: without.value)
                        }, arrows: read.arrows)
        }, outcome: outcome)
    }

    /// The formula with what each part read in its place: `avg(orders.total)` is `avg(32, 65)`. A part that read nothing shows `–`,
    /// or nothing where it is an argument of a function; more than `limit` values are cut to that many and a count.
    ///
    /// - Parameters:
    ///   - today: a day of this year is written without it.
    ///   - title: what a shape is called.
    public func inPlace(of tree: FormulaTree, today: FormulaDay, limit: Int = 4, title: (ShapeID) -> String?) -> [Piece] {
        let characters = Array(tree.text)
        var pieces: [Piece] = [], position = 0
        for reference in tree.references {
            guard let read = read(at: reference.range) else { continue }
            if reference.range.lowerBound > position {
                pieces.append(Piece(text: String(characters[position..<reference.range.lowerBound]), reference: nil))
            }
            let values = read.items.map { item -> String in
                switch item.value {
                case .shape(let shape): title(shape) ?? "–"
                case .text(let text): "“\(text)”"
                default: item.value.shown(today: today)
                }
            }
            let shown = values.count > limit + 1 ? Array(values.prefix(limit)) + ["… \(values.count - limit) more"] : values
            let text = shown.isEmpty ? (reference.argumentOf != nil ? "" : "–") : shown.joined(separator: ", ")
            pieces.append(Piece(text: text, reference: reference.range))
            position = reference.range.upperBound
        }
        if position < characters.count { pieces.append(Piece(text: String(characters[position...]), reference: nil)) }
        return pieces.contains { $0.reference != nil } ? pieces : []
    }
}
