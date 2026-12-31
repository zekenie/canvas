import AppKit
import Canvas
import FullPage
import Selection
import TextEditing

/// What `@`, `=` or `{{` typed into a page asks for.
public enum PageTrigger: Hashable, Sendable {
    /// `@`: a file to link.
    case link
    /// `=`: something from the board to pull in.
    case pull
    /// `{{`: a note's words, by its name.
    case note
}

/// A list open at a page's caret: the text view offers it the keys, and tells it what's typed.
@MainActor
public protocol PageList: AnyObject {
    var window: CaretListWindow? { get }
    /// The text or the caret changed: it reads again, or closes and clears `PageTextView.list`.
    func read(_ text: PageTextView)
    func close()
}

/// Where in a page typing begins.
public enum PagePlace: Hashable, Sendable {
    case name, description, body
    /// At an offset of the file's text: where typing was left.
    case caret(Int)
}

/// What other parts do with a page: each sets its own on the editor's `PageHooks`, and none is two parts' to set.
@MainActor
public final class PageHooks {
    unowned let editor: CanvasEditor
    /// The list each of `@` (Page's), `=` and `{{` (Pull's) opens where it was typed (`location`, the first character's), if any.
    public var lists: [PageTrigger: @MainActor (PageTextView, _ location: Int) -> (any PageList)?] = [:]
    /// A pill's press on a card, where it isn't going to the file (a missing one's choices): whether it was taken.
    public var pressPill: (@MainActor (PagePill, _ page: ShapeID) -> Bool)?
    /// A press on a pull's lines, on a card or typed beside (its formula): whether it was taken.
    public var pressBlock: (@MainActor (_ marker: String, _ page: ShapeID, _ clicks: Int) -> Bool)?
    /// A `}}` typed, which ends at `end`: the name before it is filled where a note has it. Pull's.
    var typedName: (@MainActor (PageTextView, _ end: Int) -> Void)?
    /// A note picked at an `@`: its words go where `range` was typed. Pull's.
    var useNote: (@MainActor (ShapeID, _ name: String, _ range: NSRange, PageTextView) -> Void)?
    /// Escape typed in a page: whether it was taken (words being worked out are left as they are). Else typing ends.
    public var escapes: (@MainActor (PageTextView) -> Bool)?
    /// Items over the page's own in its menu, for what's selected or where it was asked for (`menuPoint`): each part adds its own, set apart.
    public var menuItems: [@MainActor (PageTextView) -> [NSMenuItem]] = []
    /// What a copy from a page puts on a pasteboard besides its words, and the paste of such a copy: whether it was one, and was put in. Else
    /// the words alone are. Pull's.
    public var copies: (@MainActor (_ source: String, _ page: ShapeID, NSPasteboard) -> Void)?
    public var pastes: (@MainActor (NSPasteboard, PageTextView) -> Bool)?
    /// The files whose names are being typed, new ones.
    var naming: Set<ShapeID> = []
    /// Where typing was asked to begin, until it does.
    var wanted: (page: ShapeID, place: PagePlace)?
    /// The page being typed in.
    weak var typing: PageEditorView?

    public init(editor: CanvasEditor) { self.editor = editor }

    /// Whether a page is typed in, on its card or on its full page.
    func isTypedIn(_ page: ShapeID) -> Bool { editor.editingShapeID == page || typing.map { $0.shapeID == page && $0.isHeld } == true }

    /// The pulls' blocks where the page typed in has them, from its corner; nil where `page` isn't.
    func typedBlocks(of page: ShapeID) -> [(rect: CGRect, id: String, block: PageBlock)]? {
        typing?.shapeID == page ? typing?.sheet?.blocks : nil
    }

    /// Edits a page with the caret at the end of one of its parts.
    @discardableResult
    public func edit(_ page: ShapeID, at place: PagePlace = .body) -> Bool {
        // Ended first, or its end would take what's wanted next for its own.
        editor.endEditing()
        if editor.document[page]?.typed(as: SkillFile.self)?.props.fold == .line { fold(page) }
        wanted = (page, place)
        // Its view, which reads it, is made as editing begins or just after.
        guard editor.beginEditing(page) else {
            wanted = nil
            return false
        }
        return true
    }

