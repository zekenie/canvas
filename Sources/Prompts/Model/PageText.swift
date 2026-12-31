import Foundation
import os

/// A page's markdown, read: its paragraphs, headings, links, blanks and commands, each by where it is in the source. Nothing is converted, so
/// a page is drawn, edited and searched as the file it is. Every range is UTF-16, as text views and attributed strings have them.
public struct PageText: Sendable, Equatable {
    /// A line of the source, and what it is.
    public struct Paragraph: Sendable, Equatable {
        public enum Kind: Sendable, Hashable {
            case blank, text, item, heading(level: Int), frontMatter
            /// A line that opens or closes a code block, and a line in one.
            case fence, code
        }
        public let kind: Kind
        /// Without its line's end.
        public let range: Range<Int>
        public var isCode: Bool { kind == .code || kind == .fence }
    }

    public struct Heading: Sendable, Equatable {
        /// As the source has it, markers and all: what's shown of it goes through `ShownPulls`, what's kept of it is `typed`.
        public let title: String
        /// Its own words, its pulls left out; none for one that's only a pull.
        public var typed: String { PullMarker.typed(in: title) }
        public let level: Int
        /// What a link to it says after `#`: unlike any other heading's of the page.
        public let anchor: String
        /// Its own line.
        public let line: Range<Int>
        /// It and everything under it, to the next heading as high as it.
        public let section: Range<Int>
    }

    /// `[label](path#anchor)`, to a file. A link to the web is only text.
    public struct Link: Sendable, Equatable {
        public let label: String
        public let path: String
        public let anchor: String?
        public let range: Range<Int>
        /// Where the path and the anchor are, for a rename to write.
        public let target: Range<Int>
    }

    /// `{{name}}`, where something is put in.
    public struct Blank: Sendable, Hashable {
        public let name: String
        public let range: Range<Int>
    }

    /// A path typed by hand, bare or in backticks (`scripts/condense.py`, ../canvas/query.md): a link too, where a file is at it.
    public struct PathMention: Sendable, Equatable {
        public let path: String
        /// The path, with its backticks.
        public let range: Range<Int>
        public let isCode: Bool
    }

    public let source: String
    /// Each paragraph's words.
    public let lines: [String]
    public let paragraphs: [Paragraph]
    public let headings: [Heading]
    /// None is in code or in the front matter, nor is a blank.
    public let links: [Link]
    public let blanks: [Blank]
    /// The lines of it Claude Code would run: `` !`command` `` and each line of a block opened with ```` ```! ````.
    public let commands: [Range<Int>]
    /// The code in a line, backticks and all.
    public let codeSpans: [Range<Int>]
    public let paths: [PathMention]

    public init(_ source: String) {
        self.source = source
        let text = source as NSString, matter = FrontMatter(source)?.range
        var paragraphs: [Paragraph] = [], commands: [Range<Int>] = []
        var found: [(title: String, level: Int, line: Range<Int>)] = [], links: [Link] = [], blanks: [Blank] = []
        var codeSpans: [Range<Int>] = [], paths: [PathMention] = []
        var fence: (mark: String, runs: Bool)?
        // The source's own bytes, a line at a time: what `substring(with:)` hands back is slow to look through.
        var source = source
        let lines = source.withUTF8 { bytes in
            bytes.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { line in
                String(decoding: line.last == UInt8(ascii: "\r") ? line.dropLast() : line, as: UTF8.self)
            }
        }
        var start = 0
        for (index, words) in lines.enumerated() {
            // In UTF-16, where the line is.
            var end = start + words.utf16.count
            let line = start..<end
            // Past its end, `\r\n` or `\n`.
            start = end
            if index < lines.count - 1 {
                if start < text.length, text.character(at: start) == 0x0D { start += 1 }
                start += 1
            }
            end = line.upperBound
            // Most lines are plain words: a pattern is tried only on a line that has what it starts with.
            let first = words.first { !$0.isWhitespace }
            var kind = Paragraph.Kind.text
            if let matter, line.lowerBound < matter.upperBound {
                kind = .frontMatter
            } else if let open = fence {
                kind = Self.closes(words, open.mark) ? .fence : .code
                if kind == .fence { fence = nil } else if open.runs { commands.append(line) }
            } else if first == "`" || first == "~", let mark = Self.fenceMark(words) {
                kind = .fence
                fence = (mark, words.trimmingCharacters(in: .whitespaces).dropFirst(mark.count).hasPrefix("!"))
            } else if first == nil {
                kind = .blank
            } else {
                let found_ = Self.facts(of: words)
                kind = found_.kind
                if let heading = found_.heading { found.append((heading.title, heading.level, line)) }
                codeSpans += found_.code.map { $0 + line.lowerBound }
                links += found_.links.map { $0.moved(by: line.lowerBound) }
                blanks += found_.blanks.map { Blank(name: $0.name, range: $0.range + line.lowerBound) }
                if found_.runs { commands.append(line) }
                paths += found_.paths.map { PathMention(path: $0.path, range: $0.range + line.lowerBound, isCode: $0.isCode) }
            }
            paragraphs.append(Paragraph(kind: kind, range: line))
        }
        self.lines = lines
        self.paragraphs = paragraphs
        self.links = links
        self.blanks = blanks
        self.commands = commands
        self.codeSpans = codeSpans
        self.paths = paths
        var taken: [String: Int] = [:]
        headings = found.enumerated().map { index, heading in
            let slug = Self.anchor(of: heading.title), count = taken[slug, default: 0]
            taken[slug] = count + 1
            let end = found[(index + 1)...].first { $0.level <= heading.level }?.line.lowerBound ?? text.length
            return Heading(title: heading.title, level: heading.level, anchor: count == 0 ? slug : "\(slug)-\(count)", line: heading.line,
                           section: heading.line.lowerBound..<end)
        }
    }

