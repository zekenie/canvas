import Canvas
import Foundation

// The rule grammar: a rule of a table as SQL writes it among its columns, `unique (job_id, number)`, `check (total >= 0)`,
// `exclude using gist (room with =, during with &&)`, `unique (a, b) where deleted_at is null`. Pure: one scan says what each word
// of a rule is (SQL's own, a function, a type, a name), and everything else reads that: the one way a rule is written
// (`written`), the columns it names (`columns`), a column's new name in it (`renaming`), the marks a rule says that columns have
// of their own (`mark`), and what's said of it without its values (`summary`). A typed line, a pasted one, `canvas draw`'s
// `columns:` and a paste of SQL all write a rule through it, so a rule written twice is one rule.

/// The rule grammar's reader and printer.
public enum RuleGrammar {
    /// The rules a table keeps.
    public enum Kind: Hashable, Sendable {
        case unique, check, exclude
        /// Kept as a rule only while it names a column the table hasn't; else its columns are marked (`mark`).
        case primaryKey
    }

    /// What a rule says that its columns say themselves: `unique (email)` is the column's own `unique`, `primary key (a, b)` each
    /// one's `pk`.
    public enum Mark: Equatable, Sendable {
        case unique(String)
        case primaryKey([String])
    }

    /// The kind of rule a line says; nil for a column's line, and for what a table keeps no rule of (a foreign key is its
    /// arrow, an index no rule).
    public static func kind(of line: String) -> Kind? {
        switch ColumnGrammar.rule(line)?.first {
        case ColumnGrammar.unique: .unique
        case "check": .check
        case "exclude": .exclude
        case ColumnGrammar.primary: .primaryKey
        default: nil
        }
    }

    /// Whether what's typed of a line may be a rule's, before anything tells it from a column called so and its type: a rule's first
    /// word alone (`unique `), `exclude` going on to `using`, and anything after `constraint`.
    public static func isBegun(_ line: String) -> Bool {
        let words = tokens(of: line)
        guard let first = words.first, first.kind == .word else { return false }
        switch first.text.lowercased() {
        case "constraint": return true
        case "exclude": return words.count == 1 || (words.count == 2 && "using".hasPrefix(words[1].text.lowercased()))
        case ColumnGrammar.unique, "check", ColumnGrammar.primary: return words.count == 1
        default: return false
        }
    }

    /// A block's lines, a rule written over several made one: those to the one that closes the bracket its first opened. One no later
    /// line closes, before another rule's, is a rule alone, so a bracket left out takes no column after it.
    public static func joined(_ lines: [String]) -> [String] {
        var joined: [String] = [], index = 0
        while index < lines.count {
            let end = closingLine(of: index, in: lines) ?? index
            joined.append(([lines[index]] + lines[(index + 1)..<(end + 1)].map { $0.trimmingCharacters(in: .whitespaces) }).joined(separator: " "))
            index = end + 1
        }
        return joined
    }

    /// The line after `start`, a rule's, that closes the bracket it leaves open; nil where it leaves none or none does.
    private static func closingLine(of start: Int, in lines: [String]) -> Int? {
        guard kind(of: lines[start]) != nil else { return nil }
        // The quote a line leaves open, which the next goes on in.
        var depth = 0, quote = ""
        for index in start..<lines.count {
            if index > start, quote.isEmpty, kind(of: lines[index]) != nil { return nil }
            let tokens = tokens(of: quote + lines[index])
            depth += tokens.reduce(0) { $0 + ($1.kind == .open ? 1 : $1.kind == .close ? -1 : 0) }
            quote = tokens.last.map { $0.isOpen ? String($0.text.prefix($0.text.first?.isLetter == true ? 2 : 1)) : "" } ?? ""
            if depth <= 0, quote.isEmpty { return index == start ? nil : index }
        }
        return nil
    }

