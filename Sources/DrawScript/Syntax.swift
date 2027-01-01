import CoreGraphics

// Modified from reladraw's src/ast.ts (Apache-2.0; THIRD_PARTY_NOTICES.md).

/// A script, read: its statements in order, with the styles they use merged in, and the styles as
/// defined (a style's line, for what the caller finds wrong with it once kinds are known).
public struct Script: Sendable, Equatable {
    public var statements: [Statement]
    public var styles: [StyleDefinition]

    public init(statements: [Statement], styles: [StyleDefinition]) {
        self.statements = statements
        self.styles = styles
    }
}

/// One line that says something: what it says, where, and as written (its comment stripped).
public struct Statement: Sendable, Equatable {
    public enum Body: Sendable, Equatable {
        case shape(ShapeStatement)
        case edge(EdgeStatement)
        case delete(DeleteStatement)
        /// `group "A" and "B"`: the shapes become one group.
        case group(GroupStatement)
        /// `ungroup "A"`: the shapes are in no group.
        case ungroup(GroupStatement)
    }

    /// Its line in the script, from 1.
    public var line: Int
    /// The line as written, its comment stripped, trimmed: what an error quotes.
    public var text: String
    public var body: Body

    public init(line: Int, text: String, body: Body) {
        self.line = line
        self.text = text
        self.body = body
    }
}

/// `<kind> ["<title>"] { attribute | placement }`: make a shape, or update the one with that title.
public struct ShapeStatement: Sendable, Equatable {
    /// The first word: a kind, for the caller to find.
    public var word: String
    /// What it is called as written: a title (escapes undone, never blank), or, for a shape that has none, an id (`#7C1E…`) that
    /// names a shape the file already has, or a path (`"Payments" > "Checkout"`) that names the shape of that title in that
    /// container, restating it or making it there; nil for an untitled shape.
    public var name: ShapeName?
    /// The name a script wrote where `name` is what the shape's kind calls one given it, which the caller sets once it knows (a
    /// calendar's day, written `2027-06-13` and called `Sun 13 Jun`): what the shape is made with. Nil where the two are one.
    public var given: String?
    /// `size:`, from the statement or a style: both sides, or a width alone.
    public var size: Size?
    /// `gap:`, from the statement or a style.
    public var gap: Gap?
    /// `overlap: allow`, from the statement or a style.
    public var overlapAllowed: Bool
    /// `title: "New"`, a rename (the caller refuses it on a shape it makes).
    public var newTitle: String?
    /// The styles it names, in order.
    public var styles: [String]
    /// Every other attribute, its own in the order written and then what its styles give it
    /// (`fromStyle`), a key once: the kind's properties, for the caller to check.
    public var attributes: [Attribute]
    /// Where it goes, in the order written.
    public var clauses: [Clause]
    /// `in "X"`: the name of the shape it goes in (a subboard, whose board it's drawn on, or a frame), as written: a title, an
    /// id or a path. Not a placement: it says which shape holds it, not where it sits.
    public var container: ShapeName?

    public init(word: String, title: String? = nil, name: ShapeName? = nil, size: Size? = nil, gap: Gap? = nil, overlapAllowed: Bool = false,
                newTitle: String? = nil, styles: [String] = [], attributes: [Attribute] = [], clauses: [Clause] = [], container: ShapeName? = nil) {
        self.word = word
        self.name = name ?? title.map { .title($0) }
        self.size = size
        self.gap = gap
        self.overlapAllowed = overlapAllowed
        self.newTitle = newTitle
        self.styles = styles
        self.attributes = attributes
        self.clauses = clauses
        self.container = container
    }

    /// Its title as written, if it is named by one (nil for an untitled shape, and for one named by its id or a path).
    public var title: String? { name?.title }
}

/// How a statement names a shape the file has: by its title, in quotes, or, for a shape that has none, by its id, in the
/// query language's spelling (`#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11`), or by a path (`"Payments" > "Checkout"`) when its title
/// is not its alone. The language keeps an id as text and checks only its shape (8-4-4-4-12 hex digits); what it names, and
/// whether any shape has it, is for the caller.
public enum ShapeName: Sendable, Hashable, ExpressibleByStringLiteral {
    /// The shape called this, as written (escapes undone).
    case title(String)
    /// The shape with this id, as written after the `#`.
    case id(String)
    /// The shape a chain of containers leads to: each part is the shape the next is directly inside.
    case path(ShapePath)

