import AppKit
import Canvas
import Mentions
import Types

// A plain note is a sticky: a square of paper with crisp corners, its bottom edge lifting off the board, and its
// few words big, in letters that step down as more is written. A note that holds more than words (a type, or values
// of its own) is a card, drawn as `NoteStyle` says. How big the letters are is only how the note is drawn: its height
// is worked out at the smallest step, `NoteStyle.text`, so nothing a board stores says it and no note grows for it.

extension ShapeRecord where Props == StickyNote {
    /// Whether the note is paper: no schema, no types, no values and no formulas of its own.
    var isPaper: Bool { !mayShowRows }

    /// The letters its words are drawn and edited in, in a box this size: paper's step, or a card's one size. `names` are
    /// the names its mentions show now, where they aren't the ones its text holds (`ShapeContext.mentionNames`).
    @MainActor func letters(in box: CGSize, names: [String]? = nil) -> NoteLetters {
        isPaper ? NoteLetters.fitting(props.text, names: names, in: box) : .card
    }
}

/// One size of a note's letters: the style its render and its editor share, and where the editor's text starts.
@MainActor
struct NoteLetters {
    let text: MentionTextStyle
    /// Where the editor's text starts in the note, so its lines fall on the render's (`NoteStyle.editorInset`).
    let editorInset: NSSize
    /// How much of the box's height words this size may take: big letters leave the note some air.
    let fill: CGFloat
    let skeleton: SkeletonTextMetrics

    /// A card's, and the smallest of paper's: what a note's height is worked out at.
    static let card = NoteLetters(text: NoteStyle.text, editorInset: NoteStyle.editorInset, fill: 1, skeleton: NoteStyle.skeletonText)
    /// Paper's, the biggest first. A few set sizes, not any: a board of notes stays calm, and the letters change
    /// size a few times as a note is written, not with every word.
    static let steps: [NoteLetters] = [
        step(30, line: 36, lift: 0, fill: 0.8), step(26, line: 31, lift: 0, fill: 0.8), step(22, line: 26, lift: 0, fill: 0.8),
        step(19, line: 23, lift: 1, fill: 1), step(17, line: 20, lift: 0, fill: 1), card,
    ]

    /// `lift`: how much higher the editor's text starts than the render's, TextKit 2 setting some sizes' glyphs a point
    /// lower in a line than string drawing does (measured: 16 and 19 points, no other).
    private static func step(_ size: CGFloat, line: CGFloat, lift: CGFloat, fill: CGFloat) -> NoteLetters {
        NoteLetters(text: MentionTextStyle(font: .systemFont(ofSize: size, weight: .medium), color: NoteStyle.text.color, lineHeight: line),
                    editorInset: NSSize(width: NoteStyle.padding, height: NoteStyle.padding - lift), fill: fill,
                    skeleton: SkeletonTextMetrics(advance: SkeletonTextMetrics.systemFontColumn * size, lineHeight: line,
                                                  barTop: 6.5 * size / 16, barHeight: 8.5 * size / 16))
    }

    private struct Key: Hashable {
        let text: String, names: [String]?
        let width: CGFloat, height: CGFloat
    }
    private static var kept: [Key: Int] = [:]

    /// The biggest letters `text` fits a box this size in with no word broken, nor one of a mention's name, else the smallest;
    /// kept by what it says and the box, since every frame asks. An empty note's are the biggest a line of fits, as its first letter's
    /// are: what is typed starts big, and the caret waiting for it is no taller than the note has room for.
    static func fitting(_ text: MentionText, names: [String]? = nil, in box: CGSize) -> NoteLetters {
        guard box.width > 0, box.height > 0 else { return steps[0] }
        guard !text.stored.isEmpty else { return steps.first { $0.fitsALine(in: box) } ?? card }
        let key = Key(text: text.stored, names: names, width: box.width, height: box.height)
        if let step = kept[key] { return steps[step] }
        if kept.count >= NoteStyle.wordsCacheCapacity { kept.removeAll() }
        let step = steps.indices.dropLast().first { steps[$0].fits(text, names: names, in: box) } ?? steps.count - 1
        kept[key] = step
        return steps[step]
    }

