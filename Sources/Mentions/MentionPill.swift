import AppKit
import Canvas
import Palette

/// A mention as one character of text (U+FFFC): the pill. Its target lives on the attachment, not
/// in an attribute, so text typed beside it never inherits the mention. It draws through `image`
/// (a drawing handler, run again at each device scale, so it's sharp at any zoom) and `bounds`,
/// which TextKit 2 and string drawing both honor: the canvas and the note's editor draw it alike.
///
/// Its metrics come from its style's font (an em): as tall as a line holds without growing, its
/// bottom just above the font's descender, the kind's symbol (in a slot as wide whatever the symbol,
/// so the pill is as wide as its label makes it) then the label, whole up to 16 em wide (or its text's
/// width, if narrower). A longer label breaks between words, with the text it's in (`MentionFlow.words`):
/// this is then the pill's first piece, and `rest` the others, a character each, which draw as one pill
/// cut where its lines end. In a line of its own, a value's or a field's, it's one piece, ending in "…"
/// (`MentionFlow.cut`, what one made by itself is). Live, it's the text's color at 10% on
/// a shape's surface, the system's on a neutral one, white with a hairline outline and no symbol
/// on an outlined one, a capsule with its symbol in the text's color on a card of them; selected, the selection's colors; naming a
/// shape that isn't there or can't be mentioned, a dashed outline and the name it holds, in
/// italic, with no symbol.
@MainActor
public final class MentionAttachment: NSTextAttachment {
    /// What it names: a shape, or one of its rows (`part`).
    public let target: PartAddress
    /// The name the mention holds: what it shows while its target isn't live.
    public private(set) var storedLabel: String
    public private(set) var resolution: MentionResolution
    public let style: MentionTextStyle
    /// The widest the text it's in allows; nil for no limit but its own.
    public let widthLimit: CGFloat?
    /// How it takes a name wider than its line.
    let flow: MentionFlow
    /// The pieces after this one, in order, a character each: none for a pill whole on one line. As many as it was made
    /// with, whatever it's called later: the text it's in holds them.
    public private(set) var rest: [MentionContinuation] = []
    /// How many characters of its text it takes: this one, and one for each piece after it.
    public var length: Int { 1 + rest.count }
    /// Drawn in the selection's colors: a text view sets it while the pill is in its selection,
    /// since the system's highlight draws behind attachments.
    public var isSelected = false {
        didSet { if isSelected != oldValue { layOut() } }
    }

    /// A pill by itself: one piece, ending in "…" where its name is too wide.
    public convenience init(target: PartAddress, storedLabel: String, resolution: MentionResolution, style: MentionTextStyle, width: CGFloat? = nil) {
        self.init(target: target, storedLabel: storedLabel, resolution: resolution, style: style, width: width, flow: .cut)
    }

    /// A pill for a text of a host's own on lines `width` wide: a longer name flows with the words, in as many characters
    /// as `length(wrapping:)` says of it, which whoever holds the text puts on it with `add(to:at:)`.
    public convenience init(target: PartAddress, storedLabel: String, resolution: MentionResolution, style: MentionTextStyle, wrappingAt width: CGFloat?) {
        self.init(target: target, storedLabel: storedLabel, resolution: resolution, style: style, width: width, flow: .edited(count: nil))
    }

    /// How many characters a pill made to wrap takes, by the name it shows: the same however wide its line.
    public static func length(wrapping label: String) -> Int { MentionPieces.most(in: label) }

    /// Puts it on the `length` characters (U+FFFC each) of `string` from `location`.
    public func add(to string: NSMutableAttributedString, at location: Int) {
        string.addAttribute(.attachment, value: self, range: NSRange(location: location, length: 1))
        for piece in rest { string.addAttribute(.attachment, value: piece, range: NSRange(location: location + piece.index, length: 1)) }
        if !rest.isEmpty { string.addAttribute(.writingDirection, value: MentionPieces.fromTheLeft, range: NSRange(location: location, length: length)) }
    }