    /// The part of the source at a range.
    public subscript(range: Range<Int>) -> String {
        var part = (source as NSString).substring(with: NSRange(range))
        part.makeContiguousUTF8()
        return part
    }
    /// The single `#` heading a page starts its sections with: its name, not one of them.
    public var titleHeading: Int? {
        headings.count > 1 && headings[0].level == 1 && !headings.dropFirst().contains { $0.level == 1 } ? 0 : nil
    }

    /// The headings a heading is under, outermost first, the title left out: a folded page shows it once they're all open.
    public func parents(of index: Int) -> [Int] {
        var found: [Int] = [], level = headings[index].level
        for above in (0..<index).reversed() where headings[above].level < level && above != titleHeading {
            found.append(above)
            level = headings[above].level
        }
        return found.reversed()
    }

    /// The heading a link's anchor names.
    public func heading(at anchor: String) -> Heading? { headings.first { $0.anchor == anchor } }
    /// Whether an offset is in code, where `@`, `=` and `{{` are only characters.
    public func isCode(at offset: Int) -> Bool {
        paragraphs.first { $0.range.lowerBound <= offset && offset <= $0.range.upperBound }?.isCode ?? false
    }

    /// A heading's anchor, before one is told from another like it: its letters and digits small, its spaces hyphens. A pull in it is left out,
    /// as its words are a note's and may change; one that's only a pull is `pulled`.
    public static func anchor(of title: String) -> String {
        let typed = PullMarker.typed(in: title)
        return typed.isEmpty && !title.isEmpty ? "pulled" : String(typed.lowercased().compactMap { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : $0.isWhitespace ? "-" : nil })
    }

    /// What a line outside code and front matter says, by itself: where is from its start.
    private struct Facts: Sendable {
        var kind = Paragraph.Kind.text
        var heading: (title: String, level: Int)?
        var code: [Range<Int>] = []
        var links: [Link] = []
        var blanks: [Blank] = []
        var runs = false
        var paths: [PathMention] = []
    }

    /// Lines already read, by their words: a key typed in a long page reads the one line it's on.
    private static let read = OSAllocatedUnfairLock<[String: Facts]>(initialState: [:])
    private static let remembered = 20_000
    /// In UTF-8. A longer line is read each time: a key typed in it makes another of it to keep.
    private static let longestRemembered = 2_000

    private static func facts(of words: String) -> Facts {
        guard words.utf8.count <= longestRemembered else { return reading(words) }
        if let facts = read.withLock({ $0[words] }) { return facts }
        let facts = reading(words)
        read.withLock { lines in
            if lines.count >= remembered { lines.removeAll(keepingCapacity: true) }
            lines[words] = facts
        }
        return facts
    }

    /// The blanks of a prompt's words, which aren't markdown but for this: what's in a code span or a fenced block is only characters, as on a page.
    public static func blanks(in words: String) -> [Blank] {
        guard words.utf8.contains(UInt8(ascii: "{")) else { return [] }
        let found = marked(in: words)
        guard !found.isEmpty, words.utf8.contains(where: { $0 == UInt8(ascii: "`") || $0 == UInt8(ascii: "~") }) else { return found }
        let code = code(in: words)
        return found.filter { blank in !code.contains { $0.overlaps(blank.range) } }
    }

