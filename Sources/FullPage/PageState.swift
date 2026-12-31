import Adornments
import AppKit
import Canvas
import Observation
import Selection

/// The page an editor shows in place of its board, one per editor: which shape's, where it was opened from, whether its list shows, and
/// what becomes of it as the file changes. The window shows it (`PageHost`) and the view tells it where the person is.
@MainActor
@Observable
public final class PageState {
    struct Page: Equatable {
        let shape: ShapeID
        /// What its way back names: the board it was opened from, or the page.
        let origin: Origin
        /// Which showing this is: another makes its views anew.
        let serial: Int
        /// Which of the places the person followed links to on it they are at: each is a step back of its own.
        var jump = 0
    }

    /// A page as a place gone back to: its shape's, at one of the links followed on it.
    private struct PlaceID: Hashable {
        let shape: ShapeID
        let jump: Int
    }

    enum Origin: Equatable {
        case board(BoardID)
        case page(ShapeID)
    }

    private(set) var page: Page?
    /// What the page's shape was called, once it's deleted under the page; nil while it's there.
    private(set) var goneName: String?
    /// Whether the person wants the list beside the contents, where there is room.
    private(set) var wantsList = true
    /// Whether the window is too narrow for both, and the list is over the contents now.
    private(set) var isNarrow = false
    private(set) var isListOver = false

    @ObservationIgnored weak var view: PageView?
    @ObservationIgnored private unowned let editor: CanvasEditor
    /// Where the page opens, until its view has been there.
    @ObservationIgnored private(set) var start: PageSpot?
    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var jumps = 0
    @ObservationIgnored private var names: [ShapeID: String] = [:]
    /// What the kind last said the page holds (`DetailPage.summary`), so that it is said again only as it changes.
    @ObservationIgnored private var saidSummary: String?
    /// Where each shape's page was left, for the next time it opens.
    @ObservationIgnored private var spots: [ShapeID: PageSpot] = [:]
    /// What the file's changes reached while the page showed: undoing them stays on it.
    @ObservationIgnored private var reached: Set<ShapeID> = []
    /// Whether the step that took the page's shape out is still open: what else it commits (a link that pointed there) is undone with it.
    @ObservationIgnored private var isRemovingStepOpen = false

    init(editor: CanvasEditor) { self.editor = editor }

    // MARK: Showing and leaving

    func show(_ shape: ShapeID, from origin: Origin, at spot: PageSpot?, jump: Int = 0) {
        keepSpot()
        serial += 1
        start = spot
        goneName = nil
        isListOver = false
        reached = [shape]
        page = Page(shape: shape, origin: origin, serial: serial, jump: jump)
        noteName()
        editor.adornmentsDidChange(for: [shape])
        saidSummary = summary
        guard let name = name(of: shape) else { return }
        editor.announce(PageStyle.opened(name, saidSummary))
    }

    private var summary: String? { record.flatMap { editor.detailPage(of: $0)?.summary($0, editor) } }

    /// Holds `isRemovingStepOpen` till the step is closing and what it finishes with is written: asked again a round later, as what a step
    /// finishes with is asked for in no order this knows.
    private func followRemovingStep(rounds: Int) {
        isRemovingStepOpen = rounds > 0 && editor.undoHistory.finishing(RemovingStep()) { [weak self] in self?.followRemovingStep(rounds: rounds - 1) }
    }

    /// What a kind calls when its page's parts or summary would read otherwise with no commit, what they show coming from
    /// outside the file (an answer being written): where that shape's page shows, its name, chips and list are read again,
    /// and the summary is said if it is another now. The contents are the kind's to keep up (`contents`). The person's part
    /// and place stay. It may be called from a service hearing a change.
    public func partsDidChange(of shape: ShapeID) {
        editor.onceSettled { [weak self] in
            guard let self, page?.shape == shape, goneName == nil, let record, editor.detailPage(of: record) != nil else { return }
            view?.partsDidChange()
            let now = summary
            guard now != saidSummary else { return }
            saidSummary = now
            if let now { editor.announce(now) }
        }
    }

    /// Back on the board, as it was left.
    func leave() {
        guard let page else { return }
        keepSpot()
        self.page = nil
        goneName = nil
        isListOver = false
        start = nil
        editor.adornmentsDidChange(for: [page.shape])
    }

    /// What is being typed is written, and where the person is kept, before the page goes: a view taken away with the keyboard in it
    /// isn't told it lost it.
    private func keepSpot() {
        finishTyping()
        if let page, goneName == nil, let spot = view?.spot { spots[page.shape] = spot }
    }

    func finishTyping() { view?.finishTyping() }

