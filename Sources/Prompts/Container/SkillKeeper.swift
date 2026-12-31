import Canvas
import Connections
import CoreGraphics
import Foundation
import Mentions
import Selection
import Titles

/// What keeps a skill a skill: its `SKILL.md`, its one name (the tab's, its folder's and the front matter's `name:`), the files that become
/// cards as they're taken out, and no skill joined to a prompt twice. On every board of the file, in the step of whatever was done.
@MainActor
public final class SkillKeeper {
    unowned let editor: CanvasEditor
    /// What the step open now left to be written in it.
    private var due = Due()
    /// Pages an agent has written over in the step under way, with a pull's words where its marker was: each as it was, and as it read.
    private var rewritten: [ShapeID: (text: String, said: WrittenPulls)] = [:]
    /// The skill whose token count is pressed open, until something else is selected.
    public internal(set) var openTokens: ShapeID?
    var weights: [ShapeID: SkillWeight] = [:]
    /// What the drag under way says, and where.
    var dragging: (words: String, at: CGPoint)?
    var skills = KindOnBoard(Skill.kind)
    var listed: [ListedSkill] = []
    /// The skills there are to open, being read.
    var listing: Task<Void, Never>?
    /// Whether the skills there are to open are being read.
    public var isListing: Bool { listing != nil }
    /// A skill is being put on the board from its folder: its name is its folder's, whatever else is on the board.
    var isOpening = false
    /// What the files hovering over a skill were last read as, so a drag's step reads nothing again.
    var hovered: (urls: [URL], skill: ShapeID, drag: Int, read: DroppedFiles)?

    private struct Due {
        /// What each page's front matter is to call its skill, and each skill's tab; nil for nothing.
        var names: [ShapeID: String?] = [:]
        var titles: [ShapeID: String?] = [:]
        /// Skills new here: a copy's name may be another's, and it's nobody's but the person's.
        var new: Set<ShapeID> = []
        /// Files taken out of one.
        var out: Set<ShapeID> = []
        /// The arrow each prompt was joined to a skill by, last.
        var tries: [ShapeID: ShapeID] = [:]
        var isAgents = true

        var isEmpty: Bool {
            names.isEmpty && titles.isEmpty && new.isEmpty && out.isEmpty && tries.isEmpty
        }
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.promptParts?.container = self
    }

    /// What the drag under way is told; nil with none, or nothing to say.
    public var saying: String? { editor.session == nil ? nil : dragging?.words }

    // MARK: Following what's done

    /// The skill a shape is directly in, on whichever board.
    func skill(holding record: AnyShapeRecord) -> ShapeID? {
        record.container.flatMap { editor.shape(inFile: $0)?.kind == Skill.kind ? $0 : nil }
    }

    private func note(_ id: ShapeID, _ changes: ChangeSet) {
        guard let record = editor.shape(inFile: id) else { return }
        let before = changes.before(id)
        if record.kind == Skill.kind {
            let title = record[TitleProperty.self]
            guard let before else {
                if !isOpening { due.new.insert(id) }
                return
            }
            let old = before[TitleProperty.self]
            guard old != title else { return }
            // Words with nothing in them a name can have leave the name it had.
            let name = title.flatMap { SkillName(near: $0)?.text ?? old }
            // Typed on from a space ("commit " on its way to "commit message"), what was due of the name so far isn't any more.
            if name == title { due.titles.removeValue(forKey: id) } else { due.titles[id] = .some(name) }
            if let main = SkillContents(of: id, in: editor.file)?.main { due.names[main.id] = .some(name) }
        } else if let page = record.typed(as: SkillFile.self) {
            let home = skill(holding: record)
            if let home, page.path?.isMain == true, let old = before?.typed(as: SkillFile.self), old.props.text != page.props.text,
               let name = FrontMatter(page.props.text)?.name, !name.isEmpty, name != FrontMatter(old.props.text)?.name,
               name != editor.shape(inFile: home)?[TitleProperty.self] {
                due.titles[home] = .some(name)
            }
            noteHome(id, changes)
        } else if record[ChannelProperty.self] == SkillTry.id, let ends = editor.registry.connectionEnds(of: record),
                  editor.shape(inFile: ends.to)?.kind == PromptCard.kind,
                  before?[ChannelProperty.self] != SkillTry.id || before.flatMap(editor.registry.connectionEnds(of:))?.to != ends.to {
            due.tries[ends.to] = id
        }
    }

