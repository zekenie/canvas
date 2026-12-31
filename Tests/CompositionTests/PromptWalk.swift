import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Clipboard
import Foundation
import Formulas
import Geometry
import JumpTo
import GitHub
import LanguageModels
import Mentions
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import SwiftUI
import TestKit
import TextEditing
import Titles
import Types

// The board the Prompt kit's walk is played on (`PromptWalkTests`): the app's own window, unshown, with what ships, a scripted model and GitHub, and a
// project and a home folder of the test's own. A person's keys, clicks and drags go in through the window; what's seen is read off the board.

/// Moves what it's given into a folder of its own, never the Mac's Trash.
final class WalkTrash: Trashing, @unchecked Sendable {
    private let folder: URL
    private let lock = NSLock()
    private var names: [String] = []
    init(_ folder: URL) { self.folder = folder }
    var trashed: [String] { lock.withLock { names } }

    func trash(_ file: URL) throws -> URL? {
        let to = folder.appending(path: "\(UUID().uuidString)-\(file.lastPathComponent)")
        try FileManager.default.moveItem(at: file, to: to)
        lock.withLock { names.append(file.lastPathComponent) }
        return to
    }
}

/// Says a folder changed when the test does.
final class WalkWatcher: FolderWatching {
    private final class Watch: FolderWatch {
        let changed: @MainActor @Sendable () -> Void
        var isStopped = false
        init(_ changed: @escaping @MainActor @Sendable () -> Void) { self.changed = changed }
        func stop() { isStopped = true }
    }

    @MainActor private var watches: [Watch] = []
    @MainActor func watch(_: URL, changed: @escaping @MainActor @Sendable () -> Void) -> any FolderWatch {
        watches.append(Watch(changed))
        return watches[watches.count - 1]
    }
    @MainActor func fire() { for watch in watches where !watch.isStopped { watch.changed() } }
}

@MainActor
final class PromptWalk {
    let board: BoardDocument
    let window: NSWindow
    let canvas: CanvasView
    let model = ScriptedLanguageModel()
    let place: URL
    let trash: WalkTrash
    let watcher = WalkWatcher()
    let folders: SkillFolders
    /// The app's menus, which have the keys no view takes (⌘Z, ⌘C).
    let menus: BoardMenus.Menus
    /// The clock of the pointer's events, clear of the time of any press before.
    private var time: TimeInterval = 5000
    private(set) var pointer = CGPoint.zero
    /// The pointer pressed and moved this often, and each key: what a walk with the keys alone holds at none.
    private(set) var clicks = 0
    private(set) var keys: [Chord] = []

    var editor: CanvasEditor { board.editor }
    var home: URL { place.appending(path: "home", directoryHint: .isDirectory) }
    var project: URL { place.appending(path: "project", directoryHint: .isDirectory) }

