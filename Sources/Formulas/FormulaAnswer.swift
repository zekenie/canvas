import Canvas

/// Whose formula it is.
public enum FormulaSource: Hashable, Sendable {
    /// The shape's own.
    case own
    /// A giver's (a type's), for every shape it gives names to.
    case giver(ShapeID)
}

/// What a formula came to on one shape.
public struct FormulaAnswer: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case value(FormulaValue)
        case problem(FormulaProblem)
    }

    public let outcome: Outcome
    public let source: FormulaSource
    /// Where the answer is nothing for want of anything in a row it reads, the first such row, as it is called: `orders`.
    public let emptyRow: String?

    public init(_ outcome: Outcome, source: FormulaSource, emptyRow: String? = nil) {
        self.outcome = outcome
        self.source = source
        self.emptyRow = emptyRow
    }

    /// Nil for a problem; `.blank` for an answer that is nothing.
    public var value: FormulaValue? {
        if case .value(let value) = outcome { value } else { nil }
    }

    public var problem: FormulaProblem? {
        if case .problem(let problem) = outcome { problem } else { nil }
    }

    /// What is shown for an answer that is nothing: why, where a row it reads is empty (`no orders`), else `–`. A row called by how
    /// it leads somewhere (`placed by`) makes no such words.
    public var nothing: String {
        guard let emptyRow, let last = emptyRow.lowercased().split(separator: " ").last, !Self.leads.contains(String(last)) else { return FormulaValue.blank.shown() }
        return "no \(emptyRow)"
    }

    private static let leads: Set = ["about", "after", "as", "at", "before", "by", "for", "from", "in", "into", "of", "on", "over", "through", "to", "under", "via", "with"]
}

/// What moved in one landing of answers: the slots whose answers, or problems, are not what they were, by shape (a shape that has
/// gone is never among them), and whether nothing is being worked out any more.
public struct FormulaAnswersChange: Sendable {
    public let slots: [ShapeID: Set<String>]
    public let isSettled: Bool

    public init(slots: [ShapeID: Set<String>], isSettled: Bool) {
        self.slots = slots
        self.isSettled = isSettled
    }
}