    /// Every `{{name}}` written in some words, whatever it's in.
    private static func marked(in words: String) -> [Blank] {
        Patterns.blank.matches(in: words, range: NSRange(location: 0, length: words.utf16.count)).compactMap { match in
            let name = (words as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : Blank(name: name, range: Range(match.range)!)
        }
    }

    /// Where the code of some words is, in UTF-16: each line's code spans, and each fenced block with its fences.
    private static func code(in words: String) -> [Range<Int>] {
        var found: [Range<Int>] = [], fence: (mark: String, from: Int)?, start = 0
        for bytes in words.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            let line = String(decoding: bytes, as: UTF8.self), length = line.utf16.count
            let shown = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if let open = fence {
                if closes(shown, open.mark) {
                    found.append(open.from..<start + length)
                    fence = nil
                }
            } else if let mark = fenceMark(shown) {
                fence = (mark, start)
            } else {
                found += Patterns.ranges(Patterns.codeSpan, in: line).map { Range($0)! + start }
            }
            start += length + 1
        }
        // A block that's never closed runs to the end.
        if let open = fence { found.append(open.from..<max(open.from, start - 1)) }
        return found
    }

    private static func reading(_ words: String) -> Facts {
        var facts = Facts()
        let first = words.first { !$0.isWhitespace }
        let all = NSRange(location: 0, length: words.utf16.count)
        if first == "#", let (level, title) = heading(words) {
            facts.kind = .heading(level: level)
            facts.heading = (title, level)
        } else if first == "-" || first == "*" || first == "+" || first?.isNumber == true, Patterns.item.firstMatch(in: words, range: all) != nil {
            facts.kind = .item
        }
        let hasCode = words.utf8.contains(UInt8(ascii: "`"))
        let code = hasCode ? Patterns.ranges(Patterns.codeSpan, in: words) : []
        facts.code = code.map { Range($0)! }
        func isCode(_ range: NSRange) -> Bool { code.contains { NSIntersectionRange($0, range).length > 0 } }
        if words.utf8.contains(UInt8(ascii: "[")) { facts.links = links(in: words, at: 0, except: isCode) }
        if words.utf8.contains(UInt8(ascii: "{")) {
            facts.blanks = marked(in: words).filter { !isCode(NSRange($0.range)) }
        }
        facts.runs = hasCode && words.utf8.contains(UInt8(ascii: "!")) && Patterns.command.firstMatch(in: words, range: all) != nil
        if words.utf8.contains(UInt8(ascii: ".")) { facts.paths = paths(in: words, at: 0, code: code, links: facts.links) }
        return facts
    }

    private static func heading(_ words: String) -> (Int, String)? {
        guard let match = Patterns.heading.firstMatch(in: words, range: NSRange(location: 0, length: words.utf16.count)) else { return nil }
        // A mark alone, as a heading is while it's first typed, has no words.
        let title = match.range(at: 2)
        return (match.range(at: 1).length, title.location == NSNotFound ? "" : (words as NSString).substring(with: title).trimmingCharacters(in: .whitespaces))
    }

    private static func fenceMark(_ words: String) -> String? {
        let match = Patterns.fence.firstMatch(in: words, range: NSRange(location: 0, length: words.utf16.count))
        return match.map { (words as NSString).substring(with: $0.range(at: 1)) }
    }

    private static func closes(_ words: String, _ mark: String) -> Bool {
        fenceMark(words).map { $0.hasPrefix(mark) && words.trimmingCharacters(in: .whitespaces) == $0 } ?? false
    }

    private static func links(in words: String, at start: Int, except isCode: (NSRange) -> Bool) -> [Link] {
        let line = words as NSString
        return Patterns.link.matches(in: words, range: NSRange(location: 0, length: line.length)).compactMap { match in
            let target = line.substring(with: match.range(at: 2))
            guard !isCode(match.range), !target.contains(":"), !target.hasPrefix("//") else { return nil }
            let parts = target.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            return Link(label: line.substring(with: match.range(at: 1)), path: parts[0].removingPercentEncoding ?? parts[0], anchor: parts.count > 1 ? parts[1] : nil,
                        range: Range(match.range)! + start, target: Range(match.range(at: 2))! + start)
        }
    }

