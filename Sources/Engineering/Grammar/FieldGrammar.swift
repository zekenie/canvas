import Canvas
import Foundation
import Types

// A type's rows, a line each: `copies? number ≥ 1 ≤ 5 = 3 // how many to print`, each part after the name left out as it may be. People
// write fields the way their language does, so the reader takes TypeScript's, Swift's, Kotlin's and Python's `name?: type = default;`, and
// Java's `private String name;`, as they come, and prints them one way. A line may be a value the type may be (`"open"`), what it is
// another name for (`= Cat | Dog`), or words (`// An order as placed`). A field of a field is called by its whole name
// (`address.city`). Pure, shared by typing, a pasted block and `canvas draw`'s `fields:`. Printing what was read loses no word.

/// How a field's name is written: the keys of its path with dots between them, an odd one in quotes.
public enum FieldNames {
    /// The keys `name` says: `address.city` is two, `"post code"` one.
    public static func path(of name: String) -> [String] {
        guard name.contains(where: { $0 == "." || $0 == "\"" }) else { return name.isEmpty ? [] : [name] }
        var path: [String] = [], key = "", inQuotes = false, wasEscape = false
        for character in name {
            if wasEscape {
                key.append(character)
                wasEscape = false
            } else if inQuotes, character == "\\" {
                wasEscape = true
            } else if character == "\"" {
                inQuotes.toggle()
            } else if character == ".", !inQuotes {
                path.append(key)
                key = ""
            } else {
                key.append(character)
            }
        }
        path.append(key)
        // `.city`, being typed, says no name before its dot.
        return path.filter { !$0.isEmpty }
    }

    public static func written(_ path: [String]) -> String { path.map(written).joined(separator: ".") }

    /// A key as a name says it: as it is where it reads as one, else in quotes.
    public static func written(_ key: String) -> String { isPlain(key) ? key : JSONReader.literal(key) }

    /// Whether `key` can be written as it is: one word, with none of the marks a line reads.
    static func isPlain(_ key: String) -> Bool {
        guard let first = key.first, first.isLetter || first.isNumber || first == "_" || first == "$" || first == "@" else { return false }
        return key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" || $0 == "-" || $0 == "@" }
    }

    /// Whether `path` is under `parent`, at any depth.
    static func isUnder(_ path: [String], _ parent: [String]) -> Bool { path.count > parent.count && path.starts(with: parent) }
}

/// The field grammar's reader and printer: a row of a type as a line.
public enum FieldGrammar {
    /// What each run of a line is.
    public enum WordRole: Hashable, Sendable {
        /// Words before the name: `readonly`.
        case modifier
        case name
        /// The `?` after it, and the line's other marks: a colon, an equals sign, what a line ends with.
        case optional, mark
        case type
        case limits
        case `default`
        case summary
        /// A line of words.
        case note
    }

    /// A run of a line and what it is (UTF-16).
    public struct Word: Hashable, Sendable {
        public var role: WordRole
        public var range: NSRange
        public var text: String
    }

    /// A line read: the row it says (nil for a line with nothing on it), and each run's role and place, in order.
    public struct Scan: Sendable {
        public var field: TypeField?
        public var words: [Word]
    }

    static let noteMark = "//"

    /// The row a line says, its id `id`; nil for a line with nothing on it.
    public static func read(_ line: String, id: PartID = PartID()) -> TypeField? { scan(line, id: id).field }

    /// The rows of a block, one a line, blank lines left out, each a new id, marked as their signs say; a declaration pasted whole is
    /// the fields in it.
    public static func read(lines text: String) -> [TypeField] {
        let runs = DiffLines.runs(of: text).flatMap { run in lines(ofBlock: run.text).map { DiffLines.written($0, run.diff) } }
        // `.city` is of the field above it: told before a removed one and an added one of a name are made one.
        let rows = placed(DiffLines.lines(of: runs.joined(separator: "\n")).compactMap { DiffLines.read($0) { read($0) } }, after: nil)
        return DiffLines.paired(rows, names: names(of: rows))
    }

    /// What tells each row from the others: a field's name, a value, and for the rest what it is.
    static func names(of rows: [TypeField]) -> [String] {
        rows.map { row in row.isNote ? noteMark + (row.note ?? "") : row.isAlias ? "=" : row.name }
    }

