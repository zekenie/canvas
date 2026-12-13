@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import TestKit

// What resting on an answer that read 5,000 shapes costs the main thread: lighting it, a frame while it is lit and while it fades, a move
// of the pointer, of the view, a commit.

/// A note that adds up what 5,000 others cost, each over an arrow of its own.
private func crowd(_ count: Int = 5_000) -> [AnyShapeRecord] {
    var records: [AnyShapeRecord] = []
    for n in 0..<count { records.append(wire(20_000 + n, 1_000 + n, 11)) }
    records.append(card(11, "Total", 0, -400, 210, 117, own: ["cost": "sum(incoming.cost)"]))
    for n in 0..<count { records.append(card(1_000 + n, "Cost \(n)", CGFloat(n % 80) * 240, CGFloat(n / 80) * 150, 210, 117, ["cost": .number(Double(n % 9))])) }
    return records
}

@MainActor let costTests = Suite("What 5,000 read cost", [
    test("lit, let go, changed and moved over, an answer that read 5,000 shapes holds the main thread for moments only") {
        let stage = try Stage(crowd(), size: CGSize(width: 1_400, height: 900))
        let total = FormulaCell(id(11), "cost")
        stage.editor.camera = Camera(origin: CGPoint(x: -50, y: -450), zoom: 1)
        @MainActor func moves() { for n in 0..<20 { stage.h.move(to: CGPoint(x: 300 + CGFloat(n) * 4, y: 400)) } }
        moves()
        let unlit = threadCPUTime { moves() }

        // What is lit is worked out off the main thread, and what it lights put together on it, once.
        let lighting = try threadCPUTime {
            stage.light.focused = total
            try stage.settle()
        }
        expectEqual(stage.light.marks.count, 5_001)
        expect(lighting < .milliseconds(400), "lit in \(lighting)")

        // A frame of the fade works out every strength once, whoever asks; a frame after it hands over what is kept.
        stage.h.wait(48)
        let fading = threadCPUTime { for _ in 0..<5 { _ = (stage.editor.outlines, stage.faces.readTitles) } }
        expect(fading < .milliseconds(60), "five askings of one moment in \(fading)")
        stage.h.wait(200)
        _ = stage.editor.outlines
        let steady = threadCPUTime { for _ in 0..<100 { _ = (stage.editor.outlines, stage.faces.pillInfo, stage.faces.farCounts) } }
        expect(steady < .milliseconds(20), "a hundred frames in \(steady)")

        let lit = threadCPUTime { moves() }
        expect(lit < unlit * 1.5 + .milliseconds(20), "twenty moves took \(lit), and \(unlit) with nothing lit")
        // Moving the view counts what is past the edges again.
        let scrolling = threadCPUTime {
            for n in 0..<20 {
                stage.editor.camera.origin.x = -50 + CGFloat(n)
                _ = (stage.faces.farCounts, stage.faces.pillInfo)
            }
        }
        expect(scrolling < .milliseconds(300), "twenty steps in \(scrolling)")
        // A commit asks nothing of it but to look again once the commits stop.
        let commit = threadCPUTime { stage.editor.transact("Move") { $0.update(id(1_003), as: Card.self) { $0.frame.origin.y = 5 } } }
        expect(commit < .milliseconds(40), "\(commit)")
        stage.light.focused = nil
        let letting = threadCPUTime { stage.h.wait(0) }
        expect(letting < .milliseconds(40), "\(letting)")
    },
    test("a frame with 5,000 titles ringed draws the rings of those in view, and costs what a frame with nothing lit does, about") {
        var records = [card(11, "Many", 0, -400, 210, 117, own: ["many": "count({card})"])]
        for n in 0..<5_000 { records.append(card(1_000 + n, "Cost \(n)", CGFloat(n % 80) * 240, CGFloat(n / 80) * 190, 210, 117)) }
        let stage = try Stage(records, size: CGSize(width: 1_400, height: 900))
        stage.editor.camera = Camera(origin: CGPoint(x: -50, y: -450), zoom: 1)
        @MainActor func frames() -> Duration { threadCPUTime { for _ in 0..<4 { _ = renderBitmap(stage.editor, size: stage.size) } } }
        _ = frames()
        let unlit = frames()
        stage.light.focused = FormulaCell(id(11), "many")
        try stage.settle()
        try stage.wait(200)
        expect(stage.faces.readTitles.count >= 5_000, "\(stage.faces.readTitles.count)")
        _ = frames()
        let lit = frames()
        expect(lit < unlit * 2 + .milliseconds(60), "four frames took \(lit), and \(unlit) with nothing lit")
    },
    test("a type's formula over 10,000 notes lights the first few hundred, and holds the main thread for moments only") {
        var records = [type(1, "Thing", 0, -400, 240, 150, tint: 0x2FA7A7, [("size", nil), ("twice", "size * 2")])]
        for n in 0..<10_000 {
            records.append(card(1_000 + n, "Thing \(n)", CGFloat(n % 100) * 240, CGFloat(n / 100) * 150, 210, 117, of: [1], ["size": .number(Double(n % 9))]))
        }
        let stage = try Stage(records, size: CGSize(width: 1_400, height: 900))
        let lighting = try threadCPUTime {
            stage.light.focused = FormulaCell(id(1), "twice", .formula)
            try stage.settle()
        }
        expectEqual(stage.faces.reach?.shapes.count, 401)
        // Those in view are among them.
        let inView = stage.editor.paintOrder(in: CGRect(origin: .zero, size: stage.size)).map(\.id)
        expect(inView.count > 20 && inView.allSatisfy { stage.faces.reach?.shapes[$0] != nil }, "\(inView.count) in view")
        expect(lighting < .milliseconds(400), "lit in \(lighting)")
    },
])
