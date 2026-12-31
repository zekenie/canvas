import Canvas
import CoreGraphics
import Foundation
import Formulas
import Mentions
import Titles

/// One skill of the board and where it's saved: its link while it's held to a folder, what the folder asks of the board, and what the card says
/// of both. A folder's changes go on the board as one step, once nobody is in the middle of anything; what only the person can say is asked.
@MainActor
final class SavedSkill {
    enum Standing: Equatable {
        /// In no folder, and in one that's a plugin's, whose card says so itself.
        case unsaved, plugin
        /// It has a folder, and the board isn't a file of its own that may write there: an earlier version being looked at.
        case away
        /// This Mac has no such folder: the board is in no project.
        case lost
        /// Another skill of the file is held to that folder.
        case taken
        /// The file is open in another window, whose skill is held to it.
        case openTwice
        /// A plugin's folder, or claude.ai's: what's written there is replaced.
        case readOnly
        case held
    }

    /// What a file of it asks.
    private enum Question: Equatable {
        case both(FolderEdit)
        /// With what may be said of its lines.
        case pull(PullChange, FolderEdit, [FolderChoice])
    }

    /// The person's answers of one file's reworded pulls, to what the folder had then.
    private struct Answers {
        let saw: String
        var said: [String: FolderChoice] = [:]
    }

    let skill: ShapeID
    private unowned let service: FolderService
    var record: ShapeRecord<Skill>?
    private(set) var link: FolderLink?
    private(set) var standing = Standing.unsaved
    /// Whether the folder asks something that hasn't been looked at yet, or that waits for a lock or for typing to end.
    private(set) var isWaiting = false
    private var questions: [ShapeID: Question] = [:]
    private var answers: [ShapeID: Answers] = [:]
    /// Why the last save came to nothing.
    var failure: String?
    /// Whether the other place Claude Code looks has a skill of this name.
    private var hasDouble = false
    private var hasArrived = false
    /// The skill's name when its folder last went by it.
    private var name: String?
    private var asked: Set<ShapeID> = []
    /// Files the board holds no bytes of that the folder has been found not to have either.
    private(set) var lacked: Set<ShapeID> = []
    /// The text of each file as its new lines were marked.
    private var marked: [ShapeID: String] = [:]

    init(_ skill: ShapeID, of service: FolderService) {
        self.skill = skill
        self.service = service
    }

    private var editor: CanvasEditor? { service.editor() }
    private var folders: SkillFolders { service.folders }
    private var tie: SkillTie? { record?.tie }
    private var title: String? { record?[TitleProperty.self] }

    /// The folder it's saved in, on this Mac.
    var folder: URL? { link?.folder ?? tie.flatMap { folders.folder(at: $0.place, project: service.project) } }

    // MARK: Held to its folder

    /// The file it's in was put in place of another.
    func arrive() {
        hasArrived = true
        answers = [:]
        failure = nil
    }

    func letGo() {
        link?.close()
        link = nil
        isWaiting = false
        questions = [:]
        answers = [:]
        lacked = []
    }

    /// Holds it to the folder its record says, or to none.
    func hold() {
        let (standing, folder) = place()
        let isSame = self.standing == standing
        self.standing = standing
        guard standing == .held, let folder, let side = service.side(of: skill) else { return letGo() }
        defer { hasArrived = false }
        // By where the folder really is: a project's that's a link to elsewhere is written through to there.
        let askingFirst = !isInProject(folder) && (hasArrived || !service.hasMet(skill))
        if let link, isSame {
            if link.folder.path == folder.path || goesByName(from: link.folder, to: folder) && link.rename(to: folder) {
                name = title
                return hasArrived ? link.arrived(side, askingFirst: askingFirst) : link.board(side)
            }
        }
        letGo()
        failure = nil
        name = title
        hasDouble = false
        link = folders.link(folder, holding: side, askingFirst: askingFirst, on: editor!.scheduler) { [weak self] in self?.heard($0) }
    }

