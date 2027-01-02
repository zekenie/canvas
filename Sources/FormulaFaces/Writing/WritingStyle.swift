import AppKit
import DetailPanel
import Formulas
import Mentions

/// Every number of the field a value, a formula or a name is written in, and of the lists under it.
@MainActor
enum WritingStyle {
    /// How long the file is still before the list by a field is made of it again.
    static let still: Duration = .milliseconds(200)

    /// How a field looks: the box round the words, and how large they are. Its words are as large as the ones it is over on screen, and
    /// never under 11 points. In view points.
    struct Look: Equatable {
        var font: CGFloat
        /// The height of one line of its text.
        var textLine: CGFloat
        var padding: CGSize
        /// The ring is drawn outside the box.
        var ring: CGFloat
        var radius: CGFloat
        /// The room of a formula's `=`.
        var lead: CGFloat
        /// Before what a formula comes to, and after a name.
        var gap: CGFloat
        var weight = NSFont.Weight.regular
        var shadow = CGSize(width: 16, height: 4)
        var isDark = false

        /// At 14 points, a 20-point line in 2 by 5 of padding; larger words take all of it larger.
        static func ordinary(_ font: CGFloat) -> Look {
            let scale = font / 14
            return Look(font: font, textLine: 20 * scale, padding: CGSize(width: 5 * scale, height: 2 * scale), ring: 2, radius: 5, lead: 13 * scale, gap: 12 * scale)
        }

        /// In a tab or a pill, and over words smaller on screen than 11 points.
        static let small = Look(font: 11, textLine: 14, padding: CGSize(width: 4, height: 2), ring: 1.5, radius: 4, lead: 10, gap: 8, weight: .medium,
                                shadow: CGSize(width: 10, height: 3))

        /// Over the opened name of a type.
        static let typeName = Look(font: 13, textLine: 20, padding: CGSize(width: 8, height: 3), ring: 2, radius: 8, lead: 13, gap: 12, isDark: true)

        /// The height of a box of one line.
        var line: CGFloat { textLine + 2 * padding.height }

        /// How much larger than at 14 points what is measured for that size is.
        var scale: CGFloat { max(1, font / 14) }

        /// What its words are set in: a line as tall as the look's, the words in its middle.
        func attributes(_ ink: NSColor, isItalic: Bool = false) -> [NSAttributedString.Key: Any] {
            var type = NSFont.systemFont(ofSize: font, weight: weight)
            if isItalic { type = NSFontManager.shared.convert(type, toHaveTrait: .italicFontMask) }
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = textLine
            paragraph.maximumLineHeight = textLine
            return [.font: type, .foregroundColor: ink, .paragraphStyle: paragraph, .baselineOffset: max(0, (textLine - type.ascender + type.descender) / 2)]
        }

        /// The same for a text that may mention shapes, its pills those of a note's words.
        @MainActor func mentions(_ ink: NSColor) -> MentionTextStyle {
            MentionTextStyle(font: .systemFont(ofSize: font, weight: weight), color: ink, lineHeight: textLine)
        }

        var ink: NSColor { isDark ? .white : WritingStyle.ink }
        /// The `=`, what a formula comes to, a name, and what lies between what a formula reads.
        var quiet: NSColor { ink.withAlphaComponent(isDark ? 0.65 : 0.6) }
        var paper: NSColor { isDark ? NSColor(srgbRed: 0x23 / 255.0, green: 0x23 / 255.0, blue: 0x23 / 255.0, alpha: 1) : .white }
        /// What a formula reads.
        @MainActor var reference: NSColor { isDark ? NSColor(srgbRed: 0xD5 / 255.0, green: 0x96 / 255.0, blue: 1, alpha: 1) : FormulaMarkLook.color }
    }

    /// Over words no larger than this on screen, the field is the small one, in 11-point type.
    nonisolated static let smallest: CGFloat = 11.5

    // MARK: Widths, in view points at 14-point type