    /// Goes somewhere from a page's words, as one step: Back returns to the caret in them, on the card or its full page.
    func leave(for body: () -> Void) {
        var returning: (@MainActor (CanvasEditor) -> Void)?
        if let page = editor.editingShapeID, let typing, typing.shapeID == page, let caret = typing.caret {
            returning = { _ = $0.service(PageHooks.self)?.edit(page, at: .caret(caret)) }
        }
        editor.navigate(returning: returning) {
            editor.endEditing()
            if editor.page != nil { editor.closePage() }
            body()
        }
    }

    /// Goes to a link's file, the heading it names open.
    public func follow(_ pill: PagePill) {
        guard let target = pill.target, let file = editor.shape(inFile: target)?.typed(as: SkillFile.self) else { return }
        if let anchor = pill.anchor { show(anchor, of: file) }
        editor.goTo([target])
    }

    /// Opens a heading, and what it's under.
    private func show(_ anchor: String, of file: ShapeRecord<SkillFile>) {
        let page = PageSheet.read(file.props.text)
        guard let index = page.headings.firstIndex(where: { $0.anchor == anchor }) else { return }
        editor.undoHistory.group("Open Section") {
            if file.props.fold == .line { fold(file.id) }
            for above in page.parents(of: index) + [index] where !isOpen(page.headings[above].anchor, of: file.id) {
                turn(page.headings[above].anchor, of: file.id)
            }
        }
    }

    /// Opens a card of one line to its headings, or closes it to the line: a step, but on a file that can't be written, which stays.
    func fold(_ page: ShapeID) {
        guard let fold = editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.fold, fold != .card else { return }
        let next: FileFold = fold == .line ? .opened : .line
        editor.transact(next == .line ? "Close File" : "Open File") {
            $0.update(inFile: page) { $0.modify(as: SkillFile.self) { $0.props.fold = next } }
        }
    }

    private func isOpen(_ anchor: String, of page: ShapeID) -> Bool {
        let isKept = editor.shape(inFile: page)?.typed(as: SkillFile.self)?.props.open.contains(anchor) == true
        return isKept != (editor.promptBoard?.reading(of: page).turned.contains(anchor) == true)
    }

    /// Opens or closes a section: a step, but on a page that can't be written, whose sections open to be read.
    func turn(_ anchor: String, of page: ShapeID) {
        guard let board = editor.promptBoard else { return }
        guard !editor.isReadOnly(inFile: page), !board.reading(of: page).turned.contains(anchor) else { return board.turn(anchor, of: page) }
        editor.transact(isOpen(anchor, of: page) ? "Close Section" : "Open Section") {
            $0.update(inFile: page) { $0.modify(as: SkillFile.self) { $0.props.turn(anchor) } }
        }
    }
}

extension PageHooks: EditorService {
    /// What another part says of the page being typed in may change what stands in it and not how tall it is.
    public func shapesDidChangeLayout(_ ids: Set<ShapeID>, in editor: CanvasEditor) {
        guard let typing, ids.contains(typing.shapeID) else { return }
        typing.refreshSoon()
    }

    public func editingDidEnd(_ id: ShapeID, in editor: CanvasEditor) {
        editor.promptBoard?.say(nil as PageEditing?, of: id)
        naming.remove(id)
        if wanted?.page == id { wanted = nil }
    }
}

extension CanvasEditor {
    /// Goes to a shape from wherever the person is: from a full page, which a link leaves by, or on the board.
    func goFromPage(to id: ShapeID) {
        if !followFromPage(PartAddress(id)) { goTo([id]) }
    }
}

extension SkillFile {
    mutating func turn(_ anchor: String) {
        if let at = open.firstIndex(of: anchor) { open.remove(at: at) } else { open.append(anchor) }
    }
}
