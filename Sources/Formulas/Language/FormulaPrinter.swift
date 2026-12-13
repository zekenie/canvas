import Foundation

// A tree written out in one way, whatever it was written like: names as their row spells them, text in single quotes, a day as
// the calendar writes it, brackets only where the order of working needs them. Reading what it wrote gives the same tree.

enum FormulaPrinter {
    static func text(of node: FormulaNode) -> String { printed(node, atLeast: 1) }

    // How tightly each part binds, as the reader's precedence has it.
    private static func level(_ node: FormulaNode) -> Int {
        switch node.content {
        case .binary(let op, _, _): op.level
        case .not: 3
        case .minus: 8
        case .path: 9
        case .constant, .name, .query, .call: 10
        }
    }

    private static func printed(_ node: FormulaNode, atLeast minimum: Int) -> String {
        let text = raw(node)
        return level(node) < minimum ? "(" + text + ")" : text
    }

    private static func raw(_ node: FormulaNode) -> String {
        switch node.content {
        case .constant(let value): return constant(value)
        case .name(let name): return name
        case .query(let query): return "{" + query + "}"
        case .not(let part): return "not " + printed(part, atLeast: 3)
        case .minus(let part): return "-" + printed(part, atLeast: 8)
        case .binary(let op, let left, let right):
            let level = op.level
            // A comparison takes no comparison on either side, and every other operator groups to the left.
            let (leftLevel, rightLevel) = op.isComparison ? (5, 5) : (level, level + 1)
            return printed(left, atLeast: leftLevel) + " " + op.rawValue + " " + printed(right, atLeast: rightLevel)
        case .call(let call):
            return call.name + "(" + call.arguments.map { printed($0, atLeast: 1) }.joined(separator: ", ") + ")"
        case .path(let root, let steps):
            var text = start(root)
            for step in steps {
                switch step.kind {
                case .name(let name): text += "." + stepName(name)
                case .each(let part): text += ".(" + printed(part, atLeast: 1) + ")"
                case .test(let part): text += "[" + printed(part, atLeast: 1) + "]"
                }
            }
            return text
        }
    }

    /// What steps follow. A number or a day written out would run on into a dot after it.
    private static func start(_ root: FormulaNode) -> String {
        if case .constant(let value) = root.content, value.isNumber || value.isDay { return "(" + raw(root) + ")" }
        return printed(root, atLeast: 10)
    }

    /// A value as a formula says it.
    static func constant(_ value: FormulaValue) -> String {
        switch value {
        case .blank: "blank"
        case .yes(let yes): yes ? "yes" : "no"
        case .number(let number): number.writtenOut
        case .day(let day): day.iso
        case .text(let text): quoted(text)
        case .shape, .list, .group: "blank"
        }
    }

    static func quoted(_ text: String) -> String { "'" + inside("'", text) + "'" }

    /// A title as a query writes one: in double quotes.
    static func titled(_ title: String) -> String { "\"" + inside("\"", title) + "\"" }

    /// Words as they stand inside quotes that begin so, with what would end them, and a backslash, after one.
    static func inside(_ quote: Character, _ text: String) -> String {
        let ends: [Character] = quote == "“" ? ["”", "\""] : quote == "‘" ? ["’", "'"] : [quote]
        var result = ""
        for character in text {
            if character == "\\" || ends.contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// A name after a dot as it is read bare, or in quotes where bare it would read as something else.
    private static func stepName(_ name: String) -> String {
        FormulaSpelling.isBare(name) ? name : quoted(name)
    }
}

enum FormulaSpelling {
    /// Whether a name is read as itself when written as it is: words of letters, digits and underscores, the first a letter or an
    /// underscore, one space between them, none of them `and`, `or` or `not`.
    static func isBare(_ name: String) -> Bool {
        let words = name.split(separator: " ", omittingEmptySubsequences: false)
        guard !words.isEmpty else { return false }
        for word in words {
            guard let first = word.first, first.isLetter || first == "_",
                  word.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
                  !FormulaWords.joiners.contains(word.lowercased()) else { return false }
        }
        return true
    }

    /// A name as a formula says it: as its row spells it, run together where one of its words means something else, and in quotes
    /// where even that wouldn't be read. Nil where there is no way to say it as a bare name.
    static func bare(_ name: String) -> String? {
        let meant: Set<String> = ["and", "or", "not", "yes", "no", "true", "false", "blank", FormulaWord.me.rawValue, FormulaWord.today.rawValue]
        func clear(_ candidate: String) -> Bool {
            isBare(candidate) && !candidate.split(separator: " ").contains { meant.contains($0.lowercased()) }
        }
        if clear(name) { return name }
        var run = "", upper = false
        for character in name {
            if character.isLetter || character.isNumber {
                run.append(upper ? Character(character.uppercased()) : character)
                upper = false
            } else {
                upper = !run.isEmpty
            }
        }
        return clear(run) ? run : nil
    }
}

extension Double {
    /// As digits and one point, never in an exponent, so it reads back as the number it is.
    var writtenOut: String {
        if self == rounded(), abs(self) < 9_007_199_254_740_992 { return String(Int64(self)) }
        let text = "\(self)", parts = text.split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return text }
        // The point moved by the exponent, over as many zeros as it takes.
        let sign = self < 0 ? "-" : "", figures = parts[0].filter(\.isNumber)
        let digits = figures.hasSuffix("0") ? String(figures.dropLast()) : figures
        if exponent < 0 { return sign + "0." + String(repeating: "0", count: -exponent - 1) + digits }
        if digits.count <= exponent + 1 { return sign + digits + String(repeating: "0", count: exponent + 1 - digits.count) }
        return sign + digits.prefix(exponent + 1) + "." + digits.dropFirst(exponent + 1)
    }
}
