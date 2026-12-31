import Canvas
import Foundation
import Titles

/// The folders of an editor's skills: every skill of the file, on whichever board, that is saved in one is held to it (`SavedSkill`), and every
/// skill says where it's saved. It follows commits, the file being put in place, and where the file is.
@MainActor
public final class FolderService {
    public let folders: SkillFolders
    let editor: () -> CanvasEditor?
    private var skills: [ShapeID: SavedSkill] = [:]
    /// The skill each file was last seen in: a file that's gone says no more of it.
    private var owners: [ShapeID: ShapeID] = [:]
    /// The skills held to a folder since the file was put in place: only what's done here can have changed them since.
    private var met: Set<ShapeID> = []
    /// Those saved here while the file was nowhere yet.
    private var savedHere: Set<ShapeID> = []
    /// Skills whose side is to be said once nothing is held.
    private var stale: Set<ShapeID> = []
    private var next: ScheduledTask?
    private(set) var project: URL?
    /// While it writes what a folder asked, what it hears is its own.
    private var isTaking = false
    private var isReplacing = false

    init(folders: SkillFolders, editor: CanvasEditor) {
        self.folders = folders
        self.editor = { [weak editor] in editor }
        project = editor.fileURL.flatMap(folders.projectRoot)
        editor.promptParts?.folder = self
        index(editor)
        guard !skills.isEmpty else { return }
        _ = editor.scheduler.schedule(after: .zero) { [weak self] in
            if let self { settle(skills.keys) }
        }
    }

    /// Writes what's waiting: its board is being closed.
    isolated deinit {
        next?.cancel()
        for skill in skills.values { skill.link?.close() }
    }

    func saved(_ skill: ShapeID) -> SavedSkill? { skills[skill] }
    /// The skill of this file held to a folder.
    func holder(of folder: URL, besides skill: ShapeID? = nil) -> ShapeID? {
        let path = SkillFolders.resolved(folder).path
        return skills.values.first { $0.skill != skill && $0.link.map { SkillFolders.resolved($0.folder).path } == path }?.skill
    }

    func canHold(_ skill: ShapeID) -> Bool {
        guard let editor = editor(), !editor.answersAtOnce else { return false }
        return editor.fileURL != nil || savedHere.contains(skill)
    }

    func hasMet(_ skill: ShapeID) -> Bool { met.contains(skill) }

    func side(of skill: ShapeID) -> BoardSkill? {
        guard let editor = editor() else { return nil }
        let file = editor.file
        return BoardSkill(of: skill, in: file, kept: file[PulledLinesProperty.self], board: editor.fileURL)
    }

    /// The skill is saved in a folder by a person here.
    func keep(_ skill: ShapeID) {
        met.insert(skill)
        savedHere.insert(skill)
    }

    // MARK: Following the file

    private func index(_ editor: CanvasEditor) {
        let file = editor.file
        var found: Set<ShapeID> = []
        for board in file.everyBoard {
            for record in file[board].shapes {
                if let skill = record.typed(as: Skill.self) {
                    found.insert(record.id)
                    follow(skill)
                } else if record.kind == SkillFile.kind {
                    owners[record.id] = record.container
                }
            }
        }
        for skill in skills.values where !found.contains(skill.skill) { drop(skill) }
    }

    private func follow(_ record: ShapeRecord<Skill>) {
        let skill = skills[record.id] ?? SavedSkill(record.id, of: self)
        skills[record.id] = skill
        skill.record = record
    }

    private func drop(_ skill: SavedSkill) {
        skill.letGo()
        skills[skill.skill] = nil
    }

    /// Holds each skill to its folder as its record now has it, those whose folder another skill has last.
    private func settle(_ those: some Sequence<ShapeID>) {
        let those = those.compactMap { skills[$0] }
        for skill in those { skill.hold() }
        for skill in skills.values where skill.isKeptOut { skill.hold() }
        for skill in those {
            if skill.link != nil { met.insert(skill.skill) }
            skill.say()
        }
    }

    /// The file was opened, put back as it was saved, or read again: what's in it, nobody here did.
    private func replaced(_ editor: CanvasEditor) {
        isReplacing = false
        met = []
        savedHere = []
        stale = []
        owners = [:]
        index(editor)
        for skill in skills.values { skill.arrive() }
        settle(skills.keys)
    }

    // MARK: The board's side

    /// Says these skills' sides to their folders: now, or once what's held is let go.
    private func tell(_ changed: Set<ShapeID>) {
        let changed = changed.filter { skills[$0]?.link != nil }
        guard !changed.isEmpty, let editor = editor() else { return }
        guard editor.session == nil, !editor.undoHistory.isPressHeld else {
            stale.formUnion(changed)
            return wait(FolderStyle.holdDelay)
        }
        for id in changed { tell(id) }
    }

