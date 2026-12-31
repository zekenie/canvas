import AppKit
import Canvas
import Connections
import Geometry
import Mentions

/// What a card let go on a prompt does. On the words it's as on a page (`NoteAiming`): a note goes in where the caret shows, fills the blank it's
/// over, or takes the place of what's there. On a row it goes in the row, beside what's in it; anywhere else, in the first row with nothing in it,
/// or after the words.
@MainActor
struct PromptDrop {
    private enum Kind {
        /// Into the words, at a letter of them.
        case line(at: Int)
        /// In the row of a name.
        case row(String)
        /// In place of the one card a name holds.
        case swap(String)
        /// In place of a pill of the words, at that letter.
        case swapPill(PromptValue, at: Int)
        /// It's there already.
        case its
    }

    private let editor: CanvasEditor
    private let state: PromptState
    private let prompt: ShapeRecord<PromptCard>
    private let metrics: PromptMetrics
    private let held: [PromptHeldCard]
    /// What each is called in the words, where they're all notes; nil where they go in as pills.
    private let notes: [String]?

    static func target(in editor: CanvasEditor, dragging ids: [ShapeID], at pointer: Pointer) -> DropTarget? {
        guard let state = editor.service(PromptState.self) else { return nil }
        (state.carried, state.aim) = (nil, nil)
        // The index is asked only with the pointer by a prompt, so a drag anywhere else costs the prompts and no more.
        let context = editor.shapeContext, margin = -PromptStyle.dropMargin / editor.camera.zoom
        let isNear = state.prompts.ids(in: editor).contains { context.frame(of: $0)?.insetBy(dx: margin, dy: margin).contains(pointer.world) == true }
        let dragged = isNear ? Set(ids) : []
        guard isNear, let prompt = editor.shape(at: pointer.world, where: { $0.kind == PromptCard.kind && !dragged.contains($0.id) }),
              let record = editor.document[prompt]?.typed(as: PromptCard.self) else {
            state.takeBack()
            return nil
        }
        // The arrows between cards dragged together only go along with them. A skill, or a pill for one, is joined and put in no row.
        let dropped = ids.filter { id in editor.document[id].map { editor.registry.connectionEnds(of: $0) == nil } ?? false }
        let skills = dropped.filter { editor.skill(at: $0) != nil }, cards = dropped.filter { editor.skill(at: $0) == nil }
        guard !dropped.isEmpty else {
            state.takeBack()
            return nil
        }
        // An empty note goes in all the same, to be typed in, and a prompt with no answer yet: its row says what it waits for. A picture, or a
        // reference that stands for nothing, doesn't.
        let isRefused = cards.contains { card in
            switch editor.cardWords(of: card) {
            case .failure(.gone), .failure(.notText): true
            case .success, .failure(.noAnswer): false
            }
        }
        guard !isRefused else {
            state.tell(PromptCommandStyle.refused, at: .pointer(pointer.world), for: .milliseconds(200))
            return nil
        }
        state.takeBack()
        state.carried = (dropped, prompt, pointer.world)
        let join: @MainActor (inout Transaction) -> Void = { tx in for skill in skills { _ = tx.join(prompt, toEnd: skill, by: editor.registry) } }
        guard !cards.isEmpty else { return DropTarget(prompt, part: PromptRow.skill.id, step: PromptCommandStyle.join, take: join) }
        let drop = PromptDrop(cards, on: record, in: editor, state), corner = context.frame(of: record).origin
        let (kind, turn, mark) = drop.aim(CGPoint(x: pointer.world.x - corner.x, y: pointer.world.y - corner.y))
        // A row that's lit says it for itself.
        var part: PartID?
        if case .row(let name) = kind, mark.isEmpty, drop.metrics.back == nil { part = PromptRow.blank(name, of: turn).id }
        if part == nil {
            let isCaret = if case .line = kind { true } else { false }
            state.aim = NoteAimMark(card: prompt, mark: mark.map { $0.offsetBy(dx: corner.x, dy: corner.y) }, isBlank: !isCaret, said: drop.said(kind, at: turn), at: pointer.world)
        }
        return DropTarget(prompt, part: part, step: drop.step(kind)) { tx in
            join(&tx)
            drop.take(kind, at: turn, in: &tx)
        }
    }

    private init(_ cards: [ShapeID], on prompt: ShapeRecord<PromptCard>, in editor: CanvasEditor, _ state: PromptState) {
        (self.editor, self.state, self.prompt) = (editor, state, prompt)
        metrics = PromptMetrics(prompt, in: editor.shapeContext)
        held = cards.map { state.held(PromptValue(card: $0, label: PromptCardStyle.label)) }
        let names = held.compactMap { card in editor.rowNotes(card.id) == nil ? nil : editor.file.record(card.id).flatMap(editor.noteShown).flatMap(editor.noteName).map(NamedNote.blank) }
        notes = names.count == held.count && !names.contains("") ? names : nil
    }

