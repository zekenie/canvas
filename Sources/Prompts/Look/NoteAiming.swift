import AppKit
import Canvas
import Geometry
import Mentions
import Palette

// A note dragged over words: where in them it would go, how that's marked, what the pointer says of it, and the spaces it goes in with. The same on
// a page and on a prompt, whatever it becomes there.

/// The words and the look of it.
@MainActor
enum NoteAiming {
    /// The steps.
    static let useNote = "Use Note", swapNote = "Swap Note"
    static func fill(_ name: String) -> String { "Fill \(name)" }
    /// What the pointer says. Names as `CanvasEditor.saidName` has them.
    static func use(_ names: [String], areNotes: Bool = true) -> String { "Use \(names.count == 1 ? names[0] : "\(names.count) \(areNotes ? "notes" : "cards")") here" }
    static func swap(_ was: String, for name: String, in places: Int = 1) -> String {
        "Swap \(was) for \(name)" + (places > 1 ? " in \(places) places" : "")
    }

    /// Room under the pointer for what's said there, over the notes carried below it.
    static let captionRoom: CGFloat = 24
    static let caretWidth: CGFloat = 2
    /// Between a caret under a card's last line and the card's edge: with less, a line across the foot stands for it.
    static let caretMargin: CGFloat = 3
    static let blank = NSColor(name: nil) { NSColor.systemBlue.withAlphaComponent($0.isDark ? 0.4 : 0.28) }

    private static let marked = try! NSRegularExpression(pattern: #"^\s*(?:(?:[-*+]|\d+[.)]|#{1,6}|>)\s+)?"#)

    /// Where on a line words may go: where its words start, and after each, but never in what's held together: code, a blank or a pill.
    static func places(in line: String, held: [Range<Int>]) -> [Int] {
        let text = line as NSString
        let start = marked.firstMatch(in: line, range: NSRange(location: 0, length: text.length))?.range.length ?? 0
        func isSpace(_ at: Int) -> Bool { text.character(at: at) == 0x20 || text.character(at: at) == 0x09 }
        let ends = (start..<text.length + 1).filter { $0 > start && !isSpace($0 - 1) && ($0 == text.length || isSpace($0)) }
        return ([start] + ends).filter { place in !held.contains { $0.lowerBound < place && place < $0.upperBound } }
    }

    /// The letter a caret at a place of a line stands by, and whether it's after it; nil on a line with none.
    static func letter(by place: Int, of length: Int) -> (at: Int, isAfter: Bool)? {
        place < length ? (place, false) : length > 0 ? (length - 1, true) : nil
    }

    /// A caret at `x` on a row of words, as tall as its letters are and on their baseline: they stand at its foot, whatever room is over them.
    static func caret(at x: CGFloat, on row: CGRect, in font: NSFont) -> CGRect {
        let height = ceil(font.ascender - font.descender)
        return CGRect(x: x, y: row.maxY - height, width: caretWidth, height: height)
    }

    /// The place whose caret is nearest: on the line the pointer is on, before any other.
    static func nearest(_ point: CGPoint, of places: [(at: Int, caret: CGRect)]) -> (at: Int, caret: CGRect)? {
        places.min { a, b in
            func away(_ rect: CGRect) -> (CGFloat, CGFloat) { (max(0, rect.minY - point.y, point.y - rect.maxY), abs(rect.midX - point.x)) }
            return away(a.caret) < away(b.caret)
        }
    }

    /// What goes round names put into words, and between several: alone on a line each is a line, several a list; in a sentence they're spaced as
    /// words, several with commas. `before` and `after` are the letters either side; nil where the words begin or end.
    nonisolated static func round(before: Character?, after: Character?, count: Int) -> (lead: String, between: String, tail: String) {
        if before?.isNewline != false, after?.isNewline != false { return count > 1 ? ("- ", "\n- ", "") : ("", "", "") }
        return (before.map { !$0.isWhitespace } == true ? " " : "", ", ", after.map { !$0.isWhitespace && !$0.isPunctuation } == true ? " " : "")
    }
}

/// What letting go would do, as it's shown: a caret, a line across, or the blanks it fills.
struct NoteAimMark {
    /// The card whose words they are: with nothing it would take there, nothing's shown.
    let card: ShapeID
    /// In world units.
    var mark: [CGRect]
    var isBlank = false
    var said: String?
    /// The pointer, in world units.
    var at: CGPoint
}

struct NoteAimOverlay: CanvasOverlay {
    let aim: @MainActor @Sendable (CanvasEditor) -> NoteAimMark?
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard editor.session != nil, let aim = aim(editor), editor.hintedShapeID == aim.card else { return }
        let camera = editor.camera
        (aim.isBlank ? NoteAiming.blank : NSColor.controlAccentColor).setFill()
        for rect in aim.mark {
            let corner = camera.toView(rect.origin), end = camera.toView(CGPoint(x: rect.maxX, y: rect.maxY))
            var shown = CGRect(x: corner.x, y: corner.y, width: end.x - corner.x, height: end.y - corner.y)
            // As thin at any zoom, whichever way it goes.
            if !aim.isBlank, rect.width > rect.height { shown.size.height = NoteAiming.caretWidth } else if !aim.isBlank { shown.size.width = NoteAiming.caretWidth }
            let radius = min(PageStyle.blockRadius, min(shown.width, shown.height) / 2)
            NSBezierPath(roundedRect: shown, xRadius: radius, yRadius: radius).fill()
        }
        guard let words = aim.said else { return }
        let point = camera.toView(aim.at)
        CardPiece.caption(words).draw(at: CGPoint(x: (point.x + PromptStyle.pointerGap.width).rounded(), y: (point.y + PromptStyle.pointerGap.height).rounded()))
    }
}

