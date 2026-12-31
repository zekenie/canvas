import AppKit
import CoreText

/// How a pill takes a name wider than its line.
enum MentionFlow: Equatable {
    /// On one line, ending in "…": a value in a row, which is one line tall, and a one-line field.
    case cut
    /// With the words it's among: broken where text breaks, in as many pieces as the line needs. How the canvas
    /// draws text, and measures it.
    case words
    /// The same, in text being edited: in as many characters as it's made with (nil: the most its name breaks into),
    /// however wide the line, however big the letters and whatever its shape is called by then. A text view's steps of
    /// undo hold places in its text, so a pill never takes another character, or gives one back, but by an edit. A
    /// piece with nothing to show is as wide as nothing.
    case edited(count: Int?)
}

/// The rest of a pill too wide for its line: a character of the text (U+FFFC) for each piece after the first, which is
/// the mention's own (`MentionAttachment`). Text breaks between two attachments as it does between words, in string
/// drawing and TextKit 2 alike, so a pill in pieces flows with the words around it, on lines as tall as they were. It
/// names nothing itself: what reads the text for its mentions reads each once, by its first piece.
@MainActor
public final class MentionContinuation: NSTextAttachment {
    /// The mention it goes on.
    public private(set) weak var head: MentionAttachment?
    /// Its place among its pill's pieces: 1 for the one after the first.
    public let index: Int

    init(of head: MentionAttachment, index: Int) {
        self.head = head
        self.index = index
        super.init(data: nil, ofType: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// A character of a host's own thing that's in several, as a pill's name is: one thing to the person, which the caret steps over and an
/// edit takes whole (`keepingPillsWhole`, `steppingOverPills`).
@MainActor
public protocol AttachmentPiece: NSTextAttachment {
    /// Its place among the thing's characters, from 0, and how many they are.
    var index: Int { get }
    var length: Int { get }
}

/// Where a pill's name breaks, and what each of its pieces says.
@MainActor
public enum MentionPieces {
    /// A name in pieces, in order.
    struct Broken: Equatable {
        var pieces: [String]
        /// Whether a word of it is on two lines, or cut: it's wider than the line.
        var breaksWord = false
    }

    /// The name's words, as text breaks between them, each with the space after it: never none.
    public static func words(of label: String) -> [String] {
        let text = label as NSString
        guard text.length > 0 else { return [""] }
        let tokens = CFStringTokenizerCreate(nil, text, CFRange(location: 0, length: text.length), kCFStringTokenizerUnitLineBreak, nil)
        var words: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(tokens).isEmpty {
            let range = CFStringTokenizerGetCurrentTokenRange(tokens)
            words.append(text.substring(with: NSRange(location: range.location, length: range.length)))
        }
        return words.isEmpty ? [label] : words
    }

    /// The most pieces a name is broken into: one for each word, and more for a word so long that a narrow line or big
    /// letters would break it.
    static func most(in label: String) -> Int { most(in: words(of: label)) }

    private static func most(in words: [String]) -> Int {
        var count = 0
        for word in words { count += max(1, (word.utf16.count + MentionStyle.longWord - 1) / MentionStyle.longWord) }
        return min(count, MentionStyle.mostPieces)
    }

    /// The name on lines `line` wide: a piece for each word, one wider than the line broken in it as text breaks one.
    /// `lead` is the room its symbol takes in the first piece, `end` the room after the last. No more than `count`
    /// pieces, if given, else than `most(in:)`: past that, those that are shortest together are one.
    static func broken(_ label: String, font: NSFont, line: CGFloat, lead: CGFloat, end: CGFloat, count: Int?) -> Broken {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let words = words(of: label)
        var broken = Broken(pieces: [])
        for (index, word) in words.enumerated() {
            var rest = word
            while true {
                let room = line - (broken.pieces.isEmpty ? lead : 0)
                let shown = trimmed(rest)
                let width = ceil((shown as NSString).size(withAttributes: attributes).width)
                guard width + (index == words.count - 1 ? end : 0) > room, shown.count > 1 else { break }
                broken.breaksWord = true
                // At least a letter, and never the whole word: what's after it would have no room.
                let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: shown, attributes: attributes))
                let fits = CTTypesetterSuggestClusterBreak(setter, 0, Double(max(0, room)))
                let text = shown as NSString
                let first = text.rangeOfComposedCharacterSequence(at: 0).length
                let last = text.rangeOfComposedCharacterSequence(at: text.length - 1).location
                let cut = min(max(fits, first), last)
                broken.pieces.append(text.substring(to: cut))
                rest = (rest as NSString).substring(from: cut)
            }
            broken.pieces.append(rest)
        }
        let most = max(1, count ?? most(in: words))
        guard broken.pieces.count > most else { return broken }
        var lengths = broken.pieces.map(\.utf16.count)
        while broken.pieces.count > most {
            let together: [Int] = zip(lengths, lengths.dropFirst()).map { $0 + $1 }
            let shortest = together.indices.min { together[$0] < together[$1] } ?? 0
            broken.pieces[shortest] += broken.pieces.remove(at: shortest + 1)
            lengths[shortest] += lengths.remove(at: shortest + 1)
        }
        return broken
    }

    /// Whether a name has letters of a script written from the right (Hebrew, Arabic and those beside them in Unicode).
    /// Such a name is never in pieces: a piece is a character with no direction, its symbol and its round end at its left.
    static func isFromTheRight(_ label: String) -> Bool {
        label.unicodeScalars.contains { scalar in
            guard scalar.value >= 0x590 else { return false }
            return switch scalar.value {
            case 0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFE, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
            default: false
            }
        }
    }

    /// What keeps a pill's pieces in their name's order, from the left, in a paragraph written from the right.
    static let fromTheLeft: [Int] = [NSWritingDirection.leftToRight.rawValue | NSWritingDirectionFormatType.embedding.rawValue]

    /// A piece without the space after it, which has no letter to show.
    static func trimmed(_ piece: String) -> String {
        guard piece.last?.isWhitespace == true else { return piece }
        var piece = Substring(piece)
        while piece.last?.isWhitespace == true { piece.removeLast() }
        return String(piece)
    }

    // MARK: Ranges

    /// Ranges of a text whose mentions are each one character (what a `MentionReading` answers) as ranges of `string`,
    /// where one in pieces is several: a mention's character is all its pieces.
    static func ranges(_ ranges: [NSRange], in string: NSAttributedString) -> [NSRange] {
        // Each mention in pieces: where it is as one character, and how many more it takes.
        var mentions: [(location: Int, more: Int)] = []
        var more = 0
        string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, range, _ in
            guard let pill = value as? MentionAttachment, pill.length > 1 else { return }
            mentions.append((range.location - more, pill.length - 1))
            more += pill.length - 1
        }
        guard !mentions.isEmpty else { return ranges }
        return ranges.map { range in
            guard range.location != NSNotFound else { return range }
            var start = range.location, end = NSMaxRange(range)
            for mention in mentions {
                guard mention.location < NSMaxRange(range) else { break }
                if mention.location < range.location { start += mention.more }
                end += mention.more
            }
            return NSRange(location: start, length: end - start)
        }
    }
}

