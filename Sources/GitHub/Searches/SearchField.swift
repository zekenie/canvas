import AppKit
import Canvas
import Dispatch
import Selection
import Titles

/// The field a search is typed again in, over its card where its pill is (Edit Search). Return keeps what reads as one, and marks what doesn't and leaves
/// it to be put right; Escape, or nothing typed, keeps the one it had. One that's on the board already is gone to, and this one left as it was.
@MainActor
enum SearchField {
    static func make(for context: EditContext<SearchCard>) -> EditingView {
        let field = TitleField(title: context.shape?.props.query?.text, systemImage: SearchStyle.symbol, tint: nil, placeholder: SearchStyle.placeholder,
                               name: SearchStyle.fieldName)
        // The pill under it says what it did until this is done.
        field.leastWidth = field.chipWidth
        // Once it is, what the field holds as it closes is not read again.
        var isDone = false
        field.began = { [weak field] in if let field { context.keepInView(field.bounds, skippingNudges: true) } }
        field.finished = { [weak field] ending in
            guard let field else { return }
            let text = field.field.string
            guard ending != .escape, !text.allSatisfy(\.isWhitespace) else {
                isDone = true
                return context.end()
            }
            guard let search = SearchText(typed: text) else {
                field.isWrong = true
                context.service(CardKeeper<SearchCard>.self)?.announce(SearchStyle.unread)
                return
            }
            isDone = true
            context.service(SearchNaming.self)?.settle(search, context)
        }
        // A click elsewhere keeps what reads and is new here, as leaving any field does.
        field.left = { [weak field] in
            guard !isDone, field?.window != nil else { return }
            isDone = true
            if let field, let search = SearchText(typed: field.field.string) {
                context.service(SearchNaming.self)?.keep(search, context)
                // Named, its pill is its name: the field is gone from over it at once.
                field.isHidden = true
            }
            // A turn later: the keyboard is still on its way.
            DispatchQueue.main.async { context.end() }
        }
        return EditingView(view: field, firstResponder: field.field)
    }
}

/// Per editor: giving a search other words, or going to the one that has them already.
@MainActor
final class SearchNaming {
    private weak var editor: CanvasEditor?

    init(editor: CanvasEditor) { self.editor = editor }

    /// Gives the card those words and ends its editing; or, with one of them there already, leaves it and selects that one.
    func settle(_ search: SearchText, _ context: EditContext<SearchCard>) {
        let existing = keep(search, context)
        context.end()
        if let existing { editor?.goTo([existing]) }
    }

    /// Gives the card those words, unless another has them: which is given back.
    @discardableResult
    func keep(_ search: SearchText, _ context: EditContext<SearchCard>) -> ShapeID? {
        guard let editor, context.shape?.props.query != search else { return nil }
        if let existing = editor.card(of: .search(search), besides: context.shapeID) { return existing }
        context.update { $0.query = search }
        return nil
    }
}

extension SearchNaming: EditorService {}
