import AppKit
import Canvas
import FullPage
import LanguageModels
import Mentions
import TextEditing

/// A prompt's page: the thread as its card has it, whole and at the window's width, its words selected and copied; two columns where Before
/// and Now part, one seam between them; after it what changed, each file as it was read and what's sent; and the box at the foot. Each turn,
/// file and section is a block of its own (`RunBlock`), laid out again only where what it's of has changed.
final class RunBody: ScrolledBody, PageBody, AnswerPage {
    /// One block of what's read, the same from one reading to the next.
    private enum BlockKey: Hashable {
        case words(PartID), side(Bool), turn(PartID, isBefore: Bool), change(String), file(String), sent
    }

    /// Where a turn goes: its block across the page, and its words and what's under them from `x` in it.
    private struct Column: Equatable {
        let blockX, blockWidth, x, width: CGFloat
        var isBefore = false
    }

    /// A turn whose words are typed in on the page, and the rows of its blanks under them.
    private struct Editing: Equatable {
        struct Row: Equatable {
            let name, words: String
            let tone: PromptStyle.Tone
            let isNeeded: Bool
            let held: [PromptHeldCard]
        }

        let words: MentionText
        let rows: [Row]
        let isReadOnly: Bool
    }

    /// An answer that's typed in on the page: which of its turn's, as it's typed.
    private struct Typed: Equatable {
        let run: Int
        let words: LaidTurn.Spelled
    }

    private struct TurnSource: Equatable {
        let turn: RunReading.Turn
        let column: Column
        let skipsWords: Bool
        /// The places of its runs that are from before a change, and the seconds each that counts them has counted.
        let old: Set<Int>
        let clocks: [Int]
        let editing: Editing?
        let typed: Typed?
    }

    private struct SectionSource<Of: Equatable>: Equatable {
        let of: Of
        let column: CGRect
    }

    private struct Sent: Equatable {
        let request: PromptRequest
        let method: SignInMethod?
    }

    private let prompt: ShapeID
    private unowned let editor: CanvasEditor
    private let surface: RunSurface
    let foot: RunFoot
    private var reading: RunReading?
    private var blocks: [BlockKey: RunBlock] = [:]
    /// The blocks that show, top to bottom: what the keys walk through, and where the parts of the list are.
    private var shown: [RunBlock] = []
    /// The line between Before and Now.
    private var seam = CGRect.zero
    /// The turn whose words were opened to be typed in here.
    private var editing: PartID?
    /// What types in them, while they're open.
    private var turnSurface: RunSurface?
    private var turnEditor: PromptEditor?
    /// The answer that's typed in here, and what types in it.
    private var answering: (surface: PageAnswerSurface, view: PageEditorView)?
    private var query = ""
    private var isArranging = false
    /// What it was last arranged at, and whether it's to be again at the same: a layout that changes neither does nothing.
    private var arranged = CGSize.zero
    private var isStale = false
    /// What the list says, as it was last told, and when.
    private var listed: (says: [String], at: Duration) = ([], .zero)

    var typed: PromptEditor? { foot.typed }

