import AppKit
import Canvas
import DetailPanel
import Observation
import Selection
import SwiftUI
import Titles

// The side panel of a skill and of a file: what a skill is for, where it's saved and what its files cost, and the same of one file. Its name
// is the header's, as any title is.

/// A skill's tab, before those every shape has.
enum SkillTab {}
extension SkillTab: DetailTab {
    static var title: String { "Skill" }
    static var order: Order<Self> { .first }
}

enum SkillFileTab {}
extension SkillFileTab: DetailTab {
    static var title: String { "File" }
    static var order: Order<Self> { .first }
}

/// That something a skill's panel says has changed: read by the panel, which hears only of its own shape's record.
@MainActor @Observable
final class SkillsTold {
    var count = 0
}

/// A note of a skill: its name, and its words, after its board's name where that's another.
public struct SkillNote: Identifiable, Equatable, Sendable {
    public let id: ShapeID
    public let name: String
    public let detail: String
}

extension CanvasEditor {
    /// The notes a skill holds, and those its files take words from.
    fileprivate func skillNoteIDs(of skill: ShapeID) -> Set<ShapeID> {
        guard let contents = SkillContents(of: skill, on: document) else { return [] }
        let files = Set(contents.files.map(\.id))
        let held = shapeContext.contents(of: skill).filter { !files.contains($0) }.compactMap { document[$0].flatMap(noteShown)?.id }
        return files.reduce(into: Set(held)) { $0.formUnion(promptBoard?.notes(usedBy: $1) ?? []) }
    }

    /// The same as the skill's panel lists them, by name.
    public func skillNotes(of skill: ShapeID) -> [SkillNote] {
        let home = file.board(containing: skill)
        return skillNoteIDs(of: skill).compactMap { id -> SkillNote? in
            guard let record = file.record(id), let name = noteName(record) else { return nil }
            var words = NamedNote.run(wordsBesideName(of: record))
            if let board = file.board(containing: id), board != home { words = NoteListStyle.on(boardName(board), words) }
            return SkillNote(id: id, name: name, detail: words)
        }.sorted { a, b in
            let order = a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.id.description < b.id.description : order == .orderedAscending
        }
    }
}

/// A file as the skill's panel lists it.
struct SkillRow: Identifiable, Equatable {
    let id: ShapeID
    let path: String
    let symbol: String
    let detail: String
}

extension SkillPanelState: EditorService {
    /// Its files, or its own words, may have changed with nothing said of the shape the panel is of.
    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard let id = editor.selection, let record = editor.document[id], record.kind == Skill.kind || record.kind == SkillFile.kind else { return }
        let skill = record.kind == Skill.kind ? id : record.container
        let isItsOwn = changes.replacedDocument || changes.fileValues.contains(PulledLinesProperty.key)
            || changes.shapeIDs.contains { changed in
                changed == skill || [changes.before(changed), editor.document[changed]].contains { $0.map { $0.container == skill } == true }
            }
            // A note of it on another board.
            || skill.map { !editor.skillNoteIDs(of: $0).isDisjoint(with: changes.elsewhere) } == true
        if isItsOwn { told.count += 1 }
    }
}

