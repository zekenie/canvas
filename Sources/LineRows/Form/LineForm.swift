import AppKit
import Canvas
import TextEditing

// A row's form: a line a stop of what the kind gives (`LineCard`): words in a line field (one per field, one per item of a list),
// a toggle said yes or no, a choice said by its option. It's shown in a row's card on the board (the Card part, a header with the
// row's name over it) and once a row on a shape's full page (the Page part, where what's empty waits in one quiet row, `adds`): what
// shows it is its host (`LineFormHost`), which reads and writes the row and says where the keyboard goes past the form's ends, and
// how it looks is a value (`LineFormLook`). The keys walk it: Tab and ⇧Tab its stops, ↑ ↓ between them; Escape, ⌘↑ and ⌘. are done
// with it; ⌘↩ ends editing; Return in a field is done with it, and in a list opens a line below it (on an empty one, done); Space and
// Return toggle a toggle and open a choice. A line commits as its stop is left (a toggle and a pick at once), the row's step, named
// by the kind.

/// What shows a form, one a form: what it's of (a row; a shape's own lines, where a full page says those), read and written, and what's
/// outside it.
@MainActor
protocol LineFormHost<Row>: AnyObject {
    associatedtype Row: Equatable
    /// What its lines are read and written in: the shape, and the row where it's of one.
    var context: LineContext { get }
    /// What it's of, as stored now; nil where it's gone.
    var stored: Row? { get }
    /// `row` written over `held`, one step the kind names, heard by VoiceOver.
    @discardableResult
    func commit(_ row: Row, over held: Row) -> CardCommit
    /// The same, `row` as its own line at the top of a page says it (an endpoint's path whole). By default no different.
    func commitLead(_ row: Row, over held: Row) -> CardCommit
    /// The lines of `row`, asked again as it changes: its header's name may be another.
    func card(of row: Row) -> LineCard<Row>?
    /// Whether the step that writes `row` over `before` says what it set by its name alone ("Deprecate Endpoint").
    func stepSaysIt(_ row: Row, over before: Row) -> Bool
    /// Lights a shape or a row an offer stands for (nil: none).
    func lights(_ light: PartAddress?)
    /// The form's height, or its longest line, may be another now.
    func didResize()
    /// Done with the form: Escape, ⌘↑, Return in a field.
    func isDone()
    /// ⌘↩: editing ends.
    func endsEditing()
    /// Whether there's anything past the form's ends: false, and Tab comes round, ↑ ↓ stay, with nothing written.
    var goesOn: Bool { get }
    /// A key past the form's first or last stop, its line written: true where the host takes it.
    func passes(_ key: LineKey) -> Bool
    /// A name that stands for a shape was double-clicked, or ⌥⌘↩ pressed in it: false where the host goes nowhere.
    func follows(_ target: PartAddress) -> Bool
    /// The keyboard came to one of its stops.
    func didFocus()
    /// The keyboard left it for somewhere else (a click), its line written.
    func didLeave()
    /// Several lines pasted in one of its own (`text`): true where the host takes them.
    func pastes(_ text: String) -> Bool
}

extension LineFormHost {
    func commitLead(_ row: Row, over held: Row) -> CardCommit { commit(row, over: held) }
    func didFocus() {}
    func didLeave() {}
    func pastes(_ text: String) -> Bool { false }
}

extension LineModel {
    /// Whether the step that writes `row` over `before` says what it set by its name alone: the kind names the step there and the step
    /// back apart ("Deprecate Endpoint", "Undeprecate Endpoint"), where one name for both ("Change Column", "Change Method") says only
    /// that something changed.
    func stepSaysIt(_ row: Row, over before: Row) -> Bool {
        row != before && stepName(of: .change(from: before, to: row)) != stepName(of: .change(from: row, to: before))
    }
}

/// How a form is laid out and drawn, view points.
@MainActor
struct LineFormLook {
    var padding: CGFloat
    /// Room above the first line, under a header where there is one.
    var top: CGFloat
    var showsHeader: Bool
    var lineHeight: CGFloat
    var labelWidth: CGFloat
    /// Lines that hold nothing wait in one quiet row under the others, until one is asked for.
    var folds: Bool
    var bandInset: CGFloat
    /// How a line with no label of its own (the row itself, first) looks, how tall it is, and the room under it before the others; nil
    /// where there's none.
    var lead: (style: LineStyle, height: CGFloat, gap: CGFloat)?
}

/// How tall a form is, which how wide it is decides where the quiet row of what's empty goes over onto more lines.
struct LineFormSize: Equatable {
    /// Its lines, with everything around them.
    var lines: CGFloat
    /// How wide each of the quiet row's words are, and how much of the form's width is beside them.
    var adds: [CGFloat] = []
    var beside: CGFloat = 0
    var lineHeight: CGFloat = 0

    @MainActor func height(in width: CGFloat) -> CGFloat {
        lines + CGFloat(LineFormAdds.places(of: adds, in: width - beside).last.map { $0.line + 1 } ?? 0) * lineHeight
    }
}

/// A row's form, as a test and VoiceOver read it, whatever its rows are.
@MainActor
public class LineFormView: NSView {
    /// The row it is about, as the row is now: the kind is asked again as the card follows the row.
    public internal(set) var header: LineCardHeader
    /// Told when the header changed (the row was renamed, its mark changed): what names the card is named again.
    var headerDidChange: (@MainActor (LineCardHeader) -> Void)?
    /// Shows a choice's menu in place of popping it up (a test chooses from it, as a click would).
    public var menuPresenter: (@MainActor (NSMenu) -> Void)?

    init(header: LineCardHeader) {
        self.header = header
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override var isFlipped: Bool { true }

    /// Its stops, in order: a line's label, a list's items by their place ("notes 2").
    public var stopNames: [String] { [] }
    /// The stop with the keyboard, if one has it.
    public var focusedStop: String? { nil }
    /// What a stop shows: its line, "yes" or "no", its option.
    public func value(of stop: String) -> String? { nil }
    /// The line field of a stop of words.
    public func field(of stop: String) -> LineField? { nil }
    /// The keyboard to a stop, as a key would take it (the one it leaves written).
    public func go(to stop: String) {}
    /// Whether a stop's words are cut at the card's edge, ending in "…" (a line too long for it, without the keyboard).
    public func isCut(_ stop: String) -> Bool { false }
}

/// Which stop: the card's line, and its item in a list (0 for any other line).
struct CardStop: Hashable {
    var line: Int
    var item: Int
}

/// The form of one row of a shape.
@MainActor
final class LineForm<Row: Equatable>: LineFormView {
    private let host: any LineFormHost<Row>
    private let shape: ShapeID
    private let card: LineCard<Row>
    private let editor: CanvasEditor
    /// The row as stored when its lines were last shown: what a line's change is written over.
    private var held: Row
    /// The views of each line: a line of words' fields (one; a list's, an item each), or a toggle's or a choice's control.
    private var texts: [Int: TextLine] = [:]
    private var controls: [Int: LineCardControl] = [:]
    /// The stop with the keyboard (the card's own; the keyboard may be elsewhere while it's shown).
    private var focus = CardStop(line: 0, item: 0)
    /// A move of the keyboard under way: a field it leaves isn't the keyboard leaving the card.
    private var isMoving = false
    /// A commit is waiting for the file to take one (`writeLater`).
    private var writingLater = false
    /// The stops whose words run past the card's edge, and where their "…" is drawn, view points: cut, as every cut text is.
    private var cuts: [CardStop: CGPoint] = [:]
    private let style: LineStyle
    let look: LineFormLook
    /// The lines that hold nothing asked for from the quiet row (`LineFormLook.folds`), shown until they're left holding nothing.
    private var opened: Set<Int> = []
    /// The quiet row of the lines that hold nothing, where the form folds them.
    private var adds: LineFormAdds?
    /// Lines that just changed under the person's eyes (an agent's), lit until the host says (`light(_:)`).
    private var lit: Set<CardStop> = []
    /// What's searched for, marked where the form says it.
    private var query = ""

