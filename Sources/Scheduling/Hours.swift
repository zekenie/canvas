import Canvas
import CoreGraphics

/// How a day's hours are drawn, the same on every board, so a shape in a slot is as big as its slot whatever day it's on: its size follows
/// from its record alone (`LaidOutBox`). World units.
public enum HourScale {
    public static let hour: CGFloat = 78
    /// How wide the lane is that meetings, and shapes in slots, lie in.
    public static let lane: CGFloat = 340
    /// Between two things side by side at one time.
    public static let gap: CGFloat = 6
    /// What is left clear at the top and the foot of a slot, so one after another don't touch.
    public static let inset: CGFloat = 1
    /// The room the hours' labels take left of the lane.
    public static let labels: CGFloat = 120

    public static func height(ofMinutes minutes: Int) -> CGFloat { CGFloat(minutes) / 60 * hour }
    /// How big what is in a slot is.
    public static func size(of slot: Slot) -> CGSize { CGSize(width: lane, height: height(ofMinutes: slot.minutes) - 2 * inset) }
}

/// Where a board's hours are: what a plugin that draws a day says of it (`registrar.hours`).
public struct Hours: Equatable, Sendable {
    /// Where midnight is on the lane's left edge: every hour is `HourScale.hour` further down, those not drawn too.
    public var origin: CGPoint
    /// The hours drawn, first and last, 0 to 24.
    public var shown: ClosedRange<Int>
    /// What else is at a time there, which a shape put in a slot goes beside (the day's meetings).
    public var taken: [Taken]

    /// Something at a time in the lane, and how far right it reaches.
    public struct Taken: Equatable, Sendable {
        public var slot: Slot
        public var maxX: CGFloat
        public init(slot: Slot, maxX: CGFloat) {
            self.slot = slot
            self.maxX = maxX
        }
    }

    public init(origin: CGPoint, shown: ClosedRange<Int>, taken: [Taken] = []) {
        self.origin = origin
        self.shown = shown
        self.taken = taken
    }

    public func y(ofMinute minute: Int) -> CGFloat { origin.y + HourScale.height(ofMinutes: minute) }
    /// The minute of the day at a height on the board, not rounded; past an end for one above midnight or below.
    public func minute(at y: CGFloat) -> CGFloat { (y - origin.y) / HourScale.hour * 60 }
    /// The lane, over the hours drawn.
    public var lane: CGRect {
        CGRect(x: origin.x, y: y(ofMinute: shown.lowerBound * 60), width: HourScale.lane, height: CGFloat(shown.upperBound - shown.lowerBound) * HourScale.hour)
    }

    /// Where a slot is in the lane.
    public func frame(of slot: Slot) -> CGRect {
        CGRect(origin: CGPoint(x: origin.x, y: y(ofMinute: slot.start) + HourScale.inset), size: HourScale.size(of: slot))
    }

    /// The same, right of whatever is at that time already (`taken`, and `others`).
    public func frame(of slot: Slot, beside others: [Taken] = []) -> CGRect {
        var frame = frame(of: slot)
        // Each is a whole lane wide, so a pass over them all for each it moves past is enough.
        let there = (taken + others).filter { $0.slot.overlaps(slot) }.sorted { $0.maxX < $1.maxX }
        for taken in there where taken.maxX > frame.minX { frame.origin.x = taken.maxX + HourScale.gap }
        return frame
    }
}

extension Hours {
    /// A shape in a slot, and where it is now.
    public struct Placed: Equatable, Sendable {
        public var id: ShapeID
        public var slot: Slot
        public var x: CGFloat
        /// How far down it lies, which orders two at one time and one `x`.
        public var y: CGFloat
        public init(id: ShapeID, slot: Slot, x: CGFloat, y: CGFloat = 0) {
            self.id = id
            self.slot = slot
            self.x = x
            self.y = y
        }
    }

    /// Where every shape in a slot on the board goes: at its time, right of what is `taken` then and of those before it, by when they start and
    /// then left to right and top to bottom as they are now. Given back what it said, it says the same. What moves a slot, or what is taken, writes these.
    public func places(of shapes: [Placed]) -> [ShapeID: CGPoint] {
        var beside: [Taken] = [], places: [ShapeID: CGPoint] = [:]
        for shape in shapes.sorted(by: { ($0.slot.start, $0.x, $0.y, $0.id.description) < ($1.slot.start, $1.x, $1.y, $1.id.description) }) {
            let frame = frame(of: shape.slot, beside: beside)
            beside.append(Taken(slot: shape.slot, maxX: frame.maxX))
            places[shape.id] = frame.origin
        }
        return places
    }
}

/// Which boards have hours, and where (`registrar.hours`): the first that answers is the board's.
public enum BoardHours {}

extension BoardHours: ExtensionPoint {
    public typealias Contribution = @MainActor (BoardID, CanvasEditor) -> Hours?
    public static var owner: PluginID { .scheduling }
    public static func summary(of _: Contribution, for _: ShapeTarget) -> String { "hours" }
}

extension PluginRegistrar {
    /// Says which boards show a day's hours and where they are, so what can be scheduled takes a slot as it's put on them:
    ///
    ///     registrar.hours { board, editor in editor.calendar?.hours(on: board) }
    public mutating func hours(_ hours: @escaping BoardHours.Contribution) { contribute(hours, to: BoardHours.self) }
}

extension CanvasEditor {
    /// A board's hours, if it shows a day's; nil for any other board.
    public func hours(on board: BoardID) -> Hours? {
        for entry in registry.contributions(to: BoardHours.self) { if let hours = entry.value(board, self) { return hours } }
        return nil
    }
}
