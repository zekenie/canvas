import Formulas

/// What the function a part was read for says about which of what it read gave the answer.
enum ReachCalls {
    /// Of these only what gave the answer is lit in full, the rest of what was weighed against it steps back.
    static let gives: Set = ["max", "min", "first", "last", "take"]
    /// Of these the answer is how many, or whether, and what is read is the shapes themselves.
    static let counts: Set = ["count", "any", "all", "unique"]

    /// Which of the items one argument read gave what `call` came to: the ones equal to the largest (`max`) or the smallest (`min`) of
    /// everything its arguments read and wrote as numbers or days, none of them where that was another argument's; the first or the
    /// last that isn't blank (`first`, `last`), as many of the first as a number written there says (`take`). An argument that is itself worked out is weighed by what the call came to where the
    /// call is the whole formula (`isWhole`), and is otherwise not known of: what another item beats is out all the same. Nil where
    /// every one counts: another function, a mix of numbers and days, nothing at all.
    static func gave(by call: FormulaNode.Call, argument: Int, items: [FormulaWorking.Item], in working: FormulaWorking, isWhole: Bool) -> Set<Int>? {
        switch call.name {
        case "first", "last":
            guard call.arguments.count == 1 else { return nil }
            let kept = items.indices.filter { !items[$0].value.isBlank }
            return (call.name == "first" ? kept.first : kept.last).map { [$0] }
        case "take":
            guard argument == 0, case .constant(.number(let count)) = call.arguments[1].content else { return nil }
            let kept = items.indices.filter { !items[$0].value.isBlank }
            return Set(kept.prefix(Int(max(0, min(Double(kept.count), count)))))
        case "max", "min":
            var candidates: [FormulaValue] = []
            for (index, node) in call.arguments.enumerated() {
                if index == argument {
                    candidates += items.map(\.value)
                } else if let read = working.read(at: node.range) {
                    candidates += read.items.map(\.value)
                } else if case .constant(let value) = node.content {
                    candidates.append(value)
                } else if isWhole, case .value(let value) = working.outcome {
                    candidates.append(value)
                }
            }
            guard let extreme = extreme(of: candidates, largest: call.name == "max") else { return nil }
            return Set(items.indices.filter { items[$0].value == extreme })
        default:
            return nil
        }
    }

    /// The largest or the smallest of numbers or of days, nil for none and for a mix.
    private static func extreme(of values: [FormulaValue], largest: Bool) -> FormulaValue? {
        let numbers = values.compactMap { value -> Double? in if case .number(let number) = value { number } else { nil } }
        let days = values.compactMap { value -> FormulaDay? in if case .day(let day) = value { day } else { nil } }
        let blanks = values.filter(\.isBlank).count
        guard numbers.count + days.count + blanks == values.count, numbers.isEmpty || days.isEmpty else { return nil }
        if !numbers.isEmpty { return (largest ? numbers.max() : numbers.min()).map(FormulaValue.number) }
        return (largest ? days.max() : days.min()).map(FormulaValue.day)
    }
}
