import AppKit
import Palette

/// A prompt's thread: how its turns look, and what its card says of them. World units.
@MainActor
enum ThreadStyle {
    /// Behind what you said, across the card.
    static let band = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.07) : NSColor(white: 0, alpha: 0.05) }
    /// Over your words, on the first turn and on any other, and under them.
    static let firstTop = PromptStyle.padding, bandTop: CGFloat = 7, bandBottom: CGFloat = 8
    static let bandGap: CGFloat = 5
    /// Over and under the row of a blank in a band.
    static let bandRowSpace: CGFloat = 4
    /// A file that was loaded or read, its name level with every other's.
    static let rowHeight: CGFloat = 20
    static let labelWidth = ("offered" as NSString).size(withAttributes: [.font: PromptStyle.mono]).width + 8
    static let answerTop: CGFloat = 5, answerBottom: CGFloat = 3
    /// Under a band with nothing under it but how its answer stands.
    static let aloneSpace: CGFloat = 3
    static let statusHeight: CGFloat = 24
    /// How far down a line its words' middle is, under what they're about.
    static let statusMiddle: CGFloat = 11
    static let statusGap: CGFloat = 5
    static let small = NSFont.systemFont(ofSize: 11)
    /// What's in a turn that's being asked anew, or comes after it.
    static let dimAlpha: CGFloat = 0.55

    /// Before | Now: over and under it, and round its two words.
    static let sidesTop: CGFloat = 3, sidesBottom: CGFloat = 4
    static let sidesHeight: CGFloat = 19, sidesInset: CGFloat = 2, sidesPadding: CGFloat = 8, sidesRadius: CGFloat = 6
    static let sidesFont = NSFont.systemFont(ofSize: 11)
    static let sidesTrough = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.067) }
    static let sidesShown = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.34 : 1, alpha: 1) }
    /// Over "‹ name", on an opened thread.
    static let headerTop: CGFloat = 8

    /// Between one time room is made for an answer as it comes and the next.
    static let roomWait = Duration.milliseconds(250)
    /// Under the last "changed" line of a turn.
    static let changedBottom: CGFloat = 3
    static let foldHeight: CGFloat = 26, firstFoldHeight: CGFloat = 34, foldGap: CGFloat = 1
    /// From a fold's words to the card's edge past the padding, on its first line, where the corner is.
    static let foldCorner: CGFloat = 12
    static let foldIndent: CGFloat = 14
    static let chevronSize: CGFloat = 8
    /// Lines a thread has before its oldest turns fold, and how many of those have a line each.
    static let mostLines = 40, mostFolds = 8

    /// Over and under the line between the thread and its box, and the one over the foot.
    static let boxRule = (over: CGFloat(0), under: CGFloat(8))
    static let boxGap: CGFloat = 5
    static let settingsHeight: CGFloat = 22
    static let footRule = (over: CGFloat(4), under: CGFloat(7))

    /// How far under the card's top the first arrow from a skill comes in, whatever is under it; each other is `PromptStyle.arrowStep` under the last.
    static let arrowDepth: CGFloat = 28, arrowFoot: CGFloat = 8
    /// The corner folded over, which turns the card.
    static let corner: CGFloat = 18
    static let flap = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.36 : 0.77, alpha: 1) }

    /// The back: a part's words when it's open, in a box of their own.
    static let sentRow: CGFloat = 22, sentLines = 6, sentLineHeight: CGFloat = 16
    static let sentFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
    static let sentTitle = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let sentFill = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.045) }
    static let sentRadius: CGFloat = 4, sentOut: CGFloat = 8

    /// The mark after the last word come while there's more to come.
    static let caret = CGSize(width: 2.5, height: 14), caretGap: CGFloat = 3

    static let reply = "Reply", retry = "Retry", settings = "Settings…", edit = "Edit"
    static let stop = "Stop", stopKey = "⌘.", stopAll = "Stop All"
    static let finished = "finished", stopped = "stopped", cutOff = "cut off at the limit"
    static let declined = "Claude declined", offline = "Offline", writing = "writing…"
    static let loaded = "loaded", offered = "offered", hidden = "hidden", sameName = "same name", read = "read", cantRun = "can’t run here", noFile = "no such file"
    static let you = "You", claude = "Claude"
    static let before = "Before", now = "Now", changed = "changed", fromBefore = "from before your change"
    static let notSignedIn = "Not signed in to Claude", notSignedInID = CardNotice.settings
    static let turnOver = "Turn Over"
    /// An answer the person wrote over: under it, its step, and the item that puts what came back.
    static let edited = "edited", editAnswer = "Edit Answer", revert = "Revert to Original", answer = "Answer"
    /// The steps that make room for how a card is looked at.
    static let showBefore = "Show Before", showNow = "Show Now", open = "Open", close = "Close", makeRoom = "Make Room"
    static func earlier(_ count: Int) -> String { "\(count) earlier turn\(count == 1 ? "" : "s")" }
}
