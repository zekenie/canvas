import AppKit
import Canvas
import Formulas
import Mentions
import Selection
import Titles
import Topology

/// Keeps every page's pulls answered, on every board of the file, and says them on the `PromptBoard`. A page is read again only where a commit
/// named it or something its lines came from, or where a formula of its own got another answer.
@MainActor
final class PullService {
    unowned let editor: CanvasEditor
    /// The pages with a marker or a formula of a pull.
    private var pages: Set<ShapeID> = []
    /// What each page's lines came from, and every shape whose words are in them: a frame's and those in it, a note and what it mentions.
    private var sources: [ShapeID: Set<ShapeID>] = [:]
    /// Which note each value of an answer was read off, once it's been worked out, and the change (`changes`) it was asked after.
    private var attributed: [PullKey: (value: FormulaValue, formula: FormulaText, asked: Int, from: [ShapeID?])] = [:]
    /// What each pull last came to, and by which formula.
    private var settled: [PullKey: (formula: String, cards: Set<ShapeID>)] = [:]
    private var attributing: Set<PullKey> = []
    /// How many changes there have been to what lines came from, and which was a page's last: what was read off before it may be another's now.
    private var changes = 0
    private var changedAt: [ShapeID: Int] = [:]
    private var stale: Set<ShapeID> = []
    /// What each note a page names was last called, to say so once it's gone.
    private(set) var noteNames: [ShapeID: String] = [:]
    /// The notes known to have been in the file: one that's gone was deleted, where a page's from another file never came.
    private var wereHere: Set<ShapeID> = []
    /// What each pull of a note said while the note was there: written on its page in the step that deletes it, and on a copy of the page.
    private var saidOf: [PullKey: NoteSaid] = [:]
    /// Pages answered again since the lines were last kept.
    private var unkept: Set<ShapeID> = []
    /// How tall each page was before lines came that it has made no room for yet.
    private var stood: [ShapeID: CGFloat] = [:]
    /// Pages whose formulas and markers don't match, until the step that left them so closes.
    private var untidy: Set<ShapeID> = []
    private var isKeeping = false
    private var isRehearsal = false
    private var following: TopologyFollowing?

    private struct PullKey: Hashable {
        let page: ShapeID
        let pull: String
    }

