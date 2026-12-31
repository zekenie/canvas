import AppKit
import Canvas
import ContextMenus
import Selection

/// A file's own items: typing in it, seeing it where it's saved, and taking it out of its skill as a note.
extension CanvasCommand {
    static let editFile = CanvasCommand("edit-file")
    static let showFileInFinder = CanvasCommand("show-file-in-finder")
    static let openFileInEditor = CanvasCommand("open-file-in-editor")
    static let turnFileIntoNote = CanvasCommand("turn-file-into-note")
    static let openHeadings = CanvasCommand("open-file-headings")
    static let closeToLine = CanvasCommand("close-file-to-line")
}

extension CanvasEditor {
    /// The one file a command is for, if it's for one.
    fileprivate func file(of shapes: [ShapeID]) -> ShapeRecord<SkillFile>? { shapes.count == 1 ? document[shapes[0]]?.typed(as: SkillFile.self) : nil }

    /// The one file a command is for, if it's in a folder the person saves it to.
    func savedFile(of shapes: [ShapeID]) -> ShapeID? {
        guard let file = file(of: shapes), promptParts?.folder?.isOnDisk(file.id) == true else { return nil }
        return file.id
    }

    /// The one file a command is for, if its card is that much of it.
    fileprivate func file(of shapes: [ShapeID], folded fold: FileFold) -> ShapeID? {
        file(of: shapes).flatMap { $0.props.fold == fold && !isReadOnly(inFile: $0.id) ? $0.id : nil }
    }

    /// Whether a file can leave its skill as a note: a page that isn't `SKILL.md`.
    fileprivate func canTurnIntoNote(_ id: ShapeID) -> Bool {
        guard let file = document[id]?.typed(as: SkillFile.self), file.props.isPage, file.path?.isMain != true else { return false }
        return !isReadOnly(inFile: id)
    }

    /// Each file's words put down as a note to the right of its skill, clear of what's there, in one step.
    func turnFilesIntoNotes(_ files: [ShapeID]) {
        var made: [ShapeID] = []
        transact(PageMenuStyle.turnIntoNote) { transaction in
            for id in files where canTurnIntoNote(id) {
                guard let skill = transaction.document[id]?.container, let outside = shapeContext.frame(of: skill), let was = shapeContext.frame(of: id) else { continue }
                var spot = CGRect(x: outside.maxX + SkillSpace.gap, y: was.minY, width: PageMenuStyle.noteWidth, height: was.height)
                while let inTheWay = transaction.document.shapes.lazy.compactMap({ self.shapeContext.frame(of: $0) }).first(where: { $0.intersects(spot) }) {
                    spot.origin.y = inTheWay.maxY + SkillSpace.gap
                }
                if let note = transaction.turnIntoNote(id, in: spot, by: registry) { made.append(note) }
            }
        }
        if !made.isEmpty { selectedShapeIDs = made }
    }
}

extension PluginRegistrar {
    mutating func pageMenu() {
        command(.editFile, title: PageMenuStyle.edit, runs: .whenIdle, isEnabled: { subject in
            subject.editor.file(of: subject.shapes).map { $0.props.isPage && !subject.editor.isReadOnly($0.id) } == true
        }) { subject in
            if let file = subject.shapes.first { subject.editor.beginEditing(file) }
        }
        command(.showFileInFinder, title: PageMenuStyle.showInFinder, isEnabled: { $0.editor.savedFile(of: $0.shapes) != nil }) { subject in
            if let file = subject.editor.savedFile(of: subject.shapes) { subject.editor.promptParts?.folder?.showInFinder(file) }
        }
        command(.openFileInEditor, title: PageMenuStyle.openInEditor, isEnabled: { $0.editor.savedFile(of: $0.shapes) != nil }) { subject in
            if let file = subject.editor.savedFile(of: subject.shapes) { subject.editor.promptParts?.folder?.openInEditor(file) }
        }
        command(.turnFileIntoNote, title: PageMenuStyle.turnIntoNote, runs: .whenIdle, isEnabled: { subject in
            !subject.shapes.isEmpty && subject.shapes.allSatisfy { subject.editor.canTurnIntoNote($0) }
        }) { subject in
            subject.editor.turnFilesIntoNotes(subject.shapes)
        }
        for (command, title, fold) in [(CanvasCommand.openHeadings, PageMenuStyle.openHeadings, FileFold.line),
                                       (.closeToLine, PageMenuStyle.closeToLine, .opened)] {
            self.command(command, title: title, runs: .whenIdle, isEnabled: { $0.editor.file(of: $0.shapes, folded: fold) != nil }) { subject in
                if let file = subject.editor.file(of: subject.shapes, folded: fold) { subject.editor.service(PageHooks.self)?.fold(file) }
            }
        }
        contextMenu(SkillFile.self) {
            MenuItem(command: .openHeadings)
            MenuItem(command: .closeToLine)
            MenuItem(command: .editFile)
            MenuItem(command: .showFileInFinder)
            MenuItem(command: .openFileInEditor)
            MenuItem(command: .turnFileIntoNote)
            MenuItem(command: .removeLink)
        }
    }
}

enum PageMenuStyle {
    static let edit = "Edit"
    static let showInFinder = "Show in Finder"
    static let openInEditor = "Open in Editor"
    static let turnIntoNote = "Turn into Note"
    static let openHeadings = "Open Headings"
    static let closeToLine = "Close to One Line"
    static let noteWidth: CGFloat = 260
}