extension MentionText {
    /// Its runs before a letter, and from it; a pill is one letter.
    private func parted(at place: Int) -> (head: [MentionRun], tail: [MentionRun]) {
        var left = max(0, place), head: [MentionRun] = []
        for (index, run) in runs.enumerated() {
            let length = if case .text(let words) = run { words.utf16.count } else { 1 }
            guard left < length else {
                head.append(run)
                left -= length
                continue
            }
            guard left > 0, case .text(let words) = run else { return (head, Array(runs[index...])) }
            let letters = words as NSString
            return (head + [.text(letters.substring(to: left))], [.text(letters.substring(from: left))] + runs[(index + 1)...])
        }
        return (head, [])
    }

    /// The words with each of some pieces put in at a letter of them, spaced as words are (`NoteAiming.round`); or in the place of the pill there.
    func putting(_ pieces: [[MentionRun]], at place: Int, overPill: Bool = false) -> MentionText {
        /// A pill is a word.
        func letter(_ run: MentionRun?, last: Bool) -> Character? {
            switch run {
            case .text(let words): last ? words.last : words.first
            case .mention: "@"
            case nil: nil
            }
        }
        let head = parted(at: place).head, tail = overPill ? parted(at: place + 1).tail : parted(at: place).tail
        let round = overPill ? (lead: "", between: ", ", tail: "") : NoteAiming.round(before: letter(head.last, last: true), after: letter(tail.first, last: false), count: pieces.count)
        let put = pieces.enumerated().flatMap { index, piece in (index > 0 ? [.text(round.between)] : []) + piece }
        return MentionText(head + [.text(round.lead)] + put + [.text(round.tail)] + tail)
    }
}

#if DEBUG
/// What letting go would do, in words: what tests hold it to.
public struct NoteAimInWords: Equatable {
    public let said: String?
    /// How many places it's marked at, and whether they're words that are taken, not a caret.
    public let marks: Int
    public let isTaking: Bool

    init(_ aim: NoteAimMark) { (said, marks, isTaking) = (aim.said, aim.mark.count, aim.isBlank) }
}
#endif
