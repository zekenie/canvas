import Canvas

// Reading a formula's text: its tokens, then its tree. Precedence, loosest first: `or`, `and`, `not`, a comparison, `&`, `+ -`,
// `* /`, a minus sign, then what follows a dot or stands in square brackets. A name may be written with spaces, as its row
// spells it (`placed by`), so a name goes on over the names that follow it.

/// What every shape answers to, and what the formula's own shape and the day are called: words of the language, read before any
/// name a shape's rows don't have.
enum FormulaWord: String, CaseIterable {
    case inside, parent, incoming, outgoing, title, color, from, to, arrow, me, today

    /// What every shape answers to, whatever its values are called.
    static let answered: [FormulaWord] = [.inside, .parent, .incoming, .outgoing, .title, .color, .from, .to, .arrow]
    /// What a message offers where a name was mistyped.
    static let offered: [String] = ([.inside, .parent, .incoming, .outgoing, .title, .color, .today, .me] as [FormulaWord]).map(\.rawValue)
    /// What can only be shapes.
    static let shapes: Set<FormulaWord> = [.inside, .incoming, .outgoing, .parent, .me]
    /// What is read as shapes in a way that several of them come at once.
    static let several: Set<FormulaWord> = [.inside, .incoming, .outgoing]
    /// What shapes lead to without a row.
    static let lists: Set<FormulaWord> = [.inside, .parent, .incoming, .outgoing, .from, .to]
}

/// The words of the language that no name is: they stand for a value, a test or a part of the shape itself.
enum FormulaWords {
    /// Join tests: never part of a name.
    static let joiners: Set<String> = ["and", "or", "not"]

    /// What one of a type's shapes is called in a sentence: `An Order`, `A Customer`.
    static func article(of title: String) -> String { "A" + article(before: title).dropFirst() + " " + title }

    /// `an` before a vowel, else `a`.
    static func article(before word: String) -> String { word.first.map { "aeiou".contains($0.lowercased()) } == true ? "an" : "a" }

    /// A name by its letters and digits alone, in lower case: how names are matched when they aren't the same as written.
    static func plain(_ name: String) -> String {
        var result = ""
        for character in name.lowercased() where character.isLetter || character.isNumber { result.append(character) }
        return result
    }
}

struct FormulaToken {
    enum Kind {
        case number(Double)
        case text(String)
        case day(FormulaDay)
        case query(String)
        case name(String)
        case op(String)
        case end
    }

    let kind: Kind
    let range: Range<Int>

    var lowered: String? {
        if case .name(let name) = kind { name.lowercased() } else { nil }
    }

    func isOp(_ symbols: String...) -> Bool {
        if case .op(let symbol) = kind { symbols.contains(symbol) } else { false }
    }

    var isEnd: Bool {
        if case .end = kind { true } else { false }
    }
}

struct FormulaReader {
    private let characters: [Character]
    private let shift: Int
    /// Those before the one that doesn't read, of a text that doesn't.
    private(set) var tokens: [FormulaToken] = []
    private var position = 0
    private var nesting = 0

    init(_ text: String) {
        characters = Array(text)
        var start = 0
        while start < characters.count, characters[start].isWhitespace { start += 1 }
        if start < characters.count, characters[start] == "=" {
            start += 1
            while start < characters.count, characters[start].isWhitespace { start += 1 }
            shift = start
        } else {
            shift = 0
        }
    }

    // MARK: Problems

    private func slip(_ message: String, _ range: Range<Int>, unfinished: Bool = false) -> FormulaProblem {
        FormulaProblem(unfinished ? .unfinished : .slip, short: "doesn’t read", message: message, range: range)
    }

    private func written(_ range: Range<Int>) -> String { String(characters[range]) }

    // MARK: Tokens

