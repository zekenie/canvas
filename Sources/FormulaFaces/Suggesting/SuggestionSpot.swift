import Foundation

// Where the caret stands in a formula as it is typed, and so what can be offered there: a name, a word of a query in braces, the title of
// a type or a shape in a quote in braces, or nothing (inside a string). Read from the text alone, which need not read yet.

/// What kind of title stands after a quote in braces.
enum QueryTitles: Equatable {
    /// After `:is-a(`: a type's.
    case types
    /// Any other: a shape's.
    case shapes
}

enum SuggestionSpot: Equatable {
    /// Inside a string that is no query's: what is typed of it, and the quote that opens it.
    case quoted(word: String, quote: Character)
    /// In braces: a word of the query language (the word being typed, with its colon), or, after a quote, a title.
    case query(word: String, titles: QueryTitles?, quote: Character?)
    /// Where a name goes.
    case name(NameSpot)
}

/// What stands before a name, which it is read off: a query in braces, or nothing, then names with dots between them.
struct NamePath: Equatable {
    /// The query it starts from, without its braces; nil for the shape itself, or in a test the thing tested.
    var query: String?
    /// The names, one for each step, without the tests in them: `orders[paid].` is `["orders"]`.
    var steps: [String] = []
    /// As it is typed, up to and with its last dot.
    var text = ""

    var isEmpty: Bool { query == nil && steps.isEmpty }
}

/// A place where a name can go.
struct NameSpot: Equatable {
    /// The words that may begin a name, after any `and`, `or` or `not`, which a name can be of several of.
    var run: String
    /// The quote that opens it, for one begun in quotes after a dot (`me.'2026`).
    var quote: Character?
    /// What it is read off.
    var path = NamePath()
    /// What the tests in brackets it stands in are of, the outermost first: `orders[` is of `orders`.
    var tested: [NamePath] = []

    /// In a test in brackets, where a name is that of the thing tested; not after `me`, which is the shape itself anywhere.
    var isInner: Bool { !tested.isEmpty && path.steps.first?.lowercased() != "me" }
    /// Nothing before it: a name of the shape itself, or of the thing tested.
    var isRoot: Bool { path.isEmpty }
}

enum SuggestionReading {
    // MARK: What is read

    /// A formula up to the caret, in the pieces a place in it is told by.
    private struct Pieces {
        enum Kind: Equatable { case word, quoted, braces, dot, open, close, other }
        struct Piece {
            let kind: Kind
            let range: Range<Int>
        }

        let characters: [Character]
        var all: [Piece] = []
        /// Where the string or the braces the text ends in begin.
        var openQuote: Int?
        var openBraces: Int?

        init(_ characters: [Character]) {
            self.characters = characters
            var at = 0
            func isPart(_ index: Int) -> Bool { index < characters.count && (characters[index].isLetter || characters[index].isNumber || characters[index] == "_") }
            while at < characters.count {
                let character = characters[at], from = at
                at += 1
                var kind = Kind.other
                switch character {
                case _ where character.isWhitespace: continue
                case "'", "\"":
                    guard let end = SuggestionReading.end(ofStringAt: from, in: characters) else {
                        openQuote = from
                        return
                    }
                    (kind, at) = (.quoted, end)
                case "{":
                    guard let end = SuggestionReading.end(ofBracesAt: from, in: characters) else {
                        openBraces = from
                        return
                    }
                    (kind, at) = (.braces, end)
                case ".": kind = .dot
                case "(", "[": kind = .open
                case ")", "]": kind = .close
                default:
                    // Digits run on into letters, and are no name.
                    guard isPart(from) else { break }
                    kind = character.isNumber ? .other : .word
                    while isPart(at) { at += 1 }
                }
                all.append(Piece(kind: kind, range: from..<at))
            }
        }

        func text(_ range: Range<Int>) -> String { String(characters[range]) }

        func isJoiner(_ index: Int) -> Bool { all[index].kind == .word && ["and", "or", "not"].contains(text(all[index].range).lowercased()) }

