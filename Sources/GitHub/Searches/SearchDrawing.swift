import Canvas
import CoreGraphics

/// Draws a search's card: what it found, a row each: how it stands, its title, and which it is. Where they go is `SearchForm`'s.
@MainActor
enum SearchDrawing {
    static func draw(_ face: CardFace, in frame: CGRect, _ context: RenderContext) {
        CardDrawing.draw(face, .search, in: frame, context, by: layOut)
    }

    static func layOut(_ face: CardFace, _ form: CardForm, _ size: CGSize, dark: Bool) -> CardPieces {
        var pieces = CardPieces(CardStyle.inks(face.tone, dark: dark))
        let search = SearchForm(face, size: size)
        for (index, line) in face.lines.prefix(SearchForm.room(size)).enumerated() {
            pieces.line(line, in: search.row(index), as: CardWordsField.line(index))
        }
        if face.isWaiting, face.lines.isEmpty { pieces.waiting((0..<SearchForm.room(size)).map(search.row)) }
        for (index, found) in face.found.prefix(search.shown).enumerated() {
            pieces.line(found.line, in: search.row(index), as: CardWordsField.found(found.name))
        }
        if search.hasFoot {
            let row = search.foot, end = row.maxX - CardStyle.inset
            let start = face.foot.map { pieces.trailing($0, CardStyle.trailingFont, pieces.inks.quiet, endingAt: end, middle: row.midY) } ?? end
            if search.hidden > 0 {
                pieces.text(SearchStyle.more(search.hidden), CardStyle.noteFont, pieces.inks.quiet, at: CardStyle.wordsInset, middle: row.midY,
                            room: start - CardStyle.trailingGap - CardStyle.wordsInset)
            }
        }
        return pieces
    }

    /// The card where its text would be too small to read: a bar for each one's title, and one for which it is.
    static func drawSkeleton(_ face: CardFace, in frame: CGRect, _ context: RenderContext) {
        let inks = CardDrawing.skeletonPaper(face.tone, in: frame, context), cg = context.cg
        if CardStyle.rowHeight * context.zoom >= CardStyle.skeletonLeastRow {
            let search = SearchForm(face, size: frame.size)
            cg.setFillColor(inks.skeletonBar)
            func bar(_ length: CGFloat, at start: CGFloat, in row: CGRect) {
                cg.fill(CardDrawing.bar(length, CardStyle.skeletonBarHeight, at: start, in: row, of: frame))
            }
            let lines = face.found.isEmpty ? Array(face.lines.prefix(SearchForm.room(frame.size))) : face.found.prefix(search.shown).map(\.line)
            for (index, line) in lines.enumerated() {
                let row = search.row(index), end = CardDrawing.columns(line.trailing) ?? 0
                bar(min(CardDrawing.columns(line.words) ?? 0, frame.width - CardStyle.inset - end - CardStyle.trailingGap - CardStyle.wordsInset),
                    at: CardStyle.wordsInset, in: row)
                if end > 0 { bar(end, at: frame.width - CardStyle.inset - end, in: row) }
            }
            if face.isWaiting, face.lines.isEmpty {
                for (index, length) in CardStyle.rowBars.prefix(SearchForm.room(frame.size)).enumerated() {
                    bar(length, at: CardStyle.wordsInset, in: search.row(index))
                }
            }
        }
        CardDrawing.ringSkeleton(inks, frame, context)
    }
}
