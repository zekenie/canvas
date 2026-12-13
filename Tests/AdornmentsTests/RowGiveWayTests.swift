import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Selection
import TestKit

// A container's tab gives way to the rows of the shapes in it, at every zoom: up off the edge (left, turned), its bottom a spacing above
// the highest row it meets; the row is never moved, and where none is met it stays on its edge. A shape zoomed out gives the row it keeps
// there (`RowZoomedOut`). Toy kinds only (CanvasTesting's corrals and boxes), so the point knows no real one.

/// A plugin that gives every box in a container (kind "box") a row at `rect` of it zoomed out; nil for `nil`.
@MainActor private func rows(nil omits: Bool = false, _ rect: @escaping @MainActor (CGRect) -> CGRect) -> Contributor {
    Contributor(id: "box-rows") { r in
        r.forShapes(adopting: ShapeCapability("that box-rows picks", { $0.kind == Box.kind })) {
            $0.rowZoomedOut { shape, _ in
                guard !omits, let box = shape.box else { return nil }
                return RowZoomedOut(rect: rect(box))
            }
        }
    }
}

/// A caption on every box: a row of its own in full.
@MainActor private let captioned = everyShape(Caption.self, id: "captions", where: { $0.kind == Box.kind }) { _ in AdornmentLabel("Name") }

@MainActor private func scene(_ more: [Contributor], corral frame: CGRect, label: String = "Lobby", saying values: AdornmentValues? = nil,
                              zoom: CGFloat = 0.1) throws -> (h: EditorHarness, corral: ShapeID) {
    let tab = values.map { AdornmentLabel(label).following($0) } ?? AdornmentLabel(label)
    let h = try adornedHarness([CorralsPlugin(), everyShape(Banner.self, where: { $0.kind == Corral.kind }) { _ in tab }] + more)
    h.editor.viewportDidResize(to: CGSize(width: 400, height: 300))
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return (h, h.add(Corral(frame)))
}

@MainActor private func tab(_ h: EditorHarness, _ id: ShapeID) throws -> CGRect {
    _ = render(h)
    return try require(h.editor.adornmentFrames(of: id).first { $0.adornment == .of(Banner.self) }?.rect, "a tab")
}

@MainActor private func caption(_ h: EditorHarness, _ id: ShapeID) throws -> CGRect {
    _ = render(h)
    return try require(h.editor.adornmentFrames(of: id).first { $0.adornment == .of(Caption.self) }?.rect, "a caption")
}

/// Three values a tab says after its text.
private let threeValues = AdornmentValues(["points", "capacity", "velocity"].enumerated().map { index, name in
    AdornmentPart(AdornmentPartID(index), words: [.init(name, ink: .name), .init("24", ink: .value, gap: 5)], spoken: name)
}, more: AdornmentPartID("more"))

@MainActor private func tabFrame(_ h: EditorHarness, _ id: ShapeID) throws -> AdornmentFrame {
    try require(h.editor.adornmentFrames(of: id).first { $0.adornment == .of(Banner.self) }, "a tab")
}

/// Whether two rects are closer than `gap`.
private func meet(_ a: CGRect, _ b: CGRect, within gap: CGFloat = 0) -> Bool { a.insetBy(dx: -gap, dy: -gap).intersects(b) }

