import AppKit
import Canvas
import Formulas
import FormulaWords
import TextEditing

/// The list at a `=` typed in a page: what on the board fits the words typed after it, each saying how much it brings, then the words
/// themselves as a request.
@MainActor
final class PullList: PageList {
    /// None once its window's file has closed.
    private weak var entry: PullEntry?
    private weak var textView: PageTextView?
    /// Where the `=` is, in what the text view shows.
    private let location: Int
    /// How much of the text is after the words.
    private let after: Int
    private var box: PullMark?
    private let list = CaretList(metrics: CaretListMetrics(width: PullStyle.listWidth, rowHeight: PullStyle.listRowHeight, rowsShown: PullStyle.listRows, offset: 0))
    private(set) var window: CaretListWindow?
    private(set) var words = ""
    /// What each row writes: a formula, or nil for the words as a request.
    private var choices: [(title: String, formula: String?)] = []
    private var counts: [String: String] = [:]
    private var counting: Task<Void, Never>?

    /// `words` is where the `=` is with what's after it already: no more than the `=` as it's typed.
    init(_ entry: PullEntry, over textView: PageTextView, at words: NSRange) {
        self.entry = entry
        self.textView = textView
        location = words.location
        after = textView.string.utf16.count - NSMaxRange(words)
    }

    /// Where the `=` and the words after it are, while they're still a formula being asked for.
    private var asked: NSRange? {
        guard let textView else { return nil }
        let text = textView.string as NSString, selection = textView.selectedRange()
        let end = text.length - after
        guard location < end, text.character(at: location) == 0x3D, selection.length == 0, selection.location > location, selection.location <= end else { return nil }
        let range = NSRange(location..<end)
        let words = text.substring(with: range).dropFirst()
        guard words.first?.isWhitespace != true, words.count <= PullStyle.mostWords, !words.contains(where: { $0.isNewline || $0 == "\u{FFFC}" }) else { return nil }
        return range
    }

    func read(_ text: PageTextView) {
        guard let entry, let range = asked, text === textView else {
            if text.list === self { text.list = nil }
            return
        }
        let words = String((text.string as NSString).substring(with: range).dropFirst())
        if let box { box.move(to: range) } else { box = PullMark(range, .typing, over: text) }
        guard words != self.words else { return }
        self.words = words
        counts = [:]
        choices = PullSuggestion.matching(words, in: entry.editor).prefix(PullStyle.listRows - 1).map { ($0.label, $0.formula) }
        if let typed = entry.formula(typed: words, on: text.page) { choices.insert(("= \(typed)", typed), at: 0) }
        else if !words.isEmpty, entry.editor.formulaWords?.isAvailable == true { choices.append(("= \(words)", nil)) }
        show()
        count(on: text.page)
    }

    private func show() {
        guard !choices.isEmpty, let textView else {
            window?.dismiss()
            window = nil
            return
        }
        if window == nil {
            window = CaretListWindow(list, accessibilityLabel: PullStyle.listName, over: textView,
                                     anchor: { [weak self] in self?.asked },
                                     pick: { [weak self] row in self?.pick(row) },
                                     close: { [weak self] in self?.leave() })
            list.onChange = { [weak self] in self?.window?.listDidChange() }
        }
        list.setRows(choices.map { choice in
            CaretListRow.item(CaretListItem(choice.title, symbol: choice.formula == nil ? "sparkles" : "square.on.square", detail: counts[choice.title]))
        })
    }

    /// How much each choice brings, worked out as a formula being written is.
    private func count(on page: ShapeID) {
        counting?.cancel()
        let asked = choices.compactMap { choice in choice.formula.map { (choice.title, $0) } }
        guard !asked.isEmpty, let entry, let formulas = entry.editor.formulas else { return }
        let asks = asked.map { FormulaAsk(FormulaText($0.1, order: .labelsFirst), on: page, allowsSeveral: true, isExplained: false) }
        let words = words
        counting = Task { @MainActor [weak self] in
            guard let told = await formulas.workings(asks), let self, self.words == words else { return }
            for (choice, evaluation) in zip(asked, told) {
                guard case .value(let value) = evaluation.outcome else { continue }
                switch value {
                case .list: counts[choice.0] = PullStyle.lines(PullService.items(of: value).count)
                case .number: counts[choice.0] = value.shown()
                default: counts[choice.0] = PullStyle.lines(value.isBlank ? 0 : 1)
                }
            }
            let highlighted = list.highlighted
            show()
            if let highlighted { list.highlight(row: highlighted) }
        }
    }

    private func pick(_ row: Int) {
        guard choices.indices.contains(row), let range = asked, let textView, let entry else { return }
        let choice = choices[row], words = words
        textView.list = nil
        if let formula = choice.formula {
            entry.insert(FormulaText(formula, order: .labelsFirst), over: range, in: textView)
        } else {
            entry.ask(words, at: range, in: textView)
        }
    }

    /// Escape: the words stay as they're typed.
    private func leave() { textView?.list = nil }

    func close() {
        counting?.cancel()
        window?.dismiss()
        window = nil
        list.onChange = nil
        box?.removeFromSuperview()
    }
}
