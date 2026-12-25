import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import Selection
import TestKit

// A right-click on what is drawn for several shapes (`MergedShapes`): the menu is for them all, selected first, as a click selects them.

@MainActor let mergedMenuTests = Suite("The menu of shapes drawn as one", [
    test("it is for all of them, selected; on them selected with more, for the selection; a shape over the line has its own") {
        let merges = Merges(), h = try harness([MergesPlugin(merges)])
        let one = h.add(Lamp(slot(0))), two = h.add(Lamp(slot(2))), over = h.add(Fan(frame: slot(4)))
        let more = h.add(Lamp(CGRect(x: 0, y: 300, width: 100, height: 100), isOn: true))
        merges.merge([Merges.Line([one, two], from: middle(0), to: middle(4))])
        let menu = try require(h.secondaryClick(at: middle(1)))
        expectEqual(h.editor.selectedShapeIDs, [one, two])
        try menu.choose("Turn On")
        expectEqual([one, two].map { h.editor.lamp($0)?.isOn }, [true, true])
        h.editor.selectedShapeIDs = [one, two, more]
        try require(h.secondaryClick(at: middle(1))).choose("Turn Off")
        expectEqual(h.editor.selectedShapeIDs, [one, two, more])
        expectEqual([one, two, more].map { h.editor.lamp($0)?.isOn }, [false, false, false])
        _ = h.secondaryClick(at: middle(4))
        expectEqual(h.editor.selectedShapeIDs, [over])
    },
])