    public init(stringLiteral title: String) { self = .title(title) }

    public var title: String? { if case .title(let title) = self { title } else { nil } }
    public var id: String? { if case .id(let id) = self { id } else { nil } }
    public var path: ShapePath? { if case .path(let path) = self { path } else { nil } }

    /// As a script writes it: `"Hub"`, `#7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11`, `"Payments" > "Checkout"`.
    public var written: String {
        switch self {
        case .title(let title): quote(title)
        case .id(let id): "\(Self.idMark)\(id)"
        case .path(let path): path.written
        }
    }

    /// The character an id starts with.
    public static let idMark: Character = "#"

    /// The character between a shape's name and a row of it, outside the quotes (titles hold dots): `"orders".customer_id`.
    public static let rowMark: Character = "."

    /// A row of a shape as a script writes it after the dot: bare when it is a word of letters, digits, `_` and `-`
    /// (`customer_id`), else quoted (`"POST /orders"`).
    public static func writtenRow(_ row: String) -> String {
        let bare = !row.isEmpty && row.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        return "\(rowMark)" + (bare ? row : quote(row))
    }

    /// Whether `text` (without the `#`) is an id's shape: 36 characters, hex digits in groups of 8, 4, 4, 4 and 12.
    public static func isID(_ text: some StringProtocol) -> Bool {
        guard text.count == 36 else { return false }
        return text.enumerated().allSatisfy { index, character in
            [8, 13, 18, 23].contains(index) ? character == "-" : character.isASCII && character.isHexDigit
        }
    }
}

/// A path: titles joined by `>`, each part the shape the next is directly inside (a frame's shapes; a subboard's board's
/// shapes in no frame), as `canvas query` writes a child. The first part is the title of a container, the id of one (a
/// container with no title), or the word `board`, the top of the board the run draws on; every part after it is a title, and
/// there is at least one. It names the shape whose chain of containers ends with its parts in order, as a selector does, so
/// `"Payments" > "Checkout"` is every Checkout directly in a Payments, wherever that is.
public struct ShapePath: Sendable, Hashable {
    /// What the first part is.
    public enum Head: Sendable, Hashable {
        /// A container called this (as written).
        case title(String)
        /// The container with this id (as written, after the `#`).
        case id(String)
        /// `board`: the top of the board the run draws on, the shapes in no container.
        case board

        /// As a script writes it.
        public var written: String {
            switch self {
            case .title(let title): quote(title)
            case .id(let id): ShapeName.id(id).written
            case .board: PlaceWord.board.rawValue
            }
        }
    }

    public var head: Head
    /// The titles after the first part, outermost first, as written; never empty.
    public var rest: [String]

    public init(head: Head, rest: [String]) {
        self.head = head
        self.rest = rest
    }

    /// The title of the shape it names: its last part.
    public var last: String { rest[rest.count - 1] }

    /// The container the shape is directly in, named as a statement names one: the path less its last part. Nil when that is
    /// `board`, which is no shape, only the top of the board.
    public var container: ShapeName? {
        if rest.count > 1 { return .path(ShapePath(head: head, rest: Array(rest.dropLast()))) }
        switch head {
        case .title(let title): return .title(title)
        case .id(let id): return .id(id)
        case .board: return nil
        }
    }

    /// The character that joins its parts.
    public static let joiner = ">"

    /// As a script writes it: `"Payments" > "Checkout"`, `board > "Checkout"`.
    public var written: String {
        ([head.written] + rest.map(quote)).joined(separator: " \(Self.joiner) ")
    }
}

