import Adornments
import Canvas
import CoreGraphics

// Connections drawn together (arrow-look 2.7): where several connections are drawn on one path, they are one line or lines
// drawn apart, worked out from where their ends are shown, never stored. The arrows of a folded group end at the group's line
// and so coincide: the first in paint order leads, drawn once with a count on its pill ("writes · 9"), and the others are its
// members, drawn, hit and spoken by it. Connections with the same two drawn ends on different channels (a writes and a reads
// from one row to one table) bow apart, each its own line and pill (a slot of several). Connections that end where others from
// their shape end (six rows into one table, two keys into one row) are fanned: the pill of each slides toward its other end, and
// each comes in at a place of its own down the side of a shape met whole (a landing), or, with no room for that, at an angle. A connection between two rows of one shape is a loop out of its side and back, standing out past
// what it goes round. A line to a shape written as lines as a whole comes in at a row clear of the rows other lines end
// at. One provider answers, the plugin that owns what is folded (LineRows); the connector reads it as it works out a
// connection's geometry.

/// How a connection is drawn among those that share its path: what the connector reads (`ConnectionBundle.input`), provided by
/// the plugin that folds shapes' rows. A connection with none of it has no answer (nil), and is drawn as ever.
public struct ConnectionBundle: Hashable, Sendable {
    /// Its place in a bundle: drawn for several, drawn by another, or neither.
    public enum Role: Hashable, Sendable {
        /// Drawn as itself.
        case alone
        /// Drawn once for `count` connections (itself among them), whose end at a fold's line stands at `standing` (a closed
        /// header): its pill says the count ("writes · 9"), VoiceOver "9 arrows".
        case lead(count: Int, standing: PartAddress?)
        /// Drawn, hit and spoken by `lead`: not on its own.
        case member(lead: ShapeID)
    }

    /// One of a connection's ends, as the connector says them: where it starts, or where it ends.
    public enum End: Hashable, Sendable {
        case start, end
    }

    /// An end it shares with connections from the same shape, which come in at angles of their own: `index` of `count`, in the
    /// order their other ends are along that shape (top to bottom). A marked end (a key's bars) at a row is placed among every
    /// marked end at that side of the row, whatever shape it comes from, by the row's shape: `column` is how far out from the row
    /// its mark stands (0 the nearest, the one whose line turns away first), `turn` the column its line turns after (its own, or
    /// the last where several ends share a place).
    public struct Fan: Hashable, Sendable {
        /// How many places a row's side has for marked ends, and how many columns their marks stand in: no two bars in one
        /// column, and a 24-tall row holds no more lines with a mark each that a person can tell apart. More share a place by mark.
        public static let mostPlaces = 3

        public let end: End
        public let index: Int
        public let count: Int
        public let column: Int
        public let turn: Int

        public init(end: End, index: Int, count: Int, column: Int = 0, turn: Int? = nil) {
            self.end = end
            self.index = index
            self.count = count
            self.column = column
            self.turn = turn ?? column
        }

        /// Where it is among the fan, from -1 (the first) to 1 (the last); 0 for the middle, or a fan of one.
        public var spread: Double { count > 1 ? Double(index) / Double(count - 1) * 2 - 1 : 0 }
    }

    public var role: Role
    /// For a lead, the connections it is drawn for, itself first: what its pill speaks for. Empty for any other.
    public var bundled: [ShapeID]
    /// Its place among the connections drawn with the same two ends (bundles' leads among them), 0 ..< `slots`: each bows apart
    /// by its slot, its pill on a line of its own. One slot for a connection that shares its ends with none.
    public var slot: Int
    public var slots: Int
    /// Those connections, itself among them, in the board's order. Empty for one slot.
    public var sharing: [ShapeID]
    /// The ends it shares with others from one shape, fanned; a marked end at a row is placed among all those at its side (`Fan`).
    public var fans: [Fan]
    /// For an end bound to a shape written as lines as a whole: the row it comes in at, clear of the rows other lines end at
    /// (nil: the kind's own entry).
    public var entries: [End: PartID]
    /// For an unmarked end at a shape as a whole, joined to a row, where others like it come in at that side of the shape, whatever
    /// shapes they come from: the place it has there to itself, taken over its fan's angle and its entry. None where the side is too
    /// short for a place each.
    public var landings: [End: Landing]
    /// Those from its other end's shape that come in at such places beside it, itself among them: each leaves its row straight for as far
    /// as the farthest pill at their rows, so they turn together and none crosses another on its way in. Empty for one alone.
    public var abreast: [ShapeID]
    /// How many of those it goes round, where they come back to the side they leave by: it turns a step past each.
    public var nest: Int

