import CoreGraphics
import Foundation

/// A shape kind's own data: a plain value, defined by its list of properties (`SchemaDefined`),
/// which is how boards write it and what its JSON Schema says. The kind is stated here, once, and
/// so is its history: how older boards' props become today's (`migrations`, none by default).
public protocol ShapeProps: SchemaDefined, Equatable {
    static var kind: ShapeKind { get }
    /// The steps its props have been through; the count is the version boards record. A new member with a
    /// default takes none. Renaming, removing or changing what boards already hold takes one, at the end:
    /// see `Migration`.
    static var migrations: [Migration] { get }
    /// What boards may still call the kind, from before it was called `kind`; none, by default. They read as they did,
    /// and save it under the name it has now. It stays for good, as a step does. CompositionTests prints the line.
    static var formerly: [ShapeKind] { get }
}

/// Props of shapes that occupy a rectangle. The core's defaults (geometry, hit testing, culling,
/// moving, placing, editing) work from it, so a kind without one (a connector) supplies its own.
public protocol BoxShapeProps: ShapeProps {
    /// Position and size in world coordinates.
    var frame: CGRect { get set }
}

/// One shape, with its props typed. What definitions and plugin code work with.
public struct ShapeRecord<Props: ShapeProps>: Identifiable, Equatable, Sendable {
    public let id: ShapeID
    public var props: Props
    /// What plugins add to the kind: `shape[TitleProperty.self]`.
    var added = AddedValues()
    public init(id: ShapeID = ShapeID(), _ props: Props) {
        self.id = id
        self.props = props
    }
}

extension ShapeRecord where Props: BoxShapeProps {
    public var frame: CGRect {
        get { props.frame }
        set { props.frame = newValue }
    }
}

/// A shape of any kind, as the document stores it.
public struct AnyShapeRecord: Identifiable, Equatable, Sendable {
    public let id: ShapeID
    /// Stored alongside `props` rather than read off them, so a board can keep a shape whose kind
    /// isn't installed (`isOpaque`).
    public let kind: ShapeKind
    public internal(set) var props: any ShapeProps
    /// Where it sits in the stack. Nil until the shape is in a document, which gives it one; only
    /// the document's order changes it (`bringToFront`, `sendToBack`).
    public internal(set) var stackingKey: StackingKey?
    /// What plugins keep about the shape beside its props, each member typed by its key
    /// (`meta[CopiedFrom.self]`). Kept with the shape in its board. Changed, like the props, in a
    /// transaction: `tx.update(id) { $0.meta[Key.self] = value }`.
    public var meta = ShapeMeta()
    /// The values of the properties plugins add to its kind (`record[TitleProperty.self]`).
    var added = AddedValues()
    /// `container`, as plain bits: an `Optional<ShapeID>` field, of a size only the runtime knows
    /// (`UUID` is Foundation's), would make every copy of a record ask the runtime about it, which a
    /// board's every record pays for in a commit that reads them all.
    var containerBits = ContainerBits()

    /// The container on its board it's directly in (a shape of a `ShapeContaining` kind, a frame), as
    /// the board keeps it; nil on the board directly. Structural, as `stackingKey` is: no property, in
    /// no schema, set only in a transaction (`setContainer`, or an insert of a record that comes with
    /// one, `copy(as:container:)`). One that isn't a container the app can use (kept aside, of a kind
    /// not installed or that holds nothing) is kept as written, and the shape counts as on its board
    /// directly: what the core goes by is `CanvasDocument.container(of:containingKinds:)`.
    public internal(set) var container: ShapeID? {
        get { containerBits.id }
        set { containerBits = ContainerBits(newValue) }
    }

    /// Whether it names a container (`container`), read without making an id.
    var namesContainer: Bool { containerBits.isSet }

    public init<P: ShapeProps>(_ shape: ShapeRecord<P>) {
        id = shape.id
        kind = P.kind
        props = shape.props
        added = shape.added
    }

