import CoreGraphics

// Values a label says after its text, each a part of its own: a tab's, after a frame's title, and a pill's. A part has words in inks, a
// place of its own on the label, and an id its plugin knows it by, so it can be lit, pointed at, pressed and reached by the keys without
// Adornments knowing what a value is.

/// What a plugin knows a part by: any value that is hashable and sendable.
public struct AdornmentPartID: Hashable, @unchecked Sendable {
    /// The value it was made from.
    public let base: AnyHashable

    public init<ID: Hashable & Sendable>(_ id: ID) { base = AnyHashable(id) }

    /// The part a spot is (`ShapeSpot.id`).
    init(base: AnyHashable) { self.base = base }
}

/// One value a label says: its words, each in an ink, and what VoiceOver calls it.
public struct AdornmentPart: Hashable, Sendable {
    /// How a word is inked, as a share of the label's own ink.
    public enum Ink: Hashable, Sendable {
        /// What the value is called: quiet.
        case name
        /// What joins a name to a value worked out (`=`): faint.
        case mark
        /// The value itself, in the label's ink.
        case value
        /// What stands under the value, beside it: struck out.
        case struck
        /// What is missing, where it would stand: amber.
        case missing
        /// What is wrong: red.
        case wrong

        /// How much of the label's own ink it is drawn in.
        var strength: CGFloat {
            switch self {
            case .value, .missing, .wrong: 1
            case .name: 0.56
            case .mark: 0.65
            case .struck: 0.5
            }
        }
    }

    public struct Word: Hashable, Sendable {
        public let text: String
        public let ink: Ink
        /// The room before it, in view points, from the word before it in the part.
        public let gap: CGFloat
        /// A word that is a place of its own (a name, an answer struck out), and is pointed at and lit apart from the part.
        public let id: AdornmentPartID?

        public init(_ text: String, ink: Ink, gap: CGFloat = 0, id: AdornmentPartID? = nil) {
            self.text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            self.ink = ink
            self.gap = gap
            self.id = id
        }
    }

    public let id: AdornmentPartID
    /// Where there are several, the first says what the part is called, and the box that lights the part is round those after it.
    public let words: [Word]
    /// The room before it, in view points, from what comes before it on the label: none for one that begins a line.
    public let gap: CGFloat
    /// What VoiceOver calls it.
    public let spoken: String

    public init(_ id: AdornmentPartID, words: [Word], gap: CGFloat = 10, spoken: String) {
        self.id = id
        self.words = words.filter { !$0.text.isEmpty }
        self.gap = gap
        self.spoken = spoken
    }
}

/// What follows a label's text: its parts, the part that stands for those a label has no room for (`+2 ›`), and how many values it never
/// carries, which that part counts always.
public struct AdornmentValues: Hashable, Sendable {
    public let parts: [AdornmentPart]
    /// The part `+2 ›` is: what a press on it opens.
    public let more: AdornmentPartID
    /// Values that are not parts: a line of values with only the first said, the rest are `+n ›`.
    public let unseen: Int

    public init(_ parts: [AdornmentPart], more: AdornmentPartID, unseen: Int = 0) {
        self.parts = parts
        self.more = more
        self.unseen = unseen
    }
}

extension AdornmentLabel {
    /// The same label with these values after its text, each as a part of its own (none: as it is): on a tab, as many as there is room for
    /// between it and the next tab or the end of its edge, the rest the part `+n ›`; on a pill, all of them. A tab that is turned, cut short
    /// or on a shape drawn as a skeleton says its text alone.
    public func following(_ values: AdornmentValues) -> AdornmentLabel {
        var label = self
        label.valuesAfter = values.parts.isEmpty && values.unseen == 0 ? nil : values
        return label
    }

    /// A label that is its values and nothing else, a pill that says a value: the first part has no room before it.
    public static func saying(_ values: AdornmentValues) -> AdornmentLabel { AdornmentLabel("").following(values) }

    /// The same label with its note a part of its own: a place that is lit and pressed, named `spoken` to VoiceOver.
    public func noted(_ note: String?, part: AdornmentPartID, spoken: String) -> AdornmentLabel {
        let label = noted(note)
        return label.note == nil ? label : label.standing(for: part, spoken: spoken)
    }

    /// A label with no text (a dot) as a part: what stands for values where there is no room to say them, named `spoken` to VoiceOver.
    public func standing(for part: AdornmentPartID, spoken: String) -> AdornmentLabel {
        var label = self
        label.ownPart = AdornmentPart(part, words: [], spoken: spoken)
        return label
    }
}

extension AdornmentLayout {
    /// How wide each of a label's parts is, each with the room before it, and the room `+n ›` takes: what the layout fits parts into a tab by.
    public struct PartsRoom: Equatable, Sendable {
        public var widths: [CGFloat]
        public var rest: CGFloat
        /// The rest is always said (a pill says a line's first value and `+n ›` for the others).
        public var alwaysRest: Bool

        public init(widths: [CGFloat], rest: CGFloat, alwaysRest: Bool = false) {
            self.widths = widths
            self.rest = rest
            self.alwaysRest = alwaysRest
        }

        /// All of it: every part, and the rest where it is always there.
        public var total: CGFloat { widths.reduce(0, +) + (alwaysRest ? rest : 0) }
    }

    /// The room `+n ›` is kept, at least, when parts may not all fit.
    public static let partsRestRoom: CGFloat = 26

    /// The words that stand for `count` values a label has no room for: `+2 ›`.
    static func partsRestWords(_ count: Int) -> String { "+\(count) ›" }

    /// How many of the parts show in `room` (what the label has beside its text), whether `+n ›` stands after them for the others, and how long
    /// they are with it: all of them where all fit, else a part shows if it and `rest` more fit; the first that doesn't ends them, and the rest
    /// shows only where there is room for it.
    public static func partsShown(_ parts: PartsRoom, in room: CGFloat) -> (count: Int, hasRest: Bool, length: CGFloat) {
        if parts.alwaysRest { return (parts.widths.count, true, parts.total) }
        // Room measured back from a length comes out a hair short of it.
        let room = room + 0.001
        guard parts.total > room else { return (parts.widths.count, false, parts.total) }
        var used: CGFloat = 0, count = 0
        for width in parts.widths.dropLast() {
            guard used + width + parts.rest <= room else { break }
            used += width
            count += 1
        }
        guard parts.rest <= room - used else { return (count, false, used) }
        return (count, true, used + parts.rest)
    }
}
