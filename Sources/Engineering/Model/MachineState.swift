import Canvas
import CoreGraphics

// A state as it's kept: one step of something's life (an order's `paid`, a job's `running`), its name Titles', a line or two under it,
// and whether a thing begins there. What it can become is the board's to say: an arrow to another state is a way out of it, and one
// with none is an end, worked out from the arrows and never stored (`StateMachine.isEnd`).

/// A state: its words and whether it's a start. Its name is Titles' (`title`); its size is what it says, laid out from it
/// (`StateWords`), so only where its frame starts is its own.
public struct MachineState: BoxShapeProps {
    public static let kind: ShapeKind = "state"
    public static let properties = Properties<MachineState>(title: "State") {
        Property("frame", \.frame).required()
        Property("text", \.text).description("What it says under its name, in a line or two: when a thing is in it.")
        Property("start", \.start).description("Whether a thing begins in it.")
    }
    public var frame: CGRect
    public var text: String
    public var start: Bool

    public init(frame: CGRect = .zero, text: String = "", start: Bool = false) {
        self.frame = frame
        self.text = text
        self.start = start
    }

    public init() { self.init(frame: .zero) }
}
