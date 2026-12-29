import AppKit
import Canvas
import CanvasTesting
import CanvasUI
import SwiftUI
import TestKit

// The files plugins can start (File ▸ New from …): the submenus, the board an item makes, and the window an item asks in first.
// Fixtures only: a plugin with an item that makes its file at once, one that asks, and a second menu of its own.

/// A form as a plugin might give one: a field, and Cancel and Create, each with the key a dialog's has.
private struct SpanForm: View {
    let done: (NewFile?) -> Void
    @State private var name = "Sprint"

    var body: some View {
        VStack {
            TextField("Name", text: $name)
            HStack {
                Button("Cancel") { done(nil) }.keyboardShortcut(.cancelAction)
                Button("Create") { done(NewFile(name: name) { _ in }) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding().frame(width: 260)
    }
}

/// What the forms handed over to, kept to hand over again.
@MainActor private final class Forms {
    var done: [(NewFile?) -> Void] = []
}

@MainActor private func days(_ forms: Forms, _ id: ShapeID) -> Contributor {
    Contributor(id: "days") { r in
        r.newFile("Today", in: "New from Days") {
            NewFile(name: "Mon 28 Dec", kits: [Workshop.id]) { $0.insert(ShapeRecord(id: id, Box(CGRect(x: 0, y: 0, width: 100, height: 100)))) }
        }
        r.newFile("Span…", in: "New from Days") { done in
            forms.done.append(done)
            return SpanForm(done: done)
        }
        r.newFile("Other…", in: "New from Days") { done in SpanForm(done: done) }
    }
}

@MainActor private let others = Contributor(id: "others") { r in
    r.newFile("Blank Week", in: "New from Weeks") { NewFile(name: "Week") { _ in } }
    r.newFile("Tomorrow", in: "New from Days") { NewFile(name: "Tue 29 Dec") { _ in } }
}

/// The menus and what choosing an item makes, with nothing put on screen; every board made is closed after.
@MainActor private final class Starting {
    let forms = Forms()
    let box = ShapeID()
    let menus: BoardMenus.Menus
    private(set) var boards: [BoardDocument] = []
    private(set) var brought: [NSWindow] = []

    init(_ more: [any CanvasPlugin] = []) throws {
        _ = NSApplication.shared
        let registry = try Registry(plugins: [FixturesPlugin(), WorkshopPlugin(), days(forms, box)] + more)
        BoardDocument.configuration = BoardConfiguration(registry: registry) { _ in AnyView(EmptyView()) }
        menus = BoardMenus.make(appName: "Canvas", registry: registry, editor: { nil })
        NewBoards.shared.show = { [unowned self] in boards.append($0) }
        NewBoards.shared.bringForward = { [unowned self] in brought.append($0) }
        afterThisTest { [self] in
            NewBoards.shared.asking?.close()
            boards.forEach { $0.close() }
            NewBoards.shared.show = { $0.openWindow() }
            NewBoards.shared.bringForward = { $0.makeKeyAndOrderFront(nil) }
        }
    }

    var file: NSMenu { menus.main.item(withTitle: "File")!.submenu! }

    /// An item of a submenu of File's, chosen.
    func choose(_ title: String, in menu: String = "New from Days") throws {
        let submenu = try require(file.item(withTitle: menu)?.submenu)
        submenu.performActionForItem(at: try require(submenu.items.firstIndex { $0.title == title }))
    }
}

@MainActor let newBoardsTests = Suite("Files plugins can start", [
    test("File has a submenu after New for each menu they name, in the order first named, each item in the order registered") {
        let s = try Starting([others])
        expectEqual(s.file.items.prefix(4).map(\.title), ["New", "New from Days", "New from Weeks", "Open…"])
        expectEqual(s.file.item(withTitle: "New from Days")?.submenu?.items.map(\.title), ["Today", "Span…", "Other…", "Tomorrow"])
        expectEqual(s.file.item(withTitle: "New from Weeks")?.submenu?.items.map(\.title), ["Blank Week"])
    },
    test("with no plugin giving one, File has New and Open and nothing between") {
        _ = NSApplication.shared
        let menus = BoardMenus.make(appName: "Canvas", registry: try Registry(plugins: [FixturesPlugin()]), editor: { nil })
        let file = try require(menus.main.item(withTitle: "File")?.submenu)
        expectEqual(file.items.prefix(2).map(\.title), ["New", "Open…"])
    },
    test("choosing one makes an untitled board called what the file says, with its kits on and its start done: not edited, nothing to undo") {
        let s = try Starting()
        try s.choose("Today")
        let board = try require(s.boards.first)
        expectEqual(s.boards.count, 1)
        expect(board.fileURL == nil)
        expectEqual(board.displayName, "Mon 28 Dec")
        expectEqual(board.defaultDraftName(), "Mon 28 Dec", "and offered as its name when it's saved")
        expect(board.editor.isOn(Workshop.self))
        expect(board.editor.document[s.box] != nil)
        expect(!board.isDocumentEdited && !board.editor.canUndo)
        board.editor.transact("Add Box") { $0.insert(ShapeRecord(Box(CGRect(x: 200, y: 0, width: 100, height: 100)))) }
        expect(board.isDocumentEdited, "a person's change is one")
        board.editor.undo()
        expect(!board.isDocumentEdited && board.editor.document[s.box] != nil, "and undoing it leaves the start")
        // Saved, it's called what its file is.
        board.fileURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Planning.canvasboard")
        expect(board.displayName.hasPrefix("Planning"), "\(board.displayName ?? "")")
    },
    test("an item that asks makes nothing until its form hands over a file, and then closes the window; once") {
        let s = try Starting()
        try s.choose("Span…")
        let window = try require(NewBoards.shared.asking)
        expectEqual(window.title, "Span")
        expectEqual(s.brought, [window])
        expect(s.boards.isEmpty)
        let done = try require(s.forms.done.last)
        done(NewFile(name: "4 Jan – 15 Jan") { _ in })
        expect(NewBoards.shared.asking == nil)
        expectEqual(s.boards.map(\.displayName), ["4 Jan – 15 Jan"])
        done(NewFile(name: "again") { _ in })
        expectEqual(s.boards.count, 1, "a form that hands over again makes nothing")
    },
    test("asked for twice it's the same window; another item's takes its place, and the first's form makes nothing") {
        let s = try Starting()
        try s.choose("Span…")
        let window = try require(NewBoards.shared.asking)
        try s.choose("Span…")
        expect(NewBoards.shared.asking === window)
        expectEqual(s.forms.done.count, 1, "the form wasn't made again")
        expectEqual(s.brought, [window, window])
        try s.choose("Other…")
        let other = try require(NewBoards.shared.asking)
        expect(other !== window)
        expectEqual(other.title, "Other")
        s.forms.done[0](NewFile(name: "late") { _ in })
        expect(s.boards.isEmpty && NewBoards.shared.asking === other)
    },
    test("cancelled or closed, nothing is made, and asking again makes a new one") {
        let s = try Starting()
        try s.choose("Span…")
        s.forms.done[0](nil)
        expect(NewBoards.shared.asking == nil && s.boards.isEmpty)
        try s.choose("Span…")
        NewBoards.shared.asking?.close()
        expect(NewBoards.shared.asking == nil && s.boards.isEmpty)
        try s.choose("Span…")
        expectEqual(s.forms.done.count, 3)
    },
    test("by keys: the field has the keyboard as the window opens, Tab goes on to its buttons, Return makes the file, and Escape and ⌘. close it with nothing made") {
        let s = try Starting()
        // Shown, as AppKit gives a window's first field the keyboard only then: clear, so nothing is seen of it.
        NewBoards.shared.bringForward = {
            $0.alphaValue = 0
            $0.orderFront(nil)
        }
        @MainActor func asked() throws -> NSWindow {
            try s.choose("Span…")
            let window = try require(NewBoards.shared.asking)
            window.spin(until: { (window.firstResponder as? NSTextView)?.isFieldEditor == true })
            return window
        }
        let window = try asked()
        let field = try require(window.contentView?.descendants(NSTextField.self).first)
        expectEqual(AccessibilityProbe.label(of: field), "Name")
        let walk = KeyWalk(window, readers: [.custom("field") { window in
            (window.firstResponder as? NSTextView)?.delegate === field ? Focus.of(window, surface: "span", element: "Name") : nil
        }])
        walk.standardControls = ["window/Cancel", "window/Create"]
        walk.expectCycle(["span/Name", "window/Cancel", "window/Create"])
        walk.press(Chord("x"))
        walk.press(.return)
        expect(NewBoards.shared.asking == nil, "Return creates")
        expectEqual(s.boards.map(\.displayName), ["x"], "with what was typed")
        for key in [Chord.escape, .commandPeriod] {
            let window = try asked()
            window.press(key)
            window.settle()
            expect(NewBoards.shared.asking == nil, "\(key) closes it")
            expectEqual(s.boards.count, 1, "\(key) makes nothing")
        }
    },
])
