import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Formulas
import Prompts
import Selection
import TestKit
import Titles

/// A Mac of the test's own: a home folder, a project with a board in it, a Trash, and what's asked of its panels, its Finder and its apps.
@MainActor final class FakeMac {
    let home = scratch()
    let project = scratch()
    let support = scratch()
    let trash = FakeTrash(scratch())
    let watcher = FakeWatcher()
    /// What the next open panel answers; nil, that it's cancelled.
    var picked: URL?
    private(set) var asked: [FolderHands.Purpose] = []
    private(set) var shown: [URL] = []
    private(set) var opened: [URL] = []
    private(set) lazy var folders = SkillFolders(home: home, support: support, trash: trash, watcher: watcher, hands: FolderHands(pick: { [unowned self] purpose, _, picked in
        asked.append(purpose)
        if let url = self.picked { picked(url) }
    }, show: { [unowned self] in shown.append($0) }, open: { [unowned self] in opened.append($0) }))

    init() { try! FileManager.default.createDirectory(at: project.appending(path: ".git"), withIntermediateDirectories: true) }

    func board(_ name: String = "a", in folder: URL? = nil) -> URL {
        let url = (folder ?? project).appending(path: "\(name).canvasboard")
        try! Data().write(to: url)
        return url
    }

    func skill(_ name: String = "commit-message") -> URL { project.appending(path: ".claude/skills/\(name)", directoryHint: .isDirectory) }
    func own(_ name: String = "commit-message") -> URL { home.appending(path: ".claude/skills/\(name)", directoryHint: .isDirectory) }
}

/// What the skill's own part would do, noted.
@MainActor final class FakeKeeper: SkillKeeping {
    private(set) var opened: [URL] = []
    private(set) var named: [ShapeID] = []
    func open(_ folder: URL) { opened.append(folder) }
    func editName(of skill: ShapeID) { named.append(skill) }
}

/// A board on that Mac with a skill of two pages, and what the kit says and does there.
@MainActor final class SavedBoard {
    let mac: FakeMac
    let h: EditorHarness
    let keeper = FakeKeeper()
    private(set) var skill: ShapeID
    private(set) var main: ShapeID
    private(set) var examples: ShapeID

    var editor: CanvasEditor { h.editor }
    var saving: any SkillSaving { editor.promptParts!.folder! }

    init(_ mac: FakeMac = FakeMac(), at url: URL?? = .none, file: CanvasFile? = nil, pulls: Bool = false) throws {
        self.mac = mac
        let plugins = promptPlugins(folders: mac.folders)
        h = try EditorHarness(plugins: pulls ? pullPlugins(plugins) : plugins)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        if let file {
            h.editor.replaceFile(with: file)
            let skills = file.everyBoard.flatMap { file[$0].shapes }.filter { $0.kind == Skill.kind }
            skill = skills.first!.id
            let files = SkillContents(of: skill, in: file)!
            main = files.main?.id ?? ShapeID()
            examples = files[FilePath("examples.md")!]?.id ?? ShapeID()
        } else {
            (skill, main) = h.skill(saying: "# Commits\n\nSay why.\n")
            h.editor.transact { [skill] in $0.update(skill, as: Skill.self) { $0.props.frame.size = CGSize(width: 960, height: 600) } }
            examples = h.file("examples.md", "- one\n- two\n", in: skill, at: CGPoint(x: 490, y: 40))
        }
        h.editor.promptParts?.container = keeper
        h.editor.undoHistory.seal()
        if let url = url ?? mac.board() { h.editor.fileLocationDidChange(to: url) }
        rest()
    }

    // MARK: Time

    /// Lets what was asked be done and told, and answered.
    func rest(_ time: Duration = .zero) {
        h.scheduler.advance(by: time)
        for _ in 0..<4 {
            mac.folders.finish()
            h.scheduler.advance(by: .zero)
        }
    }

    /// Two seconds after the last change, and what comes of it.
    func pause() { rest(.seconds(2)) }

    /// The folder was heard from, half a second ago.
    func hear() {
        mac.watcher.fire()
        rest(.milliseconds(500))
        rest(.milliseconds(200))
    }

    // MARK: The card

    func notice(_ shape: ShapeID? = nil) -> CardNotice? { editor.promptBoard?.notice(of: shape ?? skill) }
    /// What a card says, with its choices: `Folder not found [Find…, Save Again]`.
    func said(_ shape: ShapeID? = nil) -> String {
        guard let notice = notice(shape) else { return "" }
        let words = [notice.path, notice.words].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return notice.choices.isEmpty ? words : "\(words) [\(notice.choices.map(\.title).joined(separator: ", "))]"
    }

    func choose(_ title: String, of shape: ShapeID? = nil, file: StaticString = #fileID, line: UInt = #line) {
        guard let choice = notice(shape)?.choices.first(where: { $0.title == title }) else { return expect(false, "no \(title) in \(said(shape))", file: file, line: line) }
        editor.promptBoard?.choose(choice.id, of: shape ?? skill)
        rest()
    }

    var question: String? {
        editor.cardNotes?.question(under: skill).map { "\($0.words) \($0.code ?? "") [\($0.choices.map(\.title).joined(separator: ", "))]" }
    }

    /// The list of places, and one of them picked.
    var places: [String] { editor.menuToPopUp?.menu.items.map { $0.isSeparatorItem ? "-" : $0.title } ?? [] }
    func pick(_ title: String) {
        guard let menu = editor.menuToPopUp?.menu, let index = menu.items.firstIndex(where: { $0.title == title }) else { return expect(false, "no \(title) in \(places)") }
        editor.menuDidPopUp()
        menu.performActionForItem(at: index)
        rest()
    }

    func save(_ place: String = "This project") {
        saving.save(skill)
        pick(place)
    }

    // MARK: The files

    func text(_ file: ShapeID) -> String? { editor.file.record(file)?.typed(as: SkillFile.self)?.props.text }
    func id(_ path: String) -> ShapeID? { SkillContents(of: skill, in: editor.file)?[FilePath(path)!]?.id }
    func paths() -> [String] { SkillContents(of: skill, in: editor.file)?.paths.map(\.text).sorted() ?? [] }

    func type(_ text: String, in file: ShapeID) { editor.transact("Typing") { $0.update(file, as: SkillFile.self) { $0.props.text = text } } }
    func title(_ shape: ShapeID, _ title: String) { editor.transact("Rename") { $0.update(shape) { $0[TitleProperty.self] = title } } }

    /// Puts a pull at the end of a page, its formula and what it came to.
    func pull(_ id: String, _ lines: [String], in page: ShapeID, text: String? = nil) {
        editor.transact {
            $0.update(page) { record in
                record.modify(as: SkillFile.self) { $0.props.text = text ?? $0.props.text + PullMarker.text(id) + "\n" }
                var formulas = record[FormulasProperty.self] ?? ShapeFormulas()
                formulas[PullMarker.slot(id)] = KeptFormula(draft: "= \(id)")
                record[FormulasProperty.self] = formulas
            }
            $0.keep([id: lines.map { PulledLine($0) }], of: page)
        }
    }

    func hasFormula(_ id: String, in page: ShapeID) -> Bool { editor.file.record(page)?[FormulasProperty.self]?[PullMarker.slot(id)] != nil }
}
