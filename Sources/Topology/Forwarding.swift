import Canvas
import CoreGraphics

// Stand-ins: shapes that stand for other shapes, so that an edge into one is an edge into what it
// stands for. A kind says its shapes stand in (`x.standsIn { … }`) and what each stands for, as its
// record names it or as is provided later; Topology forwards every edge another shape carries
// through them (`EdgeView.resolved`, what every read gives by default) and knows nothing more of
// why: no kind, no publicness, no query. A kind may also say how one of its shapes is made to stand
// for a given shape (`makes:`), so a plugin that makes shapes by name rather than by a gesture (the
// command line's `draw`) can put one beside what points at it (`registry.standIns`).

/// What a stand-in stands for, as its record says.
public enum Forwarding: Hashable, Sendable {
    /// The shapes its record names, in order: on any board, or gone.
    case shapes([ShapeID])
    /// One part of one shape its record names (a row that stands alone: an endpoint), on any board, or gone: it stands for
    /// the shape, and an edge into it reaches that part, unless the edge names a part itself.
    case row(ShapeID, PartID)
    /// Whatever was last provided for it under this key, which its record holds (a question it
    /// asks): nothing until an answer for that key comes.
    case provided(ForwardingKey)
}

extension Forwarding {
    /// The one shape a record that names shapes names (once, or several times over): what a reader that
    /// treats a direct stand-in as the shape it names reads it as, whether or not it may stand for it now.
    /// Nil for one that stands for what's provided, and one that names none, or several.
    public var onlyShape: ShapeID? {
        if case .row(let shape, _) = self { return shape }
        guard case .shapes(let named) = self, let first = named.first, named.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// The shapes its record names, for one that names them (`shapes`, `row`); nil for one that stands for what's provided.
    public var named: [ShapeID]? {
        switch self {
        case .shapes(let named): named
        case .row(let shape, _): [shape]
        case .provided: nil
        }
    }

    /// The part a stand-in for a row reaches; nil for every other.
    public var part: PartID? {
        if case .row(_, let part) = self { part } else { nil }
    }
}

/// What a stand-in that stands for what's provided asks, as its record says: an answer counts only
/// for the key the record holds now.
public struct ForwardingKey: Hashable, Sendable {
    public let raw: String
    public init(_ raw: String) { self.raw = raw }
}

/// Whether a stand-in may stand for a shape: pure, of that shape's record (never another shape,
/// geometry, a service or the time, and never where a box is), and safe on any thread, so what a
/// stand-in stands for can be worked out off the main actor (`TopologyIndex.preparer()`).
public typealias ForwardAdmission = @Sendable (_ target: AnyShapeRecord) -> Bool

/// Makes a kind's admission from the registry, once for an index (the registry never changes): what
/// it needs of the registry (the kinds whose every shape is public) is read here, so the admission
/// reads only the record.
public typealias ForwardAdmissionMaker = @MainActor (_ registry: Registry) -> ForwardAdmission

/// What a stand-in stands for, from its record: pure, as an `EdgeEmitter` is of its carrier's (never
/// another shape, geometry, a service or the time, and never where a box is). Nil: nothing.
public typealias ForwardingRule = @MainActor (_ record: AnyShapeRecord, _ registry: Registry) -> Forwarding?

/// How a stand-in stands for its shapes now (`TopologyIndex.forwarding(of:)`).
public enum ForwardingState: Hashable, Sendable {
    /// It isn't a stand-in (or not on a board the editor can show), or its record names nothing.
    case none
    /// Its record names what it stands for: these, those of them it may stand for, in order.
    case record([ShapeID])
    /// It stands for what was provided for the key its record holds: these.
    case provided([ShapeID])
    /// It stands for what's provided, and nothing has been for the key its record holds now.
    case pending
}

/// How a stand-in kind makes one of its shapes stand for a given shape: from the shape its tool
/// places (`blank`, in no document), the shape it's made to stand for and what to call it there (what
/// a person picking it would have been shown, the shape's name). Nil: it can't.
public typealias ForwardingMaker = @MainActor (_ blank: AnyShapeRecord, _ target: ShapeID, _ label: String) -> AnyShapeRecord?

/// `ForwardingMaker` for a part of a shape (a row that stands alone: an endpoint): from the shape its tool places, the shape and
/// the part it's made to stand for, and what to call it there (the row's name). Nil: it can't.
public typealias ForwardingRowMaker = @MainActor (_ blank: AnyShapeRecord, _ target: PartAddress, _ label: String) -> AnyShapeRecord?

/// Where a stand-in put down by name sits, from the shape it stands for: what a kind that shows where that shape is
/// beside its name (a pill's "Alpha › Beta") works it out from (`standsIn(seats:)`, `StandIns.seat`).
public enum StandInSeat: Sendable, Equatable {
    /// In the file: in `container` (a frame), else directly on `board`. The kind reads the file to say where its shape is.
    case file(container: ShapeID?, board: BoardID)
    /// As a script wrote it, where there's no file to read (a measure): the names of the containers the shape it stands for
    /// is inside, outermost first, and of those where it sits; `opening`, the names among them that a board of the open file
    /// is known to be owned by (a subboard's), which a place says in its own weight; `root`, what the open file calls its top
    /// board (the host's name for it), which a place led by the top board says: empty where there's no file, or it has none.
    /// `shared`, when the writer knows which containers are one shape and not only called alike (an untitled frame is "Frame"
    /// whichever it is), is how many of the first of `shape` and `seat` are the same containers; nil: those the names agree on.
    /// For a stand-in for a row, `shape` ends with what a path calls the shape the row is in, as its place does.
    case written(shape: [String], seat: [String], opening: StandInOpening = StandInOpening(), root: String = "", shared: Int? = nil)
}

/// Which containers of a written seat open a board (a subboard), by where each is in `shape` and in `seat`: by place and not
/// by name, as a frame may be called as the card around it is.
public struct StandInOpening: Sendable, Equatable {
    public var shape: Set<Int>
    public var seat: Set<Int>

