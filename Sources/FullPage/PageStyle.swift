import AppKit
import Canvas
import Chrome
import Palette

/// A page's measures, inks and words. What the window's chrome shares is `ChromeStyle`'s.
@MainActor
public enum PageStyle {
    // MARK: Words

    nonisolated static let openTitle = "Open Full Page"
    static let openHelp = "Open Full Page (⌘↓)"
    static let openSymbol = "arrow.up.left.and.arrow.down.right"
    static let backSymbol = "chevron.left"
    static let backHelp = "Back (⌘[)"
    static let filterPlaceholder = "Filter"
    static let undo = "Undo"
    static let noMatches = "No matches"
    static let listLabel = "Contents list"
    static let contentsLabel = "Contents"
    static let untitledBoard = "Board"

    static func back(to name: String) -> String { "Back to \(name)" }
    static func wasDeleted(_ name: String) -> String { "\(name) was deleted" }
    /// "Orders API, full page, 11 endpoints".
    static func opened(_ name: String, _ summary: String?) -> String { [name, "full page", summary].compactMap { $0 }.joined(separator: ", ") }
    static func matches(_ count: Int) -> String { count == 0 ? noMatches : count == 1 ? "1 match" : "\(count) matches" }

    /// The Keyboard Shortcuts window's rows for a page's list, in text's section.
    static let hints: [(keys: String, title: String)] = [
        ("⌘↑", "Back to a Full Page's List, Then to the Board"),
        ("⇧↩", "Add Below, in a Full Page's List"),
        ("⌥↑ ⌥↓", "Move Up or Down, in a Full Page's List"),
        ("⌥⌘↩", "Go to the Link at the Caret, on a Full Page"),
    ]

    // MARK: Layout, view points

    static let listWidth: CGFloat = 260
    /// Under this width the window shows the contents alone, and the list slides over them when asked for.
    static let widthForBoth: CGFloat = 760
    /// The title bar's row where the window has none to give (a page hosted on its own).
    static let rowHeight: CGFloat = 52
    /// The room a body leaves beside its contents, and how wide they grow: for the views kinds make.
    public static let contentsInset: CGFloat = 48
    public static let narrowInset: CGFloat = 28
    public static let contentsWidth: CGFloat = 720
    /// From the contents' top edge to their first line.
    public static let contentsTop: CGFloat = 14
    /// A body's inset at a width.
    public static func inset(in width: CGFloat) -> CGFloat { width < contentsWidth ? narrowInset : contentsInset }

    static let backGap: CGFloat = 24
    static let headerGap: CGFloat = 8
    static let chipInset: CGFloat = 20
    static let chipHeight: CGFloat = 24
    static let chipPadding: CGFloat = 10
    static let filterInset: CGFloat = 12
    static let filterTop: CGFloat = 8
    static let filterHeight: CGFloat = 28
    static let listTop: CGFloat = 10
    static let rowInset: CGFloat = 21
    static let partHeight: CGFloat = 26
    static let matchHeight: CGFloat = 24
    static let groupHeight: CGFloat = 30
    /// Over a part of no group that follows a group's.
    static let apartGap: CGFloat = 8
    /// A group's words sit nearer its rows than the ones above it.
    static let groupMiddle: CGFloat = 17
    static let indent: CGFloat = 14
    static let methodHeight: CGFloat = 16
    static let methodLeast: CGFloat = 36
    static let methodPadding: CGFloat = 5
    static let methodRadius: CGFloat = 3
    static let methodGap: CGFloat = 9
    static let markRadius: CGFloat = 2
    static let slide = 0.18

    // MARK: Fonts and inks

    /// The contents' paper: the board's own tone, so a page reads as what was on it.
    public static let paper = NSColor(name: nil) {
        $0.isDark ? NSColor(white: 0.118, alpha: 1) : .white
    }
    static let scrim = NSColor(white: 0, alpha: 0.28)
    static let rowFont = NSFont.systemFont(ofSize: 13)
    static let groupFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let countFont = NSFont.systemFont(ofSize: 12)
    static let matchFont = NSFont.systemFont(ofSize: 11.5)
    static let methodFont = NSFont.systemFont(ofSize: 10, weight: .bold)
    static let messageFont = NSFont.systemFont(ofSize: 15)
    static let chipFont = NSFont.systemFont(ofSize: 12.5)
    static let selectedInk = NSColor.alternateSelectedControlTextColor
    static let found = NSColor.systemYellow.withAlphaComponent(0.4)
    static var rowText: [NSAttributedString.Key: Any] { [.font: rowFont, .foregroundColor: NSColor.labelColor] }
    static let fieldFill = NSColor.labelColor.withAlphaComponent(0.07)
}
