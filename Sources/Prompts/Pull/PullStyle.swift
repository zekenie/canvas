import AppKit
import Palette

/// Pulled lines, as they stand on a page and as `=` asks for them. World units.
@MainActor
enum PullStyle {
    nonisolated static let caption = "pulled lines"
    /// From how far out what's said under lines can still be read.
    static let readZoom: CGFloat = 0.6
    /// The most lines a card shows of one pull.
    static let shownLines = 8
    static let inset: CGFloat = 6
    /// Round a block of them: clear of the line above, and in the purple over the first line's letters and under the last's, which stand low
    /// in their lines.
    static let blockMargin: CGFloat = 3
    static let blockTop: CGFloat = 2
    static let blockBottom: CGFloat = 5
    /// Between two cards pulled in whole.
    static let cardGap: CGFloat = 4
    static let radius: CGFloat = 5
    /// Beside a value in a sentence.
    static let inlineInset: CGFloat = 4
    /// The characters a value in a sentence takes of its text, one for each word: past this many words the shortest neighbors are one.
    static let flowCharacters = 64
    /// Over what's said under the lines.
    static let captionGap: CGFloat = 2
    /// Under the line the pointer, or its note, is on.
    static let litFill = NSColor(name: nil) { NSColor.systemPurple.withAlphaComponent($0.isDark ? 0.5 : 0.3) }
    /// Under words that are another's than their note's: orange, as a note is yellow.
    static let changedFill = NSColor(name: nil) { NSColor.systemOrange.withAlphaComponent($0.isDark ? 0.42 : 0.45) }

    static let leftOut = "Left out: it would run a command"
    static let pulled = "Pulled lines"
    static let editFormula = "Edit Formula"
    /// How far over the lines the middle of their formula's field is, in view points, as the field is as tall at every zoom: half of it, and a gap.
    static let formulaRise: CGFloat = 17
    static let goToNote = "Go to Note"
    static let keepAsText = "Keep as Text"
    static let remove = "Remove"
    static let removeStep = "Remove Pulled Lines"
    static let listName = "What to pull in"
    static let useAnother = "Use Another Note…"
    static let nameField = "Note"
    /// Of a note whose last words were `last`: one that went by the first of them has no title.
    static func deleted(_ name: String, last: String) -> String { "\(said(name, last: last)) was deleted" }
    /// Of a note that went with a copy to a file that never had it.
    static func notHere(_ name: String, last: String) -> String { "\(said(name, last: last)) isn't in this file" }
    private static func said(_ name: String, last: String) -> String { NamedNote.said(name, isTitle: name.isEmpty || !last.hasPrefix(name)) }
    /// How long a note's name is left alone before it's taken for typed.
    static let namingRest: Duration = .milliseconds(800)
    /// The list at a `=`.
    static let listWidth: CGFloat = 260
    static let listRowHeight: CGFloat = 24
    static let listRows = 4
    /// Words longer than this are a sentence with a `=` in it.
    static let mostWords = 200
    /// The box round the words being typed or worked out.
    static let boxInset: CGFloat = 4
    static let boxRadius: CGFloat = 5
    /// How far down it starts in its first line, clear of the letters that hang from the one above, and how far past its last it goes.
    static let boxTop: CGFloat = 1.5, boxUnder: CGFloat = 2.5
    static let waveLength: CGFloat = 4

    static func more(_ count: Int) -> String { "+\(count) more" }
    static func lines(_ count: Int) -> String { count == 1 ? "1 line" : "\(count) lines" }
}
