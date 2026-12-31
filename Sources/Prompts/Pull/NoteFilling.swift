import AppKit
import Canvas
import Formulas
import FullPage
import Mentions
import Selection
import Titles

// How a note's words get into a page: picked, typed by name, made new, swapped for another's, and a blank that fills once its name
// is a note's.

extension PullEntry {
    /// The note's words in the place of `range`.
    func use(_ note: ShapeID, named name: String, field: String? = nil, over range: NSRange, in textView: PageTextView) {
        insert(NoteUse.formula(note, named: name, field: field), over: range, in: textView, step: NoteAiming.useNote)
    }

    /// A row of the list at a `{{`, where the braces were typed.
    func picked(_ row: NoteChoices.Row, over range: NSRange, in textView: PageTextView) {
        switch row {
        case .note(let note, let name): use(note, named: name, over: range, in: textView)
        case .field(let note, let name, let field): use(note, named: name, field: field, over: range, in: textView)
        case .new(let name):
            let page = textView.page
            guard let board = editor.file.board(containing: page) else { return }
            var made: ShapeID?
            editor.undoHistory.group(NoteAiming.useNote) {
                editor.transact(on: board) { made = putNote(named: name, saying: "", for: page, in: &$0) }
                if let made { use(made, named: name, over: range, in: textView) }
            }
            if let made { write(made) }
        case .again, .keep: break
        }
    }

    /// A `}}` typed after a note's name, or a note and its field: its words, where one note is meant. With none, or two as near, it
    /// stays a blank.
    func typedName(_ textView: PageTextView, end: Int) {
        guard editor.isOn(kit) else { return }
        let words = textView.string as NSString, from = max(0, end - NamedNote.longest - 4)
        let open = words.range(of: "{{", options: .backwards, range: NSRange(location: from, length: end - from))
        guard open.location != NSNotFound, end - 4 >= open.location else { return }
        let name = words.substring(with: NSRange(location: open.location + 2, length: end - 4 - open.location))
        guard !name.contains(where: { $0.isNewline || "{}\u{FFFC}".contains($0) }),
              let found = NoteChoices(editor, from: textView.page).resolve(name) else { return }
        textView.list = nil
        use(found.note.id, named: found.note.name, field: found.field, over: NSRange(location: open.location, length: end - open.location), in: textView)
    }

    // MARK: Another in its place

    /// A row of a use's name field. A note takes the old one's place in every use of it in the skill, each keeping its field; a
    /// field is this use's alone.
    func swap(_ pull: String, of page: ShapeID, to row: NoteChoices.Row) {
        guard let board = editor.file.board(containing: page), let old = use(pull, of: page) else { return }
        switch row {
        case .note(let note, let name):
            if note == old.note {
                guard old.field != nil else { return }
                set(NoteUse.formula(note, named: name), of: [pull], on: page, board: board)
            } else {
                editor.transact(on: board, NoteAiming.swapNote) { replace(old.note, with: note, named: name, from: page, in: &$0) }
            }
        case .field(let note, let name, let field):
            guard note != old.note || field != old.field else { return }
            set(NoteUse.formula(note, named: name, field: field), of: [pull], on: page, board: board)
        case .new(let name): swapNew(name, saying: "", for: old.note, from: page, on: board)
        case .again(let name):
            // The note's own words, not the lines as this place shows them. A use of a field keeps its last value.
            swapNew(name, saying: editor.service(PullService.self)?.lastWords(of: pull, on: page) ?? "", for: old.note, from: page, on: board, wordsOnly: true)
        case .keep: editor.keepPullAsText(pull, of: page)
        }
    }

    /// What a note was last called, which is all there is of one that's gone.
    func noteName(of use: NoteUse) -> String { editor.service(PullService.self)?.noteNames[use.note] ?? use.name }

    /// The note a pull is the words of, if it's one's.
    func use(_ pull: String, of page: ShapeID) -> NoteUse? {
        editor.noteUse(editor.shape(inFile: page)?.typed(as: SkillFile.self)?.pullFormula(pull))
    }

    private func set(_ formula: FormulaText, of pulls: [String], on page: ShapeID, board: BoardID) {
        editor.transact(on: board, NoteAiming.swapNote) { transaction in
            for pull in pulls { transaction.setPullFormula(kept(formula, on: page), pull, of: page) }
        }
    }

    private func swapNew(_ name: String, saying words: String, for old: ShapeID, from page: ShapeID, on board: BoardID, wordsOnly: Bool = false) {
        var made: ShapeID?
        editor.transact(on: board, NoteAiming.swapNote) { transaction in
            made = putNote(named: name, saying: words, for: page, in: &transaction)
            if let made { replace(old, with: made, named: name, from: page, wordsOnly: wordsOnly, in: &transaction) }
        }
        if let made, words.isEmpty { write(made) }
    }

