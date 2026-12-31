import Foundation

/// What `SKILL.md` starts with: `key: value` lines between two `---`, a small part of YAML. Its fields are read from the text and written
/// into it, one at a time, and every other byte stays as it was. One that can't be read is never written (`problem`).
public struct FrontMatter: Sendable, Equatable {
    public struct Field: Sendable, Equatable {
        public let key: String
        /// What it says, its quotes and escapes read.
        public let value: String
        /// Its lines, without the last one's end, UTF-16.
        public let range: Range<Int>
        /// Whether it says one value, which can be written again as one; a list or a map under the key is only shown.
        public let isOneValue: Bool
    }

    /// A line that can't be read, and why.
    public struct Problem: Sendable, Equatable {
        public let range: Range<Int>
        /// Its line, the first of the file's 1.
        public let line: Int
        public let message: String
    }

    /// From the first `---` through the last, and the end of its line, UTF-16.
    public let range: Range<Int>
    public let fields: [Field]
    public let problem: Problem?

    /// What a run sends of `SKILL.md`: the text after its front matter, or all of it where there's none that reads.
    public static func body(of text: String) -> String {
        guard let matter = FrontMatter(text), matter.problem == nil else { return text }
        return String((text as NSString).substring(from: matter.range.upperBound).drop { $0.isNewline })
    }