    public init(shape: Set<Int> = [], seat: Set<Int> = []) {
        (self.shape, self.seat) = (shape, seat)
    }
}

/// How a stand-in kind's shape, made to stand for a shape (`ForwardingMaker`), takes where it sits: it shows where that shape
/// is beside its name, and is fitted to it. `context` reads the file, with the editor's services.
public typealias ForwardingSeating = @MainActor (_ record: inout AnyShapeRecord, _ seat: StandInSeat, _ context: ShapeContext) -> Void

/// How large a stand-in shows what it stands for whole (`StandIns.showCard`).
public enum StandInScale: Sendable, Equatable {
    /// At the scale it holds.
    case held
    /// At the one its kind first gives one.
    case first
    /// In a box this large, in the proportions of what it stands for.
    case fitting(CGSize)
}

/// How a kind's stand-in shows what it stands for whole, under its name (a reference's mirror), where the kind has such a look (`standsIn(card:)`).
@MainActor
public struct StandInCard<Props> {
    /// The property that says which look one has, and those that say more of this one (its scale).
    let look: String, also: [String]
    /// The look one has that isn't the plain one, in a word; nil for the plain.
    let shown: (Props) -> String?
    /// Gives one this look, told the size of what it stands for and at what scale: the frame it's laid out in. Nil, changing
    /// nothing, for one that can't have it.
    let show: (_ props: inout Props, _ size: CGSize, _ scale: StandInScale) -> CGRect?
    /// Gives one the plain look.
    let hide: (inout Props) -> Void

    public init(look: String, also: [String] = [], shown: @escaping @MainActor (Props) -> String?,
                show: @escaping @MainActor (_ props: inout Props, _ size: CGSize, _ scale: StandInScale) -> CGRect?, hide: @escaping @MainActor (inout Props) -> Void) {
        (self.look, self.also, self.shown, self.show, self.hide) = (look, also, shown, show, hide)
    }

