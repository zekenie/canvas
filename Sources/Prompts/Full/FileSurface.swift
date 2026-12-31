import AppKit
import Canvas
import FullPage

/// A file's words typed in on its full page: all of it unfolded at the width the page reads at, its card left as it is.
@MainActor
final class FileSurface: PageSurface {
    let shapeID: ShapeID
    /// Weak: the view typed in may be there for a moment after its window closed, and what was written just before has it read the file then.
    private weak var editor: CanvasEditor?
    var width: CGFloat = SkillFileStyle.width
    private var editing: PageEditing?
    /// The keyboard out of the words, to the list.
    var left: (@MainActor () -> Void)?

    init(_ file: ShapeID, editor: CanvasEditor) {
        shapeID = file
        self.editor = editor
    }

    var shape: ShapeRecord<SkillFile>? { editor?.shape(inFile: shapeID)?.typed(as: SkillFile.self) }
    var startPoint: CGPoint? { nil }
    var startClickCount: Int { 0 }
    var frame: CGRect? { nil }
    var isReadOnly: Bool { editor?.isReadOnly(inFile: shapeID) ?? true }
    var isLive: Bool { shape != nil }
    var walksPresses: Bool { true }

    func service<S: EditorService>(_ type: S.Type) -> S? { editor?.service(type) }

    /// Typing is a step until the keyboard leaves it.
    func update(_ change: (inout SkillFile) -> Void) {
        editor?.transact(PageFileStep.typing, coalescing: PageFileStep(page: shapeID)) { transaction in
            transaction.update(inFile: shapeID) { $0.modify(as: SkillFile.self) { change(&$0.props) } }
        }
    }

    func end() { left?() }

    func showCaret(_ rect: CGRect, in view: NSView) { view.scrollToVisible(rect.insetBy(dx: 0, dy: -PageStyle.lineHeight)) }

    func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet {
        var reading = editor?.promptBoard?.reading(of: shape.id) ?? PageReading()
        // All of it, unfolded and with every pulled line: what's typed in is the whole page.
        let whole = PageEdits.chunk(.whole, of: shape.props.text, isMain: PageSheet.Source(shape, reading: nil).isMain)
        reading.editing = editing ?? PageEditing(isUnfolded: true, chunk: .whole, first: whole.line, lines: whole.lines(holding: whole.text))
        reading.isWhole = true
        return PageSheet(PageSheet.Source(shape, reading: reading, width: width), page: shape, looks: service(PageLooks.self))
    }

    func say(_ editing: PageEditing) { self.editing = editing }

    /// The file was written from outside: its lines are counted again.
    func forget() { editing = nil }

    func walkedPast(forward _: Bool) -> Bool {
        left?()
        return true
    }

    /// One click goes: to the file in this view, or to a heading of this one.
    func press(_ pill: PagePill, clicks _: Int) {
        if pill.isMissing { return offer(pill) }
        guard let editor, let target = pill.target, editor.shape(inFile: target) != nil else { return }
        editor.followFromPage(PartAddress(target, part: pill.anchor.map(PartID.heading)))
    }

    /// Shown where a pill's choices are put up.
    var popUp: (@MainActor (NSMenu) -> Void)?

    private func offer(_ pill: PagePill) { _ = editor?.offerChoices(for: pill, on: shapeID, show: popUp) }

    func keys(of press: CardPress) -> (below: (@MainActor () -> Void)?, remove: (@MainActor () -> Void)?) {
        guard let row = press.id as? PulledRow else { return (nil, nil) }
        let id = shapeID
        let below: @MainActor () -> Void = { [weak editor] in
            guard let editor, let note = editor.pulledNote(row, of: id) else { return }
            editor.goFromPage(to: note)
        }
        let remove: @MainActor () -> Void = { [weak editor] in editor?.removePull(row.pull, of: id) }
        return (below, isReadOnly ? nil : remove)
    }
}

/// A full page's typing, one step while it goes on.
struct PageFileStep: Hashable {
    static let typing = "Typing"
    let page: ShapeID
}