@MainActor let rowGiveWayTests = Suite("A tab giving way to the rows of what it holds", [
    test("zoomed out, a row kept there lifts the tab up off its edge, its bottom a spacing above the row; at full zoom the tab stays") {
        let (h, corral) = try scene([rows { $0 }], corral: CGRect(x: 100, y: 100, width: 800, height: 500))
        let box = h.add(Box(CGRect(x: 132, y: 132, width: 260, height: 60)))
        h.editor.put([box], in: corral)
        let lifted = try tab(h, corral)
        expect(lifted.maxY <= 132 - AdornmentLayout.spacing / 0.1 + 0.5, "clear of the row: \(lifted)")
        expect(lifted.maxY < 100, "off the edge: \(lifted)")
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        let full = try tab(h, corral)
        expect(full.minY < 100 && full.maxY > 100, "on the edge at 100%: \(full)")
    },
    test("a row far from the tab, or from the container's top-left corner, leaves it on its edge") {
        let (h, corral) = try scene([rows { $0 }], corral: CGRect(x: 100, y: 100, width: 800, height: 500))
        h.editor.put([h.add(Box(CGRect(x: 600, y: 400, width: 100, height: 60)))], in: corral)
        let kept = try tab(h, corral)
        expect(kept.minY < 100 && kept.maxY > 100, "on its edge: \(kept)")
    },
    test("a kind whose row is nil leaves the tab alone") {
        let (h, corral) = try scene([rows(nil: true) { $0 }], corral: CGRect(x: 100, y: 100, width: 800, height: 500))
        h.editor.put([h.add(Box(CGRect(x: 132, y: 132, width: 260, height: 60)))], in: corral)
        let kept = try tab(h, corral)
        expect(kept.minY < 100 && kept.maxY > 100, "on its edge: \(kept)")
    },
    test("in full, each row stays over its own shape and the tab rises clear of both, at every zoom it would meet them; at 100% it is on its edge") {
        let (h, corral) = try scene([captioned], corral: CGRect(x: 100, y: 100, width: 940, height: 240), zoom: 1)
        let one = h.add(Box(CGRect(x: 140, y: 140, width: 260, height: 120)))
        let two = h.add(Box(CGRect(x: 440, y: 140, width: 260, height: 120)))
        h.editor.put([one, two], in: corral)
        let flat = try tab(h, corral)
        expect(flat.minY < 100 && flat.maxY > 100, "on the edge at 100%: \(flat)")
        for zoom in [0.6, 0.45, 0.36] as [CGFloat] {
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            let a = try caption(h, one), b = try caption(h, two), banner = try tab(h, corral)
            expectEqual(a.minX, 140, "the first row starts at its shape's edge at \(zoom)")
            expectEqual(b.minX, 440, "the second row starts at its shape's edge at \(zoom)")
            expect(!meet(banner, a, within: AdornmentLayout.spacing / zoom - 0.01) && !meet(banner, b, within: AdornmentLayout.spacing / zoom - 0.01), "the tab clear of both at \(zoom): \(banner)")
            expect(banner.maxY <= min(a.minY, b.minY) - AdornmentLayout.spacing / zoom + 0.01, "its bottom a spacing above the rows at \(zoom): \(banner)")
        }
    },
    test("what a tab says after its text rises with it and moves it nowhere, at every zoom: all of it where there is room, less before another shape") {
        for zoom in [0.7, 0.6, 0.45, 0.36] as [CGFloat] {
            @MainActor func board(_ values: AdornmentValues?) throws -> (h: EditorHarness, corral: ShapeID) {
                let (h, corral) = try scene([captioned], corral: CGRect(x: 100, y: 200, width: 1200, height: 240), saying: values, zoom: zoom)
                h.editor.put([h.add(Box(CGRect(x: 110, y: 220, width: 260, height: 120)))], in: corral)
                return (h, corral)
            }
            let (bareBoard, bareCorral) = try board(nil), (h, corral) = try board(threeValues)
            let bare = try tabFrame(bareBoard, bareCorral).rect, valued = try tabFrame(h, corral)
            expect(bare.maxY < 200, "it rose at \(zoom): \(bare)")
            expectEqual(valued.textRect, bare, "its text where it would be at \(zoom)")
            expectEqual(valued.parts.map(\.id), threeValues.parts.map(\.id), "all of them at \(zoom)")
            // A shape in no container, where the last of them is.
            let last = try require(valued.parts.last).rect
            let other = h.add(Box(CGRect(x: last.minX, y: last.minY, width: 300, height: last.height)))
            let less = try tabFrame(h, corral)
            expectEqual(less.textRect, bare, "its text as it was at \(zoom)")
            expect(less.parts.last?.isMore == true && less.parts.count < 4, "some, and the rest, at \(zoom): \(less.parts.map(\.spoken))")
            expect(less.rect.maxX <= last.minX - AdornmentLayout.spacing / zoom + 0.01, "clear of it at \(zoom): \(less.rect)")
            h.editor.transact { $0.delete([other]) }
            expectEqual(try tabFrame(h, corral).parts.count, 3, "all again at \(zoom)")
        }
    },
    test("on its edge, what a tab says after its text ends before the row of a shape it holds, which the text doesn't meet") {
        let (h, corral) = try scene([captioned], corral: CGRect(x: 100, y: 100, width: 800, height: 240), saying: threeValues, zoom: 1)
        let free = try tabFrame(h, corral)
        expectEqual(free.parts.count, 3)
        let box = h.add(Box(CGRect(x: free.parts[1].rect.midX, y: 122, width: 260, height: 120)))
        h.editor.put([box], in: corral)
        let kept = try tabFrame(h, corral), row = try caption(h, box)
        expect(row.minY < free.rect.maxY && row.minX < free.rect.maxX, "the row is in its way: \(row) \(free.rect)")
        expectEqual(kept.textRect, free.textRect, "on its edge, where it was")
        expectEqual(kept.parts.map(\.isMore), [false, true], "the first, and the rest")
        expect(kept.rect.maxX <= row.minX - AdornmentLayout.spacing + 0.01, "clear of the row: \(kept.rect) \(row)")
    },
    test("rows at different heights: the tab goes above the highest, and meets none") {
        let (h, corral) = try scene([captioned], corral: CGRect(x: 100, y: 100, width: 940, height: 400), zoom: 0.6)
        let low = h.add(Box(CGRect(x: 190, y: 150, width: 260, height: 100)))
        let high = h.add(Box(CGRect(x: 150, y: 110, width: 260, height: 100)))
        h.editor.put([low, high], in: corral)
        let banner = try tab(h, corral)
        for id in [low, high] {
            let row = try caption(h, id)
            expect(!meet(banner, row), "the tab clear of \(row): \(banner)")
        }
        let top = try caption(h, high).minY
        expect(banner.maxY <= top, "above the higher row: \(banner) over \(top)")
    },
    test("a tab inside a container lifts, and the container's tab rises above it") {
        let (h, outer) = try scene([captioned], corral: CGRect(x: 100, y: 100, width: 940, height: 500), zoom: 0.6)
        let inner = h.add(Corral(CGRect(x: 140, y: 140, width: 500, height: 300)))
        h.editor.put([inner], in: outer)
        let box = h.add(Box(CGRect(x: 160, y: 180, width: 200, height: 100)))
        h.editor.put([box], in: inner)
        let outerTab = try tab(h, outer), innerTab = try tab(h, inner), row = try caption(h, box)
        expect(innerTab.maxY < row.minY, "the inner tab clear of its box's row: \(innerTab)")
        expect(!meet(outerTab, innerTab), "the outer tab clear of the inner: \(outerTab) and \(innerTab)")
        expect(outerTab.maxY <= innerTab.minY, "above it")
    },
    test("a tab risen onto the edge of the container around it never stands there alone: that one's, slid along by the one around it, rises over it from its start") {
        let h = try adornedHarness([CorralsPlugin(), captioned, everyShape(Banner.self, where: { $0.kind == Corral.kind }) {
            AdornmentLabel($0.box?.width == 940 ? "The outermost of them all" : "Lobby")
        }])
        h.editor.viewportDidResize(to: CGSize(width: 400, height: 300))
        h.editor.camera = Camera(origin: .zero, zoom: 0.45)
        let outer = h.add(Corral(CGRect(x: 100, y: 200, width: 940, height: 700)))
        let middle = h.add(Corral(CGRect(x: 140, y: 240, width: 700, height: 500)))
        h.editor.put([middle], in: outer)
        let inner = h.add(Corral(CGRect(x: 180, y: 280, width: 500, height: 300)))
        h.editor.put([inner], in: middle)
        let slid = try tab(h, middle)
        let box = h.add(Box(CGRect(x: 220, y: 320, width: 200, height: 100)))
        h.editor.put([box], in: inner)
        for zoom in [0.45, 0.36] as [CGFloat] {
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            let tabs = try [outer, middle, inner].map { try tab(h, $0) }, row = try caption(h, box)
            for (tab, x) in zip(tabs, [100, 140, 180] as [CGFloat]) {
                expect(abs(tab.minX - x - AdornmentLayout.tabInset / zoom) < 0.01, "at its start at \(zoom): \(tab)")
            }
            expect(tabs[0].maxY < tabs[1].minY && tabs[1].maxY < tabs[2].minY && tabs[2].maxY < row.minY, "one over the next at \(zoom): \(tabs) over \(row)")
        }
        expect(slid.minX > 140 + 2 * AdornmentLayout.tabInset / 0.45, "with nothing risen, the middle one is slid along its edge: \(slid)")
    },
    test("a press on a risen tab is on its container, at every zoom, as far off the edge as it rose") {
        let (h, outer) = try scene([captioned, rows { $0 }], corral: CGRect(x: 100, y: 400, width: 1940, height: 1500), zoom: 0.6)
        let inner = h.add(Corral(CGRect(x: 140, y: 440, width: 1500, height: 1000)))
        h.editor.put([inner], in: outer)
        h.editor.put([h.add(Box(CGRect(x: 180, y: 480, width: 400, height: 100)))], in: inner)
        for zoom in [0.6, 0.36, 0.3, 0.15] as [CGFloat] {
            h.editor.camera = Camera(origin: .zero, zoom: zoom)
            for id in [outer, inner] {
                let tab = try tab(h, id)
                expectEqual(h.editor.selectableShape(at: CGPoint(x: tab.midX, y: tab.midY)), id, "at \(zoom): \(tab)")
            }
        }
    },
    test("a risen tab gives way to a shape in no container that comes where it rose, the view unchanged") {
        let (h, corral) = try scene([captioned], corral: CGRect(x: 300, y: 300, width: 500, height: 300), zoom: 0.45)
        h.editor.put([h.add(Box(CGRect(x: 340, y: 340, width: 200, height: 100)))], in: corral)
        let note = h.add(Box(CGRect(x: 600, y: 50, width: 200, height: 100)))
        let up = try tab(h, corral)
        expect(up.maxY < 300, "risen: \(up)")
        h.editor.transact("Move") { $0.update(note) { $0.box = CGRect(x: 300, y: 180, width: 200, height: 100) } }
        let left = try tab(h, corral)
        expect(left.maxX <= 300, "left of the edge: \(left)")
        h.editor.undo()
        expectEqual(try tab(h, corral), up)
    },
    test("deleting, cutting out, or moving off the row the tab made way for places it on its edge again, the view unchanged (review U13-C1)") {
        let (h, corral) = try scene([rows { $0 }], corral: CGRect(x: 100, y: 100, width: 800, height: 500))
        let box = h.add(Box(CGRect(x: 132, y: 132, width: 260, height: 60)))
        h.editor.put([box], in: corral)
        expect(try tab(h, corral).maxY < 100, "lifted")
        h.editor.transact("Delete") { $0.delete([box]) }
        let back = try tab(h, corral)
        expect(back.minY < 100 && back.maxY > 100, "deleted: back on its edge: \(back)")
        h.editor.undo()
        expect(try tab(h, corral).maxY < 100, "undone: lifted again")
        h.editor.transact("Move") { $0.update(box) { $0.box = CGRect(x: 600, y: 400, width: 100, height: 60) } }
        expect(try tab(h, corral).maxY > 100, "moved away: back on its edge")
    },
    test("in full, a shape moved in, or out, or away, places the tab again") {
        let (h, corral) = try scene([captioned], corral: CGRect(x: 100, y: 100, width: 940, height: 400), zoom: 0.6)
        let box = h.add(Box(CGRect(x: 140, y: 140, width: 260, height: 100)))
        expect(try tab(h, corral).maxY > 100, "nothing in it: on its edge")
        h.editor.put([box], in: corral)
        expect(try tab(h, corral).maxY < 100, "moved in: lifted")
        h.editor.transact("Move") { $0.update(box) { $0.box = CGRect(x: 140, y: 300, width: 260, height: 100) } }
        expect(try tab(h, corral).maxY > 100, "moved away: on its edge")
    },
    test("a tall narrow container's turned tab gives way left of the row, and stays where the row is past its end") {
        let (h, corral) = try scene([rows { $0 }], corral: CGRect(x: 100, y: 100, width: 400, height: 2000), label: "Lobby hall")
        let box = h.add(Box(CGRect(x: 150, y: 250, width: 240, height: 60)))
        h.editor.put([box], in: corral)
        let turned = try tab(h, corral)
        expect(turned.height > turned.width, "turned: \(turned)")
        expect(turned.maxX <= 150 - AdornmentLayout.spacing / 0.1 + 0.5, "left of the row, a spacing clear: \(turned)")
        // With the row a long way down the edge, past the tab's end: on its edge.
        h.editor.transact { $0.update(box) { $0.box = CGRect(x: 150, y: 1500, width: 240, height: 60) } }
        let kept = try tab(h, corral)
        expect(kept.minX < 100 && kept.maxX > 100, "on its edge: \(kept)")
    },
    test("a tab lifted over another shape goes left of its container's edge instead, and stays lifted where both are taken (review U13-E3)") {
        let (h, corral) = try scene([rows { $0 }], corral: CGRect(x: 100, y: 300, width: 800, height: 500))
        let box = h.add(Box(CGRect(x: 132, y: 332, width: 260, height: 60)))
        h.editor.put([box], in: corral)
        // A shape above the container where the lifted tab lands, and the edge of the corral free to its left.
        let above = h.add(Box(CGRect(x: 100, y: 60, width: 500, height: 200)))
        let moved = try tab(h, corral)
        expect(moved.maxX <= 100 + 0.5, "left of the container's edge: \(moved)")
        let box2 = h.editor.document[above]!.box!
        expect(!moved.intersects(box2), "clear of the shape above: \(moved) and \(box2)")
    },
])