    /// A line of words: its fields, what each was given, and a list's line opened by Return and not yet written.
    final class TextLine {
        let text: LineCardText<Row>
        let index: Int
        var fields: [LineField] = []
        var clips: [NSView] = []
        var shown: [LineText] = []
        var pending: Int?

        init(_ text: LineCardText<Row>, at index: Int) {
            self.text = text
            self.index = index
        }
    }

    /// Nil where the row is gone.
    init?(card: LineCard<Row>, style: LineStyle, host: any LineFormHost<Row>, look: LineFormLook) {
        guard let stored = host.stored else { return nil }
        self.host = host
        self.card = card
        editor = host.context.editor
        self.look = look
        shape = host.context.shape
        held = stored
        self.style = LineCardStyle.lineStyle(from: style)
        super.init(header: card.header)
        for (index, line) in card.lines.enumerated() {
            switch line.kind {
            case .text(let text): texts[index] = TextLine(text, at: index)
            case .toggle, .choice:
                let control = LineCardControl(label: line.label)
                control.onKey = { [weak self] key in self?.key(key, at: CardStop(line: index, item: 0)) ?? false }
                control.onPress = { [weak self] in self?.press(line: index) }
                control.onFocus = { [weak self] in self?.focused(CardStop(line: index, item: 0)) }
                control.onBlur = { [weak self] in if self?.isMoving == false { self?.foldLeft(for: nil) } }
                if case .choice = line.kind { control.role = .popUpButton } else { control.role = .checkBox }
                addSubview(control)
                controls[index] = control
            }
        }
        if look.folds {
            let adds = LineFormAdds()
            adds.onKey = { [weak self] key in self.map { $0.key(key, at: $0.addsStop) } ?? false }
            adds.onPick = { [weak self] line in self?.open(line) }
            adds.onFocus = { [weak self] in self.map { $0.focused($0.addsStop) } }
            addSubview(adds)
            self.adds = adds
        }
        reload()
        if let first = stops.first { focus = first }
    }

    /// What a click on the lead line's chip shows: the choice the heading says already (an endpoint's method).
    private func pressLead() -> Bool {
        guard let index = card.lines.firstIndex(where: \.isInHeading), case .choice = card.lines[index].kind else { return false }
        press(line: index)
        return true
    }

    /// The labels of its lines, folded ones too: the form of a row whose lines are others now is made again.
    var labels: [String] { card.lines.map(\.label) }

    // MARK: Reading the row

    private var context: LineContext { host.context }

    /// Shows what the row holds now: every line but one with the person's words in it, unless `keepingDrafts` is false (a line
    /// just written, or refused, shows what's stored).
    @discardableResult
    func reload(keepingDrafts: Bool = true) -> Bool {
        guard let stored = host.stored else { return false }
        let countBefore = stops.count
        // The line the keyboard is on stays, whatever it holds now, until it's left.
        if look.folds, let line = lineWithKeyboard { opened.insert(line) }
        opened = opened.filter { $0 == focus.line || !isEmpty($0, in: stored) }
        held = stored
        defer { hideLines() }
        let context = context
        if let fresh = host.card(of: stored)?.header, fresh != header {
            header = fresh
            headerDidChange?(fresh)
        }
        for (index, line) in texts.sorted(by: { $0.key < $1.key }) {
            var lines = line.text.lines(stored, context)
            if line.text.isList {
                if let pending = line.pending { lines.insert(LineText(""), at: min(pending, lines.count)) }
                if lines.isEmpty { lines = [LineText("")] }
            } else {
                lines = [lines.first ?? LineText("")]
            }
            setFields(of: line, count: lines.count, at: index)
            for (item, text) in lines.enumerated() {
                let field = line.fields[item]
                // A line with words of the person's keeps them.
                if keepingDrafts, item < line.shown.count, field.line != line.shown[item], window?.firstResponder === field { continue }
                if item < line.shown.count { line.shown[item] = text } else { line.shown.append(text) }
                field.show(text)
                looks(of: field, in: line)
            }
            line.shown = Array(line.shown.prefix(lines.count))
        }
        for (index, control) in controls {
            switch card.lines[index].kind {
            case .toggle(let get, _):
                control.value = get(stored) ? LineCardStyle.yes : LineCardStyle.no
                control.isFaint = false
            case .choice(let options, let get, _):
                let current = get(stored)
                control.value = current.map { Self.option($0, in: options) } ?? options.first ?? ""
                control.isFaint = current == nil
            case .text: break
            }
        }
        if focus.line >= card.lines.count || !stops.contains(focus) { focus = stops.last { $0.line == focus.line } ?? stops.first ?? focus }
        nameFields()
        needsLayout = true
        needsDisplay = true
        return stops.count != countBefore
    }

    /// An option as listed, for words as stored ("CASCADE" is cascade).
    private static func option(_ stored: String, in options: [String]) -> String {
        options.first { $0.caseInsensitiveCompare(stored) == .orderedSame } ?? stored
    }

    /// `line` holding `count` fields, made or taken down to fit.
    private func setFields(of line: TextLine, count: Int, at index: Int) {
        while line.fields.count < count {
            let field = LineField()
            let clip = NSView()
            clip.clipsToBounds = true
            clip.addSubview(field)
            addSubview(clip)
            let style = lineStyle(of: index)
            field.plain = style.plain
            field.font = style.font
            field.insertionPointColor = style.ink
            field.substitutions = line.text.substitutions
            field.onKey = { [weak self, weak field] key in
                guard let self, let field, let stop = self.stop(of: field) else { return false }
                return self.key(key, at: stop)
            }
            field.onChange = { [weak self, weak field] in
                guard let self, let field, let line = self.textLine(of: field) else { return }
                self.looks(of: field, in: line)
                self.placeFields()
            }
            field.onBlur = { [weak self, weak field] in
                guard let self, let field, let stop = self.stop(of: field) else { return }
                guard !self.isMoving else { return }
                self.commit(stop.line, leaving: stop.item)
                self.foldLeft(for: nil)
                self.host.didLeave()
                // The field slid to its caret slides back, now another has the keyboard.
                self.needsLayout = true
            }
            field.onFocus = { [weak self, weak field] in
                guard let self, let field, let stop = self.stop(of: field) else { return }
                self.focused(stop)
                // Its words shown whole while it has the keyboard: no "…".
                self.needsLayout = true
            }
            field.offering = { [weak self, weak field] in
                guard let self, let field, !self.isReadOnly, let line = self.textLine(of: field) else { return nil }
                return line.text.offers(field.selectedRange().location, field.line, self.context)
            }
            field.draft = { [weak self, weak field] in
                guard let self, let field, let line = self.textLine(of: field), let index = line.fields.firstIndex(where: { $0 === field }) else { return false }
                return index < line.shown.count && field.line != line.shown[index]
            }
            field.onLight = { [weak self] light in self?.host.lights(light) }
            field.onAction = { [weak self, weak field] action, range in
                guard let self, let field, let stop = self.stop(of: field) else { return }
                self.act(action, at: range, in: field, stop: stop)
            }
            field.refusesChanges = { [weak self] in self?.refuses() ?? false }
            field.onFollow = { [weak self] target in self?.host.follows(target) ?? false }
            field.pasteboard = { [weak self] in self?.context.editor.pasteboard }
            field.onPasteLines = { [weak self] text in self?.host.pastes(text) ?? false }
            field.placeholder = line.text.placeholder
            if card.lines[index].isLead { field.onChipPress = { [weak self] in self?.pressLead() ?? false } }
            line.fields.append(field)
            line.clips.append(clip)
        }
        while line.fields.count > count {
            line.fields.removeLast().onBlur = nil
            line.clips.removeLast().removeFromSuperview()
        }
    }