    init(target: PartAddress, storedLabel: String, resolution: MentionResolution, style: MentionTextStyle, width: CGFloat?, flow: MentionFlow) {
        self.target = target
        self.storedLabel = storedLabel
        self.resolution = resolution
        self.style = style
        // A value in a row is one line, whatever text it's in.
        let flow = style.surface == .outlined ? .cut : flow
        self.flow = flow
        widthLimit = width
        let shown = resolution.named(by: style.naming)
        layout = MentionPillLayout(label: shown.shownLabel(stored: storedLabel), resolution: shown, style: style,
                                   isSelected: false, widthLimit: width, flow: flow)
        super.init(data: nil, ofType: nil)
        rest = layout.pieces.indices.dropFirst().map { MentionContinuation(of: self, index: $0) }
        draw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows what a mention of its target shows now: a new image and bounds, if it changed.
    public func update(_ resolution: MentionResolution) {
        guard resolution != self.resolution else { return }
        self.resolution = resolution
        layOut()
    }

    /// Holds another name, what the board holds for the mention now (a text view's pill, once its
    /// text is written): shown only while its target isn't live.
    func hold(_ label: String) {
        guard label != storedLabel else { return }
        storedLabel = label
        if !resolution.isLive { layOut() }
    }

    /// What it reads: what its text calls its live target (`MentionNaming`), else the name it holds, else, holding none, what
    /// its tooltip says.
    public var shownLabel: String { resolution.named(by: style.naming).shownLabel(stored: storedLabel) }

    /// The name to write it with: its live label, else the one it holds.
    public var writtenLabel: String { resolution.appearance?.label ?? storedLabel }

    /// Why it isn't live, for a tooltip: nil while it is.
    public var help: String? { resolution.help }

    /// How it's laid out now.
    public private(set) var layout: MentionPillLayout

    private func layOut() {
        layout = MentionPillLayout(label: shownLabel, resolution: resolution, style: style, isSelected: isSelected, widthLimit: widthLimit,
                                   flow: flow == .cut ? .cut : .edited(count: length))
        draw()
    }

    /// Its bounds and image, and those of the pieces after it, from its layout.
    private func draw() {
        show(piece: 0, in: self)
        for piece in rest { show(piece: piece.index, in: piece) }
    }

    private func show(piece index: Int, in attachment: NSTextAttachment) {
        let layout = layout
        let bounds = layout.pieces[index].bounds
        attachment.bounds = bounds
        // Drawn wherever AppKit draws it: the handler holds only the layout, and needs no actor.
        nonisolated(unsafe) let drawn = layout
        let image = NSImage(size: bounds.size, flipped: false) { @Sendable rect in
            drawn.draw(piece: index, in: rect)
            return true
        }
        // Drawn afresh each time, never kept as a bitmap: an image keeps one for every scale it's
        // drawn at, and the canvas keeps thousands of pills built (`MentionTextMemo`), so a pan
        // at 400% would hold hundreds of megabytes of them.
        image.cacheMode = .never
        attachment.image = image
    }
}

extension MentionAttachment: ReadsAsText {
    /// The name it shows, without the "@": what a selection across it is searched for by.
    public var readsAs: String { resolution.appearance?.name(by: style.naming) ?? storedLabel }
}

/// Where a pill's parts go, and in what colors. Made on the main actor (it measures text, with
/// Mentions' style); drawn wherever AppKit draws the pill's image.
public struct MentionPillLayout {
    /// One of its pieces: the whole pill, for one on one line.
    struct Piece: Equatable {
        /// Relative to the baseline, as an attachment's bounds are: its bottom just above the font's
        /// descender. No wider than nothing for a piece with nothing to show (`MentionFlow.edited`).
        let bounds: CGRect
        /// What it says of the name, and where, from its own corner.
        let label: String
        let labelRect: CGRect
        /// Whether the pill begins in it (its symbol, its round corners there) and whether it ends in it.
        let isFirst: Bool
        let isLast: Bool
        /// How far into the pill it starts, were its pieces on one line: where its outline's dashes go on from.
        let offset: CGFloat
    }

    /// In order, never none.
    let pieces: [Piece]
    /// The first piece's bounds: the pill's own, on one line.
    public var bounds: CGRect { pieces[0].bounds }
    public let label: String
    /// Whether a word of its name is on two lines, or cut: it's wider than the line.
    let breaksWord: Bool
    public let isLive: Bool
    let symbol: NSImage?
    /// A row's lead in its chip (an endpoint's `POST`), drawn in the symbol's place; nil for none.
    let chip: Chip?
    let labelFont: NSFont
    let symbolRect: CGRect
    let fill: NSColor?
    let stroke: NSColor?
    let labelColor: NSColor
    let cornerRadius: CGFloat
    let strokeWidth: CGFloat
    let dash: [CGFloat]
    let minDetailScale: CGFloat