    /// Whether one line of these, whatever it says, is within what they may take of the box: no text laid out, as `linesHeight` would say it.
    private func fitsALine(in box: CGSize) -> Bool { ((text.lineHeight ?? text.font.pointSize) + 0.5).rounded(.up) <= box.height * fill }

    private func fits(_ text: MentionText, names: [String]?, in box: CGSize) -> Bool {
        let room = box.height * fill, size = self.text.font.pointSize, line = self.text.lineHeight ?? size
        // More letters than the box has room for, however narrow: nothing to measure (a pasted log).
        guard CGFloat(Self.leastLetters(of: text)) * 0.2 * size * line <= box.width * room else { return false }
        let string = self.text.measuredString(text, width: box.width, names: names)
        guard NoteStyle.linesHeight(of: string, inner: box.width) <= room, !MentionTextStyle.breaksWordOfName(in: string) else { return false }
        // What a line can't break in, a word with the marks that hold to it, is broken across two if it's wider than one.
        let words = string.string as NSString
        let pieces = CFStringTokenizerCreate(nil, words, CFRange(location: 0, length: words.length), kCFStringTokenizerUnitLineBreak, nil)
        while !CFStringTokenizerAdvanceToNextToken(pieces).isEmpty {
            let piece = CFStringTokenizerGetCurrentTokenRange(pieces)
            var range = NSRange(location: piece.location, length: piece.length)
            // The space after it hangs past the line's end.
            while range.length > 0, let last = Unicode.Scalar(words.character(at: NSMaxRange(range) - 1)), last.properties.isWhitespace { range.length -= 1 }
            if range.length > 0, string.attributedSubstring(from: range).size().width > box.width { return false }
        }
        return true
    }

    /// The letters `text` shows, at the least: as it reads and not as it's stored, a mention's id being longer than its pill,
    /// which is an em of five narrow letters or more.
    private static func leastLetters(of text: MentionText) -> Int {
        text.runs.reduce(0) { count, run in
            switch run {
            case .text(let words): count + words.count
            case .mention: count + 5
            }
        }
    }

    /// How tall one line of words is: an empty note's, while it is edited.
    var oneLineHeight: CGFloat { NoteStyle.linesHeight(of: NSAttributedString(string: " ", attributes: text.attributes), inner: .greatestFiniteMagnitude) }

    /// About the letters `fitting` picks, for a skeleton, which lays out no text: counted by columns, as its bars are, and
    /// read no further than each size has room for.
    static func greeked(_ text: MentionText, in box: CGSize) -> NoteLetters {
        guard box.width > 0, box.height > 0, box.width.isFinite, box.height.isFinite else { return card }
        return steps.dropLast().first { step in
            let columns = max(1, (box.width / step.skeleton.advance).rounded(.down))
            let most = (box.height * step.fill / step.skeleton.lineHeight).rounded(.down)
            var lines: CGFloat = 1, inLine: CGFloat = 0
            func isFull(adding width: CGFloat) -> Bool {
                // Wider than a line, a name too long for one: it goes on from where it is, over as many as it needs.
                if width > columns {
                    let all = inLine + width, filled = (all / columns).rounded(.up) - 1
                    lines += filled
                    inLine = all - filled * columns
                    return lines > most
                }
                inLine += width
                if inLine > columns {
                    lines += 1
                    inLine = width
                }
                return lines > most
            }
            for run in text.runs {
                switch run {
                case .mention(_, let label):
                    // As wide as its pill, about: its symbol and padding, and its name in smaller letters.
                    if isFull(adding: 3 + 0.75 * CGFloat(label.utf16.count)) { return false }
                case .text(let words):
                    for byte in words.utf8 {
                        if byte == 10 {
                            lines += 1
                            inLine = 0
                            if lines > most { return false }
                        } else if byte < 0x80 || byte >= 0xC0, isFull(adding: byte >= 0xE0 ? 2 : 1) {
                            return false
                        }
                    }
                }
            }
            return true
        } ?? card
    }
}

