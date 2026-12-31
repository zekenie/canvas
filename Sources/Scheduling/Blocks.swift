import Canvas
import CoreGraphics
import Geometry
import Selection

// A block: a time set aside on a day's hours with a board of its own to put things on, made where nothing is. A drag down or up empty
// hours draws one, a double-click there puts one down, and what can't have a time itself (a note) is let go there into one.

extension PluginID {
    public static let schedulingBlocks: PluginID = "scheduling-blocks"
}

/// What makes a block on a day's empty hours: a drag over them, a double-click, a drop. A plugin of its own beside `SchedulingPlugin`, as
/// it needs Selection's presses.
public struct SchedulingBlocksPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .schedulingBlocks }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.pressesOnCanvas(doubleClick: { editor, point in editor.scheduling?.block(putAt: point) },
                                  drag: { editor, point in editor.scheduling.flatMap { DrawingBlock(from: point, $0) } })
        registrar.translationMaker { editor, start in editor.scheduling.flatMap { BlockDrop(start, $0) } }
        registrar.keyHint("⌘ or ⇧ Drag on a Day's Hours", "Select", while: .pointer)
        registrar.keyHint("⌘ or ⌃ Drag onto a Day's Hours", "Lay It There", while: .pointer)
    }
}

/// The extension point: the kind of shape a block is, as its placement puts one down. One kind may claim it (`madeOnHours(_:)`).
public enum BlockPlacements {}

extension BlockPlacements: KeyedExtensionPoint {
    public typealias Contribution = Placement
    public static var owner: PluginID { .scheduling }
    public static func uniqueKeys(of _: Placement, for _: ShapeTarget) -> [AnyHashable] { ["a block on a day's hours"] }
    public static func summary(of _: Placement, for target: ShapeTarget) -> String { "made on a day's hours → \(target)" }
}

extension ShapeRegistrar where Definition: SlotSized & BoardOwning {
    /// A shape of this kind is what a drag, a double-click or a drop on a day's empty hours makes, put down as `placement` puts one down.
    public mutating func madeOnHours(_ placement: Placement) {
        precondition(placement.kind == kind, "\(kind) can't be made on a day's hours as \(placement.kind)")
        contribute(placement, to: BlockPlacements.self)
    }
}

// MARK: Making one

extension SchedulingService {
    /// What a block is, where the board shown can take one.
    private var block: Placement? {
        editor.isBoardReadOnly ? nil : editor.registry.contributions(to: BlockPlacements.self).first?.value
    }
    var makesBlocks: Bool { block != nil }

    /// The hours of the board shown and what is in slots there, where `point` is on them with nothing there: neither a shape nor a
    /// container to put one in. A block is made nowhere else.
    func emptyHours(at point: CGPoint, but moving: Set<ShapeID> = []) -> (hours: Hours, others: [Hours.Taken])? {
        guard makesBlocks, let hours = editor.hours(on: editor.board), hours.lane.contains(point), isEmpty(at: point, but: moving) else { return nil }
        return (hours, others(but: moving))
    }

    func others(but moving: Set<ShapeID> = []) -> [Hours.Taken] {
        Hours.taken(by: editor.document.shapes.filter { !moving.contains($0.id) })
    }

    func isEmpty(at point: CGPoint, but moving: Set<ShapeID>) -> Bool {
        let context = editor.shapeContext
        return !editor.paintOrder(in: CGRect(center: point, size: CGSize(width: 1, height: 1))).contains { record in
            !moving.contains(record.id) && record.box != nil && context.frame(of: record)?.contains(point) == true
        }
    }

    /// What a double-click at `point` puts down, which takes its time from where it lands as a tool's does (`fit`); nil off the empty hours.
    func block(putAt point: CGPoint) -> Placement? { emptyHours(at: point) == nil ? nil : block }

    /// Puts a block down at `slot`, right of what is there then, its name typed as it lands; taking `ids` onto its board. One step, the
    /// press's if one is under way. Whether it did.
    @discardableResult
    func makeBlock(at slot: Slot, taking ids: [ShapeID] = []) -> Bool {
        guard let block, let hours = editor.hours(on: editor.board) else { return false }
        let moving = Set(ids), origin = hours.frame(of: slot, beside: others(but: moving)).origin, frame = CGRect(origin: origin, size: block.size)
        let placement = block.mapping { [weak self] made in
            var made = made
            made[SlotProperty.self] = slot
            self?.isTimed(made.id)
            return made
        }
        guard !ids.isEmpty else { return editor.place(placement, in: frame) != nil }
        let label = editor.registry.label(of: block.kind).name
        return editor.undoHistory.group("Add \(label)") {
            guard let made = editor.place(placement.shape(at: frame.center), taking: ids, editing: true) else { return false }
            // Where its time says, on the board itself: what it took may have lain anywhere, in a frame too.
            editor.transact("Add \(label)") { transaction in
                transaction.setContainer(made, to: nil)
                transaction.update(made) { $0.box?.origin = origin }
            }
            return true
        }
    }
}

