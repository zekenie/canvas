@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Geometry
import Keyboard
import Selection
import TestKit

// Places a plugin keeps that no board, selection and camera say (`registrar.navigationPlace`): Back and Forward leave one and go to one.

/// A plugin with rooms: the one the person is in, and how far into it.
@MainActor private final class Rooms: CanvasPlugin {
    nonisolated var id: PluginID { "rooms" }
    var room: String?
    var depth = 0
    var closed: Set<String> = []

    func enter(_ room: String?, depth: Int = 0) {
        self.room = room
        self.depth = depth
    }

    func register(into registrar: inout PluginRegistrar) {
        registrar.navigationPlace(current: { [self] _ in
            room.map { room in
                let depth = depth
                return NavigationPlace(id: room, isThere: { [self] _ in !closed.contains(room) }, go: { [self] _ in enter(room, depth: depth) })
            }
        }, leave: { [self] _ in enter(nil) })
    }
}

@MainActor private func harness(_ rooms: Rooms) throws -> (EditorHarness, [ShapeID]) {
    let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), FixturesPlugin(), rooms])
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 700))
    return (h, (0..<2).map { h.add(Box(CGRect(x: CGFloat($0) * 150, y: 0, width: 100, height: 100))) })
}

@MainActor let placeTests = Suite("Going back to a plugin's place", [
    test("going to one is a step, though nothing on the board changed; Back leaves it with the camera where it was, Forward returns to where in it the person was") {
        let rooms = Rooms(), (h, boxes) = try harness(rooms)
        h.editor.selection = boxes[0]
        let camera = h.editor.camera
        h.editor.navigate { rooms.enter("a") }
        rooms.depth = 7
        h.editor.goBack()
        expect(rooms.room == nil)
        expectEqual(h.editor.selectedShapeIDs, [boxes[0]])
        expectEqual(h.editor.camera, camera, "at once: nothing glides under it")
        h.editor.goForward()
        expectEqual(rooms.room, "a")
        expectEqual(rooms.depth, 7)
    },
    test("from one place to another is a step each; moving about in one is none") {
        let rooms = Rooms(), (h, boxes) = try harness(rooms)
        h.editor.navigate {
            h.editor.selection = boxes[0]
            rooms.enter("a")
        }
        h.editor.navigate { rooms.enter("a", depth: 3) }
        h.editor.navigate { rooms.enter("b") }
        h.editor.goBack()
        expectEqual(rooms.room, "a")
        expectEqual(rooms.depth, 3)
        h.editor.goBack()
        expect(rooms.room == nil)
        expect(!h.editor.canGoBack)
    },
    test("one that isn't there any more is passed over") {
        let rooms = Rooms(), (h, _) = try harness(rooms)
        h.editor.navigate { rooms.enter("a") }
        h.editor.navigate { rooms.enter("b") }
        rooms.closed = ["a"]
        h.editor.goBack()
        expect(rooms.room == nil, "on to the board")
    },
])