    /// Whether what keeps it from its folder is another's hold on that, which may be let go with nothing said here.
    var isKeptOut: Bool { standing == .taken || standing == .openTwice }

    private var isProject: Bool { if case .project? = tie?.place { true } else { false } }
    private func isInProject(_ folder: URL) -> Bool { service.project.map { SkillFolders.isInside(folder, $0) } == true }

    private func place() -> (Standing, URL?) {
        guard record?.props.origin == nil else { return (.plugin, nil) }
        guard let tie else { return (.unsaved, nil) }
        guard service.canHold(skill) else { return (.away, nil) }
        guard let folder = folders.folder(at: tie.place, project: service.project) else { return (.lost, nil) }
        if folders.isReplaceable(folder) { return (.readOnly, folder) }
        if service.holder(of: folder, besides: skill) != nil { return (.taken, nil) }
        if let side = service.side(of: skill), folders.isHeld(folder, by: side, besides: link) { return (.openTwice, nil) }
        return (.held, folder)
    }

    /// Whether a folder is another by its skill's name alone: renamed on the board, or that undone.
    private func goesByName(from old: URL, to new: URL) -> Bool {
        old.lastPathComponent == name && new.lastPathComponent == title && old.deletingLastPathComponent().path == new.deletingLastPathComponent().path
    }

    /// The skill was renamed: its folder is too, unless another has that name, or it went by one of its own.
    func followName() {
        guard let editor, editor.canTransact, let link, let next = title.flatMap({ SkillName($0) })?.text, next != link.folder.lastPathComponent,
              link.folder.lastPathComponent == name, let board = editor.file.board(containing: skill) else { return }
        let new = link.folder.deletingLastPathComponent().appending(path: next, directoryHint: .isDirectory)
        let place = folders.place(of: new, project: service.project)
        // One another board keeps stays as it's called.
        if case .onAnotherBoard? = link.report?.state { return }
        guard link.report?.state == .missing || link.rename(to: new) else { return askOfTaken(place, new) }
        editor.transact(on: board, FolderStyle.renameStep) { $0.update(skill, as: Skill.self) { [skill] in $0.props.folder = SkillTie(owner: skill, place: place) } }
    }

    // MARK: What the folder asks

    private func heard(_ report: FolderReport) {
        if report.state != .missing { failure = nil }
        isWaiting = true
        lookForDouble()
        if service.isIdle, !service.isStale(skill) { take() } else { service.wait(FolderStyle.holdDelay) }
        say()
    }

    /// Whether the person must say of all of it: the folder has what the board never did, or the board changed with nobody here changing it.
    private var isWholeAsked: Bool {
        link?.report?.edits.contains { $0.kind == .ask && ($0.isOfBoardAlone || $0.file == nil) } == true
    }

