import AppKit
@_spi(Host) import Canvas
import Chrome
import SwiftUI

/// A board's window: the app's content for it (`BoardConfiguration.content`), hosted with its
/// SwiftUI toolbar. The window's title and edited dot follow the document, and its subtitle names
/// the board shown inside a subboard (what a plugin gives the host's slot for it,
/// `registry.windowSubtitle(for:)`), so windows open on one file's boards can be told apart.
///
/// It runs the plugins' commands from their menu bar items, whatever has the keyboard (the responder
/// chain from a detail-panel field never passes through the canvas, but always reaches this
/// controller): one action, `runCommand:`, which reads the command off the item it's sent from and
/// knows none, and one validation, which dims the item while its command can't run, and while text
/// has the keyboard when the command runs `.whenIdle` (Go › Open Selection, ⌘↓, whose key moves the
/// caret; Arrange's items, whose keys type), and names the item for the step its command would take
/// (Go › Enclosing Group). And Edit › Cut, Copy and Paste, AppKit's own, wherever the keyboard is (the
/// canvas, the table of contents' list, a control in the panel), except in text, which takes them
/// first: the commands that answer them. Edit › Undo and Redo are its window's (`BoardWindow`), which
/// splits them between text and the board. Its own, with no command: showing or hiding the sidebar,
/// the details and the minimap, View › Focus Sidebar and Focus Inspector (the keyboard to the sidebar's
/// list, or to the inspector's field or control), Focus Next and Previous Pane (F6, ⇧F6: the canvas,
/// the inspector, the toolbar, the sidebar, round), and Edit › Copy as Image (a PNG of what a plugin
/// says to draw, on the pasteboard).
@MainActor
public final class BoardWindowController: NSWindowController {
    public init(board: BoardDocument) {
        guard let configuration = BoardDocument.configuration else { preconditionFailure("set BoardDocument.configuration before any board opens") }
        editor = board.editor
        let host = NSHostingController(rootView: configuration.content(BoardWindowContent(editor: board.editor, focus: board.focus, view: board.viewState)))
        host.sceneBridgingOptions = [.toolbars]
        let window = BoardWindow(contentViewController: host)
        window.editor = board.editor
        // The canvas runs under the title bar's row, which the sheets take at their tops (`BoardChrome`).
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.setContentSize(NSSize(width: 1200, height: 800))
        imagePasteboard = configuration.imagePasteboard
        super.init(window: window)
        shouldCascadeWindows = true
        showSubtitle()
        followKits()
        window.escapeToCanvas = { [weak self] in self?.escapeToCanvas() ?? false }
    }

    private let editor: CanvasEditor
    /// Where Copy as Image puts its picture (`BoardConfiguration.imagePasteboard`).
    private let imagePasteboard: NSPasteboard

    /// The subtitle: what a plugin says of the board shown (`registry.windowSubtitle(for:)`: what
    /// it's called, none on the root); read again, the next turn, each time something it read
    /// changes (another board shown, the board renamed), as SwiftUI would redraw a view that read it.
    private func showSubtitle() {
        let subtitle = withObservationTracking { editor.registry.windowSubtitle(for: editor) ?? "" } onChange: { [weak self] in
            // Told as it's about to change: read it once it has.
            Task { @MainActor in self?.showSubtitle() }
        }
        if window?.subtitle != subtitle { window?.subtitle = subtitle }
    }

    /// The menu bar's items for the file's kits: while this window is key, an item of a kit the file turns off
    /// goes and one it turns on comes back, as its kits change (an undo of Turn On Engineering too), read again
    /// the next turn each time they do.
    private func followKits() {
        _ = withObservationTracking { editor.kits } onChange: { [weak self] in
            Task { @MainActor in self?.followKits() }
        }
        if window?.isKeyWindow == true, let menu = NSApp.mainMenu { BoardMenus.showCommands(of: editor, in: menu, registry: editor.registry) }
    }