    /// The same of a record of the kind.
    func erased(_ read: @escaping @MainActor (AnyShapeRecord) -> Props?, _ write: @escaping @MainActor (Props, inout AnyShapeRecord) -> Void) -> StandInCard<AnyShapeRecord> {
        StandInCard<AnyShapeRecord>(look: look, also: also, shown: { read($0).flatMap(shown) }, show: { record, size, scale in
            guard var props = read(record), let frame = show(&props, size, scale) else { return nil }
            write(props, &record)
            return frame
        }, hide: { record in
            guard var props = read(record) else { return }
            hide(&props)
            write(props, &record)
        })
    }
}

/// A kind's stand-in rule, as `standsIn` says it. Only the sugar makes one.
@MainActor
public struct StandIn {
    let admitting: ForwardAdmissionMaker
    let forward: ForwardingRule
    /// What a shape must be for this kind to stand for it, in a word (`public`): said for a person
    /// (`only a public shape`, `make it public`), never read.
    let needs: String?
    /// How one is made to stand for a shape, if the kind says.
    let make: ForwardingMaker?
    /// How one is made to stand for a part of a shape (a row that stands alone), if the kind says.
    var makeRow: ForwardingRowMaker? = nil
    /// How one so made shows where its shape is, from where it sits, if the kind says.
    let seat: ForwardingSeating?
    /// How a shape is made something the kind may stand for, if the kind says (opaque to Topology).
    let fulfil: (@MainActor (_ record: inout AnyShapeRecord, _ registry: Registry) -> Bool)?
    /// What one calls what it stands for, if the kind says.
    let calls: (@MainActor (_ record: AnyShapeRecord, _ registry: Registry) -> String?)?
    /// How one shows what it stands for whole, if the kind says.
    var card: StandInCard<AnyShapeRecord>? = nil
}

/// The kinds whose shapes stand in for others: at most one rule per kind.
public enum EdgeForwarding {}

extension EdgeForwarding: KeyedExtensionPoint {
    public typealias Contribution = StandIn
    public static var owner: PluginID { .topology }
    public static func uniqueKeys(of _: StandIn, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: StandIn, for target: ShapeTarget) -> String { "stands in → \(target)" }
}

extension Registry {
    /// Each kind's stand-in rule, for the kinds that have one. Worked out on each call: keep it (the
    /// index does).
    func standInRules() -> [ShapeKind: StandIn] { contributionByKind(to: EdgeForwarding.self) }