    // MARK: Read

    /// Reads a line as `read` does, saying too what each run is and where.
    public static func scan(_ line: String, id: PartID = PartID()) -> Scan {
        let text = Characters(line)
        guard var whole = text.trimmed(0..<text.count) else { return Scan(field: nil, words: []) }
        var words: [Word] = []
        func note(_ role: WordRole, _ range: Range<Int>) {
            words.append(Word(role: role, range: NSRange(location: range.lowerBound, length: range.count), text: text.string(range)))
        }
        var field = TypeField(id: id, name: "")
        func done() -> Scan { Scan(field: field, words: words.sorted { $0.range.location < $1.range.location }) }
        /// A type, what it is at least and most, and its default.
        func type(in said: Range<Int>) {
            var rest = said
            if let equals = equals(of: text, in: rest) {
                note(.mark, equals..<(equals + 1))
                if let value = text.trimmed((equals + 1)..<rest.upperBound) {
                    field.default = text.string(value)
                    note(.default, value)
                } else {
                    field.default = ""
                }
                rest = rest.lowerBound..<equals
            }
            if let from = limits(of: text, in: rest) {
                if let said = text.trimmed(from..<rest.upperBound) {
                    field.limits = Self.limits(written: text.string(said))
                    note(.limits, said)
                }
                rest = rest.lowerBound..<from
            }
            guard let type = text.trimmed(rest), field.type.isEmpty else { return }
            // `name: String?` says it may be left out, as `name?: String` does.
            let isMaybe = !field.name.isEmpty && type.count > 1 && text[type.upperBound - 1] == "?" && text.pieces(of: type, at: "|").count == 1
            let named = isMaybe ? type.lowerBound..<(type.upperBound - 1) : type
            field.type = text.string(text.trimmed(named) ?? named)
            if isMaybe { field.optional = true }
            note(.type, named)
            if isMaybe { note(.optional, (type.upperBound - 1)..<type.upperBound) }
        }

        if let said = comment(at: whole.lowerBound, of: text, in: whole) {
            note(.note, whole)
            field.note = said
            return done()
        }
        if let mark = summary(of: text, in: whole) {
            field.summary = comment(at: mark, of: text, in: mark..<whole.upperBound) ?? ""
            note(.summary, mark..<whole.upperBound)
            guard let rest = text.trimmed(whole.lowerBound..<mark) else { return done() }
            whole = rest
        }
        // What a declaration's line ends with.
        while whole.count > 1, ";,".contains(text[whole.upperBound - 1]) {
            note(.mark, (whole.upperBound - 1)..<whole.upperBound)
            guard let rest = text.trimmed(whole.lowerBound..<(whole.upperBound - 1)) else { break }
            whole = rest
        }
        if text[whole.lowerBound] == "=" {
            note(.mark, whole.lowerBound..<(whole.lowerBound + 1))
            // `=` alone says nothing yet, and is kept.
            if let said = text.trimmed((whole.lowerBound + 1)..<whole.upperBound) { type(in: said) }
            return done()
        }
        // A value, on a line of its own, as an enum's or after a union's mark.
        let value = text[whole.lowerBound] == "|" ? text.trimmed((whole.lowerBound + 1)..<whole.upperBound) ?? whole : whole
        if let literal = literal(of: text.string(value)) {
            if value != whole { note(.mark, whole.lowerBound..<(whole.lowerBound + 1)) }
            field.name = literal
            note(.name, value)
            return done()
        }

        let colon = text[whole.upperBound - 1] == ":" && whole.count > 1 ? whole.upperBound - 1 : text.colon(in: whole)
        var rest = whole.upperBound..<whole.upperBound
        if let colon {
            note(.mark, colon..<(colon + 1))
            // The last word before the colon is the name; those before it say how it is kept.
            let runs = Self.words(of: text, in: whole.lowerBound..<colon)
            if let last = runs.last {
                name(last, of: text, into: &field, note)
                if let first = runs.dropLast().first, let before = runs.dropLast().last {
                    field.modifiers = text.string(first.lowerBound..<before.upperBound)
                    note(.modifier, first.lowerBound..<before.upperBound)
                }
            }
            rest = (colon + 1)..<whole.upperBound
        } else {
            let equals = self.equals(of: text, in: whole)
            let runs = Self.words(of: text, in: whole.lowerBound..<(equals ?? whole.upperBound))
            guard let first = runs.first else { return done() }
            if runs.count > 2, access.contains(text.string(first)), let last = runs.last {
                // Java's: `private final String name`.
                let kept = runs.prefix { access.contains(text.string($0)) }
                let type = runs[kept.count..<(runs.count - 1)]
                field.modifiers = text.string(first.lowerBound..<kept.last!.upperBound)
                note(.modifier, first.lowerBound..<kept.last!.upperBound)
                name(last, of: text, into: &field, note)
                if let from = type.first, let to = type.last {
                    field.type = text.string(from.lowerBound..<to.upperBound)
                    note(.type, from.lowerBound..<to.upperBound)
                }
                rest = (equals ?? whole.upperBound)..<whole.upperBound
            } else {
                name(first, of: text, into: &field, note)
                rest = first.upperBound..<whole.upperBound
            }
        }
        type(in: rest)
        return done()
    }

