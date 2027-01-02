import AppKit
import Canvas
import Palette

/// Draws a card for what it says: its paper and its rows, in full and zoomed out. Given a face and a rect, never a shape, so any
/// face can be drawn, one made by hand among them.
@MainActor
enum CardDrawing {
    /// How a face is laid out on a card of a form and a size: a title and lines, unless a kind lays its own out.
    typealias Layout = @MainActor (_ face: CardFace, _ form: CardForm, _ size: CGSize, _ dark: Bool) -> CardPieces

    /// A card of `form` in `frame`, saying `face`. A form is always laid out by the same `layout`.
    static func draw(_ face: CardFace, _ form: CardForm, in frame: CGRect, _ context: RenderContext, by layout: Layout = layOut) {
        let dark = NSAppearance.currentDrawing().isDark
        paper(in: frame, context)
        CardLayouts.pieces(face, form, frame.size, dark: dark, by: layout).draw(at: frame.origin, corners: CardStyle.cornerRadius, in: context.cg)
    }

    /// The paper alone, over the canvas's shadow.
    static func paper(in frame: CGRect, _ context: RenderContext) {
        context.fillWithShadow(path(frame), NSColor(CardStyle.inks(dark: NSAppearance.currentDrawing().isDark).paper))
    }

    /// The paper's outline.
    static func path(_ frame: CGRect) -> CGPath {
        let radius = min(CardStyle.cornerRadius, frame.width / 2, frame.height / 2)
        return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Lays out a card that is a title and lines: a pull request's, a repository's.
    static func layOut(_ face: CardFace, _ form: CardForm, _ size: CGSize, dark: Bool) -> CardPieces {
        var pieces = CardPieces(CardStyle.inks(dark: dark))
        if form.hasTitle {
            let row = form.titleRow(size.width)
            pieces.title(face.title, note: face.note, in: row, isYours: face.isYours, as: CardWordsField.title)
            pieces.rule(under: row)
        }
        let rows = (0..<form.rows).map { form.row($0, size.width) }
        // An agent's line takes the last row's place.
        let shown = face.says == nil ? rows : Array(rows.dropLast())
        for (index, (line, row)) in zip(face.lines, shown).enumerated() { pieces.line(line, in: row, as: CardWordsField.line(index)) }
        if face.isWaiting, face.lines.isEmpty { pieces.waiting(shown) }
        if let says = face.says { pieces.says(says, on: size, as: CardWordsField.says) }
        return pieces
    }

    // MARK: Zoomed out

    /// The card where its text would be too small to read: its paper, a bar for its title and each line, the line that matters most in its
    /// mark's color, and the dot, so what's the person's and what's wrong are seen from across a board.
    static func drawSkeleton(_ face: CardFace, _ form: CardForm, in frame: CGRect, _ context: RenderContext) {
        let inks = skeletonPaper(in: frame, context), cg = context.cg, dot = face.isYours ? skeletonTurn(on: frame.size, zoom: context.zoom) : nil
        let drawsBars = CardStyle.rowHeight * context.zoom >= CardStyle.skeletonLeastRow
        let shown = face.says == nil ? form.rows : form.rows - 1
        cg.setFillColor(inks.skeletonBar)
        if drawsBars {
            if form.hasTitle {
                cg.fill(bar(columns(face.title) ?? CardStyle.titleBar.width, CardStyle.skeletonBarHeight,
                            at: CardStyle.titleInset(isYours: face.isYours), in: form.titleRow(frame.width), of: frame, after: dot))
            }
            for (index, line) in face.lines.prefix(shown).enumerated() where index != face.loudest?.line {
                let row = form.row(index, frame.width)
                cg.fill(bar(columns(line.words) ?? 0, CardStyle.skeletonBarHeight, at: CardStyle.wordsInset, in: row, of: frame, after: dot))
                if let length = columns(line.trailing) {
                    cg.fill(bar(length, CardStyle.skeletonBarHeight, at: frame.width - CardStyle.inset - length, in: row, of: frame))
                }
            }
            if face.isWaiting, face.lines.isEmpty {
                for (index, length) in CardStyle.rowBars.prefix(shown).enumerated() {
                    cg.fill(bar(length, CardStyle.skeletonBarHeight, at: CardStyle.wordsInset, in: form.row(index, frame.width), of: frame))
                }
            }
        }
        if let loudest = face.loudest, loudest.line < shown, let color = CardStyle.skeletonHues[loudest.ink] {
            loudBar(face.lines[loudest.line], color, in: form.row(loudest.line, frame.width), of: frame, after: dot, cg)
        }
        if face.says != nil { skeletonBand(in: frame, cg) }
        if let dot { drawTurn(dot, inks, of: frame, cg) }
        ringSkeleton(inks, frame, context)
    }

    /// The line that matters most, from the gutter on, as one bar: the mark and its words.
    static func loudBar(_ line: CardFace.Line, _ color: CGColor, in row: CGRect, of frame: CGRect, after dot: CGRect?, _ cg: CGContext) {
        let start = CardStyle.gutterMiddle - CardStyle.markSize / 2, length = CardStyle.wordsInset - start + (columns(line.words) ?? 0)
        cg.setFillColor(color)
        cg.fill(bar(length, CardStyle.skeletonLoudBar, at: start, in: row, of: frame, after: dot))
    }

    /// An agent's line's yellow, across the foot.
    static func skeletonBand(in frame: CGRect, _ cg: CGContext) {
        cg.setFillColor(CardStyle.band.cgColor)
        cg.fill(CGRect(x: frame.minX, y: frame.maxY - CardStyle.bandHeight, width: frame.width, height: CardStyle.bandHeight))
    }

    /// A card's paper zoomed out: square.
    static func skeletonPaper(in frame: CGRect, _ context: RenderContext) -> CardStyle.Inks {
        let inks = CardStyle.inks(dark: NSAppearance.currentDrawing().isDark), cg = context.cg
        cg.setFillColor(inks.paper.cgColor)
        cg.fill(frame)
        return inks
    }

    /// The ring round a card zoomed out, over all it holds, where the canvas is nearly its color.
    static func ringSkeleton(_ inks: CardStyle.Inks, _ frame: CGRect, _ context: RenderContext) {
        guard let edge = inks.skeletonEdge else { return }
        let width = CardStyle.skeletonEdgeWidth / context.zoom, inside = frame.insetBy(dx: width, dy: width), cg = context.cg
        if !inside.isEmpty { cg.addRect(inside) }
        cg.addRect(frame)
        cg.setFillColor(edge)
        cg.fillPath(using: .evenOdd)
    }

    /// How long a bar for `text` is, from its letters alone; nil for none.
    static func columns(_ text: String?) -> CGFloat? {
        guard let text, !text.isEmpty else { return nil }
        return CGFloat(SkeletonText.columns(of: text, upTo: CardStyle.skeletonMostColumns)) * CardStyle.skeletonColumn
    }

    /// A bar in `row` of a card in `frame`, no longer than there's room for. It starts after `dot` where that reaches into it, a part of the dot's
    /// width away.
    static func bar(_ length: CGFloat, _ height: CGFloat, at start: CGFloat, in row: CGRect, of frame: CGRect, after dot: CGRect? = nil) -> CGRect {
        let top = row.midY - height / 2
        var start = start
        if let dot, dot.minY < top + height, top < dot.maxY { start = max(start, dot.maxX + dot.width * CardStyle.skeletonTurnGap) }
        return CGRect(x: frame.minX + start, y: frame.minY + top, width: max(0, min(length, frame.width - CardStyle.inset - start)), height: height)
    }

    /// Where the dot is on a card this big, from its corner: where it is up close, and never smaller on screen than it takes to be seen, so it grows
    /// over the rows under it, whose bars start after it. `start`: what it stands clear of at the left.
    static func skeletonTurn(on size: CGSize, zoom: CGFloat, middle: CGFloat? = nil, after start: CGFloat = 0) -> CGRect {
        let edge = CardStyle.skeletonTurnEdge / zoom, middle = middle ?? CardStyle.topInset + CardStyle.titleHeight / 2 + 1
        let side = max(0, min(max(CardStyle.turnSize, CardStyle.skeletonLeastTurn / zoom), size.height - 2 * edge, size.width - start - 2 * edge))
        return CGRect(x: max(start + edge, CardStyle.gutterMiddle - side / 2), y: min(max(edge, middle - side / 2), size.height - edge - side), width: side, height: side)
    }

    static func drawTurn(_ dot: CGRect, _ inks: CardStyle.Inks, of frame: CGRect, _ cg: CGContext) {
        cg.setFillColor(inks.turn.cgColor)
        cg.fillEllipse(in: dot.offsetBy(dx: frame.minX, dy: frame.minY))
    }
}

/// The fields of a card's words: what each is laid out as (`CardPieces`) and found by (`FindableText.field`).
enum CardWordsField {
    static let title = "title"
    static let number = "number"
    static let says = "says"
    static func line(_ index: Int) -> String { "line \(index)" }
    static func rowTitle(_ name: PullName) -> String { "title of \(name.short)" }
    static func found(_ name: FoundName) -> String { "found \(name.text)" }
    static func rowWords(_ name: PullName) -> String { "words of \(name.short)" }
}

/// Cards laid out, kept by what each says and how big it is: a card's text is set when that changes and never as a frame is drawn.
@MainActor
public enum CardLayouts {
    private struct Key: Hashable {
        let face: CardFace
        let form: CardForm
        let size: CGSize
        let dark: Bool

        func hash(into hasher: inout Hasher) {
            hasher.combine(face.title)
            for line in face.lines { hasher.combine(line.words) }
            for row in face.rows { hasher.combine(row.name) }
            for found in face.found { hasher.combine(found.name) }
            hasher.combine(dark)
        }
    }

    /// How many are kept; past it the lot is let go.
    static let capacity = 2048
    private static var kept: [Key: CardPieces] = [:]
    /// How many cards have been laid out, for the tests that say a frame lays out none.
    public private(set) static var laidOut = 0

    static func pieces(_ face: CardFace, _ form: CardForm, _ size: CGSize, dark: Bool, by layout: CardDrawing.Layout) -> CardPieces {
        let key = Key(face: face, form: form, size: size, dark: dark)
        if let pieces = kept[key] { return pieces }
        if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
        let pieces = layout(face, form, size, dark)
        laidOut += 1
        kept[key] = pieces
        return pieces
    }
}
