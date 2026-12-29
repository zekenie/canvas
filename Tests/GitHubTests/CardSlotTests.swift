import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Geometry
import GitHub
import Scheduling
import TextEditing
import TestKit
import Titles

/// The hours of a made-up day on the root, 08:00 to 18:00 from x 100.
private struct HoursPlugin: CanvasPlugin {
    var id: PluginID { "hours-test" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.hours { board, _ in board == .root ? Hours(origin: CGPoint(x: 100, y: 0), shown: 8...18) : nil }
    }
}

/// The kit on a board with hours, looked at from 13:00.
@MainActor private func day(_ desk: CardDesk, finding: Bool = false) throws -> EditorHarness {
    let faces = CardFaces { [weak desk] record, _ in record.typed(as: PullRequestCard.self)?.props.pull.flatMap { desk?.faces[$0] } }
    let found: [any CanvasPlugin] = finding ? [FindPlugin(), GitHubFindPlugin(faces: faces)] : []
    let h = try EditorHarness(plugins: desk.plugins() + [SchedulingKeysPlugin(), HoursPlugin()] + found, file: CanvasFile())
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    h.editor.turn(GitHubKit.self, on: true)
    h.editor.undoHistory.seal()
    h.editor.camera = Camera(origin: CGPoint(x: 0, y: 1000), zoom: 1)
    return h
}

private func top(_ hour: Double) -> CGFloat { CGFloat(hour) * 78 + 1 }

/// A drag of a card by a place near its top until its top left corner is at `origin`, in world units: just under the top of one with
/// no time, whose time the pointer says, and lower on one with a time, clear of its handle.
@MainActor private func drag(_ id: ShapeID, to origin: CGPoint, in h: EditorHarness) {
    let frame = h.editor.shapeContext.frame(of: id)!
    let grab = CGPoint(x: frame.midX, y: frame.minY + (h.editor.document[id]?[SlotProperty.self] == nil ? 2 : 36))
    h.press(at: h.view(grab))
    h.drag(to: h.view(grab + (origin - frame.origin)))
    h.release()
}

