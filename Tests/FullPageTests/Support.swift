import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import FullPage
import Keyboard
import Selection
import SwiftUI
import TestKit

/// The canvas with the window's chrome around it, as the app's windows have it.
private struct Host: View {
    let editor: CanvasEditor
    let focus: CanvasFocus
    @State private var sidebar = false
    @State private var inspector = false

    var body: some View {
        CanvasRepresentable(editor: editor, focus: focus)
            .modifier(BoardChrome(editor: editor, showsSidebar: $sidebar, showsInspector: $inspector, onExit: focus.take))
            .transaction { $0.disablesAnimations = true }
    }
}

@MainActor
final class ManuscriptWindow {
    let window: NSWindow
    let editor: CanvasEditor
    let refusals = RefusalLog()
    let handbook: ShapeID
    let notes: ShapeID
    let box: ShapeID

    init(_ text: String = Manuscript.handbook, size: CGSize = CGSize(width: 1000, height: 600), more: [any CanvasPlugin] = [],
         scheduler: any Scheduler = TaskScheduler()) throws {
        editor = CanvasEditor(registry: try Registry(plugins: [KeyboardPlugin(), SelectionPlugin(), AdornmentsPlugin(), FullPagePlugin(), FixturesPlugin(),
                                                               ManuscriptPlugin(), FreezingPlugin(log: refusals)] + more),
                              file: CanvasFile(), scheduler: scheduler)
        editor.nameRoot("Shop")
        handbook = editor.add(Manuscript(text))
        notes = editor.add(Manuscript("# Only\nOne part.", name: "Notes", frame: CGRect(x: 400, y: 100, width: 200, height: 160)))
        box = editor.add(Box(CGRect(x: 100, y: 400, width: 80, height: 80)))
        editor.undoHistory.seal()
        window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: Host(editor: editor, focus: CanvasFocus()))
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.settle()
        window.makeFirstResponder(canvas)
    }

    var canvas: CanvasView? { all(CanvasView.self).first }
    func all<V: NSView>(_ type: V.Type) -> [V] { window.contentView?.descendants(type) ?? [] }
    var body: ManuscriptBody? { all(ManuscriptBody.self).first }
    var list: NSTableView? { all(NSTableView.self).first { !$0.isHiddenOrHasHiddenAncestor } }

    func resize(to width: CGFloat) {
        window.setContentSize(CGSize(width: width, height: 600))
        window.settle()
    }

    func press(_ chords: Chord...) {
        let driver = KeyDriver(window)
        for chord in chords {
            driver.send(chord)
            window.settle()
        }
    }

    func type(_ text: String) { for character in text { press(Chord(character)) } }

    func open(_ id: ShapeID? = nil) {
        editor.selectedShapeIDs = [id ?? handbook]
        window.settle()
        press(Chord(Key.down, .command))
    }

    func perform(_ command: CanvasCommand) {
        editor.perform(command)
        window.settle()
    }

    func button(_ name: String) -> NSButton? {
        all(NSButton.self).first { !$0.isHiddenOrHasHiddenAncestor && ($0.accessibilityLabel() == name || $0.title == name) }
    }

    func click(_ name: String) throws {
        try require(button(name), "a button \(name)").performClick(nil)
        window.settle()
    }

    var rows: [String] {
        guard let list else { return [] }
        return (0..<list.numberOfRows).compactMap { list.view(atColumn: 0, row: $0, makeIfNecessary: true)?.accessibilityLabel() }
    }

    /// What has the keyboard: "board", "list: Chapter 3", "filter: key", "text", or a button's name.
    var at: String {
        switch window.firstResponder {
        case let view where view === canvas: return "board"
        case let list as NSTableView: return "list: \(list.selectedRow < 0 ? "nothing" : rows[list.selectedRow])"
        case let text as NSTextView: return (text.delegate as? NSSearchField).map { "filter: \($0.stringValue)" } ?? "text"
        case let button as NSButton: return "button: \(button.title)"
        case let other: return other.map { String(describing: Swift.type(of: $0)) } ?? "nothing"
        }
    }
}
