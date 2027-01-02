import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Geometry
import GitHub
import Scheduling
import Selection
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
    test("The person's turn is a dot where the mark was, with the mark under it or, on one line, after it; anybody else's is as it was") {
        let desk = CardDesk(), h = try day(desk), id = h.card("acme/shop#431", at: CGPoint(x: 600, y: 1100))
        drag(id, to: CGPoint(x: 100, y: top(14)), in: h)
        h.editor.selectedShapeIDs = []
        let gold = [138, 92, 0]
        for hours in [1.0, 0.5] {
            h.editor.transact { $0.update(id) { $0[SlotProperty.self] = hours == 1 ? Slot("14:00-15:00") : Slot("14:00-14:30") } }
            let card = try require(h.editor.shapeContext.frame(of: id)).offsetBy(dx: 0, dy: -1000), middle = hours == 1 ? card.minY + 20 : card.midY
            func box(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: card.minX + x - 7, y: y - 7, width: 14, height: 14) }
            desk.faces[name("acme/shop#431")] = HandFaces.pushed
            let yours = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
            expect(has(turnBlue, yours, in: box(19, middle).insetBy(dx: 6, dy: 6), within: 3), "the dot, \(hours)")
            expect(has(gold, yours, in: hours == 1 ? box(19, card.minY + 43) : box(41, middle), within: 30), "the mark, \(hours)")
            desk.faces[name("acme/shop#431")]?.isYours = false
            let theirs = renderBitmap(h.editor, size: CGSize(width: 1000, height: 800))
            expect(!has(turnBlue, theirs, in: card))
            expect(has(gold, theirs, in: box(19, middle), within: 30), "the mark alone, \(hours)")
        }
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
