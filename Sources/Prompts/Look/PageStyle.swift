import AppKit
import Palette

/// A page's look, as a card and as it's typed in. World units.
@MainActor
enum PageStyle {
    static let side: CGFloat = PromptStyle.padding
    static let top: CGFloat = 10
    static let bottom: CGFloat = 12
    /// Above and under the name of a card of one line, and its letters.
    static let lineTop: CGFloat = 9
    /// How far in from a page's words the name of such a card starts, its disclosure before it, and how wide that's pressed.
    static let nameIndent: CGFloat = chevronWidth
    static let disclosureReach: CGFloat = 32
    /// What a line's count takes at its far end, which what's said after a name stays short of.
    static let countRoom: CGFloat = 56
    static let italic = NSFontManager.shared.convert(NSFont.systemFont(ofSize: 11), toHaveTrait: .italicFontMask)
    static let name = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
    static let lineHeight: CGFloat = PromptStyle.lineHeight
    static let body = PromptStyle.font
    /// How far under the middle of a line the middle of its letters is, as they stand low in it: what points at a line points there.
    static let low: CGFloat = 1.5
    static let code = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    /// A heading's letters and the line they're on, by its level.
    static func heading(_ level: Int) -> (font: NSFont, lineHeight: CGFloat) {
        switch level {
        case 1: (NSFont.systemFont(ofSize: 16, weight: .bold), 24)
        case 2: (NSFont.systemFont(ofSize: 14, weight: .semibold), 21)
        default: (NSFont.systemFont(ofSize: 13, weight: .semibold), lineHeight)
        }
    }

    /// Code's lines are in from the block's edges.
    static let codeInset: CGFloat = 8
    static let blockRadius: CGFloat = 4
    /// How far under the top of its line what's round words in a sentence starts: clear of the line above, as words stand low in a line.
    static let inlineGap: CGFloat = 2

    /// The fields above `SKILL.md`: a key, its value across from it.
    static let key = code
    static let rowHeight: CGFloat = 20
    static let keyGap: CGFloat = 12
    static let ruleSpace: CGFloat = 8

    /// What's said under a line or a block of them.
    static let caption = NSFont.systemFont(ofSize: 11)
    static let captionHeight: CGFloat = 16

    /// A folded page's headings, and what's open under one.
    static let headingRow: CGFloat = 20
    static let chevronWidth: CGFloat = 16
    static let levelIndent: CGFloat = 12
    static let tokens = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    /// The most lines a folded page shows of what's before its first heading.
    static let preambleLines = 6

    /// The most of a description, and where its count starts to show (the skill format's limit).
    static let descriptionLimit = 1024
    static let descriptionCounts = 900
    /// A description this long typed is kept shown whole.
    static let longDescription = 100

    /// The most lines a card shows of a script, and the tallest it shows a picture.
    static let assetLines = 6
    static let pictureHeight: CGFloat = 220

    static let ink = PromptStyle.ink
    static let quiet = NSColor.secondaryLabelColor
    static let faint = NSColor.tertiaryLabelColor
    static let codeFill = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.08) : NSColor(white: 0, alpha: 0.06) }
    static let rule = PromptStyle.border
    static let amberFill = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.95, green: 0.72, blue: 0.2, alpha: 0.28) : NSColor(srgbRed: 1, green: 0.78, blue: 0.2, alpha: 0.4) }
    static let amberInk = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.93, green: 0.76, blue: 0.42, alpha: 1) : NSColor(srgbRed: 0.55, green: 0.38, blue: 0, alpha: 1) }
    static let red = NSColor.systemRed
    static let newFill = NSColor(name: nil) { NSColor.systemGreen.withAlphaComponent($0.isDark ? 0.22 : 0.18) }
    static let pulledFill = NSColor(name: nil) { NSColor.systemPurple.withAlphaComponent($0.isDark ? 0.28 : 0.15) }
    /// A blank's words, and the dashed line round them.
    static let blankInk = NSColor.linkColor
    static let blankLine = NSColor(name: nil) { NSColor.systemBlue.withAlphaComponent($0.isDark ? 0.9 : 0.7) }
    static let blankDash: [CGFloat] = [3, 2]
    /// How far past them it goes to each side, and the room made for it there, clear of what's beside it.
    static let blankReach: CGFloat = 4
    static let blankRoom: CGFloat = 5.5
    /// How far in from the words in a sentence what's said under them starts.
    static let captionInset: CGFloat = 4
    /// Behind and in the name of a note that says nothing.
    static let pulledFaintFill = NSColor(name: nil) { NSColor.systemPurple.withAlphaComponent($0.isDark ? 0.14 : 0.08) }
    static let pulledFaintInk = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.76, green: 0.58, blue: 0.86, alpha: 1) : NSColor(srgbRed: 0.54, green: 0.33, blue: 0.67, alpha: 1) }
    static let pulledInk = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.8, green: 0.65, blue: 0.95, alpha: 1) : NSColor(srgbRed: 0.48, green: 0.22, blue: 0.62, alpha: 1) }
}

/// What's said of a file beside its name.
enum PageMarkWords {
    static let notLinked = "not linked"
}

/// A file's card, outside its page.
@MainActor
enum SkillFileStyle {
    static let label = "Skill File"
    static let symbol = "doc.text"
    static let placeholder = "Untitled File"
    static let width: CGFloat = 420
    static let minimumWidth: CGFloat = 200
    /// What the places a hover tells apart in a page are called.
    static let sectionWord = "Section"
    static let lineWord = "Line"
}
