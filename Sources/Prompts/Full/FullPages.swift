import AppKit
import Canvas
import ContextMenus
import FullPage
import Keyboard
import Selection

extension PluginRegistrar {
    /// A file and a prompt open to fill the window, kits on or off; a skill has no page, and ⌘↓ goes to its first one.
    mutating func fullPages() {
        contribute(DetailPageContribution { _, _ in AnyDetailPage(FilePage()) }, to: DetailPages.self, for: .kind(SkillFile.kind))
        contribute(DetailPageContribution { _, _ in AnyDetailPage(RunPage()) }, to: DetailPages.self, for: .kind(PromptCard.kind))
        service { FileWords(editor: $0) }
        contextMenu(SkillFile.self) { MenuItem(command: .openPage) }
        contextMenu(PromptCard.self) { MenuItem(command: .openPage) }
        command(.goToFirstPage, title: FullStyle.openFirst, runs: .whenIdle, isEnabled: { subject in
            subject.shapes.count == 1 && subject.editor.firstPage(of: subject.shapes[0]) != nil
        }) { subject in
            if let skill = subject.shapes.first, let page = subject.editor.firstPage(of: skill) { subject.editor.goTo([page]) }
        }
        shortcut(KeyChord(KeyChord.downArrow.key, .command), FullStyle.openFirst, joining: [.goToFirstPage])
    }
}

/// Has a file's list of headings read again as what its pulls say changes, which no commit brings.
@MainActor
private final class FileWords {
    init(editor: CanvasEditor) {
        editor.promptBoard?.whenSaid { [weak editor] file, said in
            if said == .words { editor?.pages?.partsDidChange(of: file) }
        }
    }
}

extension FileWords: EditorService {}

extension CanvasCommand {
    static let goToFirstPage: CanvasCommand = "goToFirstSkillPage"
}

extension CanvasEditor {
    /// A skill's `SKILL.md`; nil for what isn't a skill, or has none.
    func firstPage(of id: ShapeID) -> ShapeID? {
        document[id]?.kind == Skill.kind ? SkillContents(of: id, on: document)?.main?.id : nil
    }
}
