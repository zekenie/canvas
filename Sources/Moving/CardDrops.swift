import Canvas
import CoreGraphics
import Geometry
import Selection
import TableOfContents

extension PluginID {
    public static let moving: PluginID = "moving"
}

/// The extension point: which kinds' shapes keep what's dropped on them on their boards. Only a `BoardOwning` kind can: a
/// plugin naming another is `RegistryError.invalid` at startup. Owning a board isn't enough, as a card may own one to be drawn
/// on by something else (a pull request's): a kind says so itself (`ShapeRegistrar.takesDrops()`).
public enum DropTakingKinds {}

extension DropTakingKinds: KeyedExtensionPoint {
    public typealias Contribution = Bool
    public static var owner: PluginID { .moving }
    public static var scope: PointScope { .kinds }
    public static func uniqueKeys(of _: Bool, for target: ShapeTarget) -> [AnyHashable] { [target] }

    public static func check(_ registry: Registry) throws(RegistryError) {
        for contribution in registry.contributions(to: DropTakingKinds.self) {
            guard case .kind(let kind) = contribution.target, !registry.boardOwningKinds.contains(kind) else { continue }
            throw .invalid(point: "DropTakingKinds", reason: "\(contribution.pluginID) has \(kind) take drops, whose definition isn't BoardOwning")
        }
    }

    public static func summary(of _: Bool, for target: ShapeTarget) -> String { "takes drops → \(target)" }
}

extension ShapeRegistrar where Definition: BoardOwning {
    /// A drag let go over one of this kind's shapes puts what it moves on the shape's board (`CardDrop`), whatever it moves.
    public mutating func takesDrops() { contribute(true, to: DropTakingKinds.self) }
}

extension PluginRegistrar {
    /// The same for a kind another plugin registers, whose definition must be `BoardOwning` (`DropTakingKinds.check`).
    public mutating func takesDrops<P: ShapeProps>(_: P.Type) { contribute(true, to: DropTakingKinds.self, for: .kind(P.kind)) }
}

/// A drag that moves shapes, for the cards that keep what's dropped on them (`takesDrops()`): the core's translation taker.
/// With the pointer over such a card, letting go moves the shapes onto its board, by the drop `/move-to` and the table of
/// contents make (`Drop`), the person staying on the board they're on with the card selected, so the next thing can be dropped
/// at once and Return opens it. The front-most shape with a box under the pointer, of those that stay, is the one asked: a note
/// lying on a card is what's under the pointer there, and takes nothing. ⌘ or ⌃ held lays them down where they are, as they
/// free a drag from snapping.
@MainActor
final class CardDrop {
    private let moving: Set<ShapeID>
    /// What `Drop` moves: the shapes with boxes, and those without one that only what moves holds in place.
    private let boxes: [ShapeID]
    private let loose: [ShapeID]
    /// The cards under the press: a drag that begins over a card (a shape lying on it) isn't a drop on it until the pointer has
    /// been off it.
    private var pressedOver: Set<ShapeID>
    /// Where the cards that take drops are, of those that stay. What's under the pointer is asked only over one: asking it brings the
    /// index up to date with all that the last event moved, which a drag of thousands of shapes otherwise does once a frame.
    private var cards: Cards?
    /// The shape last under the pointer, and whether it would take them.
    private var asked: (card: ShapeID, takes: Bool)?

    init(_ start: TranslationStart, in editor: CanvasEditor) {
        let moving = Set(start.ids), context = editor.shapeContext
        var boxes: [ShapeID] = [], loose: [ShapeID] = []
        for id in start.ids {
            guard let record = editor.document[id] else { continue }
            if record.box != nil { boxes.append(id) } else if record.boundShapes(in: context).allSatisfy(moving.contains) { loose.append(id) }
        }
        var under: Set<ShapeID> = []
        while let next = editor.shape(at: start.origin, where: { editor.registry.takesDrops($0) && !moving.contains($0.id) && !under.contains($0.id) }) { under.insert(next) }
        self.moving = moving
        self.boxes = boxes
        self.loose = loose
        pressedOver = under
    }

    /// `revision`, `lead` and `zoom`: the editor's, and the first shape that moves, as the drag last asked. A drag's event is one commit,
    /// which moves that shape and none of the cards; after any other, or a zoom, the cards are found again.
    private struct Cards {
        var revision: Int
        var lead: AnyShapeRecord?
        var zoom: CGFloat
        var frames: [(id: ShapeID, frame: CGRect)]
    }

    /// The cards `point` may be on: in the frame of, with what more its kind is hit by.
    private func near(_ point: CGPoint, in editor: CanvasEditor) -> [ShapeID] {
        let lead = (boxes.first ?? loose.first).flatMap { editor.document[$0] }
        let zoom = editor.camera.zoom
        let known = cards.flatMap { known in
            known.zoom == zoom && editor.revision - known.revision == (lead == known.lead ? 0 : 1) ? known.frames : nil
        }
        // What else changed may be the card itself, locked as they hung over it.
        if known == nil { asked = nil }
        let frames = known ?? frames(in: editor)
        cards = Cards(revision: editor.revision, lead: lead, zoom: zoom, frames: frames)
        return frames.filter { $0.frame.contains(point) }.map(\.id)
    }

    private func frames(in editor: CanvasEditor) -> [(id: ShapeID, frame: CGRect)] {
        let registry = editor.registry, context = editor.shapeContext, zoom = editor.camera.zoom
        let margins = Dictionary(uniqueKeysWithValues: registry.kinds.filter { !registry.contributions(to: DropTakingKinds.self, for: $0).isEmpty }.map { kind in
            let margin = registry.definition(for: kind)?.hitMargin ?? HitMargin()
            return (kind, margin.world + (margin.view + 1) / zoom)
        })
        guard !margins.isEmpty else { return [] }
        return editor.document.shapes.compactMap { record in
            guard let margin = margins[record.kind], !record.isOpaque, !moving.contains(record.id), let frame = context.frame(of: record) else { return nil }
            return (record.id, frame.insetBy(dx: -margin, dy: -margin))
        }
    }

    private func drop(on card: ShapeID, in editor: CanvasEditor) -> Drop? {
        guard let record = editor.document[card], editor.registry.takesDrops(record) else { return nil }
        return Drop(boxes, loose: loose, to: ContentsPlace(board: BoardID(owner: card), container: nil, position: .front), in: editor)
    }
}

extension CardDrop: TranslationTaker {
    func target(for pointer: Pointer, in editor: CanvasEditor) -> ShapeID? {
        let near = near(pointer.world, in: editor)
        if !pressedOver.isEmpty {
            pressedOver = pressedOver.filter { id in near.contains(id) && editor.shape(at: pointer.world) { $0.id == id } != nil }
        }
        guard near.contains(where: { !pressedOver.contains($0) }), pointer.modifiers.isDisjoint(with: MovingStyle.layDownModifiers),
              let card = editor.shape(at: pointer.world, where: { $0.box != nil && !moving.contains($0.id) }), !pressedOver.contains(card) else { return nil }
        if asked?.card != card { asked = (card, drop(on: card, in: editor)?.takesWhole == true) }
        return asked?.takes == true ? card : nil
    }

    func put(into target: ShapeID, in editor: CanvasEditor) -> Bool {
        drop(on: target, in: editor)?.commit(then: .stays(on: target)) ?? false
    }
}

extension Registry {
    /// Whether a shape keeps what's dropped on it on its board.
    func takesDrops(_ record: AnyShapeRecord) -> Bool {
        !record.isOpaque && !contributions(to: DropTakingKinds.self, for: record.kind).isEmpty
    }
}