    /// A file taken out of a skill.
    private func noteHome(_ id: ShapeID, _ changes: ChangeSet) {
        guard let record = editor.shape(inFile: id), record.kind == SkillFile.kind, skill(holding: record) == nil,
              changes.before(id).flatMap(skill(holding:)) != nil else { return }
        due.out.insert(id)
    }

    // MARK: Writing what follows

    private func tidy() {
        let due = due
        self.due = Due()
        guard !due.isEmpty, editor.canTransact else { return }
        let selected = editor.selectedShapeIDs
        var made: [ShapeID] = []
        editor.transact(on: editor.undoHistory.openBoard ?? editor.board, "Add File") { transaction in
            transaction.byAgent = due.isAgents
            for id in due.new { settle(id, byAgent: due.isAgents, in: &transaction) }
            for (id, name) in due.titles {
                let main = transaction.files(ofSkill: id)?.main
                let title = main.flatMap { main in name.flatMap { plain($0, on: main.id, of: id) } } ?? name
                transaction.update(inFile: id) { $0[TitleProperty.self] = title }
                if let main { write(name: title, in: main.id, &transaction) }
            }
            for (id, name) in due.names { write(name: name, in: id, &transaction) }
            for id in due.out {
                guard let note = transaction.turnIntoNote(inFile: id, by: editor.registry), selected.contains(id) else { continue }
                made.append(note)
            }
            // One skill is joined once: the arrow just drawn takes the place of one it had, through a pill or not.
            for (prompt, arrow) in due.tries {
                let again = editor.joinedSkills(of: prompt).first { $0.arrows.contains(arrow) }?.arrows.filter { $0 != arrow } ?? []
                if !again.isEmpty { transaction.delete(inFile: Set(again)) }
            }
        }
        made = made.filter { editor.document[$0] != nil }
        if !made.isEmpty { editor.selectedShapeIDs += made }
    }

    /// An agent reads a page with its pulls as their words, so that's how it writes one: the lines it left alone have their pulls again, and what
    /// it reworded is what it wrote.
    private func putBackPulls() {
        let rewritten = rewritten
        self.rewritten = [:]
        guard !rewritten.isEmpty, editor.canTransact else { return }
        editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
            transaction.byAgent = true
            for (id, was) in rewritten {
                guard let text = transaction.shape(inFile: id)?.typed(as: SkillFile.self)?.props.text else { continue }
                let back = PulledBack(text, known: was.said.text, spans: was.said.spans, page: was.text)
                transaction.update(inFile: id, as: SkillFile.self) { $0.props.text = back.page(typed: Set(back.changes.map(\.pull))).text }
            }
        }
    }

    /// A name with a pull in it as the pull's words are now: it's the folder's and the tab's too, so it's the skill's own from then on. Nothing
    /// in them a name can have leaves the name it had.
    private func plain(_ name: String, on page: ShapeID, of skill: ShapeID) -> String? {
        guard !PullMarker.all(in: name).isEmpty else { return name }
        let words = WrittenPulls(saying: name) { editor.promptBoard?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] }.text
        return SkillName(near: words)?.text ?? editor.shape(inFile: skill)?[TitleProperty.self]
    }

    /// Writes the name in a page's front matter, where it says another, or takes it out.
    private func write(name: String?, in page: ShapeID, _ transaction: inout Transaction) {
        guard let file = transaction.shape(inFile: page)?.typed(as: SkillFile.self), FrontMatter(file.props.text)?.name != name else { return }
        let text = FrontMatter.setting("name", to: name, in: file.props.text)
        transaction.update(inFile: page, as: SkillFile.self) { $0.props.text = text }
    }

    /// A skill new here: a copy of a plugin's is the person's own, one with another's name has the next number, and one an agent drew has the
    /// `SKILL.md` a person's is put down with.
    private func settle(_ id: ShapeID, byAgent: Bool, in transaction: inout Transaction) {
        guard let record = transaction.shape(inFile: id)?.typed(as: Skill.self), let board = transaction.board(containing: id) else { return }
        if record.props.origin != nil { transaction.update(inFile: id, as: Skill.self) { $0.props.origin = nil } }
        if let name = record[TitleProperty.self].flatMap({ SkillName(near: $0) }) {
            let others = Set(transaction.contents(of: board).shapes.compactMap { other in
                other.id != id && other.kind == Skill.kind ? other[TitleProperty.self].flatMap { SkillName($0) } : nil
            })
            let free = name.free(among: others).text
            transaction.update(inFile: id) { $0[TitleProperty.self] = free }
            if let main = transaction.files(ofSkill: id)?.main { write(name: free, in: main.id, &transaction) }
        }
        if byAgent, board == transaction.board { addMain(to: id, in: &transaction) }
    }

    // MARK: What's asked of it

    /// A new skill's `SKILL.md`, in the step that put the skill down, where nothing brought it one.
    private func addMain(to skill: ShapeID, in transaction: inout Transaction) {
        guard let box = transaction.document[skill]?.box, SkillContents(of: skill, on: transaction.document)?.files.isEmpty == true else { return }
        let name = transaction.document[skill]?[TitleProperty.self]
        var frame = CGRect(origin: CGPoint(x: box.minX + SkillSpace.inset, y: box.minY + SkillSpace.top), size: SkillStyle.fileSize)
        frame.size.width = max(frame.width, box.width - SkillSpace.inset * 2)
        transaction.addFile(SkillFile(frame: frame, text: name.map { FrontMatter.setting("name", to: $0, in: "") } ?? ""), at: .main, to: skill)
    }

    /// A new file in a skill, its name ready to type.
    func newFile(in skill: ShapeID) {
        var added: ShapeID?
        editor.undoHistory.group(SkillWords.newFile) {
            editor.transact { transaction in
                guard let spot = transaction.freeSpot(for: SkillStyle.fileSize, in: skill) else { return }
                added = transaction.addFile(SkillFile(frame: spot, text: ""), at: nil, to: skill)
            }
        }
        guard let added else { return }
        editor.selection = added
        editor.beginEditing(added)
    }

    /// On from the name: the description of `SKILL.md`, ready to type.
    func describe(_ skill: ShapeID) {
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in
            guard let self, let main = SkillContents(of: skill, on: editor.document)?.main else { return }
            editor.selection = main.id
            editor.service(PageHooks.self)?.edit(main.id, at: .description)
        }
    }

    /// Words on the board about what's being done to a skill, for a while.
    func say(_ words: String, at point: CGPoint, for time: Duration) {
        editor.cardNotes?.say(words, at: .pointer(point))
        editor.announce(words)
        _ = editor.scheduler.schedule(after: time) { [weak self] in
            // Another's words since are its own to take back.
            if let notes = self?.editor.cardNotes, notes.caption?.words == words { notes.say(nil, at: .pointer(point)) }
        }
    }
}