/// What the panel of a skill, or of one of its files, reads and does.
@MainActor
final class SkillPanelState {
    private unowned let editor: CanvasEditor
    fileprivate let told = SkillsTold()
    /// Each file's tokens, as its text was read.
    private var tokens: [ShapeID: (text: String, pulls: KeptPulls, count: Int)] = [:]

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.promptBoard?.whenSaid { [weak self] id, said in
            // Never the parameter: the board keeps this closure, and the editor keeps the board.
            guard let self, said == .uses || said == .words || self.editor.selection == id else { return }
            told.count += 1
        }
    }

    /// Read by a view that goes by what's said here, to be drawn again.
    func follow() { _ = told.count }

    // MARK: A skill

    private func main(of skill: ShapeID) -> SkillContents.File? { SkillContents(of: skill, on: editor.document)?.main }

    func description(of skill: ShapeID) -> String { described(skill)?.words.text ?? "" }

    /// Its `SKILL.md`, and the description that has, its pulls as their words.
    private func described(_ skill: ShapeID) -> (main: ShapeID, words: WrittenPulls)? {
        main(of: skill).map { ($0.id, editor.shownPulls.saying(FrontMatter($0.props.text)?.description ?? "", of: $0.id)) }
    }

    /// What of `SKILL.md`'s fields can't be read, so nothing is written over it.
    func problem(of skill: ShapeID) -> String? {
        main(of: skill).flatMap { FrontMatter($0.props.text)?.problem }.map { "Can’t read line \($0.line)" }
    }

    func canDescribe(_ skill: ShapeID) -> Bool {
        main(of: skill).map { !editor.isReadOnly(inFile: $0.id) } == true && problem(of: skill) == nil
    }

    /// Writes the description where it is, the run of typing one step.
    func describe(_ skill: ShapeID, as words: String) {
        guard let (main, was) = described(skill) else { return }
        editor.transact(SkillPanelStyle.describeStep, coalescing: AnyHashable([AnyHashable(skill), AnyHashable("description")])) { transaction in
            transaction.update(inFile: main, as: SkillFile.self) { file in
                file.props.text = FrontMatter.setting("description", to: words.isEmpty ? nil : was.source(typed: words), in: file.props.text)
            }
        }
    }

    func rows(of skill: ShapeID) -> [SkillRow] {
        guard let contents = SkillContents(of: skill, on: editor.document) else { return [] }
        let unlinked = editor.skillLinks(in: skill)?.unlinked ?? []
        return contents.files.map { file in
            let kind = PageMarkStyle.kind(of: file.props)
            let tokens = file.props.isPage ? tokens(of: file.id, saying: file.props.text) : 0
            let count = file.props.isPage ? "\(PageSheet.tokenText(tokens)) \(tokens == 1 ? "token" : "tokens")"
                : PageMarkStyle.size(of: file.props) ?? ""
            return SkillRow(id: file.id, path: file.path?.text ?? SkillWords.untitledFile,
                            symbol: kind == "script" ? "terminal" : kind == "picture" ? "photo" : SkillFileStyle.symbol,
                            detail: [unlinked.contains(file.id) ? PageMarkStyle.notLinked : "", count].filter { !$0.isEmpty }.joined(separator: " · "))
        }
    }

    func noteRows(of skill: ShapeID) -> [SkillNote] { editor.skillNotes(of: skill) }
    func hasNotes(_ skill: ShapeID) -> Bool { !editor.skillNoteIDs(of: skill).isEmpty }

    /// Whether Save To… and the rest have a board to be pressed on.
    func notice(of skill: ShapeID) -> CardNotice? { editor.promptBoard?.notice(of: skill) }
    func isOnDisk(_ skill: ShapeID) -> Bool { editor.promptParts?.folder?.isOnDisk(skill) == true }
    func showInFinder(_ skill: ShapeID) { editor.promptParts?.folder?.showInFinder(skill) }

    /// Presses a choice of what's said of where it's saved. The list Save To… opens hangs from the card, so that's brought into view first.
    func choose(_ choice: CardNotice.Choice.ID, of skill: ShapeID) {
        editor.revealIfOffscreen([skill])
        editor.promptBoard?.choose(choice, of: skill)
    }

    func isPlugins(_ skill: ShapeID) -> Bool { editor.document[skill]?.typed(as: Skill.self)?.props.origin != nil }
    var canCopy: Bool { editor.skillKeeper?.canMake == true }
    func copy(_ skill: ShapeID) { editor.skillKeeper?.makeCopy(of: skill) }

    func goTo(_ file: ShapeID) {
        _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.goTo([file]) }
    }

    // MARK: A file

    /// About what reading the file costs, its pulls written out as a run has them.
    func tokens(of file: ShapeID, saying text: String) -> Int {
        let pulls = editor.file[PulledLinesProperty.self]
        if let kept = tokens[file], PageSheet.isSameBytes(kept.text, text), kept.pulls == pulls { return kept.count }
        let isMain = FilePath(editor.shape(inFile: file)?[TitleProperty.self] ?? "")?.isMain == true
        let count = PageCost.tokens(of: GuardedPulls(pulls).writtenOut(text, of: file), isMain: isMain)
        tokens[file] = (text, pulls, count)
        return count
    }

    func isUnlinked(_ file: ShapeID) -> Bool { editor.service(PageMarks.self)?.isUnlinked(file) == true }
    func file(_ id: ShapeID) -> SkillFile? { editor.shape(inFile: id)?.typed(as: SkillFile.self)?.props }
}

@MainActor
enum SkillPanelStyle {
    static let describeStep = "Change Description"
    static let description = "Description"
    static let folder = "Folder"
    static let files = "Files"
    static let notes = "Notes"
    static let note = "note.text"
    static let tokens = "Tokens"
    static let size = "Size"
    static let spacing: CGFloat = 6

    static func about(_ count: Int) -> String { "about \(count.formatted())" }
}

private struct SkillDescription: View {
    let skill: ShapeID
    let state: SkillPanelState

    var body: some View {
        state.follow()
        return VStack(alignment: .leading, spacing: SkillPanelStyle.spacing) {
            DetailTextArea(Binding(get: { state.description(of: skill) }, set: { state.describe(skill, as: $0) }),
                           placeholder: "What it does, and when to use it", label: SkillPanelStyle.description, onCommit: {})
                .disabled(!state.canDescribe(skill))
            if let problem = state.problem(of: skill) {
                Text(problem).font(Font.caption).foregroundStyle(.red)
            } else if state.description(of: skill).count >= PageStyle.descriptionCounts {
                Text("\(state.description(of: skill).count.formatted()) / \(PageStyle.descriptionLimit.formatted())")
                    .font(Font.caption).foregroundStyle(state.description(of: skill).count > PageStyle.descriptionLimit ? .red : .orange)
            }
        }
    }
}

