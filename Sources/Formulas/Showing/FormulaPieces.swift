import Canvas

/// A part of a formula as it is written out for somebody to read. What it reads stands out (`orders.total`), and what is between is
/// quiet: its functions, signs and numbers.
public struct FormulaPiece: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        /// Of something the formula reads, which is all of this range: what a working tells of (`FormulaWorking.read(at:)`).
        case reference(Range<Int>)
        /// Words in quotes, by themselves.
        case words
        case quiet
    }

    public let text: String
    /// In characters of the formula.
    public let range: Range<Int>
    public let part: Part
    /// Whether what is wrong with the formula is here.
    public let isWrong: Bool

    /// The pieces of a formula, which together are all of its text. One that doesn't read is told as far as it does: while it is
    /// typed, and where it was left half written.
    public static func of(_ text: String, problem: FormulaProblem? = nil) -> [FormulaPiece] {
        let characters = Array(text)
        guard !characters.isEmpty else { return [] }
        var reader = FormulaReader(text)
        _ = try? reader.readTokens()
        var parts = [Part](repeating: .quiet, count: characters.count)
        for token in reader.tokens {
            if case .text = token.kind { for index in token.range.clamped(to: characters.indices) { parts[index] = .words } }
        }
        for range in references(of: text, reader.tokens) {
            for index in range.clamped(to: characters.indices) { parts[index] = .reference(range) }
        }
        let wrong = problem?.range?.clamped(to: characters.indices) ?? 0..<0
        var pieces: [FormulaPiece] = [], start = 0
        for index in 1...characters.count where index == characters.count || parts[index] != parts[start] || wrong.contains(index) != wrong.contains(start) {
            pieces.append(FormulaPiece(text: String(characters[start..<index]), range: start..<index, part: parts[start], isWrong: wrong.contains(start)))
            start = index
        }
        return pieces
    }

    /// What the formula reads, by range: from its tree, else, where it has none yet, each name and query in its tokens with the steps
    /// after it.
    private static func references(of text: String, _ tokens: [FormulaToken]) -> [Range<Int>] {
        if let tree = try? FormulaTree(reading: text) {
            return tree.references.compactMap { reference in
                if case .name(let name) = reference.node.content, FormulaWords.plain(name) == FormulaWord.today.rawValue { return nil }
                return reference.range
            }
        }
        var ranges: [Range<Int>] = [], index = 0
        while index < tokens.count {
            guard isName(at: index, of: tokens) else { index += 1; continue }
            let start = index
            while index + 1 < tokens.count, isName(at: index + 1, of: tokens) || (tokens[index + 1].isOp(".") && !tokens[index].isOp(".")) { index += 1 }
            ranges.append(tokens[start].range.lowerBound..<tokens[index].range.upperBound)
            index += 1
        }
        return ranges
    }

    /// Whether a token names something that is read: not a function, a word that joins tests, nor one that is a value.
    private static func isName(at index: Int, of tokens: [FormulaToken]) -> Bool {
        if case .query = tokens[index].kind { return true }
        guard let word = tokens[index].lowered, !FormulaWords.joiners.contains(word), !values.contains(word) else { return false }
        return !(index + 1 < tokens.count && tokens[index + 1].isOp("("))
    }

    private static let values: Set = ["yes", "no", "true", "false", "blank", FormulaWord.today.rawValue]
}