    /// The rule a line says, written the one way a rule is kept: its constraint's name left out, SQL's words in lower case, one
    /// space where there's any and after a comma, none inside a bracket's ends, a name in quotes only where it needs them, a check
    /// in one pair of brackets (pg_dump writes two), and a quote, a bracket or a list left open finished. Names are as typed, and so are the
    /// words nothing here reads. Nil for a line that says no rule a table keeps. Written again, it's the same.
    public static func written(_ line: String) -> String? {
        guard kind(of: line) != nil else { return nil }
        var tokens = tokens(of: line)
        if tokens.first?.isWord("constraint") == true { tokens.removeFirst(min(2, tokens.count)) }
        while let last = tokens.last, last.kind == .comma || last.text == ";" { tokens.removeLast() }
        balance(&tokens)
        unwrap(&tokens)
        let roles = roles(of: tokens)
        var text = ""
        for (index, token) in tokens.enumerated() {
            if index > 0, isSpaced(token, after: tokens[index - 1], role: roles[index - 1]) { text += " " }
            text += spelled(token, role: roles[index])
        }
        return text
    }

    /// The columns a rule names, of those a table has, each once, in the order it names them.
    public static func columns(in text: String, among columns: [String]) -> [String] {
        var named: [String] = []
        for name in names(in: text) {
            if let column = column(name, among: columns), !named.contains(column) { named.append(column) }
        }
        return named
    }

    /// A rule with each name that is a column's written as the column is, in any case it was typed in: `check (STATUS <> '')` of a
    /// table with a `status`.
    public static func spelled(_ text: String, as columns: [String]) -> String {
        replacing(in: text) { token in column(token, among: columns) }
    }

    /// A rule with the column `name` called `new` wherever it names it.
    public static func renaming(_ name: String, to new: String, in text: String) -> String {
        replacing(in: text) { token in column(token, among: [name]).map { _ in new } }
    }

    /// The mark a rule is instead, where its words are only `unique (a)` or `primary key (a, b)` and the table has each column they
    /// name; nil where it says more or names one that isn't there.
    public static func mark(in text: String, among columns: [String]) -> Mark? {
        let tokens = tokens(of: text)
        let head: Int
        switch kind(of: text) {
        case .unique: head = 1
        case .primaryKey: head = 2
        default: return nil
        }
        // Its words are the keyword's and one list of plain names.
        guard tokens.count > head + 2, tokens[head].kind == .open, tokens.last?.kind == .close else { return nil }
        var named: [String] = []
        for (offset, token) in tokens[(head + 1)..<(tokens.count - 1)].enumerated() {
            if offset % 2 == 1 {
                guard token.kind == .comma else { return nil }
            } else {
                guard token.isName, let column = column(token, among: columns) else { return nil }
                if !named.contains(column) { named.append(column) }
            }
        }
        guard !named.isEmpty else { return nil }
        if head == 2 { return .primaryKey(named) }
        return named.count == 1 ? .unique(named[0]) : nil
    }

    /// Whether a rule's words are only what its columns say themselves (`mark(in:among:)`), in a table that has those it names.
    static func isMark(_ text: String) -> Bool { mark(in: text, among: tokens(of: text).filter(\.isName).map(\.text)) != nil }

    /// What's said of a rule where the values in it are never told: its kind and the columns it names, `check (status, shipped_at)`.
    public static func summary(of text: String, among columns: [String]) -> String {
        let named = Self.columns(in: text, among: columns)
        let word = switch kind(of: text) {
        case .unique: ColumnGrammar.unique
        case .exclude: "exclude"
        case .primaryKey: "\(ColumnGrammar.primary) \(ColumnGrammar.key)"
        case .check, nil: "check"
        }
        return named.isEmpty ? word : "\(word) (\(named.map(written(column:)).joined(separator: ", ")))"
    }

    /// A column's name as a rule writes it: in quotes where it wouldn't read as one name there.
    public static func written(column name: String) -> String { isPlain(name) ? name : ColumnGrammar.quoted(name) }

    /// The column a check lists the values of and says nothing else of, in small letters (`listed`); nil for any other rule.
    static func listedColumn(in text: String) -> String? { listed(in: text)?.column }