    /// A place on a shape's side: one of the rows it draws, or how far down from the top of its bounds, world units.
    public enum Landing: Hashable, Sendable {
        case row(PartID)
        case down(CGFloat)
    }
    /// An unmarked end at one side of a row it shares with connections that go on to other places, or come back to the row's shape
    /// (one row's writes and reads, to two tables):
    /// `index` of `count`, in the order their other ends are, top to bottom; the order their lines leave the row in, and what
    /// keeps their pills apart, each in the row's own band.
    public var parting: Fan?
    /// The connections parting at that end (itself among them), in the order their pills stack out from the row: first the one
    /// whose other end is farthest above or below the row, whose line turns away soonest, so a line that stays level longer to
    /// carry its pill past never crosses one that has turned. Empty with no `parting`.
    public var parted: [ShapeID]
    /// Its place among the connections between the same two shapes, at rows of both, where several run: `index` of `count`, top to
    /// bottom by where they meet the shape on the right (`end` is the one of its ends at that shape), the order their middles turn
    /// in across a gap too narrow for lines to run side by side (Arrows' narrow gap): each at a place of its own, keys that keep their
    /// order never crossing. Nil for one alone between its shapes.
    public var run: Fan?
    /// A connection between two rows of one shape, drawn as a loop out of its side and back (nil for any other).
    public var loop: Loop?
    /// A connection between two rows of one shape: what it goes round, and where it comes in at its end's row.
    public struct Loop: Hashable, Sendable {
        /// The connections it goes round, the shorter loops inside it and the others with an end at rows from its first to its last
        /// on its side: it stands out past each, so none touches it.
        public var around: [ShapeID]
        /// Where it comes in among the unmarked ends at its end's row, as `parting` is where it leaves (a bundle keeps one `parting`,
        /// and both its ends are at rows of one shape). Nil where no other unmarked end is there.
        public var arriving: Fan?

        public init(around: [ShapeID] = [], arriving: Fan? = nil) {
            self.around = around
            self.arriving = arriving
        }
    }

    /// The marks that run's connections are drawn with at each of its two shapes, by its own end at that shape: what the turns across a
    /// narrow gap keep clear of (UX walk 5 tables-1: a line turned inside another key's circle). Empty with no `run`.
    public var runMarks: [End: RunMarks]

    /// The marks the connections of a run end with at one of their shapes (`ConnectionLooks`' answers), and whether one of them is
    /// fanned there at a place that stands its marks nudges further out (`nudges`: the most any of them stand).
    public struct RunMarks: Hashable, Sendable {
        public var marks: Set<EndMark>
        public var nudges: Int
        public init(marks: Set<EndMark>, nudges: Int = 0) {
            self.marks = marks
            self.nudges = nudges
        }
    }

    public init(role: Role = .alone, bundled: [ShapeID] = [], slot: Int = 0, slots: Int = 1, sharing: [ShapeID] = [], fans: [Fan] = [], entries: [End: PartID] = [:],
                parting: Fan? = nil, parted: [ShapeID] = [], run: Fan? = nil, loop: Loop? = nil, runMarks: [End: RunMarks] = [:], landings: [End: Landing] = [:],
                abreast: [ShapeID] = [], nest: Int = 0) {
        self.role = role
        self.bundled = bundled
        self.slot = slot
        self.slots = slots
        self.sharing = sharing
        self.fans = fans
        self.entries = entries
        self.parting = parting
        self.parted = parted
        self.run = run
        self.loop = loop
        self.runMarks = runMarks
        self.landings = landings
        self.abreast = abreast
        self.nest = nest
    }

    /// Says nothing: drawn as ever.
    public var isPlain: Bool { role == .alone && slots <= 1 && fans.isEmpty && entries.isEmpty && parting == nil && run == nil && loop == nil && landings.isEmpty }

    /// Drawn by another, its lead.
    public var lead: ShapeID? { if case .member(let lead) = role { lead } else { nil } }

    /// How many connections it draws for: its bundle's count for a lead, else 1.
    public var count: Int { if case .lead(let count, _) = role { count } else { 1 } }

    /// The fan at `end`, if it has one.
    public func fan(at end: End) -> Fan? { fans.first { $0.end == end } }

    /// How far the middle of its slot bows from the path all of them would take, in slots: 0 for one alone, -0.5 and 0.5 for two.
    public var slotOffset: Double { Double(slot) - Double(slots - 1) / 2 }

    /// The answer the connector reads as it lays a connection out: provided by one plugin (the fold's owner).
    public static let input = LayoutInputKey<ConnectionBundle>("connection-bundle")
}

extension CanvasEditor {
    /// The bundles of these connections changed with no commit to them (a fold, another connection drawn on their path): their
    /// geometry and the pill on each are worked out again.
    public func connectionBundlesDidChange(_ ids: Set<ShapeID>) {
        guard !ids.isEmpty else { return }
        shapesDidChangeLayout(Array(ids))
        adornmentsDidChange(for: ids)
    }

    /// How `id` is drawn among the connections that share its path, as its layout reads it now; nil for one drawn as ever.
    public func connectionBundle(of id: ShapeID) -> ConnectionBundle? {
        guard let record = document[id] ?? shape(inFile: id) else { return nil }
        return shapeContext.layoutInput(ConnectionBundle.input, of: record)
    }
}
