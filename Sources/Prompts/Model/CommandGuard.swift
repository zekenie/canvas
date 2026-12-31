import Canvas
import Foundation

/// Claude Code runs some lines it finds in a skill: ``!`…` `` at a line's start or after a space, and what's in a fence opened with
/// ```` ```! ````; and front matter can name more (`hooks`). Text from the board is never written out so that it's one of those: a pull's line
/// is left out, and a note or an answer is taken into a page with a space where it would run (`defused`). What the person typed is theirs, and
/// stays. It's line by line: of a note of several, only the line that would run stays out, and a block of code the note opens and closes is
/// written whole.
public enum CommandGuard {
    /// A pulled line that was left out.
    public struct LeftOut: Sendable, Equatable {
        public let pull: String
        /// Which of the pull's lines, from 0, counted as they're read: a note's words are several.
        public let line: Int
    }

    /// A page as its folder may hold it.
    public struct Page: Sendable, Equatable {
        public let text: String
        public let pulled: [PulledSpan]
        public let leftOut: [LeftOut]
    }

    private struct Item {
        let marker: PullMarker
        let line: Int
        let range: Range<Int>
    }

    /// One line of a pull as a page has it, and which of its values it's of.
    private struct Line {
        let text: String
        let value: Int
    }

    /// A line that opens or closes a fence: its three marks or more, and what follows them.
    private static let fence = try! NSRegularExpression(pattern: #"^(?:[^\S\r\n]|[\x{FEFF}>*+-])*(?:\d+[.)][^\S\r\n]*)?(`{3,}|~{3,})(.*)$"#)

    /// The fence left open by some lines, and those of a block that both opened and closed among them.
    private static func fenced(_ lines: [String]) -> (open: Bool, whole: Set<Int>) {
        var opened: (mark: Character, count: Int, at: Int)?, whole: Set<Int> = []
        for (index, line) in lines.enumerated() {
            guard let match = fence.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) else { continue }
            let marks = (line as NSString).substring(with: match.range(at: 1))
            let after = (line as NSString).substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            if let open = opened {
                if marks.first == open.mark, marks.count >= open.count, after.isEmpty {
                    whole.formUnion(open.at...index)
                    opened = nil
                }
            } else if !after.hasPrefix("!"), !(marks.first == "`" && after.contains("`")) {
                opened = (marks.first!, marks.count, index)
            }
        }
        return (opened != nil, whole)
    }

