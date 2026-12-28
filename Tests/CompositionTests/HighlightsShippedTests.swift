import AppKit
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import CoreGraphics
import Engineering
import Find
import Foundation
import Geometry
import Highlights
import LanguageModels
import Queries
import Selection
import ShippedTesting
import Subboards
import TestKit
import Titles
import Topology

// `canvas highlight` on what ships: every kind of shape, every row of those that have some and the words they show can be pointed out, by
// what they are called, and each is marked where it is; and the way to one out of the view, with real keys.

/// Whether a picture of the view has the marker's yellow anywhere in `rect`: the most of it at one pixel, 0 to 255 (how much more red and
/// green there is than blue), less what `before` has there.
@MainActor private func yellow(_ now: NSBitmapImageRep, _ before: NSBitmapImageRep, in rect: CGRect) -> Int {
    func yellow(_ rep: NSBitmapImageRep, _ point: CGPoint) -> Int {
        let color = pixel(rep, at: point, scale: 1)
        return min(color[0], color[1]) - color[2]
    }
    var most = 0
    for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
        for x in stride(from: rect.minX, to: rect.maxX, by: 1) where CGRect(x: 0, y: 0, width: before.pixelsWide, height: before.pixelsHigh).contains(CGPoint(x: x, y: y)) {
            most = max(most, yellow(now, CGPoint(x: x, y: y)) - yellow(before, CGPoint(x: x, y: y)))
        }
    }
    return most
}

/// Where in `rect` one picture is another color than the other, by more than `least` levels.
@MainActor private func changes(_ now: NSBitmapImageRep, _ before: NSBitmapImageRep, in rect: CGRect, over least: Int) -> [CGPoint] {
    differingPixelPositions(now, before).map { CGPoint(x: $0.x, y: $0.y) }.filter { point in
        rect.contains(point) && zip(pixel(now, at: point, scale: 1), pixel(before, at: point, scale: 1)).contains { abs($0 - $1) > least }
    }
}

/// Whether a picture shows a shape (at `box`) marked in a style: the marker's ink on it, or it is up, and the pointer by it.
@MainActor private func isMarked(_ style: HighlightStyle, _ now: NSBitmapImageRep, _ before: NSBitmapImageRep, _ box: CGRect) -> Bool {
    style == .marker ? yellow(now, before, in: box.insetBy(dx: -30, dy: -60)) > 60
        : changes(now, before, in: box.insetBy(dx: -10, dy: -10), over: 8).count > 60 && (style == .lift || yellow(now, before, in: box.insetBy(dx: -60, dy: -60)) > 60)
}

/// Whether it shows a row of the shape, or words on it (at `parts`), marked: the ink over them; or, of what is up, only they are as they are in
/// `whole`, the picture with all of it meant, and the rest of it is quiet, and the pointer is level with them.
@MainActor private func isMarked(_ style: HighlightStyle, _ now: NSBitmapImageRep, _ before: NSBitmapImageRep, _ box: CGRect, _ parts: [CGRect], whole: NSBitmapImageRep) -> Bool {
    let part = parts.reduce(CGRect.null) { $0.union($1) }
    guard style != .marker else { return yellow(now, before, in: part.insetBy(dx: -10, dy: -4)) > 60 }
    // It is bigger as it is up, about its middle, and a little up the view: by 8 at each end, or by an arrow's end where it has arrows.
    let changed = changes(now, whole, in: box, over: 4)
    let isMeant = [CGFloat(8), 12.5].contains { out in
        let k = 1 + 2 * out / max(box.width, box.height)
        let raised = parts.map { CGRect(x: box.midX + ($0.minX - box.midX) * k, y: box.midY + ($0.minY - box.midY) * k - 2, width: $0.width * k, height: $0.height * k) }
        let rest = changed.filter { point in !raised.contains { $0.insetBy(dx: -6, dy: -4).contains(point) } }
        return changed.allSatisfy { point in !raised.contains { $0.insetBy(dx: 1, dy: 1).contains(point) } }
            && (rest.count > 40 || raised.contains { $0.insetBy(dx: -6, dy: -4).contains(box) })
    }
    guard isMeant else { return false }
    return style == .lift || yellow(now, before, in: CGRect(x: box.minX, y: part.minY, width: box.width, height: part.height).insetBy(dx: -60, dy: -40)) > 60
}