    /// Each stand-in kind's admission, made from its rule once for the registry (`memo`): what a reader
    /// of many shapes asks again and again, and what reads a shape on any thread.
    var standInAdmissions: [ShapeKind: ForwardAdmission] {
        memo(StandInAdmissionsKey()) { standInRules().mapValues { $0.admitting(self) } }
    }
}

/// The key `standInAdmissions` is kept under.
private struct StandInAdmissionsKey: Hashable {}

extension ShapeRegistrar {
    /// This kind's shapes stand in for other shapes: an edge another shape carries that ends at one
    /// ends instead at each shape it stands for (`EdgeView.resolved`; the copies name it in their
    /// `origin`), and a `stands-for` edge goes from it to each (`StandingEdge`): as many as it stands
    /// for, read as they're asked for, never kept. `forward` says what one stands for, from its
    /// record, pure; it stands for those of them, in order and each once, that are on a board the
    /// editor can show, aren't kept aside, aren't stand-ins themselves (one hop), and the admission
    /// `admitting` makes takes (made once from the registry, and read on any thread). While it stands
    /// for nothing, an edge into it stays an edge into it.
    ///
    /// `makes` says how a shape of the kind is made to stand for a given shape, which a plugin that
    /// puts shapes down by name (the command line's `draw`) asks of it: it's given the props the
    /// kind's tool places, the shape to stand for and the name to show for it, and leaves them as the
    /// kind's own writers would (fitted too, as a pick is), so that `forward` then says what it
    /// stands for. A kind with it is made by `registry.standIns` (it needs a tool that places it),
    /// and only for a shape `admitting` takes; `needs` says in a word what a shape must be for that
    /// (`public`), for a message to a person that a shape can't be stood for.
    ///
    /// `fulfilling` makes a shape something the kind may stand for, if the kind says how
    /// (References': make it public): it changes the record it's given and says whether it did what
    /// `admitting` then needs; `StandIns.fulfil` runs it on a copy and keeps it only if `admitting`
    /// then takes the shape. Topology learns nothing of what it does.
    ///
    /// `calls` says what a shape of the kind calls what it stands for (the label a direct one keeps,
    /// the words of a query one), which outlives the shape: a pill whose shape is gone keeps its name.
    ///
    /// `seats` says how a shape `makes` made shows where the shape it stands for is, from where it sits
    /// (`StandInSeat`), and leaves its props in step as the kind's writers would (fitted to it as a pick
    /// from a list is): what a plugin that puts one down asks when the name it shows is another shape's
    /// too (`StandIns.seat`).
    ///
    /// `card` is the kind's look that shows what one stands for whole (`StandInCard`), and the properties that say so, for a plugin
    /// that puts one down and knows how large what it stands for is (`StandIns.showCard`).
    public mutating func standsIn(admitting: @escaping ForwardAdmissionMaker = { _ in { _ in true } },
                                  needs: String? = nil,
                                  fulfilling: (@MainActor (_ record: inout AnyShapeRecord, _ registry: Registry) -> Bool)? = nil,
                                  calls: (@MainActor (_ shape: ShapeRecord<Definition.Props>, _ registry: Registry) -> String?)? = nil,
                                  makes: (@MainActor (_ props: inout Definition.Props, _ target: ShapeID, _ label: String) -> Void)? = nil,
                                  makesRow: (@MainActor (_ props: inout Definition.Props, _ target: PartAddress, _ label: String) -> Void)? = nil,
                                  seats: (@MainActor (_ props: inout Definition.Props, _ seat: StandInSeat, _ context: ShapeContext) -> Void)? = nil,
                                  card: StandInCard<Definition.Props>? = nil,
                                  _ forward: @escaping @MainActor (_ shape: ShapeRecord<Definition.Props>, _ registry: Registry) -> Forwarding?) {
        var make: ForwardingMaker?
        if let makes {
            make = { blank, target, label in
                guard var shape = blank.typed(as: Definition.Props.self) else { return nil }
                makes(&shape.props, target, label)
                return AnyShapeRecord(shape)
            }
        }
        var makeRow: ForwardingRowMaker?
        if let makesRow {
            makeRow = { blank, target, label in
                guard var shape = blank.typed(as: Definition.Props.self) else { return nil }
                makesRow(&shape.props, target, label)
                return AnyShapeRecord(shape)
            }
        }
        var seat: ForwardingSeating?
        if let seats {
            seat = { record, place, context in
                guard var shape = record.typed(as: Definition.Props.self) else { return }
                seats(&shape.props, place, context)
                record = AnyShapeRecord(shape)
            }
        }
        var erasedCalls: (@MainActor (AnyShapeRecord, Registry) -> String?)?
        if let calls {
            erasedCalls = { record, registry in record.typed(as: Definition.Props.self).flatMap { calls($0, registry) } }
        }
        contribute(StandIn(admitting: admitting, forward: { record, registry in
            record.typed(as: Definition.Props.self).flatMap { forward($0, registry) }
        }, needs: needs, make: make, makeRow: makeRow, seat: seat, fulfil: fulfilling, calls: erasedCalls, card: card?.erased({ $0.typed(as: Definition.Props.self)?.props }) { props, record in
            guard var shape = record.typed(as: Definition.Props.self) else { return }
            shape.props = props
            record = AnyShapeRecord(shape)
        }), to: EdgeForwarding.self)
    }
}

// MARK: Reading the rules

/// The registry's stand-ins, read by whatever puts shapes down by name rather than by a gesture:
/// which kinds stand in, what a record says one stands for, and which of them can be made to stand
/// for a given shape, and how. Made once (`registry.standIns`, worked out on each call): the
/// registry never changes.
@MainActor
public struct StandIns {
    private let rules: [ShapeKind: StandIn]
    private let registry: Registry

