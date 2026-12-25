import Canvas
import CanvasRPC
import CoreGraphics
import Foundation

// What the file keeps of a drawing (the contract's Drawings): for each drawing by its name, the board its top went on and
// every shape it made, by id, with the program's key for it and what it last wrote on it (its properties and its place),
// so a program's next pass finds its shapes by key, and anyone can ask what a person changed since (`changes(from:)`).
// Nothing is kept on the shapes. Draw keeps none itself: the plugin that owns drawings does (`DrawRecords`, Drawings'), and
// `apply` and `draw --drawing` read and write through it.

/// One shape as a drawing last wrote it, or as it is now: its kind, its properties (its own and its added values, as the
/// file holds them: `record.propertiesJSON`, less where it is), the board it is on, the container it is in, and its box.
public struct DrawnState: SchemaDefined, Equatable {
    public static let properties = Properties<DrawnState>(definition: "drawn-state") {
        Property("kind", \.kind).required()
        Property("version", \.version)
        Property("added", \.added)
        Property("props", \.props).required()
        Property("board", \.board).required()
        Property("container", \.container)
        Property("box", \.box)
        Property("rows", \.rows)
    }
    public var kind: String
    /// The version of the kind its properties are at, and of each added value that isn't at 0, by key, as a board keeps
    /// them: a later build reads them as it reads a board's before it compares them. Neither, in a record from before
    /// they were kept: taken as today's.
    public var version: Int?
    public var added: [String: Int]?
    public var props: JSONObject
    /// `root`, or the id of the shape that holds the board.
    public var board: String
    public var container: String?
    /// `[x, y, width, height]`, the box it stores, world units; none for a shape with no box (an arrow).
    public var box: [Double]?
    /// The ids of the rows the drawing's own document wrote, by the property that holds them: what a later document takes off
    /// where it writes them no longer. A row a person added isn't among them. Nil for a shape whose document wrote none.
    public var rows: [String: [String]]?

    public init(kind: String, version: Int? = nil, added: [String: Int]? = nil, props: JSONObject, board: String, container: String?, box: [Double]?) {
        self.kind = kind
        self.version = version
        self.added = added
        self.props = props
        self.board = board
        self.container = container
        self.box = box
    }

    public init() { self.init(kind: "", props: [:], board: "", container: nil, box: nil) }

    /// A shape as the file holds it now; nil for one the file doesn't have.
    @MainActor
    public static func of(_ id: ShapeID, in file: CanvasFile, registry: Registry) -> DrawnState? {
        guard let board = file.board(containing: id), let record = file.record(id) else { return nil }
        return of(record, on: board, registry: registry)
    }

    /// A shape as `record` has it, on `board`; nil for one kept aside.
    @MainActor
    public static func of(_ record: AnyShapeRecord, on board: BoardID, registry: Registry) -> DrawnState? {
        guard !record.isOpaque else { return nil }
        var props = record.propertiesJSON ?? [:]
        let schema = KindSchema(registry.schema(for: record.kind) ?? JSONSchema([:]))
        for key in props.keys where schema.holdsPlace(key) { props[key] = nil }
        let codec = registry.boardCodec, added = codec.addedVersions(of: record)
        return DrawnState(kind: record.kind.rawValue, version: codec.version(of: record.kind), added: added.isEmpty ? nil : added, props: props,
                          board: board.description, container: record.container?.description, box: numbers(record.box))
    }

