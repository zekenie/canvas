import AppKit
import Canvas
import Palette

/// Draws a stack's card: its heading and how much of it is merged, whose turn it is, and its pull requests on a rail, each with a node, down to the
/// branch they go into. Where they go is `StackForm`'s.
@MainActor
enum StackDrawing {
    static func draw(_ face: CardFace, in frame: CGRect, _ context: RenderContext) {
        CardDrawing.draw(face, .stack, in: frame, context, by: layOut)
    }

    static func layOut(_ face: CardFace, _ form: CardForm, _ size: CGSize, dark: Bool) -> CardPieces {
        var pieces = CardPieces(CardStyle.inks(dark: dark))
        let title = form.titleRow(size.width), isWaiting = face.isWaiting && face.lines.isEmpty && face.rows.isEmpty
        pieces.title(face.title, note: face.note, in: title, isYours: face.isYours, isOptional: true, as: CardWordsField.title)
        pieces.rule(under: title)
        // One nobody can say anything of has its lines alone, a row each.
        for (index, line) in face.lines.enumerated() { pieces.line(line, in: form.row(index, size.width), as: CardWordsField.line(index)) }
        if isWaiting {
            pieces.waiting([form.row(0, size.width)])
            pieces.waitingPulls(StackForm.waiting(face, size: size))
        } else if !face.rows.isEmpty {
            pieces.pulls(face, StackForm(face, size: size))
        }
        if let says = face.says { pieces.says(says, on: size, as: CardWordsField.says) }
        return pieces
    }

    // MARK: Zoomed out

    /// The card where its text would be too small to read: a bar for each pull request beside its node, and in color what failed.
    static func drawSkeleton(_ face: CardFace, in frame: CGRect, _ context: RenderContext) {
        let inks = CardDrawing.skeletonPaper(in: frame, context), cg = context.cg, form = CardForm.stack
        let drawsBars = CardStyle.rowHeight * context.zoom >= CardStyle.skeletonLeastRow, height = CardStyle.skeletonBarHeight
        let dot = face.isYours ? CardDrawing.skeletonTurn(on: frame.size, zoom: context.zoom) : nil
        let isWaiting = face.isWaiting && face.lines.isEmpty && face.rows.isEmpty
        let stack = isWaiting ? StackForm.waiting(face, size: frame.size) : StackForm(face, size: frame.size)
        func bar(_ length: CGFloat, at start: CGFloat, in row: CGRect, _ color: CGColor = inks.skeletonBar) {
            cg.setFillColor(color)
            cg.fill(CardDrawing.bar(length, height, at: start, in: row, of: frame, after: dot))
        }
        func trailingBar(_ text: String?, in row: CGRect, _ color: CGColor = inks.skeletonBar) {
            if let length = CardDrawing.columns(text) { bar(length, at: frame.width - CardStyle.inset - length, in: row, color) }
        }

        let title = form.titleRow(frame.width)
        if drawsBars, let length = CardDrawing.columns(face.title) { bar(length, at: CardStyle.titleInset(isYours: face.isYours), in: title) }
        for (index, line) in face.lines.enumerated() {
            let row = form.row(index, frame.width)
            if let mark = line.mark, let color = CardStyle.skeletonHues[mark.ink] {
                CardDrawing.loudBar(line, color, in: row, of: frame, after: dot, cg)
            } else if drawsBars {
                bar(CardDrawing.columns(line.words) ?? 0, at: CardStyle.wordsInset, in: row)
            }
        }
        if isWaiting, drawsBars { bar(CardStyle.rowBars[0], at: CardStyle.wordsInset, in: form.row(0, frame.width)) }

        let node = max(CardStyle.skeletonNode, CardStyle.skeletonLeastNode / context.zoom)
        for index in stack.shown {
            let place = stack.pull(index), row = isWaiting ? nil : face.rows[index]
            let middle = CGPoint(x: frame.minX + CardStyle.gutterMiddle, y: frame.minY + place.minY + CardStyle.nodeMiddle)
            // One the dot has grown over isn't drawn.
            if dot.map({ frame.minY + $0.maxY <= middle.y - node / 2 }) ?? true {
                cg.setFillColor(row?.place == .next ? CardStyle.skeletonNext : row?.place == .merged ? inks.color(of: .merged).cgColor : inks.skeletonBar)
                cg.fillEllipse(in: CGRect(x: middle.x - node / 2, y: middle.y - node / 2, width: node, height: node))
            }
            guard drawsBars else { continue }
            let top = CGRect(x: 0, y: place.minY, width: place.width, height: CardStyle.pullTitleHeight)
            bar(row.flatMap { CardDrawing.columns($0.title) } ?? CardStyle.pullBars[0], at: CardStyle.wordsInset, in: top)
            // What failed is said by color; what passed, by nothing.
            if let checks = row?.checks, let color = checks.mark.flatMap({ CardStyle.skeletonHues[$0.ink] }) {
                trailingBar(checks.words, in: CGRect(x: 0, y: top.maxY, width: place.width, height: CardStyle.pullWordsHeight), color)
            }
        }
        if face.says != nil { CardDrawing.skeletonBand(in: frame, cg) }
        if let dot { CardDrawing.drawTurn(dot, inks, of: frame, cg) }
        CardDrawing.ringSkeleton(inks, frame, context)
    }
}