    init(_ prompt: ShapeID, editor: CanvasEditor) {
        self.prompt = prompt
        self.editor = editor
        surface = RunSurface(prompt, editor: editor)
        foot = RunFoot(prompt, surface: surface, editor: editor)
        super.init()
        surface.left = { [weak editor] in editor?.pages?.leaveContents() }
        surface.walked = { [weak self] forward in
            guard let self, let words = typed?.textView else { return }
            walk(from: words, forward: forward)
        }
        keyboardLeft = { [weak self, weak editor] in
            // Words that are typed in from now on take the place of what had the keys, which leaves them nowhere for a moment.
            if let self, !isArranging { endAnswering() }
            editor?.undoHistory.seal()
        }
        keyboardMoved = { [weak self] in self?.keysMoved() }
        foot.leave = surface.left
        foot.walk = { [weak self] view, forward in self?.walk(from: view, forward: forward) }
        foot.sent = { [weak self] in self?.focus(AnyHashable(RunPart.sent)) }
        addSubview(foot)
        document.draws = { [weak self] dirty in self?.drawSeam(dirty) }
        editor.promptRunner?.page = self
        reading = RunReading(prompt, in: editor)
        arrange()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The box grows as it's typed in, and the pane may change its height alone.
    override func place() {
        if isStale || bounds.size != arranged { arrange() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // What's laid out has the colors of the appearance it was laid in.
        for block in blocks.values {
            block.forget()
            for text in block.texts { text.answer = nil }
        }
        (isStale, needsLayout) = (true, true)
    }

    override func viewWillMove(toWindow window: NSWindow?) {
        super.viewWillMove(toWindow: window)
        guard window == nil else { return }
        if editing != nil { endTyping() }
        endAnswering()
    }

    /// Its column: the one column words are read at, or, where two stand side by side, the near edge of the first.
    func leading(in width: CGFloat) -> CGFloat? {
        guard reading?.before.isEmpty == false else { return FullStyle.column(in: width).minX }
        return parting(in: width).start + FullPage.PageStyle.narrowInset
    }

    /// Two columns share a wider stretch than one column of words takes, and are cut down its middle.
    private func parting(in width: CGFloat) -> (start: CGFloat, middle: CGFloat, region: CGFloat) {
        let region = min(width, FullStyle.partedWidth), start = ((width - region) / 2).rounded()
        return (start, (start + region / 2).rounded(), region)
    }

    // MARK: Laid out

    override func arrange() {
        guard !isArranging, let reading else { return }
        isArranging = true
        (arranged, isStale) = (bounds.size, false)
        defer { isArranging = false }
        // Where the keys are, in case what they're on goes.
        let walked = walkOrder(), held = (window?.firstResponder as? NSView).flatMap { $0.isDescendant(of: self) ? $0 : nil }
        let width = bounds.width, parted = !reading.before.isEmpty
        let column = FullStyle.column(in: width)
        let (start, middle, region) = parting(in: width)
        let inset = FullPage.PageStyle.narrowInset
        let footHeight = parted ? foot.lay(width: width, x: start + inset, inner: region - inset * 2, card: reading.card, isReadOnly: surface.isReadOnly)
            : foot.lay(width: width, x: column.minX, inner: column.width, card: reading.card, isReadOnly: surface.isReadOnly)
        scroll.frame = CGRect(x: 0, y: 0, width: width, height: max(0, bounds.height - footHeight))
        foot.frame = CGRect(x: 0, y: scroll.frame.maxY, width: width, height: footHeight)

        // A turn open to be typed in, or else the first with words typed over it that haven't been asked.
        if let editing, reading.turn(editing) == nil { endTyping() }
        // An answer that's gone, or gone to Before as it was asked again, or can't be typed in any more, is only read.
        if let typing = answering?.surface, !editor.canType(in: typing.answer) || reading.before.contains(where: { $0.id == typing.answer.turn }) != typing.isBefore {
            typing.isOver = true
            answering = nil
        }
        let open = editing ?? reading.card.turns.first { reading.card.edit(of: $0.id) != nil }?.id
        var order: [BlockKey] = [], y: CGFloat = 0
        var top: CGFloat?
        func turn(_ turn: RunReading.Turn, in column: Column, at y: CGFloat, skipsWords: Bool = false) -> CGFloat {
            let key = BlockKey.turn(turn.id, isBefore: column.isBefore)
            let source = TurnSource(turn: turn, column: column, skipsWords: skipsWords, old: reading.old[turn.id] ?? [], clocks: turn.runs.map(\.clock),
                                    editing: turn.id == open && !skipsWords ? editingSource(turn.id) : nil, typed: typed(in: turn.id))
            order.append(key)
            return put(key, x: column.blockX, width: column.blockWidth, at: y, source) { lay(source, in: $0) }
        }
        let whole = Column(blockX: 0, blockWidth: width, x: column.minX, width: column.width)
        for one in reading.shared { y = turn(one, in: whole, at: y) }
        if parted {
            // The same words asked of both are said once, over the two.
            let shares = reading.sharesWords
            if shares, let now = reading.now.first {
                let key = BlockKey.words(now.id)
                let across = Column(blockX: 0, blockWidth: width, x: start + inset, width: region - inset * 2)
                let source = TurnSource(turn: now, column: across, skipsWords: false, old: [], clocks: [],
                                        editing: now.id == open ? editingSource(now.id) : nil, typed: nil)
                order.append(key)
                y = put(key, x: 0, width: width, at: y, source) { block in
                    var y: CGFloat = 0
                    words(source, in: block, at: &y)
                    block.places = reading.before.first.map { [(.you($0.id), 0)] } ?? []
                    block.places.append((.you(now.id), 0))
                    return y
                }
            }
            // The line between the sides starts where they part: at the foot of the band the two share, where they share one.
            top = shares ? y - ThreadStyle.bandGap : y
            var ends: [CGFloat] = []
            for (turns, isBefore) in [(reading.before, true), (reading.now, false)] where !turns.isEmpty {
                // Now's side starts past the line between them.
                let left = isBefore ? start : middle + 1, right = isBefore ? middle : start + region
                let side = Column(blockX: left, blockWidth: right - left, x: (isBefore ? start : middle) + inset - left, width: middle - start - inset * 2, isBefore: isBefore)
                let key = BlockKey.side(isBefore), title = isBefore ? FullStyle.beforeYourChange : FullStyle.now
                order.append(key)
                var y = put(key, x: left, width: side.blockWidth, at: y, SectionSource(of: title, column: CGRect(x: side.x, y: 0, width: side.width, height: 0))) { block in
                    let name = label(.title, in: block, title, font: FullStyle.heading, ink: PageStyle.ink)
                    name.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading"))
                    return lay(name, at: CGPoint(x: side.x, y: FullStyle.sideTop), width: side.width) + FullStyle.headingGap
                }
                for (index, one) in turns.enumerated() { y = turn(one, in: side, at: y, skipsWords: index == 0 && shares) }
                ends.append(y)
            }
            y = ends.max() ?? y
        }
        // What was read comes after the whole of what shows, so none of it stands under a short thread.
        let end = max(y, scroll.frame.height)
        let line = top.map { CGRect(x: middle, y: $0, width: 1, height: end - $0) } ?? .zero
        if line != seam { (seam, document.needsDisplay) = (line, true) }
        y = end
        let section = CGRect(x: column.minX, y: 0, width: column.width, height: 0)
        for change in reading.changed {
            let key = BlockKey.change(change.path)
            order.append(key)
            y = put(key, x: 0, width: width, at: y, SectionSource(of: change, column: section)) { lay(change, in: $0, column: column) }
        }
        for file in reading.files {
            let key = BlockKey.file(file.name)
            order.append(key)
            y = put(key, x: 0, width: width, at: y, SectionSource(of: file, column: section)) { block in
                let words = file.text.map { string($0, FullStyle.mono, PageStyle.ink) }
                    ?? string(file.wasGiven ? FullStyle.gone : FullStyle.notRead, PageStyle.body, PageStyle.quiet)
                return lay(.file(file.name), title: file.name, font: FullStyle.monoHeading, words: words, in: block, column: column)
            }
        }
        if let request = reading.request {
            let method = editor.service(PromptState.self)?.method
            order.append(.sent)
            y = put(.sent, x: 0, width: width, at: y, SectionSource(of: Sent(request: request, method: method), column: section)) { block in
                lay(.sent, title: PromptSent.title, font: FullStyle.heading, words: PromptSent.words(of: request, method: method, width: column.width),
                    in: block, column: column)
            }
        }
        for (key, block) in blocks where !order.contains(key) {
            block.removeFromSuperview()
            blocks[key] = nil
        }
        if turnEditor?.isDescendant(of: document) != true { (turnEditor, turnSurface) = (nil, nil) }
        shown = order.compactMap { blocks[$0] }
        // Where two stand level the one placed later, Now's beside Before's, is the one the list is at.
        anchors = shown.flatMap { block in block.places.map { (part: AnyHashable($0.part), y: block.frame.minY + $0.y) } }.enumerated()
            .sorted { ($0.element.y, $0.offset) < ($1.element.y, $1.offset) }.map(\.element)
        size(height: y + FullStyle.foot)
        keep(held, among: walked)
    }

    /// The block of `key` at `y`, laid out by `make` where what it's of has changed; where it ends.
    private func put<Source: Equatable>(_ key: BlockKey, x: CGFloat, width: CGFloat, at y: CGFloat, _ source: Source, _ make: (RunBlock) -> CGFloat) -> CGFloat {
        let block = blocks[key] ?? {
            let block = RunBlock()
            document.addSubview(block)
            blocks[key] = block
            return block
        }()
        if block.lay(source, make), !query.isEmpty { block.texts.forEach { $0.mark(query) } }
        let frame = CGRect(x: x, y: y, width: width, height: block.height)
        if block.frame != frame { block.frame = frame }
        return frame.maxY
    }

    /// The keys were on something that has gone, a button that was pressed or a run's that's over: they go to the nearest of what's left.
    private func keep(_ held: NSView?, among walked: [NSView]) {
        guard let held, !held.isDescendant(of: self), let at = walked.firstIndex(where: { held === $0 }) else { return }
        let left = walkOrder()
        let near = walked[..<at].reversed().first { one in left.contains { $0 === one } } ?? walked[(at + 1)...].first { one in left.contains { $0 === one } }
        if let view = near ?? left.first { window?.makeFirstResponder(view) } else { editor.pages?.leaveContents() }
    }

    /// Your words on their band, or typed in there with the rows of their blanks under them.
    private func words(_ source: TurnSource, in block: RunBlock, at y: inout CGFloat) {
        let turn = source.turn, column = source.column, top = y
        let name = column.isBefore ? "\(ThreadStyle.you), before your change" : ThreadStyle.you
        y += FullStyle.bandInset
        if let editing = source.editing, let typing = turnEditor(turn.id) {
            let view = block.view(.editor) { typing }
            if view !== typing { block.addSubview(typing) }
            typing.textView.isEditable = !editing.isReadOnly
            y = typing.place(at: CGPoint(x: column.x, y: y), width: column.width)
            block.stops.append((typing.textView, .you(turn.id)))
            if !editing.rows.isEmpty { y += FullStyle.boxGap }
            let pad = PromptStyle.padding
            for row in editing.rows {
                let view = piece(.blank(row.name), of: .you(turn.id), in: block)
                view.show(blank(row, of: turn.id, width: column.width + pad * 2, from: view), at: CGPoint(x: column.x - pad, y: y))
                block.stops += view.buttons.map { ($0, .you(turn.id)) }
                y = view.frame.maxY
            }
        } else {
            let text = text(.words, of: .you(turn.id), in: block, name)
            (text.turn, text.act, text.offer) = actions(ReadText.Turn(id: turn.id, isBefore: column.isBefore, run: nil))
            var pill = 0
            text.show(PromptFront.style.attributedString(turn.words, width: column.width) { [weak editor] target in
                defer { pill += 1 }
                let shown = editor?.mentions?.resolve(target) ?? .missing
                // Each pill says what the turn calls its card.
                return turn.names.indices.contains(pill) ? shown.called(turn.names[pill]) : shown
            })
            y = text.lay(CGPoint(x: column.x, y: y), width: column.width)
        }
        y += FullStyle.bandInset
        let band = CGRect(x: 0, y: top, width: column.blockWidth, height: y - top)
        block.bands.append(band)
        for text in block.texts where text.turn?.run == nil { block.rings[ObjectIdentifier(text)] = band }
        y += ThreadStyle.bandGap
    }

    /// A turn: what you said, under it what each of its runs loaded, read, answered and how it stands, and what changed after it.
    private func lay(_ source: TurnSource, in block: RunBlock) -> CGFloat {
        let turn = source.turn, column = source.column
        var y: CGFloat = 0
        if !source.skipsWords {
            block.places.append((.you(turn.id), 0))
            words(source, in: block, at: &y)
        } else {
            block.places.append((.you(turn.id), 0))
        }
        let pad = PromptStyle.padding, before = column.isBefore ? ", from before your change" : ""
        for (index, run) in turn.runs.enumerated() where !run.isPassed {
            let part = RunPart.answer(turn.id, index), name = turn.runNames.isEmpty ? ThreadStyle.claude : turn.runNames[index]
            block.places.append((part, y))
            if !turn.runNames.isEmpty {
                let title = label(.name(index), in: block, name, font: PromptStyle.mono, ink: PageStyle.quiet)
                y = lay(title, at: CGPoint(x: column.x, y: y), width: column.width) + FullStyle.headingGap
            }
            for (place, read) in run.read.enumerated() {
                let view = piece(.row(index, place), of: part, in: block)
                view.show(row(read, width: column.width + pad * 2), at: CGPoint(x: column.x - pad, y: y))
                block.stops += view.buttons.map { ($0, part) }
                y = view.frame.maxY
            }
            if source.typed?.run == index, let answering {
                y = place(answering.surface, answering.view, .typed(index), of: part, in: block, column: column, at: y + ThreadStyle.answerTop)
            } else if !run.text.isEmpty {
                let answer = text(.answer(index), of: part, in: block, name + before)
                (answer.turn, answer.act, answer.offer) = actions(ReadText.Turn(id: turn.id, isBefore: column.isBefore, run: index))
                answer.pressed = { [weak self, weak answer] event in answer.map { self?.type(in: $0, with: event) == true } ?? false }
                y = show(run.text, in: answer, of: block, column: column, isFaint: column.isBefore || turn.isReplaced, at: y + ThreadStyle.answerTop)
            }
            let view = piece(.status(index), of: part, in: block)
            let (line, said) = status(run, index, of: turn, old: source.old, width: column.width, isBefore: column.isBefore)
            view.show(line, at: CGPoint(x: column.x, y: y + ThreadStyle.answerBottom), said: "\(name): \(said)\(before)")
            block.stops += view.buttons.map { ($0, part) }
            y = view.frame.maxY + ThreadStyle.statusGap
        }
        for (place, change) in turn.changes.enumerated() {
            let part = RunPart.you(turn.id), view = piece(.change(place), of: part, in: block)
            view.show(changed(change, width: column.width + pad * 2), at: CGPoint(x: column.x - pad, y: y))
            block.stops += view.buttons.map { ($0, part) }
            y = view.frame.maxY
        }
        if !turn.changes.isEmpty { y += ThreadStyle.changedBottom }
        return y + FullStyle.turnGap
    }

    /// An answer's words as its card draws them, whole, with a text over them to select them in; where they end.
    private func show(_ words: String, in text: ReadText, of block: RunBlock, column: Column, isFaint: Bool, at y: CGFloat) -> CGFloat {
        let width = column.width + PageStyle.side * 2
        let sheet: PageSheet
        if let kept = text.answer, PageSheet.isSameBytes(kept.words, words), kept.width == width {
            sheet = kept.sheet
        } else {
            sheet = PageSheet(whole: words, width: width)
            text.answer = (words, width, sheet)
        }
        let origin = CGPoint(x: column.x - PageStyle.side, y: y - PageStyle.top)
        block.sheets.append((origin, sheet))
        // An answer is one run of lines.
        for (_, slot) in sheet.slots {
            let laid = NSMutableAttributedString(attributedString: PageStyler.attributed(slot.lines))
            if isFaint { laid.addAttribute(.foregroundColor, value: PageStyle.quiet, range: NSRange(location: 0, length: laid.length)) }
            text.show(laid)
            _ = text.lay(CGPoint(x: origin.x + slot.rect.minX, y: origin.y + slot.rect.minY), width: slot.rect.width)
            block.rings[ObjectIdentifier(text)] = text.frame.insetBy(dx: -8, dy: -5)
        }
        return origin.y + sheet.height - PageStyle.bottom
    }

    /// An answer as it's typed in: over the same sheet, at the same place.
    private func place(_ surface: PageAnswerSurface, _ view: PageEditorView, _ role: RunBlock.Role, of part: RunPart, in block: RunBlock, column: Column, at y: CGFloat) -> CGFloat {
        let width = column.width + PageStyle.side * 2, isNarrower = surface.width != width
        surface.width = width
        guard let shape = surface.shape else { return y }
        let sheet = surface.sheet(of: shape), origin = CGPoint(x: column.x - PageStyle.side, y: y - PageStyle.top)
        block.sheets.append((origin, sheet))
        if block.view(role, make: { view }) !== view { block.addSubview(view) }
        view.frame = CGRect(origin: origin, size: CGSize(width: width, height: sheet.height))
        if isNarrower { view.recompose() }
        if let words = view.body { block.stops.append((words, part)) }
        return origin.y + sheet.height - PageStyle.bottom
    }

    /// The card's row of it, which goes to the file as it was read, further down.
    private func row(_ read: FileRead, width: CGFloat) -> CardPiece {
        let row = read.row, label = row.label, name = row.name, count = row.count
        let path = read.path, skill = read.skill
        return CardPiece.part(label, name, count, tone: row.tone, isDim: row.isDim, width: width, height: ThreadStyle.rowHeight)
            .pressed(CardPress("row", "\(label) \(name), \(count)") { [weak self] _ in
                if let file = self?.reading?.files.first(where: { $0.path == path && $0.skill == skill }) { self?.focus(AnyHashable(RunPart.file(file.name))) }
            })
    }

    /// "changed SKILL.md +1", as the card says it: pressed, it goes to the lines, further down, or where none were kept to the card itself.
    private func changed(_ change: PromptChange, width: CGFloat) -> CardPiece {
        let counts = change.counts.map { CardPiece.words($0.words, font: PromptStyle.mono, color: ($0.isAdded ? PromptStyle.Tone.green : .red).ink) }
        let label = CardPiece.words(ThreadStyle.changed, font: PromptStyle.mono, color: PromptStyle.Tone.amber.ink)
        let path = change.path, card = change.file, hasLines = !change.shown.isEmpty
        let name = CardPiece.words(path, font: PromptStyle.mono, width: max(0, width - PromptStyle.padding * 2 - label.size.width - PromptStyle.pieceGap * 4))
        let spoken = (["\(ThreadStyle.changed) \(path)"] + change.counts.map(\.spoken)).joined(separator: ", ")
        return CardPiece.row([label, name], end: counts, width: width).pressed(CardPress("changed", spoken) { [weak self] _ in
            if hasLines { self?.focus(AnyHashable(RunPart.changed(path))) } else { self?.editor.followFromPage(PartAddress(card)) }
        })
    }

    /// The row of a blank of a turn typed in here: pressed, its list hangs from it.
    private func blank(_ row: Editing.Row, of turn: PartID, width: CGFloat, from view: NSView) -> CardPiece {
        guard let state = editor.service(PromptState.self), let front = state.front(of: prompt) else { return CardPiece.row(row.name, .text(row.words, row.tone), width: width) }
        let which = PromptRow.blank(row.name, of: turn), settings = PromptSettings(reading!.card, catalog: state.catalog)
        let inner = width - PromptStyle.padding * 2
        let said = PromptFront.says(which, front, settings, needed: state.needed(of: prompt), room: inner - PromptFront.width(of: row.name, in: PromptStyle.mono) - PromptStyle.pieceGap)
        return CardPiece.row(row.name, said.value, width: width, look: row.isNeeded ? .needed : .plain)
            .pressed(CardPress(which.press, "\(row.name): \(PromptFront.spoken(which, front, said: said.words))") { [weak view, prompt] editor in
                editor.promptPicks?.pick(which, of: prompt, from: view)
            })
    }

    /// How a run stands, its model and effort among it, and what to do about it at the far side; and the same in words.
    private func status(_ run: PromptRun, _ index: Int, of turn: RunReading.Turn, old: Set<Int>, width: CGFloat, isBefore: Bool) -> (CardPiece, String) {
        let prompt = prompt
        // That an old one finished goes without saying; its time stays, to be set beside the new one's.
        let isOld = run.phase == .ended(.finished) && old.contains(index)
        let stands = run.standingWords(clock: run.clock).map { isOld && !$0.isCount ? PromptRun.Word(ThreadStyle.fromBefore, .amber) : $0 }
        let words = stands.filter { !isBefore || $0.words != ThreadStyle.finished && $0.words != ThreadStyle.fromBefore }
        let model = run.model.isEmpty ? [] : [run.model + (run.effort.isEmpty ? "" : " " + run.effort)]
        func said(_ word: PromptRun.Word) -> CardPiece { .words(word.words, font: word.isCount ? PromptStyle.mono : ThreadStyle.small, color: word.tone.ink) }
        let states = words.filter { !$0.isCount }, counts = words.filter(\.isCount)
        let after = model.map { CardPiece.words($0, font: PromptStyle.mono, color: PromptStyle.quiet) } + counts.map(said)
        var end: CardPiece?
        if !run.isOver {
            let isOnly = turn.runs.count == 1
            end = CardPiece.button(ThreadStyle.stop, shortcut: isOnly ? ThreadStyle.stopKey : nil)
                .pressed(CardPress("stop", ThreadStyle.stop) { $0.promptParts?.runs?.stop(prompt, at: isOnly ? nil : index) }.once())
        } else if case .ended(.failed) = run.phase, PromptRun.isPutRightInSettings(run.reason) {
            end = CardPiece.words(ThreadStyle.settings, font: ThreadStyle.small, color: PromptStyle.quiet, underlined: true)
                .pressed(CardPress(ThreadStyle.settings, ThreadStyle.settings) { _ in _ = AnthropicSettingsView.showSettings() })
        }
        let whole = (states.map(\.words) + model + counts.map(\.words)).joined(separator: " ")
        let line = CardPiece.line(states.map(said) + after, end: end.map { [$0] } ?? [], height: ThreadStyle.statusHeight)
        guard line.size.width > width else { return (.line(states.map(said) + after, end: end.map { [$0] } ?? [], width: width, height: ThreadStyle.statusHeight), whole) }
        // Why it stopped short takes as many lines as it needs, over the rest.
        let why = states.map { CardPiece.words($0.words, font: ThreadStyle.small, color: $0.tone.ink, width: width, wraps: true) }
        return (.column(why + [.line(after, end: end.map { [$0] } ?? [], width: width, height: ThreadStyle.statusHeight)]), whole)
    }

    /// What differs of a file: the lines taken out and put in, as they stand.
    private func lay(_ change: PromptChange, in block: RunBlock, column: CGRect) -> CGFloat {
        let lines = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.headIndent = PageStyler.width(of: "+ ", in: FullStyle.mono)
        for line in change.shown {
            if lines.length > 0 { lines.append(NSAttributedString(string: "\n")) }
            let tone = line.isNew ? PromptStyle.Tone.green : .red
            lines.append(NSAttributedString(string: (line.isNew ? "+ " : "− ") + line.words, attributes: [
                .font: FullStyle.mono, .foregroundColor: tone.ink, .paragraphStyle: style]))
        }
        // Said as the card says it, apart from the file's own section further down.
        return lay(.changed(change.path), mark: ThreadStyle.changed, title: change.path, font: FullStyle.monoHeading, words: lines, in: block, column: column)
    }

    /// A file as it was read, what changed of one, or what's sent: a line across, its name and its words; its height.
    private func lay(_ part: RunPart, mark: String? = nil, title: String, font: NSFont, words: NSAttributedString, in block: RunBlock, column: CGRect) -> CGFloat {
        block.rules.append(CGRect(x: column.minX, y: 0, width: column.width, height: 1))
        block.places.append((part, 0))
        let spoken = mark.map { "\($0) \(title)" } ?? title
        let name = label(.title, in: block, spoken, font: font, ink: PageStyle.ink)
        if let mark {
            let said = NSMutableAttributedString(attributedString: string(spoken, font, PageStyle.ink))
            said.addAttribute(.foregroundColor, value: PromptStyle.Tone.amber.ink, range: NSRange(location: 0, length: (mark as NSString).length))
            name.attributedStringValue = said
        }
        name.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading"))
        let under = lay(name, at: CGPoint(x: column.minX, y: FullStyle.sectionGap), width: column.width) + FullStyle.headingGap
        let read = text(.words, of: part, in: block, spoken)
        read.show(words)
        return read.lay(CGPoint(x: column.minX, y: under), width: column.width) + FullStyle.sectionGap
    }

    // MARK: The views

    private func text(_ role: RunBlock.Role, of part: RunPart, in block: RunBlock, _ name: String) -> ReadText {
        let text: ReadText = block.view(role) {
            let text = ReadText()
            text.leave = { [weak editor] in editor?.pages?.leaveContents() }
            text.walk = { [weak self, weak text] forward in if let text { self?.walk(from: text, forward: forward) } }
            return text
        }
        text.setAccessibilityLabel(name)
        block.stops.append((text, part))
        return text
    }

    private func piece(_ role: RunBlock.Role, of part: RunPart, in block: RunBlock) -> PieceView {
        block.view(role) {
            let piece = PieceView(editor: editor)
            piece.leave = { [weak editor] in editor?.pages?.leaveContents() }
            piece.walk = { [weak self] view, forward in self?.walk(from: view, forward: forward) }
            return piece
        }
    }

    private func label(_ role: RunBlock.Role, in block: RunBlock, _ words: String, font: NSFont, ink: NSColor) -> NSTextField {
        let field = block.view(role) { NSTextField(labelWithString: "") }
        (field.stringValue, field.font, field.textColor) = (words, font, ink)
        return field
    }

    private func string(_ words: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color])
    }

