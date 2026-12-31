import Adornments
import AppKit
import Canvas
import FullPage
import Mentions
import Selection
import Titles
import Topology

// What's said by a note: the pages that take its words, or in a skill that none does, and the name it's still to be given there. A pill that
// stands for a note says the same.

/// The first page that takes a note's words.
public enum NoteUsedChip {}
extension NoteUsedChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
    public static var order: Order<Self> { .after(TitlePill.self) }
    public static var standsByTab: Bool { true }
}
extension NoteUsedChip: ClickableAdornment {
    public static func click(_ click: AdornmentClick, in editor: CanvasEditor) {
        guard let record = editor.shape(inFile: click.shape), let note = editor.noteShown(by: record), let page = editor.firstPage(using: note.id)?.page else { return }
        editor.goFromNote(to: page.id)
    }
}

/// How many pages more, listed by a press.
public enum NoteMoreChip {}
extension NoteMoreChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
    public static var order: Order<Self> { .after(NoteUsedChip.self) }
    public static var standsByTab: Bool { true }
}
extension NoteMoreChip: ClickableAdornment {
    public static var partRole: PartRole { .menuButton }
    public static func click(_ click: AdornmentClick, in editor: CanvasEditor) {
        guard let record = editor.shape(inFile: click.shape), let note = editor.noteShown(by: record) else { return }
        let pages = editor.pages(using: note.id), names = pages.map(NoteMarkStyle.name)
        let menu = NSMenu()
        for (page, name) in zip(pages, names).dropFirst() {
            // Two of one name are two skills'.
            let skill = names.filter { $0 == name }.count > 1 ? page.container.flatMap(editor.file.record).flatMap(editor.registry.title) : nil
            menu.addItem(NSMenuItem(title: skill.map { "\($0)/\(name)" } ?? name) { [weak editor] in editor?.goFromNote(to: page.id) })
        }
        editor.popUpMenu(menu, below: click.rect)
    }
}

/// That no page takes the words of a note a skill holds.
public enum NoteUnusedChip {}
extension NoteUnusedChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
    public static var order: Order<Self> { .after(TitlePill.self) }
    public static var standsByTab: Bool { true }
}

extension CanvasEditor {
    /// The pages that take a note's words, the one a press goes to first: its own skill's before others', those of the board shown, `SKILL.md`,
    /// then as they stand.
    func pages(using note: ShapeID) -> [AnyShapeRecord] { placedPages(using: note).sorted { $0.place < $1.place }.map(\.page) }

    /// The first of them, and how many there are: what a chip says, asked as it's drawn, with nothing put in order.
    fileprivate func firstPage(using note: ShapeID) -> (page: AnyShapeRecord, of: Int)? {
        let pages = placedPages(using: note)
        return pages.min { $0.place < $1.place }.map { ($0.page, pages.count) }
    }

    /// Each with where it stands among them, read once.
    private func placedPages(using note: ShapeID) -> [(page: AnyShapeRecord, place: (Int, Int, Int, CGFloat, CGFloat))] {
        guard let pages = promptBoard?.pages(using: note), !pages.isEmpty else { return [] }
        let file = file, home = file.record(note)?.container
        return pages.compactMap(file.record).map { page in
            let typed = page.typed(as: SkillFile.self), frame = typed?.props.frame ?? .zero
            return (page, (page.container == home ? 0 : 1, file.board(containing: page.id) == board ? 0 : 1, typed?.path?.isMain == true ? 0 : 1,
                           frame.minY, frame.minX))
        }
    }

    /// Whether it's a note a skill holds itself, or a pill there that names one.
    fileprivate func isHeldBySkill(_ record: AnyShapeRecord) -> Bool {
        record.container.flatMap(file.record)?.kind == Skill.kind && noteShown(by: record).map { registry.isTextCard($0.kind) } == true
    }

    /// To a page from the note it takes, on any board.
    fileprivate func goFromNote(to page: ShapeID) {
        endEditing()
        if self.page != nil { closePage() }
        goTo([page])
    }

    /// What VoiceOver says of where a note's words are taken.
    fileprivate func noteUses(of record: AnyShapeRecord) -> String? {
        guard let note = noteShown(by: record) else { return nil }
        if let first = firstPage(using: note.id) { return NoteMarkStyle.used(in: NoteMarkStyle.name(of: first.page), and: first.of - 1) }
        return isHeldBySkill(record) ? NoteMarkStyle.notUsed : nil
    }
}

extension CanvasEditor {
    /// What's pointed at, with the pointer or by the keys on what lights it; and what each of them stands for, as a reference does.
    var pointedShapes: Set<ShapeID> {
        let pointed = hoveredShapes + focusedPartLights
        return pointed.isEmpty ? [] : Set(pointed + pointed.compactMap { file.record($0).flatMap(noteShown)?.id })
    }

    /// Whether a note is, or the card on the board shown that its board is opened from.
    func isPointed(_ note: ShapeID, in pointed: Set<ShapeID>) -> Bool {
        !pointed.isEmpty && (pointed.contains(note) || onBoard(note).map(pointed.contains) == true)
    }