extension CardPieces {
    /// The pull requests `form` shows, on their rail, and the foot.
    fileprivate mutating func pulls(_ face: CardFace, _ form: StackForm) {
        let first = form.pull(form.shown.lowerBound), top = first.minY + (form.shown.lowerBound > 0 ? -CardStyle.railRise : CardStyle.nodeMiddle)
        let end = form.hasFoot ? form.foot.minY + 1 : form.size.height - CardStyle.bandHeight
        rail(CGRect(x: CardStyle.gutterMiddle - CardStyle.railWidth / 2, y: top, width: CardStyle.railWidth, height: end - top))
        for index in form.shown { pull(face.rows[index], in: form.pull(index)) }
        if form.hasFoot { foot(face.base, more: form.hidden, in: form.foot) }
    }

    /// One pull request: its title and its number, its words and its checks under them. A merged one's title is as quiet as its words.
    private mutating func pull(_ row: CardFace.Row, in place: CGRect) {
        let middle = place.minY + CardStyle.pullTitleHeight / 2, under = place.minY + CardStyle.pullTitleHeight + CardStyle.pullWordsHeight / 2
        let start = CardStyle.wordsInset, end = place.maxX - CardStyle.inset
        node(row.place, centeredAt: CGPoint(x: CardStyle.gutterMiddle, y: place.minY + CardStyle.nodeMiddle))
        let isDone = row.place == .merged || row.place == .closed
        var room = trailing(row.name.short, CardStyle.trailingFont, inks.quiet, endingAt: end, middle: middle) - CardStyle.trailingGap - start
        text(row.title, CardStyle.wordsFont, isDone ? inks.quiet : inks.ink, at: start, middle: middle, room: room,
             as: CardWordsField.rowTitle(row.name))
        room = end - start
        if let checks = row.checks {
            let ink = checks.mark?.ink == .wrong ? inks.color(of: .wrong) : inks.quiet, mark = checks.mark.map { _ in CardStyle.checkSize + CardStyle.checkGap } ?? 0
            let least = start + CardStyle.leastWords + CardStyle.trailingGap + mark
            let from = trailing(checks.words, CardStyle.noteFont, ink, endingAt: end, middle: under, notBefore: least)
            if let symbol = checks.mark?.symbol {
                self.mark(symbol, ink, CardStyle.checkSize, centeredAt: CGPoint(x: from - CardStyle.checkGap - CardStyle.checkSize / 2, y: under))
            }
            room = from - mark - CardStyle.trailingGap - start
        }
        text(row.words, CardStyle.noteFont, inks.quiet, at: start, middle: under, room: room, as: CardWordsField.rowWords(row.name))
    }

    /// The branch they go into, and how many aren't shown.
    private mutating func foot(_ base: String?, more: Int, in row: CGRect) {
        let middle = row.minY + CardStyle.pullTitleHeight / 2, start = CardStyle.wordsInset
        var end = row.maxX - CardStyle.inset
        if more > 0 {
            end = trailing(StackStyle.more(more), CardStyle.noteFont, inks.quiet, endingAt: end, middle: middle) - CardStyle.trailingGap
        }
        guard let base else { return }
        mark(CardStyle.baseSymbol, inks.quiet, CardStyle.baseSize, centeredAt: CGPoint(x: CardStyle.gutterMiddle, y: middle))
        text(base, CardStyle.trailingFont, inks.quiet, at: start, middle: middle, room: end - start)
    }

    /// Pull requests nothing is known of: hollow nodes on a rail, and bars.
    fileprivate mutating func waitingPulls(_ form: StackForm) {
        let first = form.pull(form.shown.lowerBound).minY + CardStyle.nodeMiddle, last = form.pull(form.shown.upperBound - 1).minY + CardStyle.nodeMiddle
        rail(CGRect(x: CardStyle.gutterMiddle - CardStyle.railWidth / 2, y: first, width: CardStyle.railWidth, height: last - first))
        for index in form.shown {
            let place = form.pull(index)
            node(nil, centeredAt: CGPoint(x: CardStyle.gutterMiddle, y: place.minY + CardStyle.nodeMiddle))
            for (width, middle) in zip(CardStyle.pullBars, [CardStyle.nodeMiddle, CardStyle.pullTitleHeight + CardStyle.pullWordsHeight / 2]) {
                bar(CGRect(x: CardStyle.wordsInset, y: place.minY + middle - CardStyle.rowBar / 2, width: width, height: CardStyle.rowBar))
            }
        }
    }
}