/// `edge "<a>" -> "<b>" { attribute | placement }`: a connection from one shape to another. Its placements, if any, are
/// where the reference it goes through is put: the edge itself goes where its ends are.
public struct EdgeStatement: Sendable, Equatable {
    /// The name of the shape it starts from (for `"B" <- "A"`, "A").
    public var from: ShapeName
    /// The name of the shape it ends on.
    public var to: ShapeName
    /// A row of the shape it starts from (`"orders".customer_id`), and of the one it ends on: nil for the shape as a whole.
    public var fromRow: String?
    public var toRow: String?
    /// As written: `->`, `<-` (the ends written the other way round), or `<->` (heads at both ends).
    public var arrow: EdgeArrow
    /// `from:`, the side its start aims at.
    public var fromSide: EdgeSide?
    /// `to:`, the side its end aims at.
    public var toSide: EdgeSide?
    /// `via:`, the kind of shape it goes through, a word for the caller to find (the kind of
    /// stand-in that stands for its end, put beside the other: `via: reference`), or `none` (`isStraight`).
    public var via: String?
    /// `share:`, which reference an edge through one goes to: any already beside the start's container
    /// (`share: true`), the one beside a named shape (`share: "A"`), or one of its own (`share: none`); nil for the one its
    /// start's other arrows go to.
    public var share: EdgeShare?
    /// Every other attribute, for the caller to check (the channel it's on, from Connections'
    /// `PortEdgesPlugin`).
    public var attributes: [Attribute]
    /// Where the reference it goes through goes, in the order written, read as a shape statement's
    /// placements are (`right of "F" left (gap: 40) below "F" top (gap: 20)`): for the caller, which
    /// places the reference it makes by them.
    public var clauses: [Clause]
    /// `in "X"`: the shape the reference it goes through goes in, as written.
    public var container: ShapeName?

    public init(from: ShapeName, to: ShapeName, arrow: EdgeArrow = .forward, fromSide: EdgeSide? = nil, toSide: EdgeSide? = nil,
                via: String? = nil, share: EdgeShare? = nil, attributes: [Attribute] = [], clauses: [Clause] = [], container: ShapeName? = nil) {
        self.from = from
        self.to = to
        self.arrow = arrow
        self.fromSide = fromSide
        self.toSide = toSide
        self.via = via
        self.share = share
        self.attributes = attributes
        self.clauses = clauses
        self.container = container
    }

    /// Whether it has heads at both ends (`<->`).
    public var bothHeads: Bool { arrow == .both }

    /// What `via:` says for an edge drawn straight to its end, however far, as `channel: none` says no channel.
    public static let straight = "none"
    public var isStraight: Bool { via == Self.straight }
    /// The kind it says it goes through: nil where it says none, or nothing.
    public var viaKind: String? { isStraight ? nil : via }

    /// Its first placement as written, or `in "X"` when it has only that: what a message about where its reference goes
    /// quotes. Nil when it says nothing of where.
    public var placementWritten: String? {
        clauses.first?.written ?? container.map { "\(Word.in.rawValue) \($0.written)" }
    }

    /// Its ends as written: `"A" -> "B"`, `"B" <- "A"`, `"orders".customer_id -> "customers".id`.
    public var written: String {
        let from = self.from.written + (fromRow.map(ShapeName.writtenRow) ?? ""), to = self.to.written + (toRow.map(ShapeName.writtenRow) ?? "")
        return arrow == .backward ? "\(to) \(arrow.rawValue) \(from)" : "\(from) \(arrow.rawValue) \(to)"
    }
}

/// What `share:` says: which reference an edge that goes through one is drawn to.
public enum EdgeShare: Sendable, Equatable {
    /// `share: true`: one already there for the same end, the start's own, else in the start's container.
    case any
    /// `share: none`: one of its own.
    case own
    /// `share: "A"`: the one beside the shape named A (a title as written, or an id), whose own arrow goes into it.
    case beside(ShapeName)
}

