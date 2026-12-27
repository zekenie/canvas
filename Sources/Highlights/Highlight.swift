import Canvas
import Find
import Neighbors

/// Something pointed out to the person for a moment (`HighlightState.show`): what, how it looks, the few words beside it, and what it leads
/// to, lit with it. It is nobody's selection and changes nothing in the file.
public struct Highlight: Sendable, Equatable {
    /// The first is what the words stand beside, and whose board is shown.
    public var targets: [HighlightTarget]
    public var style: HighlightStyle
    /// Said beside the first of them; nil for none.
    public var words: String?
    /// What they lead to and what leads to them, asked before anything moves (`ReachState.reach(of:downstream:upstream:)`).
    public var reach: ToldReach?

    public init(_ targets: [HighlightTarget], style: HighlightStyle = .usual, words: String? = nil, reach: ToldReach? = nil) {
        self.targets = targets
        self.style = style
        self.words = words
        self.reach = reach
    }
}

/// What is pointed at: a shape on any board of the file, or a part of one.
public struct HighlightTarget: Hashable, Sendable {
    public enum Part: Hashable, Sendable {
        /// One of its rows.
        case row(PartID)
        /// Words it shows, followed as its text changes.
        case words(ShapeWords)
    }

    public let shape: ShapeID
    /// Nil for the whole of it.
    public let part: Part?

    public init(_ shape: ShapeID, _ part: Part? = nil) {
        self.shape = shape
        self.part = part
    }

    /// The row it is, where it is one.
    var row: PartID? { if case .row(let row) = part { row } else { nil } }
    /// The words it is, where it is some.
    var words: ShapeWords? { if case .words(let words) = part { words } else { nil } }

    /// It as the query language and the lights take a shape or a row of one.
    var address: PartAddress { PartAddress(shape, part: row) }
}
