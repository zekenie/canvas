import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Colors
import CoreGraphics
import Geometry
import Inboxes
import Keyboard
import Selection
import TestKit
import Titles

// The inbox as a kind: its size, its column's room, its tool, and what it does and doesn't opt into. How a container keeps a line is the
// core's (CanvasTests' "Lining up"), and an inbox with notes in it the shipped list's (CompositionTests' InboxShippedTests).

@MainActor let inboxTests = Suite("Inbox", [
    test("I and a click put an empty one down, 300 by 110, in the middle of the click, its name to type") {
        let h = try inboxHarness()
        h.key("i")
        h.press(at: CGPoint(x: 400, y: 300))
        h.release()
        let inbox = try require(h.editor.document.shapes.first)
        expectEqual(inbox.kind, Inbox.kind)
        expectEqual(inbox.box, CGRect(x: 250, y: 245, width: 300, height: 110))
        expectEqual(h.editor.editingShapeID, inbox.id)
    },
    test("what's in it stands 28 down and 20 in, 16 apart, over a lip of 34; a wider one makes it wider, and nothing makes it smaller than empty") {
        let h = try inboxHarness()
        let inbox = h.addInbox()
        let first = h.add(Box(CGRect(x: 900, y: 900, width: 100, height: 60))), wide = h.add(Box(CGRect(x: 900, y: 900, width: 400, height: 40)))
        h.editor.put([first], in: inbox)
        expectEqual(h.editor.document[first]?.box?.origin, CGPoint(x: 120, y: 128))
        expectEqual(h.editor.document[inbox]?.box?.size, CGSize(width: 300, height: 138))
        h.editor.put([wide], in: inbox)
        expectEqual(h.editor.document[wide]?.box?.origin, CGPoint(x: 120, y: 128))
        expectEqual(h.editor.document[first]?.box?.origin, CGPoint(x: 120, y: 184))
        expectEqual(h.editor.document[inbox]?.box?.size, CGSize(width: 440, height: 194))
        h.editor.transact { $0.delete([first, wide]) }
        expectEqual(h.editor.document[inbox]?.box, CGRect(x: 100, y: 100, width: 300, height: 110))
    },
    test("pressed anywhere, it's selected, and dragged, it takes what's in it along; it has no handles") {
        let h = try inboxHarness()
        let inbox = h.addInbox(), held = h.add(Box(CGRect(x: 900, y: 900, width: 100, height: 60)))
        h.editor.put([held], in: inbox)
        h.press(at: CGPoint(x: 350, y: 160))
        expectEqual(h.editor.selection, inbox)
        for step in 1...4 { h.drag(to: CGPoint(x: 350 + step * 10, y: 160)) }
        h.release()
        expectEqual(h.editor.document[held]?.box?.origin, CGPoint(x: 160, y: 128))
        expectEqual(h.editor.handle(atViewPoint: CGPoint(x: 440, y: 238)) == nil, true, "as big as its column, never dragged bigger")
    },
    test("put down over shapes it takes none of them in") {
        let h = try inboxHarness()
        let under = h.add(Box(CGRect(x: 380, y: 290, width: 40, height: 20)))
        h.key("i")
        h.press(at: CGPoint(x: 400, y: 300))
        h.release()
        expectEqual(h.editor.holder(of: under), nil)
    },
    test("it's named, colored, typed, constrained, mentioned and turned as a frame is, and read as what it holds") {
        let registry = try Registry(plugins: inboxPlugins())
        expect(registry.isColorable(Inbox.kind))
        expect(registry.isContainer(AnyShapeRecord(ShapeRecord(Inbox()))))
        let h = try inboxHarness()
        let inbox = h.addInbox(title: "Triage")
        expectEqual(h.editor.accessibleDescription(of: inbox)?.value, "Empty")
        h.editor.put([h.add(Box(CGRect(x: 900, y: 900, width: 100, height: 60)))], in: inbox)
        expectEqual(h.editor.accessibleDescription(of: inbox)?.value, "1 shape")
    },
])

@MainActor let inboxLookTests = Suite("The inbox's look", [
    test("a well below the canvas with a lip along its foot, notched in the middle, square on top and with no line there") {
        for (dark, well, lip) in [(false, [236, 236, 236], [209, 209, 209]), (true, [18, 18, 18], [66, 66, 66])] {
            let h = try inboxHarness()
            _ = h.addInbox()
            let drawn = render(h.editor, dark: dark)
            expectColor(pixel(drawn, at: CGPoint(x: 330, y: 150)), well, "the well")
            expectColor(pixel(drawn, at: CGPoint(x: 330, y: 100)), well, "to its top edge")
            expectColor(pixel(drawn, at: CGPoint(x: 120, y: 190)), lip, "the lip")
            expectColor(pixel(drawn, at: CGPoint(x: 250, y: 185)), well, "its notch")
            expectColor(pixel(drawn, at: CGPoint(x: 250, y: 200)), lip, "and the lip under that")
            let corner = pixel(drawn, at: CGPoint(x: 101, y: 208))
            expect(abs(corner[0] - lip[0]) > 8, "round at its foot: \(corner)")
        }
    },
    test("a color of its own is on its sides, with some of it in the lip and a little in the well") {
        let h = try inboxHarness()
        let plain = render({ _ = h.addInbox(); return h.editor }(), dark: false)
        let other = try inboxHarness()
        _ = other.addInbox(color: .green)
        let green = render(other.editor, dark: false)
        for (point, least, what) in [(CGPoint(x: 330, y: 150), 2, "the well"), (CGPoint(x: 120, y: 190), 20, "the lip"), (CGPoint(x: 100, y: 150), 40, "a side")] {
            let was = pixel(plain, at: point), now = pixel(green, at: point)
            expect((now[1] - now[0]) - (was[1] - was[0]) >= least, "\(what): \(was) then \(now)")
        }
    },
    test("what would take what's dragged has the accent in it, and lets it go with the press") {
        let h = try inboxHarness()
        _ = h.addInbox()
        _ = h.add(Box(CGRect(x: 500, y: 300, width: 60, height: 20)))
        let before = pixel(render(h.editor, dark: false), at: CGPoint(x: 120, y: 190))
        h.press(at: CGPoint(x: 510, y: 310))
        for step in 1...4 { h.drag(to: CGPoint(x: 510 - step * 50, y: 310 - step * 38)) }
        let during = pixel(render(h.editor, dark: false), at: CGPoint(x: 120, y: 190))
        expect(before != during, "\(during)")
        h.editor.cancel()
        expectEqual(pixel(render(h.editor, dark: false), at: CGPoint(x: 120, y: 190)), before)
    },
    test("zoomed out it's the well and the lip, without the notch") {
        let h = try inboxHarness()
        _ = h.addInbox()
        h.editor.camera = Camera(origin: CGPoint(x: 0, y: 0), zoom: 0.2)
        let drawn = render(h.editor, dark: false)
        expectColor(pixel(drawn, at: CGPoint(x: 60, y: 28)), [236, 236, 236], "the well")
        expectColor(pixel(drawn, at: CGPoint(x: 50, y: 38)), [209, 209, 209], "the lip, whole", within: 6)
    },
])