    // MARK: What it's over

    /// What letting go at a point of the card does, to which turn's words, and where that's marked, from the card's corner.
    private func aim(_ point: CGPoint) -> (Kind, PartID?, [CGRect]) {
        // Turned over, it has no words to point at.
        guard metrics.back == nil else { return rest(at: nil, showsWords: false) }
        if let row = metrics.rows.first(where: { $0.rect.contains(point) })?.row, case .blank(let name, let turn) = row { return (.row(name), turn, []) }
        if let over = metrics.thread.turns.first(where: { $0.isAskedAnew && $0.band.contains(point) }) { return aim(point, at: over.turn.source.turn) }
        let isInBox = (metrics.words.minY <= point.y || metrics.thread.turns.isEmpty) && point.y < metrics.words.maxY
        return isInBox ? aim(point, at: nil) : rest(at: state.asking(of: prompt.id, prompt.props), showsWords: true)
    }

    /// Over nothing that takes it: the first row with nothing in it, or after the words.
    private func rest(at turn: PartID?, showsWords: Bool) -> (Kind, PartID?, [CGRect]) {
        guard let asked = prompt.props.asked(at: turn) else { return (.its, turn, []) }
        if let empty = asked.names.first(where: { asked.values(of: $0).isEmpty }) { return (.row(empty), turn, []) }
        if held.allSatisfy({ card in asked.text.mentioned.contains(card.id) || asked.askedBlanks.contains { $0.values.contains { $0.card == card.id } } }) { return (.its, turn, []) }
        return (.line(at: Int.max), turn, showsWords ? carets(of: turn).last.map { [$0.caret] } ?? [] : [])
    }

    private func aim(_ point: CGPoint, at turn: PartID?) -> (Kind, PartID?, [CGRect]) {
        guard let asked = prompt.props.asked(at: turn), let words = laid(turn) else { return (.its, turn, []) }
        let blanks = PageText.blanks(in: words.string.foldingPills), boxes = words.boxes(of: blanks.map(\.range))
        if let over = boxes.firstIndex(where: { $0.contains { $0.contains(point) } }) {
            let name = blanks[over].name, values = asked.values(of: name)
            let marks = zip(blanks, boxes).filter { $0.0.name == name }.flatMap(\.1)
            if held.count == 1, values.count == 1 { return values[0].card == held[0].id ? (.its, turn, []) : (.swap(name), turn, marks) }
            return (.row(name), turn, marks)
        }
        if held.count == 1 {
            let pills = asked.text.pillPlaces
            for (pill, box) in zip(pills, words.boxes(of: pills.map { ($0.at)..<($0.at + 1) })) where box.contains(where: { $0.contains(point) }) {
                return pill.value.card == held[0].id ? (.its, turn, []) : (.swapPill(pill.value, at: pill.at), turn, box)
            }
        }
        guard let nearest = NoteAiming.nearest(point, of: carets(of: turn)) else { return (.line(at: Int.max), turn, []) }
        return (.line(at: nearest.at), turn, [nearest.caret])
    }

    /// Some words of the card as they're laid out.
    private struct Laid {
        let string: NSAttributedString
        let style: MentionTextStyle
        let rect: CGRect

        /// Where each of some ranges is, from the card's corner.
        @MainActor
        func boxes(of ranges: [Range<Int>]) -> [[CGRect]] {
            guard !ranges.isEmpty else { return [] }
            return style.lineRects(of: ranges.map { NSRange($0) }, in: string, size: rect.size).map { $0.map { $0.offsetBy(dx: rect.minX, dy: rect.minY) } }
        }
    }

    private func laid(_ turn: PartID?) -> Laid? {
        guard let rect = metrics.words(of: turn) else { return nil }
        guard let turn else { return Laid(string: metrics.style.measuredString(metrics.text, width: rect.width, names: metrics.names), style: metrics.style, rect: rect) }
        return metrics.thread[turn].map { placed in
            Laid(string: placed.turn.style.measuredString(placed.turn.text, width: rect.width, names: placed.turn.source.names), style: placed.turn.style, rect: rect)
        }
    }

