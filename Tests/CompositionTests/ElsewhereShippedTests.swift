import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import DetailPanel
import Find
import Formulas
import Foundation
import Frames
import Geometry
import Grouping
import LanguageModels
import Locking
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import Titles
import Types

// The values a frame says on its tab, a subboard along its foot and an arrow in its pill, on the shipped list in a window: pressed with each
// button and key held, selected, grouped and locked; rested on; gone through by the keys; dragged; and in a picture of the board. What each
// says and where it stands are TypesTests' and the kinds' own tests'.

/// A frame, a subboard and what a press on a value of theirs opens, which is only noted.
@MainActor
private final class Trip {
    let pasteboard = NSPasteboard.withUniqueName()
    let h: EditorHarness
    let editor: CanvasEditor
    let window: NSWindow
    let canvas: CanvasView
    let frame = ShapeID(), card = ShapeID()
    /// The values a press opened.
    private(set) var opened: [FormulaCell] = []

    init() throws {
        let pasteboard = self.pasteboard
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        editor = h.editor
        (window, canvas) = windowed(editor)
        window.isReleasedWhenClosed = false
        editor.viewportDidResize(to: CGSize(width: 1600, height: 900))
        add(Frame(frame: CGRect(x: 40, y: 60, width: 500, height: 240)), frame, "Sprint 12", ["capacity": 22, "owner": "Dana"])
        add(Subboard(frame: CGRect(x: 700, y: 60, width: 300, height: 180)), card, "Types", ["files": 133])
        write("capacity + 2", as: "points", on: frame)
        write("28000 + 649", as: "lines", on: card)
        editor.formulaLight?.opens = { [weak self] opening in
            self?.opened.append(opening.cell)
            return true
        }
        editor.selectedShapeIDs = []
        settle()
    }

    @discardableResult
    func add<P: ShapeProps>(_ props: P, _ id: ShapeID = ShapeID(), _ title: String? = nil, _ values: JSONObject = [:]) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(id: id, props))
        if let title { record[TitleProperty.self] = title }
        if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
        editor.transact { $0.insert(record) }
        return id
    }

    func write(_ formula: String, as key: String, on shape: ShapeID) {
        editor.fieldWriter?.setFormula(FormulaText(formula, order: .labelsFirst), of: shape, key)
    }

    func settle() {
        for _ in 0..<100 {
            h.scheduler.advance(by: .zero)
            if editor.formulas?.isBusy != true { break }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
    }

    func close() {
        window.close()
        pasteboard.releaseGlobally()
    }

    func tab(_ id: ShapeID) throws -> AdornmentFrame { try require(editor.adornmentFrames(of: id).first { $0.adornment == .of(TitleTab.self) }) }
    func part(_ key: String, of id: ShapeID) throws -> AdornmentFrame.Part {
        try require(editor.adornmentFrames(of: id).flatMap(\.parts).first { $0.id == AdornmentPartID(FormulaCell(id, key)) }, "a part for \(key)")
    }
    func at(_ key: String, of id: ShapeID) throws -> CGPoint {
        let rect = try part(key, of: id).rect
        return CGPoint(x: rect.midX, y: rect.midY)
    }
}

private func bound(_ id: ShapeID, at anchor: CGPoint? = nil) -> ArrowTerminal {
    .bound(ArrowBinding(shapeID: id, normalizedAnchor: anchor ?? CGPoint(x: 0.5, y: 0.5), isPrecise: anchor != nil, isExact: false))
}

