import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Selection
import TestKit
import Topology
import Connections

// The handles of an arrow whose ends nobody aimed: at its tip and at its start on the card's edge, where it is drawn to end, with no
// dashed line to join them to an anchor (a deviation from tldraw).

@MainActor private struct Tips {
    let board: PortBoard
    let arrow: ShapeID

    init(channel: ChannelID? = Wire.id) throws {
        board = try PortBoard()
        arrow = board.addArrow(channel: channel)
        board.h.editor.selection = arrow
    }

    var h: EditorHarness { board.h }
    var geometry: ArrowGeometry { get throws { try require(h.editor.arrowGeometry(of: arrow)) } }
    var bound: [ShapeID?] { [board.arrow(arrow)?.props.start.binding?.shapeID, board.arrow(arrow)?.props.end.binding?.shapeID] }
    func drawn(_ end: ArrowEnd) throws -> CGPoint { h.view(try geometry.visiblePoint(at: end)) }
    func anchor(_ end: ArrowEnd) throws -> CGPoint { h.view(try geometry.handlePoint(at: end)) }
    /// Where the keys and VoiceOver have the handles, by name.
    func part(_ title: String) throws -> CGPoint {
        let rect = try require(h.editor.shapeParts(of: arrow).first { $0.title == title }?.rect)
        return h.view(CGPoint(x: rect.midX, y: rect.midY))
    }
}

@MainActor let tipHandleTests = Suite("Handles at an arrow's tips", [
    test("an end nobody aimed has its handle where the arrow is drawn to end, pressed there and found there by the keys, none at its anchor") {
        let tips = try Tips()
        for (end, title) in [(ArrowEnd.start, "Start"), (.end, "End")] {
            let drawn = try tips.drawn(end), anchor = try tips.anchor(end)
            expect(drawn.distance(to: anchor) > 40, "\(title) is well off its anchor")
            expect(tips.h.editor.handle(atViewPoint: drawn) != nil, "\(title) at its tip")
            expect(tips.h.editor.handle(atViewPoint: anchor) == nil, "\(title) not in the middle of its shape")
            expectClose(try tips.part(title), drawn, within: 1e-6)
        }
    },
    test("an end taken by its tip stays put at the first point of a drag, and held there; taken away, it re-aims as before") {
        for end in [ArrowEnd.start, .end] {
            let tips = try Tips(), before = try require(tips.board.arrow(tips.arrow)).props, drawn = try tips.drawn(end)
            tips.h.press(at: drawn)
            // Away from its shape: what a drag's first point must not let go of.
            tips.h.drag(to: drawn + CGPoint(x: end == .start ? 6 : -6, y: 0))
            tips.h.wait(1000)
            expectEqual(tips.board.arrow(tips.arrow)?.props, before, "\(end)")
            let disc = tips.h.add(Box(CGRect(x: 80, y: 500, width: 200, height: 200)))
            tips.h.drag(to: tips.h.view(CGPoint(x: 180, y: 600)), speed: fast)
            tips.h.release()
            expectEqual(tips.bound[end == .start ? 0 : 1], disc, "\(end) on the box it was taken to")
            tips.h.editor.undo()
        }
    },
    test("let go on nothing, an end taken by its tip is where the pointer was") {
        let tips = try Tips(), drawn = try tips.drawn(.end), far = CGPoint(x: 600, y: 700)
        tips.h.press(at: drawn)
        tips.h.drag(to: far, speed: fast)
        tips.h.release()
        guard case .free(let end)? = tips.board.arrow(tips.arrow)?.props.end else { throw RequireFailed() }
        expectClose(tips.h.view(end), far, within: 2)
    },
    test("an aimed end, and an end of a plain arrow, keep their handle at the anchor the dashed line goes to") {
        let plain = try Tips(channel: nil)
        for end in [ArrowEnd.start, .end] {
            expect(plain.h.editor.handle(atViewPoint: try plain.anchor(end)) != nil, "plain \(end)")
        }
        let aimed = try Tips()
        aimed.h.editor.transact {
            $0.update(aimed.arrow, as: Arrow.self) {
                $0.props.end = .bound(ArrowBinding(shapeID: aimed.board.b, normalizedAnchor: CGPoint(x: 0.8, y: 0.8), isPrecise: true, isExact: false))
            }
        }
        expect(aimed.h.editor.handle(atViewPoint: try aimed.anchor(.end)) != nil, "aimed")
        expect(aimed.h.editor.handle(atViewPoint: try aimed.drawn(.start)) != nil, "its other end at the card's edge")
    },
    test("shapes so near that the ends nearly meet: each handle that shows is pressed as itself") {
        for gap in [CGFloat(60), 34, 16] {
            let tips = try Tips()
            tips.h.editor.transact { $0.update(tips.board.b) { $0.box?.origin.x = boxA.maxX + gap; $0.box?.origin.y = boxA.minY } }
            let geometry = try tips.geometry
            let shown = tips.h.editor.shapeParts(of: tips.arrow).map(\.title)
            expect(shown.contains("Start") && shown.contains("End"), "\(gap): \(shown)")
            let start = tips.h.view(geometry.start), end = tips.h.view(geometry.end), middle = tips.h.view(geometry.middle)
            expect(tips.h.editor.handle(atViewPoint: start) != nil && tips.h.editor.handle(atViewPoint: end) != nil, "\(gap)")
            expect(tips.h.editor.handle(atViewPoint: start) != tips.h.editor.handle(atViewPoint: end), "\(gap): each its own")
            if shown.contains("Bend") {
                expect(min(start.distance(to: middle), end.distance(to: middle)) > 8, "\(gap): the bend's clear of them")
            }
        }
    },
])
