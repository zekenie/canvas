import Canvas
import CanvasRPC
import Foundation

// The sign a row's line may start with, for every grammar of the kit at once: `+ create(order)` is added, `- create(order)` removed
// and `~ create(order, reason)` modified, a space after the sign. With no space it's the name's (`+create()`, as UML writes a public
// method; an operator called `+`). Typing, a pasted block, rows copied as text and `canvas draw` all read it here, off the line before
// the line's own grammar reads the rest. Pure.

/// The signs of the kit's lines.
public enum DiffLines {
    /// The mark `line` starts with, and how much of it the sign and the space round it are (UTF-16); nil for a line with none.
    public static func sign(of line: String) -> (diff: Diff, length: Int)? {
        // Most lines have none: told by their first characters, the rest never looked at.
        var units = line.utf16.makeIterator(), length = 0, next = units.next()
        while let unit = next, isSpace(unit) { (next, length) = (units.next(), length + 1) }
        guard let unit = next, let diff = Diff(sign: unit) else { return nil }
        length += 1
        guard let space = units.next(), isSpace(space) else { return nil }
        length += 1
        while let unit = units.next(), isSpace(unit) { length += 1 }
        return (diff, length)
    }

    private static func isSpace(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x09 || unit == 0xA0 }

    /// `line` without its sign, and the mark it was.
    public static func apart(_ line: String) -> (diff: Diff?, words: String) {
        guard let sign = sign(of: line) else { return (nil, line) }
        return (sign.diff, (line as NSString).substring(from: sign.length))
    }

    /// A line's words with the sign of `diff` before them; as they are for none.
    public static func written(_ words: String, _ diff: Diff?) -> String { diff.map { "\($0.sign) \(words)" } ?? words }

    /// The row a line says, marked as its sign says, by the grammar that reads its words; nil where they say none.
    public static func read<Row: Diffed>(_ line: String, _ read: (String) -> Row?) -> Row? {
        let (diff, words) = apart(line)
        guard var row = read(words) else { return nil }
        row.diff = diff
        return row
    }

    /// The rows of a block, one a line, blank lines left out, as `read` reads a line's words; each removed one and the added one of its
    /// name one row (`paired`).
    public static func rows<Row: Diffed>(of block: String, names: ([Row]) -> [String], _ read: (String) -> Row?) -> [Row] {
        let rows = lines(of: block).compactMap { Self.read($0, read) }
        return paired(rows, names: names(rows))
    }

    // MARK: Scripts

    /// What a line of a script says of its row's mark, as a JSON item would: none where it has no sign, since a line says all its row
    /// does; what it was left to be worked out, for one modified that doesn't say.
    static func members(of row: some Diffed) -> [String: JSONValue] {
        var members = ["diff": row.diff.map { JSONValue.string($0.rawValue) } ?? .null]
        if row.diff != .modified || row.was != nil { members["was"] = row.was.map(JSONValue.string) ?? .null }
        return members
    }

    /// A JSON item whose `member` is written with its sign (`{"name": "+ total"}`): the sign off it, and its mark the item's, unless that
    /// says one itself. Any other item as it is.
    static func unsigned(_ item: JSONValue, _ member: String) -> JSONValue {
        guard case .object(var members) = item, let words = members[member]?.stringValue, let sign = sign(of: words) else { return item }
        members[member] = .string(apart(words).words)
        members["diff"] = members["diff"] ?? .string(sign.diff.rawValue)
        return .object(members)
    }

    /// A row a script wrote over `held`, marked as the item it wrote says (`given`). One removed is what is there, whatever else is said of
    /// it, so its name alone says it: `- cancel`.
    static func marked<Row: Diffed>(_ row: Row, over held: Row?, by given: [String: JSONValue]) -> Row {
        if let held, row.diff == .removed, given["diff"] != nil { return held.marked(.removed) }
        return row.written(over: held, given: given["was"] != nil)
    }

    // MARK: Blocks

    /// A block as its lines are read: one of a unified diff (`git diff`'s, with its `@@`) without its headers, the sign in its first
    /// column, which has no space after it there, put apart from the line; any other as it is.
    public static func lines(of block: String) -> [String] {
        let lines = block.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        func isHunk(_ line: String) -> Bool { line.hasPrefix("@@ ") && line.dropFirst(3).contains("@@") }
        guard lines.contains(where: isHunk) else { return lines }
        // Another file's, whether or not a tool names it first (`diff -u`): the two names over its first hunk.
        func isFile(_ at: Int) -> Bool {
            lines[at].hasPrefix("--- ") && lines.indices.contains(at + 2) && lines[at + 1].hasPrefix("+++ ") && isHunk(lines[at + 2])
        }
        var read: [String] = [], isInside = false
        for (at, line) in lines.enumerated() {
            if isHunk(line) { isInside = true; continue }
            if line.hasPrefix("diff --git ") || isFile(at) { isInside = false }
            guard isInside, let first = line.first else { continue }
            switch first {
            case "+", "-": read.append("\(first) \(line.dropFirst())")
            case " ": read.append(String(line.dropFirst()))
            // "\ No newline at end of file", and what a tool writes between files.
            default: continue
            }
        }
        return read
    }

    /// A block in runs of lines that start with one sign, or none, each run's lines without it: what a grammar that reads several
    /// lines as one (a rule with its brackets open) reads them by.
    public static func runs(of block: String) -> [(diff: Diff?, text: String)] {
        var runs: [(diff: Diff?, text: String)] = []
        for line in lines(of: block) where !line.allSatisfy(\.isWhitespace) {
            let (diff, words) = apart(line)
            if let last = runs.last, last.diff == diff { runs[runs.count - 1].text += "\n" + words } else { runs.append((diff, words)) }
        }
        return runs
    }

    /// A block's rows with each removed one and the added one of its name one row: modified, what it was the removed line's. A line
    /// only moved, both saying the same, stays as it is. `names` tells each row from the others, in order.
    public static func paired<Row: Diffed>(_ rows: [Row], names: [String]) -> [Row] {
        var paired: [Row?] = rows, taken: Set<Int> = []
        for (old, row) in rows.enumerated() where row.diff == .removed {
            guard let new = rows.indices.first(where: { rows[$0].diff == .added && names[$0] == names[old] && !taken.contains($0) }) else { continue }
            taken.insert(new)
            var one = rows[new]
            one.diff = .modified
            one.was = row.said
            paired[min(old, new)] = one.saysTheSame(as: row) ? one.marked(nil) : one
            paired[max(old, new)] = nil
        }
        return paired.compactMap(\.self)
    }
}

extension ClassMethod: Diffed {
    public var said: String { MethodGrammar.print(self) }
}

extension Endpoint: Diffed {
    public var said: String { EndpointGrammar.print(self) }

    /// Its path written another way, under another header or whole: in what its line said before too, where that was the same path.
    mutating func write(path: String) {
        if let was, case .endpoint(var said)? = EndpointGrammar.read(was), said.path == self.path {
            said.path = path
            self.was = EndpointGrammar.print(said)
        }
        self.path = path
    }
}

extension PathHeader: Diffed {
    public var said: String { prefix }
}

extension Column: Diffed {
    /// Without its key, which is an arrow's.
    public var said: String { ColumnGrammar.print(self) }
}

extension TableRule: Diffed {
    public var said: String { text }
}

extension APIRow: Diffed {
    public var said: String { EndpointGrammar.print(self) }
}