    func spot(of shape: ShapeID) -> PageSpot? { spots[shape] }

    /// The place Back returns to (`registrar.navigationPlace`): the page, where in it the person is now.
    var place: NavigationPlace? {
        guard let page else { return nil }
        let spot = view?.spot ?? start, origin = page.origin
        return NavigationPlace(id: PlaceID(shape: page.shape, jump: page.jump), isThere: { $0.canShowPage(of: page.shape) }, go: { editor in
            editor.pages?.go(to: page.shape, from: origin, at: spot, jump: page.jump)
        })
    }

    /// Back at a place on a page: in it, where it's the one showing.
    private func go(to shape: ShapeID, from origin: Origin, at spot: PageSpot?, jump: Int) {
        guard let page, page.shape == shape, page.origin == origin, goneName == nil, let view else { return show(shape, from: origin, at: spot, jump: jump) }
        self.page?.jump = jump
        if let spot { view.go(to: spot) }
    }

    /// A link followed to a part of the page it is on.
    func jump(to part: AnyHashable) {
        jumps += 1
        page?.jump = jumps
        view?.reveal(part)
    }

    /// The back button, and Escape in the list: to where the page was opened from, past the places links went to on it.
    func goBack() {
        guard let was = page else { return }
        func isOnIt() -> Bool { page?.serial == was.serial }
        var last = was
        editor.goBack()
        while isOnIt(), let now = page, now != last {
            last = now
            editor.goBack()
        }
        // Nowhere to go back to (its history was let go): the board under it.
        if isOnIt() { leave() }
    }

    // MARK: What it says

    var record: AnyShapeRecord? { page.flatMap { editor.shape(inFile: $0.shape) } }

    func name(of shape: ShapeID) -> String? {
        let titled = editor.shape(inFile: shape).flatMap { record in editor.detailPage(of: record)?.title(record, editor) }
        return titled ?? editor.accessibleName(of: PartAddress(shape)) ?? names[shape]
    }

    private func noteName() {
        if let shape = page?.shape, let name = name(of: shape) { names[shape] = name }
    }

    /// What the back button names: the page it was opened from, while that is there, else the board.
    var backName: String {
        guard let page else { return PageStyle.untitledBoard }
        switch page.origin {
        case .page(let shape) where editor.shape(inFile: shape) != nil: return name(of: shape) ?? PageStyle.untitledBoard
        case .board(let board): return boardName(board)
        case .page: return boardName(editor.board)
        }
    }

    private func boardName(_ board: BoardID) -> String {
        guard let owner = board.owner else { return editor.rootName.isEmpty ? PageStyle.untitledBoard : editor.rootName }
        return name(of: owner) ?? PageStyle.untitledBoard
    }

    var chips: [PageChip] {
        guard let record else { return [] }
        return editor.registry.contributions(to: PageChips.self).compactMap { $0.value(record, editor) }
    }

    /// Whether the button that opens it shows on a shape: it's selected, alone and at rest.
    func offersOpening(_ shape: ShapeID) -> Bool {
        page == nil && editor.selectedShapeIDs == [shape] && editor.canShowPage(of: shape)
    }

    // MARK: The list

    /// Whether the list shows; nil where there's none to show (nothing in it, or its shape gone).
    var listIsShown: Bool? {
        guard page != nil, goneName == nil else { return nil }
        return isNarrow ? isListOver : wantsList
    }

    func showList(_ shown: Bool) {
        if isNarrow { isListOver = shown } else { wantsList = shown }
        view?.listDidChange()
    }

    func fits(width: CGFloat) {
        let narrow = width < PageStyle.widthForBoth
        guard narrow != isNarrow else { return }
        isNarrow = narrow
        isListOver = false
    }

    // MARK: For a body

    /// The view of the contents showing (`DetailPage.makeBody`); nil with no page, or its shape gone.
    public var contents: (any PageBody)? { view?.body }

    /// The keyboard to the list, at the part the contents are at: a body's way out (Escape, ⌘↑, ⇧Tab at its first stop). Where the
    /// list doesn't show, back to where the page was opened from.
    public func leaveContents() {
        if listIsShown == true, view?.focusList() == true { return }
        goBack()
    }

    /// The keyboard to the filter, the list shown if it isn't. False where there's nothing to filter.
    @discardableResult
    public func focusFilter() -> Bool {
        guard page != nil, goneName == nil else { return false }
        if listIsShown != true { showList(true) }
        return view?.focusFilter() ?? false
    }
}

extension PageState: EditorService {
    /// The board's own shake is under the page: what says it's locked shakes in its place.
    public func didRefuseChanges(to ids: Set<ShapeID>, in editor: CanvasEditor) {
        if let page, ids.contains(page.shape) { view?.shake() }
    }