/// `delete "<title>"`, `delete "<title>".<row>`, or `delete edge "<a>" -> "<b>"`.
public enum DeleteStatement: Sendable, Equatable {
    /// The shape with this name, and every connection with an end on it.
    case shape(ShapeName)
    /// A row of the shape with this name (`delete "orders".legacy_note`), and what its kind takes along with it (its keys).
    case row(ShapeName, row: String)
    /// The connections from one shape to another; either way round for `<->`. `attributes` are the
    /// keys that tell two connections of one pair apart (`delete edge "A" -> "B" is: "T"`), as
    /// written, for the caller to check: the language knows no kind. A row at an end
    /// (`delete edge "orders".shipping_customer_id -> "customers".id`) narrows them to those bound to it there; an end with
    /// none takes them at any row.
    case edges(from: ShapeName, to: ShapeName, eitherWay: Bool, attributes: [Attribute] = [], fromRow: String? = nil, toRow: String? = nil)
}

/// `group "A" and "B" { and "C" }` (two or more shapes) or `ungroup "A" { and "B" }` (one or more): the shapes a statement
/// puts together or takes apart, each named as a statement names a shape the file has, joined by `and` (or commas). What a
/// group is, and which shapes count as in one, is the caller's: the language knows only the names.
public struct GroupStatement: Sendable, Equatable {
    /// The shapes it names, in the order written.
    public var shapes: [ShapeName]

    public init(shapes: [ShapeName]) {
        self.shapes = shapes
    }

    /// The names as a script writes them: `"A"`, `"A" and "B"`, `"A", "B" and #7C1E2A04-4B9E-4E0C-9D8C-5B0E7F3A2C11`.
    public var written: String { listed(shapes.map(\.written)) }
}

/// `style <name> attribute { attribute }`: attributes to give any shape that names it.
public struct StyleDefinition: Sendable, Equatable {
    public var name: String
    public var line: Int
    /// The line as written, its comment stripped, trimmed.
    public var text: String
    /// What it gives, as written, the language's `size:`, `gap:` and `overlap:` among them.
    public var attributes: [Attribute]

    public init(name: String, line: Int, text: String, attributes: [Attribute]) {
        self.name = name
        self.line = line
        self.text = text
        self.attributes = attributes
    }
}

/// `key: value`, a key the language leaves to the caller.
public struct Attribute: Sendable, Equatable {
    public enum Value: Sendable, Equatable {
        /// A bare word: `high`, `12`, `true`, `null`.
        case word(String)
        /// A quoted string, its escapes undone.
        case quoted(String)
        /// A JSON array or object, as written: `[{"text": "Eggs"}]`.
        case json(String)

        /// As a script writes it.
        public var written: String {
            switch self {
            case .word(let word): word
            case .quoted(let text): quote(text)
            case .json(let json): json
            }
        }
    }

    public var key: String
    public var value: Value
    /// The style it came from, nil if the statement wrote it.
    public var fromStyle: String?

    public init(key: String, value: Value, fromStyle: String? = nil) {
        self.key = key
        self.value = value
        self.fromStyle = fromStyle
    }

    /// As a script writes it: `priority: high`.
    public var written: String { "\(key): \(value.written)" }
}

/// What a placement says about the boxes it names.
public enum Relation: Sendable, Hashable {
    /// `right of`, `above`, `below-left of`, …: a gap beyond that side of the targets.
    case direction(Direction)
    /// `level with` (the vertical middle), `top level with`, …: a line shared with the targets.
    case level(AlignSide)
    /// `inside T <part>`: within T, against that part (the direction from it toward T's middle).
    case inside
    /// `outside T <part>`: wholly beyond that part (the direction from T's middle toward it).
    case outside
    /// `on T [<part>]`: centered on the part (T's middle if none).
    case on
}

/// One placement: `right of "A" and "B" (gap: wide)`.
public struct Clause: Sendable, Hashable {
    public var relation: Relation
    /// What it's placed against, in order; `inside`, `outside` and `on` name one.
    public var targets: [Target]
    /// Its bracketed gap, if any.
    public var gap: Gap?
    /// The placement quoted back, as an error names it: `right of "A" and "B" (gap: wide)`. Two
    /// placements written alike (`right "A"` and `right of "A"`) quote back alike, which is what
    /// makes a list.
    public var written: String

    public init(relation: Relation, targets: [Target], gap: Gap? = nil, written: String? = nil) {
        self.relation = relation
        self.targets = targets
        self.gap = gap
        self.written = written ?? Clause.write(relation, targets, gap: gap?.written)
    }

