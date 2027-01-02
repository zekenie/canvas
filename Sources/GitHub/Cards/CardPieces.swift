import AppKit
import CoreText
import Palette

/// What a card draws, laid out: lines of text set and cut to their room, marks, rules and bars, each where it goes from the card's top left
/// corner. Made once for what a card says and how wide it is (`CardLayouts`), and drawn as it is every frame after. A card is put together from
/// the calls here, row by row, so every kind's rows are alike.
@MainActor
struct CardPieces {
    private enum Piece {
        case text(CTLine, at: CGPoint)
        case mark(NSImage, CGRect)
        case bar(CGRect)
        case rail(CGRect)
        case node(CGRect, fill: CGColor, ring: CGColor?)
        case band(CGRect)
    }

    /// Part of a field's words as set on one line: where they start in the field (UTF-16), the whole of them uncut, the box they're
    /// drawn in and how far along it they show.
    private struct Span {
        let start: Int
        let length: Int
        let line: CTLine
        let box: CGRect
    }

    let inks: CardStyle.Inks
    private var pieces: [Piece] = []
    private var spans: [String: [Span]] = [:]

    init(_ inks: CardStyle.Inks) { self.inks = inks }

    // MARK: Rows

    /// A title on one line, cut short where there's no room, with `note` at the row's end, and where it's the person's turn a dot before it. With
    /// none, a bar, as it isn't known; or, where `isOptional` says a card may have none, the note in its place.
    mutating func title(_ title: String?, note: String?, in row: CGRect, isYours: Bool, isOptional: Bool = false, as field: String? = nil) {
        let middle = row.midY + 1, start = row.minX + CardStyle.titleInset(isYours: isYours)
        var end = row.maxX - CardStyle.inset
        if isYours { turn(centeredAt: CGPoint(x: row.minX + CardStyle.gutterMiddle, y: middle)) }
        if title == nil, isOptional {
            if let note { text(note, CardStyle.noteFont, inks.quiet, at: start, middle: middle, room: end - start) }
            return
        }
        if let note, !note.isEmpty { end = trailing(note, CardStyle.noteFont, inks.quiet, endingAt: end, middle: middle) - CardStyle.trailingGap }
        if let title {
            text(title, CardStyle.titleFont, inks.ink, at: start, middle: middle, room: end - start, as: field)
        } else {
            bar(CGRect(x: start, y: middle - CardStyle.titleBar.height / 2, width: CardStyle.titleBar.width, height: CardStyle.titleBar.height))
        }
    }

    /// The line under a title.
    mutating func rule(under row: CGRect) {
        pieces.append(.bar(CGRect(x: row.minX + CardStyle.inset, y: row.maxY + ((CardStyle.ruleHeight - 1) / 2).rounded(.down),
                                  width: row.width - 2 * CardStyle.inset, height: 1)))
    }

    /// One line: its mark in the gutter, its words with its comments after them, and what's at its end, the words giving way.
    mutating func line(_ line: CardFace.Line, in row: CGRect, as field: String? = nil) {
        if let mark = line.mark {
            self.mark(mark.symbol, inks.color(of: mark.ink), CardStyle.markSize, centeredAt: CGPoint(x: row.minX + CardStyle.gutterMiddle, y: row.midY))
        }
        let start = row.minX + CardStyle.wordsInset
        var end = row.maxX - CardStyle.inset
        if let text = line.trailing, !text.isEmpty {
            let most = start + CardStyle.leastWords + CardStyle.trailingGap
            end = trailing(text, CardStyle.trailingFont, inks.quiet, endingAt: end, middle: row.midY, notBefore: most) - CardStyle.trailingGap
        }
        let said = line.comments.flatMap(comments)
        let room = end - start - (said.map { CardStyle.trailingGap + $0.width } ?? 0)
        let width = line.isQuiet ? whoAndWhich(line.words, at: start, middle: row.midY, room: room, as: field)
            : text(line.words, CardStyle.wordsFont, inks.ink, at: start, middle: row.midY, room: room, as: field)
        guard let said else { return }
        let x = start + width + CardStyle.trailingGap, bubble = said.bubble.size
        pieces.append(.mark(said.bubble, CGRect(x: x, y: row.midY - bubble.height / 2, width: bubble.width, height: bubble.height)))
        pieces.append(.text(said.count, at: CGPoint(x: x + bubble.width + CardStyle.bubbleGap, y: row.midY + said.drop)))
    }

