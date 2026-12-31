import Foundation

/// A part of a page whose text is edited on its own.
public enum PageChunk: Hashable, Sendable {
    /// The whole page: under the fields, where the page is `SKILL.md`.
    case whole
    /// What's before the first heading of a folded page.
    case preamble
    /// A heading's own lines, to the next heading, by its place among the headings.
    case section(Int)
}

/// What typing does to a page's source, apart from the text view it's typed in.
public enum PageEdits {
    /// A change to a line: what's taken out, and what goes there.
    public struct Change: Equatable, Sendable {
        public let replacing: Range<Int>
        public let with: String
        public init(replacing: Range<Int>, with: String) {
            self.replacing = replacing
            self.with = with
        }
    }

    /// Return at `caret` (UTF-16) of a line: in a list, the next item, marked as this one is; on an item with nothing in it, the end of the
    /// list. In code, the next line starts as far in as this one.
    public static func newline(after line: String, at caret: Int, isCode: Bool = false) -> Change {
        let plain = Change(replacing: caret..<caret, with: "\n")
        if isCode {
            let indent = String(line.prefix { $0 == " " || $0 == "\t" })
            return Change(replacing: caret..<caret, with: "\n" + (caret >= indent.utf16.count ? indent : ""))
        }
        guard let marker = ListMarker(line), caret >= marker.length else { return plain }
        guard marker.length < line.utf16.count else { return Change(replacing: 0..<caret, with: "") }
        return Change(replacing: caret..<caret, with: "\n" + marker.next)
    }

    /// A page with `words` at its end, a blank line between, every byte before them as it was. The page's last line ends if it did.
    public static func appending(_ words: String, to source: String) -> String {
        let end = SourceLines.end(of: source), words = SourceLines.ended(words, by: end)
        guard !words.isEmpty else { return source }
        guard !source.isEmpty else { return words + (words.hasSuffix(end) ? "" : end) }
        let endsLine = source.hasSuffix(end), between = source.hasSuffix(end + end) ? "" : endsLine ? end : end + end
        return source + between + words + (endsLine && !words.hasSuffix(end) ? end : "")
    }

    /// The start of a list item's line: its indent, its mark and the space after it, and a box to tick if it has one.
    public struct ListMarker: Equatable, Sendable {
        /// UTF-16, from the line's start to where the item's words are.
        public let length: Int
        /// What starts the item after this one.
        public let next: String

        public init?(_ line: String) {
            let text = line as NSString
            guard let match = Self.pattern.firstMatch(in: line, range: NSRange(location: 0, length: text.length)) else { return nil }
            length = match.range.length
            let indent = text.substring(with: match.range(at: 1)), space = text.substring(with: match.range(at: 3))
            var mark = text.substring(with: match.range(at: 2))
            if let number = Int(mark.dropLast()) { mark = "\(number + 1)\(mark.suffix(1))" }
            next = indent + mark + space + (match.range(at: 4).location == NSNotFound ? "" : "[ ] ")
        }

        private static let pattern = try! NSRegularExpression(pattern: "^([ \\t]*)([-*+]|\\d{1,9}[.)])([ \\t]+|$)(\\[[ xX]\\](?:[ \\t]+|$))?")
    }

    /// A page's source cut around the part edited.
    public struct Chunk: Equatable, Sendable {
        public let prefix: String
        public let text: String
        public let suffix: String
        /// What goes between the prefix and a text that isn't empty, where the prefix ends no line.
        let join: String
        /// What goes between a text that isn't empty and the suffix, where the part had no line of its own.
        let after: String
        /// What ends an empty last line typed where the source ended, as a text's last line end is no line; empty for a section, whose last empty
        /// lines are no words of it.
        let last: String

        /// The line of the source the part starts on: where it has none of its own, the one it gets once typed on.
        public var line: Int { prefix.utf8.reduce(join.isEmpty ? 0 : 1) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 } }

        /// How many lines the part has holding `text`: none where it's empty and the source has no line for it.
        public func lines(holding text: String) -> Int { text.isEmpty && !after.isEmpty ? 0 : SourceLines.ranges(in: text as NSString).count }

        /// The same cut with other source before the part: a field written above it.
        public func moved(to prefix: String) -> Chunk { Chunk(prefix: prefix, text: text, suffix: suffix, join: join, after: after, last: last) }

        /// The source with `text` in the part's place: every other byte as it was. What's typed is there when the typing ends, an empty last line too.
        public func spliced(_ text: String) -> String {
            guard !text.isEmpty else { return prefix + suffix }
            return prefix + join + text + after + (suffix.isEmpty && text.utf8.last == UInt8(ascii: "\n") ? last : "") + suffix
        }
    }

    /// The part `chunk` of a source. `SKILL.md`'s whole is what's under its front matter and the blank line after that; a page's last line
    /// end is left out of what's edited, and so are the blank lines before the next heading.
    public static func chunk(_ chunk: PageChunk, of source: String, isMain: Bool) -> Chunk {
        let text = source as NSString
        var start = 0, end = text.length
        switch chunk {
        case .whole:
            if isMain, let matter = FrontMatter(source), matter.problem == nil {
                start = matter.range.upperBound
                if let blank = lineEnd(in: text, at: start) { start += blank }
            }
            if end > start, text.character(at: end - 1) == 0x0A {
                end -= end > start + 1 && text.character(at: end - 2) == 0x0D ? 2 : 1
            }
        case .preamble, .section:
            let page = PageText(source)
            var next = 0
            if case .section(let index) = chunk, page.headings.indices.contains(index) {
                let line = page.headings[index].line
                start = line.upperBound + (lineEnd(in: text, at: line.upperBound) ?? 0)
                next = index + 1
            } else {
                start = FrontMatter(source).map { $0.problem == nil && isMain ? $0.range.upperBound : 0 } ?? 0
            }
            end = page.headings.indices.contains(next) ? page.headings[next].line.lowerBound : text.length
            // Past the blank lines it starts with, where there are words after them: they're the space under the heading, not typed in.
            var words = start
            while words < end {
                let line = text.lineRange(for: NSRange(location: words, length: 0))
                guard text.substring(with: line).allSatisfy(\.isWhitespace) else {
                    start = words
                    break
                }
                words = NSMaxRange(line)
            }
            // Back over the line ends, and the blank lines between them.
            while end > start {
                let line = text.lineRange(for: NSRange(location: end - 1, length: 0))
                guard line.location >= start, text.substring(with: line).allSatisfy(\.isWhitespace) else { break }
                end = line.location
            }
            if end > start, text.character(at: end - 1) == 0x0A {
                end -= end > start + 1 && text.character(at: end - 2) == 0x0D ? 2 : 1
            }
        }
        start = min(start, end)
        let prefix = text.substring(to: start)
        let ending = SourceLines.end(of: source)
        return Chunk(prefix: prefix, text: text.substring(with: NSRange(location: start, length: end - start)), suffix: text.substring(from: end),
                     join: prefix.isEmpty || prefix.utf8.last == UInt8(ascii: "\n") ? "" : ending,
                     // An empty section has no line to type on before the next heading: what's typed gets one.
                     after: chunk != .whole && start == end && end < text.length ? ending : "", last: chunk == .whole ? ending : "")
    }

    /// The length of the line end at `offset`, if one is there.
    private static func lineEnd(in text: NSString, at offset: Int) -> Int? {
        if offset < text.length, text.character(at: offset) == 0x0A { return 1 }
        if offset + 1 < text.length, text.character(at: offset) == 0x0D, text.character(at: offset + 1) == 0x0A { return 2 }
        return nil
    }
}