    private mutating func lex() throws(FormulaProblem) {
        guard characters.count <= FormulaTree.maxLength else {
            throw slip("A formula is at most \(FormulaTree.maxLength) characters.", FormulaTree.maxLength..<characters.count)
        }
        let count = characters.count
        var index = shift
        func character(_ at: Int) -> Character? { at < count ? characters[at] : nil }
        while index < count {
            let c = characters[index], from = index
            if c.isWhitespace { index += 1; continue }
            if isWrittenDay(at: index) {
                index += 10
                let word = written(from..<index)
                guard let day = FormulaDay(iso: word) else { throw slip("“\(word)” isn’t a date.", from..<index) }
                tokens.append(FormulaToken(kind: .day(day), range: from..<index))
                continue
            }
            if c.isASCIIDigit || (c == "." && (character(index + 1)?.isASCIIDigit ?? false)) {
                while index < count, characters[index].isASCIIDigit || characters[index] == "." { index += 1 }
                let word = written(from..<index)
                guard let number = Self.number(word) else {
                    throw slip("“\(word)” isn’t a number.", from..<index)
                }
                if character(index) == "%" {
                    index += 1
                    tokens.append(FormulaToken(kind: .number(number / 100), range: from..<index))
                } else {
                    tokens.append(FormulaToken(kind: .number(number), range: from..<index))
                }
                continue
            }
            if c == "\"" || c == "'" || c == "“" || c == "‘" {
                let end: Character = c == "“" ? "”" : c == "‘" ? "’" : c
                index += 1
                let begin = index
                while index < count, characters[index] != end, !(c == "“" && characters[index] == "\""), !(c == "‘" && characters[index] == "'") {
                    index += characters[index] == "\\" && index + 1 < count ? 2 : 1
                }
                guard index < count else { throw slip("A quote isn’t closed.", from..<count, unfinished: true) }
                tokens.append(FormulaToken(kind: .text(Self.unescaped(characters[begin..<index])), range: from..<(index + 1)))
                index += 1
                continue
            }
            if c == "{" {
                var quote: Character?
                index += 1
                let begin = index
                while index < count, quote != nil || characters[index] != "}" {
                    if let open = quote {
                        if characters[index] == "\\" { index += 1 } else if characters[index] == open { quote = nil }
                    } else if characters[index] == "\"" || characters[index] == "'" {
                        quote = characters[index]
                    }
                    index += 1
                }
                guard index < count else { throw slip("A { isn’t closed.", from..<count, unfinished: true) }
                let query = String(characters[begin..<index]).trimmingWhitespace()
                index += 1
                tokens.append(FormulaToken(kind: .query(query), range: from..<index))
                continue
            }
            if c.isLetter || c == "_" {
                while index < count, characters[index].isLetter || characters[index].isNumber || characters[index] == "_" { index += 1 }
                tokens.append(FormulaToken(kind: .name(written(from..<index)), range: from..<index))
                continue
            }
            if let next = character(index + 1), let symbol = Self.twoCharacterOperators["\(c)\(next)"] {
                index += 2
                tokens.append(FormulaToken(kind: .op(symbol), range: from..<index))
                continue
            }
            if let symbol = Self.operators[c] {
                index += 1
                tokens.append(FormulaToken(kind: .op(symbol), range: from..<index))
                continue
            }
            throw slip("“\(c)” has no meaning in a formula.", from..<(index + 1))
        }
        tokens.append(FormulaToken(kind: .end, range: count..<count))
    }

    private static let twoCharacterOperators: [String: String] = ["<=": "<=", ">=": ">=", "!=": "!=", "<>": "!=", "==": "="]
    private static let operators: [Character: String] = [
        "+": "+", "-": "-", "*": "*", "/": "/", "&": "&", "=": "=", "<": "<", ">": ">", "(": "(", ")": ")", "[": "[", "]": "]", ",": ",", ".": ".",
        "≠": "!=", "≤": "<=", "≥": ">=", "×": "*", "÷": "/", "−": "-",
    ]

    /// Four digits, a dash, two, a dash, two, and no digit after them: a day, whether or not a calendar has it (`2026-02-30`).
    private func isWrittenDay(at index: Int) -> Bool {
        guard index + 10 <= characters.count else { return false }
        let slice = characters[index..<(index + 10)]
        guard slice.enumerated().allSatisfy({ $0.offset == 4 || $0.offset == 7 ? $0.element == "-" : $0.element.isASCIIDigit }) else { return false }
        return index + 10 == characters.count || !characters[index + 10].isASCIIDigit
    }