    private func tell(_ skill: ShapeID) {
        guard let editor = editor(), let link = skills[skill]?.link else { return }
        let file = editor.file, url = editor.fileURL
        link.boardChanged { BoardSkill(of: skill, in: file, kept: file[PulledLinesProperty.self], board: url) }
    }

    /// Whether the board may be written by itself: nobody is in the middle of anything there.
    var isIdle: Bool {
        guard let editor = editor() else { return false }
        return editor.canTransact && editor.session == nil && !editor.undoHistory.isPressHeld && !editor.undoHistory.isKeyHolding
    }

    /// Whether it changed while something was held, which its folder hasn't been told of yet.
    func isStale(_ skill: ShapeID) -> Bool { stale.contains(skill) }

    /// Looks again at what waits.
    func wait(_ delay: Duration) {
        guard let editor = editor(), next == nil || delay == .zero else { return }
        next?.cancel()
        next = editor.scheduler.schedule(after: delay) { [weak self] in self?.goOn() }
    }

    private func goOn() {
        next = nil
        guard isIdle else { return wait(FolderStyle.holdDelay) }
        let changed = stale
        stale = []
        tell(changed)
        for skill in skills.values.sorted(by: { $0.skill.rawValue < $1.skill.rawValue }) {
            if skill.isWaiting { skill.take() }
            skill.say()
        }
    }

    /// `body` writes on the board what a folder asked, and its link is told of it then.
    func taking<T>(_ body: () -> T) -> T {
        isTaking = true
        defer { isTaking = false }
        return body()
    }

    // MARK: A skill renamed

    private struct RenameKey: Hashable { let skill: ShapeID }

    /// Its folder goes by its name: renamed with it, in the same step, so one Undo takes both back.
    private func rename(_ id: ShapeID, in editor: CanvasEditor) {
        guard skills[id]?.link != nil else { return }
        let isAsked = editor.undoHistory.finishing(RenameKey(skill: id)) { [weak self] in self?.skills[id]?.followName() }
        if !isAsked { _ = editor.scheduler.schedule(after: .zero) { [weak self] in self?.skills[id]?.followName() } }
    }
}

extension FolderService: EditorService {
    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        if changes.replacedDocument || isReplacing { return replaced(editor) }
        guard !skills.isEmpty || changes.added.union(changes.elsewhere).contains(where: { editor.file.record($0)?.kind == Skill.kind }) else { return }
        let file = editor.file
        var renamed: [ShapeID] = [], followed: Set<ShapeID> = [], changed: Set<ShapeID> = []
        for id in changes.shapeIDs.union(changes.elsewhere) where !changes.moved.contains(id) {
            let record = file.record(id)
            if let skill = record?.typed(as: Skill.self) {
                let old = skills[id]?.record
                follow(skill)
                if old == nil || old?.props.folder != skill.props.folder || old?.props.origin != skill.props.origin { followed.insert(id) }
                if let old, old[TitleProperty.self] != skill[TitleProperty.self], !changes.restoredStep { renamed.append(id) }
            } else if let skill = skills[id] {
                drop(skill)
            } else if record?.kind == SkillFile.kind || owners[id] != nil {
                if let skill = owners[id] {
                    changed.insert(skill)
                    if !isTaking { skills[skill]?.unmark(id, saying: record?.typed(as: SkillFile.self)?.props.text) }
                }
                owners[id] = record?.container
                if let skill = record?.container { changed.insert(skill) }
            }
        }
        if changes.fileValues.contains(PulledLinesProperty.key) { changed.formUnion(skills.keys) }
        followed.formUnion(skills.values.filter(\.isKeptOut).map(\.skill))
        settle(followed)
        for skill in renamed { rename(skill, in: editor) }
        // Those just held to their folders have said their side there.
        if !isTaking { tell(changed.subtracting(followed)) }
        // What's waiting for a lock to be off may go on.
        if skills.values.contains(where: \.isWaiting) { wait(.zero) }
    }

    public func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) { isReplacing = old == new }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced || isReplacing { replaced(editor) }
    }

    public func fileLocationDidChange(in editor: CanvasEditor) {
        project = editor.fileURL.flatMap(folders.projectRoot)
        settle(skills.keys)
    }

    public func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) {
        if skills.values.contains(where: \.isWaiting) { wait(.zero) }
    }
}

extension CanvasEditor {
    var skillFolders: FolderService? { service(FolderService.self) }
}

extension PluginRegistrar {
    mutating func skillFolders(_ folders: SkillFolders) {
        service { FolderService(folders: folders, editor: $0) }
        folderCommands()
    }
}