    /// A line of words with its letters at `origin`, level with those round it; where it ends.
    private func lay(_ field: NSTextField, at origin: CGPoint, width: CGFloat) -> CGFloat {
        field.frame = CGRect(x: origin.x - FullStyle.labelInset, y: origin.y, width: width + FullStyle.labelInset * 2, height: ceil(field.intrinsicContentSize.height))
        return field.frame.maxY
    }

    private func drawSeam(_ dirty: CGRect) {
        guard seam.intersects(dirty) else { return }
        PromptStyle.border.setFill()
        seam.fill(using: .sourceOver)
    }

    // MARK: A turn typed in

    /// What a turn open to be typed in shows: its words as they're typed, and its blanks.
    private func editingSource(_ turn: PartID) -> Editing? {
        guard let state = editor.service(PromptState.self), let card = reading?.card, let asked = card.asked(at: turn), let front = state.front(of: prompt) else { return nil }
        let settings = PromptSettings(card, catalog: state.catalog), needed = state.needed(of: prompt)
        let rows = asked.names.map { name in
            let row = PromptRow.blank(name, of: turn)
            let said = PromptFront.says(row, front, settings, needed: needed)
            return Editing.Row(name: name, words: said.words, tone: said.tone, isNeeded: said.isEmpty && needed.contains(row), held: front.held[row] ?? [])
        }
        return Editing(words: asked.text, rows: rows, isReadOnly: surface.isReadOnly)
    }

