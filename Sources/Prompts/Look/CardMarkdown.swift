import AppKit
import Canvas

extension PageSheet {
    /// Words that are no file's, an answer's, laid out as a page is, `width` wide with a page's margins: a link in them is words, and nothing in
    /// them runs. Long, they fold to their headings, but for those at the anchors `open`. `editing` is the part that's typed in.
    init(words: String, width: CGFloat, open: [String] = [], editing: PageEditing? = nil) {
        var source = Source(page: ShapeID(), text: words, isMain: false, isOnlyWords: true, open: open, width: width)
        source.reading.editing = editing
        self.init(source)
    }

    /// An answer's words with none of them folded, however long: a full page's.
    init(whole words: String, width: CGFloat, editing: PageEditing? = nil) {
        var source = Source(page: ShapeID(), text: words, isMain: false, isOnlyWords: true, width: width)
        source.reading.isWhole = true
        source.reading.editing = editing
        self.init(source)
    }
}

extension CardPiece {
    /// An answer's words, laid out as `PageSheet(words:)` does; `turn` is given the heading that's pressed.
    public static func markdown(_ text: String, width: CGFloat, open: [String] = [], turn: @escaping @MainActor (_ anchor: String, CanvasEditor) -> Void) -> CardPiece {
        markdown(PageSheet(words: text, width: width, open: open), turn: turn)
    }

    /// The same of a sheet made already, all but the parts a text view stands on now; `more` is its "+N lines" pressed.
    static func markdown(_ sheet: PageSheet, leaving typed: @escaping @MainActor (PageSheet.Slot) -> Bool = { _ in false },
                         more: (@MainActor (CanvasEditor) -> Void)? = nil, turn: @escaping @MainActor (_ anchor: String, CanvasEditor) -> Void) -> CardPiece {
        let presses = sheet.headings.map { heading in
            CardPress(heading.anchor, heading.spoken, rect: heading.rect) { turn(heading.anchor, $0) }
        }
        let rest = sheet.more.flatMap { held in more.map { [CardPress("more", held.words, rect: held.rect, press: $0)] } } ?? []
        return CardPiece(size: CGSize(width: sheet.width, height: sheet.height), presses: presses + rest) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return }
            sheet.draw(at: rect.origin, in: cg, clip: cg.boundingBoxOfClipPath, leaving: typed)
        }
    }
}