    /// Everywhere in some words a note may go, and its caret there.
    private func carets(of turn: PartID?) -> [(at: Int, caret: CGRect)] {
        guard let words = laid(turn) else { return [] }
        let folded = words.string.foldingPills
        let string = folded as NSString, blanks = PageText.blanks(in: folded).map(\.range)
        // A skill's name is the first thing of them.
        let least = words.style.opening?.letters ?? 0
        var places: [(at: Int, by: (at: Int, isAfter: Bool))] = [], start = 0
        for line in string.components(separatedBy: "\n") {
            let length = (line as NSString).length, first = start
            let held = blanks.filter { first <= $0.lowerBound && $0.upperBound <= first + length }.map { $0.lowerBound - first..<$0.upperBound - first }
            for place in NoteAiming.places(in: line, held: held) where first + place >= least {
                // An empty line's is where the letter that ends it is.
                if let by = NoteAiming.letter(by: place, of: length) ?? NoteAiming.letter(by: first, of: string.length) {
                    places.append((first + place, (length == 0 ? by.at : first + by.at, by.isAfter)))
                }
            }
            start += length + 1
        }
        guard !places.isEmpty else {
            let row = CGRect(origin: words.rect.origin, size: CGSize(width: 0, height: PromptStyle.lineHeight))
            return [(0, NoteAiming.caret(at: row.minX, on: row, in: words.style.font))]
        }
        return zip(places, words.boxes(of: places.map { ($0.by.at)..<($0.by.at + 1) })).compactMap { place, boxes in
            (place.by.isAfter ? boxes.last : boxes.first).map { box in
                (place.at, NoteAiming.caret(at: place.by.isAfter ? box.maxX : box.minX, on: box, in: words.style.font))
            }
        }
    }

    // MARK: What it does

    private func step(_ kind: Kind) -> String {
        switch kind {
        case .row(let name): NoteAiming.fill(name)
        case .swap, .swapPill: NoteAiming.swapNote
        case .line, .its: notes == nil ? PromptCommandStyle.step : NoteAiming.useNote
        }
    }

    private func said(_ kind: Kind, at turn: PartID?) -> String? {
        /// A note's name as a page says it; any other card's title.
        func said(_ card: PromptHeldCard) -> String { editor.file.record(card.id).flatMap(editor.noteShown).flatMap(editor.saidName) ?? card.name }
        func swapping(_ was: PromptValue) -> String { NoteAiming.swap(said(state.held(was)), for: said(held[0])) }
        switch kind {
        case .its: return nil
        case .line: return NoteAiming.use(held.map(said), areNotes: notes != nil)
        case .row(let name): return NoteAiming.fill(name)
        case .swap(let name): return prompt.props.asked(at: turn)?.values(of: name).first.map(swapping)
        case .swapPill(let was, _): return swapping(was)
        }
    }

    private func take(_ kind: Kind, at turn: PartID?, in tx: inout Transaction) {
        let id = prompt.id
        switch kind {
        case .its: break
        case .row(let name):
            let isEmpty = prompt.props.asked(at: turn)?.values(of: name).isEmpty == true
            for card in held {
                let note = isEmpty && held.count == 1 ? editor.file.record(card.id).flatMap(editor.noteShown) : nil, called = note.flatMap { tx.name($0, by: name, in: editor) }
                _ = tx.put(card.id, called: called ?? card.name, in: id, at: name, of: turn)
            }
        case .swap(let name):
            tx.update(id, as: PromptCard.self) { prompt in
                prompt.props.ask(at: turn) { asked in
                    guard let row = asked.blanks.firstIndex(where: { $0.name == name }) else { return }
                    asked.blanks[row].values = held.map { PromptValue(card: $0.id, label: $0.name) }
                }
            }
        case .line(let at): write(at: at, overPill: false, turn, in: &tx)
        case .swapPill(_, let at): write(at: at, overPill: true, turn, in: &tx)
        }
    }

    /// A note goes into the words as its name in braces, with its row filled; any other card as its pill.
    private func write(at place: Int, overPill: Bool, _ turn: PartID?, in tx: inout Transaction) {
        let pieces: [[MentionRun]] = notes?.map { [.text("{{\($0)}}")] } ?? held.map { [.mention($0.id, label: $0.name)] }
        tx.update(prompt.id, as: PromptCard.self) { prompt in
            prompt.props.ask(at: turn) { $0.text = $0.text.putting(pieces, at: place, overPill: overPill) }
        }
        for (card, name) in zip(held, notes ?? []) { _ = tx.put(card.id, called: name, in: prompt.id, at: name, of: turn) }
    }
}

private extension MentionText {
    /// The cards its pills name, each with the letter of the words it is.
    var pillPlaces: [(value: PromptValue, at: Int)] {
        var found: [(value: PromptValue, at: Int)] = [], at = 0
        for run in runs {
            switch run {
            case .text(let words): at += words.utf16.count
            case .mention(let target, let label):
                found.append((PromptValue(card: target.shape, label: label), at))
                at += 1
            }
        }
        return found
    }
}