    /// What types in a turn's words, made once for as long as they're open.
    private func turnEditor(_ turn: PartID) -> PromptEditor? {
        if let turnEditor, turnSurface?.turn == turn { return turnEditor }
        let surface = RunSurface(prompt, turn: turn, editor: editor)
        guard let record = surface.shape else { return nil }
        let typing = PromptEditor(prompt: record, surface: surface)
        typing.textView.textContainer?.widthTracksTextView = true
        typing.textView.setAccessibilityLabel(ThreadStyle.you)
        surface.left = { [weak self] in self?.leaveTyping(turn) }
        surface.walked = { [weak self, weak typing] forward in if let typing { self?.walk(from: typing.textView, forward: forward) } }
        surface.ran = { [weak self] in self?.run(from: turn) }
        (turnEditor, turnSurface) = (typing, surface)
        return typing
    }

    /// ↩ on your words, or Edit: they're typed in where they are, the caret after them.
    private func edit(_ turn: PartID) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        if editing != nil, editing != turn { endTyping() }
        editing = turn
        editor.service(PromptState.self)?.type(in: prompt, at: turn)
        reread()
        guard let words = turnEditor?.textView else { return }
        window?.makeFirstResponder(words)
        words.setSelectedRange(NSRange(location: (words.string as NSString).length, length: 0))
        words.scrollToVisible(words.bounds)
    }

    /// Escape: the turn's words are as they were asked, with the keys back on them.
    private func leaveTyping(_ turn: PartID) {
        if reading?.card.edit(of: turn) != nil, !surface.isReadOnly {
            editor.transact(PageFileStep.typing, coalescing: PageFileStep(page: prompt)) { transaction in
                transaction.update(inFile: prompt) { $0.modify(as: PromptCard.self) { $0.props.edits.removeAll { $0.id == turn } } }
            }
        }
        // Theirs may be what's in the way: the keys go to them as they read again.
        window?.makeFirstResponder(nil)
        endTyping()
        reread()
        focus(AnyHashable(RunPart.you(turn)))
    }

    /// The turn that was opened folds on the card behind too.
    private func endTyping() {
        editing = nil
        let state = editor.service(PromptState.self)
        state?.stopTyping(in: prompt)
        state?.close()
    }

    /// The keys went elsewhere: the ring round a turn's words follows, and a turn opened and left as it was closes.
    private func keysMoved() {
        for block in shown { block.needsDisplay = true }
        if !isArranging, let typing = answering?.view, let now = window?.firstResponder as? NSView, !now.isDescendant(of: typing) { endAnswering() }
        guard !isArranging, let editing, reading?.card.edit(of: editing) == nil, let typing = turnEditor, let block = typing.superview else { return }
        guard let now = window?.firstResponder as? NSView, !now.isDescendant(of: block) else { return }
        endTyping()
        (isStale, needsLayout) = (true, true)
    }

    // MARK: An answer typed in

    private func typed(in turn: PartID) -> Typed? {
        guard let surface = answering?.surface, surface.answer.turn == turn, let words = surface.shape?.props.text else { return nil }
        return Typed(run: surface.answer.run, words: LaidTurn.Spelled(words: words))
    }

    /// An answer's words are typed in from where they're pressed, or from their end; false where they're only read.
    private func type(in text: ReadText, with event: NSEvent? = nil) -> Bool {
        guard let turn = text.turn, let run = turn.run, let width = text.answer?.width else { return false }
        let place = AnswerPlace(prompt: prompt, turn: turn.id, run: run)
        guard editor.canType(in: place) else { return false }
        if answering != nil {
            endAnswering()
            reread()
        }
        let surface = PageAnswerSurface(place, width: width, isQuiet: turn.isBefore || reading?.turn(turn.id)?.isReplaced == true, in: editor)
        surface.isBefore = turn.isBefore
        surface.label = text.accessibilityLabel() ?? surface.label
        let view = PageEditorView(surface: surface)
        surface.left = { [weak self] in self?.leaveAnswer(turn) }
        surface.walked = { [weak self, weak view] forward in if let words = view?.body { self?.walk(from: words, forward: forward) } }
        surface.ran = { [weak self] in self?.run(from: turn.id) }
        answering = (surface, view)
        reread()
        guard let words = view.body, words.window != nil else { return true }
        window?.makeFirstResponder(words)
        if let event { words.mouseDown(with: event) } else { words.scrollRangeToVisible(words.selectedRange()) }
        return true
    }

    /// Escape: the keys are on the answer again, as it reads.
    private func leaveAnswer(_ turn: ReadText.Turn) {
        // What it was typed in goes as it's read again.
        window?.makeFirstResponder(nil)
        endAnswering()
        reread()
        if let words = text(of: turn) { enter(words) }
    }

    private func text(of turn: ReadText.Turn) -> ReadText? { shown.lazy.flatMap(\.texts).first { $0.turn == turn } }

    /// The step of what was typed closes.
    private func endAnswering() {
        guard let typing = answering else { return }
        typing.surface.isOver = true
        answering = nil
        editor.undoHistory.seal()
        // Whatever closed the step the typing was in before it was over.
        editor.service(PromptState.self)?.stopAnswering(on: prompt)
        (isStale, needsLayout) = (true, true)
    }

    // MARK: A turn's keys and menu

    private typealias Actions = (ReadText.Turn, @MainActor (ReadText.Turn, TurnAct) -> Void, @MainActor (ReadText.Turn, Bool) -> NSMenu?)

    private func actions(_ turn: ReadText.Turn) -> Actions {
        (turn, { [weak self] turn, act in self?.perform(act, on: turn) }, { [weak self] turn, selected in self?.menu(of: turn, selected: selected) })
    }

    /// Does `body` of the side the turn is of, which what it does goes by.
    private func onSide(_ isBefore: Bool, _ body: () -> Void) {
        editor.promptBoard?.meaning(prompt, { $0.showsBefore = isBefore }, body)
    }

    /// Asks a turn anew, and what came after it goes to Before.
    private func run(from turn: PartID) {
        guard editor.service(PromptState.self)?.isRunning(prompt) == false else { return }
        endAnswering()
        editor.promptParts?.runs?.run(prompt, from: turn)
    }

    /// What `half` of a turn says, as it's read and copied.
    private func words(of half: ReadText.Turn) -> String? {
        guard let turn = reading?.turn(half.id) else { return nil }
        let words = half.run.map { turn.runs.indices.contains($0) ? turn.runs[$0].text : "" } ?? turn.said
        return words.isEmpty ? nil : words
    }

    /// The answer of that half, or the one its card would take for the turn where it's your words that are meant.
    private func answer(of half: ReadText.Turn) -> String? {
        half.run != nil ? words(of: half) : editor.promptRunner?.answer(of: prompt, to: half.id)?.text
    }

    /// The one answer that half is about; nil for your words where there are several.
    private func answerPlace(of half: ReadText.Turn) -> AnswerPlace? {
        (half.run ?? (reading?.turn(half.id)?.runs.count == 1 ? 0 : nil)).map { AnswerPlace(prompt: prompt, turn: half.id, run: $0) }
    }

    private func copy(_ words: String?) {
        guard let pasteboard = editor.pasteboard, let words else { return }
        pasteboard.clearContents()
        pasteboard.setString(words, forType: .string)
    }

    /// Whether a turn has it to be done, as its card's menu would offer it.
    private func can(_ act: TurnAct, on turn: ReadText.Turn) -> Bool {
        var can = false
        onSide(turn.isBefore) { can = offers(act, on: turn) }
        return can
    }

    private func offers(_ act: TurnAct, on turn: ReadText.Turn) -> Bool {
        let runner = editor.promptRunner
        return switch act {
        case .runAgain: editor.service(PromptState.self)?.isRunning(prompt) == false
        case .edit, .delete: !editor.isReadOnly(prompt)
        case .type: answerPlace(of: turn).map(editor.canType) == true
        case .revert: !editor.isReadOnly(prompt) && answerPlace(of: turn).map(editor.canRevert) == true
        case .continueOn: editor.canInsert(ToolID(placing: PromptCard.kind))
        case .keepAnswer: runner?.canKeepAsNote(prompt, turn.id) == true && answer(of: turn) != nil
        case .keepThread: runner?.canKeepAsNote(prompt, nil) == true
        case .copyAnswer: editor.pasteboard != nil && answer(of: turn) != nil
        case .copy: editor.pasteboard != nil && words(of: turn) != nil
        }
    }

    private func perform(_ act: TurnAct, on turn: ReadText.Turn) {
        if act == .edit || act == .type || act == .delete, editor.isReadOnly(prompt) { return editor.refuseChanges(to: [prompt]) }
        guard can(act, on: turn) else { return }
        switch act {
        case .runAgain: run(from: turn.id)
        case .edit: edit(turn.id)
        case .type: if let words = text(of: turn) { _ = type(in: words) }
        case .revert: answerPlace(of: turn).map(editor.revert)
        case .delete: onSide(turn.isBefore) { editor.service(PromptPicks.self)?.delete(from: turn.id, of: prompt) }
        case .continueOn:
            var made: ShapeID?
            onSide(turn.isBefore) {
                made = editor.service(PromptPicks.self)?.continueOnNewCard(from: turn.run == nil ? .you(turn.id) : .claude(turn.id), of: prompt)
            }
            // Where it's written on, with a step back to here.
            if let made { editor.followFromPage(PartAddress(made)) }
        case .keepAnswer:
            onSide(turn.isBefore) {
                // Of one of several answers, that one and what went on from it: the card on the board reads what it read.
                let several = reading?.turn(turn.id)?.runs.count ?? 0 > 1
                let picked = several ? turn.run.flatMap { editor.service(PromptState.self)?.picked(for: $0, of: turn.id, on: prompt) } : nil
                editor.promptBoard?.meaning(prompt, { $0.picked = picked ?? $0.picked }) { editor.promptRunner?.keepAsNote(prompt, turn.id) }
            }
        case .keepThread: onSide(turn.isBefore) { editor.promptRunner?.keepAsNote(prompt, nil, thread: true) }
        case .copyAnswer: copy(answer(of: turn))
        case .copy: copy(words(of: turn))
        }
    }

    /// What this half of a turn can do, ending at Delete from Here, with Copy over words that are selected.
    private func menu(of turn: ReadText.Turn, selected: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func group(_ items: [(TurnAct, String, String, NSEvent.ModifierFlags)]) {
            let offered = items.filter { can($0.0, on: turn) }
            guard !offered.isEmpty else { return }
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for (act, title, key, modifiers) in offered {
                let item = NSMenuItem(title: title) { [weak self] in self?.perform(act, on: turn) }
                (item.keyEquivalent, item.keyEquivalentModifierMask) = (key, modifiers)
                menu.addItem(item)
            }
        }
        if selected {
            let item = NSMenuItem(title: FullStyle.copy, action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            menu.addItem(item)
        }
        group([(.runAgain, PromptStyle.runAgain, "\r", .command), (.edit, ThreadStyle.edit, "\r", []), (.revert, ThreadStyle.revert, "", []), (.continueOn, PromptCommandStyle.continueOnNew, "\r", .shift)])
        group([(.keepAnswer, AnswerStyle.keepAsNote, "", []), (.keepThread, AnswerStyle.keepThreadAsNote, "", []), (.copyAnswer, AnswerStyle.copyAnswer, "", [])])
        group([(.delete, PromptCommandStyle.deleteFrom, "\u{8}", [])])
        return menu
    }

    // MARK: The keys

    /// What the keys walk through: what's read, top to bottom, then the box's at the foot.
    private func walkOrder() -> [NSView] { shown.flatMap { $0.stops.map(\.view) } + foot.stops }

    /// From one thing the keys are on to the next, or out to the list.
    private func walk(from view: NSView, forward: Bool) {
        let all = walkOrder()
        guard let at = all.firstIndex(where: { $0 === view }), all.indices.contains(at + (forward ? 1 : -1)) else {
            editor.pages?.leaveContents()
            return
        }
        enter(all[at + (forward ? 1 : -1)])
    }

    private func enter(_ view: NSView) {
        window?.makeFirstResponder(view)
        if view.isDescendant(of: document) { view.scrollToVisible(view.bounds) }
    }

    /// ⌘⏎ is the button's, or the turn's the keys are on, ⌘. stops, wherever in the page the keys are, and ⌘C with no words selected copies
    /// the turn's half.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let responder = window?.firstResponder as? NSView, responder.isDescendant(of: self),
              event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else { return super.performKeyEquivalent(with: event) }
        let half = (responder as? ReadText)?.turn
        let typedIn = turnEditor.flatMap { responder === $0.textView ? turnSurface?.turn : nil } ?? answering.flatMap { responder.isDescendant(of: $0.view) ? $0.surface.answer.turn : nil }
        switch event.keyCode {
        case 36, 76:
            if let turn = half?.id ?? typedIn { run(from: turn) } else { editor.promptParts?.runs?.run([prompt]) }
        case 47: editor.promptParts?.runs?.stop(prompt, at: nil)
        default:
            guard event.charactersIgnoringModifiers == "c", let half, (responder as? ReadText)?.selectedRange().length == 0 else { return super.performKeyEquivalent(with: event) }
            perform(.copy, on: half)
        }
        return true
    }

    // MARK: PageBody

    func reveal(_ part: AnyHashable) {
        layoutSubtreeIfNeeded()
        if let y = y(of: part) { scroll(to: y) }
    }

    func focus(_ part: AnyHashable?) {
        let part = part?.base as? RunPart
        if let part { reveal(part) }
        let stops = shown.flatMap(\.stops)
        if let view = part.flatMap({ part in stops.first { $0.part == part }?.view }) ?? (part == nil ? stops.first?.view ?? typed?.textView : nil) {
            window?.makeFirstResponder(view)
        }
    }

    func mark(_ query: String) {
        self.query = query
        for block in shown { block.texts.forEach { $0.mark(query) } }
    }

    func refresh(_: ChangeSet) {
        guard surface.shape != nil else { return }
        // A page hears of a commit before the prompts have taken it in.
        editor.service(PromptState.self)?.readAnew(prompt)
        reread()
    }

    var keyboardEntry: NSView? { shown.lazy.compactMap { $0.stops.first?.view }.first ?? typed?.textView }

    /// Reads it again, and lays out what changed of it.
    private func reread() {
        reading = RunReading(prompt, in: editor)
        arrange()
    }

    /// An answer is being written: nothing is committed for the page to hear.
    func follow(_ changed: ShapeID) {
        guard changed == prompt, window != nil else { return }
        reread()
        // The list is made again only as what it says changes, and now and then for what's found in it.
        let says = listSays(), now = editor.scheduler.now
        guard says != listed.says || now - listed.at >= FullStyle.listedEvery else { return }
        listed = (says, now)
        editor.pages?.partsDidChange(of: prompt)
    }

    /// The page goes to where the answer will be, as choosing its row does: the words asked with the answer under them, or the answer itself
    /// where the words would push it out of sight. Once: an answer that grows after moves nothing.
    func asked(_ asked: ShapeID, turn: PartID, run: Int) {
        guard asked == prompt, window != nil else { return }
        editor.service(PromptState.self)?.readAnew(prompt)
        reread()
        layoutSubtreeIfNeeded()
        let words = AnyHashable(RunPart.you(turn)), answer = AnyHashable(RunPart.answer(turn, run))
        guard let top = y(of: words) else { return }
        let part = y(of: answer).map { $0 - top > scroll.contentSize.height / 2 } == true ? answer : words
        reveal(part)
        // Only named runs have rows of their own.
        onPartAtTop?(reading?.turn(turn)?.runNames.isEmpty == false ? part : words)
    }

    private func listSays() -> [String] {
        guard let reading else { return [] }
        let turns = [reading.shared, reading.now, reading.before].flatMap { side in
            ["|"] + side.flatMap { turn in [turn.id.description, turn.firstLine] + turn.runNames + turn.runs.map { $0.isPassed ? "passed" : "" } }
        }
        return turns + reading.changed.map { $0.path + $0.counts.map(\.words).joined() } + reading.files.map { "\($0.name) \($0.tokens)" } + ["\(reading.tokens)"]
    }

    /// Its button couldn't run: the rows say what's needed, and with no words the keys go into the box.
    func refused(_ asked: ShapeID) {
        follow(asked)
        if reading?.card.text.isBlank == true, reading?.card.turns.isEmpty == true, let words = typed?.textView { window?.makeFirstResponder(words) }
    }
}

