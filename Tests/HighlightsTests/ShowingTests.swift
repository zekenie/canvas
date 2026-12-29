import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import Selection
import TestKit

// When a highlight shows, how long, what takes it down, and what it does to the view.

/// How long a view takes to get anywhere here, at most, and how long one is seen before the next.
private let trip = 900, seen = 1500

/// A step of an agent's: what `canvas draw` does.
@MainActor private func agent(_ h: EditorHarness, _ change: (inout Transaction) -> Void) {
    h.editor.transact("Draw") {
        $0.byAgent = true
        change(&$0)
    }
}

@MainActor let showingTests = Suite("Highlights: when one shows", [
    test("out of the view, the view goes to it, whole and clear of the edges; what is selected, the file and undo are as they were") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.editor.selection = b.here
        let revision = h.editor.revision, zoom = h.editor.camera.zoom
        expectEqual(h.show(b.far, say: "This one"), .moves)
        expect(h.editor.camera != h.editor.cameraTarget, "on its way")
        h.play(trip)
        expectEqual(h.editor.camera, h.editor.cameraTarget)
        expectEqual(h.editor.camera.zoom, zoom, "their zoom")
        expect(CGRect(origin: .zero, size: view).insetBy(dx: 48, dy: 48).contains(try h.inView(b.far)))
        expectEqual(h.editor.selection, b.here)
        expectEqual(h.editor.revision, revision)
        expect(!h.editor.undoHistory.canUndo)
        expectEqual(h.shown, [b.far])
    },
    test("in view, the view stays") {
        let b = Apart(), h = try highlightHarness(b.file), camera = h.editor.camera
        expectEqual(h.show(b.here), .stays)
        h.play(trip)
        expectEqual(h.editor.camera, camera)
        expectEqual(h.shown, [b.here])
        expect(!h.editor.canGoBack)
    },
    test("so far out that nothing can be made out, the view goes nearer; near, it keeps the person's zoom") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.editor.camera = Camera(origin: CGPoint(x: -200, y: -200), zoom: 0.2)
        expectEqual(h.show(b.here), .moves)
        expectEqual(h.editor.cameraTarget.zoom, 1)
        h.play(trip)
        h.highlights.dismiss()
        h.editor.camera = Camera(origin: CGPoint(x: 3000, y: 2000), zoom: 1.5)
        expectEqual(h.show(b.here), .moves)
        expectEqual(h.editor.cameraTarget.zoom, 1.5)
        h.highlights.dismiss()
        h.editor.camera = Camera(origin: CGPoint(x: 350, y: 250), zoom: 0.6)
        expectEqual(h.show(b.here), .moves, "too near the edge")
        expectEqual(h.editor.cameraTarget.zoom, 1, "60% is small to read: going anyway, it goes to 100%")
    },
    test("several are brought into view together, zoomed out for them; too far apart, the first is") {
        let b = Apart(), h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: b.records + [leaf("near", at: CGPoint(x: 1200, y: 300), id: ShapeID())])))
        let near = try require(h.editor.document.shapes.last).id
        expectEqual(h.show(b.here, near), .moves)
        h.play(trip)
        let whole = CGRect(origin: .zero, size: view).insetBy(dx: 47, dy: 47)
        expect(whole.contains(try h.inView(b.here)))
        expect(whole.contains(try h.inView(near)))
        expect(h.editor.camera.zoom < 1 && h.editor.camera.zoom >= 0.5, "\(h.editor.camera.zoom)")
        h.highlights.dismiss()
        expectEqual(h.show(b.low, b.far), .moves)
        h.play(trip)
        expect(whole.contains(try h.inView(b.low)))
        expect(!whole.intersects(try h.inView(b.far)))
    },
    test("Back returns to where a run of them began, in one step; one after the person moved the view is a step of its own") {
        let b = Apart(), h = try highlightHarness(b.file), start = h.editor.camera
        h.show(b.far)
        h.show(b.low)
        h.play(trip + seen + trip)
        expectEqual(h.shown, [b.low])
        h.editor.goBack()
        h.play(trip)
        expectEqual(h.editor.camera, start)
        expect(!h.editor.canGoBack)
        h.show(b.far)
        h.play(trip + seen)
        h.editor.camera.origin.x += 40
        let moved = h.editor.camera
        h.show(b.low)
        h.play(trip)
        h.editor.goBack()
        h.play(trip)
        expectEqual(h.editor.camera, moved)
        h.editor.goBack()
        h.play(trip)
        expectEqual(h.editor.camera, start)
    },
    test("asked for in a row, each is seen for a moment, its view at rest, before the next takes over") {
        let b = Apart(), h = try highlightHarness(b.file)
        expectEqual(h.show(b.here), .stays)
        h.wait(200)
        expectEqual(h.show(b.far), .inTurn(1))
        expectEqual(h.show(b.low), .inTurn(2))
        h.play(seen - 220)
        expectEqual(h.shown, [b.here])
        h.play(40)
        expectEqual(h.shown, [b.far], "its turn")
        // The view arrives in under a second, and it's seen for a second and a half from then.
        h.play(seen + 200)
        expectEqual(h.shown, [b.far])
        h.play(trip)
        expectEqual(h.shown, [b.low])
        h.play(20_000)
        expectEqual(h.shown, [b.low], "and it stays")
    },
    test("seen already, one gives way at once") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.here)
        h.play(seen)
        expectEqual(h.show(b.far), .moves)
        expectEqual(h.shown, [b.far])
    },
    test("it goes with their next press on the board, their next edit, Escape, or a minute on screen; and so does what waits its turn") {
        let b = Apart()
        @MainActor func ends(_ said: String, line: UInt = #line, _ act: @MainActor (EditorHarness) throws -> Void) throws {
            let h = try highlightHarness(b.file)
            h.show(b.here)
            h.show(b.far)
            try act(h)
            expectEqual(h.shown, nil, said, line: line)
            h.play(3000)
            expectEqual(h.shown, nil, "\(said): what waited is dropped", line: line)
        }
        try ends("a press") { h in
            h.press(at: CGPoint(x: 900, y: 600))
            h.release()
        }
        try ends("a press on it") { h in h.click(at: CGPoint(x: 500, y: 350)) }
        try ends("an edit") { h in h.editor.transact("Move") { $0.update(b.low) { $0.box?.origin.x += 10 } } }
        try ends("Escape") { h in expect(h.key("\u{1b}")) }
        try ends("taken down") { h in expectEqual(h.highlights.dismiss()?.targets.first?.shape, b.here) }
        let h = try highlightHarness(b.file)
        h.show(b.here)
        h.wait(59_000)
        expectEqual(h.shown, [b.here])
        h.wait(1100)
        expectEqual(h.shown, nil)
        expectEqual(h.highlights.dismiss(), nil, "nothing to take down")
    },
    test("Escape takes it down before it lets go of what is selected, and ends a press or a text first") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.editor.selection = b.far
        h.show(b.here)
        h.key("\u{1b}")
        expectEqual(h.shown, nil)
        expectEqual(h.editor.selection, b.far)
        h.key("\u{1b}")
        expectEqual(h.editor.selection, nil)
        h.show(b.here)
        h.editor.session = TranslatingSession(ids: [b.far], from: CGPoint(x: 100, y: 100), in: h.editor)
        h.editor.cancel()
        expect(h.editor.session == nil)
        expectEqual(h.shown, [b.here], "that one was the drag's")
    },
    test("it stays while they scroll, zoom, select by keys, or look at another board, and through an agent's own changes") {
        let b = Apart(), pocket = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: b.records + [AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 100, y: 500, width: 100, height: 60))))]),
                              children: [pocket: CanvasDocument()])
        let h = try highlightHarness(file)
        h.show(b.here)
        h.play(500)
        h.editor.camera.pan(by: CGSize(width: -30, height: -200))
        expectEqual(h.shown, [b.here])
        h.editor.camera.zoom = 0.7
        expectEqual(h.shown, [b.here])
        h.editor.selection = b.far
        expectEqual(h.shown, [b.here])
        agent(h) { $0.update(b.here) { $0.box?.origin.x += 40 } }
        expectEqual(h.shown, [b.here])
        h.enter(pocket)
        h.play(500)
        expectEqual(h.shown, [b.here])
        h.editor.showBoard(.root)
        expectEqual(h.shown, [b.here])
    },
    test("what the app writes by itself, a model's answer to something they did before, is no act of theirs: it stays, and so does what waits") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.here)
        h.show(b.far)
        h.editor.byItself { h.editor.transact("Fill") { $0.update(b.low) { $0.box?.origin.x += 10 } } }
        expectEqual(h.shown, [b.here])
        h.play(seen + trip)
        expectEqual(h.shown, [b.far])
        h.editor.transact("Move") { $0.update(b.low) { $0.box?.origin.x += 10 } }
        expectEqual(h.shown, nil)
    },
    test("while they drag, the view stays and the drag's own end is no answer to it; their next press is") {
        let b = Apart(), h = try highlightHarness(b.file), camera = h.editor.camera
        h.press(at: CGPoint(x: 500, y: 350))
        h.drag(to: CGPoint(x: 540, y: 380))
        expect(h.editor.session != nil)
        expectEqual(h.show(b.far), .labelled)
        h.drag(to: CGPoint(x: 600, y: 400))
        h.release()
        expectEqual(h.editor.camera, camera)
        expectEqual(h.shown, [b.far], "the drag was under way as it came")
        h.click(at: CGPoint(x: 200, y: 100))
        expectEqual(h.shown, nil)
    },
    test("in view while they drag, it's marked where it is") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.press(at: CGPoint(x: 500, y: 350))
        h.drag(to: CGPoint(x: 540, y: 380))
        expectEqual(h.show(b.here), .stays)
        h.release()
        expectEqual(h.shown, [b.here])
    },
    test("while they type, the view stays; what they were typing goes on, and an edit elsewhere is their answer") {
        let b = Apart(), memo = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: b.records + [AnyShapeRecord(ShapeRecord(id: memo, Card(CGRect(x: 100, y: 500, width: 100, height: 60))))]))
        let h = try highlightHarness(file, more: [CardsPlugin()]), camera = h.editor.camera
        expect(h.editor.beginEditing(memo))
        expectEqual(h.show(b.far), .labelled)
        h.editor.transact("Typing") { $0.update(memo) { $0.box?.size.width += 1 } }
        expectEqual(h.shown, [b.far], "their words go on")
        expectEqual(h.editor.camera, camera)
        h.editor.endEditing()
        expectEqual(h.shown, [b.far])
        h.editor.transact("Move") { $0.update(memo) { $0.box?.origin.x += 1 } }
        expectEqual(h.shown, nil)
    },
    test("a window nobody can see waits: it plays when they look, and its minute counts only while they can") {
        let b = Apart(), h = try highlightHarness(b.file), camera = h.editor.camera
        h.editor.setOnScreen(false)
        expectEqual(h.show(b.far), .whenSeen)
        h.play(5000)
        expectEqual(h.editor.camera, camera)
        h.editor.setOnScreen(true)
        expect(h.editor.cameraTarget != camera)
        h.play(trip + 30_000)
        expectEqual(h.shown, [b.far])
        h.editor.setOnScreen(false)
        h.wait(120_000)
        expectEqual(h.shown, [b.far])
        h.editor.setOnScreen(true)
        h.wait(28_000)
        expectEqual(h.shown, [b.far])
        h.wait(3000)
        expectEqual(h.shown, nil)
    },
    test("hidden before the next has its turn, that waits too: it plays when they look") {
        let b = Apart(), h = try highlightHarness(b.file), camera = h.editor.camera
        h.show(b.here)
        h.show(b.far)
        h.play(500)
        h.editor.setOnScreen(false)
        h.play(8000)
        expectEqual(h.shown, [b.here])
        expectEqual(h.editor.camera, camera)
        h.editor.setOnScreen(true)
        h.play(trip)
        expectEqual(h.shown, [b.far])
        expect(h.editor.camera != camera)
    },
    test("asked for long before another, one that waited is passed over: they see what is pointed at now") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.editor.setOnScreen(false)
        h.show(b.far)
        h.wait(11_000)
        h.show(b.low)
        h.editor.setOnScreen(true)
        expectEqual(h.shown, [b.low])
        h.play(trip + seen + trip)
        expectEqual(h.shown, [b.low])
    },
    test("on another board, that board is shown at the thing, and Back returns to the first") {
        let b = Apart(), pocket = ShapeID(), inside = ShapeID()
        let file = CanvasFile(root: CanvasDocument(shapes: b.records + [AnyShapeRecord(ShapeRecord(id: pocket, Pocket(CGRect(x: 100, y: 500, width: 100, height: 60))))]),
                              children: [pocket: CanvasDocument(shapes: [leaf("inside", at: CGPoint(x: 5000, y: 5000), id: inside)])])
        let h = try highlightHarness(file), start = h.editor.camera
        expectEqual(h.show(inside), .moves)
        expectEqual(h.editor.board, BoardID(owner: pocket))
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(inside)), "at once")
        h.play(500)
        h.editor.goBack()
        expectEqual(h.editor.board, .root)
        expectEqual(h.editor.camera, start)
        // Not from under their hands.
        h.press(at: CGPoint(x: 500, y: 350))
        h.drag(to: CGPoint(x: 540, y: 380))
        expectEqual(h.show(inside), .labelled)
        expectEqual(h.editor.board, .root)
        h.release()
        expectEqual(h.editor.board, .root)
    },
    test("one that is deleted drops out, and with the last of them it goes; one gone before its turn is passed over") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.here, b.far)
        h.play(trip)
        agent(h) { $0.delete([b.far]) }
        expectEqual(h.shown, [b.here, b.far])
        agent(h) { $0.delete([b.here]) }
        expectEqual(h.shown, nil)
        h.show(b.low)
        h.show(b.here)
        h.play(seen + trip * 2)
        expectEqual(h.shown, [b.low])
    },
    test("with less motion asked for, the view is there at once") {
        let b = Apart(), h = try highlightHarness(b.file, reducesMotion: true)
        expectEqual(h.show(b.far), .moves)
        expectEqual(h.editor.camera, h.editor.cameraTarget)
        expect(CGRect(origin: .zero, size: view).contains(try h.inView(b.far)))
    },
    test("they take the view on its way: it stops there, and the highlight plays where it is") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.far)
        h.play(100)
        h.editor.camera.pan(by: CGSize(width: 0, height: -10))
        let camera = h.editor.camera
        h.play(trip)
        expectEqual(h.editor.camera, camera)
        expectEqual(h.shown, [b.far])
    },
    test("VoiceOver hears what is highlighted, and the words") {
        let b = Apart(), h = try highlightHarness(b.file)
        h.show(b.here, b.far, say: "The two that change")
        expectEqual(h.editor.announcements.last, "Highlighted here, far: The two that change")
    },
    test("still, it asks for no more frames") {
        let b = Apart(), h = try highlightHarness(b.file), redraws = Redraws()
        h.editor.delegate = redraws
        h.show(b.here, say: "Here")
        h.play(3000)
        expect(redraws.count > 20)
        redraws.count = 0
        h.play(5000)
        expectEqual(redraws.count, 0)
        h.highlights.dismiss()
        h.play(1000)
        redraws.count = 0
        h.play(5000)
        expectEqual(redraws.count, 0, "nor once it has gone")
    },
    test("a window closed while one shows, on its way there or still: nothing keeps the editor, and a frame that was asked for finds nothing") {
        for ms in [100, trip + 3000] {
            weak var editor: CanvasEditor?
            weak var state: HighlightState?
            var clock: ManualScheduler?
            // In a pool of its own, so what is let go is gone before the clock goes on (the test's own drains as it ends).
            try autoreleasepool {
                let b = Apart(), h = try highlightHarness(b.file)
                (editor, state, clock) = (h.editor, h.highlights, h.scheduler)
                h.show(b.far, say: "This one")
                h.play(ms)
                // As its window draws it: what a frame shows is kept till the next.
                _ = renderBitmap(h.editor, size: view)
                expectEqual(h.shown, [b.far])
            }
            expect(editor == nil && state == nil, "\(ms) ms after it began")
            clock?.advance(by: .seconds(60))
        }
    },
])