    /// A value starts as wide as this, a formula wider, up to `most`; in a tab, `small`; the opened name of a type from 190 to 420; the
    /// next value as wide as its shape less 22, up to 380.
    nonisolated static let valueWidth: CGFloat = 92
    nonisolated static let formulaWidth: CGFloat = 176
    nonisolated static let most: CGFloat = 300
    nonisolated static let smallValueWidth: CGFloat = 34
    nonisolated static let smallFormulaWidth: CGFloat = 120
    nonisolated static let typeNameWidth: ClosedRange<CGFloat> = 190...420
    nonisolated static let newInset: CGFloat = 22
    nonisolated static let newMost: CGFloat = 380
    /// The least room the text keeps, and what the caret after the last character takes.
    nonisolated static let leastText: CGFloat = 24
    nonisolated static let caretRoom: CGFloat = 6
    /// How far a card keeps from the window's edges.
    nonisolated static let margin: CGFloat = 8

    // MARK: Colors

    nonisolated static let ink = NSColor(white: 0.12, alpha: 1)
    static let ring = NSColor(srgbRed: 0x0A / 255.0, green: 0x84 / 255.0, blue: 1, alpha: 1)
    /// Where a name is wanted and none is typed, and where one could be.
    static let needed = NSColor(srgbRed: 0xA0 / 255.0, green: 0x3C / 255.0, blue: 0, alpha: 1)
    static let offered: CGFloat = 0.4

    // MARK: The lists

    static let listInk = NSColor(white: 0.95, alpha: 1)
    static let listAbout = NSColor(white: 0.67, alpha: 1)
    static let listNote = NSColor(white: 0.73, alpha: 1)
    static let listSlip = NSColor(srgbRed: 1, green: 0xB3 / 255.0, blue: 0xAD / 255.0, alpha: 1)
    static let listFill = NSColor(white: 0x26 / 255.0, alpha: 1)
    static let listEdge = NSColor(white: 1, alpha: 0.16)
    static let listLit = NSColor(srgbRed: 0x0A / 255.0, green: 0x6F / 255.0, blue: 0xE0 / 255.0, alpha: 1)
    static let listLitAbout = NSColor(white: 1, alpha: 0.85)
    static let hintFill = NSColor(white: 1, alpha: 0.14)
    static let listFont: CGFloat = 13
    static let listPadding: CGFloat = 4
    static let listRowPadding = CGSize(width: 8, height: 3)
    static let listRow: CGFloat = 24
    static let listRowRadius: CGFloat = 6
    static let listRadius: CGFloat = 8
    static let hintPadding: CGFloat = 7
    static let hintRadius: CGFloat = 5
    static let listAboutGap: CGFloat = 18
    /// The dot a color answer is.
    static let listDot: CGFloat = 12
    /// A list is at most this many rows, notes with them.
    nonisolated static let listLines = 6
    static let listWidth: ClosedRange<CGFloat> = 176...340
    /// Between a field and the list by it, and how far the edge of a list by itself stands out from the words it is about.
    static let listGap: CGFloat = 4
    static let listOutset: CGFloat = 6
    static let listShadow = CGSize(width: 26, height: 8)
    /// At most this many shapes are listed under `Use the formula for all`.
    nonisolated static let oversListed = 8

    // MARK: A query in braces

    /// What a query's words are drawn in, as a query is colored in a code editor: a name, a string, a number, a word of the language, what
    /// doesn't belong.
    static func queryInk(_ role: DetailCodeSpan.Role) -> NSColor {
        switch role {
        case .name: .systemBlue
        case .string: .systemBrown
        case .number: .systemGreen
        case .keyword: .systemPurple
        case .invalid: .systemRed
        }
    }

    // MARK: Pointing

    /// The name a click on a value of the board would write, over it.
    static let tipFont: CGFloat = 12
    static let tipHeight: CGFloat = 22
    static let tipPadding: CGFloat = 8
    static let tipRadius: CGFloat = 6
    static let tipGap: CGFloat = 4

    /// A shadow straight down, `size.height` below what casts it and blurred by `size.width`.
    static func setShadow(_ size: CGSize, _ strength: CGFloat, in cg: CGContext) {
        // Core Graphics takes a shadow's offset with y up.
        cg.setShadow(offset: CGSize(width: 0, height: -size.height), blur: size.width, color: CGColor(gray: 0, alpha: strength))
    }
}