    /// A box as it's kept.
    public static func numbers(_ box: CGRect?) -> [Double]? { box.map { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] } }

    /// How `self` (`shape` now) differs from `wrote`, what a drawing recorded it last wrote (`changes(from:)`).
    ///
    /// An earlier build may have recorded it. A member added since isn't in it, and one renamed has its old name, and
    /// nobody changed either: so where they differ, it's read as a board of that build is, and compared again.
    public func changes(since wrote: DrawnState, of shape: AnyShapeRecord, reading codec: BoardCodec) -> [String] {
        let said = changes(from: wrote)
        return said.isEmpty ? said : changes(from: wrote.read(by: codec, as: shape, comparing: props) ?? wrote)
    }

    /// As this build would have written it, of a shape that is `shape` now; nil where it can't read it, or the shape
    /// turned into another kind. `props` leaves out where a shape is, so its box, or today's place, stands in.
    private func read(by codec: BoardCodec, as shape: AnyShapeRecord, comparing compared: JSONObject) -> DrawnState? {
        guard codec.current(ShapeKind(rawValue: kind)) == shape.kind, let now = shape.propertiesJSON else { return nil }
        var place = now.filter { compared[$0.key] == nil }
        if let box, box.count == 4, place["frame"] != nil { place["frame"] = [[.number(box[0]), .number(box[1])], [.number(box[2]), .number(box[3])]] }
        guard let was = try? codec.decodeRecord(properties: props.merging(place) { own, _ in own }, kind: shape.kind, version: version, added: added ?? [:]) else { return nil }
        var read = self
        read.kind = shape.kind.rawValue
        read.props = (was.propertiesJSON ?? [:]).filter { place[$0.key] == nil }
        if box != nil { read.box = Self.numbers(was.box) }
        return read
    }

    /// What a document says of one of its shapes: each is kept as the run leaves it, the document's own value.
    public struct Said {
        var props: Set<String> = []
        /// The rows it writes, by property, by id.
        var rows: [String: Set<String>] = [:]
        var kind = false, board = false, container = false, x = false, y = false, size = false

        public init() {}
    }

    /// `self`, a shape as a run leaves it, as a drawing keeps it: the base a later run compares three ways. What the
    /// document says (`said`) is kept as it is here. Of the rest, what a person had changed since the drawing wrote it
    /// (`then`; `now`, the shape before the run) and the run left as it was is kept as it was written, so it still reads as
    /// changed. A row of a list with ids is weighed alone, and each number of the box; `carried` is how far the run moved what
    /// holds the shape, which took the shape along.
    public func keeping(_ then: DrawnState, before now: DrawnState, of shape: AnyShapeRecord, reading codec: BoardCodec, said: Said = Said(),
                        carried: CGPoint = .zero) -> DrawnState {
        guard !now.changes(from: then).isEmpty else { return self }
        let then = then.read(by: codec, as: shape, comparing: now.props) ?? then
        // Turned into another kind, by a person and no run: nothing of it is what was written.
        if now.kind != then.kind { return kind == now.kind && !said.kind ? then : self }
        var kept = self
        if !said.board, board == now.board { kept.board = then.board }
        if !said.container, container == now.container { kept.container = then.container }
        if let mine = box, let was = now.box, let wrote = then.box, mine.count == 4, was.count == 4, wrote.count == 4 {
            var box = mine
            let along = [Double(carried.x), Double(carried.y), 0, 0], isSaid = [said.x, said.y, said.size, said.size]
            for index in 0..<4 where !isSaid[index] && abs(mine[index] - along[index] - was[index]) < 0.001 {
                box[index] = wrote[index] + along[index]
            }
            kept.box = box
        }
        let id = { (row: JSONValue) in row["id"]?.stringValue }
        for key in Set(now.props.keys).union(then.props.keys) where now.props[key] != then.props[key] {
            let ours = said.rows[key]
            if ours != nil || props[key] != now.props[key], let after = props[key]?.arrayValue, let was = now.props[key]?.arrayValue,
               let wrote = then.props[key]?.arrayValue, after.contains(where: { id($0) != nil }) {
                let theirs = Dictionary(was.compactMap { row in id(row).map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
                let written = Dictionary(wrote.compactMap { row in id(row).map { ($0, row) } }, uniquingKeysWith: { first, _ in first })
                kept.props[key] = .array(after.compactMap { row in
                    guard let id = id(row), ours?.contains(id) != true, theirs[id] == row else { return row }
                    return written[id]
                })
            } else if props[key] == now.props[key], !said.props.contains(key) {
                kept.props[key] = then.props[key]
            }
        }
        return kept
    }

    /// How `self` (a shape now) differs from `before`, both as this build writes them: `moved`, `resized`, `frame` (another
    /// container), `board`, `kind`, and each property whose value differs, by name, in that order and each once.
    public func changes(from before: DrawnState) -> [String] {
        var said: [String] = []
        if kind != before.kind { said.append("kind") }
        if board != before.board { said.append("board") }
        if container != before.container { said.append("frame") }
        if let now = box, let then = before.box, now.count == 4, then.count == 4 {
            if now[0] != then[0] || now[1] != then[1] { said.append("moved") }
            if now[2] != then[2] || now[3] != then[3] { said.append("resized") }
        } else if (box == nil) != (before.box == nil) {
            said.append("moved")
        }
        for key in Set(props.keys).union(before.props.keys).sorted() where props[key] != before.props[key] { said.append(key) }
        return said
    }
}

/// A place a document said of a pill (`place.pill`).
public struct DrawnPlace: SchemaDefined, Equatable {
    public static let properties = Properties<DrawnPlace>(definition: "drawn-place") {
        Property("at", \.at)
        Property("in", \.in)
    }
    /// `[x, y]`, where the pill's box starts from the top-left of what holds it; none where the document said no place.
    public var at: [Double]?
    /// The id of the container it said; none for the board.
    public var `in`: String?

    public init(at: [Double]?, in holder: String?) {
        self.at = at
        self.in = holder
    }

    public init() { self.init(at: nil, in: nil) }
}

/// What a drawing made, as the file keeps it: the board its top went on, and each shape it made by its id (a shape the file
/// no longer holds too: what the drawing made that is gone), with the program's key and what the drawing last wrote.
public struct DrawingRecord: SchemaDefined, Equatable {
    public struct Shape: SchemaDefined, Equatable {
        public static let properties = Properties<Shape>(definition: "drawn-shape") {
            Property("key", \.key).required()
            Property("wrote", \.wrote).required()
            Property("said", \.said)
            Property("gave", \.gave)
        }
        public var key: String
        public var wrote: DrawnState
        /// Where the document said a pill goes, the last time it said: what tells a place it says now from one it said already,
        /// which leaves the pill where the file has it. Nil for any other shape.
        public var said: DrawnPlace?
        /// The properties the document gave a node, by key: what a later document that gives one no longer takes off again.
        public var gave: [String]?

        public init(key: String, wrote: DrawnState) {
            self.key = key
            self.wrote = wrote
        }

        public init() { self.init(key: "", wrote: DrawnState()) }
    }

    public static let properties = Properties<DrawingRecord>(definition: "drawing") {
        Property("board", \.board).required()
        Property("shapes", \.shapes).required()
    }

    /// `root`, or the id of the shape that holds the board.
    public var board: String
    /// By id.
    public var shapes: [String: Shape]

    public init(board: String, shapes: [String: Shape] = [:]) {
        self.board = board
        self.shapes = shapes
    }

    public init() { self.init(board: "") }

    /// The id of the shape a key names, among those the drawing made.
    public var idsByKey: [String: ShapeID] {
        var ids: [String: ShapeID] = [:]
        for (id, shape) in shapes { if let uuid = UUID(uuidString: id) { ids[shape.key] = ShapeID(uuid) } }
        return ids
    }
}

/// How drawings are kept: read a drawing by its name (nil for one the file hasn't), write one (nil takes it off), and list
/// every name. Only the sugar makes one (`registrar.drawRecords`).
@MainActor
public struct DrawRecording {
    let read: @MainActor (String, CanvasFile) -> DrawingRecord?
    let write: @MainActor (String, DrawingRecord?, inout Transaction) -> Void
    let names: @MainActor (CanvasFile) -> [String]
    let isKeptAside: @MainActor (CanvasFile) -> Bool

    /// Why no drawing of the file's can be read or written, where it holds them in a form this build can't use: a drawing it has
    /// would seem new, and be drawn again beside itself each time. Nil where they can.
    func unreadable(in file: CanvasFile) -> (reason: String, message: String, hint: String)? {
        guard isKeptAside(file) else { return nil }
        return ("drawings_unreadable", "this app can't read what the file keeps of its drawings (a newer one may have written it), so it can't tell what is drawn already",
                "draw with the app that wrote it")
    }
}

/// What keeps drawings: at most one plugin.
public enum DrawRecords {}

extension DrawRecords: KeyedExtensionPoint {
    public typealias Contribution = DrawRecording
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of _: DrawRecording, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: label)] }
    public static func summary(of _: DrawRecording, for _: ShapeTarget) -> String { label }
    static let label = "draw records"
}