    /// A last row's words, "priya #431": who, and a little apart which, which is never cut; how wide they came out.
    private mutating func whoAndWhich(_ words: String, at start: CGFloat, middle: CGFloat, room: CGFloat, as field: String?) -> CGFloat {
        guard let mark = words.range(of: " +#", options: .regularExpression),
              let which = Self.set("#" + words[mark.upperBound...], CardStyle.wordsFont, inks.quiet, room: room) else {
            return text(words, CardStyle.wordsFont, inks.quiet, at: start, middle: middle, room: room, as: field)
        }
        let who = text(String(words[..<mark.lowerBound]), CardStyle.wordsFont, inks.quiet, at: start, middle: middle,
                       room: room - which.width - CardStyle.whoGap, as: field)
        let x = who > 0 ? who + CardStyle.whoGap : 0
        pieces.append(.text(which.line, at: CGPoint(x: start + x, y: middle + which.drop)))
        // "#431" starts at the "#", the last of what the pattern matched.
        keep(which, CardStyle.wordsFont, at: start + x, middle: middle, from: words.utf16.distance(from: words.startIndex, to: mark.upperBound) - 1, as: field)
        return x + which.width
    }

    /// How many comments, beside a bubble.
    private func comments(_ count: Int) -> (bubble: NSImage, count: CTLine, drop: CGFloat, width: CGFloat)? {
        guard let bubble = CardSymbols.image(CardStyle.bubble, inks.quiet, on: inks.paper, CardStyle.bubbleSize),
              let set = Self.set("\(count)", CardStyle.trailingFont, inks.quiet, room: .infinity) else { return nil }
        return (bubble, set.line, set.drop, bubble.size.width + CardStyle.bubbleGap + set.width)
    }

    /// An agent's line, on its yellow, at the foot of a card this size.
    mutating func says(_ words: String, on size: CGSize, as field: String? = nil) {
        let band = CGRect(x: 0, y: size.height - CardStyle.bandHeight, width: size.width, height: CardStyle.bandHeight)
        pieces.append(.band(band))
        text(words, CardStyle.bandFont, CardStyle.bandInk, at: CardStyle.inset, middle: band.midY, room: size.width - 2 * CardStyle.inset, as: field)
    }

    /// The bars of rows nothing is known of yet.
    mutating func waiting(_ rows: [CGRect]) {
        for (row, width) in zip(rows, CardStyle.rowBars) {
            bar(CGRect(x: row.minX + CardStyle.wordsInset, y: row.midY - CardStyle.rowBar / 2, width: width, height: CardStyle.rowBar))
        }
    }

    // MARK: What rows are made of

    /// `text` from `start`, its middle at `middle`, ending in "…" where it's wider than `room`; how wide it came out. `field`
    /// keeps where it went, for `rects(of:in:)`.
    @discardableResult
    mutating func text(_ text: String, _ font: NSFont, _ ink: RGB, at start: CGFloat, middle: CGFloat, room: CGFloat,
                       as field: String? = nil) -> CGFloat {
        guard room > 0, let set = Self.set(text, font, ink, room: room) else { return 0 }
        pieces.append(.text(set.line, at: CGPoint(x: start, y: middle + set.drop)))
        keep(set, font, at: start, middle: middle, from: 0, as: field)
        return set.width
    }

    private mutating func keep(_ set: SetLine, _ font: NSFont, at x: CGFloat, middle: CGFloat, from start: Int, as field: String?) {
        guard let field else { return }
        let height = font.ascender - font.descender
        spans[field, default: []].append(Span(start: start, length: CTLineGetStringRange(set.full).length, line: set.full,
                                              box: CGRect(x: x, y: middle - height / 2, width: set.shown, height: height)))
    }

