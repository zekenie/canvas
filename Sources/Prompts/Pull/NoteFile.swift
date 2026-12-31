import Canvas
import ContextMenus
import Mentions
import Selection

// Turn into File: a note a skill holds made one of its files, where it is. A file's own Turn into Note is the way back.

extension CanvasCommand {
    static let turnNoteIntoFile = CanvasCommand("turn-note-into-file")
}

/// Where a note's own item is in its menu: before what it's made from.
enum NoteFileMenuGroup {}
extension NoteFileMenuGroup: MenuGroup {
    static var order: Order<Self> { .before(StateMenuGroup.self) }
}

private enum NoteFileStyle {
    static let turnIntoFile = "Turn into File"
}

extension CanvasEditor {
    /// Whether a note can be made a file: one a skill holds.
    fileprivate func canTurnIntoFile(_ id: ShapeID) -> Bool {
        guard let record = document[id], registry.isTextCard(record.kind), record.container.flatMap({ document[$0] })?.kind == Skill.kind else { return false }
        return !isReadOnly(inFile: id)
    }

    /// Each note made a file of its skill, called by its name, in one step: a page of the skill that said its words links to the file, and
    /// one that said a field of it keeps that as text, a file having none.
    fileprivate func turnNotesIntoFiles(_ notes: [ShapeID]) {
        transact(NoteFileStyle.turnIntoFile) { transaction in
            for id in notes where canTurnIntoFile(id) {
                guard let record = transaction.document[id], let skill = record.container, let words = try? cardWords(of: id).get(),
                      let files = SkillContents(of: skill, on: transaction.document)?.files,
                      transaction.turnIntoFile(id, saying: words.typed.isEmpty ? words.text : words.typed,
                                               at: FilePath(pageFor: noteName(record) ?? ""), in: skill),
                      let made = transaction.document[id]?.typed(as: SkillFile.self)?.path else { continue }
                for file in files where !isReadOnly(inFile: file.id) {
                    guard let path = file.path else { continue }
                    for marker in PullMarker.all(in: file.props.text) {
                        guard let page = transaction.document[file.id]?.typed(as: SkillFile.self), let use = page.pullFormula(marker.id).flatMap(NoteUse.init),
                              use.note == id else { continue }
                        if use.field == nil {
                            let link = PageLinkEdits.link(made.name, to: made.written(from: path))
                            transaction.update(file.id, as: SkillFile.self) { $0.props.text = PullMarker.replacing(marker.id, in: page.props.text, by: [link]) }
                            transaction.setPullFormula(nil, marker.id, of: file.id)
                        } else {
                            _ = transaction.keepAsText(marker.id, of: file.id, saying: promptBoard?.answer(to: marker.id, on: file.id)?.lines.map(\.text) ?? [])
                        }
                    }
                }
            }
        }
    }
}

extension PluginRegistrar {
    mutating func noteFiles() {
        command(.turnNoteIntoFile, title: NoteFileStyle.turnIntoFile, runs: .whenIdle, isEnabled: { subject in
            !subject.shapes.isEmpty && subject.shapes.allSatisfy { subject.editor.canTurnIntoFile($0) }
        }) { subject in
            subject.editor.turnNotesIntoFiles(subject.shapes)
        }
        contextMenuForCanvas {
            MenuItem(command: .turnNoteIntoFile, in: NoteFileMenuGroup.self)
        }
    }
}
