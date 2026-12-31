import AppKit
import Canvas
import FullPage
import Geometry
import Selection
import TextEditing

// The field a note's words are swapped for another's in: the name in its braces over the words, the notes listed under them.

extension CanvasEditor {
    /// Opens a use's name over its words; false for a pull that's no one note's, one on a page that can't be written, or out of sight.
    @discardableResult
    func openNameField(_ pull: String, of page: ShapeID) -> Bool {
        guard let entry = service(PullEntry.self), let use = entry.use(pull, of: page), !isReadOnly(inFile: page) else { return false }
        endEditing()
        // The field is laid over the card: from a full page, the board first.
        if self.page != nil {
            closePage()
            goTo([page])
        }
        guard let rect = pullRect(pull, of: page) else { return false }
        let choices = NoteChoices(self, from: page), note = file.record(use.note)
        let name = note.flatMap(noteName) ?? entry.noteName(of: use)
        let said = use.field.map { "\(name).\($0)" } ?? name
        // As far over them as a formula's field stands.
        let middle = rect.minY - PullStyle.formulaRise / camera.zoom
        let foot = { @MainActor [weak self] () -> CGFloat in
            guard let self, let foot = pullFoot(pull, of: page) else { return 0 }
            return (min(foot, rect.minY + NoteNameFieldStyle.mostWords) - middle) * camera.zoom
        }
        let view = NoteNameField(said, foot: foot) { typed in
            guard note == nil else { return choices.rows(for: typed, first: use.note) }
            // Its words first, then another note's, then themselves as text.
            let others = choices.rows(for: typed).filter { if case .new = $0.row { false } else { true } }
            let again = typed.isEmpty || typed.caseInsensitiveCompare(name) == .orderedSame
            // A field's value isn't a note's words: nothing is made of it.
            let first: [(row: NoteChoices.Row, item: CaretListItem)] = !again
                ? [(.new(typed), CaretListItem(NoteListStyle.newNote(typed), symbol: "plus", isAction: true))]
                : use.field == nil ? [(.again(name), CaretListItem(NoteListStyle.newNote(name), symbol: "plus", detail: NoteListStyle.withTheseWords, isAction: true))] : []
            return first + others + [(.keep, CaretListItem(PullStyle.keepAsText, symbol: "quote.opening", separated: true, isAction: true))]
        }
        let anchor = CGRect(x: rect.minX, y: middle - PageStyle.lineHeight / 2, width: rect.width, height: PageStyle.lineHeight)
        let card = CanvasCard(id: NoteNameFieldStyle.card, about: page, anchor: anchor,
                              placement: .over(leading: NoteNameFieldStyle.inset, line: NoteNameFieldStyle.height), view: view, firstResponder: view.field,
                              accessibilityLabel: PullStyle.nameField, size: { [weak view] _ in view?.wanted ?? .zero }, didClose: { [weak view] _ in view?.closeList() })
        guard showCard(card) else { return false }
        view.onClose = { [weak self] in self?.closeCard() }
        view.onPick = { [weak self, weak entry] row in
            self?.closeCard()
            entry?.swap(pull, of: page, to: row)
        }
        view.onResize = { [weak self] in self?.cardDidResize() }
        return true
    }
}

/// `{{name}}`, the name typed over and the braces not, on a dark box of its own, with the list in line with it, under the words it's over and what's
/// said of them.
@MainActor
final class NoteNameField: NSView, NSTextViewDelegate {
    let field = NoteNameText(frame: .zero)
    var onPick: (@MainActor (NoteChoices.Row) -> Void)?
    var onClose: (@MainActor () -> Void)?
    var onResize: (@MainActor () -> Void)?
    let list: CaretList
    /// How far under the field's middle what the list stands clear of ends, in view points.
    private let foot: @MainActor () -> CGFloat
    private let initial: String
    private let choices: @MainActor (String) -> [(row: NoteChoices.Row, item: CaretListItem)]
    private(set) var rows: [NoteChoices.Row] = []

