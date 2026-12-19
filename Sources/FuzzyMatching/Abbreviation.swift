extension FuzzyMatcher {
    /// Whether `query` is short for `label`, or for words of it that stand together: one word, its letters the label's in order, the
    /// first of them a word's first, each other one further on in that word or the first of the next ("grcy" and "gl" of "Grocery
    /// List"). It tells letters a person left out from letters that happen to be scattered through a long label, which is all the
    /// subsequence tier asks: for a list with something else to offer for what's typed, when it is nothing's name.
    public static func isAbbreviation(_ query: String, of label: String) -> Bool {
        let query = Query(query), keys = Label(label).keys
        guard query.words.count == 1 else { return false }
        // Where each of the label's words has got to, having taken the letters so far: the earliest place it could have, as what can
        // still be taken from there on is the most.
        let starts = keys.indices.filter { keys[$0] & wordStart != 0 }
        let words = starts.enumerated().map { index, start in start..<(index + 1 < starts.count ? starts[index + 1] : keys.count) }
        var reached: [Int?] = words.map { keys[$0.lowerBound] & scalarBits == query.scalars[0] ? $0.lowerBound : nil }
        for letter in query.scalars.dropFirst() {
            reached = words.indices.map { index in
                let word = words[index]
                if index > 0, reached[index - 1] != nil, keys[word.lowerBound] & scalarBits == letter { return word.lowerBound }
                return reached[index].flatMap { last in (last + 1..<word.upperBound).first { keys[$0] & scalarBits == letter } }
            }
        }
        return reached.contains { $0 != nil }
    }
}
