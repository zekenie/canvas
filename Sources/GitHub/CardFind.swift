import AppKit
import Canvas
import Find
import Palette
import Scheduling

/// Find over the cards: the title, the lines under it, a stack's pull requests, what a search found and an agent's line, a text each, marked where the
/// card's own layout puts them. What's at a line's end (how long, how many) and at a card's foot isn't searched.
@MainActor
enum CardFind {
    static func register(into registrar: inout PluginRegistrar, saying faces: CardFaces) {
        registrar.service { CardFindWatch(editor: $0) }
        register(into: &registrar, PullRequestCard.self, .pull, saying: faces, by: CardDrawing.layOut)
        register(into: &registrar, StackCard.self, .stack, saying: faces, by: StackDrawing.layOut)
        register(into: &registrar, RepositoryCard.self, .repository, saying: faces, by: CardDrawing.layOut)
        register(into: &registrar, SearchCard.self, .search, saying: faces, by: SearchDrawing.layOut)
    }

    private static func register<P: ShapeProps>(into registrar: inout PluginRegistrar, _: P.Type, _ form: CardForm, saying faces: CardFaces,
                                                by layout: @escaping CardDrawing.Layout) {
        registrar.findableTexts("card words", of: P.self, texts: { shape, context in
            let face = faces.face(of: AnyShapeRecord(shape), context.service(GitHubBoard.self))
            // A card in a slot draws its title, its number (it has no pill) and, where it's long enough, whose turn it is.
            if let slot = shape[SlotProperty.self], let pull = AnyShapeRecord(shape).typed(as: PullRequestCard.self)?.props.pull {
                let shown = texts(of: face, form).filter { $0.field != CardWordsField.says || HourScale.size(of: slot).height >= SlotCardStyle.saysFits }
                return [FindableText(field: CardWordsField.number, text: pull.short)] + shown.filter {
                    [CardWordsField.title, CardWordsField.says].contains($0.field)
                        || $0.field == CardWordsField.line(0) && SlotCard.hasWords(HourScale.size(of: slot).height)
                }
            }
            return texts(of: face, form)
        }, rects: { shape, field, ranges, context in
            let shapes = context.editor.shapeContext, record = AnyShapeRecord(shape)
            guard let bounds = shapes.geometry(of: shape.id)?.bounds, !bounds.isNull, let frame = record.box else { return ranges.map { _ in [] } }
            let face = faces.face(of: record, context.service(GitHubBoard.self))
            let dark = NSAppearance.currentDrawing().isDark
            let pieces = if let slot = shape[SlotProperty.self], let pull = record.typed(as: PullRequestCard.self)?.props.pull {
                SlotCard.pieces(face, slot, number: pull.short, size: HourScale.size(of: slot), dark: dark)
            } else {
                CardLayouts.pieces(face, form, frame.size, dark: dark, by: layout)
            }
            return ranges.map { range in
                pieces.rects(of: range, in: field).map { $0.offsetBy(dx: frame.minX - bounds.minX, dy: frame.minY - bounds.minY) }
            }
        })
    }

    /// What a card of `form` says in words, as its layout draws them: a line an agent's takes the place of isn't there.
    static func texts(of face: CardFace, _ form: CardForm) -> [FindableText] {
        var texts: [FindableText] = []
        func add(_ field: String, _ words: String?) {
            if let words, !words.isEmpty { texts.append(FindableText(field: field, text: CardPieces.oneLine(words))) }
        }
        if form.hasTitle { add(CardWordsField.title, face.title) }
        let room = form == .stack ? face.lines.count : form.rows - (face.says == nil ? 0 : 1)
        for (index, line) in face.lines.prefix(room).enumerated() { add(CardWordsField.line(index), line.words) }
        for row in face.rows {
            add(CardWordsField.rowTitle(row.name), row.title)
            add(CardWordsField.rowWords(row.name), row.words)
        }
        for found in face.found { add(CardWordsField.found(found.name), found.title) }
        add(CardWordsField.says, face.says)
        return texts
    }
}

/// Tells Find when GitHub's answers change what cards say, which no commit does.
@MainActor
final class CardFindWatch {
    init(editor: CanvasEditor) {
        editor.gitHub?.follow { [weak editor] ids in editor?.find?.textsDidChange(of: ids) }
    }
}

extension CardFindWatch: EditorService {}
