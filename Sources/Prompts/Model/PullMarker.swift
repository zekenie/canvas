import Canvas
import Foundation

/// Where a pull's lines go in a page's text: `<!--pull:a3f9-->`, on a line of its own for lines, in a sentence for one value. Nobody sees
/// it: a card shows the lines, and `PulledText` puts them in what's written to disk or sent.
public struct PullMarker: Hashable, Sendable {
    /// The pull's: its formula's slot is `$pull:<id>`.
    public let id: String
    /// Where it is in the text, UTF-16.
    public let range: Range<Int>
    /// Its whole line and the line's end, where it's alone on one; nil in a sentence.
    public let line: Range<Int>?

    /// The marker of a pull, as a page's text has it.
    public static func text(_ id: String) -> String { "<!--pull:\(id)-->" }
    /// Where its formula is kept, among the page's.
    public static func slot(_ id: String) -> String { "$pull:\(id)" }
    /// The pull a slot is of.
    static func id(of slot: String) -> String { String(slot.drop { $0 != ":" }.dropFirst()) }

    /// What a page's text says it is in its kind's schema (`contentMediaType`), for a query to read its pulls as their words.
    static let mediaType = "text/x-canvas-page"

    private static let opening = "<!--pull:"
    private static let pattern = try! NSRegularExpression(pattern: "<!--pull:([A-Za-z0-9]+)-->")

    /// Every marker of a text, in order.
    public static func all(in text: String) -> [PullMarker] {
        guard text.contains(opening) else { return [] }
        let source = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            PullMarker(id: source.substring(with: match.range(at: 1)), range: match.range.location..<NSMaxRange(match.range), line: line(around: match.range, in: source))
        }
    }

    private static func line(around range: NSRange, in source: NSString) -> Range<Int>? {
        var start = range.location, end = NSMaxRange(range)
        while start > 0, isBlank(source.character(at: start - 1)) { start -= 1 }
        guard start == 0 || source.character(at: start - 1) == newline else { return nil }
        while end < source.length, isBlank(source.character(at: end)) { end += 1 }
        if end + 1 < source.length, source.character(at: end) == carriageReturn, source.character(at: end + 1) == newline { return start..<end + 2 }
        if end == source.length { return start..<end }
        return source.character(at: end) == newline ? start..<end + 1 : nil
    }

    private static let newline = unichar(0x0A), carriageReturn = unichar(0x0D)
    private static func isBlank(_ character: unichar) -> Bool { character == 0x20 || character == 0x09 }

    /// A text with each marker replaced: alone on a line, by a line each of what `lines` says (none takes the line out, as it had never been
    /// there); in a sentence, by the same with commas between. One of several lines (a whole card's words) ends each as the text does.
    public static func replaced(in text: String, by lines: (PullMarker) -> [String]) -> String { replaced(all(in: text), in: text, by: lines) }

    /// The same of one pull's marker alone.
    public static func replacing(_ pull: String, in text: String, by lines: [String]) -> String {
        replaced(all(in: text).filter { $0.id == pull }, in: text) { _ in lines }
    }

    /// The words of a line that are typed, its pulls left out: what a name that stays is made of, as a note's words may change after it.
    static func typed(in words: String) -> String {
        guard words.contains(opening) else { return words }
        return WrittenPulls(saying: words) { _ in [] }.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The marker as one in a sentence, whatever is round it.
    var inSentence: PullMarker { PullMarker(id: id, range: range, line: nil) }

    private static func replaced(_ markers: [PullMarker], in text: String, by lines: (PullMarker) -> [String]) -> String {
        markers.isEmpty ? text : WrittenPulls(markers, in: text, by: lines).text
    }
}

/// A page's text with each pull's words in it, and where they are: what's shown of it, and where a place in that is in the source.
public struct WrittenPulls: Sendable, Equatable {
    /// One marker, by where it was and where its words are, both UTF-16.
    private struct Pull: Sendable, Equatable {
        let id: String
        let marker: Range<Int>
        /// The source it took the place of, and what was put there: its line and the line's end, where it had one to itself.
        let taken: Range<Int>
        let put: Range<Int>
        let words: Range<Int>
    }