@MainActor let highlightsShippedTests = Suite("canvas highlight, as shipped", [
    test("every kind of shape, every row of one and the words it shows can be named and is marked where it is, whatever the style; the picture is as it was once it has gone") {
        let b = try CensusBoard(), editor = b.editor
        defer { b.close() }
        let highlights = try require(editor.highlights), size = CGSize(width: 1200, height: 800)
        editor.viewportDidResize(to: size)
        editor.setOnScreen(true)
        // Only the pictures below are looked at. The board's window is never shown, so it is drawn on the CPU, all 2400 × 1600 of it: most of a
        // second a frame, and one or two frames each time the run loop turns for an answer, which on a busy machine took longer than one may.
        b.m.canvas.isHidden = true
        @MainActor func play(_ ms: Int) { b.m.h.scheduler.advance(by: .milliseconds(ms)) }
        @MainActor func highlight(_ what: String, _ style: HighlightStyle) throws {
            _ = try awaitResult { try await editor.registry.hostCommands.run("highlight", ["what": .array([.string(what)]), "style": .string(style.rawValue)], editor) }
        }
        var rows = 0, said = 0, names = 0
        for style in HighlightStyle.allCases {
            for record in editor.document.shapes {
                let id = record.id, geometry = try require(editor.shapeContext.geometry(of: id)), named = "\(b.name(id)), \(style.rawValue)"
                guard !geometry.isHidden else { continue }
                // The view first where it will be, for the picture without it.
                try highlight("#\(id)", style)
                play(4000)
                expectEqual(highlights.current?.targets, [HighlightTarget(id)], named)
                let during = renderBitmap(editor, size: size)
                highlights.dismiss()
                play(1000)
                let before = renderBitmap(editor, size: size), box = editor.camera.toView(geometry.bounds)
                expect(isMarked(style, during, before, box), "\(named): no mark")
                expect(box.intersects(CGRect(origin: .zero, size: size)), "\(named) is out of the view")
                for part in editor.registry.parts(of: record) ?? [] where geometry.parts.frame(part.id)?.isShown == true {
                    try highlight("#\(id).\"\(part.name.replacingOccurrences(of: "\"", with: "\\\""))\"", style)
                    expectEqual(highlights.current?.targets.first?.shape, id, "\(named): \(part.name)")
                    guard case .row? = highlights.current?.targets.first?.part else {
                        expect(false, "\(named): \(part.name) isn't a row")
                        continue
                    }
                    play(4000)
                    let row = editor.camera.toView(try require(geometry.parts.frame(part.id)).whole)
                    expect(isMarked(style, renderBitmap(editor, size: size), before, box, [row], whole: during), "\(named): no mark on \(part.name)")
                    rows += 1
                    highlights.dismiss()
                    play(1000)
                }
                for text in editor.texts(near: "the", on: id, limit: 1) {
                    let words = text.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ")
                    guard let found = editor.findWords(words, on: id), !editor.rects(of: found).isEmpty else { continue }
                    highlights.show(Highlight([HighlightTarget(id, .words(found))], style: style))
                    play(4000)
                    let at = editor.rects(of: found).map { editor.camera.toView($0) }, now = renderBitmap(editor, size: size)
                    // Words of its name over it are the whole of it, but to the marker, which goes over them.
                    let isName = editor.titleRect(of: id).map { name in at.allSatisfy { editor.camera.toView(name).contains(CGPoint(x: $0.midX, y: $0.midY)) } } ?? false
                    names += isName ? 1 : 0
                    if style == .lift {
                        let up = box.insetBy(dx: -16, dy: -16), others = changes(now, during, in: CGRect(origin: .zero, size: size), over: 2).filter { isName || !up.contains($0) }
                        expect(others.isEmpty, "\(named), \(words): \(others.count) off it, from \(others.first ?? .zero)")
                    }
                    if isName, style != .marker { expect(isMarked(style, now, before, box), "\(named): no mark for its name") }
                    else { expect(isMarked(style, now, before, box, at, whole: during), "\(named): no mark on \(words)") }
                    said += 1
                    highlights.dismiss()
                    play(1000)
                }
            }
        }
        expect(rows > 8 * HighlightStyle.allCases.count, "\(rows) rows")
        expect(said > 6 * HighlightStyle.allCases.count, "\(said) words")
        expect(names >= 3 * HighlightStyle.allCases.count, "\(names) of a name")
    },
    test("what is said of a card lies over no other card and no name, in a column of them with little room between, whatever the style, close and far out") {
        let pasteboard = NSPasteboard.withUniqueName(), scheduler = ManualScheduler(), size = CGSize(width: 1000, height: 700)
        defer { pasteboard.releaseGlobally() }
        for (zoom, gap) in [(1, 38), (0.33, 190)] as [(CGFloat, CGFloat)] {
            let tables = (0..<5).map { index in
                var table = ShapeRecord(DatabaseTable(frame: CGRect(x: 300 / zoom, y: 60 / zoom + CGFloat(index) * (92 + gap), width: 260, height: 92),
                                                      columns: ["id", "email", "placed_at"].map { Column(name: $0, type: "text") }))
                table[TitleProperty.self] = "orders_\(index)"
                return AnyShapeRecord(table)
            }
            let editor = ShippedPlugins.makeEditor(document: CanvasDocument(shapes: tables), scheduler: scheduler, pasteboard: pasteboard, model: ScriptedLanguageModel())
            editor.viewportDidResize(to: size)
            editor.setOnScreen(true)
            editor.camera = Camera(origin: .zero, zoom: zoom)
            scheduler.advance(by: .milliseconds(1000))
            let highlights = try require(editor.highlights), others = tables.enumerated().filter { $0.offset != 2 }.map(\.element.id)
            for style in HighlightStyle.allCases {
                @MainActor func picture(_ words: String?) -> NSBitmapImageRep {
                    highlights.show(Highlight([HighlightTarget(tables[2].id)], style: style, words: words))
                    scheduler.advance(by: .milliseconds(3000))
                    defer {
                        highlights.dismiss()
                        scheduler.advance(by: .milliseconds(1000))
                    }
                    return renderBitmap(editor, size: size)
                }
                // What the words alone draw: the pill, which is as dark as nothing else there turns.
                let quiet = picture(nil), said = picture("Every order, one row each")
                let pill = changes(said, quiet, in: CGRect(origin: .zero, size: size), over: 90).reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: CGSize(width: 1, height: 1))) }
                expect(pill.width > 100 && pill.height > 15, "\(style), \(zoom): \(pill)")
                for other in others {
                    let card = editor.camera.toView(try require(editor.document[other]?.box)), name = editor.camera.toView(try require(editor.titleRect(of: other)))
                    expect(!pill.intersects(card), "\(style), \(zoom): \(pill) over the card at \(card)")
                    expect(!pill.intersects(name), "\(style), \(zoom): \(pill) over the name at \(name)")
                }
            }
        }
    },
    test("what leads to a table in a file of six boards: the answer has all that a query for it finds but the pills on the way, the nearest first with the rows they come from; each board with some is led to, and marks the reference by it") {
        let size = CGSize(width: 1200, height: 800)
        try GalleryStage.with(dark: false, size: size) { stage in
            try stage.drawCompany()
            let editor = stage.editor, highlights = try require(editor.highlights)
            let answer = try awaitResult { try await editor.registry.hostCommands.run("highlight", ["what": ["payments"], "upstream": "all"], editor) }
            expectEqual(answer["highlighted"]?.arrayValue?.map { $0["kind"] }, ["table"], "not the board called Payments")
            let upstream = try require(answer["upstream"]), nearest = try require(upstream["nearest"]?.arrayValue)
            expectEqual(upstream["count"], 7)
            expectEqual(upstream["elsewhere"], 6)
            expectEqual(answer["notes"], ["6 of what is lit are on other boards: labels at the view's edge lead there"])
            expectEqual(nearest.map { reached in
                ([reached["title"]?.stringValue, reached["steps"]?.intValue.map(String.init)] + (reached["rows"]?.arrayValue ?? []).map(\.stringValue)).compactMap { $0 }.joined(separator: " ")
            }, ["refunds 1", "PaymentsService 1 charge", "StripeHooks 1 settled", "DailySales 1 run", "Checkout 2 pay", "Returns 2 receive", "RefundDesk 2 approve"])
            let asked = try awaitResult { try await require(editor.queries).run(QueryRequest(#":upstream-of("payments"):not(reference)"#)) }
            expectEqual(asked.rows.map { $0.title ?? $0.kind.rawValue }.sorted(), nearest.compactMap { $0["title"]?.stringValue }.sorted(), "what a query for it finds, but for the pills on the way")

            stage.settleLights()
            expectEqual(highlights.labels.map(\.name), ["PaymentsService + 2 · Payments", "DailySales · Reports", "Returns · Fulfilment", "RefundDesk · Support"])
            highlights.go()
            stage.settleLights()
            let table = try require(highlights.current?.targets.first?.shape), service = try stage.shape("PaymentsService"), hooks = try stage.shape("StripeHooks")
            expectEqual(editor.board, editor.file.board(containing: service))
            let boxes = try (try require(editor.topology)).standIns(for: table).filter { editor.document[$0] != nil }.map { editor.camera.toView(try require(editor.shapeContext.geometry(of: $0)).bounds) }
            let during = renderBitmap(editor, size: size)
            highlights.dismiss()
            stage.scheduler.advance(by: .milliseconds(1000))
            let before = renderBitmap(editor, size: size)
            @MainActor func isBy(_ box: CGRect, _ shape: ShapeID) throws -> Bool { abs(box.midY - editor.camera.toView(try require(editor.document[shape]?.box)).midY) < 60 }
            expectEqual(boxes.count, 2)
            for box in boxes { expectEqual(isMarked(.marker, during, before, box), try isBy(box, service) && !isBy(box, hooks)) }
        }
    },
    test("typing in a note, the view stays; ⇧H once they are done goes to it, and it is a letter in the note; Escape takes it down") {
        let w = try NestedWindow()
        defer { w.board.close() }
        let (first, _) = w.nest.notes(on: 1), highlights = try require(w.editor.highlights)
        w.editor.setOnScreen(true)
        // An unshown window never has the keys, so it says who would be typed in.
        w.editor.typing = { [window = w.window] in window.firstResponder is NSTextView }
        let menus = BoardMenus.make(appName: "Infinite Canvas", registry: w.editor.registry)
        let item = try require(menus.main.item(withTitle: "Go")?.submenu?.item(withTitle: "Go to Highlight"))
        w.window.makeFirstResponder(w.canvas)
        let keys = try w.goKeys(), far = w.editor.add(StickyNoteAt.far)
        expect(!w.controller.validateMenuItem(item))
        expect(w.editor.beginEditing(first))
        w.window.spin { w.window.firstResponder is NSTextView }
        let camera = w.editor.cameraTarget
        expectEqual(highlights.show(Highlight([HighlightTarget(far)])), .labelled)
        keys.send(Chord("H"))
        expectEqual(w.editor.cameraTarget, camera, "an H in a note is a letter")
        expect(!w.controller.validateMenuItem(item))
        w.editor.endEditing()
        w.window.makeFirstResponder(w.canvas)
        highlights.show(Highlight([HighlightTarget(far)]))
        w.editor.camera = camera
        w.window.spin { highlights.canGo }
        expect(w.controller.validateMenuItem(item))
        keys.send(Chord("H"))
        expect(w.editor.cameraTarget != camera)
        w.window.spin { w.editor.camera == w.editor.cameraTarget }
        expect(w.editor.clearView.rect.contains(w.editor.camera.toView(try require(w.editor.document[far]?.box))))
        keys.send(Chord(.escape))
        expectEqual(highlights.current, nil)
    },
])

/// A note far from everything.
private enum StickyNoteAt {
    static var far: Subboard { Subboard(frame: CGRect(x: 9000, y: 9000, width: 240, height: 160)) }
}