    init(_ registry: Registry) {
        self.registry = registry
        rules = registry.standInRules()
    }

    /// Each kind's admission, made once a registry (`Registry.standInAdmissions`), and only once one is asked.
    private var admissions: [ShapeKind: ForwardAdmission] { registry.standInAdmissions }

    /// The kinds whose shapes stand in for others.
    public var kinds: Set<ShapeKind> { Set(rules.keys) }

    /// Whether any kind stands in.
    public var isEmpty: Bool { rules.isEmpty }

    /// What a record says it stands for (the kind's rule, which is pure: no other shape is read); nil
    /// for a shape of a kind that doesn't stand in, or one standing for nothing.
    public func forwarding(of record: AnyShapeRecord) -> Forwarding? {
        guard !record.isOpaque, let rule = rules[record.kind] else { return nil }
        return rule.forward(record, registry)
    }

    /// The one shape a direct stand-in's record names (`Forwarding.onlyShape`), whether or not it may
    /// stand for it now: nil for a shape of a kind that doesn't stand in, one that stands for what's
    /// provided, and one that names none or several. Of a record, so a run's own shapes, which no index
    /// holds yet, read as the file's do.
    public func directTarget(of record: AnyShapeRecord) -> ShapeID? { forwarding(of: record)?.onlyShape }

    /// The kinds that can be made to stand for a given shape (`standsIn(makes:)`), in plugin order:
    /// those a tool places, since it's from what the tool places that one is made.
    public var makers: [ShapeKind] {
        registry.contributions(to: EdgeForwarding.self).compactMap { rule in
            guard rule.value.make != nil, case .kind(let kind) = rule.target, registry.placement(for: kind) != nil else { return nil }
            return kind
        }
    }

    /// Whether a stand-in of `kind` may stand for `target`: the kind's admission, and what stands for
    /// no shape whatever (one kept aside, or a stand-in: one hop).
    public func admits(_ kind: ShapeKind, _ target: AnyShapeRecord) -> Bool {
        guard let admits = admissions[kind], !target.isOpaque, rules[target.kind] == nil else { return false }
        return admits(target)
    }

    /// What a shape must be for a stand-in of `kind` to stand for it, in a word (`public`), for a
    /// message; nil if the kind doesn't say.
    public func needs(_ kind: ShapeKind) -> String? { rules[kind]?.needs }

    /// Makes `target` something a stand-in of `kind` may stand for, if the kind says how
    /// (`standsIn(fulfilling:)`): true when `admits(kind, target)` holds afterward. `target` is changed
    /// only when this returns true, and only by the kind's `fulfilling`. A shape already admitted is
    /// left as it is (true). It doesn't ask leave to write: its caller does, with the transaction.
    public func fulfil(_ kind: ShapeKind, _ target: inout AnyShapeRecord) -> Bool {
        guard rules[kind] != nil else { return false }
        if admits(kind, target) { return true }
        guard let fulfil = rules[kind]?.fulfil else { return false }
        var made = target
        guard fulfil(&made, registry), admits(kind, made) else { return false }
        target = made
        return true
    }

    /// What a stand-in calls what it stands for: the label a direct one keeps, the words of a query
    /// one; nil for a shape of a kind that doesn't stand in or doesn't say, or one calling it nothing.
    public func calls(_ standIn: AnyShapeRecord) -> String? {
        guard !standIn.isOpaque, let rule = rules[standIn.kind] else { return nil }
        return rule.calls?(standIn, registry)
    }

    /// A new shape of `kind` that stands for `target`, called `label` there, in no document: what the
    /// kind's tool places (at the origin), made to stand for it by the kind (`makes`), then put in step
    /// as writing its properties would (`DerivedProps`, so a pill's width fits its label). Nil for a
    /// kind that can't be made to (`makers`). It doesn't ask `admits`: whoever puts it down does.
    public func make(_ kind: ShapeKind, standingFor target: ShapeID, label: String) -> AnyShapeRecord? {
        guard let make = rules[kind]?.make, let placement = registry.placement(for: kind),
              var made = make(placement.shape(at: .zero), target, label) else { return nil }
        if let properties = made.propertiesJSON, let derived = try? registry.shape(made, setting: properties) { made = derived }
        return made
    }