    public let text: String
    private let pulls: [Pull]

    /// `lines` says each marker's, as `PullMarker.replaced(in:by:)` puts them in.
    public init(_ text: String, by lines: (PullMarker) -> [String]) { self.init(PullMarker.all(in: text), in: text, by: lines) }

    /// The same of words out of a line of a page, a heading's or a field's: each marker is in a sentence, though it may be all there is of them,
    /// and a value's own lines run together.
    public init(saying words: String, by lines: (PullMarker) -> [String]) {
        self.init(PullMarker.all(in: words).map(\.inSentence), in: words) { marker in lines(marker).map { $0.components(separatedBy: .newlines).joined(separator: " ") } }
    }

    fileprivate init(_ markers: [PullMarker], in text: String, by lines: (PullMarker) -> [String]) {
        guard !markers.isEmpty else {
            (self.text, pulls) = (text, [])
            return
        }
        let source = text as NSString, written = NSMutableString(), ending = SourceLines.end(of: text)
        var pulls: [Pull] = [], at = 0
        for marker in markers {
            let taken = marker.line ?? marker.range
            written.append(source.substring(with: NSRange(at..<taken.lowerBound)))
            let start = written.length, found = lines(marker).map { SourceLines.ended($0, by: ending) }
            written.append(found.joined(separator: marker.line == nil ? ", " : ending))
            let end = written.length
            // The last line of a text without a line's end keeps having none.
            if let line = marker.line, !found.isEmpty, line.upperBound > marker.range.upperBound, source.character(at: line.upperBound - 1) == 0x0A { written.append(ending) }
            pulls.append(Pull(id: marker.id, marker: marker.range, taken: taken, put: start..<written.length, words: start..<end))
            at = taken.upperBound
        }
        written.append(source.substring(from: at))
        (self.text, self.pulls) = (written as String, pulls)
    }

    /// Where the pulls' words are in it, one for each marker, in order.
    public var spans: [PulledSpan] { pulls.map { PulledSpan(pull: $0.id, range: $0.words) } }

    /// The source of `words`, typed over this text in one change: a pull it left alone stays, and one it was made in is the words it has now. For
    /// words said as in a sentence.
    public func source(typed words: String) -> String {
        guard !pulls.isEmpty else { return words }
        let old = text as NSString, new = words as NSString, most = min(old.length, new.length)
        var before = 0, after = 0
        while before < most, old.character(at: before) == new.character(at: before) { before += 1 }
        while after < most - before, old.character(at: old.length - 1 - after) == new.character(at: new.length - 1 - after) { after += 1 }
        let written = NSMutableString(string: words)
        for pull in pulls.reversed() {
            let isBefore = pull.words.upperBound <= before
            guard isBefore || pull.words.lowerBound >= old.length - after else { continue }
            let start = pull.words.lowerBound + (isBefore ? 0 : new.length - old.length)
            written.replaceCharacters(in: NSRange(location: start, length: pull.words.count), with: PullMarker.text(pull.id))
        }
        return written as String
    }

    /// Where a range of it is in the source: of a pull's words, however few, their marker.
    public func source(of range: Range<Int>) -> Range<Int> {
        func place(_ offset: Int, isEnd: Bool) -> Int {
            guard let last = pulls.last(where: { isEnd ? $0.put.lowerBound < offset : $0.put.lowerBound <= offset }) else { return offset }
            if isEnd ? offset <= last.put.upperBound : offset < last.put.upperBound { return isEnd ? last.marker.upperBound : last.marker.lowerBound }
            return offset - last.put.upperBound + last.taken.upperBound
        }
        let from = place(range.lowerBound, isEnd: false)
        return from..<max(from, place(range.upperBound, isEnd: true))
    }
}

/// Writes a page's pulls out: its text as a folder has it and a model reads it, with no marker left in it.
public protocol PulledText: Sendable {
    func writtenOut(_ text: String, of page: ShapeID) -> String
}
