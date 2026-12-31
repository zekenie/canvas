import AppKit
@_spi(Host) import Canvas
import Geometry
import Observation
import os
import SwiftUI

/// How the app makes boards: its plugins and each window's content. Set once, before any board
/// opens (`BoardDocument.configuration`).
///
/// What the plugins gave the host's slots comes with the registry: how far down over the canvas the
/// views over it reach on a board (the path over a subboard's canvas), which each board's editor is
/// told so its fits leave it clear (`CanvasEditor.coveredTop`, from
/// `registry.hostCoveredTop(on:)`), and what a window's subtitle says of the board shown
/// (`registry.windowSubtitle(for:)`), and what Edit › Copy as Image draws (`registry.imageSource`);
/// `content` places the views themselves (`BoardChrome`).
@MainActor
public struct BoardConfiguration {
    /// The file type boards are saved as: the type the app's Info.plist exports, as `.canvasboard` files (not `.board`, which Apple's Freeform owns).
    public static let typeIdentifier = "com.example.InfiniteCanvas.board"
    /// What a board's file name ends in, as the Info.plist says.
    public static let fileExtension = "canvasboard"

    public var registry: Registry
    /// Where Edit › Copy as Image puts the picture: the system's, in the app; a test's own.
    public var imagePasteboard: NSPasteboard
    /// A board window's content: the canvas, and whatever goes around it.
    public var content: @MainActor (BoardWindowContent) -> AnyView

    public init(registry: Registry, imagePasteboard: NSPasteboard = .general, content: @escaping @MainActor (BoardWindowContent) -> AnyView) {
        self.registry = registry
        self.imagePasteboard = imagePasteboard
        self.content = content
    }
}

/// What a board window's content works with.
@MainActor
public struct BoardWindowContent {
    public let editor: CanvasEditor
    public let focus: CanvasFocus
    public let view: BoardViewState
}

/// A board window's own state, beside the board: whether the sidebar, the details and the minimap show,
/// and how wide the person left the sidebar and the inspector (nil: as wide as each starts), remembered
/// per file on this Mac, with the cameras (`BoardViewMemory`). `showsDetails` is the person's choice:
/// the inspector shows by its rule (`HostInspector.isShown`), only while it has something to show.
/// What the file is called is the editor's (`rootName`), which the window keeps as it keeps its title.
@MainActor
@Observable
public final class BoardViewState {
    public var showsSidebar = true
    public var showsDetails = true
    public var showsMinimap = true
    public var sidebarWidth: CGFloat?
    public var inspectorWidth: CGFloat?
    public init() {}
}

/// A board as a Mac document: one file per board, autosaved in place, with versions (File ›
/// Revert To). Its editor is the canvas's; any change to the document marks the board edited, while
/// the camera, the selection and the details don't touch it.
///
/// The board's undo is its editor's (`editor.undoHistory`), not an `NSUndoManager`: the document has
/// none, and counts its changes as the history's steps come and go, as NSDocument would from a
/// manager's, but at once. A step that begins marks the board edited; one that comes to nothing,
/// or is undone, takes its change back; one redone puts it back. So undoing to what was saved reads
/// unedited, and undoing past it edited. Text's own undo (a field, a note being typed into) is the
/// board's window's (`BoardWindow`), and isn't counted: what the typing wrote is the board's step.
/// A file value Undo leaves alone (`FileProperty.isUndone`) marks it edited until it's saved, whatever is undone.
///
/// A save closes the step under way (`breakStep`), so what's typed after it is a step of its own that
/// the save didn't see, and undo goes back to exactly what was saved. A periodic autosave during a
/// press (a drag), or while a key is held whose repeats are one step (an arrow key's nudges), waits
/// for its release instead of splitting it, and runs once it's over.
///
/// A save is written off the main thread (`canAsynchronouslyWrite`): the main actor takes the file, a
/// value, as it takes the change count the save will mark saved (`changeCountToken`), O(1), and
/// the encoding of every shape of every board, which takes seconds for a board of 100,000 shapes,
/// and the write of the file are another thread's, which NSDocument starts holding the main thread
/// until `data(ofType:)` says it has what it needs. The board is edited as it saves: what is changed
/// after the count is taken is not in the file and leaves the board edited.
///
/// Opening never drops a shape: what the board keeps aside and what it repaired is in `loadReport`,
/// shown when the window first shows; repairs mark the board edited, so the next save keeps them.
/// A file that isn't a board, or comes from a newer app, doesn't open, and says why.
@objc(BoardDocument)
@MainActor
public final class BoardDocument: NSDocument {
    /// Set by the app before any board opens.
    public static var configuration: BoardConfiguration?

