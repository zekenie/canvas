import AppKit
import Canvas
import CoreGraphics

// How a line of parts is set, placed and drawn: each word in its ink, a box round a part that is lit or pointed at. A label's parts after its
// text are one, in the row's type; so is any line of values a plugin draws on a shape in type of its own (the foot of a card, Types').

/// How a part is lit, the box round its words and what they are drawn in: whatever lights it says (Types gives the look of a value an answer was
/// worked out from). Colors, so Adornments knows nothing of what is lit or why.
public struct AdornmentPartLook {
    public var fill: CGColor?
    public var line: CGColor?
    public var lineWidth: CGFloat
    /// What its value is drawn in; nil for the label's own ink.
    public var ink: CGColor?
    /// What the quiet words in the box are (its `=`, an answer that is nothing); nil for their own. A name stands outside it and keeps its ink.
    public var quietInk: CGColor?

    public init(fill: CGColor? = nil, line: CGColor? = nil, lineWidth: CGFloat = 0, ink: CGColor? = nil, quietInk: CGColor? = nil) {
        self.fill = fill
        self.line = line
        self.lineWidth = lineWidth
        self.ink = ink
        self.quietInk = quietInk
    }
}

/// Who says how a part is lit, asked as it is drawn: a lit value is drawn in its look, the one the pointer is on lighter. Any number of
/// contributions; the first to answer wins. Asked per part per frame, so keep it a lookup: whether the part is on a dark ground (a label's
/// follows its tint and the appearance) is worked out only if asked.
public enum AdornmentPartLooks {}

extension AdornmentPartLooks: ExtensionPoint {
    public typealias Contribution = @MainActor (CanvasEditor, ShapeID, AdornmentPartID, _ onDark: () -> Bool) -> AdornmentPartLook?
    public static var owner: PluginID { .adornments }
}

extension PluginRegistrar {
    /// How this plugin lights the parts it gave labels (`AdornmentPartLook`): nil for one it doesn't know.
    public mutating func adornmentPartLooks(_ look: @escaping AdornmentPartLooks.Contribution) {
        contribute(look, to: AdornmentPartLooks.self)
    }
}

/// How a line of parts is set: its type, and the box of a part.
@MainActor
public struct AdornmentPartsSetting {
    public let font: NSFont
    /// The room before `+n ›`, after another part.
    let restGap: CGFloat
    /// A part's box stands out this far from its words, to each side, and is this tall.
    public let padding: CGFloat
    public let boxHeight: CGFloat
    let corner: CGFloat
    /// How tall the line is set.
    let lineHeight: CGFloat

    /// A label's parts are set as its text is, in the row's type.
    public static let label = AdornmentPartsSetting(font: AdornmentStyle.rowFont, restGap: 10, padding: 3, boxHeight: 14, corner: 3)

    public init(font: NSFont, restGap: CGFloat, padding: CGFloat, boxHeight: CGFloat, corner: CGFloat) {
        self.font = font
        self.restGap = restGap
        self.padding = padding
        self.boxHeight = boxHeight
        self.corner = corner
        lineHeight = NSAttributedString(string: "Ag", attributes: [.font: font]).size().height
    }
}

/// Parts in a line, each word set in its ink and measured once: laid out in the room the line gets (`placed(from:around:in:)`), and drawn
/// there. Its inks follow the appearance it is drawn in, so one can be kept.
@MainActor
public struct AdornmentPartsLine {
    struct Word {
        let string: NSAttributedString
        let ink: AdornmentPart.Ink
        let id: AdornmentPartID?
        let gap: CGFloat
        let width: CGFloat
    }

    struct Part {
        let id: AdornmentPartID
        let spoken: String
        let gap: CGFloat
        let words: [Word]
    }

    let parts: [Part]
    let more: AdornmentPartID
    let unseen: Int
    let setting: AdornmentPartsSetting
    let ink: NSColor
    let room: AdornmentLayout.PartsRoom

    /// `values` set as `setting` says, in shares of `ink`.
    public init(_ values: AdornmentValues, set setting: AdornmentPartsSetting, ink: NSColor) {
        let parts = values.parts.map { part in
            Part(id: part.id, spoken: part.spoken, gap: part.gap, words: part.words.enumerated().map { index, word in
                let string = Self.set(word.text, word.ink, of: ink, in: setting)
                return Word(string: string, ink: word.ink, id: word.id, gap: index == 0 ? 0 : word.gap, width: string.size().width)
            })
        }
        let widest = Self.set(AdornmentLayout.partsRestWords(parts.count + values.unseen), .name, of: ink, in: setting).size().width
        room = AdornmentLayout.PartsRoom(widths: parts.map { part in part.words.reduce(part.gap) { $0 + $1.gap + $1.width } },
                                         rest: max(AdornmentLayout.partsRestRoom, setting.restGap + widest.rounded(.up)), alwaysRest: values.unseen > 0)
        self.parts = parts
        self.more = values.more
        self.unseen = values.unseen
        self.setting = setting
        self.ink = ink
    }