    /// The words that say who may use a field, before its type where a language writes that first.
    private static let access = Set("private public protected internal static final".split(separator: " ").map(String.init))

    /// A run's name, and the `?` after it.
    private static func name(_ run: Range<Int>, of text: Characters, into field: inout TypeField, _ note: (WordRole, Range<Int>) -> Void) {
        var name = run
        if name.count > 1, text[name.upperBound - 1] == "?" {
            name = name.lowerBound..<(name.upperBound - 1)
            field.optional = true
            note(.optional, name.upperBound..<run.upperBound)
        }
        field.name = Self.name(written: text.string(name))
        note(.name, name)
    }

    /// A name as it's kept: its keys as they are written, one that starts with a dot still doing so (`.city`, of the field above).
    static func name(written words: String) -> String {
        let quoted = words.count > 1 && "'`".contains(words.first!) && words.last == words.first ? "\"\(words.dropFirst().dropLast())\"" : words
        let path = FieldNames.path(of: quoted)
        guard !path.isEmpty else { return words }
        return (quoted.hasPrefix(".") ? "." : "") + FieldNames.written(path)
    }

    /// What a comment that starts at `at` says, without its marks: nil where none does.
    private static func comment(at: Int, of text: Characters, in range: Range<Int>) -> String? {
        let said = text.string(at..<range.upperBound)
        for mark in ["///", "//!", "//", "/**", "/*", "# ", "* "] where said.hasPrefix(mark) {
            var words = String(said.dropFirst(mark.count))
            if mark.hasPrefix("/*"), words.hasSuffix("*/") { words.removeLast(2) }
            return words.trimmingCharacters(in: .whitespaces)
        }
        return said == "#" || said == "*" ? "" : nil
    }

    /// Where the comment that ends a line starts: a mark outside quotes, a space before it (`https://` has none).
    private static func summary(of text: Characters, in range: Range<Int>) -> Int? {
        var at = range.lowerBound
        while at + 1 < range.upperBound {
            let character = text[at]
            if "\"'`".contains(character), let close = ((at + 1)..<range.upperBound).first(where: { text[$0] == character }) {
                at = close + 1
                continue
            }
            if at > range.lowerBound, text[at - 1].isWhitespace, character == "/" && "/*".contains(text[at + 1]) || character == "#" && text[at + 1].isWhitespace { return at }
            at += 1
        }
        return nil
    }

    /// A run in words, split at the spaces outside brackets and quotes.
    private static func words(of text: Characters, in range: Range<Int>) -> [Range<Int>] {
        text.pieces(of: range, at: " ").compactMap { text.trimmed($0.piece) }
    }

    /// The equals sign a default follows: outside brackets and quotes, none of `=>`, `==`, `<=`, `>=` and `!=`.
    private static func equals(of text: Characters, in range: Range<Int>) -> Int? {
        text.pieces(of: range, at: "=").lazy.compactMap(\.separator).first { at in
            let before = at > range.lowerBound ? text[at - 1] : " ", after = at + 1 < range.upperBound ? text[at + 1] : " "
            return !"=<>!".contains(before) && !"=>".contains(after)
        }
    }

