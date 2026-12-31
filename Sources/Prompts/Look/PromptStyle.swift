import AppKit
import TextEditing
import Palette

/// The kit's look: what its three kinds share. World units, but for what's said to be view points. Its colors follow the appearance they're
/// drawn in.
@MainActor
public enum PromptStyle {
    /// Of an answered prompt's button, on its card and in its panel.
    static let runAgain = "Run Again"
    static let cornerRadius: CGFloat = 8
    static let regionCornerRadius: CGFloat = 12
    public static let padding: CGFloat = 14
    static let lineHeight: CGFloat = 18
    /// How short of a full page's column a count ends, level with the seconds under an answer.
    static let sentPageEnd: CGFloat = 2
    static let skillList = "Skill", thisBoard = "This board", claudePicks = "Claude picks", noSkills = "No skills"
    /// The list of names at the caret of `{{`.
    static let nameList = NoteListStyle.metrics
    /// A card carried over one that would take it: how long at most, in view points and as a share of that one's width as it's shown, so what it
    /// goes on is read round it however far out; how far from the pointer, and each more of them from the one before.
    static let carriedLength: CGFloat = 160, carriedShare: CGFloat = 0.36, carriedOffset: CGFloat = 12, carriedStep: CGFloat = 6
    /// How much further below, so a carried card's pill clears the row the pointer is on.
    static let carriedDrop: CGFloat = 30
    /// How far outside a prompt a drag's pointer may be and the prompt still be asked whether it is under it, in view points.
    static let dropMargin: CGFloat = 8
    /// View points.
    static let borderWidth: CGFloat = 1
    /// How far either side of its edge a skill that holds files is pressed, in view points.
    static let borderReach: CGFloat = 6

    /// What's kept clear between a card, a file's or a prompt's, and one under it, as it's put down and as it grows.
    static let roomKeptBelow = SkillSpace.gap
    /// How far each skill's arrow comes into a prompt under the one before, and what's kept clear either side of one as a new prompt is put down.
    static let arrowStep: CGFloat = 22, arrowRoom: CGFloat = 6
    /// How much further down than the nearest clear place one is put for its arrows to run through no card.
    static let placedWithin: CGFloat = 800

    static let paper = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.19 : 1, alpha: 1) }
    /// What floats over a page: lighter than it in the dark, where a shadow is hardly seen, with a hairline round it.
    static let floating = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.26 : 1, alpha: 1) }
    static let region = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.15 : 0.985, alpha: 1) }
    static let border = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.14) : NSColor(white: 0, alpha: 0.12) }
    static let skeletonEdge = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.3 : 0.82, alpha: 1) }
    public static let ink = NSColor.labelColor
    static let tint = NSColor.systemIndigo
    public static let font = NSFont.systemFont(ofSize: 13)

    // The pieces of a card that aren't its page (`CardPiece`).
    /// A row of a prompt, and the letters its label and its value have.
    public static let rowHeight: CGFloat = 24
    static let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let ringWidth: CGFloat = 2
    static let ringRadius: CGFloat = 3
    /// How far off a card its ring is, in view points: as far as the canvas's outlines are, so one a drag draws is on it.
    static let ringStandoff: CGFloat = 4
    public static let pieceGap: CGFloat = 8
    static let ruleSpace: CGFloat = 13
    public static let symbolSize: CGFloat = 12
    static let buttonFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let buttonHeight: CGFloat = 22
    static let buttonInset: CGFloat = 10
    static let buttonRadius: CGFloat = 5
    static let offAlpha: CGFloat = 0.38
    static let chipFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let countFont = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let chipHeight: CGFloat = 18
    static let chipInset: CGFloat = 8
    static let chipGap: CGFloat = 4
    static let chipSymbolSize: CGFloat = 10
    /// Words outside a card (`CardNotes`), in view points.
    static let bubblePadding = CGSize(width: 10, height: 6)
    static let bubbleRadius: CGFloat = 7
    /// Round a question on a card, which has an edge in place of a shadow.
    static let askedInsets = NSEdgeInsets(top: 8, left: 10, bottom: 10, right: 10)
    /// How far words are put up in a pill and on a button, as their letters stand low in their line.
    static let chipRise: CGFloat = 1.5, buttonRise: CGFloat = 1
    static let noteGap: CGFloat = 8
    static let pointerGap = CGSize(width: 14, height: 18)
    public static let questionWidth: CGFloat = 320
    static var bubbleShadow: NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
        shadow.shadowBlurRadius = 8
        shadow.shadowOffset = CGSize(width: 0, height: -2)
        return shadow
    }
    /// Round a file that lies over others while it asks something: how dark, how wide and how far down, in world units.
    static let liftShade = NSColor(name: nil) { NSColor(white: 0, alpha: $0.isDark ? 0.5 : 0.22) }
    static let liftBlur: CGFloat = 14, liftDown: CGFloat = 4

    public static let quiet = NSColor.secondaryLabelColor
    static let accent = NSColor.controlAccentColor
    static let litFill = NSColor(name: nil) { NSColor.controlAccentColor.withAlphaComponent($0.isDark ? 0.24 : 0.15) }
    static let goFill = NSColor.controlAccentColor
    static let goInk = NSColor.white
    /// Behind a `{{name}}` in a prompt's words, typed in or at rest: as wide as it, so it starts at the margin and is clear of what's after it, and
    /// in from its line and lower in it, as braces are, so it's round them and clear of one on the next.
    static let blankInset: CGFloat = 1, blankDrop: CGFloat = 1, blankRadius: CGFloat = 3
    /// How far the tint of a skill's name before the words reaches past it, at both ends: at the start, into the card's margin.
    static let nameRoom: CGFloat = 3
    static let blankFill = NSColor(name: nil) { NSColor.controlAccentColor.withAlphaComponent($0.isDark ? 0.3 : 0.17) }
    static let buttonFill = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.1) }
    static let chipFill = NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: 0.16) : NSColor(white: 0, alpha: 0.12) }
    static let amberRing = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.84, green: 0.6, blue: 0.2, alpha: 1) : NSColor(srgbRed: 0.72, green: 0.47, blue: 0.12, alpha: 1) }
    static let bubbleInk = NSColor.white
    static let bubbleFill = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.27 : 0.23, alpha: 1) }

    /// The ink of words that say how something stands.
    public enum Tone {
        case plain, quiet, amber, red, green

        init(_ tone: CardNotice.Tone) {
            self = switch tone {
            case .quiet: .quiet
            case .amber: .amber
            case .red: .red
            }
        }

        @MainActor public var ink: NSColor {
            switch self {
            case .plain: PromptStyle.ink
            case .quiet: PromptStyle.quiet
            case .amber: PageStyle.amberInk
            case .red: PromptStyle.redInk
            case .green: PromptStyle.greenInk
            }
        }
    }

    static let redInk = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 1, green: 0.5, blue: 0.45, alpha: 1) : NSColor(srgbRed: 0.63, green: 0.11, blue: 0.08, alpha: 1) }
    static let greenInk = NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.45, green: 0.8, blue: 0.5, alpha: 1) : NSColor(srgbRed: 0, green: 0.43, blue: 0.15, alpha: 1) }

    static func path(_ rect: CGRect, radius: CGFloat = cornerRadius) -> CGPath {
        let radius = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// The same with its top right corner cut straight across.
    static func path(_ rect: CGRect, corner: CGFloat) -> CGPath {
        let radius = max(0, min(cornerRadius, rect.width / 2, rect.height / 2)), path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - corner, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + corner))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}
