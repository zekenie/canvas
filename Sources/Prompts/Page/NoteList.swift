import AppKit
import Canvas
import Mentions
import TextEditing
import Titles

/// The list at a `{{` typed in a page.
@MainActor
final class NoteList: PageList {
    private weak var text: PageTextView?
    /// Where the first `{` is.
    private let location: Int
    private let choices: NoteChoices
    private(set) var rows: [NoteChoices.Row] = []
    let list = CaretList(metrics: NoteListStyle.metrics)
    private(set) var window: CaretListWindow?
    private var query: String?
    private let picked: @MainActor (NoteChoices.Row, NSRange, PageTextView) -> Void

    init(_ choices: NoteChoices, at location: Int, in text: PageTextView, picked: @escaping @MainActor (NoteChoices.Row, NSRange, PageTextView) -> Void) {
        self.choices = choices
        self.location = location
        self.text = text
        self.picked = picked
        show(choices.rows(for: ""))
        window = CaretListWindow(list, accessibilityLabel: NoteListStyle.label, over: text, anchor: { [weak self] in
            self.map { NSRange(location: $0.location, length: 2) }
        }, pick: { [weak self] in self?.pick($0) }, close: { [weak self] in self?.shut() })
        list.onChange = { [weak self] in self?.window?.listDidChange() }
        window?.listDidChange()
    }

    func close() {
        list.onChange = nil
        window?.dismiss()
        window = nil
    }

    private func shut() {
        if text?.list === self { text?.list = nil }
    }

    func read(_ text: PageTextView) {
        let words = text.string as NSString, selection = text.selectedRange()
        guard location + 2 <= words.length, words.substring(with: NSRange(location: location, length: 2)) == "{{", selection.length == 0,
              selection.location >= location + 2 else { return shut() }
        var typed = words.substring(with: NSRange(location: location + 2, length: selection.location - location - 2))
        guard !typed.contains(where: { $0.isNewline || $0 == "{" || $0 == "\u{FFFC}" }), typed.count <= NamedNote.longest else { return shut() }
        // Typed whole with two as near: the two of them, and nothing filled until one is picked.
        if typed.hasSuffix("}}") {
            let name = String(typed.dropLast(2))
            guard choices.isTied(name) else { return shut() }
            typed = name
        } else if typed.hasSuffix("}") {
            typed.removeLast()
        }
        guard !typed.contains("}") else { return shut() }
        guard typed != query else { return }
        query = typed
        show(choices.rows(for: typed))
    }

    private func show(_ found: [(row: NoteChoices.Row, item: CaretListItem)]) {
        rows = found.map(\.row)
        list.setRows(found.isEmpty ? [.empty(NoteListStyle.nothing)] : found.map { .item($0.item) })
    }

    func pick(_ index: Int) {
        guard rows.indices.contains(index), let text else { return shut() }
        let words = text.string as NSString
        var end = max(location + 2, text.selectedRange().location)
        // Its closing braces go with it.
        while end < words.length, words.character(at: end) == 0x7D, end - location < NamedNote.longest { end += 1 }
        let row = rows[index]
        shut()
        picked(row, NSRange(location: location, length: end - location), text)
    }
}