    /// Where a type's limits start: the first of their marks outside brackets and quotes, a space (or nothing) before it.
    private static func limits(of text: Characters, in range: Range<Int>) -> Int? {
        words(of: text, in: range).first { "≥≤<>".contains(text[$0.lowerBound]) }?.lowerBound
    }

    /// Limits as they're kept: `≥ 1 ≤ 5`.
    private static func limits(written words: String) -> String {
        var said = words.replacingOccurrences(of: ">=", with: "≥").replacingOccurrences(of: "<=", with: "≤")
        for mark in ["≥", "≤", ">", "<"] { said = said.replacingOccurrences(of: mark, with: " \(mark) ") }
        return said.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// `words` as a literal, where that's all they are: a string in quotes, a number.
    private static func literal(of words: String) -> String? {
        if words.count > 1, let quote = words.first, "\"'".contains(quote), words.last == quote, !words.dropFirst().dropLast().contains(quote) {
            return quote == "\"" ? words : JSONReader.literal(String(words.dropFirst().dropLast()))
        }
        return words.first.map({ $0.isNumber || $0 == "-" }) == true && Double(words) != nil ? words : nil
    }

    // MARK: Printed

    /// A row printed as its line reads: `readonly id: string`, `copies? number ≤ 5 = 3`. Its summary is its card's.
    public static func print(_ field: TypeField) -> String { print(field, name: field.name) }

    /// The same, a field of a field called by `name`, as short as where it stands lets it be.
    static func print(_ field: TypeField, name: String) -> String {
        if let note = field.note { return note.isEmpty ? noteMark : "\(noteMark) \(note)" }
        var line = field.isAlias ? "=" : (field.modifiers.isEmpty ? "" : field.modifiers + " ") + name + (field.optional ? "?" : "") + (field.modifiers.isEmpty ? "" : ":")
        for part in [field.type, field.limits] where !part.isEmpty { line += " " + part }
        if let value = field.default { line += value.isEmpty ? " =" : " = \(value)" }
        return line
    }

    /// The same with what it's for after it: what's copied as text, and what an agent reads.
    public static func written(_ field: TypeField) -> String {
        field.summary.isEmpty || field.isNote ? print(field) : "\(print(field)) \(noteMark) \(field.summary)"
    }

    /// A row as its line would read it back, its id, summary and mark kept: what one written by anything but a line (an agent's JSON) is
    /// kept as, so its first edit by hand changes nothing it didn't mean to.
    public static func normalized(_ field: TypeField) -> TypeField {
        guard var read = read(print(field), id: field.id) else { return field }
        (read.summary, read.diff, read.was) = (field.summary, field.diff, field.was)
        read.names = field.names.filter { ref in read.type.contains(ref.words) }
        return read
    }

    // MARK: Fields of fields

    /// How each row stands among the others: how deep, under the field it is a field of, which is above it with nothing but its fields
    /// between; and how it is called there (`city` under `address`).
    public struct Place: Equatable, Sendable {
        public var depth: Int
        public var name: String
        /// The row it is under.
        public var parent: Int?
    }

    public static func places(of rows: [TypeField]) -> [Place] {
        var open: [(path: [String], at: Int)] = []
        return rows.indices.map { index in
            let row = rows[index]
            guard row.isField else {
                // Words among a field's fields stand with them.
                let depth = row.isNote && index + 1 < rows.count ? depth(before: rows[index + 1], open) : 0
                return Place(depth: depth, name: row.name, parent: depth > 0 ? open[depth - 1].at : nil)
            }
            // Most types have no field of a field, and nothing is taken apart.
            let isNested = row.name.contains(".") || row.name.contains("\"")
            let path = isNested ? FieldNames.path(of: row.name) : [row.name]
            while let last = open.last, !FieldNames.isUnder(path, last.path) { open.removeLast() }
            let depth = open.count, above = open.last
            open.append((path, index))
            return Place(depth: depth, name: above.map { FieldNames.written(Array(path.dropFirst($0.path.count))) } ?? row.name, parent: above?.at)
        }
    }

    private static func depth(before next: TypeField, _ open: [(path: [String], at: Int)]) -> Int {
        guard next.isField else { return 0 }
        let path = FieldNames.path(of: next.name)
        return open.prefix { FieldNames.isUnder(path, $0.path) }.count
    }

    /// The field a new line at `index` is under: the one whose fields are on both sides of it, or which it comes right after.
    static func parent(ofNewRowAt index: Int, in rows: [TypeField]) -> String? {
        guard rows.indices.contains(index) else { return nil }
        return places(of: rows)[index].parent.map { rows[$0].name }
    }

    /// Rows put in after `above`, each called by its whole name: one that starts with a dot (`.city`) is of the field above it where that
    /// is an object, or has fields already; else of the one that is in.
    static func placed(_ rows: [TypeField], after above: TypeField?) -> [TypeField] {
        guard rows.contains(where: { $0.name.hasPrefix(".") }) else { return rows }
        var last = above
        return rows.map { row in
            guard row.isField else { return row }
            var row = row
            if row.name.hasPrefix("."), let near = last {
                let path = FieldNames.path(of: near.name), holds = near.type.isEmpty || near.type.lowercased().hasPrefix("object")
                row.name = FieldNames.written((holds || path.count < 2 ? path : Array(path.dropLast())) + FieldNames.path(of: row.name))
            } else if row.name.hasPrefix(".") {
                row.name = FieldNames.written(FieldNames.path(of: row.name))
            }
            last = row
            return row
        }
    }

    /// `row` as a field of the one called `parent`, unless it says so already.
    static func under(_ parent: String, _ row: TypeField) -> TypeField {
        guard row.isField else { return row }
        var row = row
        let path = FieldNames.path(of: parent), own = FieldNames.path(of: row.name)
        if !FieldNames.isUnder(own, path) { row.name = FieldNames.written(path + own) }
        return row
    }

    /// `rows` without those `gone`, and without the fields of each.
    static func without(_ gone: Set<PartID>, of rows: [TypeField]) -> [TypeField] {
        let places = places(of: rows)
        var out: Set<Int> = []
        for index in rows.indices where gone.contains(rows[index].id) || places[index].parent.map(out.contains) == true { out.insert(index) }
        return rows.indices.filter { !out.contains($0) }.map { rows[$0] }
    }

    /// `rows`, a field called `old` now called `new`, with the fields it has after it.
    static func renamed(_ old: String, to new: String, in rows: [TypeField]) -> [TypeField] {
        let from = FieldNames.path(of: old), to = FieldNames.path(of: new)
        guard from != to, !from.isEmpty, !to.isEmpty else { return rows }
        return rows.map { row in
            guard row.isField, case let path = FieldNames.path(of: row.name), FieldNames.isUnder(path, from) else { return row }
            var row = row
            row.name = FieldNames.written(to + path.dropFirst(from.count))
            return row
        }
    }

    /// `rows` with the one at `at`, and its fields, moved past the row now at `index`, among those of the field it is in: past all of
    /// a field's own at once. As they were where that is the last of them.
    static func moved(from at: Int, to index: Int, in rows: [TypeField]) -> [TypeField] {
        guard rows.indices.contains(at), index != at else { return rows }
        let places = places(of: rows)
        func end(of row: Int) -> Int {
            var end = row + 1
            while end < rows.count, isIn(end, row) { end += 1 }
            return end
        }
        func isIn(_ row: Int, _ holder: Int) -> Bool {
            var above = places[row].parent
            while let next = above { if next == holder { return true }; above = places[next].parent }
            return false
        }
        let down = index > at, past = min(max(0, down ? max(index, end(of: at)) : index), rows.count - 1)
        guard down ? past >= end(of: at) : past < at else { return rows }
        // The row it goes past, or what that is in, that is where this one is.
        var beside: Int? = past
        while let row = beside, places[row].parent != places[at].parent || rows[row].isNote && places[row].depth != places[at].depth { beside = places[row].parent }
        guard let beside else { return rows }
        let block = Array(rows[at..<end(of: at)]), ids = Set(block.map(\.id)), to = down ? end(of: beside) : beside
        return rows[..<to].filter { !ids.contains($0.id) } + block + rows[to...].filter { !ids.contains($0.id) }
    }

    /// `rows` with each field of a field after what it is a field of, where that is there: how a type is kept, however it was written.
    static func grouped(_ rows: [TypeField]) -> [TypeField] {
        guard rows.contains(where: { $0.isField && $0.name.contains(".") }) else { return rows }
        let paths = rows.map { $0.isField ? FieldNames.path(of: $0.name) : [] }
        var under: [Int: [Int]] = [:], top: [Int] = [], at: [[String]: Int] = [:]
        for index in rows.indices.reversed() where !paths[index].isEmpty { at[paths[index]] = index }
        for index in rows.indices {
            var path = paths[index], parent: Int?
            while path.count > 1, parent == nil {
                path.removeLast()
                parent = at[path].flatMap { $0 == index ? nil : $0 }
            }
            // Words stay with the field they are over, where that is one of a field's.
            if parent == nil, rows[index].isNote, index + 1 < rows.count, rows[index + 1].isField, paths[index + 1].count > 1 {
                parent = at[Array(paths[index + 1].dropLast())].flatMap { $0 < index ? $0 : nil }
            }
            if let parent { under[parent, default: []].append(index) } else { top.append(index) }
        }
        var grouped: [TypeField] = []
        func add(_ index: Int) {
            grouped.append(rows[index])
            under[index]?.forEach(add)
        }
        top.forEach(add)
        return grouped.count == rows.count ? grouped : rows
    }

    // MARK: A declaration pasted

    /// The lines of a block that say rows, a type's declaration taken apart: `interface Order {` and what closes it left out, a field
    /// whose own are written in braces under it a line, and each of those by its whole name; an enum's members the values it may be, and
    /// `type Status = "open" | "paid"` what it says. Words over a field say what it's for.
    public static func lines(ofBlock block: String) -> [String] {
        let read = unfolded(block.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        // Only lines with a brace open or closed at their ends are a declaration's.
        guard read.contains(where: { $0.hasSuffix("{") || $0.hasPrefix("}") }) else { return read }
        /// What a brace opened: a declaration, an enum, a field by its key, or what is in an enum and is none of its members.
        enum Opened { case declaration, members, field(String), other }
        var lines: [String] = [], open: [Opened] = [], said: [String] = []
        func path() -> [String] { open.compactMap { if case .field(let key) = $0 { key } else { nil } } }
        for line in read {
            if line.hasPrefix("}") {
                let whole = path()
                // `}[];` closes a list of them.
                if case .field? = open.popLast(), line.contains("[]"), let at = lines.lastIndex(where: { scan($0).field?.name == FieldNames.written(whole) }), var list = scan(lines[at]).field {
                    list.type += "[]"
                    lines[at] = written(list)
                }
                continue
            }
            if let words = comment(at: 0, of: Characters(line), in: 0..<Characters(line).count) {
                if !words.isEmpty, words != "/" { said.append(words) }
                continue
            }
            if line == "*/" || line == "/**" { continue }
            let opens = line.hasSuffix("{"), stripped = opens ? String(line.dropLast()).trimmingCharacters(in: .whitespaces) : line
            switch open.last {
            case .other?:
                if opens { open.append(.other) }
                continue
            case .members?:
                if opens { open.append(.other) } else { lines += members(in: line, said: said) }
                said = []
                continue
            default: break
            }
            if opens {
                let field = stripped.hasSuffix(":") || stripped.hasSuffix("=") ? scan(String(stripped.dropLast()) + ":").field : nil
                guard !lines.isEmpty || !open.isEmpty, let field, field.isField, !stripped.hasSuffix("="), let key = FieldNames.path(of: field.name).last else {
                    // The declaration itself, with what is written over it.
                    lines += said.isEmpty ? [] : ["\(noteMark) \(said.joined(separator: " "))"]
                    said = []
                    open.append(stripped.split(separator: " ").contains("enum") ? .members : .declaration)
                    continue
                }
                let name = FieldNames.written(path() + FieldNames.path(of: field.name))
                lines.append(written(TypeField(name: name, optional: field.optional, type: "object", summary: said.joined(separator: " "), modifiers: field.modifiers)))
                open.append(.field(key))
                said = []
                continue
            }
            guard var field = scan(stripped).field else { continue }
            if field.isField { field.name = FieldNames.written(path() + FieldNames.path(of: field.name)) }
            if field.summary.isEmpty { field.summary = said.joined(separator: " ") }
            said = []
            lines.append(written(field))
        }
        return lines
    }

    /// The values a line of an enum's says, a line each: `Open = "open",` is what it stands for, `case open, paid` and `OPEN("o"),` their names.
    private static func members(in line: String, said: [String]) -> [String] {
        let text = Characters(line)
        guard let whole = text.trimmed(0..<text.count) else { return [] }
        let mark = summary(of: text, in: whole), words = mark.flatMap { comment(at: $0, of: text, in: $0..<whole.upperBound) } ?? said.joined(separator: " ")
        var rest = whole.lowerBound..<(mark ?? whole.upperBound)
        if text.string(rest).hasPrefix("case ") { rest = (rest.lowerBound + 5)..<rest.upperBound }
        return text.pieces(of: rest).compactMap { piece in
            let ends = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ";"))
            let member = text.string(piece.piece).trimmingCharacters(in: ends), parts = member.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard let name = parts.first?.split(separator: "(").first.map({ $0.trimmingCharacters(in: .whitespaces) }), FieldNames.isPlain(name) else { return nil }
            let value = parts.count > 1 ? literal(of: parts[1]) : nil
            return written(TypeField(name: value ?? JSONReader.literal(name), summary: words))
        }
    }