    /// What is being typed is the board's before: written now, while the file can take it.
    public func boardWillChange(from old: BoardID, to new: BoardID, in editor: CanvasEditor) { finishTyping() }

    public func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard let page else { return }
        let changed = changes.added.union(changes.changed).union(changes.removed).union(changes.elsewhere)
        guard let record else {
            if goneName == nil {
                guard !changes.replacedDocument else { return leave() }
                // Where the person was, for when it's back.
                if let spot = view?.spot { spots[page.shape] = spot }
                goneName = names[page.shape] ?? PageStyle.untitledBoard
                followRemovingStep(rounds: 2)
                view?.shapeDidChange(changes)
                editor.announce(PageStyle.wasDeleted(goneName ?? ""))
            } else if changes.restoredStep {
                // An undo that didn't bring it back changed something on the board: seen there.
                leave()
            } else if !isRemovingStepOpen {
                // The last step is another now, which Undo would take back.
                view?.gone?.offersUndo = false
            }
            return
        }
        // An undo of something done elsewhere is seen where it was done.
        if changes.restoredStep, changed.isDisjoint(with: reached) { return leave() }
        // What an agent did elsewhere isn't the page's, so undoing it shows it.
        if !changes.byAgent || changed.contains(page.shape) { reached.formUnion(changed) }
        // Moved to a board that isn't the one under the page (an agent's doing), or its kit turned off.
        guard editor.file.board(containing: page.shape) == editor.board, editor.detailPage(of: record) != nil else { return leave() }
        if goneName != nil {
            goneName = nil
            serial += 1
            start = spots[page.shape]
            self.page = Page(shape: page.shape, origin: page.origin, serial: serial)
            return
        }
        noteName()
        view?.shapeDidChange(changes)
    }

    public func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        guard let page, editor.file.board(containing: page.shape) != editor.board else { return }
        leave()
    }
}

extension CanvasEditor {
    /// The page this editor shows, for a body's ways out; nil without the plugin.
    public var pages: PageState? { service(PageState.self) }

    /// The shape whose page shows in place of the board; nil while the board shows. Observed.
    public var page: ShapeID? { pages?.page?.shape }

    /// Whether a shape has a page this editor can show now.
    func canShowPage(of id: ShapeID) -> Bool {
        guard let record = shape(inFile: id), let board = file.board(containing: id), canShow(board) else { return false }
        return detailPage(of: record) != nil
    }

    func canOpenPage(_ id: ShapeID) -> Bool { session == nil && page != id && canShowPage(of: id) }

    /// Opens a shape to fill the window, at a part of it (nil: where the person was in it last). One step back returns to where they
    /// were, on the board or on another page. False for a shape with no page, mid-gesture, or on a board this editor can't show.
    @discardableResult
    public func openPage(_ id: ShapeID, at part: AnyHashable? = nil) -> Bool {
        guard let pages, canOpenPage(id), let record = shape(inFile: id) else { return false }
        // Read before editing ends, which is where the person is.
        let start = part.map { PageSpot(part: $0) } ?? detailPage(of: record)?.startingPart(record, self).map { PageSpot(part: $0) }
            ?? pages.spot(of: id)
        let origin = pages.page.map { PageState.Origin.page($0.shape) } ?? .board(board)
        if pages.page == nil { endEditing() }
        navigate { [self] in
            // From a page's words, only now: Back returns to the caret in them.
            endEditing()
            pages.finishTyping()
            if selectedShapeIDs != [id] || file.board(containing: id) != board { goTo([id]) }
            pages.show(id, from: origin, at: start)
        }
        return true
    }

    /// The board again, as it was left.
    public func closePage() { pages?.leave() }

    /// Goes to what a link on a page names: its page, at the part, for a shape that has one; any other is shown on its board, one step
    /// back returning to the page as it was; a part of the page it is on is gone to there. False where it names nothing that can be shown.
    @discardableResult
    public func followFromPage(_ target: PartAddress) -> Bool {
        guard let pages, pages.page != nil else { return false }
        if page == target.shape {
            guard let part = target.part else { return false }
            navigate { pages.jump(to: AnyHashable(part)) }
            return true
        }
        if canShowPage(of: target.shape) { return openPage(target.shape, at: target.part.map(AnyHashable.init)) }
        guard let board = file.board(containing: target.shape), canShow(board) else { return false }
        navigate { [self] in
            pages.leave()
            goTo([target.shape])
        }
        return true
    }
}

/// The page's one thing to do as the step that took its shape out closes.
private struct RemovingStep: Hashable {}