        /// The first word of the name whose last is at `index`.
        func start(ofNameEndingAt index: Int) -> Int {
            var start = index
            while start > 0, all[start - 1].kind == .word, !isJoiner(start - 1) { start -= 1 }
            return start
        }

        /// Where the bracket closed at `index` opens.
        func opening(of index: Int) -> Int? {
            var depth = 0
            for at in stride(from: index, through: 0, by: -1) {
                if all[at].kind == .close { depth += 1 } else if all[at].kind == .open { depth -= 1 }
                if depth == 0 { return at }
            }
            return nil
        }

        /// The path that ends before `end`, its last step whole: the names, strings after a dot and braces that dots join, tests left out.
        func path(before end: Int) -> NamePath? {
            var path = NamePath(), at = end - 1, first = end
            while at >= 0 {
                if all[at].kind == .close, characters[all[at].range.lowerBound] == "]" {
                    guard let open = opening(of: at) else { return nil }
                    at = open - 1
                    continue
                }
                guard all[at].kind == .word && !isJoiner(at) || all[at].kind == .quoted || all[at].kind == .braces else { return nil }
                let start = all[at].kind == .word ? start(ofNameEndingAt: at) : at, range = all[start].range.lowerBound..<all[at].range.upperBound
                first = start
                if all[at].kind == .braces {
                    path.query = text(range.lowerBound + 1..<range.upperBound - 1)
                    break
                }
                path.steps.insert(all[at].kind == .quoted ? SuggestionReading.said(inString: text(range)) : text(range), at: 0)
                guard start > 0, all[start - 1].kind == .dot else {
                    // A string that stands after no dot is words, and no name.
                    if all[at].kind == .quoted { return nil }
                    break
                }
                at = start - 2
            }
            guard first < end else { return nil }
            path.text = text(all[first].range.lowerBound..<all[end - 1].range.upperBound)
            return path
        }

        /// What a name that begins at `end` is read off, and the tests it stands in. Nil after a dot that stands after no name.
        func spot(of run: String, before end: Int) -> NameSpot? {
            var spot = NameSpot(run: run)
            if end > 0, all[end - 1].kind == .dot {
                guard var path = path(before: end - 1) else { return nil }
                path.text += "."
                spot.path = path
            }
            var closed = 0
            for at in stride(from: end - 1, through: 0, by: -1) {
                if all[at].kind == .close { closed += 1 } else if all[at].kind == .open {
                    if closed > 0 { closed -= 1 } else if characters[all[at].range.lowerBound] == "[", let path = path(before: at) { spot.tested.insert(path, at: 0) }
                }
            }
            return spot
        }
    }

    /// Where a caret (in characters) stands in a text.
    static func spot(in text: String, caret: Int) -> SuggestionSpot {
        let characters = Array(text), upto = Array(characters[..<min(max(0, caret), characters.count)]), pieces = Pieces(upto)
        if let open = pieces.openBraces {
            let said = Array(upto[(open + 1)...])
            if let quote = unclosed(said) {
                let before = String(said[..<quote]), call = before.lastIndex(of: "(").map { before[..<$0] }
                return .query(word: String(said[(quote + 1)...]), titles: call?.hasSuffix(":is-a") == true ? .types : .shapes, quote: said[quote])
            }
            var start = said.count
            while start > 0, said[start - 1].isLetter || said[start - 1].isNumber || "_-".contains(said[start - 1]) { start -= 1 }
            if start > 0, said[start - 1] == ":" { start -= 1 }
            return .query(word: String(said[start...]), titles: nil, quote: nil)
        }
        if let open = pieces.openQuote {
            let word = String(upto[(open + 1)...])
            guard pieces.all.last?.kind == .dot, var spot = pieces.spot(of: word, before: pieces.all.count) else { return .quoted(word: word, quote: upto[open]) }
            spot.quote = upto[open]
            return .name(spot)
        }
        // The words that end at the caret are the name being typed.
        guard let last = pieces.all.indices.last, pieces.all[last].kind == .word, !pieces.isJoiner(last) || pieces.all[last].range.upperBound == upto.count else {
            return .name(pieces.spot(of: "", before: pieces.all.count) ?? NameSpot(run: ""))
        }
        let start = pieces.start(ofNameEndingAt: last)
        return .name(pieces.spot(of: String(upto[pieces.all[start].range.lowerBound...]), before: start) ?? NameSpot(run: ""))
    }