    /// The lines of a declaration written on fewer than it has parts, a part each: `interface Order { id: string; total: number }`, and what
    /// `type Status = "open" | "paid"` says after its mark, there or on the lines after. A field called `type` with one default stays one.
    private static func unfolded(_ lines: [String]) -> [String] {
        var unfolded: [String] = [], at = 0
        while at < lines.count {
            let line = lines[at]
            at += 1
            let words = line.split(separator: " ").map(String.init), before = words.prefix { declaring.contains($0) }.count
            guard words.count > before + 1, declared.contains(words[before]), words[before + 1].first.map({ $0.isLetter || $0 == "_" }) == true else { unfolded.append(line); continue }
            let text = Characters(line), whole = 0..<text.count
            if words[before] == "type", let equals = equals(of: text, in: whole), text.string(0..<equals).split(separator: " ").count == before + 2 || text.string(0..<equals).contains("<") {
                var said = text.string((equals + 1)..<text.count).trimmingCharacters(in: .whitespaces)
                let isOver = said.isEmpty
                while (isOver || !said.hasPrefix("{")), at < lines.count, let first = lines[at].first, "|&".contains(first) {
                    said += (said.isEmpty ? "" : " ") + lines[at]
                    at += 1
                }
                if said.hasPrefix("{") {
                    unfolded += inBraces("type \(said)") ?? ["type \(said)"]
                    continue
                }
                while said.hasSuffix(";") { said = String(said.dropLast()).trimmingCharacters(in: .whitespaces) }
                if said.hasPrefix("|") || said.hasPrefix("&") { said = String(said.dropFirst()).trimmingCharacters(in: .whitespaces) }
                let parts = Characters(said), branches = parts.pieces(of: 0..<parts.count, at: "|").map { parts.string($0.piece).trimmingCharacters(in: .whitespaces) }
                if !said.isEmpty, isOver || before > 0 || branches.count > 1 || parts.pieces(of: 0..<parts.count, at: "&").count > 1 {
                    let values = branches.compactMap(literal(of:))
                    unfolded += values.count == branches.count && values.count > 1 ? values : ["= \(said)"]
                    continue
                }
            }
            unfolded += inBraces(line) ?? [line]
        }
        return unfolded
    }

    /// `line` a part a line, where what it declares is in braces on it: `struct Point { let x: Int; let y: Int }`.
    private static func inBraces(_ line: String) -> [String]? {
        let text = Characters(line)
        guard let from = (0..<text.count).first(where: { text[$0] == "{" }), let to = text.closing(of: from, in: 0..<text.count),
              text.string((to + 1)..<text.count).allSatisfy({ $0.isWhitespace || $0 == ";" }) else { return nil }
        let inside = (from + 1)..<to, ended = text.pieces(of: inside, at: ";"), parts = ended.count > 1 ? ended : text.pieces(of: inside)
        return [text.string(0..<(from + 1))] + parts.map { text.string($0.piece).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } + ["}"]
    }

    /// The words that declare a type, and those before them.
    private static let declared: Set<String> = ["interface", "type", "struct", "enum", "class", "record"]
    private static let declaring = Set("export default declare public private internal fileprivate final sealed abstract data const pub".split(separator: " ").map(String.init))
}

extension TypeField: Diffed {
    public var said: String { FieldGrammar.print(self) }
}
