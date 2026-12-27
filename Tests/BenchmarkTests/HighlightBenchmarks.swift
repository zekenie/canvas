import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Geometry
import Highlights
import Neighbors
import StickyNotes
import TestKit
import Titles

// What pointing something out costs (`canvas highlight`), in each style, on the generated boards: what it adds to a frame while it is being
// drawn, once it is still and as the view pans, with a few shapes in view and with the whole board; and what the main actor spends on the
// command, from the name to the view on its way. The thread's CPU time. `./build.sh bench` holds them; `./test.sh` runs them small, in debug,
// and only reports.

extension Budget {
    /// What a highlight adds to a frame with a few shapes in view, moving or still.
    static let highlightFrame = 3.0
    /// The same with the board zoomed out to 10%, where its words have hundreds of shapes to find a place among, and twenty shapes pointed at.
    static let highlightFrameFar = 6.0
    /// What the view on its way somewhere far adds to a frame at two pixels a point: the picture of the view left, sliding away over the board.
    static let highlightTravel = 6.0
    /// The command, on the main actor: finding what is named among every title of the file, and the view set on its way. In proportion to
    /// the file, once a command: some 6 ms at 10,000 shapes.
    static let highlightCommand = 12.0
    /// The command for a shape named by its id, with all that it leads to asked for and answered: half the file, and an arrow to each. The
    /// engine walks it off the main actor, some 26 ms at 10,000 shapes; the main actor's part is some 0.9.
    static let highlightReach = 2.5
    /// Lighting all of that on the board shown, on the main actor: worked out off it, then taken up, in some 0.1.
    static let highlightLights = 0.5
}

private let viewport = CGSize(width: 1200, height: 800)