    @MainActor
    init(label: String, resolution: MentionResolution, style: MentionTextStyle, isSelected: Bool, widthLimit: CGFloat?, flow: MentionFlow = .cut) {
        let em = style.font.pointSize
        let metrics = style.surface.pill
        let height = (metrics.height * em).rounded()
        let padding = metrics.padding * em
        let appearance = resolution.appearance
        isLive = appearance != nil
        cornerRadius = metrics.corner.map { $0 * em } ?? height / 2
        strokeWidth = isLive ? MentionStyle.outlinedStrokeWidth : MentionStyle.missingStrokeWidth
        dash = isLive ? [] : MentionStyle.missingDash
        minDetailScale = MentionStyle.minDetailScale

        var font = NSFont.systemFont(ofSize: metrics.labelSize * em, weight: .medium)
        if !isLive, let italic = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: font.pointSize) { font = italic }
        labelFont = font

        let colors = Self.colors(for: appearance, style: style, isSelected: isSelected)
        fill = colors.fill
        stroke = colors.stroke
        labelColor = colors.label
        // A row's chip lead ("POST /orders/{id}" as the chip and the path), in the symbol's place, on any surface whose pills have one.
        var label = label
        if let appearance, metrics.hasSymbol, case .chip(let word, let rgb) = appearance.lead, label.hasPrefix(word + " ") {
            let font = NSFont.systemFont(ofSize: MentionStyle.chipLabelSize * em, weight: .bold)
            let wordWidth = ceil((word as NSString).size(withAttributes: [.font: font]).width)
            chip = Chip(word: word, font: font, fill: NSColor(rgb), radius: MentionStyle.chipRadius * em,
                        size: CGSize(width: wordWidth + 2 * MentionStyle.chipPadding * em, height: (MentionStyle.chipHeight * em).rounded()))
            label = String(label.dropFirst(word.count + 1))
        } else {
            chip = nil
        }
        self.label = label
        if chip == nil, let appearance, metrics.hasSymbol,
           let image = NSImage(systemSymbolName: appearance.systemImage, accessibilityDescription: nil)?
               .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: metrics.symbolSize * em, weight: metrics.symbolWeight)
                   .applying(NSImage.SymbolConfiguration(paletteColors: [colors.symbol]))) {
            symbol = image
        } else {
            symbol = nil
        }
        // A live pill's symbol has its slot, whichever symbol it is (or none, if it can't be found); an outlined one has no symbol.
        let slot = chip.map { $0.size.width } ?? metrics.symbolSlot * em
        let gap = chip == nil ? metrics.symbolGap * em : MentionStyle.chipGap * em
        let symbolWidth = isLive && metrics.hasSymbol ? slot + gap : 0
        let lead = padding + symbolWidth
        let measured = ceil((label as NSString).size(withAttributes: [.font: font]).width)
        let natural = ceil(lead + measured + padding)
        let widest = min((style.naming == .headline ? MentionStyle.maxHeadlineWidth : MentionStyle.maxWidth) * em, widthLimit ?? .infinity)
        let lineHeight = ceil(font.ascender - font.descender)
        let bottom = style.font.descender + metrics.aboveDescender * em
        func piece(_ label: String, width: CGFloat, isFirst: Bool, isLast: Bool, offset: CGFloat) -> Piece {
            let x = isFirst ? lead : 0
            return Piece(bounds: CGRect(x: 0, y: bottom, width: width, height: height), label: label,
                         labelRect: CGRect(x: x, y: ((height - lineHeight) / 2).rounded(metrics.labelFit), width: max(0, width - x - (isLast ? padding : 0)), height: lineHeight),
                         isFirst: isFirst, isLast: isLast, offset: offset)
        }
        // How many pieces there have to be, if it's said: only in a text being edited.
        let count: Int? = if case .edited(let count) = flow { max(1, count ?? MentionPieces.most(in: label)) } else { nil }
        // A text with no width is one line, however long: drawn, a name breaks nowhere in it, but is in the pieces it's in
        // where there's a width, so a text measured with none is as wide as one drawn that wide (an arrow's label). A field
        // of one line cuts it, and so does a line with no room for a letter beside the symbol, or a name written from the right.
        var made: [Piece]
        let line = floor(widthLimit ?? .greatestFiniteMagnitude)
        if natural <= widest || flow == .cut || (count != nil && widthLimit == nil) || line < lead + padding + em
            || MentionPieces.isFromTheRight(label) {
            made = [piece(label, width: max(ceil(lead + padding), min(natural, floor(widest))), isFirst: true, isLast: true, offset: 0)]
            breaksWord = natural > widest
        } else {
            let broken = MentionPieces.broken(label, font: font, line: line, lead: lead, end: padding, count: count)
            var offset: CGFloat = 0, isCut = broken.breaksWord
            made = []
            for (index, words) in broken.pieces.enumerated() {
                let isFirst = index == 0, isLast = index == broken.pieces.count - 1
                func width(_ words: String) -> CGFloat {
                    ceil((isFirst ? lead : 0) + ceil((words as NSString).size(withAttributes: [.font: font]).width) + (isLast ? padding : 0))
                }
                // The space after a word that only just fits hangs past the line's end, as a text's does.
                let whole = width(words), shown = whole <= line ? words : MentionPieces.trimmed(words)
                let needed = whole <= line ? whole : width(shown)
                if needed > line { isCut = true }
                made.append(piece(shown, width: max(1, min(needed, line)), isFirst: isFirst, isLast: isLast, offset: offset))
                offset += made[index].bounds.width
            }
            breaksWord = isCut
        }
        while let count, made.count < count { made.append(piece("", width: 0, isFirst: false, isLast: false, offset: 0)) }
        pieces = made

        // Centered in its slot, and no wider: one that's wider is drawn smaller.
        var symbolSize = symbol?.size ?? .zero
        if symbolSize.width > slot { symbolSize = CGSize(width: slot, height: symbolSize.height * slot / symbolSize.width) }
        if let chip { symbolSize = chip.size }
        symbolRect = CGRect(x: padding + (slot - symbolSize.width) / 2, y: ((height - symbolSize.height) / 2).rounded(),
                            width: symbolSize.width, height: symbolSize.height)
    }

    /// Fill, outline, symbol and label colors: the text's own on a shape, the system's on a neutral
    /// surface, the selection's when selected; a dashed outline and a fainter label when not live.
    @MainActor
    private static func colors(for appearance: MentionAppearance?, style: MentionTextStyle, isSelected: Bool)
        -> (fill: NSColor?, stroke: NSColor?, label: NSColor, symbol: NSColor) {
        let base = style.surface == .neutral ? NSColor.labelColor : style.color
        // The base at a strength of its own, and still following the appearance: a pill is built once and drawn in either
        // (a neutral surface's strengths are of the label color taken as opaque).
        func faded(_ strength: CGFloat) -> NSColor {
            style.surface == .neutral ? base.fading(to: strength) : base.dimmed(to: strength)
        }
        if appearance == nil {
            let stroke = faded(MentionStyle.missingStroke)
            let label = faded(MentionStyle.missingLabel)
            return isSelected ? (.selectedTextBackgroundColor, stroke, .selectedTextColor, .selectedTextColor)
                : (nil, stroke, label, label)
        }
        if isSelected { return (.selectedTextBackgroundColor, nil, .selectedTextColor, .selectedTextColor) }
        switch style.surface {
        case .shape:
            return (faded(MentionStyle.shapeFill), nil, base, faded(MentionStyle.shapeSymbol))
        case .neutral:
            return (.quaternaryLabelColor, nil, .labelColor, appearance?.tint ?? .secondaryLabelColor)
        case .outlined:
            return (MentionStyle.outlinedFill, faded(MentionStyle.outlinedStroke), base, base)
        case .capsule:
            return (MentionStyle.capsuleFill, nil, base, base)
        }
    }

    /// Draws a piece in `rect` (its image's, unflipped): the fill or the dashed outline, open where the pill goes on, and,
    /// at a scale its text can be read at, the symbol, in the first, and the label.
    func draw(piece index: Int = 0, in rect: CGRect) {
        let piece = pieces[index]
        guard piece.bounds.width > 0 else { return }
        let inset = stroke == nil ? 0 : strokeWidth / 2
        let isWhole = piece.isFirst && piece.isLast
        if let fill {
            fill.setFill()
            (isWhole ? NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: cornerRadius, yRadius: cornerRadius)
                : shape(of: piece, in: rect.insetBy(dx: 0, dy: inset), inset: inset)).fill()
        }
        if let stroke {
            stroke.setStroke()
            let path = isWhole ? NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: cornerRadius, yRadius: cornerRadius)
                : outline(of: piece, in: rect.insetBy(dx: 0, dy: inset), inset: inset)
            path.lineWidth = strokeWidth
            path.setLineDash(dash, count: dash.count, phase: piece.offset)
            path.stroke()
        }
        guard Self.deviceScale >= minDetailScale else { return }
        if piece.isFirst { symbol?.draw(in: symbolRect) }
        if piece.isFirst, let chip {
            chip.fill.setFill()
            NSBezierPath(roundedRect: symbolRect, xRadius: chip.radius, yRadius: chip.radius).fill()
            let word = NSAttributedString(string: chip.word, attributes: [.font: chip.font, .foregroundColor: NSColor.white])
            let size = word.size()
            word.draw(at: CGPoint(x: symbolRect.midX - size.width / 2, y: symbolRect.midY - size.height / 2))
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        (piece.label as NSString).draw(with: piece.labelRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                 attributes: [.font: labelFont, .foregroundColor: labelColor, .paragraphStyle: paragraph])
    }

    /// A piece of a pill in several, filled: round where the pill begins and ends, straight where it goes on.
    private func shape(of piece: Piece, in rect: CGRect, inset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let left = rect.minX + (piece.isFirst ? inset : 0), right = rect.maxX - (piece.isLast ? inset : 0)
        if piece.isFirst { addEnd(to: path, at: left, in: rect, isLeft: true) } else {
            path.move(to: CGPoint(x: left, y: rect.maxY))
            path.line(to: CGPoint(x: left, y: rect.minY))
        }
        if piece.isLast { addEnd(to: path, at: right, in: rect, isLeft: false) } else {
            path.line(to: CGPoint(x: right, y: rect.minY))
            path.line(to: CGPoint(x: right, y: rect.maxY))
        }
        path.close()
        return path
    }

    /// The same, outlined: its top and its foot, each from its left so dashes go on from the piece before, and its end
    /// where it has one.
    private func outline(of piece: Piece, in rect: CGRect, inset: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        let left = piece.isFirst ? rect.minX + inset + cornerRadius : rect.minX
        let right = piece.isLast ? rect.maxX - inset - cornerRadius : rect.maxX
        for y in [rect.minY, rect.maxY] {
            path.move(to: CGPoint(x: left, y: y))
            path.line(to: CGPoint(x: right, y: y))
        }
        if piece.isFirst { addEnd(to: path, at: rect.minX + inset, in: rect, isLeft: true, startsAnew: true) }
        if piece.isLast { addEnd(to: path, at: rect.maxX - inset, in: rect, isLeft: false, startsAnew: true) }
        return path
    }

    /// A round end: down the left from the top, or up the right from the foot.
    private func addEnd(to path: NSBezierPath, at x: CGFloat, in rect: CGRect, isLeft: Bool, startsAnew: Bool = false) {
        let radius = min(cornerRadius, rect.height / 2)
        let inner = isLeft ? x + radius : x - radius
        let start = CGPoint(x: inner, y: isLeft ? rect.maxY : rect.minY)
        if startsAnew || path.isEmpty { path.move(to: start) } else { path.line(to: start) }
        if isLeft {
            path.appendArc(withCenter: CGPoint(x: inner, y: rect.maxY - radius), radius: radius, startAngle: 90, endAngle: 180)
            path.appendArc(withCenter: CGPoint(x: inner, y: rect.minY + radius), radius: radius, startAngle: 180, endAngle: 270)
        } else {
            path.appendArc(withCenter: CGPoint(x: inner, y: rect.minY + radius), radius: radius, startAngle: 270, endAngle: 360)
            path.appendArc(withCenter: CGPoint(x: inner, y: rect.maxY - radius), radius: radius, startAngle: 0, endAngle: 90)
        }
    }

    /// Draws a pill that is one piece straight into `cg`, a context with y down (the canvas's), in `frame`: what
    /// its attachment's image shows there, with no image made. Its parts go onto the context one
    /// by one, where an image goes on whole: the same wherever the context's alpha is 1.
    @MainActor
    func draw(in frame: CGRect, of cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: frame.minX, y: frame.maxY)
        cg.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
        draw(in: CGRect(origin: .zero, size: frame.size))
        NSGraphicsContext.restoreGraphicsState()
        cg.restoreGState()
    }

    /// A row's lead as its chip: its word, its font, its color and its size.
    struct Chip {
        let word: String
        let font: NSFont
        let fill: NSColor
        let radius: CGFloat
        let size: CGSize
    }

    /// Device pixels per point where it's being drawn now: the canvas's zoom times the screen's.
    static var deviceScale: CGFloat {
        guard let context = NSGraphicsContext.current?.cgContext else { return 1 }
        let t = context.userSpaceToDeviceSpaceTransform
        return hypot(t.a, t.b)
    }
}