    /// The column a check lists the values of and says nothing else of, in small letters, and the values, in order, out of their quotes:
    /// `check (status in ('pending', 'paid'))`, an array's `check (tags <@ array['new', 'sale'])`, and either as a dump of Postgres writes
    /// it, `check (status = any (array['pending'::text, 'paid'::text]))`. Nil for any other rule.
    public static func listed(in text: String) -> (column: String, values: [String])? {
        let tokens = tokens(of: text)
        guard tokens.count > 5, tokens[0].isWord("check"), tokens[1].kind == .open else { return nil }
        // A column cast may be in brackets of its own: `(status)::text`.
        let inBrackets = tokens[2].kind == .open && tokens[4].kind == .close
        guard tokens[inBrackets ? 3 : 2].isName else { return nil }
        let name = tokens[inBrackets ? 3 : 2].name.lowercased()
        var at = inBrackets ? 5 : 3
        if tokens[at].text == "::" { at = endOfCast(at, in: tokens) }
        /// Whether the tokens from `at` are these, small letters for a word.
        func follows(_ words: [String]) -> Bool {
            tokens.count > at + words.count && zip(tokens[at...], words).allSatisfy { $0.0.text.lowercased() == $0.1 }
        }
        guard let start = [["in", "("], ["<@", "array", "["], ["=", "any", "(", "array", "["], ["=", "any", "(", "(", "array", "["]].first(where: follows) else { return nil }
        at += start.count
        var values: [String] = []
        while at < tokens.count {
            let token = tokens[at]
            switch token.kind {
            case .string, .number: values.append(literal(token))
            case .comma, .close: break
            case .symbol where token.text.hasSuffix("::") && ["", "]"].contains(token.text.dropLast(2)):
                at = endOfCast(at, in: tokens)
                continue
            case .symbol where ["]", "[]"].contains(token.text): break
            default: return nil
            }
            at += 1
        }
        return (name, values)
    }

    /// Where a cast that starts at `at` (`::character varying(20)`) ends.
    private static func endOfCast(_ at: Int, in tokens: [Token]) -> Int {
        var end = at + 1
        while end < tokens.count, tokens[end].isName { end += 1 }
        if end < tokens.count, tokens[end].kind == .open, let close = closing(end, in: tokens) { end = close + 1 }
        return end
    }

    /// The value a column's default says, as a rule lists it: `pending` of `'pending'::text`; as it's written where it's no string.
    static func value(in text: String) -> String {
        tokens(of: text).first.flatMap { $0.kind == .string ? literal($0) : nil } ?? text
    }

    /// What a string or a number says: out of its quotes, a doubled one a quote.
    private static func literal(_ token: Token) -> String {
        guard token.kind == .string, let open = token.text.firstIndex(of: "'") else { return token.text }
        let inner = token.text[token.text.index(after: open)...]
        return (token.isOpen ? inner : inner.dropLast()).replacingOccurrences(of: "''", with: "'")
    }

    /// `written` joined onto `held` by what each says: one a table has keeps its id and its words, a new one goes after the nearest
    /// written before it, else before the first held one written after it, else last; one `written` leaves out stays. But a column has
    /// one list of values: a check that lists them anew (`listedColumn`) takes the place of the one the table had, under its id.
    public static func merge(_ written: [TableRule], onto held: [TableRule], after: String? = nil, later: [String] = []) -> [TableRule] {
        var merged = held
        var previous = after.map(folded)
        let stated = Set((written.map(\.text) + later).map(folded))
        for (index, rule) in written.enumerated() {
            let said = folded(rule.text)
            defer { previous = said }
            guard !merged.contains(where: { folded($0.text) == said }) else { continue }
            if let column = listedColumn(in: rule.text),
               let old = merged.firstIndex(where: { listedColumn(in: $0.text) == column && !stated.contains(folded($0.text)) }) {
                merged[old].text = rule.text
                continue
            }
            merged.insert(rule, at: Rows.after(previous, before: (written[(index + 1)...].map(\.text) + later).map(folded), in: merged.map { folded($0.text) }))
        }
        return merged
    }

    /// What tells a rule from the others of its table, so a line of a diff finds the one it's about: what it says, and, for a check that
    /// lists a column's values, that column, which has one such list.
    static func name(of text: String) -> String { listedColumn(in: text).map { "values of \($0)" } ?? folded(text) }

    /// A rule as two that say the same compare: its names in one case, since a name outside quotes is a column's in any.
    static func folded(_ text: String) -> String {
        tokens(of: text).map { ($0.isSpaced ? " " : "") + ($0.kind == .word ? $0.text.lowercased() : $0.text) }.joined()
    }

    // MARK: Writing

    /// Whether a space comes before `token`: where one was typed, but always after a comma and between one of SQL's words and the
    /// bracket after it (`unique (a)`, `in ('a')`; `lower(email)` is a call), and never just inside a bracket or before a comma.
    private static func isSpaced(_ token: Token, after last: Token, role: Role) -> Bool {
        if last.kind == .open || token.kind == .close || token.kind == .comma { return false }
        if last.kind == .comma || (token.kind == .open && role == .keyword) { return true }
        return token.isSpaced
    }

