import Canvas

// Which value of a shape a name in a formula stands for, for whoever tells what a formula read.

extension FormulaNames {
    /// What a shape's title is as a slot.
    public static let titleSlot = "$title"
    /// What a shape's color is as a slot, whoever gave it.
    public static let colorSlot = "$color"

    /// The slot a name stands for on shapes that answer to `names` and hold `typedKeys` besides (what is typed on them, and what
    /// a formula of their own gives), as a formula whose names are read in `order` reads it: a value the givers define, else one of the
    /// shape's own, however it is written (`averageOrder` is `average order`); else, where no row is called so, what every shape has,
    /// its `title` and its `color`. Nil for a name that is no value of theirs: a row, `inside`, a name nothing is called.
    public static func slot(of name: String, in names: FormulaNames?, typedKeys: [String] = [], order: FormulaText.NameOrder = .keysFirst) -> String? {
        let key = NameKey(written: name, plain: FormulaWords.plain(name), bound: nil, order: order)
        if let names, let value = FormulaLookup.value(named: key, in: names) { return value.slot }
        if let value = FormulaLookup.value(named: key, ofItsOwn: typedKeys) { return value.slot }
        if let names, FormulaLookup.row(named: key, in: names) != nil { return nil }
        return switch key.word {
        case .title?: titleSlot
        case .color?: colorSlot
        default: nil
        }
    }
}

extension FormulaProblem {
    /// What to offer after the message, as an agent is told it: `did you mean orders?`, or what to do about it. Nil for neither.
    public var offer: String? { hint.map { "did you mean \($0)?" } ?? advice }
}
