import AppKit
import Canvas
import ContextMenus
import Formulas
import Keyboard
import Selection

extension PluginRegistrar {
    /// Pulled lines: the formula each page keeps for each pull, the lines kept in the file, what `=` and `{{` ask, and what's done to them.
    /// `kit` is the one that puts a note's words in: with it off, `{{` asks nothing and no blank fills.
    mutating func pulls(madeBy kit: KitID) {
        optIn(SkillFile.self, to: FormulasProperty.self)
        declare(LastWordsProperty.self)
        optIn(SkillFile.self, to: LastWordsProperty.self)
        forShapes(holding: LastWordsProperty.self) { pages in
            pages.takesWhenCopied { record, editor in editor.service(PullService.self)?.copied(record) ?? record }
        }
        declare(file: PulledLinesProperty.self)
        service { PullService(editor: $0) }
        service { PullEntry(editor: $0, kit: kit) }
        forShapes(adopting: (any HoldsPulls).self) { pages in
            pages.takesFormula(PullFormulas())
            // A note's words are whose by its name, never by a formula: nothing of one is lit or written over them.
            pages.formulaPlaces { editor, record in
                editor.pullRects(of: record.id).compactMap { pull, rect in
                    editor.service(PullEntry.self)?.use(pull, of: record.id) == nil ? FormulaPlace(PullMarker.slot(pull), rect) : nil
                }
            }
        }
        overlay(NamePill())
        noteMarks()
        noteDropping(madeBy: kit)
        noteFiles()
        pullCommands()
    }

    /// Each is about the line clicked, or the one the keys are on.
    private mutating func pullCommands() {
        func isWritable(_ subject: CommandSubject) -> Bool {
            subject.editor.pulledRow(for: subject).map { !subject.editor.isReadOnly(inFile: $0.page) } ?? false
        }
        func note(_ subject: CommandSubject) -> ShapeID? {
            subject.editor.pulledRow(for: subject).flatMap { subject.editor.pulledNote($0.row, of: $0.page) }
        }
        /// Whether it's one note's words, which are asked about by name, and any other pull by formula.
        func isUse(_ subject: CommandSubject) -> Bool {
            subject.editor.pulledRow(for: subject).map { subject.editor.service(PullEntry.self)?.use($0.row.pull, of: $0.page) != nil } ?? false
        }
        command(.useAnotherNote, title: PullStyle.useAnother, runs: .whenIdle, isEnabled: { isWritable($0) && isUse($0) }) { subject in
            if let found = subject.editor.pulledRow(for: subject) { subject.editor.openNameField(found.row.pull, of: found.page) }
        }
        command(.editPullFormula, title: PullStyle.editFormula, runs: .whenIdle, isEnabled: { isWritable($0) && !isUse($0) }) { subject in
            if let found = subject.editor.pulledRow(for: subject) { subject.editor.openPullFormula(found.row.pull, of: found.page) }
        }
        command(.goToPulledNote, title: PullStyle.goToNote, runs: .whenIdle, isEnabled: { note($0) != nil }) { subject in
            if let found = subject.editor.pulledRow(for: subject) { subject.editor.goToPulledNote(found.row, of: found.page) }
        }
        command(.keepPullAsText, title: PullStyle.keepAsText, runs: .whenIdle, isEnabled: isWritable) { subject in
            if let found = subject.editor.pulledRow(for: subject) { subject.editor.keepPullAsText(found.row.pull, of: found.page) }
        }
        command(.removePull, title: PullStyle.remove, runs: .whenIdle, isEnabled: isWritable) { subject in
            if let found = subject.editor.pulledRow(for: subject) { subject.editor.removePull(found.row.pull, of: found.page) }
        }
        // While the keys are on a line, ahead of whatever else each does.
        shortcut(KeyChord(KeyChord.downArrow.key, .command), PullStyle.goToNote, joining: [.goToPulledNote])
        shortcut(.delete, PullStyle.remove, joining: [.removePull])
        shortcut(.deleteForward, PullStyle.remove, joining: [.removePull])
        contextMenu(SkillFile.self) {
            MenuItem(command: .useAnotherNote, title: PullStyle.useAnother, in: PullMenuGroup.self)
            MenuItem(command: .editPullFormula, title: PullStyle.editFormula, in: PullMenuGroup.self)
            MenuItem(command: .goToPulledNote, title: PullStyle.goToNote, in: PullMenuGroup.self)
            MenuItem(command: .keepPullAsText, title: PullStyle.keepAsText, in: PullMenuGroup.self)
            MenuItem(command: .removePull, title: PullStyle.remove, in: PullMenuGroup.self)
        }
    }
}

/// Where a pull's items are in a page's menu.
enum PullMenuGroup: MenuGroup {}