    private static func set(_ text: String, _ ink: AdornmentPart.Ink, of base: NSColor, in setting: AdornmentPartsSetting) -> NSAttributedString {
        let color: NSColor = switch ink {
        case .wrong: .systemRed
        case .missing: .systemOrange
        case .value: base
        case .name, .mark, .struck: faded(base, to: ink.strength)
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: setting.font, .foregroundColor: color]
        if ink == .struck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return NSAttributedString(string: text, attributes: attributes)
    }

    /// A color at a share of itself: one that follows the appearance (the canvas's label color) still does, where `withAlphaComponent` would
    /// keep the one it is made in.
    private static func faded(_ color: NSColor, to strength: CGFloat) -> NSColor {
        guard color.type == .catalog else { return color.withAlphaComponent(color.alphaComponent * strength) }
        return NSColor(name: nil) { appearance in
            var faded = color
            appearance.performAsCurrentDrawingAppearance {
                if let resolved = color.usingColorSpace(.sRGB) { faded = resolved.withAlphaComponent(resolved.alphaComponent * strength) }
            }
            return faded
        }
    }

    // MARK: Where

    /// The parts where they stand from `x` on, about the middle `mid`: as many as fit `room`, then the part that stands for the others.
    public func placed(from x: CGFloat, around mid: CGFloat, in room: CGFloat) -> [PlacedPart] {
        let fit = AdornmentLayout.partsShown(self.room, in: room)
        var placed: [PlacedPart] = [], x = x
        for part in parts.prefix(fit.count) {
            x += part.gap
            var words: [PlacedPart.Word] = []
            for word in part.words {
                x += word.gap
                words.append(place(word.string, word.ink, width: word.width, id: word.id, at: x, around: mid))
                x += word.width
            }
            placed.append(PlacedPart(id: part.id, spoken: part.spoken, rect: Self.box(of: words), words: words, isMore: false))
        }
        guard fit.hasRest else { return placed }
        let count = unseen + parts.count - fit.count
        let string = Self.set(AdornmentLayout.partsRestWords(count), .name, of: ink, in: setting)
        // A line that begins with the rest begins where its first part would.
        x += placed.isEmpty && parts.first?.gap == 0 ? 0 : setting.restGap
        let word = place(string, .name, width: string.size().width, id: nil, at: x, around: mid)
        placed.append(PlacedPart(id: more, spoken: "\(count) more", rect: word.box, words: [word], isMore: true))
        return placed
    }

    private func place(_ string: NSAttributedString, _ ink: AdornmentPart.Ink, width: CGFloat, id: AdornmentPartID?, at x: CGFloat, around mid: CGFloat) -> PlacedPart.Word {
        PlacedPart.Word(id: id, ink: ink, string: string, rect: CGRect(x: x, y: mid - setting.lineHeight / 2, width: width, height: setting.lineHeight),
                        box: CGRect(x: x - setting.padding, y: mid - setting.boxHeight / 2, width: width + 2 * setting.padding, height: setting.boxHeight))
    }

    /// The box round what a part says: its words after the first, which names it, but those that are places of their own; its one word where it
    /// has no more.
    private static func box(of words: [PlacedPart.Word]) -> CGRect {
        let said = words.dropFirst().filter { $0.id == nil }
        return (said.isEmpty ? Array(words.prefix(1)) : said).reduce(.null) { $0.union($1.box) }
    }

    // MARK: Drawing

    /// Draws parts of a line where they stand: each in its box if `look` lights it or the pointer is on it (`hovered`).
    public func draw(_ placed: [PlacedPart], hovered: AdornmentPartID?, look: (AdornmentPartID) -> AdornmentPartLook?, in cg: CGContext) {
        Self.draw(placed, ink: ink, corner: setting.corner, hovered: hovered, look: look, in: cg)
    }

    static func draw(_ placed: [PlacedPart], ink: NSColor, corner: CGFloat, hovered: AdornmentPartID?, look: (AdornmentPartID) -> AdornmentPartLook?,
                     in cg: CGContext) {
        /// The box of a part or of a word of its own, where it is lit or pointed at, and the look it is lit in.
        func box(_ rect: CGRect, of id: AdornmentPartID) -> AdornmentPartLook? {
            let lit = look(id), isHovered = hovered == id
            if lit != nil || isHovered {
                let hover = isHovered ? ink.withAlphaComponent(ink.alphaComponent * AdornmentStyle.partHoverStrength).cgColor : nil
                AdornmentStyle.drawBox(rect, fill: lit?.fill ?? hover, look: lit, corner: corner, in: cg)
            }
            return lit
        }
        for part in placed {
            let lit = box(part.rect, of: part.id)
            for (index, word) in part.words.enumerated() {
                // A word that is a place of its own is lit on its own; the others are the part's, but for the one that names it, outside its box.
                let colors = word.id.map { box(word.box, of: $0) } ?? (index == 0 && part.words.count > 1 ? nil : lit)
                let isQuiet = word.ink == .mark || (word.ink == .name && word.id == nil)
                word.string(inked: isQuiet ? colors?.quietInk : colors?.ink).draw(at: word.rect.origin)
            }
        }
    }
}

