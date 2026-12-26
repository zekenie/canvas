import Boards
import Canvas
import CanvasTesting
import CoreGraphics
import Keyboard
import Selection
import TestKit

// A kind whose shapes stand for something outside the file (`opensBoard(…whenEmpty:)`): opened with nothing on the board they
// own, they do what the kind says; with something on it, they show it.

/// A box that owns a board and rings a bell while nothing is on it.
struct Kiosk: BoxShapeProps {
    static let kind: ShapeKind = "kiosk"
    static let properties = Properties<Kiosk> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

struct KioskDefinition {}

extension KioskDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Kiosk>, in context: RenderContext) {}
}

extension KioskDefinition: BoardOwning {}

/// What a kiosk rang, in order.
@MainActor
private final class Bell {
    var rung: [ShapeID] = []
}

@MainActor
private func kioskHarness(_ bell: Bell, on board: [AnyShapeRecord] = []) throws -> (EditorHarness, ShapeID) {
    let kiosk = ShapeID()
    let kiosks = Contributor(id: "kiosks") { registrar in
        registrar.shape(KioskDefinition()) { kiosk in
            kiosk.opensBoard(placeholder: "Untitled Kiosk", systemImage: "bell") { id, _ in bell.rung.append(id) }
        }
    }
    let file = CanvasFile(root: CanvasDocument(shapes: [record(kiosk, Kiosk(CGRect(x: 0, y: 0, width: 100, height: 100)))]),
                          children: board.isEmpty ? [:] : [kiosk: CanvasDocument(shapes: board)])
    return (try EditorHarness(plugins: boardsPlugins([kiosks]), file: file), kiosk)
}

@MainActor private let middle = CGPoint(x: 50, y: 50)

@MainActor let whenEmptyTests = Suite("Opening a shape whose board is empty", [
    test("a double-click, Return and ⌘↓ do what its kind says while its board is empty, and show the board once something is on it") {
        let bell = Bell()
        let (h, kiosk) = try kioskHarness(bell)
        h.click(at: middle)
        h.click(at: middle, clickCount: 2)
        expectEqual(bell.rung, [kiosk], "double-click")
        expect(h.key("\r"))
        expectEqual(bell.rung.count, 2, "Return")
        h.hold(.command)
        expect(h.key(String(KeyChord.downArrow.key)))
        h.hold([])
        expectEqual(bell.rung.count, 3, "⌘↓")
        expectEqual(h.editor.board, .root)

        h.editor.transact(on: BoardID(owner: kiosk)) { $0.insert(record(ShapeID(), Box(CGRect(x: 0, y: 0, width: 10, height: 10)))) }
        expect(h.key("\r"))
        expectEqual(h.editor.board, BoardID(owner: kiosk))
        expectEqual(bell.rung.count, 3)
    },
    test("following one goes to it while its board is empty, and never does what opening does; with something on it, it's gone into") {
        let bell = Bell()
        let (h, kiosk) = try kioskHarness(bell)
        h.editor.follow(kiosk)
        expectEqual(h.editor.board, .root)
        expectEqual(h.editor.selectedShapeIDs, [kiosk])
        expectEqual(bell.rung, [])

        let (full, drawn) = try kioskHarness(bell, on: [record(ShapeID(), Box(CGRect(x: 0, y: 0, width: 10, height: 10)))])
        full.editor.follow(drawn)
        expectEqual(full.editor.board, BoardID(owner: drawn))
        expectEqual(bell.rung, [])
    },
    test("its menu has Open Board in place of Open, which shows the board even while it's empty, for one shape alone") {
        let bell = Bell()
        let (h, kiosk) = try kioskHarness(bell)
        let menu = try require(h.secondaryClick(at: middle))
        expectEqual(menu.outline.first, "Open Board")
        expect(!menu.outline.contains("Open"), "\(menu.outline)")
        try menu.choose("Open Board")
        expectEqual(h.editor.board, BoardID(owner: kiosk))
        expectEqual(bell.rung, [])

        h.editor.goBack()
        let other = h.add(Kiosk(CGRect(x: 200, y: 0, width: 100, height: 100)))
        h.editor.selectedShapeIDs = [kiosk, other]
        expect(h.secondaryClick(at: middle)?.outline.contains("Open Board") != true)
    },
])