    /// Puts what the folder asks on the board, but for what the person is to say first.
    func take() {
        isWaiting = false
        // A board that has changed since is compared again first: what the folder asked was of the board as it was.
        guard let editor, let link, link.isCurrent, let report = link.report else { return }
        questions = [:]
        guard report.state == .compared, !report.edits.isEmpty else { return }
        guard !editor.isReadOnly(inFile: skill) else {
            isWaiting = true
            return
        }
        let side = link.side
        var ready: [(edit: FolderEdit, page: String?, new: Set<Int>)] = [], notes: [(note: ShapeID, words: String)] = []
        for edit in report.edits {
            let card = edit.file.flatMap { editor.file.record($0) }.flatMap { $0.container == skill ? $0 : nil }, file = card?.id
            guard edit.kind != .ask else {
                if !isWholeAsked, let file { questions[file] = .both(edit) }
                continue
            }
            if let file, editor.isReadOnly(inFile: file) {
                isWaiting = true
                continue
            }
            // One only renamed there says what's typed in still.
            if let file, editor.isTyped(in: file), edit.disk == nil || edit.disk?.text != side.text(of: file) {
                // Looked at again as the typing ends: with nothing typed, there's nothing to ask.
                questions[file] = .both(edit)
                isWaiting = true
                // A full page's typing ends with nothing said.
                if editor.editingShapeID != file { service.wait(FolderStyle.holdDelay) }
                continue
            }
            guard edit.kind == .take, edit.path.isPage, let text = edit.disk?.text else {
                ready.append((edit, nil, []))
                continue
            }
            guard let file, let mine = card?.typed(as: SkillFile.self)?.props.text else {
                ready.append((edit, text, PulledBack(text, known: "", spans: [], page: "").page().newLines))
                continue
            }
            let known = edit.known?.text.map { ($0, edit.known?.pulled ?? []) } ?? (side.text(of: file) ?? "", side.pulled[file] ?? [])
            let back = PulledBack(text, known: known.0, spans: known.1, page: mine), said = answers[file]
            var answered = said?.saw == edit.disk?.hash ? said?.said ?? [:] : [:]
            // A note takes one new wording in a step. Its other places that say the same are answered with it, and one that says something
            // else can't give it another: that one is kept as text, or is given the note's.
            var wordings: [ShapeID: String] = [:]
            func words(_ change: PullChange) -> (note: ShapeID, words: String)? {
                editor.noteBehind(change.pull, on: file).flatMap { $0.isWritable ? ($0.note, change.lines.joined(separator: "\n")) : nil }
            }
            for change in back.changes where answered[change.pull] == .change {
                if let new = words(change) { wordings[new.note] = new.words }
            }
            for change in back.changes where answered[change.pull] == nil {
                if let new = words(change), wordings[new.note] == new.words { answered[change.pull] = .change }
            }
            if let change = back.changes.first(where: { answered[$0.pull] == nil }) {
                let isTaken = words(change).map { wordings[$0.note] != nil } == true
                questions[file] = .pull(change, edit, choices(for: change.pull, on: file).filter { !isTaken || $0 != .change })
                continue
            }
            notes += wordings.map { ($0.key, $0.value) }
            let new = back.page(typed: Set(answered.filter { $0.value == .text }.keys))
            // Those marked before and not looked at yet stay so.
            let unseen = marked[file] == mine ? editor.promptBoard?.newLines(of: file) ?? [] : []
            ready.append((edit, new.text, new.newLines.union(LineMatch.carry(unseen, from: mine, to: new.text))))
        }
        if !ready.isEmpty { put(ready, changing: notes, on: editor, for: link) }
    }

    /// What may be said of a pull reworded in the folder: a note's lines are kept or written back to it, any other formula's kept.
    private func choices(for pull: String, on file: ShapeID) -> [FolderChoice] {
        // By what was used, not by whether it's still there: a deleted note's words are a note's, and no formula to the person who typed its name.
        guard let note = editor?.noteBehind(pull, on: file) else {
            let isNote = editor?.noteUse(editor?.shape(inFile: file)?[FormulasProperty.self]?[PullMarker.slot(pull)]?.formula) != nil
            return isNote ? [.note, .text] : [.formula, .text]
        }
        return note.isWritable ? [.note, .change, .text] : [.note, .text]
    }

    /// Notes given new words go in the same step as what the folder asks.
    private func put(_ ready: [(edit: FolderEdit, page: String?, new: Set<Int>)], changing notes: [(note: ShapeID, words: String)],
                     on editor: CanvasEditor, for link: FolderLink) {
        guard let board = editor.file.board(containing: skill) else { return }
        var made: [(edit: FolderEdit, file: ShapeID, new: Set<Int>)] = []
        let side = service.taking { () -> BoardSkill? in
            editor.byItself {
                editor.transact(on: board, notes.isEmpty ? FolderStyle.folderStep : FolderStyle.changeNote) { transaction in
                    for (note, words) in notes {
                        transaction.update(inFile: note) { _ = editor.registry.write(MentionText(plain: words), to: &$0) }
                    }
                    // Out before in, so a name that's given up can be taken.
                    for (edit, page, new) in ready.sorted(by: { $0.edit.kind == .remove && $1.edit.kind != .remove }) {
                        if let file = transaction.make(edit, saying: page, of: skill) { made.append((edit, file, new)) }
                    }
                }
            }
            return service.side(of: skill)
        }
        guard let side, !made.isEmpty else { return }
        for (edit, file, new) in made {
            answers[file] = nil
            guard edit.kind == .take else { continue }
            editor.promptBoard?.say(newLines: new, of: file)
            marked[file] = editor.file.record(file)?.typed(as: SkillFile.self)?.props.text
        }
        link.took(made.map(\.edit), leaving: side)
    }