@MainActor let cardSlotTests = Suite("A pull request with a time", [
    test("A card dropped on the hours takes the slot it lies at, as long as it and the lane's width, and dragged off is a card again") {
        let desk = CardDesk(), h = try day(desk)
        let id = h.card("acme/shop#431", at: CGPoint(x: 600, y: 1100))
        drag(id, to: CGPoint(x: 120, y: top(14)), in: h)
        expectEqual(h.editor.document[id]?[SlotProperty.self], Slot("14:00-15:00"))
        expectEqual(h.editor.shapeContext.frame(of: id), CGRect(x: 100, y: top(14), width: 340, height: 76))
        expectEqual(h.editor.undoHistory.undoName, "Move")
        drag(id, to: CGPoint(x: 600, y: top(14)), in: h)
        expect(h.editor.document[id]?[SlotProperty.self] == nil)
        expectEqual(h.editor.shapeContext.frame(of: id), CGRect(x: 600, y: top(14), width: 360, height: 121))
        h.editor.undo()
        expectEqual(h.editor.shapeContext.frame(of: id)?.width, 340)
    },
    test("A card the tool puts on the hours has its time before its name is typed, so the field is over the card in the lane") {
        let desk = CardDesk(), h = try day(desk)
        expect(h.key("p"))
        h.click(at: h.view(CGPoint(x: 270, y: top(15) + 50)))
        let id = try require(h.editor.document.shapes.first { $0.kind == PullRequestCard.kind }).id
        expectEqual(h.editor.document[id]?[SlotProperty.self], Slot("15:30-16:30"))
        expectEqual(h.editor.shapeContext.frame(of: id), CGRect(x: 100, y: top(15.5), width: 340, height: 76))
        let field = try require(h.editor.makeEditingView()?.view as? TitleField).field
        field.insertText("acme/shop#431", replacementRange: NSRange(location: 0, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(h.editor.document[id]?[SlotProperty.self], Slot("15:30-16:30"))
        expectEqual(h.editor.undoHistory.undoName, "Add Pull Request")
        h.editor.undo()
        expect(h.editor.document.shapes.allSatisfy { $0.kind != PullRequestCard.kind }, "one step")
    },
    test("Escape while its name is typed leaves nothing, and what was at its time stays where it was") {
        let desk = CardDesk(), h = try day(desk)
        let other = h.card("acme/shop#12", at: CGPoint(x: 600, y: 1100))
        drag(other, to: CGPoint(x: 100, y: top(15.5)), in: h)
        h.editor.undoHistory.seal()
        let before = h.editor.document
        expect(h.key("p"))
        h.click(at: h.view(CGPoint(x: 500, y: top(15.5) + 10)))
        let id = try require(h.editor.document.shapes.first { $0.id != other }).id
        expectEqual(h.editor.document[id]?.box?.origin, CGPoint(x: 446, y: top(15.5)))
        let field = try require(h.editor.makeEditingView()?.view as? TitleField).field
        field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(h.editor.document, before)
    },
    test("A reading from outside while its name is typed leaves it its time") {
        let desk = CardDesk(), h = try day(desk)
        let other = h.card("acme/shop#12", at: CGPoint(x: 600, y: 1100))
        h.editor.undoHistory.seal()
        expect(h.key("p"))
        h.click(at: h.view(CGPoint(x: 270, y: top(15) + 50)))
        let field = try require(h.editor.makeEditingView()?.view as? TitleField).field
        field.insertText("acme/shop#431", replacementRange: NSRange(location: 0, length: 0))
        expect(h.editor.canTakeFromOutside)
        h.editor.fromOutside { h.editor.transact("Calendar") { $0.translate([other], by: CGPoint(x: 20, y: 0)) } }
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let id = try require(h.editor.document.shapes.first { $0.kind == PullRequestCard.kind && $0.id != other }).id
        expectEqual(h.editor.document[id]?[SlotProperty.self]?.minutes, 60)
    },
    test("Its pill goes while it has a time, as it would lie over the slot above, and comes back with the card") {
        let desk = CardDesk(), h = try day(desk)
        let id = h.card("acme/shop#431", at: CGPoint(x: 600, y: 1100))
        expect(h.editor.titlePillRect(of: id) != nil)
        drag(id, to: CGPoint(x: 120, y: top(14)), in: h)
        expect(h.editor.titlePillRect(of: id) == nil)
        h.editor.undo()
        expect(h.editor.titlePillRect(of: id) != nil)
    },
    test("A stack, a repository and a search have no time to take") {
        let desk = CardDesk(), h = try day(desk)
        let id = h.stack("acme/shop#431")
        h.editor.camera = .init()
        drag(id, to: CGPoint(x: 100, y: 300), in: h)
        expect(h.editor.document[id]?[SlotProperty.self] == nil)
        expectEqual(h.editor.document[id]?.box?.origin, CGPoint(x: 100, y: 300))
    },
    test("Its time is what VoiceOver hears first") {
        let desk = CardDesk(), h = try day(desk)
        desk.faces[name("acme/shop#431")] = HandFaces.review
        let id = h.card("acme/shop#431", at: CGPoint(x: 600, y: 1100))
        drag(id, to: CGPoint(x: 100, y: top(14)), in: h)
        let said = try require(h.editor.accessibleDescription(of: id)?.value)
        expect(said.hasPrefix(Slot("14:00-15:00")!.times() + ". "), said)
    },
    test("Find marks its title and whose turn it is where the short card draws them, and no more than it draws") {
        let desk = CardDesk(), h = try day(desk, finding: true)
        desk.faces[name("acme/shop#431")] = HandFaces.pushed
        let id = h.card("acme/shop#431", at: CGPoint(x: 600, y: 1100))
        drag(id, to: CGPoint(x: 100, y: top(14)), in: h)
        let title = try require(h.editor.rects(of: try require(h.editor.findWords("refunds to orders", on: id))).first)
        expect(title.minY > top(14) && title.maxY < top(14) + 30, "\(title)")
        let turn = try require(h.editor.rects(of: try require(h.editor.findWords("pushed since", on: id))).first)
        expect(turn.minY > top(14) + 28 && turn.maxY < top(15) && turn.maxX < 440, "\(turn)")
        expect(h.editor.findWords("checks passed", on: id) == nil, "not drawn")
        let number = try require(h.editor.rects(of: try require(h.editor.findWords("#431", on: id))).first)
        expect(number.minX > title.maxX && number.maxX < 440 && number.maxY < top(14) + 30, "\(number)")
    },
])