    public let editor: CanvasEditor
    /// This board's number while the app runs, from 1: how the command line names it (`canvas
    /// boards`, `--board 2`).
    public let number: Int
    private static var numbered = 0
    public let focus = CanvasFocus()
    public let viewState = BoardViewState()
    /// What opening this board kept aside and repaired; empty for a new board.
    public private(set) var loadReport = LoadReport()
    /// Where each board's view is remembered. Tests put in their own.
    public var viewMemory = BoardViewMemory(defaults: .standard)
    /// The boards whose cameras an earlier session remembered, the one shown last first.
    private var rememberedOrder: [BoardID] = []
    nonisolated let codec: BoardCodec
    private var hasShownLoadReport = false
    /// An autosave gave way to a press: it's scheduled again once the press's step is over.
    private var autosaveWaited = false
    /// An autosave that can wait, waits: a press is under way, or a key is held whose repeats are
    /// part of its step, each with changes.
    private var autosaveWaits: Bool { editor.undoHistory.isPressing || editor.undoHistory.isKeyHolding }

    /// How often a value Undo leaves alone was written (`UndoEvent.keptOutside`): in all, by the time the save under way took the file,
    /// and by the time the last one that finished did.
    private var valueWrites = (made: 0, taken: 0, saved: 0)

    /// What a save is to write, taken on the main actor as the save takes its change count and read by the
    /// thread that writes (`data(ofType:)`), which takes it out: the file as it was then, or that the
    /// save gave way to a press. Nothing else is shared between them: the encoding needs only this and
    /// the codec.
    private nonisolated let saving = OSAllocatedUnfairLock<Saving?>(initialState: nil)