    private static func paths(in words: String, at start: Int, code: [NSRange], links: [Link]) -> [PathMention] {
        let line = words as NSString
        func free(_ range: NSRange) -> Bool {
            let inSource = range.location + start..<NSMaxRange(range) + start
            return !links.contains { $0.range.overlaps(inSource) }
        }
        let spans = code.compactMap { span -> PathMention? in
            let inner = line.substring(with: span).trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            guard isPath(inner), free(span) else { return nil }
            return PathMention(path: inner, range: Range(span)! + start, isCode: true)
        }
        let bare = Patterns.path.matches(in: words, range: NSRange(location: 0, length: line.length)).compactMap { match -> PathMention? in
            let range = match.range(at: 1)
            guard free(range), !code.contains(where: { NSIntersectionRange($0, range).length > 0 }) else { return nil }
            return PathMention(path: line.substring(with: range), range: Range(range)! + start, isCode: false)
        }
        return (spans + bare).sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// Whether some words are a file's path: a name with an ending a skill's files have, its folders before it.
    private static func isPath(_ words: String) -> Bool {
        Patterns.path.firstMatch(in: words, range: NSRange(location: 0, length: words.utf16.count))?.range(at: 1).length == words.utf16.count
    }

    private enum Patterns {
        /// A path where it starts a word and ends one: not the tail of a web address, nor a word that merely has a dot.
        static let path = pattern("(?<![^\\s(\"'“‘])((?:\\.{1,2}/)*(?:[\\p{L}\\p{N}_-][\\p{L}\\p{N}_.-]*/)*[\\p{L}\\p{N}_-][\\p{L}\\p{N}_.-]*\\.(?:md|markdown|py|sh|js|mjs|ts|rb|swift|json|yaml|yml|toml|txt|csv|html|png|jpg|jpeg|gif|svg|pdf))(?![\\p{L}\\p{N}_/]|\\.[\\p{L}\\p{N}])")
        static let heading = pattern("^ {0,3}(#{1,6})(?:[ \\t]+(.*?))??(?:[ \\t]+#+)?[ \\t]*$")
        static let item = pattern("^\\s*(?:[-*+]|\\d{1,9}[.)])(?:\\s|$)")
        static let fence = pattern("^ {0,3}(`{3,}(?=[^`]*$)|~{3,})")
        static let codeSpan = pattern("(`+)(?!`).*?(?<!`)\\1(?!`)")
        static let link = pattern("(?<!!)\\[([^\\[\\]]*)\\]\\(([^()\\s]+)\\)")
        static let blank = pattern("\\{\\{([^{}\\n\\r]+)\\}\\}")
        static let command = pattern("(?:^|\\s)!`[^`]+`")
        static func pattern(_ text: String) -> NSRegularExpression { try! NSRegularExpression(pattern: text) }
        static func ranges(_ pattern: NSRegularExpression, in words: String) -> [NSRange] {
            pattern.matches(in: words, range: NSRange(location: 0, length: words.utf16.count)).map(\.range)
        }
    }
}

private extension PageText.Link {
    func moved(by offset: Int) -> PageText.Link {
        PageText.Link(label: label, path: path, anchor: anchor, range: range + offset, target: target + offset)
    }
}

private func + (range: Range<Int>, offset: Int) -> Range<Int> { range.lowerBound + offset..<range.upperBound + offset }

/// A source's lines, without their ends (`\n` or `\r\n`): one after the last end too, empty.
enum SourceLines {
    static func ranges(in text: NSString) -> [Range<Int>] {
        var lines: [Range<Int>] = [], start = 0
        while true {
            let end = text.range(of: "\n", options: .literal, range: NSRange(location: start, length: text.length - start)).location
            guard end != NSNotFound else { break }
            lines.append(start..<(end > start && text.character(at: end - 1) == 0x0D ? end - 1 : end))
            start = end + 1
        }
        return lines + [start..<text.length]
    }

    /// How a text's lines end, for one put into it.
    static func end(of text: String) -> String { text.contains("\r\n") ? "\r\n" : "\n" }

    /// A text with each of its lines ended by `end`, however they were (`\r` alone too).
    static func ended(_ text: String, by end: String) -> String {
        var written = String.UnicodeScalarView(), wasReturn = false
        for scalar in text.unicodeScalars {
            if scalar == "\r" || scalar == "\n" && !wasReturn { written.append(contentsOf: end.unicodeScalars) } else if scalar != "\n" { written.append(scalar) }
            wasReturn = scalar == "\r"
        }
        return String(written)
    }
}
