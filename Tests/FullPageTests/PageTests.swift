import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Chrome
import FullPage
import Geometry
import Keyboard
import Selection
import TestKit

// The page itself, by a kind of the tests' own whose contents are one long text (Manuscript.swift): what is the same for every kind.

private let first = "list: Chapter 1"

@MainActor let pageTests = Suite("Full page", [
    test("⌘↓ on a shape whose kind has a page opens it over the board: its parts in the list, the keyboard on the first, and it's said") {
        let w = try ManuscriptWindow()
        expectEqual(w.at, "board")
        w.open()
        expectEqual(w.editor.page, w.handbook)
        expect(w.editor.isBoardCovered)
        expect(try require(w.canvas).isHiddenOrHasHiddenAncestor, "the board isn't drawn, clicked or read under it")
        expectEqual(w.rows, (1...12).map { "Chapter \($0)" })
        expectEqual(w.at, first)
        expectEqual(w.editor.announcements.last, "Handbook, full page, 12 headings")
        expect(w.button("Back to Shop") != nil, "the way back named")
    },
    test("parts that change with no commit are read again when the kind says so, the person's part kept and a new summary said") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down)
        let revision = w.editor.revision, said = w.editor.announcements.count
        let arrivals = try require(w.editor.service(Arrivals.self))
        arrivals.titles = ["Answer"]
        w.editor.pages?.partsDidChange(of: w.notes)
        w.window.settle()
        expectEqual(w.rows.count, 12, "another shape's page")
        w.editor.pages?.partsDidChange(of: w.handbook)
        w.window.settle()
        expectEqual(w.rows.last, "Answer")
        expectEqual(w.at, "list: Chapter 2")
        expectEqual(w.editor.announcements.last, "13 headings")
        w.editor.pages?.partsDidChange(of: w.handbook)
        w.window.settle()
        expectEqual(w.editor.announcements.count, said + 1, "said once")
        expectEqual(w.editor.revision, revision)
    },
    test("a kind with no page has none: ⌘↓, the command and the button beside its name are for the kinds that opted in") {
        let w = try ManuscriptWindow()
        w.editor.selectedShapeIDs = [w.box]
        w.window.settle()
        expect(!w.editor.canPerform(.openPage))
        expect(!w.editor.openPage(w.box))
        w.press(Chord(Key.down, .command))
        expect(w.editor.page == nil)
        w.editor.selectedShapeIDs = [w.handbook, w.notes]
        expect(!w.editor.canPerform(.openPage), "one at a time")
    },
    test("the button beside its name is there while it's selected alone, and a click on it opens the page") {
        let w = try ManuscriptWindow()
        @MainActor func buttons() -> [ShapeID] { [w.handbook, w.notes, w.box].filter { !w.editor.adornmentFrames(of: $0).isEmpty } }
        expectEqual(buttons(), [])
        w.editor.selectedShapeIDs = [w.handbook]
        expectEqual(buttons(), [w.handbook])
        w.editor.selectedShapeIDs = [w.handbook, w.notes]
        expectEqual(buttons(), [])
        w.editor.selectedShapeIDs = [w.handbook]
        // With the pointer, as the canvas hears it: pressed and let go on it.
        let button = try require(w.editor.adornmentFrames(of: w.handbook).first).rect, canvas = try require(w.canvas)
        let at = canvas.convert(w.editor.camera.toView(CGPoint(x: button.midX, y: button.midY)), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { canvas.mouseDown(with: event) } else { canvas.mouseUp(with: event) }
        }
        w.window.settle()
        expectEqual(w.editor.page, w.handbook)
    },
    test("Escape goes from the contents to the list to the board, which is where it was, its shape selected") {
        let w = try ManuscriptWindow()
        w.editor.camera = Camera(origin: CGPoint(x: 30, y: -20), zoom: 0.75)
        w.editor.selectedShapeIDs = [w.handbook]
        w.window.settle()
        let camera = w.editor.camera, document = w.editor.document
        w.open()
        w.press(.down, .return)
        expectEqual(w.at, "text")
        w.press(.escape)
        expectEqual(w.at, "list: Chapter 2")
        w.press(.escape)
        expectEqual(w.at, "board")
        expectEqual(w.editor.camera, camera)
        expectEqual(w.editor.selectedShapeIDs, [w.handbook])
        expect(w.editor.document == document, "nothing written by reading")
    },
    test("Back (⌘[ in the app's menus), ⌘↑ in the list and the back button each go straight back") {
        let w = try ManuscriptWindow()
        let ways: [@MainActor () throws -> Void] = [{ w.perform(.goBack) }, { w.press(Chord(Key.up, .command)) }, { try w.click("Back to Shop") }]
        for back in ways {
            w.open()
            expectEqual(w.at, first)
            try back()
            expect(w.editor.page == nil)
            expectEqual(w.at, "board")
        }
    },
    test("↑ and ↓ bring each part to the top, and scrolling the contents moves the list along") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down, .down, .down)
        expectEqual(w.at, "list: Chapter 4")
        let body = try require(w.body)
        expectEqual(body.spot, PageSpot(part: 3))
        body.onPartAtTop?(AnyHashable(6))
        expectEqual(w.at, "list: Chapter 7")
        expectEqual(body.spot, PageSpot(part: 3), "told, the list scrolls nothing")
        w.press(.up)
        expectEqual(body.spot, PageSpot(part: 5))
    },
    test("opened again it is where it was left, and at a part when one is asked for") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down, .down, .down, .down)
        let spot = try require(w.body).spot
        w.press(.escape)
        w.open()
        expectEqual(w.at, "list: Chapter 5")
        expectEqual(w.body?.spot, spot)
        w.press(.escape)
        expect(w.editor.openPage(w.handbook, at: 8))
        w.window.settle()
        expectEqual(w.at, "list: Chapter 9")
        expectEqual(w.body?.spot, PageSpot(part: 8))
    },
    test("VoiceOver hears how many match once the typing rests, by the editor's clock: typing on puts it off") {
        let clock = ManualScheduler(), w = try ManuscriptWindow(scheduler: clock)
        w.open()
        w.type("light")
        clock.advance(by: .milliseconds(500))
        w.type("house")
        clock.advance(by: .milliseconds(500))
        expect(w.editor.announcements.last?.contains("match") != true, w.editor.announcements.last ?? "")
        clock.advance(by: .milliseconds(100))
        expectEqual(w.editor.announcements.last, "1 match")
    },
    test("typing filters by the parts' words and by what's in them, the line that matches under its row; no match says so") {
        let w = try ManuscriptWindow()
        w.open()
        w.type("lighthouse")
        expectEqual(w.at, "filter: lighthouse")
        expectEqual(w.rows, ["Chapter 7, The lighthouse keeper has the key."])
        expectEqual(w.body?.spot.part, 6, "the contents at what it found")
        expectEqual(w.body?.marked.last, "lighthouse")
        w.type("zz")
        expectEqual(w.rows, [])
        expect(w.all(NSTextField.self).contains { $0.stringValue == "No matches" && !$0.isHidden })
        w.press(.escape)
        expectEqual(w.rows.count, 12, "cleared")
        expectEqual(w.body?.marked.last, "")
        w.press(.down)
        w.press(.escape)
        expectEqual(w.at, "board")
    },
    test("written in, it's a step like any other: undone and redone in the page, and the change shows in the list") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.return, .right, .right)
        w.type("New ")
        expectEqual(w.rows.first, "New Chapter 1")
        while w.editor.document[w.handbook]?.typed(as: Manuscript.self)?.props.text != Manuscript.handbook, w.editor.canPerform(.undo) { w.perform(.undo) }
        expectEqual(w.rows.first, "Chapter 1")
        expect(w.editor.page != nil, "still open")
        w.perform(.redo)
        expect(w.rows.first != "Chapter 1")
    },
    test("undoing something done elsewhere goes to the board, where it's seen") {
        let w = try ManuscriptWindow()
        w.editor.transact("Move") { $0.update(w.box, as: Box.self) { $0.props.frame.origin.x += 40 } }
        w.editor.undoHistory.seal()
        w.open()
        w.perform(.undo)
        expect(w.editor.page == nil)
        expectEqual(w.at, "board")
    },
    test("deleted while it's open it says so, with a way to have it back and a way out") {
        let w = try ManuscriptWindow()
        w.open()
        w.editor.transact("Delete") { $0.delete([w.handbook]) }
        w.window.settle()
        expectEqual(w.editor.announcements.last, "Handbook was deleted")
        try w.click("Undo")
        expectEqual(w.at, first)
        w.editor.transact("Delete") { $0.delete([w.handbook]) }
        w.window.settle()
        w.press(.escape)
        expect(w.editor.page == nil)
        expectEqual(w.at, "board")
    },
    test("what else the deleting step commits leaves Undo offered, as it takes both back") {
        let w = try ManuscriptWindow()
        w.open()
        w.editor.undoHistory.group("Delete") {
            w.editor.transact { $0.delete([w.handbook]) }
            w.editor.transact { $0.update(w.box, as: Box.self) { $0.props.frame.origin.x += 40 } }
        }
        w.window.settle()
        expect(w.button("Undo") != nil)
        try w.click("Undo")
        expectEqual(w.at, first)
    },
    test("deleted, then something else is done: Undo isn't offered, and an undo that doesn't bring it back shows the board") {
        let w = try ManuscriptWindow()
        w.open()
        w.editor.transact("Delete") { $0.delete([w.handbook]) }
        w.window.settle()
        expect(w.button("Undo") != nil)
        w.editor.transact("Move") { $0.update(w.box, as: Box.self) { $0.props.frame.origin.x += 40 } }
        w.window.settle()
        expect(w.button("Undo") == nil)
        expect(w.editor.page != nil)
        w.perform(.undo)
        expect(w.editor.page == nil)
        expectEqual(w.at, "board")
    },
    test("an undo that takes the shape out says so without Undo, which would go on to hidden work") {
        let w = try ManuscriptWindow()
        let made = w.editor.add(Manuscript("# Only", name: "Draft"))
        w.editor.undoHistory.seal()
        w.open(made)
        w.perform(.undo)
        expectEqual(w.editor.announcements.last, "Draft was deleted")
        expect(w.button("Undo") == nil)
    },
    test("undoing what an agent did elsewhere while the page showed goes to the board, where it's seen") {
        let w = try ManuscriptWindow()
        w.open()
        w.editor.transact("Draw") { transaction in
            transaction.byAgent = true
            transaction.update(w.box, as: Box.self) { $0.props.frame.origin.x += 40 }
        }
        w.window.settle()
        expect(w.editor.page != nil)
        w.perform(.undo)
        expect(w.editor.page == nil)
    },
    test("brought back, it's at the part it was at; left while it's gone, the board it was opened from is as it was") {
        let w = try ManuscriptWindow()
        // A place left before, on another selection, which Back would otherwise find first.
        w.editor.selectedShapeIDs = [w.box]
        w.editor.navigate { w.editor.goTo([w.notes]) }
        w.window.settle()
        w.open()
        w.press(.down, .down, .down)
        let camera = w.editor.camera
        w.editor.transact("Delete") { $0.delete([w.handbook]) }
        w.window.settle()
        try w.click("Undo")
        expectEqual(w.at, "list: Chapter 4")
        w.editor.transact("Delete") { $0.delete([w.handbook]) }
        w.window.settle()
        try w.click("Back to Shop")
        expect(w.editor.page == nil)
        expectEqual(w.editor.selectedShapeIDs, [])
        expectEqual(w.editor.camera, camera)
    },
    test("a change to the file leaves the list scrolled where the person has it") {
        let w = try ManuscriptWindow((1...60).map { "# Chapter \($0)\nWords." }.joined(separator: "\n"))
        w.open()
        let list = try require(w.list)
        list.scrollRowToVisible(50)
        w.window.settle()
        let was = list.visibleRect
        expect(was.minY > 300)
        w.editor.transact("Move") { $0.update(w.box, as: Box.self) { $0.props.frame.origin.x += 40 } }
        w.window.settle()
        expectEqual(list.visibleRect, was)
        expectEqual(w.at, first, "still the one selected")
    },
    test("the window made too narrow for the list, the keyboard goes to the contents") {
        let narrow = try ManuscriptWindow()
        narrow.open()
        expectEqual(narrow.at, first)
        narrow.resize(to: 520)
        expectEqual(narrow.at, "text")
    },
    test("read-only, a part isn't deleted, moved or added, and the refusal is heard") {
        let w = try ManuscriptWindow()
        w.editor.freeze([w.handbook])
        w.open()
        let document = w.editor.document
        w.press(.delete)
        expect(w.editor.document == document)
        expectEqual(w.refusals.refusals.last, [w.handbook])
    },
    test("a link goes to another shape's page, Back named for the one it came from, and comes back to the same spot") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down, .down)
        expect(w.editor.followFromPage(PartAddress(w.notes)))
        w.window.settle()
        expectEqual(w.editor.page, w.notes)
        try w.click("Back to Handbook")
        expectEqual(w.editor.page, w.handbook)
        expectEqual(w.at, "list: Chapter 3")
        w.press(.escape)
        expectEqual(w.at, "board")
    },
    test("a link to a shape with no page shows it on the board, and one step back returns to the page") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down)
        expect(w.editor.followFromPage(PartAddress(w.box)))
        w.window.settle()
        expect(w.editor.page == nil)
        expectEqual(w.editor.selectedShapeIDs, [w.box])
        w.perform(.goBack)
        expectEqual(w.editor.page, w.handbook)
        expectEqual(w.at, "list: Chapter 2")
    },
    test("one left while its words are typed in is gone back to at the caret, and opened again it starts from the list as ever") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.down, .return)
        let words = try require(w.window.firstResponder as? NSTextView)
        words.setSelectedRange(NSRange(location: 30, length: 0))
        for target in [w.box, w.notes] {
            expect(w.editor.followFromPage(PartAddress(target)))
            w.window.settle()
            w.perform(.goBack)
            expectEqual(w.editor.page, w.handbook)
            let again = try require(w.window.firstResponder as? NSTextView, "typing")
            expectEqual(again.selectedRange().location, 30)
        }
        w.press(.escape)
        w.press(.escape)
        w.open()
        expectEqual(w.at, "list: Chapter 2")
    },
    test("with a page over it the board takes no key, click or command but those that say they may") {
        let w = try ManuscriptWindow()
        w.open()
        let document = w.editor.document, camera = w.editor.camera
        for command in [CanvasCommand.delete, .selectAll, .openPage] { expect(!w.editor.canPerform(command), "\(command)") }
        expect(w.editor.canPerform(.goBack))
        w.press(Chord("a", .command), Chord("=", .command))
        let content = try require(w.window.contentView)
        for x in stride(from: 20, to: 980, by: 120) {
            for y in stride(from: 20, to: 580, by: 80) {
                let hit = content.hitTest(CGPoint(x: x, y: y))
                expect(!(hit is CanvasView), "the canvas under (\(x), \(y))")
            }
        }
        expect(w.editor.document == document)
        expectEqual(w.editor.camera, camera)
    },
    test("narrow, the contents have the window; the list slides over them, and picking a part puts it away") {
        let w = try ManuscriptWindow(size: CGSize(width: 600, height: 600))
        w.open()
        expect(w.list == nil)
        expectEqual(w.at, "text")
        let slot = try require(w.editor.registry.hostPage)
        slot.setShowsList(w.editor, true)
        w.window.settle()
        expectEqual(w.at, first)
        w.press(.escape)
        expect(w.list == nil, "Escape puts it away first")
        expect(w.editor.page != nil)
        slot.setShowsList(w.editor, true)
        w.window.settle()
        w.press(.down, .return)
        expect(w.list == nil)
        expectEqual(w.at, "text")
        w.press(.escape)
        expect(w.editor.page == nil, "with no list to go to, Escape goes back")
    },
    test("a page over a shape in a list that isn't refused: a kind that asks for one made of what it hasn't got is") {
        struct Broken: CanvasPlugin {
            var id: PluginID { "broken" }
            func register(into registrar: inout PluginRegistrar) {
                registrar.shape(ManuscriptDefinition()) { $0.contribute(DetailPageContribution { _, _ in nil }, to: DetailPages.self) }
            }
        }
        do {
            _ = try Registry(plugins: [KeyboardPlugin(), SelectionPlugin(), AdornmentsPlugin(), FullPagePlugin(), Broken()])
            expect(false, "refused")
        } catch { expect("\(error)".contains("manuscript"), "\(error)") }
    },
    test("Tab from the list goes in, ⇧Tab to the filter, and nothing on the board is ever in the loop") {
        let w = try ManuscriptWindow()
        w.open()
        w.press(.backTab)
        expectEqual(w.at, "filter: ")
        w.press(.tab)
        expectEqual(w.at, first)
        w.press(.tab)
        expectEqual(w.at, "text")
        for _ in 0..<6 {
            w.press(.escape, .backTab, .tab, .tab)
            expect(w.at != "board")
        }
    },
])