    private enum Saving: Sendable {
        case file(CanvasFile)
        case gaveWay
    }
    #if DEBUG
    /// How often an autosave has been scheduled (debug builds, for tests): by NSDocument, or again
    /// once a press an autosave gave way to is over.
    public private(set) var autosavesScheduled = 0
    /// The boards made and not closed that are still around, the first made first (debug builds, for
    /// tests): AppKit autosaves an edited board 15 s after its last change, whatever the process is
    /// doing then, so a test closes the boards it edits (CompositionTests' `closeBoardsLeftOpen`).
    public static var unclosed: [BoardDocument] { made.allObjects.sorted { $0.number < $1.number } }
    private static let made = NSHashTable<BoardDocument>.weakObjects()
    /// Whether the last file a board encoded was encoded on the main thread (debug builds, for tests):
    /// a save's never is. Nil before the first.
    public nonisolated static var lastEncodedOnMainThread: Bool? { encodedOnMain.withLock { $0 } }
    private nonisolated static let encodedOnMain = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    /// What a test does on the writing thread once the main thread is let go and before the file is encoded
    /// (debug builds): hold the encoding to change the board meanwhile.
    public nonisolated static let beforeEncoding = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)
    #endif

    public override init() {
        guard let configuration = Self.configuration else { preconditionFailure("set BoardDocument.configuration before any board opens") }
        editor = CanvasEditor(registry: configuration.registry)
        let registry = configuration.registry
        editor.coveredTop = { registry.hostCoveredTop(on: $0) }
        codec = BoardCodec(registry: configuration.registry)
        Self.numbered += 1
        number = Self.numbered
        super.init()
        hasUndoManager = false
        editor.undoHistory.didChange = { [weak self] event in self?.historyDidChange(event) }
        #if DEBUG
        Self.made.add(self)
        #endif
    }

    /// Counts the board's changes by its history's steps, as NSDocument counts an undo manager's.
    private func historyDidChange(_ event: UndoEvent) {
        switch event {
        case .began: updateChangeCount(.changeDone)
        case .discarded, .undid: updateChangeCount(holdsUnsavedValue ? .changeDone : .changeUndone)
        case .redid: updateChangeCount(holdsUnsavedValue ? .changeDone : .changeRedone)
        case .keptOutside:
            valueWrites.made += 1
            updateChangeCount(.changeDone)
        case .cameFromOutside:
            // Saved as an edit is, and nobody is asked about it: a board with no file, or one that can't be written, does without.
            if fileURL != nil, !isInViewingMode, let discardable = NSDocument.ChangeType(rawValue: NSDocument.ChangeType.changeDone.rawValue | NSDocument.ChangeType.changeDiscardable.rawValue) {
                updateChangeCount(discardable)
            }
        case .closed, .cleared: break
        }
        if event == .closed || event == .discarded, autosaveWaited {
            autosaveWaited = false
            scheduleAutosaving()
        }
    }

    /// A value Undo leaves alone was written and isn't saved: no undo or redo comes back to what was saved, so each counts as another
    /// change, never as one taken back (saved, written, then a step from before the save undone would count to nothing).
    private var holdsUnsavedValue: Bool { valueWrites.made != valueWrites.saved }

    public override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        if change == .changeCleared { valueWrites.saved = valueWrites.made }
    }

    /// A save is over: what it took is saved, and what was written as it was encoded isn't.
    public override func updateChangeCount(withToken token: Any, for saveOperation: NSDocument.SaveOperationType) {
        super.updateChangeCount(withToken: token, for: saveOperation)
        if saveOperation != .autosaveElsewhereOperation { valueWrites.saved = valueWrites.taken }
    }

    /// Where the file is: set by NSDocument as it opens, first saves, saves as, and as the file is moved or renamed, which
    /// the editor is told (`CanvasEditor.fileURL`). Set off the main thread, it is told on it.
    public nonisolated override var fileURL: URL? {
        get { super.fileURL }
        set {
            super.fileURL = newValue
            if Thread.isMainThread {
                MainActor.assumeIsolated { noteLocation() }
            } else {
                Task { @MainActor [weak self] in self?.noteLocation() }
            }
        }
    }

    /// Nothing while an earlier version is browsed: what that shows is no file of anyone's.
    private func noteLocation() {
        editor.fileLocationDidChange(to: isInViewingMode ? nil : fileURL)
    }

    public nonisolated override class var autosavesInPlace: Bool { true }

    public override func scheduleAutosaving() {
        #if DEBUG
        autosavesScheduled += 1
        #endif
        super.scheduleAutosaving()
    }

    /// A new board's shapes, put there before it's shown. The board isn't edited by them.
    public func start(with document: CanvasDocument) {
        editor.replaceDocument(with: document)
    }

    /// A new board started with something in it (`NewFile`), called what it says until it's saved. The board isn't edited by it.
    public func start(_ file: NewFile) {
        startedName = file.name
        editor.start(file)
    }

    /// What a board started with something in it is called until it has a file, and the name its save offers.
    private var startedName: String?

    public override var displayName: String! {
        get { fileURL == nil ? startedName ?? super.displayName : super.displayName }
        set { super.displayName = newValue }
    }

    public override func defaultDraftName() -> String { startedName ?? super.defaultDraftName() }

    /// A new, empty board, saved at `url` as File › Save As saves one, so its file is what the codec
    /// writes, as every board's is; unedited, and not shown yet (`canvas new`'s). A save that fails
    /// throws, and the board is closed.
    public static func newFile(at url: URL) async throws -> BoardDocument {
        let board = try BoardDocument(type: BoardConfiguration.typeIdentifier)
        do {
            try await board.save(to: url, ofType: BoardConfiguration.typeIdentifier, for: .saveAsOperation)
        } catch {
            board.close()
            throw error
        }
        return board
    }

    // MARK: Reading and writing

    /// Saves are written on another thread, so the main thread is never held for the seconds that
    /// encoding a large board takes.
    public nonisolated override func canAsynchronouslyWrite(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) -> Bool {
        true
    }

    /// The board's bytes. NSDocument asks for them on another thread, while it holds the main thread
    /// (`canAsynchronouslyWrite`): the file the save took with its change count is taken out, the main
    /// thread is let go at once (`unblockUserInteraction`, with nothing left to read of the board), and
    /// the file is encoded and handed back to be written off the main actor. Asked on the main thread
    /// (a caller that wants the board as it is now, not a save), it is encoded there, from the board
    /// as it is.
    public nonisolated override func data(ofType typeName: String) throws -> Data {
        guard !Thread.isMainThread else {
            return try MainActor.assumeIsolated { try snapshot(implicitlyCancellable: autosavingIsImplicitlyCancellable) }
        }
        let taken = saving.withLock { held in
            defer { held = nil }
            return held
        }
        unblockUserInteraction()
        switch taken {
        case .file(let file)?: return try encode(file)
        case .gaveWay?: throw CocoaError(.userCancelled)
        case nil:
            // No save took its change count first (one always does): the board as it is, taken once the main thread
            // is let go, which the save then marks as it was before: edited, if anything.
            let file = DispatchQueue.main.sync { MainActor.assumeIsolated { editor.undoHistory.breakStep(); return editor.file } }
            return try encode(file)
        }
    }

    private nonisolated func encode(_ file: CanvasFile) throws -> Data {
        #if DEBUG
        Self.beforeEncoding.withLock { $0 }?()
        Self.encodedOnMain.withLock { $0 = Thread.isMainThread }
        #endif
        return try codec.encode(file)
    }

    /// A save takes the change count it'll mark saved, and the file it'll write, together: the step
    /// under way closes first, so a step that comes to nothing as it closes (a field typed into and
    /// back) takes its change back before the count is taken, and the board reads unedited once saved,
    /// and what the file holds is what the count marks (NSDocument asks for the count some turns of the
    /// run loop after the save was asked for, and nothing between those is saved). An autosave that
    /// gives way to a press takes no file, and doesn't close the step: it won't write.
    public override func changeCountToken(for saveOperation: NSDocument.SaveOperationType) -> Any {
        let next = begin(implicitlyCancellable: autosavingIsImplicitlyCancellable)
        saving.withLock { $0 = next }
        valueWrites.taken = valueWrites.made
        return super.changeCountToken(for: saveOperation)
    }

    /// What a save is to write: every board of the file as it is, those it can't show included, with the
    /// step under way closed there, so undo can go back to exactly what was saved. A save that may
    /// give way (a periodic autosave) does, during a press or while a key is held whose repeats are
    /// one step, rather than split its step; it's scheduled again once the press, or the key, is let go.
    private func begin(implicitlyCancellable: Bool) -> Saving {
        if implicitlyCancellable, autosaveWaits {
            autosaveWaited = true
            return .gaveWay
        }
        editor.undoHistory.breakStep()
        return .file(editor.file)
    }

    /// The board encoded on the main thread, as it is: what a save writes, for a caller that is not
    /// one (a test, `data(ofType:)` asked on the main thread). A save that may give way throws
    /// `userCancelled`, which NSDocument doesn't show.
    public func snapshot(implicitlyCancellable: Bool) throws -> Data {
        switch begin(implicitlyCancellable: implicitlyCancellable) {
        case .gaveWay: throw CocoaError(.userCancelled)
        case .file(let file): return try encode(file)
        }
    }

    /// Deletes what the file keeps aside, as the load report's Delete Hidden Shapes does: the shapes
    /// kept aside, on every board, with the boards they own, and the boards kept, as one undo step,
    /// "Delete Hidden Shapes" (`editor.discardKeptAside`), which edits the file as any step does,
    /// whatever board it took them from. Values kept aside stay, a shape's and the file's own.
    public func deleteHiddenShapes() {
        editor.discardKeptAside(shapes: Set(loadReport.keptAside.map(\.id)), boards: Set(loadReport.keptBoards.map(\.key)))
    }

    public nonisolated override func read(from data: Data, ofType typeName: String) throws {
        let loaded: LoadedBoard
        do {
            loaded = try codec.decode(data)
        } catch {
            throw Self.openError(error, earlierVersion: nil)
        }
        // Boards read on the main thread (NSDocument reads concurrently only when asked to).
        MainActor.assumeIsolated { install(loaded) }
    }

    /// As NSDocument reads, but a board that won't open offers its last version, if it has one.
    public nonisolated override func read(from url: URL, ofType typeName: String) throws {
        do {
            try super.read(from: url, ofType: typeName)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadCorruptFileError {
            let versions = NSFileVersion.otherVersionsOfItem(at: url) ?? []
            let newest = versions.max { ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast) }
            let reason: any Error = (error.userInfo[NSUnderlyingErrorKey] as? BoardReadError).map { $0 as any Error } ?? error
            throw Self.openError(reason, earlierVersion: newest?.url)
        }
    }

    private func install(_ loaded: LoadedBoard) {
        editor.replaceFile(with: loaded.file)
        loadReport = loaded.report
        hasShownLoadReport = false
        if !loaded.report.repairs.isEmpty {
            // After the read is over: a revert clears the change count once it has read.
            Task { @MainActor [weak self] in self?.updateChangeCount(.changeDone) }
        }
    }

    /// Why a board won't open, as the open panel shows it; with a way to open its last version
    /// instead, as an untitled copy, when there is one.
    public nonisolated static func openError(_ error: any Error, earlierVersion: URL?) -> NSError {
        var info: [String: Any] = [
            NSLocalizedFailureReasonErrorKey: (error as? BoardReadError)?.description ?? error.localizedDescription,
            NSUnderlyingErrorKey: error,
        ]
        if let earlierVersion {
            info[NSLocalizedRecoverySuggestionErrorKey] = "An earlier version of it was saved. You can open a copy of that version."
            info[NSLocalizedRecoveryOptionsErrorKey] = ["Open Earlier Version", "Cancel"]
            info[NSRecoveryAttempterErrorKey] = EarlierVersionOpener(url: earlierVersion)
        }
        return NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: info)
    }

    // MARK: Windows

    /// Opens the board in a window of its own, one of the app's documents, as File › Open does: a new
    /// board, one `canvas new` made, or a copy of an earlier version.
    public func openWindow() {
        NSDocumentController.shared.addDocument(self)
        makeWindowControllers()
        showWindows()
    }

    /// Its window, with the view this Mac remembers of the file: the details and the minimap, each
    /// board's camera, and the board left open, which it opens on, if the file can still show it
    /// (else the root). Opening there puts the file in place on that board (`replaceFile(with:showing:)`),
    /// so it isn't a step back, nor an edit. The camera comes back before the window makes its canvas,
    /// so the zoom it opens at isn't a change of zoom to show. A file with something in it that this Mac remembers no view of opens fitted into
    /// the window, as its other boards do the first time they are shown.
    public override func makeWindowControllers() {
        // Whether this is a version being browsed may be said after where it is.
        noteLocation()
        let saved = fileURL.flatMap { viewMemory.recall(for: $0) }
        if let saved {
            editor.camera = saved.camera
            // What plugins keep of the view (LineRows' folds), back before the canvas lays a shape out to draw it.
            if let values = saved.values, !values.isEmpty { editor.restoreViewValues(values) }
        } else if fileURL != nil || startedName != nil {
            editor.fitOnArrival()
        }
        addWindowController(BoardWindowController(board: self))
        if let saved {
            editor.rememberedCameras = saved.cameras
            rememberedOrder = saved.recentBoards
            if let board = saved.openBoard, board != editor.board, editor.canShow(board) {
                editor.replaceFile(with: editor.file, showing: board)
            }
            viewState.showsSidebar = saved.showsSidebar
            viewState.showsDetails = saved.showsDetails
            viewState.showsMinimap = saved.showsMinimap
            viewState.sidebarWidth = saved.sidebarWidth.map { CGFloat($0) }
            viewState.inspectorWidth = saved.inspectorWidth.map { CGFloat($0) }
        }
    }

    public override func showWindows() {
        super.showWindows()
        showLoadReportIfNeeded()
    }

    /// Asked before its window closes: a card still showing is closed first, and what is being typed on a page that covers the board is
    /// written, so that it is in the file this asks about.
    public override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?, contextInfo: UnsafeMutableRawPointer?) {
        editor.closeCard(.asked)
        if editor.isBoardCovered, let window = windowControllers.first?.window, let held = window.firstResponder as? NSView, window.makeFirstResponder(nil),
           held.window === window {
            // Back where it was, for a close that is called off.
            window.makeFirstResponder(held)
        }
        super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
    }

    public override func close() {
        saving.withLock { $0 = nil }
        rememberView()
        // A command still running on it (one that waits) is answered now, and stops: nothing it
        // did after would reach a window.
        CommandServer.boardWillClose(self)
        super.close()
        #if DEBUG
        Self.made.remove(self)
        #endif
    }

    /// Remembers, for the next time the file opens, where the camera was left on the boards it can
    /// still show (`editor.boardCameras`): the one shown and those above it, then those shown most
    /// lately, up to `BoardViewMemory.boardLimit`; which board is shown; whether its sidebar, details
    /// and minimap show; how wide the sidebar and the inspector were left; and the view values plugins keep (`editor.viewValues`).
    public func rememberView() {
        guard let url = fileURL else { return }
        let all = editor.boardCameras
        var order: [BoardID] = [], seen: Set<BoardID> = []
        let path = editor.boardPath.reversed().filter { !$0.isRoot }
        // Those shown most lately first: left this session, then as an earlier one remembered them.
        let others = editor.boardsLeft + rememberedOrder + all.keys.sorted { $0.description < $1.description }
        for id in path + others where !id.isRoot && all[id] != nil && seen.insert(id).inserted && editor.canShow(id) {
            guard order.count < max(path.count, BoardViewMemory.boardLimit) else { break }
            order.append(id)
        }
        let cameras = Dictionary(uniqueKeysWithValues: order.map { ($0, all[$0]!) })
        var view = BoardViewMemory.View(root: all[.root] ?? Camera(), cameras: cameras, recent: order, board: editor.board,
                                        showsSidebar: viewState.showsSidebar, showsDetails: viewState.showsDetails,
                                        showsMinimap: viewState.showsMinimap)
        view.sidebarWidth = viewState.sidebarWidth.map(Double.init)
        view.inspectorWidth = viewState.inspectorWidth.map(Double.init)
        let values = editor.viewValues
        view.values = values.isEmpty ? nil : values
        viewMemory.remember(view, for: url)
    }

    private func showLoadReportIfNeeded() {
        guard !hasShownLoadReport, let summary = loadReport.summary, let window = windowControllers.first?.window else { return }
        hasShownLoadReport = true
        let alert = NSAlert()
        alert.messageText = summary.message
        alert.informativeText = summary.details
        alert.addButton(withTitle: "OK")
        if !loadReport.keptAside.isEmpty || !loadReport.keptBoards.isEmpty { alert.addButton(withTitle: "Delete Hidden Shapes") }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            MainActor.assumeIsolated { self?.deleteHiddenShapes() }
        }
    }
}