    /// The title: shown only while no sidebar shows, nor a page (whose way back names the board), whose header names the board shown (the root, as
    /// the file is called) in the title's own place in the title bar's row; followed as the sidebar shows
    /// and hides, from when the window has its board. The name is never missing from that place: the title
    /// shows as the sidebar starts to go, and goes once a sidebar coming in has slid into place
    /// (`ChromeStyle.paneIn`), so on the root the two are one name that never moves.
    private func showTitle() {
        guard let board else { return }
        let named = withObservationTracking {
            editor.isBoardCovered || (board.viewState.showsSidebar && editor.registry.hostSidebar != nil)
        } onChange: { [weak self] in
            // Told as it's about to change: read it once it has.
            Task { @MainActor in self?.showTitle() }
        }
        titleHiding?.cancel()
        titleHiding = nil
        guard named else { return setTitleVisibility(.visible) }
        // The first time, the sidebar is there as the window opens: nothing slides in.
        guard titleFollowsSidebar, window?.titleVisibility == .visible else {
            titleFollowsSidebar = true
            return setTitleVisibility(.hidden)
        }
        titleHiding = editor.scheduler.schedule(after: .seconds(ChromeStyle.paneIn)) { [weak self] in
            self?.titleHiding = nil
            self?.setTitleVisibility(.hidden)
        }
    }

    private func setTitleVisibility(_ visibility: NSWindow.TitleVisibility) {
        titleFollowsSidebar = true
        if window?.titleVisibility != visibility { window?.titleVisibility = visibility }
    }

    /// The title's hiding, waiting for a sidebar coming in to be in place.
    private var titleHiding: ScheduledTask?

    /// Whether the title has been set once, so a sidebar shown later slides in under it.
    private var titleFollowsSidebar = false