@MainActor let elsewhereShippedTests = Suite("Values off a note, shipped", [
    test("a value on a frame's tab is the frame's to press: a plain click opens it, the frame selected already or not; ⇧ and ⌘ select, the hand pans, a right-click is the frame's menu") {
        let t = try Trip(), h = t.h, editor = t.editor
        defer { t.close() }
        let at = try t.at("capacity", of: t.frame)
        /// A click apart from the last one, and what it opened.
        @MainActor func click(_ modifiers: Modifiers = []) -> [String] {
            let before = t.opened.count
            h.wait(1_000)
            h.hold(modifiers)
            h.click(at: at)
            h.hold([])
            return t.opened.dropFirst(before).map(\.slot)
        }
        expectEqual(click(), ["capacity"])
        expectEqual(editor.selectedShapeIDs, [t.frame])
        expectEqual(click(), ["capacity"], "selected alone, its top side runs under the tab: the value is still the press's")
        expectEqual(click(.shift), [])
        expectEqual(editor.selectedShapeIDs, [], "⇧ takes it out of the selection")
        expectEqual(click(.shift), [])
        expectEqual(editor.selectedShapeIDs, [t.frame], "and adds it")
        editor.selectedShapeIDs = []
        expectEqual(click(.command), [])
        expectEqual(editor.selectedShapeIDs, [t.frame])
        editor.selectedShapeIDs = []
        let menu = try require(h.secondaryClick(at: at)).outline
        expect(menu.contains("Turn into Subboard"), "the frame's menu: \(menu)")
        expectEqual(t.opened.count, 2)
        editor.setTool(.hand)
        h.press(at: at)
        h.drag(to: CGPoint(x: at.x + 30, y: at.y + 30))
        h.release()
        expectEqual(editor.camera.origin, CGPoint(x: -30, y: -30), "the hand pans from it")
        expectEqual(t.opened.count, 2)
        expectEqual(editor.document[t.frame]?.box?.origin, CGPoint(x: 40, y: 60))
    },
    test("in a group a click is the group's, then the frame's, then the value's; in a locked frame a press is told, and a drag moves nothing") {
        let t = try Trip(), h = t.h, editor = t.editor
        defer { t.close() }
        let note = t.add(StickyNote(frame: CGRect(x: 100, y: 600, width: 200, height: 200)))
        expect(editor.group([t.frame, note]))
        editor.selectedShapeIDs = []
        let at = try t.at("capacity", of: t.frame)
        for (selected, opened) in [([t.frame, note], 0), ([t.frame], 0), ([t.frame], 1)] {
            h.wait(1_000)
            h.click(at: at)
            expectEqual(Set(editor.selectedShapeIDs), Set(selected))
            expectEqual(t.opened.count, opened)
        }
        editor.ungroup([t.frame, note])
        editor.lock([t.frame])
        editor.selectedShapeIDs = []
        t.settle()
        h.wait(1_000)
        let locked = try t.at("capacity", of: t.frame)
        h.click(at: locked)
        expectEqual(t.opened.count, 2, "what opens it says why it can't be changed")
        h.press(at: locked)
        h.drag(to: CGPoint(x: locked.x + 60, y: locked.y + 60))
        h.release()
        expectEqual(editor.document[t.frame]?.box?.origin, CGPoint(x: 40, y: 60))
    },
    test("resting on a value worked out lights what it was worked out from, on the same tab, and leaving it lets go; one that is typed lights nothing and hides no light of the frame's") {
        let t = try Trip(), h = t.h, editor = t.editor
        defer { t.close() }
        @MainActor func rest(on point: CGPoint) {
            h.move(to: point)
            for _ in 0..<40 {
                h.wait(50)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
            }
        }
        let points = FormulaCell(t.frame, "points"), capacity = FormulaCell(t.frame, "capacity")
        // Selected alone, as the frame is after a click on it: its top side is under the tab.
        for selection in [[], [t.frame]] {
            editor.selectedShapeIDs = selection
            rest(on: try t.at("points", of: t.frame))
            expectEqual(editor.formulaLight?.marks[points], FormulaMark(.answer), "\(selection.count) selected")
            expect(editor.formulaLight?.marks[capacity] != nil, "what it read")
            rest(on: CGPoint(x: 600, y: 500))
            expectEqual(editor.formulaLight?.marks.count, 0, "let go")
        }
        editor.selectedShapeIDs = []
        rest(on: try t.at("owner", of: t.frame))
        expectEqual(editor.formulaLight?.marks.count, 0)
        expectEqual(editor.hoveredSpot, nil)
        expectEqual(editor.hoveredPart?.id, AnyHashable(FormulaCell(t.frame, "owner")), "the pointer is on it all the same: it is drawn so")
        expectEqual(editor.hovered, t.frame)
    },
    test("the keys go through every value of a frame and of a card, forward and back, and Return opens the one they are on") {
        let t = try Trip(), editor = t.editor
        defer { t.close() }
        t.window.makeFirstResponder(t.canvas)
        let driver = KeyDriver(t.window)
        @MainActor func walk(_ chord: Chord) -> [String] {
            var said: [String] = []
            repeat {
                driver.send(chord)
                guard let part = editor.focusedPart else { break }
                if part.id.base is FormulaCell, said.first != part.title { said.append(part.title) } else if said.first == part.title { break }
            } while said.count < 20
            return said
        }
        editor.selectedShapeIDs = [t.frame]
        expectEqual(walk(.optionTab), ["points, 24, worked out", "capacity, 22", "owner, Dana", "add value"], "as the tab reads, then where the next is added")
        driver.send(.return)
        expectEqual(t.opened.last, FormulaCell(t.frame, "points"))
        editor.selectedShapeIDs = [t.card]
        expectEqual(walk(.optionTab), ["lines, 28,649, worked out", "files, 133", "add value"], "as the foot reads")
        editor.selectedShapeIDs = []
        editor.selectedShapeIDs = [t.card]
        expectEqual(walk(.optionBackTab), ["add value", "files, 133", "lines, 28,649, worked out"], "and back")
    },
    test("an arrow's pill stays on its line, straight, curved or looped, and is a dot where the line is short; a drag from its value moves it along, and the arrow stays bound") {
        let t = try Trip(), h = t.h, editor = t.editor
        defer { t.close() }
        let a = t.add(StickyNote(frame: CGRect(x: 700, y: 400, width: 80, height: 80))), b = t.add(StickyNote(frame: CGRect(x: 1200, y: 400, width: 80, height: 80)))
        let near = t.add(StickyNote(frame: CGRect(x: 700, y: 530, width: 80, height: 80)))
        let arrows: [(name: String, arrow: Arrow, isDot: Bool)] = [
            ("straight", Arrow(start: bound(a), end: bound(b)), false), ("curved", Arrow(start: bound(a), end: bound(b), bend: 120), false),
            ("labelled", Arrow(start: bound(a), end: bound(b), bend: -120, text: "by train"), false),
            ("short", Arrow(start: bound(a), end: bound(near)), true),
            ("looped", Arrow(start: bound(near, at: CGPoint(x: 1, y: 0.2)), end: bound(near, at: CGPoint(x: 1, y: 0.8)), bend: -120), false),
            ("looped close", Arrow(start: bound(near, at: CGPoint(x: 1, y: 0.2)), end: bound(near, at: CGPoint(x: 1, y: 0.8)), bend: -40), true),
        ]
        for (name, arrow, isDot) in arrows {
            let id = t.add(arrow, ShapeID(), nil, ["hours": 4, "stops": 2])
            let pill = try require(editor.adornmentFrames(of: id).first, name)
            expectEqual(pill.label.mark == .dot, isDot, name)
            expectEqual(pill.parts.map(\.spoken), isDot ? ["hours, 4, 1 more"] : ["hours, 4", "1 more"], name)
            let label = try require(editor.shapeContext.geometry(of: id)?.label)
            for part in pill.parts { expect(pill.rect.contains(part.rect) && label.contains(pill.rect), "\(name): in the pill, on the label") }
            let value = CGPoint(x: pill.parts[0].rect.midX, y: pill.parts[0].rect.midY), before = t.opened.count
            h.wait(1_000)
            editor.selectedShapeIDs = []
            h.click(at: value)
            expectEqual(t.opened.count - before, isDot ? 0 : 1, "\(name): pressed")
            if isDot { expectEqual(editor.detailPanel?.chosenTab(for: Arrow.kind), .of(TypesTab.self), "a dot opens the panel's values") }
            // Let go of first: selected, an arrow as short as its dot has its own handles there.
            editor.selectedShapeIDs = []
            h.wait(1_000)
            h.press(at: value)
            h.drag(to: CGPoint(x: value.x + 60, y: value.y + 30))
            h.release()
            let now = try require(editor.document[id]?.typed(as: Arrow.self)?.props)
            expectEqual([now.start, now.end], [arrow.start, arrow.end], "\(name): still bound")
            if !isDot { expect(now.labelPosition > arrow.labelPosition, "\(name): along the line: \(now.labelPosition)") }
            expectEqual(now.bend, arrow.bend, name)
            editor.deleteShapes([id])
        }
    },
    test("a picture of the board (Quick Look, canvas capture, Copy as Image) says them as the canvas does, worked out as it is made; its smallest, as the canvas zoomed out, none") {
        let t = try Trip(), editor = t.editor
        defer { t.close() }
        let registry = editor.registry
        @MainActor func picture(_ file: CanvasFile, _ zoom: CGFloat) -> NSBitmapImageRep {
            var picture = BoardPicture(file: file, registry: registry)
            picture.zoom = zoom
            let size = picture.size(within: CGSize(width: 4_000, height: 4_000))
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            picture.draw(in: NSGraphicsContext(bitmapImageRep: rep)!.cgContext, size: size, appearance: NSAppearance(named: .aqua)!)
            return rep
        }
        let valued = editor.file
        editor.transact("Take Away") { transaction in
            for id in [t.frame, t.card] { transaction.update(id) { $0[FormulasProperty.self] = nil; $0[FieldValuesProperty.self] = nil } }
        }
        let bare = editor.file
        for (zoom, isSaid) in [(1.0, true), (0.2, false)] as [(CGFloat, Bool)] {
            let with = picture(valued, zoom), without = picture(bare, zoom)
            expectEqual(with.size, without.size)
            let whole = CGRect(origin: .zero, size: with.size)
            // The foot is the card's last 30, the picture's margin 32 at 100%: the card is the right of the board.
            let left = changedPixels(with, without, in: CGRect(x: 0, y: 0, width: (whole.width / 2).rounded(), height: whole.height))
            let right = changedPixels(with, without, in: CGRect(x: (whole.width / 2).rounded(), y: 0, width: (whole.width / 2).rounded(.down), height: whole.height))
            expect(isSaid ? left > 300 && right > 300 : left + right == 0, "at \(zoom): \(left) on the frame, \(right) on the card")
        }
    },
    test("Find finds what a frame, a card and an arrow say, typed or worked out, as they write it and as its digits, and marks it where it stands: on the tab, along the foot, in the pill, or on what counts the rest; a change of an answer is found with no commit to the shape") {
        let t = try Trip(), editor = t.editor
        defer { t.close() }
        let a = t.add(StickyNote(frame: CGRect(x: 100, y: 500, width: 80, height: 80))), b = t.add(StickyNote(frame: CGRect(x: 600, y: 500, width: 80, height: 80)))
        let arrow = t.add(Arrow(start: bound(a), end: bound(b)), ShapeID(), nil, ["hours": 417, "pilot": "Priya"])
        let find = try require(editor.find)
        find.open()
        /// The shapes found, and where the hit it lands on is marked.
        @MainActor func search(_ words: String) throws -> (shapes: [ShapeID], mark: CGRect?) {
            find.query = words
            t.settle()
            spinRunLoop(until: { t.h.scheduler.advance(by: .zero); return find.isSettled })
            return (find.results.map(\.id), find.currentHit.flatMap { find.rects(of: $0.hit, in: $0.shape).first })
        }
        @MainActor func isMarked(_ mark: CGRect?, _ rect: CGRect) -> Bool {
            mark.map { abs($0.minX - rect.minX) < 0.01 && abs($0.minY - rect.minY) < 0.01 && abs($0.width - rect.width) < 0.01 } ?? false
        }
        for (words, shape, key) in [("22", t.frame, "capacity"), ("24", t.frame, "points"), ("dana", t.frame, "owner"), ("133", t.card, "files"),
                                    ("28,649", t.card, "lines"), ("28649", t.card, "lines"), ("417", arrow, "hours")] {
            let found = try search(words)
            expectEqual(found.shapes, [shape], words)
            let place = try require(editor.formulaPlaces(of: try require(editor.document[shape])).first { $0.slot == key && $0.content == .value }, words)
            expect(isMarked(found.mark, place.rect), "\(words) is marked on \(key): \(String(describing: found.mark)) against \(place.rect)")
        }
        // The pill says the first of the arrow's values and counts the other.
        let pilot = try search("priya"), rest = try require(editor.adornmentFrames(of: arrow).flatMap(\.parts).first(where: \.isMore))
        expectEqual(pilot.shapes, [arrow])
        expect(isMarked(pilot.mark, rest.rect), "on `+1 ›`: \(String(describing: pilot.mark)) against \(rest.rect)")
        // What a frame works out moves with what it reads: the new answer is found, and the one before no more.
        editor.transact("Type") { $0.update(t.frame) { $0[FieldValuesProperty.self]?["capacity"] = 30 } }
        t.settle()
        expectEqual(try search("32").shapes, [t.frame])
        expectEqual(try search("24").shapes, [])
        // Zoomed out, where a tab says its title alone, the tab is tinted for a value of the frame's, and what the frame holds is not.
        let size = CGSize(width: 1600, height: 900)
        editor.camera = Camera(origin: CGPoint(x: -200, y: -200), zoom: editor.skeletonZoom * 0.9)
        expectEqual(try search("nothing of the sort").shapes, [])
        let before = renderBitmap(editor, size: size)
        expectEqual(try search("dana").shapes, [t.frame])
        let after = renderBitmap(editor, size: size)
        let tab = editor.camera.toView(try require(editor.titlePillRect(of: t.frame))), body = editor.camera.toView(CGRect(x: 40, y: 60, width: 500, height: 240))
        expect(changedPixels(before, after, in: tab) > 0, "the tab is tinted")
        expectEqual(changedPixels(before, after, in: CGRect(x: body.minX, y: tab.maxY + 6, width: body.width, height: body.maxY - tab.maxY - 12)), 0, "the frame is not")
        find.close()
    },
    test("from the closest zoom to the farthest a press lands on the value under it, the shape selected or not; drawn as skeletons they say none") {
        let t = try Trip(), h = t.h, editor = t.editor
        defer { t.close() }
        let a = t.add(StickyNote(frame: CGRect(x: 100, y: 500, width: 80, height: 80))), b = t.add(StickyNote(frame: CGRect(x: 600, y: 500, width: 80, height: 80)))
        let arrow = t.add(Arrow(start: bound(a), end: bound(b)), ShapeID(), nil, ["hours": 4])
        let skeletons = editor.skeletonZoom
        for zoom in [0.01, skeletons * 0.9, skeletons * 1.1, 0.5, 0.75, 1, 1.5, 3, 8] as [CGFloat] {
            for (id, key) in [(t.frame, "points"), (t.frame, "capacity"), (arrow, "hours")] {
                let box = try require(editor.shapeContext.geometry(of: id)).bounds
                // The shape's top left corner near the view's, then the value in the middle of it.
                editor.camera = Camera(origin: CGPoint(x: box.minX - 40 / zoom, y: box.minY - 60 / zoom), zoom: zoom)
                let parts = editor.adornmentFrames(of: id).flatMap(\.parts)
                guard zoom > skeletons else {
                    expect(parts.isEmpty, "at \(zoom)")
                    continue
                }
                guard let part = parts.first(where: { $0.id == AdornmentPartID(FormulaCell(id, key)) }) else {
                    expect(parts.contains(where: \.isMore), "\(key) at \(zoom): counted in the rest, where the tab has no room for it")
                    continue
                }
                editor.camera = Camera(origin: CGPoint(x: part.rect.midX - 800 / zoom, y: part.rect.midY - 450 / zoom), zoom: zoom)
                for selected in [false, true] {
                    editor.selectedShapeIDs = selected ? [id] : []
                    h.wait(1_000)
                    let before = t.opened.count
                    // Where a handle of the selected shape is drawn on the value, the handle has the press: beside it, then.
                    let middle = CGPoint(x: 800, y: 450)
                    h.click(at: editor.handle(atViewPoint: middle) == nil ? middle : CGPoint(x: middle.x + 8, y: middle.y))
                    expectEqual(t.opened.dropFirst(before).map { $0 }, [FormulaCell(id, key)], "\(key) at \(zoom), \(selected ? "selected" : "not selected")")
                }
            }
        }
    },
])