extension LoadReport {
    /// What to tell someone opening the board: nil when there's nothing to say.
    public var summary: (message: String, details: String)? {
        guard !isEmpty else { return nil }
        var lines: [String] = []
        if !keptAside.isEmpty {
            let unknown = keptAside.filter { $0.reason == .unknownKind }.map { $0.kind.rawValue }
            let newer = keptAside.filter(\.isNewer)
            let unreadable = keptAside.filter { $0.isUnreadable }
            var parts: [String] = []
            if !unknown.isEmpty { parts.append("\(count(unknown.count)) of a kind this app doesn’t have (\(names(unknown)))") }
            if !newer.isEmpty { parts.append("\(count(newer.count)) from a newer version of the app (\(names(newer.flatMap(\.newerNames))))") }
            if !unreadable.isEmpty { parts.append("\(count(unreadable.count)) that couldn’t be read") }
            lines.append("\(count(keptAside.count).capitalizedFirst) \(keptAside.count == 1 ? "is" : "are") kept as \(keptAside.count == 1 ? "it was" : "they were") but hidden: \(parts.joined(separator: "; ")). Saving keeps \(keptAside.count == 1 ? "it" : "them").")
        }
        if !keptValues.isEmpty {
            let n = keptValues.count
            lines.append("\(n == 1 ? "1 shape holds a property" : "Shapes hold \(n) properties") this app can’t use (\(names(keptValues.map(\.key.rawValue)))), kept as \(n == 1 ? "it was" : "they were"); the \(n == 1 ? "shape shows" : "shapes show") without \(n == 1 ? "it" : "them"). Saving keeps \(n == 1 ? "it" : "them").")
        }
        if !keptFileValues.isEmpty {
            let n = keptFileValues.count
            lines.append("The file holds \(n == 1 ? "a value" : "\(n) values") this app can’t use (\(names(keptFileValues.map(\.key.rawValue)))), kept as \(n == 1 ? "it was" : "they were"). Saving keeps \(n == 1 ? "it" : "them").")
        }
        if !keptBoards.isEmpty {
            let n = keptBoards.count, shapes = keptBoards.reduce(0) { $0 + $1.shapeCount }
            let on = shapes == 0 ? "" : " (\(count(shapes)) on \(n == 1 ? "it" : "them"))"
            lines.append("\(n == 1 ? "1 board" : "\(n) boards") in this file can’t be opened\(on), kept as \(n == 1 ? "it was" : "they were") but hidden. Saving keeps \(n == 1 ? "it" : "them").")
        }
        if !repairs.isEmpty {
            lines.append("\(repairs.count) \(repairs.count == 1 ? "repair was" : "repairs were") made to shapes’ ids, stacking order, metadata, added values or containers. Saving keeps \(repairs.count == 1 ? "it" : "them").")
        }
        let message = !keptAside.isEmpty || !keptBoards.isEmpty ? "Some of this board can’t be shown."
            : !keptValues.isEmpty || !keptFileValues.isEmpty ? "Some of this board can’t be used here." : "This board was repaired as it opened."
        return (message, lines.joined(separator: "\n\n"))
    }