/// What a turn's keys and menu do.
enum TurnAct {
    case runAgain, edit, type, revert, continueOn, keepAnswer, keepThread, copyAnswer, copy, delete
}

/// A prompt's words typed in on its full page: those being written, or a turn's to be asked anew.
@MainActor
final class RunSurface: PromptSurface {
    let shapeID: ShapeID
    let turn: PartID?
    /// Weak, as a file's is (`FileSurface`).
    private weak var editor: CanvasEditor?
    var left: (@MainActor () -> Void)?
    var walked: (@MainActor (_ forward: Bool) -> Void)?
    /// ⌘⏎ in a turn's words.
    var ran: (@MainActor () -> Void)?

    init(_ prompt: ShapeID, turn: PartID? = nil, editor: CanvasEditor) {
        shapeID = prompt
        self.turn = turn
        self.editor = editor
    }

    var shape: ShapeRecord<PromptCard>? { editor?.shape(inFile: shapeID)?.typed(as: PromptCard.self) }
    var startPoint: CGPoint? { nil }
    var startClickCount: Int { 0 }
    var frame: CGRect? { nil }
    var isReadOnly: Bool { editor?.isReadOnly(inFile: shapeID) ?? true }
    func service<S: EditorService>(_ type: S.Type) -> S? { editor?.service(type) }

    func update(_ change: (inout any PromptAsking) -> Void) {
        editor?.transact(PageFileStep.typing, coalescing: PageFileStep(page: shapeID)) { transaction in
            transaction.update(inFile: shapeID) { $0.modify(as: PromptCard.self) { $0.props.ask(at: turn, change) } }
        }
    }

    func end() { left?() }
    func showCaret(_ rect: CGRect, in view: NSView) { view.scrollToVisible(rect.insetBy(dx: 0, dy: -PromptStyle.lineHeight)) }
    func walkedPast(forward: Bool) { walked?(forward) }
    func run() { if let ran { ran() } else { editor?.promptParts?.runs?.run([shapeID]) } }
    func addBeside() -> Bool { false }
}