extension PluginRegistrar {
    /// Keeps drawings for `canvas apply` and `canvas draw --drawing`: `read` a drawing by name from a file, `write` one (or
    /// nil, none) in a transaction, list the `names` a file has, and say whether the file holds them in a form this build can't
    /// use (`isKeptAside`, by default never: for a file value, `file.keptFileValues` has its key). Then both are refused.
    public mutating func drawRecords(read: @escaping @MainActor (String, CanvasFile) -> DrawingRecord?,
                                     write: @escaping @MainActor (String, DrawingRecord?, inout Transaction) -> Void,
                                     names: @escaping @MainActor (CanvasFile) -> [String],
                                     isKeptAside: @escaping @MainActor (CanvasFile) -> Bool = { _ in false }) {
        contribute(DrawRecording(read: read, write: write, names: names, isKeptAside: isKeptAside), to: DrawRecords.self)
    }
}

extension Registry {
    /// What keeps drawings, if a plugin does.
    @MainActor var drawRecording: DrawRecording? { contributions(to: DrawRecords.self).first?.value }
}

extension BoardID {
    /// A board as a record writes it, `root` or its owner's id, read back.
    init?(recorded text: String) {
        if text == BoardID.root.description { self = .root; return }
        guard let uuid = UUID(uuidString: text) else { return nil }
        self = BoardID(owner: ShapeID(uuid))
    }
}