    /// Nil for a text that doesn't start with one.
    public init?(_ source: String) {
        // Said by its first bytes, past a mark and blanks: a long page with none isn't split into lines to learn it.
        guard source.utf8.drop(while: { [0xEF, 0xBB, 0xBF, 0x20, 0x09].contains($0) }).starts(with: "---".utf8) else { return nil }
        let text = source as NSString, lines = SourceLines.ranges(in: text)
        func words(_ line: Range<Int>) -> String { text.substring(with: NSRange(line)) }
        guard words(lines[0]).trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF} \t")) == "---" else { return nil }
        guard let last = lines.indices.dropFirst().first(where: { words(lines[$0]).trimmingCharacters(in: .whitespaces) == "---" }) else {
            range = 0..<lines[0].upperBound
            fields = []
            problem = Problem(range: lines[0], line: 1, message: "This has no closing ---")
            return
        }
        range = 0..<(last + 1 < lines.count ? lines[last + 1].lowerBound : text.length)
        var fields: [(key: String, first: String, more: [String], range: Range<Int>)] = [], problem: Problem?
        for (index, line) in lines[1..<last].enumerated() {
            let said = words(line)
            if let match = Self.field.firstMatch(in: said, range: NSRange(location: 0, length: line.count)) {
                let first = match.range(at: 2).location == NSNotFound ? "" : (said as NSString).substring(with: match.range(at: 2))
                fields.append(((said as NSString).substring(with: match.range(at: 1)), first, [], line))
            } else if said.allSatisfy(\.isWhitespace) || said.first == "#" {
                if !fields.isEmpty, said.first != "#" { fields[fields.count - 1].more.append("") }
            } else if !fields.isEmpty, said.first?.isWhitespace == true || said.hasPrefix("- ") {
                fields[fields.count - 1].more.append(said)
                fields[fields.count - 1].range = fields[fields.count - 1].range.lowerBound..<line.upperBound
            } else if problem == nil {
                problem = Problem(range: line, line: index + 2, message: "This isn’t a field")
            }
        }
        self.fields = fields.map { field in
            let read = Self.value(field.first, field.more)
            if problem == nil, read == nil {
                problem = Problem(range: field.range, line: lines.firstIndex { $0.lowerBound == field.range.lowerBound }! + 1, message: "\(field.key) needs quotes")
            }
            let isOne = field.first.first.map { $0 == "|" || $0 == ">" } ?? false || field.more.allSatisfy(\.isEmpty)
                || !field.first.isEmpty && !"[{-".contains(field.first.first!)
            return Field(key: field.key, value: read ?? field.first, range: field.range, isOneValue: isOne)
        }
        self.problem = problem
    }

    public subscript(key: String) -> String? { fields.first { $0.key == key }?.value }
    public var name: String? { self["name"] }
    public var description: String? { self["description"] }

    /// A text with one field saying `value`, on its own line where it was, or last if it wasn't there; nil takes the field out. A text with no
    /// front matter gets one, and one whose front matter can't be read stays as it was.
    public static func setting(_ key: String, to value: String?, in source: String) -> String {
        let ending = SourceLines.end(of: source)
        guard let matter = FrontMatter(source) else {
            return value.map { "---\(ending)\(line(key, written($0)))\(ending)---\(ending)" + (source.isEmpty ? "" : ending + source) } ?? source
        }
        guard matter.problem == nil else { return source }
        let text = NSMutableString(string: source)
        if let field = matter.fields.first(where: { $0.key == key }) {
            if let value {
                guard value != field.value else { return source }
                // A list in brackets written again in brackets stays one.
                let isList = field.value.hasPrefix("[") && value.hasPrefix("[") && value.hasSuffix("]") && !value.contains(where: \.isNewline)
                let block = block(key, value, was: (source as NSString).substring(with: NSRange(field.range)), ending: ending)
                text.replaceCharacters(in: NSRange(field.range), with: block ?? line(key, isList ? value : written(value)))
            } else {
                let end = text.range(of: "\n", range: NSRange(location: field.range.upperBound, length: text.length - field.range.upperBound))
                text.deleteCharacters(in: NSRange(field.range.lowerBound..<NSMaxRange(end)))
            }
        } else if let value {
            let lines = SourceLines.ranges(in: text)
            let last = lines.last { $0.lowerBound < matter.range.upperBound && !$0.isEmpty }!
            text.insert(line(key, written(value)) + ending, at: last.lowerBound)
        }
        return text as String
    }

    private static func line(_ key: String, _ written: String) -> String { written.isEmpty ? "\(key):" : "\(key): \(written)" }

    /// A field that was a block of lines (`|`), written as one again, under the same mark and indent. Nil for any other, and for a value a
    /// block can't say: an empty one, or one whose first line starts with a blank.
    private static func block(_ key: String, _ value: String, was field: String, ending: String) -> String? {
        let old = field.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let mark = old[0].drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
        guard mark.hasPrefix("|"), value.first?.isWhitespace == false else { return nil }
        let indent = old.dropFirst().filter { !$0.isEmpty }.map { $0.prefix { $0 == " " }.count }.min().flatMap { $0 > 0 ? $0 : nil } ?? 2
        // Lines emptied at its end are no part of it.
        var lines = value.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        while lines.last?.isEmpty == true { lines.removeLast() }
        let written = lines.map { $0.isEmpty ? "" : String(repeating: " ", count: indent) + $0 }
        return (["\(key): \(mark)"] + written).joined(separator: ending)
    }

    /// The fields Claude Code knows, besides a skill's name and description: what "add field" lists.
    public static let knownFields = ["allowed-tools", "argument-hint", "disable-model-invocation", "user-invocable", "model", "effort", "context", "agent",
                                     "license", "compatibility", "metadata"]

    private static let field = try! NSRegularExpression(pattern: "^([A-Za-z0-9_-]+):(?:[ \\t]+(.*?))?[ \\t]*$")

    /// A field's value of what follows its colon and the lines under it. Nil for one YAML reads as something else: a colon and a space in plain
    /// words, a quote left open.
    private static func value(_ first: String, _ more: [String]) -> String? {
        if let style = first.first, style == "|" || style == ">" {
            let indent = more.filter { !$0.isEmpty }.map { $0.prefix { $0 == " " }.count }.min() ?? 0
            let lines = more.map { String($0.dropFirst(indent)) }
            guard style == ">" else { return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) }
            return lines.map { $0.isEmpty ? "\n" : $0 + " " }.joined().replacingOccurrences(of: " \n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let whole = ([first] + more.map { $0.trimmingCharacters(in: .whitespaces) }).filter { !$0.isEmpty }.joined(separator: " ")
        switch whole.first {
        case "\"":
            guard whole.count > 1, whole.hasSuffix("\"") else { return nil }
            return try? JSONDecoder().decode(String.self, from: Data(whole.utf8))
        case "'":
            guard whole.count > 1, whole.hasSuffix("'") else { return nil }
            return String(whole.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        // A list or a map in one, or a list under it, as it's written.
        case "[", "{", "-": return whole
        default:
            // A field with nothing after its colon holds what's under it, fields of their own among them.
            return first.isEmpty || !whole.contains(": ") && !whole.hasSuffix(":") ? whole : nil
        }
    }

    /// Whether YAML reads a value back as it is, unquoted. An empty one it doesn't.
    static func isPlain(_ value: String) -> Bool {
        !value.isEmpty && ![": ", ":\t", " #", "\t#"].contains(where: value.contains) && !value.hasSuffix(":") && !value.contains(where: \.isNewline)
            && value.first?.isWhitespace == false && value.last?.isWhitespace == false && !"-?:,[]{}#&*!|>'\"%@`".contains(value.first!)
            && !["true", "false", "yes", "no", "on", "off", "null", "~", "<<", "="].contains(value.lowercased()) && Double(value) == nil
            && numberOrDate.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) == nil && !value.unicodeScalars.contains(where: isEscaped)
    }

    /// What an older YAML reader takes for a number or a date: `1_000`, `.inf`, `1:30`, `2026-01-02 10:00`.
    private static let numberOrDate = try! NSRegularExpression(
        pattern: "^([-+]?\\.?[0-9][0-9_.:a-fA-F+-]*|[-+]?\\.(inf|Inf|INF|nan|NaN|NAN)|[0-9]{4}-[0-9][0-9]?-[0-9][0-9]?([Tt ].*)?)$")

    /// A character YAML won't have as it is, or reads as a line's end.
    private static func isEscaped(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0...8, 10...31, 0x7F...0x9F, 0x2028, 0x2029: true
        default: false
        }
    }

    /// Words between double quotes, as they're written there; nil for none that can be.
    static func escaped(_ words: String) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        guard let data = try? encoder.encode(words) else { return nil }
        // JSON leaves some of them as they are.
        return String(decoding: data, as: UTF8.self).dropFirst().dropLast().unicodeScalars.reduce(into: "") { said, scalar in
            if isEscaped(scalar) { said += String(format: "\\u%04X", scalar.value) } else { said.unicodeScalars.append(scalar) }
        }
    }

    /// A value as YAML reads it back: as it is where plain words do, else in quotes.
    private static func written(_ value: String) -> String {
        guard !value.isEmpty, !isPlain(value) else { return value }
        return escaped(value).map { "\"\($0)\"" } ?? value
    }
}