    /// A new shape of `kind` that stands for the part `row` of `target` (a row that stands alone: an endpoint), called `label`
    /// there, as `make(_:standingFor:label:)` makes one for a shape; nil for a kind that can't (`standsIn(makesRow:)`).
    public func make(_ kind: ShapeKind, standingFor target: ShapeID, row: PartID, label: String) -> AnyShapeRecord? {
        guard let makeRow = rules[kind]?.makeRow, let placement = registry.placement(for: kind),
              var made = makeRow(placement.shape(at: .zero), PartAddress(target, part: row), label) else { return nil }
        if let properties = made.propertiesJSON, let derived = try? registry.shape(made, setting: properties) { made = derived }
        return made
    }

    /// Whether a stand-in of `kind` can be made to stand for a row (`standsIn(makesRow:)`).
    public func makesRows(_ kind: ShapeKind) -> Bool { rules[kind]?.makeRow != nil }

    /// A stand-in `make` made, told where it sits (`StandInSeat`): its kind shows where the shape it stands for is,
    /// beside its name, and leaves it in step as its own writers do (`standsIn(seats:)`; not derived again, which would
    /// take a pill fitted to its place for one placed at the tool's width). What a plugin that puts one down asks when
    /// the name it shows is another shape's too. A kind that doesn't say leaves it as it is.
    public func seat(_ record: inout AnyShapeRecord, at seat: StandInSeat, in context: ShapeContext) {
        guard !record.isOpaque, let seats = rules[record.kind]?.seat else { return }
        seats(&record, seat, context)
    }

    /// The properties of a stand-in of `kind` that say how it shows what it stands for: which look it has, and those that say more of
    /// the one that shows it whole (`standsIn(card:)`); nil for a kind with no such look.
    public func cardKeys(_ kind: ShapeKind) -> (look: String, also: [String])? { rules[kind]?.card.map { ($0.look, $0.also) } }

    /// The look of a stand-in that shows what it stands for whole, in a word (`mirror`); nil for one that shows its name.
    public func card(_ record: AnyShapeRecord) -> String? { record.isOpaque ? nil : rules[record.kind]?.card?.shown(record) }

    /// Has a stand-in show what it stands for, `size` there, whole, at `scale`.
    /// The frame it's laid out in, its own box where it was; nil, with nothing changed, where it can't (a pill for a row).
    public func showCard(_ record: inout AnyShapeRecord, of size: CGSize, at scale: StandInScale) -> CGRect? {
        record.isOpaque ? nil : rules[record.kind]?.card?.show(&record, size, scale)
    }

    /// Has a stand-in show its name again.
    public func hideCard(_ record: inout AnyShapeRecord) {
        guard !record.isOpaque else { return }
        rules[record.kind]?.card?.hide(&record)
    }
}

/// The edge from a shape whose words link to another (a page's link to a file, the lines it pulls from a note) to what they name.
/// Declared here, where whatever says such edges and whatever lights them both reach it: a source emits it, and no plugin writes
/// another's id.
public enum LinkEdge {}

extension LinkEdge: EdgeType {
    public static let id: EdgeTypeID = "page-link"
    public static let summary: String? = "from a page to each file or note its words link to or pull from"
}

extension Registry {
    /// The stand-ins, read: worked out on each call, so keep it.
    @MainActor public var standIns: StandIns { StandIns(self) }
}

/// The edge from a stand-in to each shape it stands for: Topology's own, so no plugin writes
/// another's id. In the resolved view only, carried by the stand-in in the slot of the same name,
/// which no source may emit into.
public enum StandingEdge {}

extension StandingEdge: EdgeType {
    public static let id: EdgeTypeID = "stands-for"
    public static let summary: String? = "from a shape to each shape it stands for"
    /// The slot standing edges are in, named as the type is: an edge a source emits in it, or of
    /// this type, is dropped (`EdgeSink.emit`).
    public static var slot: String { id.rawValue }
}