    /// Whether `showTitle` follows the sidebar yet: once, from the first time the window is titled.
    private var showsTitle = false

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("board windows aren't archived") }

    private var board: BoardDocument? { document as? BoardDocument }

    /// A command's menu bar item (`BoardMenus`): the command it carries, on the selection, as its key does.
    @objc public func runCommand(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let command = BoardMenus.command(of: item) else { return }
        board?.editor.perform(command)
    }

    /// View › Show Sidebar, or Hide Sidebar.
    @objc public func toggleSidebarShown(_ sender: Any?) {
        guard editor.isBoardCovered else { board?.viewState.showsSidebar.toggle(); return }
        if let page = editor.registry.hostPage, let shown = page.showsList(editor) { page.setShowsList(editor, !shown) }
    }

    /// View › Focus Sidebar (⌥⌘S): shows the sidebar if it's hidden and gives it the keyboard: the view
    /// that suits (`sidebarKeyView`), the table of contents' list. Escape gives the keyboard back to the
    /// canvas, as it does from anywhere in the sidebar (`onExit`).
    @objc public func focusSidebar(_ sender: Any?) {
        guard !editor.isBoardCovered else {
            if let page = editor.registry.hostPage, page.showsList(editor) != nil {
                page.setShowsList(editor, true)
                focusPage(.list)
            }
            return
        }
        guard let board, editor.registry.hostSidebar != nil else { return }
        // A shape being edited is done with, as Find and Jump To end it before they take the keyboard:
        // its editing view would stay up while the keyboard is elsewhere.
        editor.endEditing()
        if !board.viewState.showsSidebar { board.viewState.showsSidebar = true }
        giveSidebarTheKeyboard(retries: InspectorFocusStyle.retries)
    }

    /// The keyboard goes to the sidebar's view that suits; a sidebar just shown has none until SwiftUI has
    /// made its views, a turn or two on, so it tries again a few times, while the keyboard stays where it
    /// was (a key meanwhile, Escape, takes it elsewhere, which a later try never undoes). A sidebar with
    /// nothing in it that takes the keyboard (the list of an empty board) leaves the keyboard where it is.
    private func giveSidebarTheKeyboard(retries: Int) {
        giveSidebarTheKeyboard(retries: retries, whileAt: window?.firstResponder)
    }

    private func giveSidebarTheKeyboard(retries: Int, whileAt asked: NSResponder?) {
        if let view = sidebarKeyView() {
            window?.makeFirstResponder(view)
            return
        }
        guard retries > 0 else { return }
        _ = editor.scheduler.schedule(after: InspectorFocusStyle.retryDelay) { [weak self, weak asked] in
            guard let self, window?.firstResponder === asked else { return }
            giveSidebarTheKeyboard(retries: retries - 1, whileAt: asked)
        }
    }

    /// The view of the sidebar that gets the keyboard: the one its plugin declares it takes
    /// (`HostSidebar.keyboardEntry`: the table of contents' list), else, as the inspector's, a list,
    /// table or text field if it shows one, else any other control that takes it, the topmost, left to
    /// right. The sidebar is the window's content before the canvas, whatever it holds.
    public func sidebarKeyView() -> NSView? {
        guard let sidebar = editor.registry.hostSidebar, board?.viewState.showsSidebar == true else { return nil }
        if let declared = sidebar.keyboardEntry?(editor), declared.window === window, !declared.isHiddenOrHasHiddenAncestor,
           declared.acceptsFirstResponder { return declared }
        return keyView(in: .sidebar)
    }

    /// View › Show Inspector, or Hide Inspector: as the inspector's toolbar button (`HostInspector.toggle`).
    @objc public func toggleDetails(_ sender: Any?) {
        guard let board, !editor.isBoardCovered, let inspector = editor.registry.hostInspector else { return }
        inspector.toggle(in: editor, chosen: &board.viewState.showsDetails, onExit: board.focus.take)
    }

    /// View › Focus Inspector (⌥⌘I): shows the inspector if it's hidden and gives it the keyboard: the view
    /// that suits (`inspectorKeyView`), the panel's first field or control. Escape gives the keyboard back
    /// to the canvas, as it does from anywhere in the inspector (`onExit`). Dimmed while the inspector has
    /// nothing to show.
    @objc public func focusInspector(_ sender: Any?) {
        guard let board, !editor.isBoardCovered, let inspector = editor.registry.hostInspector,
              inspector.canToggle(in: editor, chosen: board.viewState.showsDetails) else { return }
        // A shape being edited is done with, as Find and Jump To end it before they take the keyboard:
        // its editing view would stay up while the keyboard is elsewhere.
        editor.endEditing()
        if !inspector.isShown(in: editor, chosen: board.viewState.showsDetails) { board.viewState.showsDetails = true }
        giveInspectorTheKeyboard(retries: InspectorFocusStyle.retries)
    }

    /// The keyboard goes to the inspector's view that suits; an inspector just shown has none until
    /// SwiftUI has made its views, a turn or two on, so it tries again a few times. When it finds none
    /// at all, the inspector's hosting view takes the keyboard, where Tab enters the panel's loop:
    /// asking for the inspector never gives up silently.
    private func giveInspectorTheKeyboard(retries: Int) {
        giveInspectorTheKeyboard(retries: retries, whileAt: window?.firstResponder)
    }

    /// Each try after the first only while the keyboard is where it was asked from, as the sidebar's.
    private func giveInspectorTheKeyboard(retries: Int, whileAt asked: NSResponder?) {
        if let view = inspectorKeyView() {
            window?.makeFirstResponder(view)
            return
        }
        guard retries > 0 else {
            if let host = window?.contentView { window?.makeFirstResponder(host) }
            return
        }
        _ = editor.scheduler.schedule(after: InspectorFocusStyle.retryDelay) { [weak self, weak asked] in
            guard let self, window?.firstResponder === asked else { return }
            giveInspectorTheKeyboard(retries: retries - 1, whileAt: asked)
        }
    }

    /// The view of the inspector that gets the keyboard: the one the panel declares it takes
    /// (`HostInspector.keyboardEntry`: its header's field), else by its kind: a list, table or text
    /// field if it shows one, else any other control that takes it, the topmost, left to right (a
    /// selected shape's title field above whatever lists its tab has). The inspector is the window's
    /// content after the canvas, whatever it holds (the window knows no plugin's view).
    public func inspectorKeyView() -> NSView? {
        if let declared = editor.registry.hostInspector?.keyboardEntry?(editor), declared.window === window, !declared.isHiddenOrHasHiddenAncestor,
           declared.acceptsFirstResponder { return declared }
        return keyView(in: .inspector)
    }

    /// The view of a pane of the window's content that gets the keyboard, by its kind: a list, table or
    /// text field first, else any other control, the topmost, then the leftmost. Of the views that are
    /// shown, outside the canvas and what it hosts, that accept first responder (the scroll views a list
    /// sits in do, and aren't wanted), those on that pane's sheet (`pane(of:)`): what the window puts over
    /// the canvas elsewhere (the path of crumbs) is the canvas's.
    private func keyView(in pane: Pane) -> NSView? {
        guard let content = window?.contentView, let canvas = board?.focus.canvas else { return nil }
        let markers = paneMarkers()
        var found: [(view: NSView, rank: Int, frame: CGRect)] = []
        func walk(_ view: NSView) {
            guard !view.isHidden, view !== canvas else { return }
            let frame = view.convert(view.bounds, to: nil)
            if view.acceptsFirstResponder, !(view is NSScrollView || view is NSClipView), !frame.isEmpty, self.pane(of: view, markers: markers) == pane {
                found.append((view, view is NSTableView || view is NSTextField || view is NSText ? 0 : 1, frame))
            }
            for subview in view.subviews { walk(subview) }
        }
        walk(content)
        // Top to bottom (a window's y runs up), then left to right.
        return found.min { ($0.rank, -$0.frame.maxY, $0.frame.minX) < ($1.rank, -$1.frame.maxY, $1.frame.minX) }?.view
    }

    // MARK: Panes

    /// The places the keyboard can be in the window, in the order F6 visits them: the canvas, the
    /// inspector, the toolbar, the sidebar, and round.
    public enum Pane: Equatable { case canvas, inspector, toolbar, sidebar }

    /// The panes shown now, in order: the canvas, the inspector while it is shown, the toolbar while it has
    /// a view that takes the keyboard, the sidebar while it is shown.
    ///
    /// While a page covers the board, its two parts: its contents, where the canvas is, and its list, the sidebar, if it shows.
    public func shownPanes() -> [Pane] {
        if editor.isBoardCovered, let page = editor.registry.hostPage {
            return page.keyboardEntry(editor, .list) == nil ? [.canvas] : [.canvas, .sidebar]
        }
        var panes: [Pane] = [.canvas]
        if let board, let inspector = editor.registry.hostInspector, inspector.isShown(in: editor, chosen: board.viewState.showsDetails) {
            panes.append(.inspector)
        }
        if toolbarEntry() != nil { panes.append(.toolbar) }
        if board?.viewState.showsSidebar == true, editor.registry.hostSidebar != nil { panes.append(.sidebar) }
        return panes
    }

    /// The pane the keyboard is in; nil when it is nowhere in one (on the window itself). The canvas's is the canvas
    /// and what lies over it, what it hosts and what the window puts over it (the board path, Jump To's field); the
    /// sidebar's is the sidebar's sheet, and the inspector's the inspector's sheet and the window's content view itself
    /// (where Focus Inspector leaves the keyboard when the panel has nothing to take it), so F6 from there goes on round.
    public func currentPane() -> Pane? {
        guard let responder = window?.firstResponder as? NSView else { return nil }
        if editor.isBoardCovered, let page = editor.registry.hostPage {
            guard let list = page.keyboardEntry(editor, .list), let contents = page.keyboardEntry(editor, .contents) else { return .canvas }
            // What the two parts are both in tells them apart: whichever of them shares more of it with the view.
            return responder.isNearer(to: list, than: contents) ? .sidebar : .canvas
        }
        if let canvas = board?.focus.canvas, responder === canvas || responder.isDescendant(of: canvas) {
            return .canvas
        }
        if toolbarViews().contains(where: { responder === $0 || responder.isDescendant(of: $0) }) { return .toolbar }
        guard let content = window?.contentView, responder === content || responder.isDescendant(of: content) else { return nil }
        return pane(of: responder, markers: paneMarkers())
    }

    /// Which pane a view of the window's content is in, by where its middle is: on the sidebar's sheet or the
    /// inspector's (each sheet's `PaneMarkerView`: the sheets lie over the canvas, which fills the window), else the
    /// canvas's (a view the window puts over it elsewhere, the board path). The content view itself, which holds them
    /// all, is the inspector's.
    private func pane(of view: NSView, markers: [PaneMarkerView]) -> Pane {
        guard view !== window?.contentView else { return .inspector }
        let frame = view.convert(view.bounds, to: nil)
        let middle = CGPoint(x: frame.midX, y: frame.midY)
        // The one on top first: the inspector's, over the sidebar's in a window too narrow for both.
        for marker in markers.reversed() where marker.convert(marker.bounds, to: nil).contains(middle) {
            return marker.edge == .leading ? .sidebar : .inspector
        }
        return .canvas
    }

    /// The sheets' markers the window's content shows now (one a sheet that shows).
    private func paneMarkers() -> [PaneMarkerView] {
        guard let content = window?.contentView else { return [] }
        var found: [PaneMarkerView] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let marker = view as? PaneMarkerView { found.append(marker) }
            for subview in view.subviews { walk(subview) }
        }
        walk(content)
        return found
    }

    /// The toolbar's item views, which are in the window's frame, outside its content.
    private func toolbarViews() -> [NSView] {
        guard let toolbar = window?.toolbar, toolbar.isVisible else { return [] }
        return toolbar.items.compactMap(\.view)
    }

    /// The first view of the toolbar that takes the keyboard.
    func toolbarEntry() -> NSView? {
        func entry(in view: NSView) -> NSView? {
            guard !view.isHidden else { return nil }
            if view.acceptsFirstResponder, !(view is NSScrollView || view is NSClipView) { return view }
            for subview in view.subviews { if let found = entry(in: subview) { return found } }
            return nil
        }
        return toolbarViews().lazy.compactMap(entry(in:)).first
    }

    /// View › Focus Next Pane (F6): the keyboard to the next pane shown, round the ends.
    @objc public func focusNextPane(_ sender: Any?) { stepPane(by: 1) }

    /// View › Focus Previous Pane (⇧F6): the exact inverse.
    @objc public func focusPreviousPane(_ sender: Any?) { stepPane(by: -1) }

    private func stepPane(by delta: Int) {
        let panes = shownPanes()
        let from = currentPane().flatMap { panes.firstIndex(of: $0) } ?? (delta > 0 ? 0 : panes.count)
        focus(panes[((from + delta) % panes.count + panes.count) % panes.count])
    }

    public func focusPane(_ pane: Pane) { focus(pane) }

    /// The keyboard to a part of the page that covers the board.
    private func focusPage(_ part: HostPage.Part) {
        if let entry = editor.registry.hostPage?.keyboardEntry(editor, part) { window?.makeFirstResponder(entry) }
    }

    private func focus(_ pane: Pane) {
        guard !editor.isBoardCovered else { return focusPage(pane == .sidebar ? .list : .contents) }
        switch pane {
        case .canvas:
            board?.focus.take()
        case .inspector:
            editor.endEditing()
            giveInspectorTheKeyboard(retries: InspectorFocusStyle.retries)
        case .sidebar:
            editor.endEditing()
            giveSidebarTheKeyboard(retries: InspectorFocusStyle.retries)
        case .toolbar:
            editor.endEditing()
            if let entry = toolbarEntry() { window?.makeFirstResponder(entry) }
        }
    }

    /// Escape where nothing takes it: in the toolbar, whose controls take no text, or on the inspector's hosting view
    /// itself (Focus Inspector's last resort): the keyboard back to the canvas, the selection kept. Whether it was there.
    func escapeToCanvas() -> Bool {
        if editor.isBoardCovered {
            // From the toolbar, or from nowhere in it: to the page's list, or its contents.
            guard let page = editor.registry.hostPage, (window?.firstResponder as? NSView)?.isDescendant(of: window?.contentView ?? NSView()) != true
                    || window?.firstResponder === window?.contentView else { return false }
            if let entry = page.keyboardEntry(editor, .list) ?? page.keyboardEntry(editor, .contents) { window?.makeFirstResponder(entry) }
            return true
        }
        guard currentPane() == .toolbar || window?.firstResponder === window?.contentView else { return false }
        board?.focus.take()
        return true
    }

    /// View › Show Minimap, or Hide Minimap.
    @objc public func toggleMinimap(_ sender: Any?) { board?.viewState.showsMinimap.toggle() }

    // Edit › Cut, Copy and Paste, AppKit's own items, where nothing nearer took them: the commands that
    // answer them on the board (Clipboard's, on the selection).
    @objc public func cut(_ sender: Any?) { board?.editor.perform(answering: .cut) }
    @objc public func copy(_ sender: Any?) { board?.editor.perform(answering: .copy) }
    @objc public func paste(_ sender: Any?) { board?.editor.perform(answering: .paste) }

    /// Edit › Copy as Image (⇧⌘C): a PNG of what a plugin says to draw (`registry.imageSource`: the
    /// selection, or the whole board with nothing selected, as a copy would take them), drawn from the
    /// board's own file as the canvas draws it (`BoardPicture`, showing only those shapes: the file's
    /// colors, the types and what mentions name are all there to read) at `ImageCopyStyle.scale` in the
    /// window's appearance, on the pasteboard the configuration names. Dimmed while there is nothing to
    /// draw. The picture's editor reads the whole file, as opening it does.
    @objc public func copyAsImage(_ sender: Any?) {
        guard let source = editor.registry.imageSource, source.isAvailable(editor) else { return }
        let shapes = source.shapes(for: editor)
        guard !shapes.isEmpty else { return }
        let picture = BoardPicture(file: editor.file, registry: editor.registry, board: editor.board, showing: Set(shapes))
        picture.inset = ImageCopyStyle.inset
        let appearance = window?.effectiveAppearance ?? NSApp.effectiveAppearance
        guard let png = picture.pngData(within: ImageCopyStyle.limit, scale: ImageCopyStyle.scale, appearance: appearance) else { return }
        imagePasteboard.clearContents()
        imagePasteboard.setData(png, forType: .png)
    }
    /// The standard actions this controller answers, for the board, by their item's action.
    private static let standard: [Selector: StandardAction] = [
        #selector(cut(_:)): .cut, #selector(copy(_:)): .copy, #selector(paste(_:)): .paste,
    ]

    /// The root board is called what the file is ("Untitled", "Plans"), kept as the title is: the
    /// editor's `rootName`, which whatever names boards reads (the root's crumb on the path).
    public override func synchronizeWindowTitleWithDocumentName() {
        super.synchronizeWindowTitleWithDocumentName()
        if let board { board.editor.nameRoot(board.displayName) }
        if !showsTitle, board != nil {
            showsTitle = true
            showTitle()
        }
    }
}