    init(_ name: String, foot: @escaping @MainActor () -> CGFloat, choices: @escaping @MainActor (String) -> [(row: NoteChoices.Row, item: CaretListItem)]) {
        initial = name
        self.foot = foot
        self.choices = choices
        var metrics = NoteListStyle.metrics
        metrics.offset = NoteNameFieldStyle.listGap
        list = CaretList(metrics: metrics)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = NoteNameFieldStyle.radius
        layer?.borderWidth = NoteNameFieldStyle.ring
        field.string = name
        field.isRichText = false
        field.drawsBackground = false
        field.font = NoteNameFieldStyle.font
        field.textColor = .white
        field.insertionPointColor = .white
        // On a pill that's dark in either appearance: what's selected is as it is in the dark.
        field.appearance = NSAppearance(named: .darkAqua)
        field.textContainerInset = .zero
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = false
        field.textContainer?.containerSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: NoteNameFieldStyle.height)
        CaretListSubstitutions.off.apply(to: field)
        field.isContinuousSpellCheckingEnabled = false
        field.delegate = self
        field.commitsOnLeaving = false
        field.onExit = { [weak self] in self?.onClose?() }
        field.setAccessibilityLabel(PullStyle.nameField)
        field.owner = self
        addSubview(field)
        for braces in ["{{", "}}"] {
            let label = NSTextField(labelWithString: braces)
            label.font = NoteNameFieldStyle.font
            label.textColor = NoteNameFieldStyle.braces
            label.setAccessibilityElement(false)
            addSubview(label)
        }
        field.selectAll(nil)
        reload()
        place()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NoteNameFieldStyle.fill.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.borderColor = NSColor.controlAccentColor.cgColor }
    }

    private var braceWidth: CGFloat { ceil(("{{" as NSString).size(withAttributes: [.font: NoteNameFieldStyle.font]).width) }

    private var nameWidth: CGFloat {
        // Room for the caret past the last letter.
        ceil((field.string as NSString).size(withAttributes: [.font: NoteNameFieldStyle.font]).width) + 1
    }

    var wanted: CGSize { CGSize(width: NoteNameFieldStyle.inset * 2 + braceWidth * 2 + min(nameWidth, NoteNameFieldStyle.longest), height: NoteNameFieldStyle.height) }

    private func place() {
        let size = wanted, height = ceil(NoteNameFieldStyle.font.ascender - NoteNameFieldStyle.font.descender) + 1, y = (size.height - height) / 2
        let labels = subviews.compactMap { $0 as? NSTextField }
        labels.first?.frame = CGRect(x: NoteNameFieldStyle.inset - 2, y: y, width: braceWidth + 4, height: height)
        field.frame = CGRect(x: NoteNameFieldStyle.inset + braceWidth, y: y, width: size.width - NoteNameFieldStyle.inset * 2 - braceWidth * 2, height: height)
        labels.last?.frame = CGRect(x: field.frame.maxX - 3, y: y, width: braceWidth + 4, height: height)
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) { place() }

    /// The name as it was, all of it selected, lists everything; typed over, what matches.
    private func reload() {
        let typed = field.string == initial && field.selectedRange().length == field.string.utf16.count ? "" : field.string
        let found = choices(typed)
        rows = found.map(\.row)
        list.setRows(found.isEmpty ? [.empty(NoteListStyle.nothing)] : found.map { .item($0.item) })
        field.listWindow?.listDidChange()
    }

    func openList() {
        guard field.listWindow == nil, window != nil else { return }
        let listWindow = CaretListWindow(list, accessibilityLabel: NoteListStyle.label, over: field, anchorRect: { [weak self] in self?.covered }, centered: false,
                                         pick: { [weak self] row in self?.pick(row) }, close: { [weak self] in self?.onClose?() })
        list.onChange = { [weak listWindow] in listWindow?.listDidChange() }
        field.listWindow = listWindow
        listWindow.listDidChange()
    }

    /// The field and the words under it, on the screen.
    private var covered: CGRect? {
        guard let window else { return nil }
        return window.convertToScreen(convert(CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, bounds.midY + foot())), to: nil))
    }

    func closeList() {
        list.onChange = nil
        let listWindow = field.listWindow
        field.listWindow = nil
        listWindow?.dismiss()
    }

    func pick(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        onPick?(rows[row])
    }

    func textDidChange(_ notification: Notification) {
        openList()
        reload()
        onResize?()
        place()
    }
}

/// The name in the field: the list's keys are its own while it's open.
final class NoteNameText: EditingTextView {
    var listWindow: CaretListWindow?
    weak var owner: NoteNameField?

    override var caretListWindow: CaretListWindow? { listWindow }

    /// Its list opens as the keyboard comes, by when the card is where it goes.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { owner?.openList() }
        return became
    }
}

@MainActor
enum NoteNameFieldStyle {
    static let card = "prompts.note"
    static var font: NSFont { NSFont.monospacedSystemFont(ofSize: 13, weight: .regular) }
    static let height: CGFloat = 28
    static let inset: CGFloat = 10
    static let radius: CGFloat = 8
    static let ring: CGFloat = 2
    /// The most of the words the list goes under: past that it covers the rest, to stay by its field.
    static let mostWords: CGFloat = 160
    /// Under the words the list stands clear of.
    static let listGap: CGFloat = 10
    static let longest: CGFloat = 300
    static let fill = NSColor(white: 0.12, alpha: 1)
    static let braces = NSColor(srgbRed: 0.84, green: 0.55, blue: 0.92, alpha: 1)
}