    // MARK: Where words are

    /// Where UTF-16 `range` of `field`'s words (as `oneLine` has them) is drawn, from the card's top left corner: none for what was
    /// cut short or has no room.
    func rects(of range: Range<Int>, in field: String) -> [CGRect] {
        (spans[field] ?? []).compactMap { span in
            let part = range.clamped(to: span.start..<(span.start + span.length))
            guard !part.isEmpty else { return nil }
            let from = CTLineGetOffsetForStringIndex(span.line, part.lowerBound - span.start, nil)
            let to = min(CTLineGetOffsetForStringIndex(span.line, part.upperBound - span.start, nil), span.box.width)
            guard to > from else { return nil }
            return CGRect(x: span.box.minX + from, y: span.box.minY, width: to - from, height: span.box.height)
        }
    }

    /// `text` ending at `end`, starting no nearer than `least`; where it starts. `field` as `text(_:_:_:at:middle:room:as:)` has it.
    mutating func trailing(_ text: String, _ font: NSFont, _ ink: RGB, endingAt end: CGFloat, middle: CGFloat, notBefore least: CGFloat = 0,
                           as field: String? = nil) -> CGFloat {
        guard end > least, let set = Self.set(text, font, ink, room: end - least) else { return end }
        let start = end - set.width
        pieces.append(.text(set.line, at: CGPoint(x: start, y: middle + set.drop)))
        keep(set, font, at: start, middle: middle, from: 0, as: field)
        return start
    }

    mutating func mark(_ symbol: String, _ ink: RGB, _ size: CGFloat, centeredAt middle: CGPoint) {
        guard let image = CardSymbols.image(symbol, ink, on: inks.paper, size) else { return }
        let fit = min(1, CardStyle.widestMark / image.size.width), width = image.size.width * fit, height = image.size.height * fit
        pieces.append(.mark(image, CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height)))
    }

    mutating func bar(_ rect: CGRect) { pieces.append(.bar(rect)) }

    /// The dot that says it's the person's turn.
    mutating func turn(_ size: CGFloat = CardStyle.turnSize, centeredAt middle: CGPoint) {
        pieces.append(.node(CGRect(x: middle.x - size / 2, y: middle.y - size / 2, width: size, height: size), fill: inks.turn.cgColor, ring: nil))
    }

    /// The line a stack's rows hang from.
    mutating func rail(_ rect: CGRect) { pieces.append(.rail(rect)) }

    /// A row's place on it: filled where its pull request is in, hollow till then, with a blue ring round the next to go.
    mutating func node(_ place: CardFace.Row.Place?, centeredAt middle: CGPoint) {
        let size = CardStyle.nodeSize, rect = CGRect(x: middle.x - size / 2, y: middle.y - size / 2, width: size, height: size)
        if place == .merged { return pieces.append(.node(rect, fill: inks.color(of: .merged).cgColor, ring: nil)) }
        let half = CardStyle.nodeRing / 2
        pieces.append(.node(rect.insetBy(dx: half, dy: half), fill: inks.paper.cgColor, ring: (place == .next ? inks.next : inks.nodeRing).cgColor))
    }

    /// One line, whatever GitHub's title or an agent's words hold.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// A line as set: cut to its room, and whole; how wide the cut one is, and how much of that shows the words, the "…" aside.
    private typealias SetLine = (line: CTLine, width: CGFloat, drop: CGFloat, full: CTLine, shown: CGFloat)

    /// A line set in `font`, cut to `room`: how wide it is, and how far its baseline is under its middle, by the font's own height, so a line in
    /// another script sits where the rest do.
    private static func set(_ text: String, _ font: NSFont, _ ink: RGB, room: CGFloat) -> SetLine? {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink.cgColor]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: oneLine(text), attributes: attributes))
        let full = line
        var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        var shown = width
        if width > room {
            let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
            guard let cut = CTLineCreateTruncatedLine(line, Double(room), .end, dots) else { return nil }
            line = cut
            width = CGFloat(CTLineGetTypographicBounds(cut, nil, nil, nil))
            shown = width - CGFloat(CTLineGetTypographicBounds(dots, nil, nil, nil))
        }
        return (line, width, (font.ascender + font.descender) / 2, full, shown)
    }

    // MARK: Drawing

    /// Draws it with the card's corner at `origin`: everything is where it was laid out, nothing measured.
    func draw(at origin: CGPoint, corners: CGFloat, in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: origin.x, y: origin.y)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for piece in pieces {
            switch piece {
            case .text(let line, let place):
                cg.textPosition = place
                CTLineDraw(line, cg)
            case .mark(let image, let rect):
                CardSymbols.draw(image, in: rect, cg)
            case .bar(let rect):
                cg.setFillColor(CardStyle.rule)
                if rect.height > 1 {
                    cg.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil))
                    cg.fillPath()
                } else {
                    cg.fill(rect)
                }
            case .rail(let rect):
                cg.setFillColor(CardStyle.rail)
                cg.fill(rect)
            case .node(let rect, let fill, let ring):
                cg.setFillColor(fill)
                cg.fillEllipse(in: rect)
                if let ring {
                    cg.setStrokeColor(ring)
                    cg.setLineWidth(CardStyle.nodeRing)
                    cg.strokeEllipse(in: rect)
                }
            case .band(let rect):
                cg.setFillColor(CardStyle.band.cgColor)
                cg.addPath(Self.footPath(rect, corners))
                cg.fillPath()
            }
        }
    }

    /// `rect` with only its lower corners rounded, as the card's are.
    static func footPath(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}