    /// The field's line read as its grammar reads it: its looks.
    private func looks(of field: LineField, in line: TextLine) {
        let look = line.text.look(field.line, context)
        field.show(LineReading<Bool>(row: nil, spans: look.spans, mark: look.mark), style: lineStyle(of: line.index))
        if !query.isEmpty {
            field.highlights += Self.ranges(of: query, in: field.string).map { TextHighlight(range: $0, fill: LineCardStyle.found) }
        }
    }

    private static func ranges(of query: String, in text: String) -> [NSRange] {
        let text = text as NSString
        var found: [NSRange] = [], from = 0
        while from < text.length {
            let next = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: from, length: text.length - from))
            guard next.location != NSNotFound, next.length > 0 else { break }
            found.append(next)
            from = NSMaxRange(next)
        }
        return found
    }

    /// How a line's words look: the line that is the row itself its own way.
    private func lineStyle(of index: Int) -> LineStyle { card.lines[index].isLead ? look.lead?.style ?? style : style }

    /// Whether the shape takes no changes: nothing is typed, and a try shakes it.
    private var isReadOnly: Bool { editor.isReadOnly(shape) }

    private func refuses() -> Bool {
        guard isReadOnly else { return false }
        editor.refuseChanges(to: [shape])
        return true
    }

    // MARK: Lines that hold nothing

    private var lineWithKeyboard: Int? {
        guard let responder = window?.firstResponder as? NSView, responder.isDescendant(of: self) else { return nil }
        return texts.first { $0.value.fields.contains { $0 === responder } }?.key ?? controls.first { $0.value === responder }?.key
    }

    /// Whether a line holds nothing of `row`: no words, off, none picked. The line that is the row itself is never put away for it.
    private func isEmpty(_ index: Int, in row: Row) -> Bool { !card.lines[index].isLead && card.lines[index].isEmpty(row, in: context) }

    /// The lines in the quiet row now.
    private var folded: [Int] {
        guard look.folds, !isReadOnly else { return [] }
        return card.lines.indices.filter { isOffered($0) && !opened.contains($0) && isEmpty($0, in: held) }
    }

    /// Whether the form has a line for the row at all.
    private func isOffered(_ index: Int) -> Bool { card.lines[index].isShown(held) && !(look.folds && card.lines[index].isInHeading) }

    private var addsStop: CardStop { CardStop(line: card.lines.count, item: 0) }

    /// A line asked for from the quiet row: a toggle is on at once, a choice shows its options, and words have the keyboard.
    private func open(_ index: Int) {
        guard card.lines.indices.contains(index), !refuses() else { return }
        if case .toggle = card.lines[index].kind {
            press(line: index)
            move(to: CardStop(line: index, item: 0))
            return host.didResize()
        }
        opened.insert(index)
        focus = CardStop(line: index, item: 0)
        reload()
        host.didResize()
        layoutSubtreeIfNeeded()
        move(to: CardStop(line: index, item: 0))
        if case .choice = card.lines[index].kind { press(line: index) }
    }

    /// The lines opened that hold nothing go back to the quiet row, but the one at `line`.
    private func foldLeft(for line: Int?) {
        let left = opened.filter { index in index != line && isEmpty(index, in: held) && texts[index]?.fields.allSatisfy { $0.isBlank } ?? true }
        guard !left.isEmpty else { return }
        opened.subtract(left)
        hideLines()
        needsLayout = true
        needsDisplay = true
        host.didResize()
    }

    /// What its lines say, by stop: held against what they say after a change, for the ones to light.
    var said: [CardStop: String] {
        stops.reduce(into: [:]) { said, stop in if stop != addsStop { said[stop] = value(at: stop) } }
    }

    /// Lights stops that just changed; none, and they go out.
    func light(_ stops: Set<CardStop>) {
        guard stops != lit else { return }
        lit = stops
        needsDisplay = true
    }

    /// Marks what's searched for where the form says it; empty for nothing.
    func mark(_ query: String) {
        guard query != self.query else { return }
        self.query = query
        for line in texts.values { for field in line.fields { looks(of: field, in: line) } }
    }

    private func textLine(of field: LineField) -> TextLine? { texts.values.first { $0.fields.contains { $0 === field } } }

    private func stop(of field: LineField) -> CardStop? {
        for (index, line) in texts {
            if let item = line.fields.firstIndex(where: { $0 === field }) { return CardStop(line: index, item: item) }
        }
        return nil
    }

    // MARK: Stops

    /// The lines the card has for the row as it is now (`LineCardLine.shown(when:)`).
    private var shownLines: [Int] {
        guard look.folds else { return card.lines.indices.filter(isOffered) }
        return card.lines.indices.filter { isOffered($0) && (opened.contains($0) || !isEmpty($0, in: held)) }
    }

    /// Takes the lines the row has no use for now out of the card, and puts back those it has.
    private func hideLines() {
        let shown = Set(shownLines)
        for (index, line) in texts { for clip in line.clips { clip.isHidden = !shown.contains(index) } }
        for (index, control) in controls { control.isHidden = !shown.contains(index) }
        guard let adds else { return }
        let folded = folded
        adds.isHidden = folded.isEmpty
        adds.show(folded.map { ($0, card.lines[$0].label) })
    }

    /// Every stop, in order: each line's, a list's an item each.
    var stops: [CardStop] {
        shownLines.flatMap { index -> [CardStop] in
            let count = texts[index]?.fields.count ?? 1
            return (0..<max(count, 1)).map { CardStop(line: index, item: $0) }
        } + (folded.isEmpty ? [] : [addsStop])
    }

    private func name(of stop: CardStop) -> String {
        if stop == addsStop { return LineCardStyle.addName }
        let label = card.lines[stop.line].label
        guard let line = texts[stop.line], line.text.isList else { return label }
        return "\(label) \(stop.item + 1)"
    }

    private func responder(of stop: CardStop) -> NSView? {
        if stop == addsStop { return adds }
        if let line = texts[stop.line] { return line.fields.indices.contains(stop.item) ? line.fields[stop.item] : nil }
        return controls[stop.line]
    }

    /// What has the keyboard as the card shows: its first stop.
    var firstResponderStop: NSResponder? { stops.first.flatMap(responder(of:)) }

    override var stopNames: [String] { stops.map(name(of:)) }

    override var focusedStop: String? {
        guard let responder = window?.firstResponder as? NSView else { return nil }
        return stops.first { self.responder(of: $0) === responder }.map(name(of:))
    }

    override func value(of stop: String) -> String? {
        guard let found = stops.first(where: { name(of: $0) == stop }) else { return nil }
        return value(at: found)
    }

    private func value(at stop: CardStop) -> String? {
        if stop == addsStop { return adds?.said }
        if let line = texts[stop.line] { return line.fields.indices.contains(stop.item) ? line.fields[stop.item].string : nil }
        return controls[stop.line]?.value
    }

    override func field(of stop: String) -> LineField? {
        guard let found = stops.first(where: { name(of: $0) == stop }), let line = texts[found.line] else { return nil }
        return line.fields[found.item]
    }

    override func go(to stop: String) {
        guard let found = stops.first(where: { name(of: $0) == stop }) else { return }
        move(to: found)
    }

    override func isCut(_ stop: String) -> Bool {
        guard let found = stops.first(where: { name(of: $0) == stop }) else { return false }
        return cuts[found] != nil
    }

    /// The keyboard came to a stop (a key, a click, VoiceOver).
    private func focused(_ stop: CardStop) {
        focus = stop
        foldLeft(for: stop.line)
        needsDisplay = true
        needsLayout = true
        if let responder = responder(of: stop) { NSAccessibility.post(element: responder, notification: .focusedUIElementChanged) }
        host.didFocus()
    }

    /// The keyboard to `stop`, the line it leaves written first; a stop the write changed is found again by its place, and by
    /// what it was: a list's line before it written away (left empty) moves the ones after it up.
    private func move(to stop: CardStop) {
        let leaving = focus
        isMoving = true
        defer { isMoving = false }
        var target = stop
        if leaving.line != stop.line || texts[leaving.line]?.text.isList == true {
            let line = texts[stop.line]
            let before = line?.fields.count ?? 1
            let above = leaving.line == stop.line ? emptyItems(of: stop.line, before: stop.item) : 0
            commit(leaving.line, leaving: leaving.item)
            if above > 0 { target.item = max(0, stop.item - min(above, before - (texts[stop.line]?.fields.count ?? 1))) }
        }
        let all = stops
        let aimed = all.contains(target) ? target : (all.last { $0.line == stop.line } ?? all.first ?? stop)
        focus = aimed
        if let responder = responder(of: aimed), let window, window.firstResponder !== responder {
            window.makeFirstResponder(responder)
            if let field = responder as? LineField { field.placing { field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0)) } }
        }
        needsDisplay = true
    }

    /// How many of a list's items before `item` hold nothing its grammar reads: the ones a write takes out.
    private func emptyItems(of index: Int, before item: Int) -> Int {
        guard let line = texts[index], line.text.isList else { return 0 }
        return line.fields.prefix(item).filter { line.text.isEmpty($0.line, context) }.count
    }

    // MARK: Committing

    /// A line of words left (`item` of it, the field the keyboard left): the row written with what its lines say, if they changed
    /// what it was shown, one step the kind names. A refusal (the file can't take it, the shape refused and shook) keeps what
    /// was typed where it is, as a row's line keeps its draft; where the file can't take a commit just now (a card closed as a
    /// commit is delivered) it is written a turn later.
    @discardableResult
    private func commit(_ index: Int, leaving item: Int? = nil) -> CardCommit {
        guard let line = texts[index] else { return .unchanged }
        let lines = line.fields.map(\.line)
        // An empty line Return opened and the person left untouched goes.
        let abandoned = item != nil && line.pending == item && line.text.isEmpty(lines[item!], context)
        guard lines != line.shown || abandoned else { return .unchanged }
        guard editor.canTransact else {
            writeLater(index, leaving: item)
            return .refused
        }
        var result = CardCommit.unchanged
        if lines != line.shown, let apart = line.text.writesApart {
            // What the row doesn't hold (its connections): written by the kind, in a step of its own.
            guard apart(lines, held, context) else { return .refused }
            result = .written
        } else if lines != line.shown {
            let written = line.text.write(lines, held, context)
            result = card.lines[index].isLead ? host.commitLead(written, over: held) : host.commit(written, over: held)
            if result == .refused { return .refused }
        }
        line.pending = nil
        // Written, or nothing changed: the lines show what the row holds now.
        let keep = isMoving
        isMoving = true
        reload(keepingDrafts: false)
        isMoving = keep
        host.didResize()
        return result
    }

    /// An action row done in a line of the card ("New type Problem"): what it makes, the line's words standing for it, and the line
    /// written with them, in one step of the action's name, heard by VoiceOver; the caret stays at the end of that line.
    private func act(_ action: LineAction, at range: NSRange, in field: LineField, stop: CardStop) {
        guard editor.canTransact else { return }
        let context = context
        var result = CardCommit.unchanged
        editor.undoHistory.group(action.stepName) {
            guard let made = action.perform(context) else { return }
            field.stand(for: made, at: range)
            result = commit(stop.line)
        }
        guard result == .written else { return }
        editor.announce(action.stepName)
        if let kept = responder(of: stop) as? LineField, let window, window.firstResponder !== kept {
            window.makeFirstResponder(kept)
        }
        if let kept = responder(of: stop) as? LineField { kept.placing { kept.setSelectedRange(NSRange(location: (kept.string as NSString).length, length: 0)) } }
    }

    /// A commit the file couldn't take while it was delivering one: made a turn later, if the line still has words to write.
    private func writeLater(_ index: Int, leaving item: Int?) {
        guard !writingLater else { return }
        writingLater = true
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self else { return }
            self.writingLater = false
            let keep = self.isMoving
            self.isMoving = true
            self.commit(index, leaving: item)
            self.isMoving = keep
        }
    }

    /// Space, Return or a click on a toggle (flipped, written at once) or a choice (its options, the current checked).
    private func press(line index: Int) {
        guard !refuses(), writeTyped() else { return }
        switch card.lines[index].kind {
        case .toggle(let get, let set):
            var row = held, before = held
            set(&row, !get(held))
            host.commit(row, over: held)
            reload(keepingDrafts: false)
            host.didResize()
            spokenChange(of: index, row, over: before)
        case .choice(let options, let get, let set):
            let current = get(held).map { Self.option($0, in: options) } ?? options.first
            let menu = NSMenu(title: card.lines[index].label)
            var highlighted: NSMenuItem?
            for option in options {
                let item = NSMenuItem(title: option) { [weak self] in self?.choose(option, line: index, set: set) }
                if option == current {
                    item.state = .on
                    highlighted = item
                }
                menu.addItem(item)
            }
            if let menuPresenter {
                menuPresenter(menu)
            } else if card.lines[index].isInHeading, look.folds, let lead = card.lines.firstIndex(where: \.isLead) {
                // Its line isn't there: under the row's own.
                let line = rect(of: CardStop(line: lead, item: 0))
                menu.popUp(positioning: nil, at: CGPoint(x: look.padding, y: line.maxY + LineCardStyle.menuDrop), in: self)
            } else if let control = controls[index] {
                menu.popUp(positioning: highlighted, at: CGPoint(x: control.valueX - LineCardStyle.menuInset, y: control.bounds.maxY - LineCardStyle.menuDrop), in: control)
            }
        case .text:
            break
        }
    }

    /// The words being typed in another line written, before a press writes the row: false where they were refused, and stay.
    private func writeTyped() -> Bool {
        guard let line = lineWithKeyboard, texts[line] != nil else { return true }
        isMoving = true
        defer { isMoving = false }
        return commit(line) != .refused
    }

    private func choose(_ option: String, line index: Int, set: @MainActor (inout Row, String) -> Void) {
        guard case .choice(let options, let get, _) = card.lines[index].kind else { return }
        // The option shown faint while none is held is none: picking it writes nothing.
        if get(held) == nil, option == options.first { return }
        var row = held, before = held
        set(&row, option)
        host.commit(row, over: held)
        reload(keepingDrafts: false)
        spokenChange(of: index, row, over: before)
    }

    /// What a toggle or a choice now says, spoken beside the step's name: "null yes", "on delete cascade". Nothing where the step's
    /// name says it already (`stepSaysIt`): "Deprecate Endpoint" is said once, never followed by "deprecated yes".
    private func spokenChange(of index: Int, _ row: Row, over before: Row) {
        guard let control = controls[index], !host.stepSaysIt(row, over: before) else { return }
        editor.announce(LineCardStyle.spoken(card.lines[index].label, control.value))
    }

    // MARK: Keys

    private func key(_ key: LineKey, at stop: CardStop) -> Bool {
        focus = stop
        let all = stops
        guard let at = all.firstIndex(of: stop) else { return false }
        switch key {
        case .up:
            if at > 0 { move(to: all[at - 1]) } else { pass(key) }
        case .down:
            if at + 1 < all.count { move(to: all[at + 1]) } else { pass(key) }
        case .next:
            if at + 1 < all.count || !pass(key) { move(to: all[(at + 1) % all.count]) }
        case .previous:
            if at > 0 || !pass(key) { move(to: all[(at - 1 + all.count) % all.count]) }
        case .end:
            backToRow()
        case .finish:
            leave()
            host.endsEditing()
        case .commit:
            returnPressed(at: stop)
        case .deleteEmpty:
            return stop.line < card.lines.count && card.lines[stop.line].isLead ? host.passes(key) : deleteEmpty(at: stop)
        case .moveUp, .moveDown, .addBeside:
            pass(key)
        case .connect, .card:
            break
        case .extendUp, .extendDown, .deleteRows, .firstRow, .lastRow:
            // No rows to select whole in a card: ⇧↑ ⇧↓ select the line's text, as in any field; Home End are the field's.
            return false
        }
        return true
    }

    /// A key the form does nothing with, or one past its ends, once the line with the keyboard is written: whether the host took it.
    @discardableResult
    private func pass(_ key: LineKey) -> Bool {
        guard host.goesOn else { return false }
        leave()
        return host.passes(key)
    }

    /// The keyboard to its first stop, or its last, as Tab and ⇧Tab come to it.
    @discardableResult
    func enter(last: Bool = false) -> Bool {
        guard let stop = last ? stops.last : stops.first else { return false }
        move(to: stop)
        return true
    }

    /// Return: in a list, the line written and one opened below it, or on an empty line, done; in a field, done: the row has
    /// the keyboard back, unless the file refused the line (it stays, with its words and the shape shaking). A toggle's and a
    /// choice's is their press (`LineCardControl`).
    private func returnPressed(at stop: CardStop) {
        guard let line = texts[stop.line] else { return press(line: stop.line) }
        let field = line.fields[stop.item]
        let blank = field.string.trimmingCharacters(in: .whitespaces).isEmpty
        guard line.text.isList, !blank else {
            isMoving = true
            let result = commit(stop.line, leaving: stop.item)
            isMoving = false
            if result != .refused { close() }
            return
        }
        if refuses() { return }
        isMoving = true
        guard commit(stop.line, leaving: stop.item) != .refused else {
            isMoving = false
            return
        }
        // The new line goes after the one Return was on, as it's stored now: the item it was, or the last.
        let stored = line.text.lines(held, context).count
        line.pending = min(stop.item + 1, stored)
        reload(keepingDrafts: false)
        host.didResize()
        isMoving = false
        move(to: CardStop(line: stop.line, item: line.pending ?? 0))
    }

    /// ⌫ on an empty line of a list: it goes (written as the list is), the keyboard to the line above. Elsewhere it's the text's.
    private func deleteEmpty(at stop: CardStop) -> Bool {
        guard let line = texts[stop.line], line.text.isList, line.fields.count > 1 || line.pending != nil else { return false }
        isMoving = true
        if line.pending == stop.item {
            line.pending = nil
            reload()
        } else {
            commit(stop.line, leaving: stop.item)
        }
        host.didResize()
        isMoving = false
        move(to: CardStop(line: stop.line, item: max(0, stop.item - 1)))
        return true
    }

    /// The line with the keyboard written.
    private func leave() {
        isMoving = true
        commit(focus.line, leaving: focus.item)
        isMoving = false
    }

    /// Escape, ⌘↑, ⌘.: the line written, the card closes and the row has the keyboard back (as the row's own Escape, whether or
    /// not the file took the line).
    private func backToRow() {
        leave()
        close()
    }

    private func close() {
        isMoving = true
        host.isDone()
        isMoving = false
    }

    /// The core took the card down, for any reason: a line with words of the person's is written, if the file can take it (a
    /// turn later where it is delivering a commit).
    func didClose() {
        guard !isMoving else { return }
        isMoving = true
        commit(focus.line, leaving: focus.item)
        isMoving = false
    }

    // MARK: Where things are

    /// How tall its lines are, view points, with the header over them where it has one.
    var linesHeight: CGFloat { size.height(in: bounds.width) }

    /// The same, for any width.
    var size: LineFormSize {
        let lines = shownLines.reduce(0) { $0 + CGFloat(max(texts[$1]?.fields.count ?? 1, 1)) * lineHeight(of: $1) }
        return Self.size(look.top + lines + leadGap + look.padding, adds: folded.map { card.lines[$0].label }, look: look)
    }

    private static func size(_ lines: CGFloat, adds: [String], look: LineFormLook) -> LineFormSize {
        LineFormSize(lines: lines, adds: adds.map(LineFormAdds.width(of:)), beside: look.padding * 2 + look.labelWidth, lineHeight: look.lineHeight)
    }

    /// The room under the lead line: none where nothing is under it.
    private var leadGap: CGFloat {
        guard let lead = look.lead, let first = card.lines.first, first.isLead else { return 0 }
        return shownLines.count > 1 || !folded.isEmpty ? lead.gap : 0
    }

    /// How wide it is for its longest line to be whole, view points.
    var wholeWidth: CGFloat {
        var longest: CGFloat = 0
        for line in texts.values {
            for field in line.fields {
                guard let layout = field.textLayoutManager else { continue }
                layout.ensureLayout(for: layout.documentRange)
                longest = max(longest, valueX(of: line.index) + layout.usageBoundsForTextContainer.width + LineCardStyle.textSlack + look.padding)
            }
        }
        return longest
    }

    /// How wide the kind wants it (`LineCard.width`).
    var wantedWidth: CGFloat? { card.width }

    /// How tall the form of `row` is with nothing asked for, without making it: what a page leaves for a row that isn't in view.
    static func size(of card: LineCard<Row>, row: Row, in context: LineContext, look: LineFormLook) -> LineFormSize {
        var height = look.top + look.padding, adds: [String] = [], others = 0, hasLead = false
        let isReadOnly = context.editor.isReadOnly(context.shape)
        for line in card.lines where line.isShown(row) && !(look.folds && line.isInHeading) {
            if look.folds, !line.isLead, line.isEmpty(row, in: context) {
                if !isReadOnly { adds.append(line.label) }
                continue
            }
            if line.isLead { hasLead = true } else { others += 1 }
            var count = 1
            if case .text(let text) = line.kind, text.isList { count = max(1, text.lines(row, context).count) }
            height += CGFloat(count) * (line.isLead ? look.lead?.height ?? look.lineHeight : look.lineHeight)
        }
        return size(height + (hasLead && (others > 0 || !adds.isEmpty) ? look.lead?.gap ?? 0 : 0), adds: adds, look: look)
    }

    private func lineHeight(of index: Int) -> CGFloat { card.lines.indices.contains(index) && card.lines[index].isLead ? look.lead?.height ?? look.lineHeight : look.lineHeight }

    /// The rect of a stop's line, view points.
    private func rect(of stop: CardStop) -> CGRect {
        var y = look.top
        for index in shownLines where index < stop.line { y += CGFloat(max(texts[index]?.fields.count ?? 1, 1)) * lineHeight(of: index) }
        if stop.line > 0 { y += leadGap }
        let height = lineHeight(of: stop.line)
        y += CGFloat(stop.item) * height
        return CGRect(x: 0, y: y, width: bounds.width, height: height)
    }

    /// The rect of the line with the keyboard, for a host that keeps it in view.
    var focusedRect: CGRect? { focusedStop == nil ? nil : rect(of: focus) }

    /// Where a line's value starts: past the labels, or where they do for the row itself, which has none.
    private func valueX(of index: Int) -> CGFloat {
        look.padding + (card.lines.indices.contains(index) && card.lines[index].isLead ? look.lead?.style.fieldLead ?? 0 : look.labelWidth)
    }

    override func layout() {
        super.layout()
        placeFields()
        if let adds {
            let line = rect(of: addsStop), valueX = valueX(of: addsStop.line)
            let frame = CGRect(x: valueX, y: line.minY, width: max(1, bounds.width - valueX - look.padding), height: max(line.height, bounds.height - line.minY - look.padding))
            if adds.frame != frame { adds.frame = frame }
        }
        for (index, control) in controls {
            let line = rect(of: CardStop(line: index, item: 0)), valueX = valueX(of: index)
            let frame = CGRect(x: valueX - LineCardStyle.focusInset, y: line.minY, width: max(1, bounds.width - valueX - look.padding + LineCardStyle.focusInset), height: line.height)
            if control.frame != frame { control.frame = frame }
            control.valueX = LineCardStyle.focusInset
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    /// Each field over its line's value, its text slid to keep the caret in view; one without the keyboard that runs past the
    /// card's edge is cut short of it and ends in "…".
    private func placeFields() {
        var cut: [CardStop: CGPoint] = [:]
        defer {
            if cut != cuts {
                cuts = cut
                needsDisplay = true
            }
        }
        for (index, line) in texts {
            let style = lineStyle(of: index), valueX = valueX(of: index), isLead = card.lines[index].isLead
            // A pill or a chip at a value's start is whole too, past where the words start.
            let lead = isLead ? style.fieldLead : LineCardStyle.pillRoom
            for (item, field) in line.fields.enumerated() {
                let rect = rect(of: CardStop(line: index, item: item))
                let clipFrame = CGRect(x: valueX - lead, y: rect.minY, width: max(1, bounds.width - valueX - look.padding + lead), height: rect.height)
                let clip = line.clips[item]
                if clip.frame != clipFrame { clip.frame = clipFrame }
                // A chip taller than the words, and one at the line's start, are whole: the field leaves them the room.
                let tall = style.fieldHeight, height = isLead ? tall.field : tall.line
                let inset = CGSize(width: lead, height: ((height - tall.line) / 2).rounded(.down))
                if field.textContainerInset != inset { field.textContainerInset = inset }
                var width = clipFrame.width, used: CGFloat = 0
                if let layout = field.textLayoutManager {
                    layout.ensureLayout(for: layout.documentRange)
                    used = layout.usageBoundsForTextContainer.width + lead
                    width = max(width, used + LineCardStyle.textSlack)
                }
                var x: CGFloat = 0
                let hasKeyboard = window?.firstResponder === field
                // Only the field with the keyboard slides to its caret; another shows its text from the start.
                if hasKeyboard, let caret = field.caretFrame, caret.maxX > clipFrame.width - 1 { x = -(caret.maxX - clipFrame.width + 1) }
                let frame = CGRect(x: x, y: ((rect.height - height) / 2).rounded(), width: width, height: height)
                if field.frame != frame { field.frame = frame }
                // Cut short of the edge, the "…" drawn in the room left (the card shows through the clip's mask there).
                let ellipsis = LineCardStyle.ellipsisWidth
                if !hasKeyboard, used > clipFrame.width, clipFrame.width > ellipsis {
                    let end = Self.characterEdge(in: field, atOrBefore: clipFrame.width - ellipsis)
                    cut[CardStop(line: index, item: item)] = CGPoint(x: clipFrame.minX + end + LineCardStyle.ellipsisGap, y: rect.midY)
                    clip.wantsLayer = true
                    let mask = clip.layer?.mask ?? CALayer()
                    mask.backgroundColor = NSColor.black.cgColor
                    mask.frame = CGRect(x: 0, y: 0, width: end, height: clipFrame.height)
                    clip.layer?.mask = mask
                } else if clip.layer?.mask != nil {
                    clip.layer?.mask = nil
                }
            }
        }
    }

    /// Where the last character that ends at or before `x` (the field's points) ends, so words cut short are cut between
    /// characters, never through one; `x` itself where the field can't say (no window).
    private static func characterEdge(in field: LineField, atOrBefore x: CGFloat) -> CGFloat {
        guard let window = field.window else { return x }
        func edge(_ index: Int) -> CGFloat? {
            let screen = field.firstRect(forCharacterRange: NSRange(location: index, length: 0), actualRange: nil)
            guard screen != .zero else { return nil }
            return field.convert(window.convertFromScreen(screen), from: nil).minX
        }
        var index = field.characterIndexForInsertion(at: CGPoint(x: x, y: field.bounds.midY))
        while index > 0, let at = edge(index), at > x { index -= 1 }
        return index > 0 ? min(x, edge(index) ?? x) : x
    }

    /// VoiceOver reads the lines in the order the keys walk them, top to bottom, whatever order the views were added in.
    override func accessibilityChildren() -> [Any]? {
        let stops = stops.compactMap(responder(of:))
        guard let heading, let window else { return stops }
        let line = rect(of: CardStop(line: 0, item: 0))
        heading.setAccessibilityParent(self)
        heading.setAccessibilityLabel(header.name)
        heading.setAccessibilityFrame(window.convertToScreen(convert(line, to: nil)))
        return [heading] + stops
    }

    /// The row's name as a heading, so VoiceOver's rotor goes from row to row on a page: over the line it's typed in.
    private lazy var heading: LineRowElement? = {
        guard look.lead != nil, look.folds else { return nil }
        let heading = LineRowElement()
        heading.setAccessibilityRole(LineCardStyle.headingRole)
        heading.press = { [weak self] in self?.enter() }
        return heading
    }()

    /// Takes the keyboard's place, and the words typed there, from the form this one is made in place of (its row has other lines now).
    func takeOver(from old: LineForm) {
        guard let name = old.focusedStop else { return }
        let was = old.focus, typed = old.texts[was.line].flatMap { line -> LineText? in
            guard line.fields.indices.contains(was.item), line.shown.indices.contains(was.item), line.fields[was.item].line != line.shown[was.item] else { return nil }
            return line.fields[was.item].line
        }
        let caret = old.field(of: name)?.selectedRange()
        // Its words go on in this one: it writes none of them itself, over the row as it was.
        old.isMoving = true
        go(to: stopNames.contains(name) ? name : stopNames.first ?? name)
        guard let field = field(of: name) else { return }
        if let typed {
            field.show(typed)
            if let line = textLine(of: field) { looks(of: field, in: line) }
        }
        if let caret { field.placing { field.setSelectedRange(NSRange(location: min(caret.location, (field.string as NSString).length), length: 0)) } }
    }

    /// The names VoiceOver reads for the fields: a line's label, a list's item by its place.
    private func nameFields() {
        for (index, line) in texts {
            for (item, field) in line.fields.enumerated() {
                let label = card.lines[index].label
                field.setAccessibilityLabel(line.text.isList ? LineCardStyle.item(label, item + 1, of: line.fields.count) : label)
            }
        }
    }

    // MARK: Drawing

    /// The header's chip, each line's label, and the band behind the stop with the keyboard.
    override func draw(_ dirtyRect: NSRect) {
        if window?.firstResponder.map({ responder in stops.contains { self.responder(of: $0) === responder } }) == true {
            let band = rect(of: focus).insetBy(dx: look.bandInset, dy: 1)
            LineCardStyle.band.setFill()
            NSBezierPath(roundedRect: band, xRadius: LineCardStyle.bandRadius, yRadius: LineCardStyle.bandRadius).fill()
        }
        for stop in lit where stops.contains(stop) {
            LineCardStyle.lit.setFill()
            NSBezierPath(roundedRect: rect(of: stop).insetBy(dx: look.bandInset, dy: 1), xRadius: LineCardStyle.bandRadius, yRadius: LineCardStyle.bandRadius).fill()
        }
        if look.showsHeader { drawHeader() }
        let ellipsis = NSAttributedString(string: LineCardStyle.ellipsis, attributes: [.font: LineCardStyle.valueFont, .foregroundColor: NSColor.labelColor])
        let ellipsisSize = ellipsis.size()
        for point in cuts.values { ellipsis.draw(at: CGPoint(x: point.x, y: point.y - ellipsisSize.height / 2)) }
        let labels: [NSAttributedString.Key: Any] = [.font: LineCardStyle.labelFont, .foregroundColor: NSColor.secondaryLabelColor]
        for index in shownLines where !card.lines[index].isLead {
            let rect = rect(of: CardStop(line: index, item: 0))
            let text = NSAttributedString(string: card.lines[index].label, attributes: labels)
            let size = text.size()
            text.draw(at: CGPoint(x: look.padding, y: rect.midY - size.height / 2))
        }
    }

    private func drawHeader() {
        let name = NSAttributedString(string: header.name, attributes: [.font: LineCardStyle.headerFont, .foregroundColor: NSColor.labelColor])
        let nameSize = name.size()
        let image = header.mark.flatMap { mark in
            NSImage(systemSymbolName: mark.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: LineCardStyle.markSize, weight: .semibold)
                    .applying(NSImage.SymbolConfiguration(paletteColors: [mark.color])))
        }
        let markWidth = image.map { $0.size.width + LineCardStyle.chipGap } ?? 0
        let chip = CGRect(x: LineCardStyle.padding, y: LineCardStyle.padding + (LineCardStyle.headerHeight - LineCardStyle.chipHeight) / 2,
                          width: LineCardStyle.chipPadding * 2 + markWidth + ceil(nameSize.width), height: LineCardStyle.chipHeight)
        let path = NSBezierPath(roundedRect: chip, xRadius: chip.height / 2, yRadius: chip.height / 2)
        LineCardStyle.chipFill.setFill()
        path.fill()
        LineCardStyle.chipEdge.setStroke()
        path.lineWidth = 1
        path.stroke()
        var x = chip.minX + LineCardStyle.chipPadding
        if let image {
            let size = image.size
            image.draw(in: CGRect(x: x, y: chip.midY - size.height / 2, width: size.width, height: size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += size.width + LineCardStyle.chipGap
        }
        name.draw(at: CGPoint(x: x, y: chip.midY - nameSize.height / 2))
    }
}

/// A toggle's or a choice's line: what it says, drawn at its value's place, and the keys and clicks that press it. It takes the
/// keyboard; VoiceOver hears a checkbox or a pop-up button named for the line.
@MainActor
final class LineCardControl: NSView {
    var onKey: ((LineKey) -> Bool)?
    var onPress: (() -> Void)?
    var onFocus: (() -> Void)?
    var onBlur: (() -> Void)?
    var role: NSAccessibility.Role = .checkBox {
        didSet { setAccessibilityRole(role) }
    }
    /// What it says: "yes", "restrict".
    var value = "" {
        didSet {
            needsDisplay = true
            setAccessibilityValue(role == .checkBox ? (value == LineCardStyle.yes ? 1 : 0) as NSNumber : value as Any)
        }
    }
    /// Said faint: a choice with none held, its first option shown.
    var isFaint = false {
        didSet { needsDisplay = true }
    }
    /// Where its value is drawn from, in its own coordinates.
    var valueX: CGFloat = 0

    init(label: String) {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        superview?.needsDisplay = true
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        superview?.needsDisplay = true
        if resigned { onBlur?() }
        return resigned
    }

    /// Space and Return press it; the arrows, Tab and ⇧Tab, Escape, ⌘↑ and ⌘↩ are the card's.
    override func keyDown(with event: NSEvent) {
        guard let reading = KeyMeaning.Reading(event: event) else { return super.keyDown(with: event) }
        let line: LineKey?
        switch (reading.meaning, reading.modifiers) {
        case (.toggle, []), (.activate, []):
            if !event.isARepeat { onPress?() }
            return
        case (.up, []): line = .up
        case (.down, []): line = .down
        case (.up, [.command]): line = .end
        case (.up, [.option]): line = .moveUp
        case (.down, [.option]): line = .moveDown
        case (.activate, [.shift]): line = .addBeside
        case (.next, _): line = .next
        case (.previous, _): line = .previous
        case (.back, _): line = .end
        case (.finish, _): line = .finish
        default: line = nil
        }
        guard let line, onKey?(line) == true else { return super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) {
        _ = onKey?(.end)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = role == .checkBox ? LineCardStyle.valueFont : LineCardStyle.codeFont
        let text = NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: isFaint ? NSColor.tertiaryLabelColor : NSColor.labelColor])
        let size = text.size()
        text.draw(at: CGPoint(x: valueX, y: bounds.midY - size.height / 2))
    }
}

/// The lines that hold nothing, in one quiet row: "+ name  + auth". One stop of the form's: ← → go along it, Return and Space ask for
/// the one the keys are on, as a click on one does; each is a button to VoiceOver.
@MainActor
final class LineFormAdds: NSView {
    var onKey: ((LineKey) -> Bool)?
    /// A line asked for, by its place in the form.
    var onPick: ((Int) -> Void)?
    var onFocus: (() -> Void)?
    private var items: [(line: Int, label: String)] = []
    private var current = 0
    private var elements: [NSAccessibilityElement] = []

    /// What it says, for a test: "+ name  + auth".
    var said: String { items.map { LineCardStyle.add($0.label) }.joined(separator: "  ") }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { !items.isEmpty }
    override var canBecomeKeyView: Bool { !items.isEmpty }

    func show(_ items: [(line: Int, label: String)]) {
        guard items.map(\.line) != self.items.map(\.line) || items.map(\.label) != self.items.map(\.label) else { return }
        let was = self.items.indices.contains(current) ? self.items[current].line : nil
        self.items = items
        // On what it was on; that one taken, on the one now in its place.
        current = items.firstIndex { $0.line == was } ?? max(0, min(current, items.count - 1))
        elements = []
        needsDisplay = true
    }

    private var rects: [CGRect] {
        let places = Self.places(of: items.map { Self.width(of: $0.label) }, in: bounds.width)
        let height = bounds.height / CGFloat((places.last?.line ?? 0) + 1)
        return zip(items, places).map { item, place in CGRect(x: place.x, y: CGFloat(place.line) * height, width: Self.width(of: item.label), height: height) }
    }

    private static var widths: [String: CGFloat] = [:]

    static func width(of label: String) -> CGFloat {
        if let width = widths[label] { return width }
        let width = ceil((LineCardStyle.add(label) as NSString).size(withAttributes: [.font: LineCardStyle.labelFont]).width)
        widths[label] = width
        return width
    }

    /// Where each goes: along a line while there's room for it whole, then onto the next.
    static func places(of widths: [CGFloat], in room: CGFloat) -> [(line: Int, x: CGFloat)] {
        var line = 0, x: CGFloat = 0
        return widths.map { width in
            if x > 0, x + width > room {
                line += 1
                x = 0
            }
            defer { x += width + LineCardStyle.addGap }
            return (line, x)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        needsDisplay = true
        superview?.needsDisplay = true
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        needsDisplay = true
        superview?.needsDisplay = true
        return resigned
    }

    override func keyDown(with event: NSEvent) {
        guard let reading = KeyMeaning.Reading(event: event) else { return super.keyDown(with: event) }
        let line: LineKey?
        switch (reading.meaning, reading.modifiers) {
        case (.toggle, []), (.activate, []):
            if !event.isARepeat { pick(current) }
            return
        case (.left, []): return step(-1)
        case (.right, []): return step(1)
        case (.up, []): line = .up
        case (.down, []): line = .down
        case (.up, [.command]): line = .end
        case (.up, [.option]): line = .moveUp
        case (.down, [.option]): line = .moveDown
        case (.activate, [.shift]): line = .addBeside
        case (.next, _): line = .next
        case (.previous, _): line = .previous
        case (.back, _): line = .end
        case (.finish, _): line = .finish
        default: line = nil
        }
        guard let line, onKey?(line) == true else { return super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { _ = onKey?(.end) }

    private func step(_ delta: Int) {
        guard items.indices.contains(current + delta) else { return }
        current += delta
        needsDisplay = true
        if let element = focusedButton() { NSAccessibility.post(element: element, notification: .focusedUIElementChanged) }
    }

    private func pick(_ index: Int) {
        guard items.indices.contains(index) else { return }
        current = index
        onPick?(items[index].line)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let hit = rects.firstIndex(where: { $0.insetBy(dx: -LineCardStyle.addGap / 2, dy: 0).contains(point) }) else { return super.mouseDown(with: event) }
        pick(hit)
    }

    override func draw(_ dirtyRect: NSRect) {
        let hasKeyboard = window?.firstResponder === self
        for (index, rect) in rects.enumerated() {
            let isOn = hasKeyboard && index == current
            let text = NSAttributedString(string: LineCardStyle.add(items[index].label),
                                          attributes: [.font: LineCardStyle.labelFont, .foregroundColor: isOn ? NSColor.labelColor : NSColor.secondaryLabelColor])
            let height = text.size().height
            let at = CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
            if isOn {
                NSColor.keyboardFocusIndicatorColor.setStroke()
                NSBezierPath(roundedRect: at.insetBy(dx: -LineCardStyle.addRingInset.width, dy: -LineCardStyle.addRingInset.height),
                             xRadius: LineCardStyle.bandRadius, yRadius: LineCardStyle.bandRadius).stroke()
            }
            text.draw(at: at.origin)
        }
    }

    // MARK: VoiceOver

    override func accessibilityChildren() -> [Any]? { buttons() }
    override var accessibilityFocusedUIElement: Any? {
        // AppKit asks on the main thread; the property is declared without the main actor.
        nonisolated(unsafe) var element: Any?
        MainActor.assumeIsolated { element = focusedButton() }
        return element
    }

    private func focusedButton() -> NSAccessibilityElement? {
        let buttons = buttons()
        return buttons.indices.contains(current) ? buttons[current] : nil
    }

    private func buttons() -> [NSAccessibilityElement] {
        if elements.count != items.count {
            elements = items.enumerated().map { index, item in
                let button = LineRowElement()
                button.press = { [weak self] in self?.pick(index) }
                button.setAccessibilityRole(.button)
                button.setAccessibilityLabel(LineCardStyle.spokenAdd(item.label))
                button.setAccessibilityParent(self)
                return button
            }
        }
        for (element, rect) in zip(elements, rects) { element.setAccessibilityFrameInParentSpace(convert(rect, to: self)) }
        return elements
    }
}

/// How a row's card looks, view points: the card's own inks (it's on the card's bubble, not the paper), the kind's fonts.
@MainActor
enum LineCardStyle {
    /// Left before a value's words: a pill at their start reaches this far past them (TextEditing's highlight).
    static let pillRoom: CGFloat = 2
    static let width: CGFloat = 280
    /// The widest a card grows to hold its longest line whole.
    static let widthMost: CGFloat = 520
    static let padding: CGFloat = 12
    static let headerHeight: CGFloat = 26
    static let headerGap: CGFloat = 6
    static let lineHeight: CGFloat = 26
    static let labelWidth: CGFloat = 92
    static let chipHeight: CGFloat = 22
    static let chipPadding: CGFloat = 9
    static let chipGap: CGFloat = 5
    static let markSize: CGFloat = 11
    static let chipFill = NSColor.labelColor.withAlphaComponent(0.06)
    static let chipEdge = NSColor.separatorColor
    static let headerFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
    static let labelFont = NSFont.systemFont(ofSize: 13)
    static let valueFont = NSFont.systemFont(ofSize: 13)
    static let codeFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    /// The band behind the stop with the keyboard, as the row's is.
    static let band = NSColor.controlAccentColor.withAlphaComponent(0.16)
    static let bandInset: CGFloat = 6
    static let bandRadius: CGFloat = 4
    /// How far left of its value a control's line starts, for its band and its menu.
    static let focusInset: CGFloat = 4
    static let menuInset: CGFloat = 0
    static let menuDrop: CGFloat = 4
    /// Room after a field's text, so the caret at the end isn't cut.
    static let textSlack: CGFloat = 4
    /// What ends words cut at the card's edge, and the room it takes there.
    static let ellipsis = "…"
    static let ellipsisWidth: CGFloat = 14
    static let ellipsisGap: CGFloat = 1
    /// What's searched for, where a full page says it, and a line that just changed there.
    static let found = NSColor.systemYellow.withAlphaComponent(0.4)
    static let lit = NSColor.systemYellow.withAlphaComponent(0.18)
    /// The quiet row of the lines that hold nothing: "+ name", the room between them, and the ring round the one the keys are on.
    static let addName = "add"
    static let addGap: CGFloat = 14
    static let addRingInset = CGSize(width: 5, height: 2)
    static func add(_ label: String) -> String { "+ \(label)" }
    /// What VoiceOver's rotor goes between: AppKit names it from macOS 26 on.
    static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
    static let yes = "yes"
    static let no = "no"

    /// What VoiceOver calls the card: "Details of customer_id".
    static func label(_ name: String) -> String { "Details of \(name)" }

    /// A toggle's or a choice's new state, as announced: "null yes".
    static func spoken(_ label: String, _ value: String) -> String { "\(label) \(value)" }

    /// A line that holds nothing, asked for: "Add summary".
    static func spokenAdd(_ label: String) -> String { "Add \(label)" }

    /// A list's item: "notes, 2 of 3".
    static func item(_ label: String, _ number: Int, of count: Int) -> String { "\(label), \(number) of \(count)" }

    /// The kind's line look in the card's inks and sizes: its spans' pills keep their colors.
    static func lineStyle(from style: LineStyle) -> LineStyle {
        LineStyle(font: valueFont, codeFont: codeFont, ink: .labelColor, secondaryInk: .secondaryLabelColor, textInset: 0, trailingInset: 0,
                  gutterMiddle: 0, markSize: markSize, band: band, bandInset: bandInset)
    }
}