    private struct NoteSaid {
        let note: ShapeID
        let words: String
        var lines: [PulledLine]
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.formulas?.onChange { [weak self] change in
            guard let self else { return }
            stale.formUnion(change.slots.filter { $0.value.contains(where: PullFormulas.takes) }.keys)
            // A whole note says what its own formulas come to.
            stale.formUnion(pages(from: Set(change.slots.keys)))
            guard !stale.isEmpty else { return }
            // `self`'s, unowned: the parameter's would be held by the editor's own formulas.
            self.editor.onceSettled { [weak self] in self?.refresh() }
        }
        following = editor.topology?.follow { [weak self] in self?.answered($0) }
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in self?.readFile() }
    }

    /// A reference's answer lands with no commit: the pages that read one are read again.
    private func answered(_ change: TopologyChange) {
        guard change.cause == .provide else { return }
        let reached = pages(from: change.touched.filter { editor.topology?.standInKind(of: $0) != nil })
        guard !reached.isEmpty else { return }
        stale.formUnion(reached)
        changes += 1
        for page in reached { changedAt[page] = changes }
        editor.onceSettled { [weak self] in self?.refresh() }
    }

    /// Whether everything that can be known of the pulls is known: nothing is being worked out.
    var isSettled: Bool { attributing.isEmpty && stale.isEmpty && editor.formulas?.isBusy != true }

    // MARK: Hearing

    /// The pages whose lines come from any of these.
    private func pages(from shapes: Set<ShapeID>) -> Set<ShapeID> { pages.filter { !(sources[$0] ?? []).isDisjoint(with: shapes) } }

    private func readFile() {
        let file = editor.file
        for board in [file.root] + Array(file.children.values) {
            for record in board.shapes {
                guard let page = record.typed(as: SkillFile.self), !page.pullMarkers.isEmpty else { continue }
                pages.insert(page.id)
                stale.insert(page.id)
                // Before any page is read: a page that couldn't be written has an older name of a note that's gone.
                for said in page[LastWordsProperty.self]?.pulls ?? [] where said.deleted {
                    guard let note = said.note else { continue }
                    wereHere.insert(note)
                    if !said.name.isEmpty { noteNames[note] = said.name }
                }
            }
        }
        refresh()
    }

    private func forget(_ page: ShapeID) {
        sources[page] = nil
        // What's being read off for it now is of what it was.
        changes += 1
        changedAt[page] = changes
        attributed = attributed.filter { $0.key.page != page }
        saidOf = saidOf.filter { $0.key.page != page }
        settled = settled.filter { $0.key.page != page }
        stale.remove(page)
        unkept.remove(page)
        stood[page] = nil
        editor.promptBoard?.say([:], of: page)
        editor.promptBoard?.say(names: [:], of: page)
        editor.promptBoard?.say(uses: [], of: page)
    }

    // MARK: Formulas that go with their markers

    /// A formula whose marker left the text goes in the same step, once typing ends; a marker that came without one takes the one it has elsewhere.
    private func tidy(_ page: ShapeRecord<SkillFile>) {
        let markers = Set(page.pullMarkers.map { PullMarker.slot($0.id) })
        guard markers != Set(AnyShapeRecord(page).pullSlots) else { return }
        untidy.insert(page.id)
        if !editor.undoHistory.finishing("prompts.pulls", { [weak self] in self?.tidyNow() }) { untidy.remove(page.id) }
    }

    private func tidyNow() {
        guard editor.canTransact else { return }
        let file = editor.file, board = editor.undoHistory.openBoard ?? editor.board
        let here = untidy.filter { file.board(containing: $0) == board }.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        untidy.subtract(here)
        var drops: [(page: ShapeID, slot: String)] = [], bare: [(page: ShapeID, slot: String)] = []
        for id in here where !editor.isReadOnly(inFile: id) {
            guard let page = file.record(id)?.typed(as: SkillFile.self) else { continue }
            let markers = Set(page.pullMarkers.map { PullMarker.slot($0.id) }), slots = Set(AnyShapeRecord(page).pullSlots)
            drops += slots.subtracting(markers).map { (id, $0) }
            bare += markers.subtracting(slots).map { (id, $0) }
        }
        // First from a page that's losing it: a split moves a marker to a new page as it leaves the old one.
        let adopts = bare.compactMap { page, slot -> (page: ShapeID, slot: String, formula: KeptFormula)? in
            let from = drops.filter { $0.slot == slot }.map(\.page) + pages.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
            return from.lazy.compactMap { file.record($0)?[FormulasProperty.self]?[slot] }.first.map { (page, slot, $0) }
        }
        guard !drops.isEmpty || !adopts.isEmpty else { return }
        // What a pull last said goes with its formula.
        let words = adopts.compactMap { adopt -> (page: ShapeID, said: LastPull)? in
            let pull = PullMarker.id(of: adopt.slot), from = drops.filter { $0.slot == adopt.slot }.map(\.page) + pages.sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
            return from.lazy.compactMap { file.record($0)?[LastWordsProperty.self]?[pull] }.first.map { (adopt.page, $0) }
        }
        editor.transact(on: board) { transaction in
            for adopt in adopts { transaction.setPullFormula(adopt.formula, in: adopt.slot, of: adopt.page) }
            for one in words { transaction.keep([one.said.id: one.said], on: one.page) }
            for drop in drops {
                transaction.setPullFormula(nil, in: drop.slot, of: drop.page)
                transaction.keep([PullMarker.id(of: drop.slot): nil], on: drop.page)
            }
        }
    }

    // MARK: Answering

    private func refresh() {
        guard let board = editor.promptBoard, !isRehearsal else { return }
        // Asked as a board is read, before the formulas have been.
        let due = stale
        stale = []
        let moved = due.filter { page in
            let was = sources[page]
            say(page, on: board)
            return sources[page] != was
        }
        // One that pulls from a page whose own sources are others now may be round a loop, or out of one.
        if !moved.isEmpty { for page in pages where !shapes(from: sources[page] ?? []).isDisjoint(with: moved) { say(page, on: board) } }
        if !due.isEmpty { keepSoon() }
    }

    private func say(_ id: ShapeID, on board: PromptBoard) {
        guard let page = editor.file.record(id)?.typed(as: SkillFile.self) else { return }
        var answers: [String: PullAnswer] = [:], names: [String: String] = [:], from: Set<ShapeID> = [], joined: Set<ShapeID> = [], used: Set<ShapeID> = []
        for marker in page.pullMarkers {
            let answer = answer(marker, of: page)
            answers[marker.id] = answer
            joined.formUnion(joiners(of: answer, to: marker, on: page))
            from.formUnion(answer.lines.compactMap(\.source))
            // A note with nothing to say, or gone, is what the pull comes from all the same.
            let use = editor.noteUse(page.pullFormula(marker.id))
            if let use {
                names[marker.id] = noteNames[use.note] ?? use.name
                from.formUnion(shapes(saidIn: [use.note]))
            }
            // A named frame is the one used, not each note in it.
            used.formUnion(use.map { [$0.note] } ?? answer.lines.compactMap(\.source))
            if let value = editor.formulas?.answer(of: id, PullMarker.slot(marker.id))?.value { from.formUnion(shapes(saidIn: Self.shapes(in: value))) }
        }
        sources[id] = from
        unkept.insert(id)
        if stood[id] == nil { stood[id] = editor.shapeContext.frame(of: id)?.height }
        board.say(answers, of: id)
        board.say(names: names, of: id)
        board.say(uses: used.filter { editor.file.record($0).map(editor.isNamable) == true }, of: id)
        // Never taken back here: an answer being worked out again stands in with older lines, and a card that left has no line to mark.
        board.say(joined: board.joined(id).union(joined), of: id)
    }

    /// The cards an answer has that the last one to the same formula didn't. Nothing for a board just opened or a formula just changed:
    /// only what the board did to the answer is news. An answer whose lines still name an older one's cards says nothing yet.
    private func joiners(of answer: PullAnswer, to marker: PullMarker, on page: ShapeRecord<SkillFile>) -> Set<ShapeID> {
        switch answer {
        case .waiting, .mistake: return []
        case .lines, .nothing: break
        }
        let key = PullKey(page: page.id, pull: marker.id)
        guard let formula = page.pullFormula(marker.id), isAttributed(key) else { return [] }
        let cards = Set(answer.lines.compactMap(\.source)), was = settled[key]
        settled[key] = (formula.text, cards)
        return was?.formula == formula.text ? cards.subtracting(was?.cards ?? []) : []
    }

    private func answer(_ marker: PullMarker, of page: ShapeRecord<SkillFile>) -> PullAnswer {
        // What's kept of the page, else what a copy of it brought.
        let kept = editor.file[PulledLinesProperty.self][marker.id, on: page.id] ?? page.lastSaid(marker.id, of: nil)?.lines ?? []
        let slot = PullMarker.slot(marker.id)
        guard let formulas = editor.formulas, let formula = page.pullFormula(marker.id) else { return .lines(kept) }
        let use = editor.noteUse(formula), key = PullKey(page: page.id, pull: marker.id)
        if let use {
            guard let note = editor.file.record(use.note), !note.isOpaque else { return gone(use, marker, on: page) }
            noteNames[use.note] = editor.noteName(note) ?? use.name
            wereHere.insert(use.note)
            if isLooking([note.id]) { return .waiting(kept) }
            var said = NoteSaid(note: note.id, words: words(of: note), lines: saidOf[key].flatMap { $0.note == note.id ? $0.lines : nil } ?? [])
            if use.field == nil { said.lines = lines(of: note, isBlock: marker.line != nil) }
            saidOf[key] = said
            if use.field == nil { return said.lines.isEmpty ? .nothing(PullWords.named(noteNames[use.note] ?? use.name)) : .lines(said.lines) }
        }
        guard let answer = formulas.answer(of: page.id, slot) else { return .waiting(kept) }
        let shownFor = formulas.key(of: AnyShapeRecord(page))
        switch answer.outcome {
        case .problem(let problem):
            if problem.kind == .waits { return .waiting(kept) }
            return .mistake(formulas.shown(problem, of: formula, for: shownFor).message, last: kept)
        case .value(let value):
            if isLooking(Self.shapes(in: value)) { return .waiting(kept) }
            if let loop = loop(from: Self.shapes(in: value), to: page.id) { return .mistake(loop, last: kept) }
            let lines = lines(of: value, marker, on: page, formula: formula)
            if use != nil { saidOf[key]?.lines = lines }
            guard lines.isEmpty else { return .lines(lines) }
            return .nothing(use.map { PullWords.named("\(noteNames[$0.note] ?? $0.name).\($0.field ?? "")") } ?? Self.nothing(formulas.worded(formula, for: shownFor).text))
        }
    }

    /// A note that's gone: its last words stay, those the page has of it and never another note's.
    private func gone(_ use: NoteUse, _ marker: PullMarker, on page: ShapeRecord<SkillFile>) -> PullAnswer {
        let last = last(use, marker.id, on: page), first = last.lines.first?.text ?? ""
        if noteNames[use.note] == nil { noteNames[use.note] = last.name }
        return .mistake(last.deleted ? PullStyle.deleted(last.name, last: first) : PullStyle.notHere(last.name, last: first), last: last.lines)
    }

    /// What a pull of a note that's gone is known to have said, the newest of it: what was seen while the note was there, then what its page was
    /// given as it was deleted, then the lines kept since the page was copied, then what the copy brought. A page that can't be written is given
    /// nothing, so what it has of its own may be the oldest.
    private func last(_ use: NoteUse, _ pull: String, on page: ShapeRecord<SkillFile>) -> LastPull {
        let own = page.lastSaid(pull, of: use.note)
        var last = own ?? LastPull(id: pull, note: use.note, deleted: true)
        if let name = noteNames[use.note] ?? (last.name.isEmpty ? use.name : nil) { last.name = name }
        if wereHere.contains(use.note) { last.deleted = true }
        if let seen = saidOf[PullKey(page: page.id, pull: pull)], seen.note == use.note {
            (last.words, last.lines) = (seen.words, seen.lines)
        } else if own?.deleted != true, let kept = editor.file[PulledLinesProperty.self][pull, on: page.id], kept != last.lines {
            // Lines kept under this marker that another card still has are the card's this pull named before.
            let lines = kept.filter { line in line.source == use.note || line.source.map { editor.file.record($0) == nil } == true }
            guard !lines.isEmpty || kept.isEmpty else { return last }
            last.lines = lines
            if use.field == nil { last.words = lines.map(\.text).joined(separator: "\n") }
        }
        return last
    }

    /// The note's own words of a pull whose note is gone, as they were last.
    func lastWords(of pull: String, on page: ShapeID) -> String? {
        guard let record = editor.file.record(page)?.typed(as: SkillFile.self), let use = editor.noteUse(record.pullFormula(pull)) else { return nil }
        return last(use, pull, on: record).words
    }

    /// A card's own words, a line each as it has them, however a page shows them.
    private func words(of note: AnyShapeRecord) -> String { lines(of: note, isBlock: true).map(\.text).joined(separator: "\n") }

    // MARK: Last words

    /// In the step that deleted a note, each page that used it takes what it said.
    private func keepLastWords() {
        guard editor.canTransact else { return }
        let board = editor.undoHistory.openBoard ?? editor.board
        var writes: [(page: ShapeID, said: [String: LastPull?])] = []
        for id in pages.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            // A step on a board that isn't shown writes nothing on the one that is.
            guard let page = editor.file.record(id)?.typed(as: SkillFile.self), !editor.isReadOnly(inFile: id),
                  board == editor.board || editor.file.board(containing: id) != editor.board else { continue }
            var said: [String: LastPull?] = [:]
            for marker in page.pullMarkers {
                guard let use = editor.noteUse(page.pullFormula(marker.id)), editor.file.record(use.note) == nil,
                      let seen = saidOf[PullKey(page: id, pull: marker.id)], seen.note == use.note else { continue }
                let last = LastPull(id: marker.id, note: use.note, name: noteNames[use.note] ?? use.name, words: seen.words, lines: seen.lines, deleted: true)
                if page.lastSaid(marker.id, of: use.note) != last { said[marker.id] = last }
            }
            if !said.isEmpty { writes.append((id, said)) }
        }
        guard !writes.isEmpty else { return }
        editor.transact(on: board) { transaction in for write in writes { transaction.keep(write.said, on: write.page) } }
    }

    /// A page as a copy of it is made: with what each of its pulls says, as the copy may land where nothing else can say it.
    func copied(_ record: AnyShapeRecord) -> AnyShapeRecord {
        guard let page = record.typed(as: SkillFile.self) else { return record }
        var said: [LastPull] = []
        for marker in page.pullMarkers {
            let now = editor.promptBoard?.answer(to: marker.id, on: page.id)?.lines ?? []
            if let use = editor.noteUse(page.pullFormula(marker.id)) {
                let seen = saidOf[PullKey(page: page.id, pull: marker.id)].flatMap { $0.note == use.note ? $0 : nil }
                if let note = editor.file.record(use.note), !note.isOpaque {
                    said.append(LastPull(id: marker.id, note: note.id, name: editor.noteName(note) ?? use.name, words: words(of: note),
                                         lines: use.field == nil ? lines(of: note, isBlock: marker.line != nil) : seen?.lines ?? now))
                } else if seen != nil || page.lastSaid(marker.id, of: use.note) != nil {
                    said.append(last(use, marker.id, on: page))
                }
            } else if !now.isEmpty {
                said.append(LastPull(id: marker.id, lines: now))
            }
        }
        var copy = record
        copy[LastWordsProperty.self] = said.isEmpty ? nil : LastWords(pulls: said)
        return copy
    }

    /// Whether a reference among what's said is still looking: it says nothing yet, so the lines there are stand till its answer is in.
    private func isLooking(_ cards: [ShapeID]) -> Bool {
        guard let pending = editor.topology?.pendingStandIns, !pending.isEmpty else { return false }
        return !shapes(saidIn: cards).isDisjoint(with: pending)
    }

    /// Whether the cards an answer's lines name are those of the formula's value now, and not the last ones standing in until they're read off.
    private func isAttributed(_ key: PullKey) -> Bool {
        guard let value = editor.formulas?.answer(of: key.page, PullMarker.slot(key.pull))?.value else { return false }
        if Self.items(of: value).allSatisfy({ if case .shape = $0 { true } else { false } }) { return true }
        return attributed[key]?.value == value
    }

    private static func shapes(in value: FormulaValue) -> [ShapeID] {
        switch value {
        case .shape(let id): [id]
        case .list(let values): values.flatMap(shapes)
        default: []
        }
    }

    /// Cards, those in them however deep, and what the words of any of them mention.
    private func shapes(saidIn cards: [ShapeID]) -> Set<ShapeID> {
        let file = editor.file
        var said: Set<ShapeID> = [], next = cards
        while let id = next.popLast() {
            guard said.insert(id).inserted, let record = file.record(id) else { continue }
            next += contents(of: record) + stoodFor(id)
            said.formUnion(editor.registry.words(of: record)?.mentioned ?? [])
        }
        return said
    }

    private func contents(of record: AnyShapeRecord) -> [ShapeID] {
        guard editor.registry.isContainer(record), let board = editor.file.board(containing: record.id) else { return [] }
        return editor.file[board].contents(of: record.id, containingKinds: editor.registry.containingKinds)
    }

    /// What a reference's words come from: what it names, there or not, and what it stands for.
    private func stoodFor(_ card: ShapeID) -> [ShapeID] {
        editor.standing(of: card).map { $0.stood + [$0.named].compactMap { $0 } } ?? []
    }

    /// What a value has that isn't blank: a line each.
    static func items(of value: FormulaValue) -> [FormulaValue] {
        switch value {
        case .blank: []
        case .list(let values): values.flatMap(items)
        default: value.isBlank ? [] : [value]
        }
    }

    /// A note named alone is its words, and its values where it has none; a frame is each of its notes', a list item each on a line.
    private func lines(of note: AnyShapeRecord, isBlock: Bool) -> [PulledLine] {
        let isFrame = editor.registry.isContainer(note)
        let held = isFrame ? contents(of: note).compactMap(editor.file.record).sorted { a, b in
            let a = a.box ?? .zero, b = b.box ?? .zero
            return (a.minY, a.minX) < (b.minY, b.minX)
        }.map(\.id) : [note.id]
        return held.compactMap { id in
            guard case .success(let words) = editor.cardWords(of: id), let said = Self.line(words.typed.isEmpty ? words.text : words.typed, isBlock) else { return nil }
            return PulledLine(isFrame && isBlock ? "- " + said.replacingOccurrences(of: "\n", with: "\n  ") : said, from: id)
        }
    }

    /// A value's lines: several notes in a block come each under its title, in a sentence as their titles; anything else as it reads, one in a
    /// list of them.
    private func lines(of value: FormulaValue, _ marker: PullMarker, on page: ShapeRecord<SkillFile>, formula: FormulaText) -> [PulledLine] {
        let items = Self.items(of: value), isBlock = marker.line != nil
        // One name asked for in a formula is that note, as `{{name}}` is.
        if case .shape(let id) = value, let note = editor.file.record(id), editor.isNamable(note) { return lines(of: note, isBlock: isBlock) }
        let field = NoteUse(formula)?.note
        // One found by what looks for any number is a list still: it's the same as the next is found. A quoted name is the one shape's.
        let isList = if case .list = value { true } else { formula.text.hasPrefix("{") && !formula.text.hasPrefix("{\"") }
        // A field of a named note came from that note, with no need to ask how the formula was worked out.
        let from = field == nil ? from(value, items, PullKey(page: page.id, pull: marker.id), formula: formula) : []
        return items.enumerated().compactMap { index, item in
            if case .shape(let id) = item {
                guard case .success(let words) = editor.cardWords(of: id) else { return nil }
                let said = isBlock ? words.pulled : words.title.isEmpty ? String(words.text.prefix { !$0.isNewline }) : words.title
                return Self.line(said, isBlock).map { PulledLine($0, from: id) }
            }
            guard let said = Self.line(item.shown(today: nil, grouped: false, title: { [editor] id in try? editor.cardWords(of: id).get().title }), isBlock) else { return nil }
            return PulledLine(isBlock && isList ? "- \(said)" : said, from: field ?? (index < from.count ? from[index] : nil))
        }
    }

    /// Words as they stand in a page: with no empty lines after them, and in a sentence on one line. Nil for none.
    private static func line(_ words: String, _ isBlock: Bool) -> String? {
        let said = isBlock ? String(words.reversed().drop(while: \.isNewline).reversed()) : words.split(whereSeparator: \.isNewline).joined(separator: " ")
        return said.isEmpty ? nil : said
    }

    /// The note each value was read off, as the formula's working says; none until it has been worked out.
    private func from(_ value: FormulaValue, _ items: [FormulaValue], _ key: PullKey, formula: FormulaText) -> [ShapeID?] {
        if let known = attributed[key], known.value == value, known.formula == formula, known.asked >= changedAt[key.page] ?? 0 { return known.from }
        guard !items.allSatisfy({ if case .shape = $0 { true } else { false } }) else { return [] }
        if attributing.insert(key).inserted {
            let asked = changes, ask = FormulaAsk(formula, filling: PullMarker.slot(key.pull), on: key.page, allowsSeveral: true)
            Task { @MainActor [weak self] in
                let evaluation = await self?.editor.formulas?.workings([ask])?.first
                guard let self else { return }
                attributing.remove(key)
                guard pages.contains(key.page) else { return }
                // Two of one value are two notes', in the order they were read.
                var unused: [FormulaValue: [ShapeID]] = [:]
                for item in evaluation?.working?.reads.flatMap({ $0.items.reversed() }) ?? [] {
                    if let shape = item.shape { unused[item.value, default: []].append(shape) }
                }
                attributed[key] = (value, formula, asked, items.map { unused[$0]?.popLast() })
                stale.insert(key.page)
                editor.onceSettled { [weak self] in self?.refresh() }
            }
        }
        // Meanwhile what they came from before, so a line's light doesn't blink.
        return attributed[key]?.from ?? editor.file[PulledLinesProperty.self][key.pull, on: key.page]?.map(\.source) ?? []
    }

    /// Why lines from these can't be: a page that would pull itself, however far round.
    private func loop(from cards: [ShapeID], to page: ShapeID) -> String? {
        for source in cards {
            if source == page { return "This pulls from its own page" }
            if shapes(from: [source]).contains(page) { return "\((try? editor.cardWords(of: source).get().title) ?? "That") pulls from this page" }
        }
        return nil
    }

    /// These, what's in them, and what the lines of each page among them come from, all the way back.
    private func shapes(from shapes: Set<ShapeID>) -> Set<ShapeID> {
        var found: Set<ShapeID> = [], next = Array(shapes)
        while let id = next.popLast() {
            guard found.insert(id).inserted else { continue }
            next += sources[id] ?? []
            if let record = editor.file.record(id) { next += contents(of: record) + stoodFor(id) }
        }
        return found
    }

    private static let typed = try! NSRegularExpression(pattern: #"\{:is-a\("([^"\\]+)"\)\}(?:\[(?!not )([\w -]+)\])?(?!\[)"#)

    /// What a formula found none of, as it's called: `no liked commits`.
    static func nothing(_ formula: String) -> String {
        let words = formula as NSString
        guard let match = typed.firstMatch(in: formula, range: NSRange(location: 0, length: words.length)) else { return "nothing found" }
        let types = DeleteSteps.plural(words.substring(with: match.range(at: 1)).lowercased())
        guard match.range(at: 2).location != NSNotFound else { return "no \(types)" }
        return "no \(FormulaText.words(ofKey: words.substring(with: match.range(at: 2)))) \(types)"
    }

    // MARK: Keeping

    /// The lines are kept once answers rest, so the folder and another Mac have them: no step of undo, and not as they're typed.
    private func keepSoon() {
        guard !isKeeping, !isRehearsal, editor.scheduler.firesTimers else { return }
        isKeeping = true
        _ = editor.scheduler.schedule(after: .milliseconds(500)) { [weak self] in self?.keep() }
    }

    private func keep() {
        isKeeping = false
        // A held key's repeats are one step: this waits for its end.
        guard isSettled, editor.canTransact, !editor.undoHistory.isKeyHolding, let board = editor.promptBoard else { return keepSoon() }
        let kept = editor.file[PulledLinesProperty.self]
        var writes: [ShapeID: [String: [PulledLine]]] = [:]
        for page in unkept {
            let record = editor.file.record(page)?.typed(as: SkillFile.self)
            // One with no formula says the lines that are kept: they're nobody's here to keep again.
            for marker in record?.pullMarkers ?? [] where record?.pullFormula(marker.id) != nil {
                let lines: [PulledLine]
                switch board.answer(to: marker.id, on: page) {
                case .lines(let found): lines = found
                case .nothing: lines = []
                // A note that's gone keeps its last words here too, for the folder and what's sent.
                case .mistake(_, let last) where editor.noteUse(record?.pullFormula(marker.id)).map({ editor.file.record($0.note) == nil }) == true: lines = last
                default: continue
                }
                if kept[marker.id, on: page] != lines, !(lines.isEmpty && kept[marker.id, on: page] == nil) { writes[page, default: [:]][marker.id] = lines }
            }
        }
        unkept = []
        if !writes.isEmpty { editor.keepByItself { transaction in for (page, lines) in writes { transaction.keep(lines, of: page) } } }
        makeRoom()
    }

    /// Lines that came of themselves make room as typed ones do, on the board shown, in the step that brought them: the typing's own, while its
    /// words are what brought them. Brought by an undo or a redo they came back to the board as it was, with their room.
    private func makeRoom() {
        let grown = stood.filter { page, was in (editor.shapeContext.frame(of: page)?.height ?? 0) > was }
        guard !grown.isEmpty else { return stood = [:] }
        let isMade = editor.undoHistory.joiningNewest {
            editor.byItself {
                editor.transact { transaction in
                    for (page, height) in grown {
                        guard let frame = editor.shapeContext.frame(of: page) else { continue }
                        transaction.restedAs(CGRect(origin: frame.origin, size: CGSize(width: frame.width, height: height)), for: page)
                    }
                }
            }
        }
        if isMade { stood = [:] }
    }
}