private struct SkillFolderView: View {
    let skill: ShapeID
    let state: SkillPanelState

    var body: some View {
        state.follow()
        let notice = state.notice(of: skill)
        return VStack(alignment: .leading, spacing: SkillPanelStyle.spacing) {
            if let path = notice?.path {
                Text(path).font(Font.caption.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled).help(path)
            }
            let words = [notice?.words ?? (state.isPlugins(skill) ? SkillWords.fromPlugin : ""), notice?.code ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            if !words.isEmpty {
                Text(words).font(Font.caption).foregroundStyle(notice?.tone == .red ? .red : notice?.tone == .amber ? .orange : .secondary)
            }
            HStack(spacing: SkillPanelStyle.spacing) {
                ForEach(notice?.choices ?? []) { choice in
                    Button(choice.title) { state.choose(choice.id, of: skill) }
                }
                if state.isOnDisk(skill) { Button(FolderStyle.showInFinder) { state.showInFinder(skill) } }
                if state.isPlugins(skill), state.canCopy { Button(SkillWords.copy) { state.copy(skill) } }
            }
        }
    }
}

private struct SkillFilesList: View {
    let skill: ShapeID
    let state: SkillPanelState

    var body: some View {
        state.follow()
        let rows = state.rows(of: skill)
        return DetailRowList(rows.map { row in DetailRowItem(id: row.id) { state.goTo(row.id) } }, label: SkillPanelStyle.files) { item in
            if let row = rows.first(where: { $0.id == item.id }) {
                DetailShapeRow(symbol: row.symbol, name: row.path, detail: row.detail, detailTruncation: .tail)
                    .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct SkillNotesList: View {
    let skill: ShapeID
    let state: SkillPanelState

    var body: some View {
        state.follow()
        let rows = state.noteRows(of: skill)
        return DetailRowList(rows.map { row in DetailRowItem(id: row.id) { state.goTo(row.id) } }, label: SkillPanelStyle.notes) { item in
            if let row = rows.first(where: { $0.id == item.id }) {
                DetailShapeRow(symbol: SkillPanelStyle.note, name: row.name, detail: row.detail, detailTruncation: .tail)
                    .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct SkillFileFacts: View {
    let id: ShapeID
    /// Read again as it's typed; what else is said of it, the state tells.
    let file: SkillFile
    let state: SkillPanelState

    var body: some View {
        state.follow()
        return VStack(alignment: .leading, spacing: SkillPanelStyle.spacing) {
            if let asset = file.asset {
                LabeledContent(SkillPanelStyle.size, value: ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file))
            } else {
                LabeledContent(SkillPanelStyle.tokens, value: SkillPanelStyle.about(state.tokens(of: id, saying: file.text)))
            }
            if state.isUnlinked(id) { Text(PageMarkStyle.notLinked).font(Font.caption).italic().foregroundStyle(.secondary) }
        }
    }
}

extension PluginRegistrar {
    /// The skill's and the file's sections. No kit switches a section, so they stay with the kit off.
    mutating func skillPanels() {
        service { SkillPanelState(editor: $0) }
        details(Skill.self) {
            DetailSection(SkillPanelStyle.description, in: SkillTab.self) { $skill in
                if let state = $skill.service(SkillPanelState.self) { SkillDescription(skill: $skill.shapeID, state: state) }
            }
            .enabledWhileReadOnly()
            DetailSection(SkillPanelStyle.folder, in: SkillTab.self) { $skill in
                if let state = $skill.service(SkillPanelState.self) { SkillFolderView(skill: $skill.shapeID, state: state) }
            }
            .enabledWhileReadOnly()
            DetailSection(SkillPanelStyle.files, in: SkillTab.self) { $skill in
                if let state = $skill.service(SkillPanelState.self) { SkillFilesList(skill: $skill.shapeID, state: state) }
            }
            .enabledWhileReadOnly()
            DetailSection(SkillPanelStyle.notes, in: SkillTab.self) { $skill in
                if let state = $skill.service(SkillPanelState.self) { SkillNotesList(skill: $skill.shapeID, state: state) }
            }
            .enabledWhileReadOnly()
            .shownWhile { skill, context in context.service(SkillPanelState.self)?.hasNotes(skill.id) == true }
        }
        details(SkillFile.self) {
            DetailSection(in: SkillFileTab.self, id: "skill.file") { $file in
                if let state = $file.service(SkillPanelState.self) { SkillFileFacts(id: $file.shapeID, file: file, state: state) }
            }
            .enabledWhileReadOnly()
        }
    }
}
