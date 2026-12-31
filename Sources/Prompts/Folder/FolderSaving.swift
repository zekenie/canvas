import AppKit
import Canvas
import ContextMenus
import Foundation
import Selection
import Titles

/// Save To…, and what else is done to a skill's folder by hand. Only a person does any of it: the command line has no word for it.
extension FolderService: SkillSaving {
    /// Offers the places a skill may be saved in, in a list under its button. With no name yet the name is typed first: it's the folder's.
    public func save(_ skill: ShapeID) {
        guard let editor = editor(), let record = editor.document[skill], saved(skill) != nil else { return }
        guard !editor.isReadOnly(skill) else { return editor.refuseChanges(to: [skill]) }
        guard let name = record[TitleProperty.self].flatMap({ SkillName($0) }) else {
            editor.promptParts?.container?.editName(of: skill)
            return
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func offer(_ title: String, _ place: SkillPlace, _ shown: String) {
            menu.addItem(Self.place(title, shown) { [weak self] in
                guard let self, let folder = folders.folder(at: place, project: project) else { return }
                save(skill, in: folder)
            })
        }
        if project != nil { offer(FolderStyle.thisProject, .project("\(SkillFolders.skills)/\(name)"), SkillFolders.skills) }
        offer(FolderStyle.everyProject, .personal(name.text), "~/\(SkillFolders.skills)")
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: FolderStyle.otherFolder) { [weak self] in
            guard let self else { return }
            folders.hands.pick(.save, project) { [weak self] picked in
                // The folder it's saved in has the skill's name: the one that was picked, or one in it, but for one that's a skill, which holds none.
                let isWhole = picked.lastPathComponent == name.text || Self.isSkill(picked)
                self?.save(skill, in: isWhole ? picked : picked.appending(path: name.text, directoryHint: .isDirectory))
            }
        })
        let button = editor.shapeParts(of: skill).first { $0.id == AnyHashable(FolderChoice.save.rawValue) }?.rect
        guard let below = button ?? editor.shapeContext.frame(of: skill) else { return }
        editor.popUpMenu(menu, below: below, highlighting: menu.items.first)
    }

    /// A place and where it is, at the far side. Its title, set after the words that are shown, is only the place: what typing goes to.
    private static func place(_ title: String, _ shown: String, run: @escaping @MainActor () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, run: run), style = NSMutableParagraphStyle(), font = NSFont.menuFont(ofSize: 0)
        style.tabStops = [NSTextTab(textAlignment: .right, location: FolderStyle.placeTab)]
        let words = NSMutableAttributedString(string: title + "\t", attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
        words.append(NSAttributedString(string: shown, attributes: [.font: NSFont.monospacedSystemFont(ofSize: font.pointSize - 2, weight: .regular),
                                                                    .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]))
        item.attributedTitle = words
        item.title = title
        item.setAccessibilityLabel("\(title), \(shown)")
        return item
    }

    /// Saves a skill in a folder, and holds it to it from then on. Never over what's there.
    func save(_ skill: ShapeID, in folder: URL) {
        guard let editor = editor(), let saved = saved(skill), let side = side(of: skill) else { return }
        guard !editor.isReadOnly(inFile: skill) else { return editor.refuseChanges(to: [skill]) }
        let place = folders.place(of: folder, project: project), result = folders.save(side, to: folder)
        editor.cardNotes?.ask(nil, under: skill)
        saved.failure = FolderStyle.failure(of: result)
        switch result {
        case .saved, .adopted: tie(skill, to: place)
        case .taken: saved.askOfTaken(place, folder)
        case .tooMuch, .failed: break
        }
        saved.say()
    }

    private func tie(_ skill: ShapeID, to place: SkillPlace) {
        guard let editor = editor(), let board = editor.file.board(containing: skill) else { return }
        keep(skill)
        editor.transact(on: board, FolderStyle.saveStep) { $0.update(skill, as: Skill.self) { $0.props.folder = SkillTie(owner: skill, place: place) } }
    }

    /// Finds the folder of a skill that was moved. What's different in it is asked about.
    func find(_ skill: ShapeID) {
        guard let editor = editor() else { return }
        guard !editor.isReadOnly(inFile: skill) else { return editor.refuseChanges(to: [skill]) }
        folders.hands.pick(.find, saved(skill)?.folder?.deletingLastPathComponent() ?? project) { [weak self] picked in
            guard let self, let saved = saved(skill) else { return }
            // The folder itself, or the one it's in.
            let inside = saved.record?[TitleProperty.self].map { picked.appending(path: $0, directoryHint: .isDirectory) }
            guard let folder = Self.isSkill(picked) ? picked : inside.flatMap({ Self.isSkill($0) ? $0 : nil }) else {
                saved.failure = FolderStyle.noSkill
                return saved.say()
            }
            let place = folders.place(of: folder, project: project)
            guard holder(of: folder, besides: skill) == nil else { return saved.askOfTaken(place, folder) }
            tie(skill, to: place)
        }
    }

    /// For a skill that's in none of the places listed.
    public func chooseToOpen() {
        folders.hands.pick(.find, project) { [weak self] picked in self?.editor()?.promptParts?.container?.open(picked) }
    }

    private static func isSkill(_ folder: URL) -> Bool { FolderWriter.info(folder.appending(path: FilePath.main.text)) != nil }

    public func skill(at folder: URL) -> ShapeID? { holder(of: folder) }

    /// Where a skill, or a file of one, is on disk; nil for one that isn't saved.
    private func url(of shape: ShapeID) -> URL? {
        guard let record = editor()?.file.record(shape) else { return nil }
        if record.kind == Skill.kind { return saved(shape)?.folder }
        guard let path = record.typed(as: SkillFile.self)?.path, let folder = record.container.flatMap({ saved($0)?.folder }) else { return nil }
        return folder.appending(path: path.text, directoryHint: .notDirectory)
    }

    public func isOnDisk(_ shape: ShapeID) -> Bool { url(of: shape).map { FolderWriter.info($0) != nil } ?? false }

    public func lacks(_ file: ShapeID) -> Bool { editor()?.shape(inFile: file)?.container.flatMap(saved)?.lacked.contains(file) == true }

    public func showInFinder(_ shape: ShapeID) {
        if let url = url(of: shape), isOnDisk(shape) { folders.hands.show(url) }
    }

    public func openInEditor(_ file: ShapeID) {
        if let url = url(of: file), isOnDisk(file) { folders.hands.open(url) }
    }
}

