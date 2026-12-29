import AppKit
import Canvas
import Palette

/// How the kit's cards look. Sizes are world units.
@MainActor
enum CalendarStyle {
    static let daySymbol = "calendar"
    static let meetingSymbol = "calendar.day.timeline.left"
    static let untitled = "Untitled"

    static let corner: CGFloat = 8
    /// The calendar's color, down a meeting's left edge.
    static let bar: CGFloat = 5
    static let line: CGFloat = 1
    static let inset: CGFloat = 14
    static let trailing: CGFloat = 10

    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    /// A meeting too short for that.
    static let shortTitleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let wordsFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    static let shortWordsFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

    static let dayCorner: CGFloat = 10
    static let dayLine: CGFloat = 1.5
    static let todayLine: CGFloat = 2.5
    static let miniFont = NSFont.systemFont(ofSize: 11, weight: .medium)

    static let detailsTitle = NSFont.systemFont(ofSize: 20, weight: .bold)
    static let detailsWords = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
    static let detailsNotes = NSFont.systemFont(ofSize: 13.5, weight: .regular)
    static let personFont = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let answerFont = NSFont.systemFont(ofSize: 12, weight: .regular)
    static let initialFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    static let shortMiniFont = NSFont.systemFont(ofSize: 9.5, weight: .medium)

    static let todayPill = RGB(hex: 0x0A6CE0)
    static let dayFill = NSColor(light: RGB(0.985, 0.985, 0.995), dark: RGB(0.15, 0.15, 0.185))
    /// A calendar's color nobody can read, a Mac with none.
    static let noColor = RGB(white: 0.55)
}

/// Whether a meeting is to come or on, over, or off the calendar: each quieter than the one before.
enum MeetingTone: Hashable, Sendable { case ahead, over, off }

/// The colors a meeting's card is drawn in, from its calendar's.
struct MeetingInks {
    let fill: RGB
    let bar: RGB
    let line: RGB
    let title: RGB
    let words: RGB
    /// "was 2:00", and what became of a meeting that's off.
    let note: RGB
    let rule: RGB
    /// What the picture of its board is on.
    let well: RGB

    init(_ color: RGB, _ tone: MeetingTone, dark: Bool) {
        func reads(_ ink: RGB, on ground: RGB) -> RGB { Swatch.reading(ink, against: [ground], atLeast: Swatch.textContrast) }
        switch tone {
        case .ahead: fill = dark ? RGB.deep(color, lightness: 0.3, chroma: 0.32) : color.over(.white, alpha: 0.15)
        case .over: fill = dark ? RGB.deep(color, lightness: 0.235, chroma: 0.18) : color.over(RGB(white: 0.965), alpha: 0.06)
        case .off: fill = dark ? RGB(white: 0.145) : RGB(white: 0.955)
        }
        let gray = RGB(white: dark ? 0.42 : 0.7)
        switch tone {
        case .ahead: (bar, line) = (Swatch.reading(color, against: [fill], atLeast: 2), color.over(fill, alpha: 0.42))
        case .over: (bar, line) = (color.over(fill, alpha: 0.5), color.over(fill, alpha: 0.18))
        case .off: (bar, line) = (gray, gray)
        }
        title = reads(RGB(white: tone == .ahead ? (dark ? 0.97 : 0.08) : (dark ? 0.68 : 0.36)), on: fill)
        words = reads(RGB(white: tone == .ahead ? (dark ? 0.74 : 0.34) : (dark ? 0.55 : 0.44)), on: fill)
        let amber = dark ? RGB(hex: 0xFFB340) : RGB(hex: 0xA85200)
        note = reads(tone == .ahead ? amber : tone == .off ? RGB(white: dark ? 0.68 : 0.36) : amber.over(fill, alpha: 0.7), on: fill)
        rule = title.over(fill, alpha: 0.16)
        well = dark ? RGB.black.over(fill, alpha: 0.32) : RGB.white.over(fill, alpha: tone == .ahead ? 0.7 : 0.6)
    }
}

/// The colors of a day's card.
struct DayInks {
    let fill: RGB
    let line: RGB
    let state: DayFace.State
    let dark: Bool
    var isPast: Bool { state == .past }

    init(_ state: DayFace.State, dark: Bool) {
        self.dark = dark
        self.state = state
        let isPast = state == .past
        fill = isPast ? (dark ? RGB(0.125, 0.125, 0.145) : RGB(0.965, 0.965, 0.975)) : dark ? RGB(0.15, 0.15, 0.185) : RGB(0.985, 0.985, 0.995)
        line = switch state {
        case .today: RGB(hex: dark ? 0x3D8DFF : 0x0A6CE0)
        case .past: RGB(white: dark ? 0.22 : 0.88)
        case .ahead: dark ? RGB(0.315, 0.315, 0.36) : RGB(0.77, 0.77, 0.81)
        }
    }

    /// A meeting's block and the title in it. One that's over, or on a day that is, is nearly the card's own color.
    func block(_ color: RGB, _ tone: MeetingTone) -> (fill: RGB, title: RGB) {
        let quiet = isPast || tone != .ahead
        if tone == .off { return (RGB(white: dark ? 0.26 : 0.9), RGB(white: dark ? 0.7 : 0.38)) }
        let strong = dark ? RGB.deep(color, lightness: 0.43, chroma: 0.78) : color.over(.white, alpha: 0.3)
        let fill = quiet ? strong.over(self.fill, alpha: 0.42) : strong
        let title = quiet ? RGB(white: dark ? 0.66 : 0.42) : RGB(white: dark ? 0.96 : 0.08)
        return (fill, Swatch.reading(title, against: [fill], atLeast: Swatch.textContrast))
    }

    /// The same for something of the person's planned at an hour: paper, in its color where it has one.
    func paper(_ color: RGB?) -> (fill: RGB, title: RGB) {
        let strong = color.map { OKLCH(lightness: 0.9, chroma: min(OKLCH($0).chroma, 0.18) * 0.65, hue: OKLCH($0).hue).rgb } ?? RGB(white: dark ? 0.9 : 0.89)
        let fill = isPast ? strong.over(self.fill, alpha: 0.3) : strong
        let title = isPast ? RGB(white: dark ? 0.66 : 0.42) : RGB(white: 0.08)
        return (fill, Swatch.reading(title, against: [fill], atLeast: Swatch.textContrast))
    }
}

extension RGB {
    /// A color's hue as a dark surface: this light, whatever the color, and `chroma` of its own strength, so a green is no louder than a blue.
    fileprivate static func deep(_ color: RGB, lightness: Double, chroma: Double) -> RGB {
        let given = OKLCH(color)
        return OKLCH(lightness: lightness, chroma: min(given.chroma, 0.16) * chroma, hue: given.hue).rgb
    }
}