extension BoardWindowController: NSMenuItemValidation {
    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if editor.isBoardCovered, Self.onBoardAlone.contains(item.action) { return false }
        if editor.isBoardCovered, item.action == #selector(toggleSidebarShown(_:)) || item.action == #selector(focusSidebar(_:)) {
            let shown = editor.registry.hostPage?.showsList(editor)
            if item.action == #selector(toggleSidebarShown(_:)) { item.title = BoardChromeStyle.sidebarHelp(shown: shown == true) }
            return shown != nil
        }
        if item.action == #selector(toggleSidebarShown(_:)) {
            item.title = BoardChromeStyle.sidebarHelp(shown: board?.viewState.showsSidebar == true)
            return board != nil && editor.registry.hostSidebar != nil
        }
        if item.action == #selector(focusSidebar(_:)) { return board != nil && editor.registry.hostSidebar != nil }
        if item.action == #selector(toggleDetails(_:)) || item.action == #selector(focusInspector(_:)) {
            guard let board, let inspector = editor.registry.hostInspector else { return false }
            if item.action == #selector(toggleDetails(_:)) {
                item.title = BoardChromeStyle.inspectorHelp(shown: inspector.isShown(in: editor, chosen: board.viewState.showsDetails))
            }
            // With nothing to show (nothing selected), there's nothing to show it for.
            return inspector.canToggle(in: editor, chosen: board.viewState.showsDetails)
        }
        if item.action == #selector(toggleMinimap(_:)) {
            item.title = board?.viewState.showsMinimap == true ? "Hide Minimap" : "Show Minimap"
        }
        if item.action == #selector(copyAsImage(_:)) { return editor.registry.imageSource?.isAvailable(editor) == true }
        if editor.editingShapeID != nil, !(window?.firstResponder is NSText), CanvasView.editMenuActions.contains(item.action) { return false }
        if let action = item.action.flatMap({ Self.standard[$0] }) { return board?.editor.canPerform(answering: action) == true }
        if item.action == #selector(runCommand(_:)), let command = BoardMenus.command(of: item) {
            // A command that waits for editing to end leaves its key to text with the keyboard (⌘↓ moves the
            // caret, `]` types): its item is off meanwhile, and a disabled item leaves the key to the text.
            if editor.registry.moment(of: command) == .whenIdle, window?.firstResponder is NSText { return false }
            // A command named for the step it would take (Enclosing Group, Enclosing Frame): its item follows.
            if let title = board?.editor.menuTitle(of: command), item.title != title { item.title = title }
            // A command that turns something on and off (File ▸ Kits ▸ Engineering): its item is checked while it's on.
            if let checked = board?.editor.isChecked(command) { item.state = checked ? .on : .off }
            return board?.editor.canPerform(command) == true
        }
        return board != nil
    }
}