extension FolderStyle {
    static let noSkill = "No SKILL.md in that folder"

    /// Why a save came to nothing; nil where it didn't, or where another has the name, which is asked about.
    static func failure(of result: SaveResult) -> String? {
        switch result {
        case .saved, .adopted, .taken: nil
        case .tooMuch(let limit): tooMuch(limit)
        case .failed(let why): failed(why)
        }
    }
}

// MARK: Commands

extension CanvasCommand {
    static let showSkillInFinder: CanvasCommand = "showSkillInFinder"
    static let disconnectSkill: CanvasCommand = "disconnectSkill"
}

private extension FolderChoice {
    var command: CanvasCommand { CanvasCommand("skillFolder.\(rawValue)") }
    /// Those of a skill, and those of a file changed in its folder.
    static let ofSkills: [FolderChoice] = [.save, .find, .again, .claim, .retry, .mine, .theirs]
    static let ofFiles: [FolderChoice] = [.mine, .theirs, .formula, .note, .change, .text]
}

extension PluginRegistrar {
    /// Each thing a card asks about its folder, as a command of its own: while it's asked, it's in the card's menu too.
    mutating func folderCommands() {
        for choice in FolderChoice.allCases where choice != .show {
            command(choice.command, title: choice.title, runs: .betweenPresses, isEnabled: { subject in
                guard subject.shapes.count == 1, let shape = subject.shapes.first else { return false }
                return subject.editor.promptBoard?.notice(of: shape)?.choices.contains(choice.choice) == true
            }) { subject in
                if let shape = subject.shapes.first { subject.editor.promptBoard?.choose(choice.rawValue, of: shape) }
            }
        }
        command(.showSkillInFinder, title: FolderStyle.showInFinder, runs: .betweenPresses, isEnabled: { subject in
            subject.shapes.count == 1 && subject.shapes.allSatisfy { subject.editor.document[$0]?.kind == Skill.kind && subject.editor.promptParts?.folder?.isOnDisk($0) == true }
        }) { subject in
            if let skill = subject.shapes.first { subject.editor.promptParts?.folder?.showInFinder(skill) }
        }
        command(.disconnectSkill, title: FolderStyle.disconnect, runs: .betweenPresses, isEnabled: { subject in
            !subject.shapes.isEmpty && subject.shapes.allSatisfy { subject.editor.document[$0]?.typed(as: Skill.self).map { $0.tie != nil && $0.props.origin == nil } == true }
        }) { subject in
            subject.editor.undoHistory.group(FolderStyle.disconnect) {
                for skill in subject.shapes { subject.editor.skillFolders?.saved(skill)?.disconnect() }
            }
        }
        contextMenu(Skill.self) {
            for choice in FolderChoice.ofSkills { MenuItem(command: choice.command, in: SkillFolderMenuGroup.self) }
            MenuItem(command: .showSkillInFinder, in: SkillFolderMenuGroup.self)
            MenuItem(command: .disconnectSkill, in: SkillFolderMenuGroup.self)
        }
        contextMenu(SkillFile.self) {
            for choice in FolderChoice.ofFiles { MenuItem(command: choice.command, in: SkillFolderMenuGroup.self) }
        }
    }
}

/// What's done to a skill's folder: after what's done to the skill.
enum SkillFolderMenuGroup {}

extension SkillFolderMenuGroup: MenuGroup {
    static var order: Order<Self> { .after(ShapeMenuGroup.self) }
}