    /// The pages a swap or a filled blank reaches: its skill's, or the page alone.
    func skillPages(of page: ShapeID, on document: CanvasDocument) -> [ShapeID] {
        document[page]?.container.flatMap { SkillContents(of: $0, on: document) }?.files.map(\.id) ?? [page]
    }

    /// Where pages say a note's words.
    func uses(of note: ShapeID, among pages: [ShapeID], in document: CanvasDocument) -> [(page: ShapeID, marker: PullMarker, use: NoteUse)] {
        pages.flatMap { id in
            let file = document[id]?.typed(as: SkillFile.self)
            return (file?.pullMarkers ?? []).compactMap { marker in
                file?.pullFormula(marker.id).flatMap(NoteUse.init).flatMap { $0.note == note ? (id, marker, $0) : nil }
            }
        }
    }

    func replace(_ old: ShapeID, with note: ShapeID, named name: String, from page: ShapeID, wordsOnly: Bool = false, in transaction: inout Transaction) {
        for found in uses(of: old, among: skillPages(of: page, on: transaction.document), in: transaction.document)
        where !editor.isReadOnly(inFile: found.page) && !(wordsOnly && found.use.field != nil) {
            transaction.setPullFormula(kept(NoteUse.formula(note, named: name, field: found.use.field), on: found.page), found.marker.id, of: found.page)
        }
    }

    // MARK: A new note

    /// A note by this name in the page's skill, where there's room.
    private func putNote(named name: String, saying words: String, for page: ShapeID, in transaction: inout Transaction) -> ShapeID? {
        let registry = editor.registry
        guard let skill = transaction.document[page]?.container, let size = registry.newTextCardKind.flatMap({ registry.placement(for: $0)?.size }),
              let frame = transaction.freeSpot(for: size, in: skill),
              var note = registry.newTextCard(MentionText(plain: words), in: frame) else { return nil }
        note[TitleProperty.self] = TitleProperty.folded(name)
        transaction.insert(note)
        transaction.setContainer(note.id, to: skill)
        guard transaction.document[note.id]?.container == skill else { return nil }
        transaction.grow(skill, toHold: frame, inset: SkillSpace.inset)
        return note.id
    }

    /// The new note, ready to type in: a turn later, as the page being typed in is left first.
    private func write(_ note: ShapeID) {
        _ = editor.scheduler.schedule(after: .zero) { [weak editor] in
            guard let editor, editor.shape(inFile: note) != nil else { return }
            editor.service(PageHooks.self)?.leave {
                editor.selection = note
                editor.revealIfOffscreen([note])
            }
            editor.beginEditing(note)
        }
    }

    // MARK: Blanks

    /// The titles of what a page can name, as they are now.
    func readTitles() {
        titles = [:]
        for board in [BoardID.root] + editor.file.showableBoards(boardOwningKinds: editor.registry.boardOwningKinds).filter({ $0 != .root }) {
            for record in editor.file[board].shapes where editor.isNamable(record) { titles[record.id] = TitleProperty.folded(record[TitleProperty.self]) }
        }
    }

    /// What a commit named, and the pages an agent wrote, whose blanks fill.
    func followNames(_ changes: ChangeSet) {
        guard !changes.replacedDocument else { return readTitles() }
        // One gone from this board and still in the file was moved, and its name is no new one.
        for id in changes.removed where editor.file.record(id) == nil { titles[id] = nil }
        var named: [ShapeID] = [], written: [ShapeID] = []
        for id in changes.edited.union(changes.elsewhere) {
            guard let record = editor.file.record(id) else { continue }
            if record.kind == SkillFile.kind || record.kind == PromptCard.kind {
                if changes.byAgent { written.append(id) }
                continue
            }
            guard editor.isNamable(record) else { continue }
            let title = TitleProperty.folded(record[TitleProperty.self]), was = titles.updateValue(title, forKey: id) ?? nil
            // Brought in as it was, by a paste, is not naming it.
            guard let title, title != was, changes.byAgent || !changes.added.contains(id), changes.byAgent || !isBrought(id, by: changes) else { continue }
            named.append(id)
        }
        guard !changes.restoredStep, editor.isOn(kit), !named.isEmpty || !written.isEmpty else { return }
        if changes.byAgent {
            // In the agent's own step, all of it at once: a step finishes once with each key.
            agentNamed.formUnion(named)
            agentWrote.formUnion(written)
            editor.undoHistory.finishing("prompts.fill") { [weak self] in
                guard let self else { return }
                let (named, written) = (agentNamed, agentWrote)
                (agentNamed, agentWrote) = ([], [])
                fill(named, written: written)
            }
            return
        }
        for note in named { fillSoon(note) }
    }