extension ShapeRecord where Props == StickyNote {
    /// A note a person put down, a sticky's square, that holds more than words by where it landed (made a Task, in a frame that takes
    /// Tasks): a card's size, as wide as its rows need, where the placement puts one that size. Nil for one that is paper still.
    @MainActor func asCardIfNoSticky(placedBy fit: PlacementFit) -> Self? {
        guard !isPaper, props.givenHeight == StickyNote.placedSize.height, props.frame.size == StickyNote.placedSize else { return nil }
        var card = self
        card.props.givenHeight = nil
        card.props.frame = fit.frame(of: StickyNote.defaultSize)
        return card
    }
}

/// How a plain note's paper looks.
@MainActor
enum PaperStyle {
    static let cornerRadius: CGFloat = 1.5

    static func path(_ frame: CGRect) -> CGPath {
        let radius = min(cornerRadius, frame.width / 2, frame.height / 2)
        return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// A strip across the paper, its corners round only where it is the paper's top or its foot.
    static func path(_ strip: CGRect, top: Bool, foot: Bool) -> CGPath {
        let path = CGMutablePath(), radius = min(cornerRadius, strip.width / 2, strip.height)
        let head = top ? radius : 0, base = foot ? radius : 0
        path.move(to: CGPoint(x: strip.minX, y: strip.midY))
        path.addArc(tangent1End: CGPoint(x: strip.minX, y: strip.minY), tangent2End: CGPoint(x: strip.midX, y: strip.minY), radius: head)
        path.addArc(tangent1End: CGPoint(x: strip.maxX, y: strip.minY), tangent2End: CGPoint(x: strip.maxX, y: strip.midY), radius: head)
        path.addArc(tangent1End: CGPoint(x: strip.maxX, y: strip.maxY), tangent2End: CGPoint(x: strip.midX, y: strip.maxY), radius: base)
        path.addArc(tangent1End: CGPoint(x: strip.minX, y: strip.maxY), tangent2End: CGPoint(x: strip.minX, y: strip.midY), radius: base)
        path.closeSubpath()
        return path
    }

    /// Light on the paper's top, fading out by `lightReach` of the way down, then a little shade to its foot, where it
    /// comes off the board. Painted as strips of the paper's color already lit, opaque: a gradient over the paper blends
    /// every pixel of it, which took a frame's time for 40 notes; the strips take a fill's.
    static let light: CGFloat = 0.24, shade: CGFloat = 0.04, lightReach: CGFloat = 0.4
    /// How many strips each is painted in: enough that no two beside each other can be told apart, zoomed in.
    static let lightStrips = 24, shadeStrips = 10

    /// One strip: where it ends, as a share of the paper's height, and its color.
    struct Strip {
        let end: CGFloat
        let color: CGColor
    }
    private static var strips: [CGColor: [Strip]] = [:]

    /// A paper's strips, from its top down, kept by its color; none for a color that shows what's behind it.
    static func strips(of paper: CGColor) -> [Strip] {
        if let kept = strips[paper] { return kept }
        if strips.count >= 256 { strips.removeAll() }
        let made = makeStrips(of: paper)
        strips[paper] = made
        return made
    }

    private static func makeStrips(of paper: CGColor) -> [Strip] {
        guard paper.alpha >= 1, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let parts = paper.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3 else { return [] }
        func lit(_ end: CGFloat, toward tone: CGFloat, by strength: CGFloat) -> Strip {
            let mixed = parts.prefix(3).map { $0 + (tone - $0) * strength }
            return Strip(end: end, color: CGColor(srgbRed: mixed[0], green: mixed[1], blue: mixed[2], alpha: 1))
        }
        let top = (0..<lightStrips).map { index in
            let through = CGFloat(index) / CGFloat(lightStrips), step = 1 / CGFloat(lightStrips)
            return lit(lightReach * (through + step), toward: 1, by: light * (1 - through - step / 2))
        }
        let foot = (0..<shadeStrips).map { index in
            let through = CGFloat(index) / CGFloat(shadeStrips), step = 1 / CGFloat(shadeStrips)
            return lit(lightReach + (1 - lightReach) * (through + step), toward: 0, by: shade * (through + step / 2))
        }
        return top + foot
    }

    /// The shadow under the lifted edge: how far below the paper it reaches and how far past its sides, and how much of
    /// each end is its own (the rest is drawn out to the note's width). Well inside what the canvas draws out of view.
    static let liftReach: CGFloat = 22
    static let liftOut: CGFloat = 10
    static let liftEnd: CGFloat = 36
    /// Drawn once, a blur being what costs: its left end, its middle and its right end.
    static let lift: [CGImage] = {
        let scale: CGFloat = 2, middle: CGFloat = 8
        let end = liftOut + liftEnd, width = (end * 2 + middle) * scale, height = liftReach * scale
        guard let cg = CGContext(data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        // What casts it is off the picture, 7 in from the paper's sides and 3 below its foot, and only its shadow falls in it.
        let away: CGFloat = 1_000
        cg.setShadow(offset: CGSize(width: 0, height: -away), blur: 14 * scale, color: CGColor(gray: 0, alpha: 0.42))
        cg.setFillColor(CGColor(gray: 0, alpha: 1))
        let inset = (liftOut + 7) * scale
        cg.fill(CGRect(x: inset, y: height - 3 * scale + away, width: width - inset * 2, height: 60 * scale))
        guard let whole = cg.makeImage() else { return [] }
        return [(0, end), (end, middle), (end + middle, end)].compactMap { start, length in
            whole.cropping(to: CGRect(x: start * scale, y: 0, width: length * scale, height: height))
        }
    }()
}

extension RenderContext {
    /// A plain note's paper: the shadow under its lifted foot, the paper over it with the shadow every shape has, and
    /// the light on it. The strips are opaque, so what draws a note faded flattens it first, as the core's dimming does.
    func fillPaper(_ frame: CGRect, _ color: NSColor) {
        drawLift(under: frame)
        let path = PaperStyle.path(frame)
        fillWithShadow(path, color)
        light(frame, color.cgColor)
    }

    /// The light on a plain note's paper, in strips that meet on the screen's pixels, so no seam shows between two. The
    /// first and the last have the paper's corners.
    private func light(_ frame: CGRect, _ color: CGColor) {
        let strips = PaperStyle.strips(of: color)
        guard strips.count > 1, frame.height > PaperStyle.cornerRadius * 2 else { return }
        let toPixels = cg.userSpaceToDeviceSpaceTransform, drawn = cg.boundingBoxOfClipPath
        /// The pixel edge nearest a share of the way down, kept off the paper's corners.
        func edge(_ share: CGFloat) -> CGFloat {
            let y = min(max(frame.minY + frame.height * share, frame.minY + PaperStyle.cornerRadius), frame.maxY - PaperStyle.cornerRadius)
            guard toPixels.b == 0, toPixels.c == 0, toPixels.d != 0 else { return y }
            return ((y * toPixels.d + toPixels.ty).rounded() - toPixels.ty) / toPixels.d
        }
        var top = frame.minY
        for (index, strip) in strips.enumerated() {
            let isFirst = top == frame.minY, isLast = index == strips.count - 1
            let end = isLast ? frame.maxY : edge(strip.end)
            // Under a pixel tall: the next one takes its place.
            guard end > top else { continue }
            defer { top = end }
            guard end > drawn.minY, top < drawn.maxY else { continue }
            let rect = CGRect(x: frame.minX, y: top, width: frame.width, height: end - top)
            cg.setFillColor(strip.color)
            if isFirst || isLast {
                cg.addPath(PaperStyle.path(rect, top: isFirst, foot: isLast))
                cg.fillPath()
            } else {
                cg.fill(rect)
            }
        }
    }

    private func drawLift(under frame: CGRect) {
        let parts = PaperStyle.lift
        guard parts.count == 3 else { return }
        let end = min(PaperStyle.liftEnd, frame.width / 2), out = PaperStyle.liftOut, reach = PaperStyle.liftReach
        cg.saveGState()
        // An image is drawn up its own way; the board's y goes down.
        cg.translateBy(x: frame.minX, y: frame.maxY + reach)
        cg.scaleBy(x: 1, y: -1)
        cg.draw(parts[0], in: CGRect(x: -out, y: 0, width: out + end, height: reach))
        if frame.width > 2 * end { cg.draw(parts[1], in: CGRect(x: end, y: 0, width: frame.width - 2 * end, height: reach)) }
        cg.draw(parts[2], in: CGRect(x: frame.width - end, y: 0, width: end + out, height: reach))
        cg.restoreGState()
    }
}
