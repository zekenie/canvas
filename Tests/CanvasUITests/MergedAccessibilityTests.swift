import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Geometry
import TestKit

// What is drawn for several shapes (`MergedShapes`), as VoiceOver sees it: one element, which is the line's while the shape it goes by
// isn't drawn as itself.

@MainActor let mergedAccessibilityTests = Suite("Shapes drawn as one, to VoiceOver", [
    test("one element for a line, said as it is called and lying where it runs; pressed, every shape is selected, and each is its own element again") {
        let probe = AccessibilityProbeState(), merges = Merges()
        let (h, window, canvas) = try accessibleCanvas(probe, more: [MergesPlugin(merges)])
        let ids = ["Alpha", "Beta", "Gamma"].enumerated().map { h.add(Spot($1, at: CGPoint(x: 100 + $0 * 200, y: 100))) }
        probe.frozen = [ids[0]]
        merges.merge([Merges.Line([ids[0], ids[1]], from: CGPoint(x: 100, y: 400), to: CGPoint(x: 500, y: 440), title: "2 spots, from here to there")])
        expectEqual(labels(shapeChildren(canvas)), ["Gamma, Spot", "2 spots, from here to there"])
        let line = try require(shapeChildren(canvas).last)
        expectEqual(line.accessibilityValue() as? String, nil, "nothing of the shape it goes by")
        expectEqual(line.accessibilityHelp(), nil)
        expectEqual(line.accessibilityChildren()?.count, 0)
        let frame = CGRect(x: 100, y: 400, width: 400, height: 40)
        expectEqual(line.accessibilityFrame(), NSAccessibility.screenRect(fromView: canvas, rect: frame))
        let on = window.convertPoint(toScreen: canvas.convert(CGPoint(x: 300, y: 420), to: nil))
        expect(canvas.accessibilityHitTest(on) as AnyObject === line, "what is at a point on it")
        expect(line.accessibilityPerformPress())
        expectEqual(probe.selection, [ids[0], ids[1]])
        merges.isOff = true
        expectEqual(labels(shapeChildren(canvas)), ["Alpha, Spot, Probe, frozen", "Beta, Spot", "Gamma, Spot"])
        expectEqual(line.accessibilityLabel(), "Alpha, Spot, Probe, frozen", "the same element, of the shape now")
    },
    test("the minimap counts and draws every shape in view, merged or not") {
        let probe = AccessibilityProbeState(), merges = Merges()
        let (h, _, canvas) = try accessibleCanvas(probe, more: [MergesPlugin(merges)])
        let ids = (0..<3).map { h.add(Spot("\($0)", at: CGPoint(x: 100 + $0 * 200, y: 100))) }
        merges.leftOut = [ids[0], ids[1]]
        canvas.showsMinimap = true
        expectEqual(canvas.minimap?.accessibilityValue() as? String, "Showing 3 of 3 shapes")
    },
])