    private func isBrought(_ id: ShapeID, by changes: ChangeSet) -> Bool {
        !changes.boardsAdded.isEmpty && editor.file.board(containing: id).map(changes.boardsAdded.contains) == true
    }

    /// A name typed is a name once the typing rests, or is left.
    private func fillSoon(_ note: ShapeID) {
        naming[note]?.cancel()
        naming[note] = editor.scheduler.schedule(after: PullStyle.namingRest) { [weak self] in
            guard let self, editor.editingShapeID != note else { return }
            naming[note] = nil
            fill([note])
        }
    }

    /// Leaving a note's name is the end of typing it.
    func finishNaming(_ note: ShapeID) {
        guard naming[note] != nil else { return }
        naming[note]?.cancel()
        naming[note] = editor.scheduler.schedule(after: .zero) { [weak self] in
            self?.naming[note] = nil
            self?.fill([note])
        }
    }

    /// Whether a page or a prompt is being typed in: nothing is put under the caret.
    private func isTypedIn(_ shape: ShapeID) -> Bool { editor.editingShapeID == shape || editor.service(PageHooks.self)?.isTypedIn(shape) == true }

    /// What waits for its typing to end fills once it has.
    private func fillLater(_ shape: ShapeID, with notes: Set<ShapeID>) {
        let isWaiting = !waiting.isEmpty
        waiting[shape, default: []].formUnion(notes)
        if !isWaiting { fillWaiting() }
    }

    private func fillWaiting() {
        _ = editor.scheduler.schedule(after: PullStyle.namingRest) { [weak self] in
            guard let self else { return }
            let due = waiting.filter { !self.isTypedIn($0.key) }
            for shape in due.keys { waiting[shape] = nil }
            fill(due.values.reduce(into: []) { $0.formUnion($1) }, among: Set(due.keys))
            if !waiting.isEmpty { fillWaiting() }
        }
    }