    /// A file's new lines are marked by where they are: once its text is another, by typing or Undo, they aren't marked.
    func unmark(_ file: ShapeID, saying text: String?) {
        guard let was = marked[file], was != text else { return }
        marked[file] = nil
        editor?.promptBoard?.say(newLines: [], of: file)
    }

    /// Claude Code finds a skill in the project and in the person's own folder, and takes the person's.
    private func lookForDouble() {
        guard let tie, let link else { return }
        let other: URL? = switch tie.place {
        case .personal(let name): service.project?.appending(path: "\(SkillFolders.skills)/\(name)", directoryHint: .isDirectory)
        case .project(let path) where path == "\(SkillFolders.skills)/\(link.folder.lastPathComponent)":
            folders.personal.appending(path: link.folder.lastPathComponent, directoryHint: .isDirectory)
        default: nil
        }
        // One that's a link to the other is that one, and hides nothing.
        guard let other, SkillFolders.resolved(other) != SkillFolders.resolved(link.folder) else { return hasDouble = false }
        folders.onQueue({ _ in FolderWriter.info(other.appending(path: FilePath.main.text)) != nil }, then: { [weak self] found in
            guard let self, found != hasDouble else { return }
            hasDouble = found
            say()
        })
    }

    // MARK: What's said of it

    /// Says where it's saved, and what its files ask.
    func say() {
        guard let board = editor?.promptBoard else { return }
        board.say(standing == .plugin ? nil : notice, of: skill) { [weak self] in self?.choose($0) }
        for file in asked where questions[file] == nil { board.say(nil as CardNotice?, of: file) }
        for (file, question) in questions { board.say(notice(of: question), of: file) { [weak self] in self?.choose($0, of: file) } }
        asked = Set(questions.keys)
        sayLacked()
    }

    private func sayLacked() {
        guard let editor else { return }
        let paths = Set((link?.report?.problems ?? []).filter { $0.why == .notHeld }.map(\.path.key))
        let found = paths.isEmpty ? [] : Set((SkillContents(of: skill, in: editor.file)?.files ?? []).filter { $0.path.map { paths.contains($0.key) } == true }.map(\.id))
        guard found != lacked else { return }
        let changed = found.symmetricDifference(lacked)
        lacked = found
        editor.shapesDidChangeLayout(changed)
    }

    private var notice: CardNotice {
        var notice = standingNotice
        // Said in place of where it stands, with what can be done of that.
        if let failure, notice.path == nil || !notice.choices.isEmpty { (notice.words, notice.tone) = (failure, .amber) }
        return notice
    }