/// A bitmap with its pixels as a window's are: a picture (a shadow, the view left) goes onto one four times as fast as onto `bitmapContext`'s.
@MainActor private func windowContext(_ size: CGSize, scale: CGFloat = 1) throws -> CGContext {
    let context = try require(CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
    context.translateBy(x: 0, y: size.height * scale)
    context.scaleBy(x: scale, y: -scale)
    return context
}

@MainActor let highlightBenchmarks = Suite("Highlight benchmarks", [
    test("a highlight adds little to a frame, being drawn, still or panned past, near and far, whatever its style") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard)), context = try windowContext(viewport)
        for size in sizes {
            let document = generatedBoard(shapes: size)
            let h = EditorHarness { CanvasEditor(registry: registry, document: document, scheduler: $0) }
            h.editor.viewportDidResize(to: viewport)
            h.editor.setOnScreen(true)
            let highlights = try require(h.editor.highlights), notes = h.editor.document.shapes.filter { $0.kind == StickyNote.kind }
            let middle = try require(notes[notes.count / 2].box)
            for style in HighlightStyle.allCases {
                for (where_, zoom, count, budget) in [("at 100%", 1.0, 1, Budget.highlightFrame), ("at 10%, twenty of them", 0.1, 20, Budget.highlightFrameFar)] {
                    let near = camera(centering: middle, at: zoom, in: viewport)
                    let targets = notes[(notes.count / 2)..<min(notes.count / 2 + count, notes.count)].map { HighlightTarget($0.id) }
                    @MainActor func frame() { draw(h.editor, into: context, size: viewport) }
                    @MainActor func pan(_ step: Int) { h.editor.camera = Camera(origin: CGPoint(x: near.origin.x + CGFloat(step % 2) / zoom, y: near.origin.y), zoom: zoom) }
                    h.editor.camera = near
                    frame()
                    var step = 0
                    let bare = median(runs: 11, prepare: { step += 1; pan(step) }, onThread: true) { frame() }
                    // Every frame of it as it comes, 16 ms apart: the one that costs most.
                    highlights.show(Highlight(targets, style: style, words: "where the note is"))
                    h.editor.camera = near
                    var moving: [Double] = []
                    for _ in 0..<measuredRuns(70, debugRuns: 6) {
                        h.scheduler.advance(by: .milliseconds(16))
                        moving.append(threadCPUTime { frame() }.milliseconds)
                    }
                    h.scheduler.advance(by: .milliseconds(2000))
                    let still = median(runs: 11, onThread: true) { frame() }
                    let panned = median(runs: 11, prepare: { step += 1; pan(step) }, onThread: true) { frame() }
                    expect(highlights.current != nil)
                    highlights.dismiss()
                    h.scheduler.advance(by: .milliseconds(1000))
                    let usual = moving.sorted()[moving.count / 2], worst = moving.max() ?? 0
                    report(String(format: "%6d shapes, %@ %@: a frame %5.2f ms, and with it: drawn on %5.2f (the longest %5.2f), still %5.2f, panned %5.2f (budget %.0f more)",
                                  size, style.rawValue, where_, bare, usual, worst, still, panned, budget))
                    if holdsToBudgets { for (what, time) in [("drawn on", usual), ("still", still), ("panned", panned)] {
                        expect(time - bare < budget, "\(style.rawValue) \(where_), \(what), added \(time - bare) ms to a frame of \(size) shapes")
                    } }
                }
            }
        }
    },
    test("a frame of the view on its way somewhere far costs little more than one at rest, though the view left slides away over it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard)), context = try windowContext(viewport, scale: 2)
        for size in sizes {
            let h = EditorHarness { CanvasEditor(registry: registry, document: generatedBoard(shapes: size), scheduler: $0) }
            h.editor.viewportDidResize(to: viewport)
            h.editor.setOnScreen(true)
            h.editor.viewDisplay = { ViewDisplay(pixelsPerPoint: 2, appearance: NSAppearance(named: .aqua)!) }
            let highlights = try require(h.editor.highlights), notes = h.editor.document.shapes.filter { $0.kind == StickyNote.kind }
            h.editor.camera = camera(centering: try require(notes[0].box), at: 1, in: viewport)
            expectEqual(highlights.show(Highlight([HighlightTarget(notes[notes.count - 1].id)])), .moves)
            @MainActor func frame() -> Double { threadCPUTime { draw(h.editor, into: context, size: viewport) }.milliseconds }
            var frames: [(camera: Camera, time: Double)] = []
            while h.editor.camera != h.editor.cameraTarget, frames.count < 100 {
                h.scheduler.advance(by: .milliseconds(16))
                frames.append((h.editor.camera, frame()))
            }
            highlights.dismiss()
            h.scheduler.advance(by: .milliseconds(1000))
            // The same views with nothing sliding over them: the ones on the way are of the board's middle, which holds more than its edge.
            let bare = frames.map { step -> Double in
                h.editor.camera = step.camera
                return frame()
            }
            let added = zip(frames, bare).map { $0.time - $1 }.sorted()[frames.count / 2], times = frames.map(\.time).sorted(), bares = bare.sorted()
            report(String(format: "%6d shapes, on the way there: %d frames of %5.2f ms (the longest %5.2f), the same views alone %5.2f (%5.2f): %5.2f added (budget %.0f)",
                          size, frames.count, times[frames.count / 2], times.last ?? 0, bares[frames.count / 2], bares.last ?? 0, added, Budget.highlightTravel))
            if holdsToBudgets { expect(added < Budget.highlightTravel, "the way there added \(added) ms to a frame of \(size) shapes") }
        }
    },
    test("the command finds what it names and sets the view on its way within a few milliseconds of the main actor") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let h = EditorHarness { CanvasEditor(registry: registry, document: generatedBoard(shapes: size), scheduler: $0) }
            h.editor.viewportDidResize(to: viewport)
            h.editor.setOnScreen(true)
            let titles = h.editor.document.shapes.compactMap { $0.kind == StickyNote.kind ? $0[TitleProperty.self] : nil }, title = titles[titles.count / 2]
            for (what, name) in [("a title", "\"\(title)\""), ("words on a shape", "\"\(title)\".\"Note\"")] {
                var times: [Double] = []
                for run in 0..<measuredRuns(9) {
                    h.editor.camera = Camera(origin: CGPoint(x: CGFloat(run) * -4000 - 20_000, y: 0), zoom: 1)
                    let (answer, main, _) = try cpu { try await h.editor.registry.hostCommands.run("highlight", ["what": .array([.string(name)])], h.editor) }
                    expectEqual(answer["view"]?.stringValue, "moved")
                    times.append(main)
                    h.editor.highlights?.dismiss()
                    h.scheduler.advance(by: .seconds(1))
                }
                let main = times.sorted()[times.count / 2]
                report(String(format: "%6d shapes, highlighting %@: %5.2f ms of the main actor (budget %.0f)", size, what, main, Budget.highlightCommand))
                if holdsToBudgets { expect(main < Budget.highlightCommand, "highlighting \(what) among \(size) shapes took \(main) ms") }
            }
        }
    },
    test("all that a thing leads to is asked for, answered and lit within a few milliseconds of the main actor") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        for size in sizes {
            let (document, subject) = reachBoard(notes: size / 2 + 1, .tree)
            let h = EditorHarness { CanvasEditor(registry: registry, document: document, scheduler: $0) }
            h.editor.viewportDidResize(to: viewport)
            h.editor.setOnScreen(true)
            let editor = h.editor, reach = try require(editor.reach)
            let told = try awaitResult { try await reach.reach(of: [PartAddress(subject)], downstream: .max, upstream: nil) }
            var asked: [Double] = [], beside: [Double] = [], lit: [Double] = []
            for _ in 0..<measuredRuns(9) {
                let (answer, main, off) = try cpu {
                    try await editor.registry.hostCommands.run("highlight", ["what": .array([.string("#\(subject)")]), "downstream": .string("all")], editor)
                }
                expectEqual(answer["downstream"]?["count"]?.numberValue, Double(size / 2))
                asked.append(main)
                beside.append(off)
                editor.highlights?.dismiss()
                h.scheduler.advance(by: .seconds(1))
                lit.append(try cpu {
                    reach.light(told)
                    await reach.landed()
                }.main)
                expectEqual(reach.toldHops.count, size)
                reach.darken()
                h.scheduler.advance(by: .seconds(1))
            }
            let middle = { (times: [Double]) in times.sorted()[times.count / 2] }
            report(String(format: "%6d shapes, highlighting one and all it leads to: %5.2f ms of the main actor (budget %.1f), %5.1f beside it; lit in %5.2f (budget %.1f)",
                          size, middle(asked), Budget.highlightReach, middle(beside), middle(lit), Budget.highlightLights))
            if holdsToBudgets {
                expect(middle(asked) < Budget.highlightReach, "asking what one of \(size) shapes leads to took \(middle(asked)) ms")
                expect(middle(lit) < Budget.highlightLights, "lighting \(size) shapes took \(middle(lit)) ms")
            }
        }
    },
])