    /// Fills what the names of `notes` mean, on the pages and prompts of their boards (only those `among`, where given), and every blank
    /// of what an agent `written`. The file's names are read once for each place they're asked from, however many ask, and each board's
    /// fills are one step, called by the name.
    private func fill(_ notes: Set<ShapeID>, among: Set<ShapeID>? = nil, written: Set<ShapeID> = []) {
        let file = editor.file
        var named: [BoardID: [(note: ShapeID, name: String)]] = [:]
        for note in notes.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            guard let board = file.board(containing: note), let title = file.record(note).flatMap({ TitleProperty.folded($0[TitleProperty.self]) }) else { continue }
            named[board, default: []].append((note, title))
        }
        let boards = Set(named.keys).union(written.compactMap { file.board(containing: $0) })
        var read = NamesRead(editor: editor)
        for board in boards.sorted(by: { $0.description < $1.description }) {
            let here = named[board] ?? [], names = Set(here.map { NamedNote.key($0.name) }), only = Set(here.map(\.note))
            // Before any name is looked up: whether what's asked for could be one of these, all of it or what's before a dot, read as the look-up reads it.
            func isAsked(_ blank: String) -> Bool {
                names.contains(NamedNote.key(blank)) || blank.indices.contains { blank[$0] == "." && names.contains(NamedNote.key(String(blank[..<$0]))) }
            }
            var pages: [(id: ShapeID, found: [(range: Range<Int>, note: ShapeID, name: String, field: String?)])] = []
            var prompts: [(id: ShapeID, found: [(turn: PartID?, name: String, note: NamedNote)])] = []
            for shape in file[board].shapes where shape.kind == SkillFile.kind || shape.kind == PromptCard.kind {
                let isWritten = written.contains(shape.id)
                guard isWritten || !names.isEmpty && among?.contains(shape.id) != false, !editor.isReadOnly(inFile: shape.id) else { continue }
                if let page = shape.typed(as: SkillFile.self) {
                    guard page.props.isPage, page.props.text.contains("{{") else { continue }
                    let blanks = PageText(page.props.text).blanks.filter { isWritten || isAsked($0.name) }
                    guard !blanks.isEmpty else { continue }
                    if isTypedIn(shape.id) {
                        fillLater(shape.id, with: only)
                        continue
                    }
                    let found = blanks.compactMap { blank in
                        read.choices(for: shape).resolve(blank.name).flatMap { found in
                            isWritten || only.contains(found.note.id) ? (range: blank.range, note: found.note.id, name: found.note.name, field: found.field) : nil
                        }
                    }
                    if !found.isEmpty { pages.append((shape.id, found)) }
                } else if let card = shape.typed(as: PromptCard.self)?.props {
                    // A turn already asked stays as it was: the rows of what's being written, and of a turn being typed over.
                    let wanted = ([nil] + card.edits.map(\.id)).flatMap { turn -> [(turn: PartID?, name: String)] in
                        if turn == nil, card.text.isBlank { return [] }
                        guard let asked = card.asked(at: turn) else { return [] }
                        return asked.names.filter { name in (isWritten || isAsked(name)) && !asked.blanks.contains { $0.name == name } }.map { (turn, $0) }
                    }
                    guard !wanted.isEmpty else { continue }
                    if isTypedIn(shape.id) {
                        fillLater(shape.id, with: only)
                        continue
                    }
                    let found = wanted.compactMap { row in
                        read.note(called: row.name, from: shape).flatMap { note in isWritten || only.contains(note.id) ? (row.turn, row.name, note) : nil }
                    }
                    if !found.isEmpty { prompts.append((shape.id, found)) }
                }
            }
            guard !pages.isEmpty || !prompts.isEmpty else { continue }
            editor.transact(on: board, here.first.map { NoteAiming.fill($0.name) }) { transaction in
                for page in pages { put(page.found, on: page.id, in: &transaction) }
                for prompt in prompts {
                    transaction.update(prompt.id, as: PromptCard.self) { card in
                        for row in prompt.found { card.props.ask(at: row.turn) { $0.fill(row.name, with: row.note) } }
                    }
                }
            }
        }
    }

    /// The blanks of a page that ask for `name`, filled with a note let go on one.
    func fill(_ name: String, with note: ShapeID, named: String, on page: ShapeID, in transaction: inout Transaction) {
        guard let file = transaction.document[page]?.typed(as: SkillFile.self), file.props.isPage else { return }
        let field = NoteChoices(editor, from: page).resolve(name).flatMap { $0.note.id == note ? $0.field : nil }
        let asked = NamedNote.key(name), found = PageText(file.props.text).blanks.filter { NamedNote.key($0.name) == asked }
        guard !found.isEmpty else { return }
        put(found.map { (range: $0.range, note: note, name: named, field: field) }, on: page, in: &transaction)
    }

    /// Markers where blanks were, each with the formula of its note.
    private func put(_ found: [(range: Range<Int>, note: ShapeID, name: String, field: String?)], on page: ShapeID, in transaction: inout Transaction) {
        guard var text = transaction.document[page]?.typed(as: SkillFile.self)?.props.text as NSString? else { return }
        for blank in found.reversed() {
            var id = newID(on: page)
            while text.range(of: PullMarker.text(id)).location != NSNotFound { id = newID(on: page) }
            text = text.replacingCharacters(in: NSRange(location: blank.range.lowerBound, length: blank.range.count), with: PullMarker.text(id)) as NSString
            transaction.setPullFormula(kept(NoteUse.formula(blank.note, named: blank.name, field: blank.field), on: page), id, of: page)
        }
        transaction.update(page, as: SkillFile.self) { $0.props.text = text as String }
    }
}

/// The file's names as each place reads them, once a place: a skill's cards and a board's read them alike.
@MainActor
private struct NamesRead {
    private struct Place: Hashable {
        let board: BoardID?
        let container: ShapeID?
    }

    let editor: CanvasEditor
    private var read: [Place: NoteChoices] = [:]
    /// Those a prompt's blank can hold.
    private var held: [Place: [NamedNote]] = [:]

    init(editor: CanvasEditor) { self.editor = editor }

    mutating func choices(for shape: AnyShapeRecord) -> NoteChoices {
        let place = Place(board: editor.file.board(containing: shape.id), container: shape.container)
        if let known = read[place] { return known }
        let choices = NoteChoices(editor, from: shape.id)
        read[place] = choices
        return choices
    }

    /// The note `{{name}}` means in a prompt's words (`promptNote`).
    mutating func note(called name: String, from prompt: AnyShapeRecord) -> NamedNote? {
        let place = Place(board: editor.file.board(containing: prompt.id), container: prompt.container)
        let notes = held[place] ?? choices(for: prompt).notes.filter { editor.rowNotes($0.id) != nil }
        held[place] = notes
        let same = notes.called(name)
        return same.count == 1 ? same[0] : nil
    }
}