    init(_ size: CGSize = CGSize(width: 1440, height: 900), sidebar: Bool = false) throws {
        place = FileManager.default.temporaryDirectory.appending(path: "prompt-walk-\(UUID().uuidString)", directoryHint: .isDirectory)
        for folder in ["home", "project/.git", "trash", "support"] {
            try FileManager.default.createDirectory(at: place.appending(path: folder, directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
        afterThisTest { [place] in try? FileManager.default.removeItem(at: place) }
        trash = WalkTrash(place.appending(path: "trash", directoryHint: .isDirectory))
        folders = SkillFolders(home: place.appending(path: "home", directoryHint: .isDirectory), support: place.appending(path: "support", directoryHint: .isDirectory),
                               trash: trash, watcher: watcher)
        let github = ScriptedGitHub(login: "zed"), now = Date()
        github.put(PullFacts(name: PullName("acme/canvas#212")!, id: "PR_212", title: "Keep the zoom when a board reopens", author: Person("priya"), createdAt: now - 90_000,
                             additions: 62, deletions: 9, head: String(repeating: "9c1d2ef0", count: 5), headAt: now - 80_000, mergeState: .clean,
                             checks: Checks([Check("unit", .passed)])))
        let pasteboard = ShippedPlugins.pasteboard
        let plugins = ShippedPlugins.plugins(pasteboard: pasteboard, model: model, gitHub: github).map { [folders] in
            $0.id == .prompts ? PromptsPlugin(folders: folders, reducesMotion: { true }) : $0
        }
        BoardDocument.configuration = BoardConfiguration(registry: try Registry(plugins: plugins), imagePasteboard: pasteboard) { board in
            board.view.showsSidebar = sidebar
            return AnyView(InspectorHost(editor: board.editor, focus: board.focus, showsDetails: board.view.showsDetails, showsMinimap: board.view.showsMinimap, view: board.view))
        }
        board = BoardDocument()
        board.makeWindowControllers()
        window = try require((board.windowControllers.first as? BoardWindowController)?.window)
        // All of it on the screen, or a list at the caret is moved in from the screen's edge.
        if let screen = NSScreen.main?.visibleFrame { window.setFrameOrigin(screen.origin) }
        window.setContentSize(size)
        window.settle()
        canvas = try require(board.focus.canvas, "the window's content made the canvas")
        window.makeFirstResponder(canvas)
        menus = BoardMenus.make(appName: "Infinite Canvas", registry: board.editor.registry, editor: { [board] in board.editor })
        canvas.menuPresenter = { [unowned self] menu, _, highlighted in popped = (menu, highlighted) }
        editor.turn(PromptKit.self, on: true)
        editor.turn(GitHubKit.self, on: true)
        let file = project.appending(path: "a.canvasboard")
        try Data().write(to: file)
        editor.fileLocationDidChange(to: file)
        window.settle()
    }

    // MARK: The person

    /// Presses keys and lets each go, where the keyboard is, the app's menus last.
    func press(_ chords: Chord...) {
        let driver = KeyDriver(window, menu: menus.main)
        for chord in chords {
            keys.append(chord)
            driver.send(chord)
            driver.release(chord)
            window.settle()
        }
    }

    func type(_ text: String) {
        for character in text {
            if let typed = Key.typing(character == "\n" ? "\r" : character) {
                keys.append(Chord(typed.key))
                let driver = KeyDriver(window, menu: menus.main), chord = Chord(typed.key, typed.shifted ? .shift : [])
                driver.send(chord)
                driver.release(chord)
            } else {
                // What the US layout types with ⌥ (a curly quote), or a paste.
                typing?.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            window.settle()
        }
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) -> NSEvent {
        time += 0.02
        pointer = point
        return NSEvent.mouseEvent(with: type, location: canvas.convert(editor.camera.toView(point), to: nil), modifierFlags: [], timestamp: time,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    /// The view AppKit gives a press at a world point.
    private func under(_ point: CGPoint) -> NSView? {
        guard let content = window.contentView, let frame = content.superview else { return nil }
        return content.hitTest(frame.convert(canvas.convert(editor.camera.toView(point), to: nil), from: nil))
    }

    func point(at point: CGPoint) {
        canvas.mouseMoved(with: event(.mouseMoved, point))
        window.settle()
    }

    /// A click at a world point on whatever is there: the canvas, or the text typed in over it.
    func click(at point: CGPoint, count: Int = 1) {
        self.point(at: point)
        time += 5
        clicks += 1
        for n in 1...count {
            guard let view = under(point) else { return expect(false, "nothing at \(point)") }
            if view === canvas {
                canvas.mouseDown(with: event(.leftMouseDown, point, clicks: n))
                canvas.mouseUp(with: event(.leftMouseUp, point, clicks: n))
            } else {
                // A view of its own tracks the mouse itself, until the button comes up: the release is already queued.
                let down = event(.leftMouseDown, point, clicks: n)
                NSApp.sendEvent(down)
                NSApp.postEvent(event(.leftMouseUp, point, clicks: n), atStart: true)
                if let text = view as? NSTextView { window.makeFirstResponder(text) }
                view.mouseDown(with: down)
            }
        }
        window.settle()
    }

    /// Presses at a world point and drags to another; `over` is run there before it's let go.
    func drag(from: CGPoint, to: CGPoint, over: () throws -> Void = {}) rethrows {
        point(at: from)
        time += 5
        clicks += 1
        canvas.mouseDown(with: event(.leftMouseDown, from))
        for step in 1...8 { canvas.mouseDragged(with: event(.leftMouseDragged, from + (to - from) * (CGFloat(step) / 8))) }
        // It rests there, as a hand does before it lets go.
        time += 1
        canvas.mouseDragged(with: event(.leftMouseDragged, to))
        window.settle()
        try over()
        canvas.mouseUp(with: event(.leftMouseUp, to))
        window.settle()
    }

    /// The menu that opened, and the item it opened on.
    private(set) var popped: (menu: NSMenu, highlighted: NSMenuItem?)?

    /// Picks an item of the menu that opened.
    func choose(_ title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        window.settle()
        let menu = try require(popped?.menu, "a menu", file: file, line: line)
        popped = nil
        try menu.choose(title, file: file, line: line)
        window.settle()
    }

    // MARK: What there is

    func shapes(_ kind: ShapeKind) -> [AnyShapeRecord] { editor.document.shapes.filter { $0.kind == kind } }

    func named(_ title: String, file: StaticString = #fileID, line: UInt = #line) throws -> ShapeID {
        try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, "a shape named \(title): \(editor.document.shapes.map { $0[TitleProperty.self] ?? "-" })", file: file, line: line).id
    }

    func text(_ file: String) -> String { (try? named(file)).flatMap { editor.document[$0]?.typed(as: SkillFile.self)?.props.text } ?? "(no \(file))" }
    func frame(_ shape: ShapeID) -> CGRect { editor.shapeContext.frame(of: shape) ?? .null }

    /// What of a shape is pressed, by what VoiceOver says of it.
    func part(_ title: String, of shape: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws -> ShapePart {
        let parts = editor.shapeParts(of: shape)
        return try require(parts.first { $0.title == title } ?? parts.first { $0.title.hasPrefix(title) }, "“\(title)” among \(parts.map(\.title))", file: file, line: line)
    }

    /// Clicks the middle of a part.
    func click(_ title: String, of shape: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        let rect = try part(title, of: shape, file: file, line: line).rect
        click(at: CGPoint(x: rect.midX, y: rect.midY))
    }

    /// The text with the keyboard.
    var typing: NSTextView? { window.firstResponder as? NSTextView }

    /// Where some words of the text with the keyboard are, in the world: the middle of the last of them there, or just past them.
    func spot(of words: String, end: Bool = false, file: StaticString = #fileID, line: UInt = #line) throws -> CGPoint {
        let view = try require(typing, "typing", file: file, line: line), range = (view.string as NSString).range(of: words, options: .backwards)
        expect(range.length > 0, "“\(words)” in “\(view.string)”", file: file, line: line)
        let rect = canvas.convert(window.convertFromScreen(view.firstRect(forCharacterRange: end ? NSRange(location: NSMaxRange(range) - 1, length: 1) : range, actualRange: nil)), from: nil)
        return editor.camera.toWorld(CGPoint(x: end ? rect.maxX : rect.midX, y: rect.midY))
    }

    /// The middle of the last pill typed in: a pill is a character or more, the last of which may show nothing.
    func pillSpot(file: StaticString = #fileID, line: UInt = #line) throws -> CGPoint {
        let view = try require(typing, "typing", file: file, line: line)
        let last = (view.string as NSString).range(of: "\u{FFFC}", options: .backwards)
        let range = try require(view.textStorage?.mention(at: last.location), "a pill", file: file, line: line).range
        let rect = canvas.convert(window.convertFromScreen(view.firstRect(forCharacterRange: NSRange(location: range.location, length: 1), actualRange: nil)), from: nil)
        return editor.camera.toWorld(CGPoint(x: rect.midX, y: rect.midY))
    }

    /// The rows of the list at the caret.
    var listed: [String] {
        ((typing as? EditingTextView)?.caretListWindow?.list.rows ?? []).map { row in
            switch row {
            case .item(let item): item.detail.map { "\(item.title) — \($0)" } ?? item.title
            case .empty(let words): "(\(words))"
            case .header(let words): words
            }
        }
    }

    /// What ⌘K lists.
    var jumps: [String] { editor.jumpTo?.rows.compactMap { $0.candidate?.title } ?? [] }

    /// Goes on, its timers and its folders' work done, until it's so.
    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, until done: () -> Bool) {
        spinRunLoop(until: {
            window.settle()
            folders.finish()
            return done()
        }, timeout: 20)
        expect(done(), what, file: file, line: line)
    }

    /// Writes what waits for a pause to its folder.
    func pause() {
        window.settle()
        folders.flush()
        window.settle()
        folders.flush()
        window.settle()
    }

    /// A file of the project's skill, as it is on the disk.
    func saved(_ path: String, of skill: String = "commit-message") -> String? {
        (try? Data(contentsOf: project.appending(path: ".claude/skills/\(skill)/\(path)"))).map { String(decoding: $0, as: UTF8.self) }
    }

    /// The view over some shapes, whole, with room round them.
    func look(at shapes: [ShapeID], margin: CGFloat = 60, most: CGFloat = 1) {
        let box = shapes.map(frame).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -margin, dy: -margin)
        let room = editor.unobscuredViewport, zoom = min(most, room.width / box.width, room.height / box.height)
        editor.camera = Camera(origin: CGPoint(x: box.midX - room.midX / zoom, y: box.midY - room.midY / zoom), zoom: zoom)
        window.settle()
    }

    // MARK: Pictures

    private static let folder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"]

    /// The window as it is, at 2x, with the list at the caret and the menu that waits over it, as `<name>.png` where `PROMPT_SHOTS` says.
    func shoot(_ name: String, dark: Bool = false) throws {
        guard let folder = Self.folder else { return }
        let url = URL(filePath: folder).appending(path: "walk", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        window.appearance = appearance
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
        window.settle()
        let view = try require(window.contentView?.superview), scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size
        appearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
        if let list = (typing as? EditingTextView)?.caretListWindow, let content = list.contentView, let graphics = NSGraphicsContext(bitmapImageRep: rep) {
            let rows = try require(content.descendants.first { $0.accessibilityRole() == .list })
            let frame = window.convertFromScreen(list.frame)
            let small = try require(rows.bitmapImageRepForCachingDisplay(in: rows.bounds))
            rows.appearance = appearance
            appearance.performAsCurrentDrawingAppearance {
                rows.cacheDisplay(in: rows.bounds, to: small)
                let context = graphics.cgContext, box = CGPath(roundedRect: frame, cornerWidth: 6, cornerHeight: 6, transform: nil)
                context.addPath(box)
                context.setFillColor(NSColor.windowBackgroundColor.cgColor)
                context.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: NSColor.black.withAlphaComponent(0.3).cgColor)
                context.fillPath()
                context.setShadow(offset: .zero, blur: 0, color: nil)
                context.saveGState()
                context.addPath(box)
                context.clip()
                if let image = small.cgImage { context.draw(image, in: CGRect(x: frame.minX, y: frame.maxY - rows.bounds.height, width: rows.bounds.width, height: rows.bounds.height)) }
                context.restoreGState()
            }
            graphics.flushGraphics()
        }
        try rep.representation(using: .png, properties: [:])?.write(to: url.appending(path: "\(name).png"))
        window.appearance = nil
    }
}