    /// A token as a rule writes it: SQL's words in lower case, and a function or a type typed all in capitals too; a name as typed,
    /// out of its quotes where it needs none; a quote left open closed.
    private static func spelled(_ token: Token, role: Role) -> String {
        switch (token.kind, role) {
        case (.word, .keyword): token.text.lowercased()
        case (.word, .type): token.text == token.text.uppercased() ? token.text.lowercased() : token.text
        case (.quoted, .name): written(column: token.name)
        case (.quoted, _): ColumnGrammar.quoted(token.name)
        case (.string, _): token.isOpen ? token.text + "'" : token.text
        default: token.text
        }
    }

    /// Closes the brackets left open, and drops a bracket that closes nothing and a comma nothing follows (`unique (a, `).
    private static func balance(_ tokens: inout [Token]) {
        var balanced: [Token] = [], depth = 0
        for token in tokens + [Token](repeating: Token(kind: .close, text: ")"), count: tokens.count { $0.kind == .open }) {
            if token.kind == .open { depth += 1 }
            if token.kind == .close {
                guard depth > 0 else { continue }
                depth -= 1
                while balanced.last?.kind == .comma { balanced.removeLast() }
            }
            balanced.append(token)
        }
        tokens = balanced
    }

    /// Takes off the second pair of brackets round a check's condition and round a `where`'s, as pg_dump writes them
    /// (`CHECK ((total >= 0))`).
    private static func unwrap(_ tokens: inout [Token]) {
        var index = 0
        while index + 1 < tokens.count {
            defer { index += 1 }
            guard tokens[index].isWord("check") || tokens[index].isWord("where"), tokens[index + 1].kind == .open else { continue }
            while let close = closing(index + 1, in: tokens), tokens[index + 2].kind == .open, closing(index + 2, in: tokens) == close - 1 {
                tokens.remove(at: close - 1)
                tokens.remove(at: index + 2)
            }
        }
    }

    /// Where the bracket opened at `open` closes.
    private static func closing(_ open: Int, in tokens: [Token]) -> Int? {
        var depth = 0
        for index in open..<tokens.count {
            if tokens[index].kind == .open { depth += 1 }
            if tokens[index].kind == .close {
                depth -= 1
                if depth == 0 { return index }
            }
        }
        return nil
    }

    // MARK: Names

    /// The names in a rule, what may be a column, in order.
    static func names(in text: String) -> [Token] {
        let tokens = tokens(of: text)
        return zip(tokens, roles(of: tokens)).filter { $0.1 == .name }.map(\.0)
    }

    /// Where a column's name is being typed in a rule's line, its caret at `caret` (UTF-16): the name there, or the empty place
    /// after a bracket or a comma. Nil outside the rule's brackets and its `where`, and in anything that isn't a name.
    public static func slot(in line: String, at caret: Int) -> NSRange? {
        let tokens = tokens(of: line), roles = roles(of: tokens)
        let before = tokens.prefix { $0.range.location < caret }
        guard let last = before.last else { return nil }
        let depth = before.reduce(0) { $0 + ($1.kind == .open ? 1 : $1.kind == .close ? -1 : 0) }
        guard depth > 0 || before.contains(where: { $0.isWord("where") }) else { return nil }
        if NSMaxRange(last.range) >= caret, last.isName {
            // A quoted name that's closed ends at its quote: the caret after it is past it.
            if last.kind == .quoted, !last.isOpen, NSMaxRange(last.range) == caret { return nil }
            return roles[before.count - 1] == .name ? last.range : nil
        }
        guard last.kind == .open || last.kind == .comma else { return nil }
        return NSRange(location: caret, length: 0)
    }

    /// The column a name is, of those a table has: one in quotes as it's written, another in any case, the one written as it is
    /// first.
    private static func column(_ token: Token, among columns: [String]) -> String? {
        if columns.contains(token.name) { return token.name }
        guard token.kind == .word else { return nil }
        return columns.first { $0.caseInsensitiveCompare(token.name) == .orderedSame }
    }