extension PullService: EditorService {
    func rehearsalDidBegin(from _: CanvasEditor, in _: CanvasEditor) { isRehearsal = true }

    func documentDidChange(_ changes: ChangeSet, in _: CanvasEditor) {
        let file = editor.file
        // A prompt says its kept answer, and a page its kept lines.
        if changes.fileValues.contains(PromptAnswersProperty.key) || changes.fileValues.contains(PulledLinesProperty.key) {
            stale.formUnion(pages.filter { (sources[$0] ?? []).contains { file.record($0).map { $0.kind == PromptCard.kind || $0.kind == SkillFile.kind } == true } })
        }
        // A step put back brings what its pages kept with it.
        if !changes.removed.isEmpty || !changes.boardsRemoved.isEmpty, !changes.restoredStep, !isRehearsal {
            editor.undoHistory.finishing("prompts.lastWords") { [weak self] in self?.keepLastWords() }
        }
        let ids = changes.shapeIDs.union(changes.elsewhere)
        guard !ids.isEmpty else { return }
        // A chip says its page's name, and lists pages in their order.
        if let board = editor.promptBoard { board.usesDidChange(ids.subtracting(changes.moved).reduce(into: []) { $0.formUnion(board.notes(usedBy: $1)) }) }
        var touched = ids
        // What holds a changed shape says other words too, to the pages there are.
        for id in pages.isEmpty ? [] : ids {
            var next = file.record(id)?.container
            while let container = next, touched.insert(container).inserted { next = file.record(container)?.container }
        }
        // A shape only moved is no more and no less a page with pulls than it was.
        for id in ids where !changes.moved.contains(id) || pages.contains(id) {
            guard let page = file.record(id)?.typed(as: SkillFile.self) else {
                if pages.remove(id) != nil { forget(id) }
                continue
            }
            if !page.pullMarkers.isEmpty || !AnyShapeRecord(page).pullSlots.isEmpty {
                pages.insert(id)
                stale.insert(id)
                if !isRehearsal { tidy(page) }
            } else if pages.remove(id) != nil {
                forget(id)
            }
        }
        let reached = pages(from: touched)
        stale.formUnion(reached)
        guard !ids.isSubset(of: changes.moved) else { return }
        self.changes += 1
        for page in reached { changedAt[page] = self.changes }
    }

    func documentDidSettle(_ changes: ChangeSet, in _: CanvasEditor) {
        if changes.restoredStep { stood = [:] }
        refresh()
    }

    /// Room that waited for the typing.
    func editingDidEnd(_: ShapeID, in _: CanvasEditor) { if !stood.isEmpty { keepSoon() } }

    func boardDidSettle(_ change: BoardChange, in _: CanvasEditor) {
        guard change.isFileReplaced else { return }
        for page in pages { forget(page) }
        pages = []
        readFile()
    }
}