    private func count(_ n: Int) -> String { n == 1 ? "1 shape" : "\(n) shapes" }
    private func names(_ kinds: [String]) -> String {
        var seen = Set<String>()
        return kinds.filter { seen.insert($0).inserted }.map { $0.isEmpty ? "no kind" : $0 }.joined(separator: ", ")
    }
}

extension LoadReport.KeptShape {
    fileprivate var isNewer: Bool {
        switch reason {
        case .newerVersion, .unknownMembers: true
        case .unknownKind, .unreadable: false
        }
    }

    /// What this app doesn't know: the kind as it is now, or what it holds besides ("table: comment").
    fileprivate var newerNames: [String] {
        guard case .unknownMembers(let members) = reason else { return [kind.rawValue] }
        return members.map { member in
            let name = member.split(separator: ".").last { $0 != "[]" }.map { $0.replacingOccurrences(of: "[]", with: "") } ?? ""
            return name.isEmpty ? kind.rawValue : "\(kind.rawValue): \(name)"
        }
    }

    fileprivate var isUnreadable: Bool {
        if case .unreadable = reason { return true }
        return false
    }
}

extension String {
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Each file's view, remembered on this Mac by its path, most recent first: the camera on each of
/// its boards, the board left open, whether the sidebar, the details and the minimap show, how wide
/// the sidebar and the inspector were left, and what plugins keep of the view (view values: folds). Not in the file,
/// so panning or going into a board never marks it edited, and a file opens where this Mac left it.
/// A renamed or moved file opens with the default view.
public struct BoardViewMemory {
    public struct View: Codable, Equatable, Sendable {
        /// The root board's camera.
        public var x: Double
        public var y: Double
        public var zoom: Double
        public var showsSidebar: Bool
        public var showsDetails: Bool
        public var showsMinimap: Bool
        /// The board left open (a `BoardID`'s description); nil for the root.
        public var board: String?
        /// The camera on each other board shown, by `BoardID` description; nil for none.
        public var boards: [String: Spot]?
        /// Those boards, the one shown last first; nil in a view remembered before it was kept.
        public var recent: [String]?
        /// How wide the person left the sidebar and the inspector; nil for as wide as each starts, and in
        /// a view remembered before they were kept.
        public var sidebarWidth: Double?
        public var inspectorWidth: Double?
        /// What plugins keep of the file's view, by key (`editor.viewValues`: LineRows' folds); nil for none, and in a view
        /// remembered before they were kept.
        public var values: [String: Data]?