extension SkillKeeper: EditorService {
    public func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        skills.follow(changes, in: editor)
        forgetWeights(changes)
        guard changes.byAgent, !changes.restoredStep, !changes.replacedDocument else { return }
        for id in changes.edited.union(changes.elsewhere) {
            guard let old = changes.before(id)?.typed(as: SkillFile.self)?.props.text, let new = editor.shape(inFile: id)?.typed(as: SkillFile.self)?.props.text,
                  old != new, !Set(PullMarker.all(in: old).map(\.id)).isSubset(of: PullMarker.all(in: new).map(\.id)) else { continue }
            rewritten[id] = (rewritten[id]?.text ?? old, rewritten[id]?.said ?? editor.shownPulls.written(old, of: id))
        }
        // Asked now, not once every service has the change, so it's done before the pulls that went are forgotten (`PullService`, after this one).
        if !rewritten.isEmpty, !editor.undoHistory.finishing("prompt.pulls.agent", { [weak self] in self?.putBackPulls() }) { rewritten = [:] }
    }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.restoredStep, !changes.replacedDocument else { return due = Due() }
        for id in changes.edited.union(changes.elsewhere) { note(id, changes) }
        // A move changes what a card is in, and nothing of what it says.
        for id in changes.moved { noteHome(id, changes) }
        guard !due.isEmpty else { return }
        due.isAgents = due.isAgents && changes.byAgent
        if !editor.undoHistory.finishing("prompt.skill", { [weak self] in self?.tidy() }) { due = Due() }
    }

    public func didPlace(_ ids: [ShapeID], in editor: CanvasEditor) {
        for id in ids {
            guard let record = editor.document[id] else { continue }
            if record.kind == Skill.kind {
                editor.transact { addMain(to: id, in: &$0) }
            } else if record.kind == PromptCard.kind, let neighbor = editor.placingBeside.first, editor.document[neighbor]?.kind == PromptCard.kind {
                // Another prompt beside one tries what that one does, whether a key or the menu bar asked. Those of its board: one reached
                // through a pill is joined by the same pill.
                let ends = editor.joinedSkills(of: neighbor).map(\.end)
                guard !ends.isEmpty, let first = editor.shapeContext.bounds(of: [neighbor]), let offered = editor.shapeContext.bounds(of: [id]) else { continue }
                let spot = PromptPlacing(editor: editor, ends: ends, moving: id).place(offered, beside: first)
                editor.transact { transaction in
                    if spot != offered {
                        transaction.update(id) { $0.box?.origin = spot.origin }
                        _ = transaction.settle([id])
                    }
                    ends.forEach { _ = transaction.join(id, toEnd: $0, by: editor.registry) }
                }
                if spot != offered { editor.revealIfOffscreen([id], keeping: [neighbor]) }
            } else if record.kind == SkillFile.kind, let neighbor = editor.placingBeside.first, let home = editor.document[neighbor].flatMap(skill(holding:)) {
                editor.transact { transaction in
                    guard let spot = transaction.freeSpot(for: record.box?.size ?? SkillStyle.fileSize, in: home, beside: neighbor) else { return }
                    transaction.update(id) { $0.box = spot }
                    transaction.setContainer(id, to: home)
                    transaction.grow(home, toHoldCard: spot)
                }
            }
        }
    }

    public func didRefuseChanges(to ids: Set<ShapeID>, in editor: CanvasEditor) {
        guard let main = ids.lazy.compactMap({ editor.document[$0]?.typed(as: SkillFile.self) }).first(where: { $0.path?.isMain == true }) else { return }
        say(SkillWords.needsMain, at: CGPoint(x: main.props.frame.minX, y: main.props.frame.maxY), for: .seconds(2))
    }

    public func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        skills.forget()
        openTokens = nil
        dragging = nil
        weights = [:]
    }

    public func boardWasPressed(in editor: CanvasEditor) { dragging = nil }

    public func cancelWasPressed(in editor: CanvasEditor) -> Bool {
        guard openTokens != nil, editor.session == nil, editor.editingShapeID == nil else { return false }
        openTokens = nil
        editor.setNeedsDisplay()
        return true
    }
}