    /// `text` with the names `change` gives another written so; as it was where it gives none.
    private static func replacing(in text: String, _ change: (Token) -> String?) -> String {
        let written = NSMutableString(string: text)
        for name in names(in: text).reversed() {
            if let new = change(name), new != name.name { written.replaceCharacters(in: name.range, with: self.written(column: new)) }
        }
        return written as String
    }

    /// Whether a name reads as one name of a rule without quotes: letters, digits, `_` and `$`, no digit first, and none of SQL's
    /// own words.
    static func isPlain(_ name: String) -> Bool {
        guard let first = name.first, isWordStart(first), name.allSatisfy(isWordPart) else { return false }
        return !keywords.contains(name.lowercased())
    }

    // MARK: Roles

    /// What a token of a rule is.
    enum Role: Hashable {
        /// One of SQL's own words.
        case keyword
        /// A function, a type, a table before its column's dot: a word that names no column.
        case type
        /// A name: a column, where the table has one called so.
        case name
        /// Everything else: a string, a number, a bracket, an operator.
        case other
    }

    /// SQL's words in an expression and in a list of columns, which no column is called outside quotes.
    private static let keywords: Set<String> = [
        "all", "and", "any", "array", "as", "asc", "at", "between", "both", "case", "collate", "current_date", "current_time",
        "current_timestamp", "current_user", "desc", "distinct", "else", "end", "escape", "exists", "false", "first", "from", "ilike", "in",
        "include", "is", "isnull", "last", "like", "localtime", "localtimestamp", "not", "notnull", "null", "nulls", "or", "session_user",
        "similar", "some", "then", "to", "true", "unknown", "using", "when", "where", "with", "zone",
    ]

    /// Each token's role. The first words are the rule's own; a list's elements (a unique's, a primary key's, an exclude's, an
    /// include's) each start with a column or a call, whatever the word; in an expression a word is a call before a bracket, a type
    /// after `::` or `as` and before a string (`interval '1 day'`), a table before a dot, and else a name.
    static func roles(of tokens: [Token]) -> [Role] {
        var roles = tokens.map { _ in Role.other }
        // The rule's own words, to its first bracket: `unique nulls not distinct`, `exclude using gist`.
        let head = tokens.firstIndex { $0.kind == .open } ?? tokens.count
        for index in 0..<head where tokens[index].kind == .word { roles[index] = .keyword }
        // The depth whose elements are a list's: the rule's first bracket unless it's a check's, and an include's.
        var depth = 0, lists: Set<Int> = [], index = head
        while index < tokens.count {
            let token = tokens[index]
            defer { index += 1 }
            switch token.kind {
            case .open:
                depth += 1
                let opener = index > 0 ? tokens[index - 1] : nil
                let isList = index == head ? opener?.isWord("check") != true : opener?.isWord("include") == true && depth == 1
                if isList { lists.insert(depth) }
            case .close:
                lists.remove(depth)
                depth = max(0, depth - 1)
            case .word, .quoted:
                guard roles[index] == .other else { continue }
                let next = index + 1 < tokens.count ? tokens[index + 1] : nil
                let last = index > 0 ? tokens[index - 1] : nil
                let startsElement = lists.contains(depth) && (last?.kind == .open || last?.kind == .comma)
                if last?.text.hasSuffix("::") == true || last?.isWord("as") == true {
                    // A type: its words, and a schema's before its dot.
                    roles[index] = .type
                    let following = tokens[(index + 1)...].prefix { $0.kind == .word }.map(\.text)
                    for more in 0..<SQLTypeWords.goesOn(after: token.text, through: following) { roles[index + 1 + more] = .type }
                    if next?.text == ".", index + 2 < tokens.count { roles[index + 2] = .type }
                } else if next?.kind == .open, !startsElement || !isLength(index + 1, in: tokens), token.kind == .quoted || !keywords.contains(token.text.lowercased()) {
                    roles[index] = .type
                } else if next?.text == "." {
                    roles[index] = .type
                } else if last?.text == ".", index > 1, tokens[index - 2].kind == .close {
                    // A part of a value of several (`(address).city`).
                    roles[index] = .type
                } else if token.kind == .quoted || startsElement {
                    roles[index] = last?.isWord("collate") == true ? .type : .name
                } else if keywords.contains(token.text.lowercased()) || (token.isWord("time") && next?.isWord("zone") == true) {
                    roles[index] = .keyword
                } else {
                    roles[index] = next?.kind == .string ? .type : .name
                }
            case .comma, .string, .number, .symbol:
                break
            }
        }
        return roles
    }