    private var standingNotice: CardNotice {
        func notice(_ words: String, _ tone: CardNotice.Tone = .amber, _ choices: FolderChoice...) -> CardNotice {
            CardNotice(words, tone: tone, choices: choices.map(\.choice))
        }
        func path(_ words: String = "", _ tone: CardNotice.Tone = .quiet) -> CardNotice { CardNotice(words, path: shownPath, tone: tone) }
        /// One whose buttons write the folder, or choose where to.
        func naming(_ notice: CardNotice) -> CardNotice {
            var notice = notice
            notice.path = namedPath
            return notice
        }
        switch standing {
        case .unsaved, .plugin: return notice(FolderStyle.onlyHere, .quiet, .save)
        case .away: return path()
        case .lost: return naming(notice(FolderStyle.notFound, .amber, .find, .save))
        case .taken: return notice(FolderStyle.otherSkill, .amber, .save)
        case .openTwice: return notice(FolderStyle.openTwice, .quiet)
        case .readOnly: return path(FolderStyle.readOnly)
        case .held: break
        }
        guard let report = link?.report else { return path() }
        switch report.state {
        case .missing:
            // Again is for where this Mac wrote, or a skills folder: any other that a board names is picked here.
            let isOurs = report.isWritten || folder.map { folders.isAmongSkills($0, project: service.project) } == true
            return naming(notice(FolderStyle.notFound, .amber, .find, isOurs ? .again : .save))
        case .onAnotherBoard: return naming(notice(FolderStyle.otherBoard, .amber, .claim))
        case .readOnly(let limit): return notice(FolderStyle.tooMuch(limit), .amber, .show)
        case .compared: break
        }
        if isWholeAsked { return naming(notice(FolderStyle.differs, .amber, .mine, .theirs)) }
        if let stuck = FolderStyle.failed(report.problems) { return notice(stuck, .amber, .retry) }
        guard hasDouble else { return path() }
        return path(isProject ? FolderStyle.isHidden : FolderStyle.hides, .amber)
    }

    /// Its folder as a person would say it: from the project's top, or from home.
    private var shownPath: String {
        switch tie?.place {
        case .project(let path): return path
        case .personal(let name): return "~/\(SkillFolders.skills)/\(name)"
        case .path(let path): return folders.shown(path)
        case nil: return ""
        }
    }

    /// The folder, named on a card whose buttons may write it; nil where that's Save To…'s own place for this project's skill, really there.
    private var namedPath: String? {
        let folder = folder, isHere = folder.map(isInProject)
        if isHere != false, let name = record?[TitleProperty.self], tie?.place == .project("\(SkillFolders.skills)/\(name)") { return nil }
        // One that's really elsewhere is said where it is.
        if let folder, isHere == false { return folders.shown(SkillFolders.resolved(folder).path) }
        return shownPath
    }

    private func notice(of question: Question) -> CardNotice {
        switch question {
        case .both(let edit):
            CardNotice(edit.disk == nil ? FolderStyle.alsoRemoved : FolderStyle.alsoChanged, choices: [FolderChoice.mine.choice, FolderChoice.theirs.choice])
        case .pull(let change, _, let choices):
            CardNotice(FolderStyle.pullChanged, choices: choices.map(\.choice), pull: change)
        }
    }

    // MARK: Answers

    private func choose(_ choice: CardNotice.Choice.ID) {
        switch FolderChoice(rawValue: choice) {
        case .save: service.save(skill)
        case .find: service.find(skill)
        case .again: saveAgain()
        case .claim:
            link?.claim()
            followName()
        case .retry: link?.lookNow()
        case .show: service.showInFinder(skill)
        case .mine: link?.keep(.board)
        case .theirs: link?.keep(.folder)
        case .formula, .note, .change, .text, nil: break
        }
    }

    private func choose(_ choice: CardNotice.Choice.ID, of file: ShapeID) {
        guard let editor, let link, let question = questions[file], let choice = FolderChoice(rawValue: choice) else { return }
        switch (question, choice) {
        case (.both(let edit), .mine), (.both(let edit), .theirs):
            if choice == .theirs, editor.editingShapeID == file { editor.endEditing() }
            // With what has just been typed, which is what's kept or given up.
            if let side = service.side(of: skill) { link.board(side) }
            link.keep(choice == .mine ? .board : .folder, at: edit.path)
        case (.pull(let change, let edit, let choices), _) where choices.contains(choice):
            guard let hash = edit.disk?.hash else { return }
            if answers[file]?.saw != hash { answers[file] = Answers(saw: hash) }
            answers[file]?.said[change.pull] = choice
            isWaiting = true
            service.wait(.zero)
        default: break
        }
    }