    /// Where the string that opens at `start` ends, after its quote; nil for one left open.
    private static func end(ofStringAt start: Int, in characters: [Character]) -> Int? {
        var at = start + 1
        while at < characters.count {
            if characters[at] == "\\" { at += 1 } else if characters[at] == characters[start] { return at + 1 }
            at += 1
        }
        return nil
    }

    /// Where the braces that open at `start` end, after the one that closes them; nil for ones left open.
    private static func end(ofBracesAt start: Int, in characters: [Character]) -> Int? {
        var at = start, depth = 0
        while at < characters.count {
            switch characters[at] {
            case "'", "\"":
                guard let end = end(ofStringAt: at, in: characters) else { return nil }
                at = end
                continue
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { return at + 1 }
            default: break
            }
            at += 1
        }
        return nil
    }

    /// What a string in its quotes says.
    private static func said(inString text: String) -> String {
        var said = "", isEscaped = false
        for character in text.dropFirst().dropLast() {
            if character == "\\", !isEscaped { isEscaped = true } else {
                said.append(character)
                isEscaped = false
            }
        }
        return said
    }

    /// A path of names as it is typed: `orders[paid].lines`. Nil for what is none.
    static func path(of text: String) -> NamePath? {
        let pieces = Pieces(Array(text))
        return pieces.path(before: pieces.all.count)
    }