extension SkillKeeper: SkillKeeping {
    public func editName(of skill: ShapeID) {
        guard let board = editor.file.board(containing: skill) else { return }
        if editor.board != board { editor.goTo([skill]) }
        editor.selection = skill
        editor.beginEditing(skill)
    }
}

// What a step does to a skill on a board it only reached (a card moved onto it), which its own transaction writes from where it is.
private extension Transaction {
    func shape(inFile id: ShapeID) -> AnyShapeRecord? { board(containing: id).flatMap { contents(of: $0)[id] } }

    func files(ofSkill id: ShapeID) -> SkillContents? { board(containing: id).flatMap { SkillContents(of: id, on: contents(of: $0)) } }

    /// Nil for what isn't a page, which stays the card it is.
    mutating func turnIntoNote(inFile file: ShapeID, by registry: Registry) -> ShapeID? {
        guard let there = board(containing: file), let page = shape(inFile: file)?.typed(as: SkillFile.self), page.props.isPage else { return nil }
        let words = PulledLines(fileValue(PulledLinesProperty.self)).writtenOut(page.props.text, of: file)
        guard var note = registry.newTextCard(MentionText(plain: SourceLines.ended(words, by: "\n")), in: page.props.frame) else { return nil }
        note[TitleProperty.self] = page.path?.stem
        delete([file], on: there)
        guard shape(inFile: file) == nil else { return nil }
        insert(note, on: there)
        return note.id
    }
}

extension CanvasEditor {
    var skillKeeper: SkillKeeper? { service(SkillKeeper.self) }
}

@MainActor
enum SkillWords {
    static let takesOnly = "A skill takes only files and notes"
    static let needsMain = "A skill needs its SKILL.md"
    static let tryIt = "Try It"
    static let fromPlugin = "From a plugin"
    static let copy = "Make a Copy"
    static let newSkill = "New Skill"
    static let newFile = "New File"
    static let openFolder = "Open Folder…"
    static let untitledFile = "Untitled file"
    static let delete = "Delete Skill and Its Files"
    static func deletes(_ files: Int) -> String { "Delete Skill and \(files) \(files == 1 ? "File" : "Files")" }
    static func becomes(_ paths: [FilePath]) -> String { paths.count == 1 ? "Becomes \(paths[0].text)" : "Becomes \(paths.count) files" }
    static func tooLarge(_ names: [String]) -> String { names.count == 1 ? "\(names[0]) is too large for the board" : "\(names.count) files are too large for the board" }
}