        /// A camera, as the view keeps it.
        public struct Spot: Codable, Equatable, Sendable {
            public var x: Double
            public var y: Double
            public var zoom: Double
            public init(x: Double, y: Double, zoom: Double) {
                self.x = x
                self.y = y
                self.zoom = zoom
            }
        }

        public init(x: Double, y: Double, zoom: Double, showsSidebar: Bool = true, showsDetails: Bool, showsMinimap: Bool = true,
                    board: String? = nil, boards: [String: Spot]? = nil, recent: [String]? = nil) {
            self.x = x
            self.y = y
            self.zoom = zoom
            self.showsSidebar = showsSidebar
            self.showsDetails = showsDetails
            self.showsMinimap = showsMinimap
            self.board = board
            self.boards = boards
            self.recent = recent
        }

        /// The view of a file shown on `board`, with the root's camera `root` and each other board's
        /// in `cameras` (the root's there is ignored), `recent` saying which were shown last.
        public init(root: Camera, cameras: [BoardID: Camera], recent: [BoardID] = [], board: BoardID, showsSidebar: Bool = true,
                    showsDetails: Bool, showsMinimap: Bool) {
            var spots: [String: Spot] = [:]
            for (id, camera) in cameras where !id.isRoot {
                spots[id.description] = Spot(x: camera.origin.x, y: camera.origin.y, zoom: camera.zoom)
            }
            let recent = recent.filter { cameras[$0] != nil && !$0.isRoot }.map(\.description)
            self.init(x: root.origin.x, y: root.origin.y, zoom: root.zoom, showsSidebar: showsSidebar, showsDetails: showsDetails,
                      showsMinimap: showsMinimap,
                      board: board.isRoot ? nil : board.description, boards: spots.isEmpty ? nil : spots,
                      recent: recent.isEmpty ? nil : recent)
        }