    /// The direction it holds its box in: a direction's own, or `inside`'s and `outside`'s from
    /// their part. Nil for alignments and `on`.
    public var direction: Direction? {
        switch relation {
        case .direction(let direction): direction
        case .inside: targets.first?.part?.inward
        case .outside: targets.first?.part?.inward?.opposite
        case .level, .on: nil
        }
    }

    static func write(_ relation: Relation, _ targets: [Target], gap: String?) -> String {
        write(relation, naming: targets.map(\.written), gap: gap)
    }

    /// A placement quoted back with its targets named as given: one a caller makes up against a shape
    /// no title names, said in words of its own (`below the reference to "Auth" (gap: 16)`).
    public static func written(_ relation: Relation, naming targets: [String], gap: Gap? = nil) -> String {
        write(relation, naming: targets, gap: gap?.written)
    }

    static func write(_ relation: Relation, naming targets: [String], gap: String?) -> String {
        let named = listed(targets)
        let bracket = gap.map { " (\(LanguageKey.gap.rawValue): \($0))" } ?? ""
        switch relation {
        case .direction(let direction):
            return "\(direction.rawValue) \(direction.takesOf ? Word.of.rawValue + " " : "")\(named)\(bracket)"
        case .level(let side):
            let level = "\(Word.level.rawValue) \(Word.with.rawValue)"
            return "\(side == .center ? "" : side.rawValue + " ")\(level) \(named)"
        case .inside: return "\(Word.inside.rawValue) \(named)\(bracket)"
        case .outside: return "\(Word.outside.rawValue) \(named)\(bracket)"
        case .on: return "\(Word.on.rawValue) \(named)"
        }
    }
}

/// A box a placement names, and the part of it, if any.
public struct Target: Sendable, Hashable {
    public enum Box: Sendable, Hashable {
        /// The shape with this title (as written; the caller folds it).
        case title(String)
        /// The shape with this id (as written, after the `#`).
        case id(String)
        /// The shape a path names (`"Payments" > "Checkout"`).
        case path(ShapePath)
        /// `board`: the bounds of every shape the script doesn't move.
        case board
        /// `view`: the part of the board in the window.
        case view
        /// `origin`: the board's point (0, 0), a box with no size.
        case origin

        /// The box a word of the language names.
        static func word(_ word: PlaceWord) -> Box {
            switch word {
            case .board: .board
            case .view: .view
            case .origin: .origin
            }
        }
    }

    public var box: Box
    public var part: Part?

    public init(_ box: Box, part: Part? = nil) {
        self.box = box
        self.part = part
    }

    /// Whether it names a shape (by its title, its id or a path) rather than a word of the language.
    public var isName: Bool {
        switch box {
        case .title, .id, .path: true
        case .board, .view, .origin: false
        }
    }

    /// As a script writes it: `"Hub"`, `"Hub" top-right`, `view top-right`.
    public var written: String {
        let named = switch box {
        case .title(let title): quote(title)
        case .id(let id): ShapeName.id(id).written
        case .path(let path): path.written
        case .board: PlaceWord.board.rawValue
        case .view: PlaceWord.view.rawValue
        case .origin: PlaceWord.origin.rawValue
        }
        return part.map { "\(named) \($0.rawValue)" } ?? named
    }
}

/// A title or text in straight double quotes, escaped as a script writes it.
func quote(_ text: String) -> String {
    var escaped = ""
    for character in text {
        switch character {
        case "\"": escaped += "\\\""
        case "\\": escaped += "\\\\"
        case "\n": escaped += "\\n"
        case "\t": escaped += "\\t"
        default: escaped.append(character)
        }
    }
    return "\"\(escaped)\""
}

/// `"A"`, `"A" and "B"`, `"A", "B" and "C"`.
func listed(_ items: [String]) -> String {
    guard let last = items.last else { return "" }
    return items.count == 1 ? last : "\(items.dropLast().joined(separator: ", ")) \(Word.and.rawValue) \(last)"
}