/// The marks, SF Symbols in their inks, made once each: one that fills its circle or triangle has the paper's color for what's in it.
@MainActor
enum CardSymbols {
    private struct Key: Hashable {
        let name: String
        let ink: RGB
        let paper: RGB
        let size: CGFloat
    }

    private struct Drawn: Hashable {
        let image: ObjectIdentifier
        let width: Int
        let height: Int
    }

    private static var images: [Key: NSImage] = [:]
    private static var bitmaps: [Drawn: CGImage] = [:]

    static func image(_ name: String, _ ink: RGB, on paper: RGB, _ size: CGFloat) -> NSImage? {
        let key = Key(name: name, ink: ink, paper: paper, size: size)
        if let image = images[key] { return image }
        let colors = name.hasSuffix(".circle.fill") || name.hasSuffix(".triangle.fill") ? [paper, ink] : [ink]
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(NSImage.SymbolConfiguration(paletteColors: colors.map(NSColor.init)))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return nil }
        images[key] = image
        return image
    }

    /// Draws a mark made here. A symbol is worked out again each time AppKit draws it, which was most of a card's cost with a hundred in view, so
    /// each is kept as pixels, by how many it covers: at the next power of two up, so zooming makes a few of each and no more.
    static func draw(_ image: NSImage, in rect: CGRect, _ cg: CGContext) {
        let device = cg.userSpaceToDeviceSpaceTransform, scale = max(hypot(device.a, device.b), hypot(device.c, device.d))
        guard scale.isFinite, scale > 0, rect.width > 0, rect.height > 0 else { return }
        let pixels = min(16, exp2(ceil(log2(scale) - 0.01)))
        let size = Drawn(image: ObjectIdentifier(image), width: max(1, Int((rect.width * pixels).rounded(.up))), height: max(1, Int((rect.height * pixels).rounded(.up))))
        guard let bitmap = bitmaps[size] ?? bitmap(of: image, size) else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        // The card's y goes down, and an image's up.
        cg.translateBy(x: rect.minX, y: rect.maxY)
        cg.scaleBy(x: 1, y: -1)
        cg.interpolationQuality = .high
        cg.draw(bitmap, in: CGRect(origin: .zero, size: rect.size))
    }

    private static func bitmap(of image: NSImage, _ size: Drawn) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        let bitmap = context.makeImage()
        bitmaps[size] = bitmap
        return bitmap
    }
}
