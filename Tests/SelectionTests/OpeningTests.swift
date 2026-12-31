import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Selection
import TestKit

// Opening a shape (`ShapeOpening`): a double-click, Return, Enter and ⌘↓ open the only selected
// shape, by its kind's opener (pockets here show their boards), else by editing an `Editable` one, unless
// its kind is edited only as it's put down (`opensByEditing` false: crates here).

/// A crate: it holds shapes, and is edited only as it's put down, as a frame named as it lands is.
private struct Crate: BoxShapeProps {
    static let kind: ShapeKind = "crate"
    static let properties = Properties<Crate> { Property("frame", \.frame).required() }
    var frame: CGRect
}

extension Crate {
    init() { self.init(frame: .zero) }
}

private struct CrateDefinition {}

extension CrateDefinition: ShapeDefinition, ShapeContaining, Editable {
    func render(_ shape: ShapeRecord<Crate>, in context: RenderContext) {}
    var opensByEditing: Bool { false }
    func makeEditingView(for shape: ShapeRecord<Crate>, context: EditContext<Crate>) -> EditingView {
        let view = NSView()
        return EditingView(view: view, firstResponder: view)
    }
}

/// A signpost: it's edited in place, and a double-click on it goes to the shape it points at, but on its foot (its bottom 20 points).
private struct Signpost: BoxShapeProps {
    static let kind: ShapeKind = "signpost"
    static let properties = Properties<Signpost> {
        Property("frame", \.frame).required()
        Property("target", \.target)
    }
    var frame: CGRect
    var target: ShapeID?
}

extension Signpost {
    init() { self.init(frame: .zero, target: nil) }
}

private struct SignpostDefinition {}

extension SignpostDefinition: ShapeDefinition, Editable {
    func render(_ shape: ShapeRecord<Signpost>, in context: RenderContext) {}
    func makeEditingView(for shape: ShapeRecord<Signpost>, context: EditContext<Signpost>) -> EditingView {
        let view = NSView()
        return EditingView(view: view, firstResponder: view)
    }
}

/// A plaque: it's edited in place, and its lower half is read though it's locked.
private struct Plaque: BoxShapeProps {
    static let kind: ShapeKind = "plaque"
    static let properties = Properties<Plaque> { Property("frame", \.frame).required() }
    var frame = CGRect.zero
}

private struct PlaqueDefinition {}

extension PlaqueDefinition: ShapeDefinition, Editable {
    func render(_ shape: ShapeRecord<Plaque>, in context: RenderContext) {}
    func opensToRead(_ shape: ShapeRecord<Plaque>, at point: CGPoint?, in context: ShapeContext) -> Bool { point.map { $0.y > shape.props.frame.midY } ?? false }
    func makeEditingView(for shape: ShapeRecord<Plaque>, context: EditContext<Plaque>) -> EditingView {
        let view = NSView()
        return EditingView(view: view, firstResponder: view)
    }
}

@MainActor private func signposts() -> Contributor {
    Contributor(id: "signposts") { r in
        r.shape(SignpostDefinition()) { post in
            post.resizable(minimumSize: CGSize(width: 20, height: 20))
            post.goesByDoubleClick(where: { shape, point, editor in
                guard let target = shape.props.target, editor.shape(inFile: target) != nil else { return false }
                return point.map { $0.y < shape.props.frame.maxY - 20 } ?? true
            }) { shape, editor in
                if let target = shape.props.target { editor.goTo([target]) }
            }
        }
    }
}