    /// Digits with at most one point, and a digit on one side of it; nil for any other.
    private static func number(_ word: String) -> Double? {
        let parts = word.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }) else { return nil }
        let whole = parts[0], fraction = parts.count == 2 ? parts[1] : ""
        guard let value = Double((whole.isEmpty ? "0" : String(whole)) + (fraction.isEmpty ? "" : "." + fraction)), value.isFinite else { return nil }
        return value
    }

    /// Inside quotes a quote is written `\"`, a backslash `\\`.
    private static func unescaped(_ characters: ArraySlice<Character>) -> String {
        var result = "", index = characters.startIndex
        while index < characters.endIndex {
            let c = characters[index]
            if c == "\\", index + 1 < characters.endIndex, ["\"", "'", "”", "’", "\\"].contains(characters[index + 1]) {
                result.append(characters[index + 1])
                index += 2
            } else {
                result.append(c)
                index += 1
            }
        }
        return result
    }

    // MARK: The tree

    private var current: FormulaToken { tokens[position] }

    private mutating func advance() -> FormulaToken {
        let token = tokens[position]
        if position < tokens.count - 1 { position += 1 }
        return token
    }

    private func bad(_ token: FormulaToken, _ message: String? = nil) -> FormulaProblem {
        let before = token.isEnd && tokens.count >= 2 ? tokens[tokens.count - 2] : nil
        let at = before ?? token
        let range = at.range.lowerBound..<max(at.range.upperBound, at.range.lowerBound + 1)
        let text: String
        if let message {
            text = message
        } else if let before {
            text = "Something is missing after \(written(before.range))"
        } else if token.isEnd {
            text = "Nothing to work out yet."
        } else {
            text = "“\(written(token.range))” is out of place."
        }
        return slip(text, range, unfinished: token.isEnd)
    }

    private mutating func want(_ symbol: String) throws(FormulaProblem) -> FormulaToken {
        guard current.isOp(symbol) else { throw bad(current, current.isEnd ? "A \(symbol) is missing." : nil) }
        return advance()
    }

    /// A formula nested past `maxDepth` is refused before the stack can run out.
    private mutating func enter(_ range: Range<Int>) throws(FormulaProblem) {
        nesting += 1
        guard nesting <= FormulaTree.maxDepth else {
            throw slip("This is nested too deeply to read.", range)
        }
    }

    private func made(_ range: Range<Int>, _ content: FormulaNode.Content) throws(FormulaProblem) -> FormulaNode {
        let node = FormulaNode(range, content)
        guard node.depth <= FormulaTree.maxDepth else { throw slip("This is nested too deeply to read.", range) }
        return node
    }

    /// Reads the text into its tokens, which nothing nests in, and says how deep its tree may go.
    mutating func readTokens() throws(FormulaProblem) -> Int {
        try lex()
        let deepening = tokens.count { token in
            if case .op(let symbol) = token.kind { ![")", "]", ",", "."].contains(symbol) } else { ["not", "and", "or"].contains(token.lowered) }
        }
        return min(FormulaTree.maxDepth, deepening) + 1
    }

    /// The tree of the tokens read.
    mutating func readTree() throws(FormulaProblem) -> FormulaNode {
        guard !current.isEnd else { throw bad(current, "Nothing to work out yet.") }
        let tree = try or()
        guard current.isEnd else { throw bad(current) }
        return tree
    }

    private mutating func or() throws(FormulaProblem) -> FormulaNode {
        try enter(current.range)
        defer { nesting -= 1 }
        var left = try and()
        while current.lowered == "or" {
            _ = advance()
            let right = try and()
            left = try made(left.range.lowerBound..<right.range.upperBound, .binary(.or, left, right))
        }
        return left
    }

    private mutating func and() throws(FormulaProblem) -> FormulaNode {
        var left = try not()
        while current.lowered == "and" {
            _ = advance()
            let right = try not()
            left = try made(left.range.lowerBound..<right.range.upperBound, .binary(.and, left, right))
        }
        return left
    }

    private mutating func not() throws(FormulaProblem) -> FormulaNode {
        guard current.lowered == "not" else { return try compare() }
        try enter(current.range)
        defer { nesting -= 1 }
        let word = advance()
        let operand = try not()
        return try made(word.range.lowerBound..<operand.range.upperBound, .not(operand))
    }

    private static let comparisons: [String: FormulaOperator] = ["=": .equal, "!=": .notEqual, "<": .less, "<=": .lessOrEqual, ">": .greater, ">=": .greaterOrEqual]

    private mutating func compare() throws(FormulaProblem) -> FormulaNode {
        let left = try joined()
        if case .op(let symbol) = current.kind, let op = Self.comparisons[symbol] {
            _ = advance()
            let right = try joined()
            return try made(left.range.lowerBound..<right.range.upperBound, .binary(op, left, right))
        }
        return left
    }

    private mutating func joined() throws(FormulaProblem) -> FormulaNode {
        var left = try sum()
        while current.isOp("&") {
            _ = advance()
            let right = try sum()
            left = try made(left.range.lowerBound..<right.range.upperBound, .binary(.join, left, right))
        }
        return left
    }

    private mutating func sum() throws(FormulaProblem) -> FormulaNode {
        var left = try product()
        while current.isOp("+", "-") {
            let op: FormulaOperator = advance().isOp("+") ? .add : .subtract
            let right = try product()
            left = try made(left.range.lowerBound..<right.range.upperBound, .binary(op, left, right))
        }
        return left
    }

    private mutating func product() throws(FormulaProblem) -> FormulaNode {
        var left = try unary()
        while current.isOp("*", "/") {
            let op: FormulaOperator = advance().isOp("*") ? .multiply : .divide
            let right = try unary()
            left = try made(left.range.lowerBound..<right.range.upperBound, .binary(op, left, right))
        }
        return left
    }

    private mutating func unary() throws(FormulaProblem) -> FormulaNode {
        guard current.isOp("-") else { return try path() }
        try enter(current.range)
        defer { nesting -= 1 }
        let sign = advance()
        let operand = try unary()
        return try made(sign.range.lowerBound..<operand.range.upperBound, .minus(operand))
    }

    private mutating func path() throws(FormulaProblem) -> FormulaNode {
        let root = try primary()
        var steps: [FormulaNode.Step] = []
        while true {
            if current.isOp(".") {
                let dot = advance()
                if current.isOp("(") {
                    _ = advance()
                    let each = try or()
                    let end = try want(")")
                    steps.append(FormulaNode.Step(dot.range.lowerBound..<end.range.upperBound, .each(each)))
                    continue
                }
                let token = advance()
                let name: String, end: Int
                switch token.kind {
                case .name:
                    let spelled = spelledName(from: token)
                    name = spelled.name
                    end = spelled.end
                case .text(let text):
                    name = text
                    end = token.range.upperBound
                default:
                    throw bad(token, token.isEnd ? "A name is missing after the dot." : nil)
                }
                steps.append(FormulaNode.Step(token.range.lowerBound..<end, .name(name)))
            } else if current.isOp("[") {
                let bracket = advance()
                let test = try or()
                let end = try want("]")
                steps.append(FormulaNode.Step(bracket.range.lowerBound..<end.range.upperBound, .test(test)))
            } else {
                break
            }
        }
        guard let last = steps.last else { return root }
        return try made(root.range.lowerBound..<last.range.upperBound, .path(root, steps))
    }

    /// A name goes on over the names that follow it, as its row spells it: `placed by`, `average order`. Not over `and`, `or`,
    /// `not`, and not over a name that calls a function.
    private mutating func spelledName(from first: FormulaToken) -> (name: String, end: Int) {
        var end = first.range.upperBound
        while let word = current.lowered, !FormulaWords.joiners.contains(word),
              !(position + 1 < tokens.count && tokens[position + 1].isOp("(")) {
            end = advance().range.upperBound
        }
        var name = "", spaced = false
        for character in characters[first.range.lowerBound..<end] {
            if character.isWhitespace {
                spaced = true
            } else {
                if spaced { name.append(" ") }
                spaced = false
                name.append(character)
            }
        }
        return (name, end)
    }

    private mutating func primary() throws(FormulaProblem) -> FormulaNode {
        let token = advance()
        switch token.kind {
        case .number(let value):
            return try made(token.range, .constant(.number(value)))
        case .text(let text):
            return try made(token.range, .constant(.text(text)))
        case .day(let day):
            return try made(token.range, .constant(.day(day)))
        case .query(let query):
            return try made(token.range, .query(query))
        case .op("("):
            let inner = try or()
            let end = try want(")")
            return try made(token.range.lowerBound..<end.range.upperBound, inner.content)
        case .name(let written):
            let word = written.lowercased()
            guard !FormulaWords.joiners.contains(word) else { throw bad(token) }
            if current.isOp("(") {
                _ = advance()
                var arguments: [FormulaNode] = []
                if !current.isOp(")") {
                    arguments.append(try or())
                    while current.isOp(",") {
                        _ = advance()
                        arguments.append(try or())
                    }
                }
                let end = try want(")")
                let range = token.range.lowerBound..<end.range.upperBound
                if word == FormulaWord.today.rawValue, arguments.isEmpty { return try made(range, .name(written)) }
                return try made(range, .call(FormulaNode.Call(name: word, nameRange: token.range, arguments: arguments)))
            }
            if let next = current.lowered, !FormulaWords.joiners.contains(next) {
                let spelled = spelledName(from: token)
                if spelled.end > token.range.upperBound { return try made(token.range.lowerBound..<spelled.end, .name(spelled.name)) }
            }
            switch word {
            case "yes", "true": return try made(token.range, .constant(.yes(true)))
            case "no", "false": return try made(token.range, .constant(.yes(false)))
            case "blank": return try made(token.range, .constant(.blank))
            default: return try made(token.range, .name(written))
            }
        default:
            throw bad(token)
        }
    }
}

extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}

extension String {
    func trimmingWhitespace() -> String {
        var characters = Substring(self)
        while let first = characters.first, first.isWhitespace { characters.removeFirst() }
        while let last = characters.last, last.isWhitespace { characters.removeLast() }
        return String(characters)
    }
}