    /// The function whose brackets a place stands in, the innermost; nil in none's.
    static func call(in text: String, around caret: Int) -> String? {
        let pieces = Pieces(Array(text.prefix(caret)))
        var open: [String] = []
        for (at, piece) in pieces.all.enumerated() {
            if piece.kind == .close { _ = open.popLast() } else if piece.kind == .open {
                let isCall = pieces.characters[piece.range.lowerBound] == "(" && at > 0 && pieces.all[at - 1].kind == .word
                open.append(isCall ? pieces.text(pieces.all[at - 1].range).lowercased() : "")
            }
        }
        return open.last.flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: What a word is put in place of

    /// Where a name being typed ends, for the one called `label` to take its place: at the end of the word the caret is in, or of the words
    /// after it that are still the label's.
    static func end(ofName typed: String, in characters: [Character], from caret: Int, as label: String) -> Int {
        func isPart(_ index: Int) -> Bool { index < characters.count && (characters[index].isLetter || characters[index].isNumber || characters[index] == "_") }
        var end = caret
        if caret > 0, isPart(caret - 1) { while isPart(end) { end += 1 } }
        let wanted = plain(label)
        var next = end
        while true {
            while next < characters.count, characters[next].isWhitespace { next += 1 }
            guard next > end, isPart(next) else { return end }
            while isPart(next) { next += 1 }
            guard wanted.hasPrefix(plain(typed + String(characters[caret..<next]))) else { return end }
            end = next
        }
    }

    /// Where what is being typed in quotes ends, for another to take its place: after the quote that closes it, else at the caret.
    static func end(ofQuoted quote: Character, in characters: [Character], from caret: Int) -> Int {
        for at in caret..<characters.count {
            if characters[at] == quote { return at + 1 }
            if "{}()[]\"'".contains(characters[at]) { break }
        }
        return caret
    }

    /// A text as it stands between two quotes.
    static func escaped(_ text: String, in quote: Character) -> String {
        text.reduce(into: "") { result, character in
            if character == quote || character == "\\" { result.append("\\") }
            result.append(character)
        }
    }

    /// A title as a query in braces says it, in double quotes.
    static func title(_ title: String) -> String { "\"" + escaped(title, in: "\"") + "\"" }

    /// Where a string is left open, as an index into the characters; nil where none is.
    static func unclosed(_ characters: [Character]) -> Int? {
        var at = 0
        while at < characters.count {
            if characters[at] == "\"" || characters[at] == "'" {
                guard let end = end(ofStringAt: at, in: characters) else { return at }
                at = end
            } else {
                at += 1
            }
        }
        return nil
    }

    // MARK: Closing

    /// A formula somebody stopped typing, with the quotes and brackets left open closed, as a spreadsheet closes them.
    static func closed(_ text: String) -> String {
        let characters = Array(text)
        var open: [Character] = [], at = 0, closed = text
        while at < characters.count {
            let character = characters[at]
            if character == "\"" || character == "'" {
                guard let end = end(ofStringAt: at, in: characters) else {
                    closed.append(character)
                    break
                }
                at = end
                continue
            }
            if let close = ["(": ")", "[": "]", "{": "}"][character] as Character? { open.append(close) } else if ")]}".contains(character) { _ = open.popLast() }
            at += 1
        }
        if at == characters.count { while closed.last?.isWhitespace == true { closed.removeLast() } }
        return closed + String(open.reversed())
    }

    // MARK: Braces

    /// The parts of a text that are a query in braces, as the characters between them: an open one runs to the end.
    static func queries(in text: String) -> [Range<Int>] {
        let pieces = Pieces(Array(text))
        return pieces.all.filter { $0.kind == .braces }.map { $0.range.lowerBound + 1..<$0.range.upperBound - 1 }
            + (pieces.openBraces.map { [$0 + 1..<pieces.characters.count] } ?? [])
    }

    // MARK: Words

    /// The name being typed: of the words of a run, the most of them that begin the name of one of `candidates`, else the last.
    static func word(in run: String, among candidates: [String]) -> String {
        let words = words(ofRun: run), plains = candidates.map(plain)
        for start in words.indices {
            let candidate = words[start...].joined(), typed = plain(candidate)
            if !typed.isEmpty, plains.contains(where: { $0.hasPrefix(typed) }) { return candidate }
        }
        return words.last ?? ""
    }

    /// The words of a run, each with the spaces after it.
    static func words(ofRun run: String) -> [String] {
        var words: [String] = [], current = ""
        for character in run {
            if !current.isEmpty, !character.isWhitespace, current.last?.isWhitespace == true {
                words.append(current)
                current = ""
            }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// A name by its letters and digits alone, in lower case.
    static func plain(_ name: String) -> String { String(name.lowercased().filter { $0.isLetter || $0.isNumber }) }

    // MARK: Where a name would be written

    /// The part of the text a name written by pointing at the board takes the place of: the word being typed where it is the slip, or
    /// where the caret is after a sign that wants one.
    static func hole(in text: String, caret: Int, slip: Range<Int>?, isWords: Bool) -> Range<Int>? {
        let characters = Array(text), caret = min(max(0, caret), characters.count)
        func isPart(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
        var start = caret
        while start > 0, isPart(characters[start - 1]) { start -= 1 }
        let lead = Pieces(Array(characters[..<start]))
        guard lead.openQuote == nil, lead.openBraces == nil else { return nil }
        if start < caret {
            let isWhole = caret == characters.count || !isPart(characters[caret])
            return isWhole && (isWords || slip.map { $0.lowerBound <= start && $0.upperBound >= start } == true) ? start..<caret : nil
        }
        guard let last = lead.all.indices.last else { return caret..<caret }
        let wantsName = lead.isJoiner(last) || "(,+-*/<>=&[".contains(characters[lead.all[last].range.upperBound - 1])
        return wantsName ? caret..<caret : nil
    }

    /// Whether the text is words and nothing of a formula: letters, numbers, spaces and a few marks of speech.
    static func isWords(_ text: String) -> Bool {
        text.contains(where: \.isLetter) && text.allSatisfy { $0.isLetter || $0.isNumber || $0.isWhitespace || "’',?!".contains($0) }
    }

    /// The words of a text, in lower case, with `’s` left off.
    static func words(in text: String) -> [String] {
        var out: [String] = [], current = ""
        let lower = text.lowercased().replacingOccurrences(of: "’s", with: "").replacingOccurrences(of: "'s", with: "")
        for character in lower {
            if character.isLetter || character.isNumber { current.append(character) } else if !current.isEmpty { out.append(current); current = "" }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