/// A part laid out in a line, in the space the line is in.
public struct PlacedPart {
    struct Word {
        let id: AdornmentPartID?
        let ink: AdornmentPart.Ink
        let string: NSAttributedString
        /// The words themselves.
        let rect: CGRect
        /// The box round them.
        let box: CGRect

        /// The words, in `color` where they are lit in one.
        fileprivate func string(inked color: CGColor?) -> NSAttributedString {
            guard let color = color.flatMap(NSColor.init(cgColor:)) else { return string }
            let inked = NSMutableAttributedString(attributedString: string)
            inked.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: inked.length))
            return inked
        }
    }

    let id: AdornmentPartID
    let spoken: String
    /// The box round what it says: what is lit and pointed at.
    let rect: CGRect
    let words: [Word]
    /// The part that stands for the values the line has no room for.
    let isMore: Bool

    /// The part in world units: the space of its line has its corner at `corner`, `unit` world units a point, and its words are set as `setting` says.
    @MainActor public func framed(at corner: CGPoint, unit: CGFloat = 1, set setting: AdornmentPartsSetting) -> AdornmentFrame.Part {
        func world(_ rect: CGRect) -> CGRect {
            CGRect(x: corner.x + rect.minX * unit, y: corner.y + rect.minY * unit, width: rect.width * unit, height: rect.height * unit)
        }
        return AdornmentFrame.Part(id: id, spoken: spoken, rect: world(rect), isMore: isMore, wordsSize: setting.font.pointSize * unit,
                                   wordsInset: setting.padding * unit,
                                   words: words.map { AdornmentFrame.Word(id: $0.id, ink: $0.ink, text: $0.string.string, rect: world($0.box)) })
    }
}

extension AdornmentStyle {
    /// What the pointer on a part lights it with: the line's ink at this strength.
    static let partHoverStrength: CGFloat = 0.15

    /// Whether what is inked in this is on a dark ground, in the appearance drawn: an ink is picked to read on its ground.
    static func isOnDark(_ ink: NSColor) -> Bool {
        guard let color = ink.usingColorSpace(.sRGB) else { return false }
        return 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent > 0.5
    }

    /// The ink a label's parts are set in: its tint's ink, else the pill's white. A placeholder's dimming is its text's alone.
    static func partsInk(of label: AdornmentLabel) -> NSColor { label.tint?.ink ?? .white }

    /// The label's parts where they stand when it is drawn in `frame` (a tab's or a pill's, in the space it is drawn in): its own, which is its
    /// note, or all of it where it has no text; then the values after its text, as many as fit and the part for the others. None for a turned
    /// tab, which says its text alone, and for a label with less room than its text needs.
    static func placedParts(of label: AdornmentLabel, face: Face, in frame: CGRect, turned: Bool) -> [PlacedPart] {
        guard !turned else { return [] }
        guard case .text(_, let size, _, let count, let width, let line) = face else {
            return label.ownPart.map { [PlacedPart(id: $0.id, spoken: $0.spoken, rect: frame, words: [], isMore: false)] } ?? []
        }
        var placed: [PlacedPart] = []
        if let note = label.ownPart, let count {
            // The note keeps the capsule's end.
            let width = count.size().width.rounded(.up)
            let words = CGRect(x: frame.maxX - rowPadding - width, y: frame.midY - size.height / 2, width: width, height: size.height)
            let setting = AdornmentPartsSetting.label
            let box = CGRect(x: words.minX - setting.padding, y: frame.midY - setting.boxHeight / 2, width: width + 2 * setting.padding, height: setting.boxHeight)
            placed.append(PlacedPart(id: note.id, spoken: note.spoken, rect: box,
                                     words: [PlacedPart.Word(id: nil, ink: .value, string: count, rect: words, box: box)], isMore: false))
        }
        guard let line else { return placed }
        let room = frame.width - (width - line.room.total)
        guard room >= 0 else { return placed }
        return placed + line.placed(from: frame.minX + rowPadding + lead(of: label, in: .aboveTopLeft) + size.width, around: frame.midY, in: room)
    }

    /// The box round a part that is lit or pointed at: its fill, and the look's line round it.
    fileprivate static func drawBox(_ box: CGRect, fill: CGColor?, look: AdornmentPartLook?, corner: CGFloat, in cg: CGContext) {
        guard !box.isNull else { return }
        func path(_ box: CGRect, _ radius: CGFloat) -> CGPath {
            let radius = min(radius, box.width / 2, box.height / 2)
            return CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        cg.saveGState()
        defer { cg.restoreGState() }
        if let fill {
            cg.addPath(path(box, corner))
            cg.setFillColor(fill)
            cg.fillPath()
        }
        if let look, let line = look.line, look.lineWidth > 0 {
            cg.addPath(path(box.insetBy(dx: -look.lineWidth / 2, dy: -look.lineWidth / 2), corner + look.lineWidth / 2))
            cg.setStrokeColor(line)
            cg.setLineWidth(look.lineWidth)
            cg.strokePath()
        }
    }
}