    /// Words from the board that aren't a pull's, a note's or an answer's, as a page takes them: nothing of them is left out, and where they
    /// would run something there's a space, so they read the same and don't.
    static func defused(_ words: String) -> String {
        words.replacingOccurrences(of: "```!", with: "``` !")
            .replacingOccurrences(of: #"(?<![^\s\x{FEFF}])!`"#, with: "! `", options: .regularExpression)
    }

    /// `pulls` says each marker's lines, as `PullMarker.replaced` has them. A value in front matter is quoted where the words need it
    /// (`FrontValues`), so `pulled` says where they are in the page before that.
    public static func write(_ text: String, pulls: (PullMarker) -> [String]) -> Page {
        let front = FrontValues(of: text), text = front.plain(text), markers = PullMarker.all(in: text)
        guard !markers.isEmpty else { return Page(text: text, pulled: [], leftOut: []) }
        let ending = SourceLines.end(of: text)
        let lines = markers.map { marker in
            pulls(marker).enumerated().flatMap { value, said in
                let said = SourceLines.ended(said, by: ending)
                return (marker.line == nil ? [said] : said.components(separatedBy: ending)).map { Line(text: $0, value: value) }
            }
        }
        // A block of code that a value of a block pull holds whole is written, where the page isn't in one there already.
        let isClear = markers.map { !fenced((text as NSString).substring(to: ($0.line ?? $0.range).lowerBound).components(separatedBy: ending)).open }
        var out: [Set<Int>] = markers.map { _ in [] }
        // Leaving one out joins what was around it, so it's looked at again until nothing more goes.
        while true {
            let (written, items, starts) = assemble(text, markers, lines, without: out)
            var whole: Set<Int> = []
            for (index, marker) in markers.enumerated() where marker.line != nil && isClear[index] {
                for of in Dictionary(grouping: items.filter { $0.marker == marker }, by: { lines[index][$0.line].value }).values {
                    for at in fenced(of.map { lines[index][$0.line].text }).whole { whole.insert(of[at].range.lowerBound) }
                }
            }
            let found = commands(in: written, but: whole), matter = FrontMatter(written)?.range
            let guilty = items.indices.filter { index in
                let item = items[index]
                // In front matter a value may be pulled, never a line.
                if let matter, matter.overlaps(item.range),
                   item.marker.line != nil || lines[markers.firstIndex(of: item.marker)!][item.line].text.contains(where: \.isNewline) { return true }
                // The character before is part of it: a pulled space is what makes a typed "!" start a command.
                return found.contains { $0.lowerBound - 1 < item.range.upperBound && item.range.lowerBound < $0.upperBound }
            }
            guard !guilty.isEmpty else {
                let pulled = markers.indices.map { index in
                    let end = items.last { $0.marker == markers[index] }?.range.upperBound
                    return PulledSpan(pull: markers[index].id, range: starts[index]..<(end ?? starts[index]))
                }
                let leftOut = markers.indices.flatMap { index in out[index].sorted().map { LeftOut(pull: markers[index].id, line: $0) } }
                return Page(text: front.quoted(written, spans: pulled), pulled: pulled, leftOut: leftOut)
            }
            for index in guilty {
                if let marker = markers.firstIndex(of: items[index].marker) { out[marker].insert(items[index].line) }
            }
        }
    }

    /// The text with its markers replaced, where each line of a pull landed in it, and where each marker was.
    private static func assemble(_ text: String, _ markers: [PullMarker], _ lines: [[Line]], without out: [Set<Int>]) -> (String, [Item], starts: [Int]) {
        let source = text as NSString, written = NSMutableString(), ending = SourceLines.end(of: text)
        var items: [Item] = [], starts: [Int] = [], at = 0
        for (index, marker) in markers.enumerated() {
            let range = marker.line ?? marker.range
            written.append(source.substring(with: NSRange(at..<range.lowerBound)))
            starts.append(written.length)
            var count = 0, value = -1, isItem = false, hasBegun = false
            for (line, found) in lines[index].enumerated() {
                if found.value != value { (value, isItem, hasBegun) = (found.value, found.text.hasPrefix("- "), false) }
                if out[index].contains(line) { continue }
                if count > 0 { written.append(marker.line == nil ? ", " : ending) }
                let start = written.length
                // A list item whose first line stayed out is an item still.
                written.append(!hasBegun && isItem && found.text.hasPrefix("  ") ? "- " + found.text.dropFirst(2) : found.text)
                hasBegun = true
                items.append(Item(marker: marker, line: line, range: start..<written.length))
                count += 1
            }
            // The last line of a text without a line's end keeps having none (`PullMarker.replaced`).
            if let line = marker.line, count > 0, line.upperBound > marker.range.upperBound, source.character(at: line.upperBound - 1) == 0x0A {
                written.append(ending)
            }
            at = range.upperBound
        }
        written.append(source.substring(from: at))
        return (written as String, items, starts)
    }

    /// A command after a space or a line's start, open or closed; a fence that runs, to where it closes; and any line that opens or closes a
    /// fence, which a pulled line must not do.
    private static let patterns = [
        #"(?<![^\s\x{FEFF}])(?=(!`[^`]*`?))"#,
        #"(?=(```!(?:[\s\S]*?```|[\s\S]*)))"#,
        #"(?m)^(?=((?:[^\S\r\n]|[\x{FEFF}>*+-])*(?:\d+[.)][^\S\r\n]*)?(?:```|~~~)))"#,
    ].map { try! NSRegularExpression(pattern: $0) }

    /// Where a text would run something, or fence it, UTF-16; `but` are the starts of lines whose fence is let be.
    static func commands(in text: String, but allowed: Set<Int> = []) -> [Range<Int>] {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        return patterns.enumerated().flatMap { index, pattern in
            pattern.matches(in: text, range: whole).compactMap { match in
                let found = match.range(at: 1)
                return index == patterns.count - 1 && allowed.contains(found.location) ? nil : found.location..<NSMaxRange(found)
            }
        }
    }
}

/// Where a pull's lines are in a page as it was written, UTF-16: what a change made to them in the folder is told by. One for each marker of the
/// page, in order; empty, where it was, for a pull that came to nothing.
public struct PulledSpan: Codable, Sendable, Equatable {
    public let pull: String
    public let range: Range<Int>
}

/// A file's pulls written out for its folder, and for a run: what each last came to, less what would run a command.
public struct GuardedPulls: PulledText {
    public let kept: KeptPulls

    public init(_ kept: KeptPulls) { self.kept = kept }

    func page(_ text: String, of page: ShapeID) -> CommandGuard.Page {
        CommandGuard.write(text) { kept[$0.id, on: page]?.map(\.text) ?? [] }
    }

    public func writtenOut(_ text: String, of page: ShapeID) -> String { self.page(text, of: page).text }
}