    /// Writes it again where it was, its folder being gone.
    private func saveAgain() {
        guard let link, let side = service.side(of: skill) else { return }
        let result = folders.save(side, to: link.folder)
        failure = FolderStyle.failure(of: result)
        if case .taken = result, let place = tie?.place { askOfTaken(place, link.folder) }
        link.board(side)
        link.lookNow()
        say()
    }

    /// The name is taken where it's to be saved, or renamed to: nothing is written, and it's asked.
    func askOfTaken(_ place: SkillPlace, _ folder: URL) {
        guard let notes = editor?.cardNotes else { return }
        let choices = [CardNotice.Choice("open", "Open That One"), CardNotice.Choice("rename", "Rename Mine")]
        notes.ask(CardNotice(FolderStyle.taken(place), code: folder.lastPathComponent, choices: choices), under: skill) { [weak self, weak notes] choice in
            guard let self else { return }
            notes?.ask(nil, under: skill)
            if choice == "open" { editor?.promptParts?.container?.open(folder) } else { editor?.promptParts?.container?.editName(of: skill) }
        }
    }

    /// Nothing more is written there. The folder stays.
    func disconnect() {
        guard let editor, let board = editor.file.board(containing: skill) else { return }
        guard !editor.isReadOnly(inFile: skill) else { return editor.refuseChanges(to: [skill]) }
        link?.disconnect()
        link = nil
        letGo()
        editor.transact(on: board, FolderStyle.disconnect) { [skill] in $0.update(skill, as: Skill.self) { $0.props.folder = nil } }
    }
}

extension BoardSkill {
    /// A page as it's written out.
    func text(of page: ShapeID) -> String? { snapshot.files.first { $0.id == page }?.content.bytes.map { String(decoding: $0, as: UTF8.self) } }
}

private extension Transaction {
    /// Makes one of a folder's edits: the card it's of, or nil where it couldn't be made. `page` is what a page is to say, its pulls in it.
    mutating func make(_ edit: FolderEdit, saying page: String?, of skill: ShapeID) -> ShapeID? {
        guard edit.kind == .take, let disk = edit.disk else {
            guard edit.kind == .remove, let file = edit.file else { return nil }
            return document[file] == nil || removeFile(file) ? file : nil
        }
        // No more of what isn't text than a board may hold.
        let others = SkillContents(of: skill, on: document)?.files.filter { $0.id != edit.file }.compactMap(\.props.asset?.base64?.utf8.count).reduce(0, +) ?? 0
        var props = disk.props(holding: others * 3 / 4 + disk.size <= FolderContents.mostHeld)
        if let page { props.text = page }
        // One dragged into another skill meanwhile is that one's now.
        guard let file = edit.file, document[file]?.container == skill else {
            // Where the skill's other files are lines, so is one that arrives.
            if edit.path != .main, SkillContents(of: skill, on: document)?.files.contains(where: { $0.props.fold != .card }) == true { props.fold = .line }
            props.frame = freeSpot(for: props.fold == .line ? SkillSpace.line : FolderStyle.newFile, in: skill) ?? .zero
            return addFile(props, at: edit.path, to: skill)
        }
        update(file) { record in
            let gone = record.typed(as: SkillFile.self).map { PullMarker.all(in: $0.props.text).map(\.id) } ?? []
            record.modify(as: SkillFile.self) {
                $0.props.text = props.text
                $0.props.asset = props.asset
            }
            record[TitleProperty.self] = edit.path.text
            // A pull that's gone takes its formula with it.
            for pull in Set(gone).subtracting(PullMarker.all(in: props.text).map(\.id)) { record[FormulasProperty.self]?[PullMarker.slot(pull)] = nil }
            if record[FormulasProperty.self]?.isEmpty == true { record[FormulasProperty.self] = nil }
        }
        let made = document[file]?.typed(as: SkillFile.self)
        return made?.props.text == props.text && made?.props.asset == props.asset && made?.path == edit.path ? file : nil
    }
}