extension BoardWindowController {
    /// The window's own items that act on the board's view, off while a page covers it.
    private static let onBoardAlone: Set<Selector?> = [
        #selector(toggleDetails(_:)), #selector(focusInspector(_:)), #selector(toggleMinimap(_:)), #selector(copyAsImage(_:)),
    ]
}

extension NSView {
    /// Whether this view shares a deeper view with `a` than with `b`: which of two parts of a page it is in.
    fileprivate func isNearer(to a: NSView, than b: NSView) -> Bool {
        func depth(_ view: NSView?) -> Int { sequence(first: view, next: { $0?.superview }).prefix { $0 != nil }.count }
        return depth(ancestorShared(with: a)) > depth(ancestorShared(with: b))
    }
}

/// The window's own constants.
@MainActor
enum InspectorFocusStyle {
    /// How often View › Focus Inspector and Focus Sidebar look again for a view to give the keyboard to,
    /// and how long they wait between: a pane they have just shown makes its views within a turn or two.
    static let retries = 30
    static let retryDelay: Duration = .milliseconds(16)
}

/// Edit › Copy as Image's picture.
@MainActor
enum ImageCopyStyle {
    /// Pixels to a point.
    static let scale: CGFloat = 2
    /// The most it covers, in points: a board bigger than this at 100% is drawn as close as fits.
    static let limit = CGSize(width: 2048, height: 2048)
    /// View points of margin around what's drawn, in all (half on each side).
    static let inset: CGFloat = 32
}
