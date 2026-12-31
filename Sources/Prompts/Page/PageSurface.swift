import AppKit
import Canvas

/// What a file's words are typed on: its card on the board, or its page filling the window. `PageEditorView` is the same on both, so a
/// file is one text, typed in one way, with one undo.
@MainActor
protocol PageSurface: AnyObject {
    var shapeID: ShapeID { get }
    var shape: ShapeRecord<SkillFile>? { get }
    /// Where typing was asked for, in world units, and with how many clicks; nil where it wasn't by a press.
    var startPoint: CGPoint? { get }
    var startClickCount: Int { get }
    var frame: CGRect? { get }
    var isReadOnly: Bool { get }
    /// Whether it's typed on still: a view may be there for a moment after.
    var isLive: Bool { get }
    /// Whether what's pressed on it beside its words (pulled lines, what's asked) is a stop of the keyboard's there: a card's are parts of
    /// its shape.
    var walksPresses: Bool { get }
    func service<S: EditorService>(_ type: S.Type) -> S?
    func update(_ change: (inout SkillFile) -> Void)
    /// Whether the words are a file's. An answer's are only words: no link in them is a pill, no list opens at `@`, `=` or `{{`, and nothing is
    /// pulled in.
    var isPage: Bool { get }
    /// What VoiceOver calls the text.
    var label: String { get }
    /// Whether the words are drawn quiet, as those of an answer that's been replaced are.
    var isQuiet: Bool { get }
    /// Escape: the typing is over.
    func end()
    /// ⌘↩: the same, unless it's more.
    func commit()
    func showCaret(_ rect: CGRect, in view: NSView)
    /// The page composed as it's typed on, told which part of it is by `say`.
    func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet
    func say(_ editing: PageEditing)
    /// Past the first stop or the last: whether the surface took the keyboard on. Else the next file is typed in.
    func walkedPast(forward: Bool) -> Bool
    /// A pill pressed in the words.
    func press(_ pill: PagePill, clicks: Int)
    /// What ⌘↓ and ⌫ do at a stop over something pressed; nil for nothing.
    func keys(of press: CardPress) -> (below: (@MainActor () -> Void)?, remove: (@MainActor () -> Void)?)
}

extension PageSurface {
    var isPage: Bool { true }
    var label: String { "Page" }
    var isQuiet: Bool { false }
    func commit() { end() }
}

/// The card on the board.
final class CardSurface: PageSurface {
    private let context: EditContext<SkillFile>

    init(_ context: EditContext<SkillFile>) { self.context = context }

    var shapeID: ShapeID { context.shapeID }
    var shape: ShapeRecord<SkillFile>? { context.shape }
    var startPoint: CGPoint? { context.startPoint }
    var startClickCount: Int { context.startClickCount }
    var frame: CGRect? { context.frame }
    var isReadOnly: Bool { false }
    var isLive: Bool { context.service(PageHooks.self)?.editor.editingShapeID == shapeID }
    var walksPresses: Bool { false }
    func service<S: EditorService>(_ type: S.Type) -> S? { context.service(type) }
    func update(_ change: (inout SkillFile) -> Void) { context.update(change) }
    func end() { context.end() }
    func showCaret(_ rect: CGRect, in _: NSView) { context.keepInView(rect) }

    func sheet(of shape: ShapeRecord<SkillFile>) -> PageSheet {
        PageSheet.of(shape, reading: service(PromptBoard.self)?.reading(of: shape.id), looks: service(PageLooks.self))
    }

    func say(_ editing: PageEditing) { service(PromptBoard.self)?.say(editing, of: shapeID) }
    func walkedPast(forward _: Bool) -> Bool { false }
    func keys(of _: CardPress) -> (below: (@MainActor () -> Void)?, remove: (@MainActor () -> Void)?) { (nil, nil) }

    func press(_ pill: PagePill, clicks: Int) {
        guard let hooks = service(PageHooks.self) else { return }
        if hooks.pressPill?(pill, shapeID) != true, clicks == 2 { hooks.follow(pill) }
    }
}