    /// The pages of the board shown whose words are lit, and the skills they're in: a hover that dims the rest leaves them as they are.
    fileprivate var litPages: [ShapeID] {
        let pointed = pointedShapes
        guard !pointed.isEmpty, let board = promptBoard else { return [] }
        let pages = Set(board.takenNotes.filter { isPointed($0, in: pointed) }.flatMap(board.pages)).filter { document[$0] != nil }
        return Array(pages.union(pages.compactMap { document[$0]?.container }))
    }
}

extension ShapeCapability {
    /// The kinds whose shapes stand for others, as a reference does.
    fileprivate static let standingIn = ShapeCapability("standing for others") { $0.registry.standIns.kinds.contains($0.kind) }
}

extension ScopedRegistrar {
    /// The chips, and what VoiceOver says, of a note or of what stands for one.
    fileprivate mutating func noteChips() {
        adornment(NoteUsedChip.self) { record, context in
            guard let editor = context.service(PullService.self)?.editor, let note = editor.noteShown(by: record), let page = editor.firstPage(using: note.id)?.page
            else { return nil }
            let name = NoteMarkStyle.name(of: page)
            return AdornmentLabel(name, systemImage: SkillFileStyle.symbol).tinted(NoteMarkStyle.tint).spoken(NoteMarkStyle.used(in: name, and: 0))
        }
        adornment(NoteMoreChip.self) { record, context in
            guard let editor = context.service(PullService.self)?.editor, let note = editor.noteShown(by: record) else { return nil }
            let more = (editor.promptBoard?.pages(using: note.id).count ?? 0) - 1
            return more > 0 ? AdornmentLabel(NoteMarkStyle.more(more)).tinted(NoteMarkStyle.tint).spoken(NoteMarkStyle.morePages(more)) : nil
        }
        adornment(NoteUnusedChip.self) { record, context in
            guard let editor = context.service(PullService.self)?.editor, editor.isHeldBySkill(record), let note = editor.noteShown(by: record),
                  editor.promptBoard?.pages(using: note.id).isEmpty != false else { return nil }
            return AdornmentLabel(NoteMarkStyle.notUsed).missing()
        }
        accessibility { record, editor in editor.noteUses(of: record).map { AccessibleTraits(states: [$0]) } }
    }
}

extension PluginRegistrar {
    /// What notes, frames and the pills that stand for them say of the pages that take their words.
    mutating func noteMarks() {
        forShapes(holding: TitleProperty.self) { named in
            named.noteChips()
            named.titlePillLook { record, title, context in
                guard title == nil, let editor = context.service(PullService.self)?.editor, editor.registry.isTextCard(record.kind),
                      editor.isHeldBySkill(record) || editor.service(NoteNaming.self)?.offered == record.id else { return nil }
                return TitlePillLook(placeholder: NoteMarkStyle.unnamed)
            }
        }
        service { NoteNaming($0) }
        selectionChanged { editor, _, _ in editor.service(NoteNaming.self)?.look() }
        forShapes(adopting: .standingIn) { $0.noteChips() }
        outlines { Outlines(undimmed: $0.litPages) }
    }
}

/// The note a name is offered for where no skill holds it: one with none, selected alone, on a board with a skill or a prompt, where a name
/// is what puts its words in one.
@MainActor
final class NoteNaming {
    private unowned let editor: CanvasEditor
    private var skills = KindOnBoard(Skill.kind), prompts = KindOnBoard(PromptCard.kind)
    private(set) var offered: ShapeID?

    init(_ editor: CanvasEditor) { self.editor = editor }

    func look() {
        let was = offered
        offered = editor.selectedShapeIDs.count == 1 ? editor.selectedShapeIDs.first.flatMap { takesName($0) ? $0 : nil } : nil
        if offered != was { editor.adornmentsDidChange(for: Set([was, offered].compactMap { $0 })) }
    }

    private func takesName(_ id: ShapeID) -> Bool {
        guard let note = editor.document[id], editor.registry.isTextCard(note.kind), editor.registry.title(of: note) == nil else { return false }
        return !skills.ids(in: editor).isEmpty || !prompts.ids(in: editor).isEmpty
    }
}

extension NoteNaming: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        skills.follow(changes, in: editor)
        prompts.follow(changes, in: editor)
    }

    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) { look() }

    func boardDidChange(_: BoardChange, in _: CanvasEditor) {
        skills.forget()
        prompts.forget()
    }
}

@MainActor
enum NoteMarkStyle {
    static let tint = AdornmentTint(.systemPurple, ink: PageStyle.pulledInk, edge: .clear, style: .light)
    static let notUsed = "not used"
    static let unnamed = "Name"

    static func name(of page: AnyShapeRecord) -> String { page[TitleProperty.self] ?? SkillFileStyle.placeholder }
    static func more(_ count: Int) -> String { "+\(count)" }
    static func morePages(_ count: Int) -> String { "\(count) more \(count == 1 ? "page" : "pages")" }
    static func used(in page: String, and more: Int) -> String { more == 0 ? "used in \(page)" : "used in \(page) and \(more) more" }
}
