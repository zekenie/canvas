import Canvas
import CoreGraphics
import Selection

/// Something on a card that's pressed: with the pointer, or reached with ⌥Tab and pressed with Return. One value says both, so nothing finds what's
/// under the pointer itself (`PluginRegistrar.cardPresses`).
@MainActor
public struct CardPress {
    /// The same from one drawing to the next while it's the same thing: the keys stay on it.
    public let id: any Hashable & Sendable
    /// What VoiceOver says of it.
    public var title: String
    public var role: PartRole
    /// Where it's drawn: from its piece's corner until it's put on a board (`CardPiece.presses(at:)`), then in world units.
    public var rect: CGRect
    /// Where the pointer has it, for one that runs over two rows: each, never what's beside them within `rect`. Empty for `rect` itself.
    var rows: [CGRect] = []
    /// The card that's lit while the pointer or the keys are on it.
    public var lights: ShapeID?
    /// The place of the card it opens, where a hover tells it apart (`ShapePart.row`).
    public var row: PartID?
    public var press: @MainActor (CanvasEditor) -> Void
    /// What a double-click does in place of what it would to the card; nil for that.
    var doublePress: (@MainActor (CanvasEditor) -> Void)?
    /// What carries on a press isn't another of it (`once()`).
    private(set) var isOnce = false

    public init(_ id: any Hashable & Sendable, _ title: String, role: PartRole = .button, rect: CGRect = .zero, lights: ShapeID? = nil, press: @escaping @MainActor (CanvasEditor) -> Void) {
        self.id = id
        self.title = title
        self.role = role
        self.rect = rect
        self.lights = lights
        self.press = press
    }

    /// A Stop, which comes under the hand that ran what it stops: the second click of a double click isn't a press of it.
    func once() -> CardPress {
        var once = self
        (once.isOnce, once.doublePress) = (true, { _ in })
        return once
    }

    public func moved(by offset: CGPoint) -> CardPress {
        var moved = self
        moved.rect = rect.offsetBy(dx: offset.x, dy: offset.y)
        moved.rows = rows.map { $0.offsetBy(dx: offset.x, dy: offset.y) }
        return moved
    }

    func contains(_ point: CGPoint) -> Bool { rows.isEmpty ? rect.contains(point) : rows.contains { $0.contains(point) } }
}

/// A press of one card, as the pointer has it.
private struct PressedFace: Hashable, @unchecked Sendable {
    let shape: ShapeID
    /// Made only of a `CardPress`'s id, which is `Sendable`.
    let id: AnyHashable
}

extension PluginRegistrar {
    /// What of a kind's cards is pressed, for the pointer and the keys alike, in world units, the front-most last. Several parts may each add
    /// theirs to one kind. Asked as the pointer moves over a card, so it reads what's laid out already. `name` is what the registry's report
    /// calls them.
    public mutating func cardPresses<P: ShapeProps>(on _: P.Type, named name: String, order: Int = 0,
                                             _ presses: @escaping @MainActor (CanvasEditor, ShapeRecord<P>) -> [CardPress]) {
        func press(_ face: PressedFace, _ editor: CanvasEditor) -> CardPress? {
            editor.document[face.shape]?.typed(as: P.self).flatMap { presses(editor, $0).last { AnyHashable($0.id) == face.id } }
        }
        // Two kinds of face: a double-click on one with nothing of its own to do there does what it does to the card.
        let twice: @MainActor (PressedFace, CanvasEditor) -> Void = { face, editor in press(face, editor)?.doublePress?(editor) }
        for isDoubled in [false, true] {
            shapeFaces(at: { (editor: CanvasEditor, shape: AnyShapeRecord, point: CGPoint) -> PressedFace? in
                guard let card = shape.typed(as: P.self),
                      let found = presses(editor, card).last(where: { $0.contains(point) }), (found.doublePress != nil) == isDoubled else { return nil }
                return PressedFace(shape: shape.id, id: AnyHashable(found.id))
            }, click: { face, editor in
                press(face, editor)?.press(editor)
            }, doubleClick: isDoubled ? twice : nil,
               hovering: { face, editor in press(face, editor)?.lights })
        }
        shapeParts(on: P.self, order: order, named: name) { editor, shape in
            presses(editor, shape).map { press in
                ShapePart(id: press.id, title: press.title, role: press.role, rect: press.rect, lights: press.lights.map { [$0] } ?? [], row: press.row, press: press.press)
            }
        }
    }
}