@MainActor let openingTests = Suite("Opening shapes", [
    test("a locked shape whose words are read where they're pressed opens there by a click on it selected, or a double-click; anywhere else a click only selects it") {
        let log = RefusalLog(), h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FreezingPlugin(log: log), Contributor(id: "plaques") { $0.shape(PlaqueDefinition()) }])
        let plaque = h.add(Plaque(frame: CGRect(x: 100, y: 100, width: 200, height: 200))), words = CGPoint(x: 200, y: 250), above = CGPoint(x: 200, y: 150)
        h.editor.freeze([plaque])
        h.editor.selection = nil
        for (point, opens) in [(words, false), (above, false), (words, true)] {
            h.click(at: point)
            expectEqual(h.editor.editingShapeID, opens ? plaque : nil, "\(point)")
            expectEqual(h.editor.selection, plaque)
            h.wait(1000)
        }
        h.editor.endEditing()
        h.click(at: words, clickCount: 2)
        expectEqual(h.editor.editingShapeID, plaque)
        expectEqual(log.refusals, [], "reading is no try to change it")
        h.editor.endEditing()
        h.click(at: above, clickCount: 2)
        expectEqual([h.editor.editingShapeID.map { [$0] } ?? [], Array(log.refusals.joined())], [[], [plaque]])
    },
    test("a kind whose double-click goes somewhere: it goes, selected before or not, on the canvas and zoomed out, read-only too, and is never edited on the way; Back comes back to it") {
        let t = PocketBoards(), log = RefusalLog()
        let h = try pocketsHarness(t, [signposts(), FreezingPlugin(log: log)])
        let post = h.add(Signpost(frame: CGRect(x: 0, y: 200, width: 100, height: 100), target: t.b)), point = CGPoint(x: 50, y: 250)
        h.editor.selection = nil
        for zoom in [1, 0.3] {
            for selected in [false, true] {
                h.editor.camera = Camera(origin: .zero, zoom: zoom)
                h.editor.selection = selected ? post : nil
                let view = CGPoint(x: point.x * zoom, y: point.y * zoom)
                h.click(at: view)
                expectEqual(h.editor.editingShapeID, nil, "the first click only selects, at \(zoom), selected before: \(selected)")
                expectEqual(h.editor.selection, post)
                h.press(at: view, clickCount: 2)
                h.release()
                expectEqual(h.editor.board, t.pBoard, "gone to B's board, at \(zoom), selected before: \(selected)")
                expectEqual(h.editor.selectedShapeIDs, [t.b])
                h.press(at: CGPoint(x: 600, y: 500), clickCount: 3)
                h.release()
                expectEqual(h.editor.selectedShapeIDs, [t.b], "a third click of the same is the going's, on the board it went to")
                h.editor.goBack()
                expectEqual(h.editor.board, .root, "one step back")
                expectEqual(h.editor.selection, post)
                h.wait(1000)
            }
        }
        h.editor.camera = Camera()
        h.editor.freeze([post])
        h.click(at: point)
        h.press(at: point, clickCount: 2); h.release()
        expectEqual(h.editor.board, t.pBoard, "going changes nothing, so a read-only one goes")
        expectEqual(log.refusals, [])
    },
    test("a handle under a double-click on the only selected shape: the press is the shape's where its double-click goes, a drag's first press and one off the shape are the handle's") {
        let t = PocketBoards()
        let h = try pocketsHarness(t, [signposts()])
        let post = h.add(Signpost(frame: CGRect(x: 0, y: 200, width: 100, height: 100), target: t.b))
        let inside = CGPoint(x: 3, y: 203), outside = CGPoint(x: -3, y: 197), foot = CGPoint(x: 97, y: 297)
        for point in [inside, outside, foot] {
            h.editor.selection = post
            expect(h.editor.handle(atViewPoint: point) != nil, "a corner's handle is at \(point)")
            h.click(at: point)
            expectEqual(h.editor.board, .root)
            h.press(at: point, clickCount: 2)
            h.release()
            expectEqual(h.editor.board, point == inside ? t.pBoard : .root, "\(point)")
            expectEqual(h.editor.editingShapeID, nil, "\(point)")
            if point == inside { h.editor.goBack() }
            h.wait(1000)
        }
    },
    test("where a kind's double-click says it goes nowhere, for the shape or the point pressed, it opens the shape; a click on the only one selected never does, and Return always") {
        let t = PocketBoards()
        let h = try pocketsHarness(t, [signposts()])
        let post = h.add(Signpost(frame: CGRect(x: 0, y: 200, width: 100, height: 100), target: t.c))
        let blank = h.add(Signpost(frame: CGRect(x: 200, y: 200, width: 100, height: 100), target: nil))
        h.editor.selection = nil
        for (id, point) in [(post, CGPoint(x: 50, y: 284)), (blank, CGPoint(x: 250, y: 250))] {
            h.click(at: point)
            h.wait(1000)
            h.click(at: point)
            expectEqual(h.editor.editingShapeID, nil, "a click on it while it's the only one selected")
            expectEqual(h.editor.selection, id)
            h.press(at: point, clickCount: 2); h.release()
            expectEqual(h.editor.editingShapeID, id, "it opens: it's edited")
            h.editor.endEditing()
            h.wait(1000)
        }
        expect(h.editor.goesByDoubleClick(post) && !h.editor.goesByDoubleClick(post, at: CGPoint(x: 50, y: 284)) && !h.editor.goesByDoubleClick(blank))
        expect(!h.editor.goesByDoubleClick(t.c) && h.editor.canDoubleClick(t.c), "a card opens")
        expect(!h.editor.canDoubleClick(t.a), "a box does neither")
        h.editor.selection = post
        expect(h.key("\r"))
        expectEqual(h.editor.editingShapeID, post, "Return edits it, wherever its double-click goes")
    },
    test("a double-click on a shape whose kind opens opens it: a pocket shows its board, nothing selected there and nothing following the pointer, and the release does nothing") {
        let t = PocketBoards()
        let h = try pocketsHarness(t)
        h.click(at: t.pPoint)
        expectEqual(h.editor.selection, t.p)
        h.press(at: t.pPoint, clickCount: 2)
        expectEqual(h.editor.board, t.pBoard)
        expectEqual(h.editor.selectedShapeIDs, [])
        expect(h.editor.session == nil, "no press went on onto the board")
        h.drag(to: CGPoint(x: 300, y: 80))
        h.release()                                             // over B, where P was
        expectEqual(h.editor.selectedShapeIDs, [])
        expectEqual(h.editor.document[t.b]?.box, CGRect(x: 200, y: 0, width: 100, height: 100), "nothing moved")
        expectEqual(h.editor.document[t.p], nil)
    },
    test("a double-click on an editable kind still edits it, and one on a kind that neither opens nor edits does neither") {
        let t = PocketBoards()
        let h = try pocketsHarness(t)
        h.press(at: t.cPoint, clickCount: 2); h.release()
        expectEqual(h.editor.editingShapeID, t.c)
        expectEqual(h.editor.board, .root)
        h.press(at: t.aPoint, clickCount: 2); h.release()
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(h.editor.selection, t.a)
        expectEqual(h.editor.board, .root)
    },
    test("an opener that says which of its kind's shapes it opens: the ones it says no to are opened as a kind with no opener is, edited in place") {
        final class Claim { var yes = true }
        let claim = Claim()
        var opened: [ShapeID] = []
        let t = PocketBoards()
        let h = try pocketsHarness(t, [Contributor(id: "claiming") { r in
            r.opens(Card.self, "Open", where: { _, _ in claim.yes }) { card, _ in opened.append(card.id) }
        }])
        h.press(at: t.cPoint, clickCount: 2); h.release()
        expectEqual(opened, [t.c], "claimed: its opener runs")
        expectEqual(h.editor.editingShapeID, nil)
        expect(h.editor.canOpen(t.c))
        claim.yes = false
        h.editor.selection = nil
        h.press(at: t.cPoint, clickCount: 2); h.release()
        expectEqual(opened, [t.c], "declined: not again")
        expectEqual(h.editor.editingShapeID, t.c, "edited in place")
        expect(h.editor.canOpen(t.c), "it still opens, by editing")
        h.editor.endEditing()
        claim.yes = true
        h.editor.selection = t.c
        expect(h.editor.perform(.openSelection))
        expectEqual(opened, [t.c, t.c], "Return too")
    },
    test("a double-click on empty canvas still places what claims it") {
        let t = PocketBoards()
        let h = try pocketsHarness(t, cards: doubleClickCards())
        h.press(at: CGPoint(x: 700, y: 300), clickCount: 2)
        h.release()
        let card = try require(h.editor.document.shapes.last)
        expectEqual(card.kind, Card.kind)
        expectEqual(h.editor.editingShapeID, card.id)
        expectEqual(h.editor.board, .root)
    },
    test("Return, Enter and ⌘↓ open the only selected shape: a pocket's board, a card's editing") {
        let t = PocketBoards()
        let h = try pocketsHarness(t)
        let keys: [(String, Modifiers)] = [("\r", []), ("\u{3}", []), ("\u{F701}", .command)]
        for (key, modifiers) in keys {
            h.editor.selection = t.p
            h.hold(modifiers)
            expect(h.key(key))
            h.hold([])
            expectEqual(h.editor.board, t.pBoard)
            h.editor.goBack()
            expectEqual(h.editor.board, .root)
            expectEqual(h.editor.selection, t.p)
        }
        h.editor.selection = t.c
        expect(h.key("\r"))
        expectEqual(h.editor.editingShapeID, t.c)
    },
    test("Return with nothing to open still takes the key, and does nothing; ⌘↓ passes, as Go › Open Selection is dimmed") {
        let t = PocketBoards()
        let h = try pocketsHarness(t)
        for selection in [[], [t.a], [t.p, t.c]] {
            h.editor.selectedShapeIDs = selection
            expect(h.key("\r"))
            expect(h.key("\u{3}"))
            h.hold(.command)
            expect(!h.key("\u{F701}"))
            h.hold([])
            expectEqual(h.editor.board, .root)
            expectEqual(h.editor.editingShapeID, nil)
            expectEqual(h.editor.selectedShapeIDs, selection)
        }
    },
    test("Open Selection can run only for one selected shape that opens, with nothing under way and nothing being edited") {
        let t = PocketBoards()
        let h = try pocketsHarness(t)
        expect(!h.editor.canPerform(.openSelection))
        h.editor.selection = t.a
        expect(!h.editor.canPerform(.openSelection), "a box neither opens nor edits")
        h.editor.selection = t.c
        expect(h.editor.canPerform(.openSelection))
        expect(h.editor.beginEditing(t.c))
        expect(!h.editor.canPerform(.openSelection), "not while it's being edited: ⌘↓ is the text's")
        h.editor.endEditing()
        h.editor.selectedShapeIDs = [t.p, t.c]
        expect(!h.editor.canPerform(.openSelection), "not several")
        h.editor.selection = t.p
        expect(h.editor.canPerform(.openSelection))
        h.press(at: t.pPoint)
        expect(!h.editor.canPerform(.openSelection), "not mid-press")
        expect(!h.editor.perform(.openSelection))
        h.release()
        expect(h.editor.perform(.openSelection))
        expectEqual(h.editor.board, t.pBoard)
    },
    test("what can be opened: a shape on the board shown whose kind opens or edits, a read-only one too, whose editing is refused, though opening a board isn't") {
        let t = PocketBoards(), log = RefusalLog()
        let h = try pocketsHarness(t, [FreezingPlugin(log: log)])
        expect(h.editor.canOpen(t.p))
        expect(h.editor.canOpen(t.c))
        expect(!h.editor.canOpen(t.a))
        expect(!h.editor.canOpen(t.b), "not on the board shown")
        expect(!h.editor.canOpen(ShapeID()))
        h.editor.freeze([t.c, t.p])
        expect(h.editor.canOpen(t.c))
        expect(!h.editor.open(t.c))
        expectEqual(h.editor.editingShapeID, nil)
        expectEqual(log.refusals, [[t.c]])
        expect(h.editor.open(t.p))
        expectEqual(h.editor.board, t.pBoard, "entering is going somewhere, not a change")
        expectEqual(log.refusals, [[t.c]])
        expect(h.editor.canOpen(t.q))
        expect(!h.editor.open(t.b))
    },
    test("a kind edited only as it's put down isn't opened by being edited: a double-click and a click on the only one selected edit nothing, and Return goes into one that holds shapes") {
        let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), Contributor(id: "crates") { r in
            r.shape(CrateDefinition()) { crate in
                crate.tool(label: "Crate", systemImage: "shippingbox", placing: crate.editingPlacement(size: CGSize(width: 200, height: 200)) { Crate() })
            }
        }])
        h.editor.setTool(ToolID(placing: Crate.kind))
        h.click(at: CGPoint(x: 200, y: 200))
        let crate = try require(h.editor.document.shapes.first?.id)
        expectEqual(h.editor.editingShapeID, crate, "edited as it lands")
        h.editor.endEditing()
        expectEqual(h.editor.selection, crate)
        expect(!h.editor.canOpen(crate))
        expect(!h.editor.open(crate))
        h.wait(1000)
        h.click(at: CGPoint(x: 200, y: 200))
        h.wait(1000)
        h.press(at: CGPoint(x: 200, y: 200)); h.release()
        h.press(at: CGPoint(x: 200, y: 200), clickCount: 2); h.release()
        expectEqual(h.editor.editingShapeID, nil, "a click on it while it's selected, and a double-click")
        let box = h.add(Box(CGRect(x: 150, y: 150, width: 40, height: 40)))
        h.editor.put([box], in: crate)
        h.editor.selection = crate
        expect(h.editor.perform(.openSelection))
        expectEqual(h.editor.selectedShapeIDs, [box], "into it")
        expectEqual(h.editor.editingShapeID, nil)
    },
    test("one opener per kind; one for every kind is the fallback a kind's own overrides") {
        expectThrows(RegistryError.conflict(point: "ShapeOpening", key: "pocket", plugins: ["opening-pockets", "more"])) {
            _ = try Registry(plugins: [KeyboardPlugin(), SelectionPlugin(), PocketsPlugin(), openingPockets(), Contributor(id: "more") { r in
                r.opens(Pocket.self, "Open Again") { _, _ in }
            }])
        }
        var opened: [ShapeID] = []
        let t = PocketBoards()
        let h = try pocketsHarness(t, [Contributor(id: "everything") { r in
            r.contribute(ShapeOpener(title: "Open") { id, _ in opened.append(id) }, to: ShapeOpening.self)
        }])
        expect(h.editor.open(t.a))
        expectEqual(opened, [t.a], "a box opens by the fallback")
        expect(h.editor.open(t.c))
        expectEqual(opened, [t.a, t.c], "so does a card, which isn't edited")
        expectEqual(h.editor.editingShapeID, nil)
        expect(h.editor.open(t.p))
        expectEqual(opened, [t.a, t.c], "a pocket by its own")
        expectEqual(h.editor.board, t.pBoard)
    },
])