    /// The same shape under another id: its kind, props, added properties and meta, with no place
    /// in a stack yet, and in no container, until something puts it in one. The shapes its props are
    /// bound to or name are left as they are (see `remappingReferences`).
    public func copy(as id: ShapeID = ShapeID()) -> AnyShapeRecord {
        var copy = AnyShapeRecord(id: id, kind: kind, props: props, stackingKey: nil)
        copy.meta = meta
        copy.added = added
        return copy
    }

    /// The same, in `container`: what a paste makes of a shape copied with the container it was in,
    /// the container's id as pasted. An insert takes the container if it's a container on the
    /// transaction's board by then (inserted before it, as back to front puts it) that can take it;
    /// on a board going in with an owner (`insert(_:contents:)`), if it's on that board below it.
    public func copy(as id: ShapeID, container: ShapeID?) -> AnyShapeRecord {
        var copy = copy(as: id)
        copy.container = container
        return copy
    }

    public func typed<P: ShapeProps>(as _: P.Type = P.self) -> ShapeRecord<P>? {
        guard let props = props as? P else { return nil }
        var shape = ShapeRecord(id: id, props)
        shape.added = added
        return shape
    }

    /// The shape's rectangle, if its kind has one.
    public var box: CGRect? {
        get { (props as? any BoxShapeProps)?.frame }
        set {
            guard let newValue, var boxed = props as? any BoxShapeProps else { return }
            boxed.frame = newValue
            props = boxed
        }
    }

    /// Changes it as a shape of `P`: its props and what plugins add to it, its place, container and meta kept. Nothing for a shape of
    /// another kind.
    public mutating func modify<P: ShapeProps>(as _: P.Type, _ body: (inout ShapeRecord<P>) -> Void) {
        guard var shape = typed(as: P.self) else { return }
        body(&shape)
        props = shape.props
        added = shape.added
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.kind == b.kind && a.stackingKey == b.stackingKey && a.containerBits == b.containerBits && a.meta == b.meta
            && a.added == b.added && a.props.isEqual(to: b.props)
    }
}

extension AnyShapeRecord {
    /// This, a record kept from before a commit from outside made `was` into `now` (an undo step's, a kept state's): each part of
    /// it that was as the outside found it is as the outside left it, and each part somebody changed stays as kept. So a card
    /// in a slot that a meeting moved along keeps the slot somebody gave it and loses the place the meeting had it at.
    func takingIn(_ now: AnyShapeRecord, over was: AnyShapeRecord) -> AnyShapeRecord {
        guard self != was, kind == was.kind, now.kind == was.kind else { return self == was ? now : self }
        var merged = self
        func take<V: Equatable>(_ part: WritableKeyPath<AnyShapeRecord, V>) {
            if merged[keyPath: part] == was[keyPath: part] { merged[keyPath: part] = now[keyPath: part] }
        }
        take(\.stackingKey)
        take(\.containerBits)
        take(\.meta)
        take(\.added.kept)
        for key in Set(added.keys).union(was.added.keys).union(now.added.keys)
        where FileValues.same(added[key], was.added[key]) {
            merged.added[key] = now.added[key]
        }
        // The props but the box, whole; then the box a side at a time, as the outside moving it and somebody sizing it both stand.
        var rest = self
        rest.box = was.box
        if rest.props.isEqual(to: was.props) { merged.props = now.props }
        if let mine = box, let then = was.box, let fresh = now.box {
            merged.box = CGRect(x: mine.minX == then.minX ? fresh.minX : mine.minX, y: mine.minY == then.minY ? fresh.minY : mine.minY,
                                width: mine.width == then.width ? fresh.width : mine.width,
                                height: mine.height == then.height ? fresh.height : mine.height)
        }
        return merged
    }
}

/// A shape's container's id, if it has one: a `ShapeID` is two words, so copying, comparing and
/// checking it costs what plain words do.
struct ContainerBits: Equatable, Sendable {
    var id: ShapeID?

    init() {}

    init(_ id: ShapeID?) { self.id = id }

    var isSet: Bool { id != nil }
}

extension ShapeProps {
    fileprivate func isEqual(to other: any ShapeProps) -> Bool { (other as? Self) == self }
}