    /// Whether the bracket at `open` holds a number alone: a column's length in a list (MySQL's `name(20)`).
    private static func isLength(_ open: Int, in tokens: [Token]) -> Bool {
        open + 2 < tokens.count && tokens[open + 1].kind == .number && tokens[open + 2].kind == .close
    }

    // MARK: Tokens

    /// A token of a rule: its text as typed, whether a space was before it, and where it is.
    struct Token: Equatable {
        enum Kind: Equatable {
            case word
            /// A name in double quotes, or MySQL's backticks.
            case quoted
            case string
            case number
            case open, close, comma
            /// An operator, or any other mark; a dot alone.
            case symbol
        }

        var kind: Kind
        var text: String
        var range = NSRange(location: 0, length: 0)
        var isSpaced = false
        /// A quote nothing closes.
        var isOpen = false

        var isName: Bool { kind == .word || kind == .quoted }

        /// The name it is: what's between its quotes, a doubled one a quote.
        var name: String {
            guard kind == .quoted, let quote = text.first else { return text }
            let inner = isOpen ? text.dropFirst() : text.dropFirst().dropLast()
            return inner.replacingOccurrences(of: "\(quote)\(quote)", with: "\(quote)")
        }

        /// Whether it is SQL's word `word`, in any case.
        func isWord(_ word: String) -> Bool { kind == .word && text.caseInsensitiveCompare(word) == .orderedSame }
    }

    private static func isWordStart(_ character: Character) -> Bool { character.isLetter || character == "_" }
    private static func isWordPart(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" || character == "$" }

    /// A rule's tokens, its spaces passed over.
    static func tokens(of line: String) -> [Token] {
        let characters = Array(line)
        var tokens: [Token] = []
        var at = 0, offset = 0, isSpaced = false
        func take(_ kind: Token.Kind, through end: Int, isOpen: Bool = false) {
            let text = String(characters[at..<end]), length = text.utf16.count
            tokens.append(Token(kind: kind, text: text, range: NSRange(location: offset, length: length), isSpaced: isSpaced, isOpen: isOpen))
            (at, offset, isSpaced) = (end, offset + length, false)
        }
        /// The end of the run the quote at `start` opens, a doubled one in it a character, after a backslash too in an `E'…'`.
        func closing(_ start: Int, escapes: Bool = false) -> (end: Int, isOpen: Bool) {
            let quote = characters[start]
            var index = start + 1
            while index < characters.count {
                if escapes, characters[index] == "\\" {
                    index += 2
                } else if characters[index] != quote {
                    index += 1
                } else if index + 1 < characters.count, characters[index + 1] == quote {
                    index += 2
                } else {
                    return (index + 1, false)
                }
            }
            return (characters.count, true)
        }
        while at < characters.count {
            let character = characters[at]
            switch character {
            case _ where character.isWhitespace:
                isSpaced = !tokens.isEmpty
                offset += character.utf16.count
                at += 1
            case "(": take(.open, through: at + 1)
            case ")": take(.close, through: at + 1)
            case ",": take(.comma, through: at + 1)
            case ".": take(.symbol, through: at + 1)
            case "\"", "`":
                let (end, isOpen) = closing(at)
                take(.quoted, through: end, isOpen: isOpen)
            case "'":
                let (end, isOpen) = closing(at)
                take(.string, through: end, isOpen: isOpen)
            case "e" where at + 1 < characters.count && characters[at + 1] == "'", "E" where at + 1 < characters.count && characters[at + 1] == "'":
                let (end, isOpen) = closing(at + 1, escapes: true)
                take(.string, through: end, isOpen: isOpen)
            case _ where isWordStart(character):
                take(.word, through: characters[at...].firstIndex { !isWordPart($0) } ?? characters.count)
            case _ where character.isNumber:
                take(.number, through: characters[at...].firstIndex { !isWordPart($0) && $0 != "." } ?? characters.count)
            default:
                take(.symbol, through: characters[(at + 1)...].firstIndex { $0.isWhitespace || isWordPart($0) || "().,\"'`".contains($0) } ?? characters.count)
            }
        }
        return tokens
    }
}