extension NSAttributedString {
    /// The mention whose character, or one of whose pieces, is at `location`, and all of its characters.
    @MainActor
    public func mention(at location: Int) -> (pill: MentionAttachment, range: NSRange)? {
        guard location >= 0, location < length else { return nil }
        let value = attribute(.attachment, at: location, effectiveRange: nil)
        let start: Int, pill: MentionAttachment
        switch value {
        case let head as MentionAttachment: (start, pill) = (location, head)
        case let piece as MentionContinuation:
            guard let head = piece.head, location >= piece.index else { return nil }
            (start, pill) = (location - piece.index, head)
        default: return nil
        }
        return (pill, NSRange(location: start, length: min(pill.length, length - start)))
    }

    /// Its characters with each pill's pieces as one: the offsets a `MentionReading`, `lineRects(of:)` and the text's
    /// own runs count in.
    @MainActor
    public var foldingPills: String {
        let folded = NSMutableString(string: string)
        var pieces: [NSRange] = []
        enumerateAttribute(.attachment, in: NSRange(location: 0, length: length)) { value, range, _ in
            if value is MentionContinuation { pieces.append(range) }
        }
        for range in pieces.reversed() { folded.deleteCharacters(in: range) }
        return folded as String
    }

    /// The characters of the thing one of whose is at `location`: a pill's, or a host's (`AttachmentPiece`).
    @MainActor
    public func thing(at location: Int) -> NSRange? {
        if let mention = mention(at: location) { return mention.range }
        guard location >= 0, location < length, let piece = attribute(.attachment, at: location, effectiveRange: nil) as? any AttachmentPiece,
              location >= piece.index else { return nil }
        return NSRange(location: location - piece.index, length: min(piece.length, length - location + piece.index))
    }

    /// A range with any pill it has part of whole in it.
    @MainActor
    public func keepingPillsWhole(_ range: NSRange) -> NSRange {
        guard range.location != NSNotFound, range.length > 0 else { return range }
        var whole = range
        if let first = thing(at: range.location) { whole = NSUnionRange(whole, first) }
        if let last = thing(at: NSMaxRange(range) - 1) { whole = NSUnionRange(whole, last) }
        return whole
    }

    /// A selection asked for in place of `old`, with neither end inside a pill. By the keys, an end goes on the way it was
    /// going, to the pill's far side, so a step over a pill is one press and a selection drawn back from one leaves it; by
    /// the pointer, a selection that reaches into a pill has it.
    @MainActor
    public func steppingOverPills(_ range: NSRange, from old: NSRange, isPointing: Bool) -> NSRange {
        guard range.location != NSNotFound else { return range }
        /// The pill a place between two characters is inside of.
        func pill(around place: Int) -> NSRange? {
            guard let found = thing(at: place), found.location < place else { return nil }
            return found
        }
        let end = NSMaxRange(range), oldEnd = NSMaxRange(old)
        guard range.length > 0 else {
            guard let inside = pill(around: end) else { return range }
            return NSRange(location: end > old.location ? NSMaxRange(inside) : inside.location, length: 0)
        }
        var from = range.location, to = end
        if let inside = pill(around: from) {
            let leaves = !isPointing && end == oldEnd && from > old.location
            from = leaves ? NSMaxRange(inside) : inside.location
        }
        if let inside = pill(around: to) {
            let leaves = !isPointing && range.location == old.location && to < oldEnd
            to = leaves ? inside.location : NSMaxRange(inside)
        }
        return NSRange(location: min(from, to), length: max(0, to - from))
    }
}

extension MentionStyle {
    /// A word this long, in UTF-16, may be broken in two in a text being edited, one twice as long in three, and so on:
    /// about what the biggest of a note's letters hold on its line beside a pill's symbol.
    static let longWord = 10
    /// The most pieces a name is in: more than the words of any title (`TitleProperty.maxLength`, 80 characters) but one
    /// in a script that breaks after every letter, whose pieces are then a few letters each.
    static let mostPieces = 32
}
