import Canvas

// Who says something of their own where a giver's formula would have answered: typed a value over it, or has a formula of its own there.

extension FormulaIndex {
    /// The shapes that say something of their own over a giver's formula: typed, or a formula of their own that shows. A look at every
    /// answer of the file, for somebody who asks and never for a frame; nothing where answers are worked out as they are asked for.
    public func shapes(over giver: ShapeID, _ slot: String) -> Set<ShapeID> {
        Set(shown.compactMap { shape, answers in answers.slots[slot]?.covered.contains { $0.source == .giver(giver) } == true ? shape : nil })
    }

    /// Of some shapes, those that say something of their own over a giver's formula: what keeps a count as answers land
    /// (`FormulaAnswersChange.slots`) asks of those alone.
    public func shapes(_ shapes: some Sequence<ShapeID>, over giver: ShapeID, _ slot: String) -> Set<ShapeID> {
        Set(shapes.filter { shown[$0]?.slots[slot]?.covered.contains { $0.source == .giver(giver) } == true })
    }
}