        /// The root's camera.
        public var camera: Camera { Camera(origin: CGPoint(x: x, y: y), zoom: zoom) }
        /// Every other board's camera, as the editor remembers them (`rememberedCameras`); those
        /// whose ids don't read are left out.
        public var cameras: [BoardID: Camera] {
            var cameras: [BoardID: Camera] = [:]
            for (key, spot) in boards ?? [:] {
                guard let id = BoardID(key), !id.isRoot else { continue }
                cameras[id] = Camera(origin: CGPoint(x: spot.x, y: spot.y), zoom: spot.zoom)
            }
            return cameras
        }
        /// The board to open on: nil for the root, and for an id that doesn't read.
        public var openBoard: BoardID? { board.flatMap(BoardID.init) }
        /// The boards of `cameras` in the order they were last shown, the one shown last first, as
        /// far as it was kept.
        public var recentBoards: [BoardID] { (recent ?? []).compactMap(BoardID.init) }

        private enum CodingKeys: String, CodingKey {
            case x, y, zoom, showsSidebar, showsDetails, showsMinimap, board, boards, recent, sidebarWidth, inspectorWidth, values
        }

        /// A view remembered before there was a sidebar or a minimap shows them, as a new board does; one
        /// remembered before files had boards is the root's.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            x = try container.decode(Double.self, forKey: .x)
            y = try container.decode(Double.self, forKey: .y)
            zoom = try container.decode(Double.self, forKey: .zoom)
            showsSidebar = try container.decodeIfPresent(Bool.self, forKey: .showsSidebar) ?? true
            showsDetails = try container.decode(Bool.self, forKey: .showsDetails)
            showsMinimap = try container.decodeIfPresent(Bool.self, forKey: .showsMinimap) ?? true
            board = try container.decodeIfPresent(String.self, forKey: .board)
            boards = try container.decodeIfPresent([String: Spot].self, forKey: .boards)
            recent = try container.decodeIfPresent([String].self, forKey: .recent)
            sidebarWidth = try container.decodeIfPresent(Double.self, forKey: .sidebarWidth)
            inspectorWidth = try container.decodeIfPresent(Double.self, forKey: .inspectorWidth)
            values = try container.decodeIfPresent([String: Data].self, forKey: .values)
        }
    }