// MARK: Drawn with a drag

/// A drag over empty hours: a block from the quarter hour nearest the press to the one nearest the pointer, down or up, or the edge of what
/// is there if that is nearer; a quarter hour at least. Outlined with its times till it's let go, beside whatever it reaches over. Off to
/// a side of the hours, or with Escape, it makes nothing.
@MainActor
final class DrawingBlock {
    private unowned let scheduling: SchedulingService
    private let hours: Hours
    private let others: [Hours.Taken]
    private let press: CGFloat
    private var slot: Slot?

    init?(from point: CGPoint, _ scheduling: SchedulingService) {
        guard let empty = scheduling.emptyHours(at: point) else { return nil }
        (hours, others) = empty
        self.scheduling = scheduling
        press = point.y
    }
}

extension DrawingBlock: Session {
    var scrollsAtEdges: Bool { true }

    func drag(_ pointer: Pointer, in editor: CanvasEditor) {
        let drawn = hours.slot(from: press, to: pointer.world.y, beside: others)
        let reach = max(hours.lane.maxX, hours.frame(of: drawn, beside: others).maxX) + HourScale.labels
        slot = pointer.world.x >= hours.lane.minX - HourScale.labels && pointer.world.x <= reach ? drawn : nil
        editor.setNeedsDisplay()
    }

    func end(_ pointer: Pointer, in editor: CanvasEditor) {
        drag(pointer, in: editor)
        if let slot { scheduling.makeBlock(at: slot) }
    }

    func cancel(in editor: CanvasEditor) -> Bool { true }

    func draw(in context: OverlayContext) {
        if let slot { SlotOutline.draw(slot, in: hours.frame(of: slot, beside: others), context) }
    }
}

// MARK: Made of what's let go

/// A drag that moves something that can't have a time itself, for the empty hours: let go there, a block is made at that time with all of
/// it on its board, what could have had a time too. ⌘ or ⌃ held lays it down there instead, as over a card. Not for a container
/// (a frame), which lies on the hours as it did, nor for what lay on them already till the pointer has been off them, nor for what a place
/// won't let leave (`editor.admits`).
@MainActor
final class BlockDrop {
    private unowned let scheduling: SchedulingService
    private let ids: [ShapeID]
    private let moving: Set<ShapeID>
    private var beganOnHours: Bool
    private var slot: Slot?

    init?(_ start: TranslationStart, _ scheduling: SchedulingService) {
        let editor = scheduling.editor
        // Nothing is offered of what couldn't leave where it is (a skill's `SKILL.md`): let go, it goes back.
        guard scheduling.makesBlocks, let hours = editor.hours(on: editor.board), scheduling.isForBlock(start.ids),
              editor.admits(start.ids, into: .board(editor.board)) else { return nil }
        self.scheduling = scheduling
        ids = start.ids
        moving = Set(ids)
        beganOnHours = hours.lane.contains(start.origin)
    }

    /// Held, what's dragged is laid down where it is.
    static let layDownModifiers: Modifiers = [.command, .control]
}

extension SchedulingService {
    /// Whether these go in a block together: one that can't have a time itself is among them, and no container.
    func isForBlock(_ ids: [ShapeID]) -> Bool {
        let boxes = ids.compactMap { editor.document[$0] }.filter { $0.box != nil }
        return boxes.contains { !isSchedulable($0.kind) } && !boxes.contains { editor.registry.containingKinds.contains($0.kind) }
    }
}

extension BlockDrop: TranslationMaker {
    func makes(for pointer: Pointer, in editor: CanvasEditor) -> Bool {
        slot = nil
        guard let hours = editor.hours(on: editor.board) else { return false }
        let point = pointer.world
        if !hours.lane.contains(point) { beganOnHours = false }
        guard !beganOnHours, pointer.modifiers.isDisjoint(with: Self.layDownModifiers) else { return false }
        slot = scheduling.newSlot(at: point, in: hours, beside: scheduling.others(but: moving))
        if slot != nil, !scheduling.isEmpty(at: point, but: moving) { slot = nil }
        return slot != nil
    }

    func make(in editor: CanvasEditor) -> Bool { slot.map { scheduling.makeBlock(at: $0, taking: ids) } ?? false }

    func draw(in context: OverlayContext) {
        guard let slot, let hours = context.editor.hours(on: context.editor.board) else { return }
        SlotOutline.draw(slot, in: hours.frame(of: slot, beside: scheduling.others(but: moving)), context)
    }
}