    static let key = "BoardViews"
    /// How many files' views it keeps.
    public static let limit = 100
    /// How many boards' cameras it keeps of a file (more only when the path to the board shown is
    /// deeper): those shown most lately.
    public static let boardLimit = 50

    private struct Entry: Codable {
        var path: String
        var view: View
    }

    let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public func recall(for url: URL) -> View? { entries.first { $0.path == url.path }?.view }

    public func remember(_ view: View, for url: URL) {
        var all = entries.filter { $0.path != url.path }
        all.insert(Entry(path: url.path, view: view), at: 0)
        defaults.set(try? JSONEncoder().encode(Array(all.prefix(Self.limit))), forKey: Self.key)
    }

    private var entries: [Entry] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }
}

/// Opens a copy of a board's earlier version, when the board itself won't open.
final class EarlierVersionOpener: NSObject {
    let url: URL
    init(url: URL) { self.url = url }

    @objc override func attemptRecovery(fromError error: any Error, optionIndex recoveryOptionIndex: Int) -> Bool {
        guard recoveryOptionIndex == 0 else { return false }
        let url = url
        return MainActor.assumeIsolated {
            let controller = NSDocumentController.shared
            do {
                guard let copy = try controller.makeDocument(for: nil, withContentsOf: url, ofType: BoardConfiguration.typeIdentifier) as? BoardDocument else {
                    return false
                }
                copy.openWindow()
                return true
            } catch {
                NSApp.presentError(error)
                return false
            }
        }
    }
}
