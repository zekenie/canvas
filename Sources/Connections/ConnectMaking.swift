import Canvas
import CoreGraphics
import Draw
import Geometry
import Selection

// What ⌘L's list offers to make, when what's typed isn't there: a shape (a class with the method typed, a table), or a row of a shape
// that is (a method of a class). A kind says what its connections may go on to that isn't there yet (`ConnectMakings`, a kit's switch:
// a file with the kit off is offered nothing), and the list has it under what is there. A pick makes it, beside the row the list was
// opened on, or where a port's drag let go, and joins it as a pick of a shape that was there is joined (the source's kind's own plan
// and the release's list, `ConnectPicks`, `ConnectionMade`), in one step named for what's made. Connections names no such kind.

/// One thing the list offers to make and join.
public struct ConnectMaking {
    /// What it is and what it's called, as the list says it: "New class RefundsService".
    public var title: String
    /// What more is made, at the line's end: "with create".
    public var detail: String?
    /// The symbol of the kind it is.
    public var symbol: String?
    /// The undo step, the thing made and its connection: "New Class".
    public var step: String
    public var made: Made
    /// Whether the words typed are the whole of what it makes: its name, as a thing of its kind is called (a class `Order`, a table
    /// `orders`), or a call written out (`Order.create`). It then comes before what only says them, unless they are the beginnings of
    /// longer words there (`Pay` of `PaymentsGateway`), which is a search.
    public var isWhole = false
    /// Whether a drag let go on nothing makes it at once, with no list, where it's the only thing there is to make.
    public var isMadeAtOnce = false
    /// How far from what it's joined to a shape made stands (nil: `PlacingStyle.pillReach`): further where the connection says words.
    public var reach: CGFloat?
    /// Whether a shape made belongs with the one it's joined to (the next state of a machine): it stays in what holds that one, which
    /// grows for it. One that doesn't goes past the edge where there's no room.
    public var staysWithSource = false
    /// What has the keyboard once it's made and joined (a class's method, edited on), and once a list the connection's release opened
    /// is done with. Nil gives it back to where the list was opened from, as a pick of a shape that was there does.
    public var goesOn: (@MainActor (ConnectEnd, CanvasEditor) -> Void)?

    /// What is made.
    public enum Made {
        /// A shape, as `placement` makes one at its size, and the row of it the connection ends at, nil for the shape as a whole.
        case shape(Placement, at: PartID?)
        /// A row of a shape that's there, on any board of the file: the shape's record with the row put in.
        case row(PartID, of: ShapeID, adding: @MainActor (inout AnyShapeRecord) -> Void)
    }

    public init(title: String, detail: String? = nil, symbol: String? = nil, step: String, made: Made, isWhole: Bool = false,
                isMadeAtOnce: Bool = false, goesOn: (@MainActor (ConnectEnd, CanvasEditor) -> Void)? = nil) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.step = step
        self.made = made
        self.isWhole = isWhole
        self.isMadeAtOnce = isMadeAtOnce
        self.goesOn = goesOn
    }
}

/// What a kind says the words typed call, of what is there: a shape (`Stripe`, `Order`), or a row of one (`Stripe.POST /v1/refunds`,
/// `self.create`).
public struct ConnectCalled {
    /// What is looked for besides the words typed, as the list says a row that's there (`RefundsService.create` for
    /// `RefundsService::create(order)`); nil where the words say no more.
    public var words: String?
    /// What a row is called on, as typed (`Order` of `Order.create`); nil for a name alone.
    public var owner: String?
    /// The shapes called so: those the words name as a whole (`Stripe` of `Stripe API`), or the one whose row is called; none for a name
    /// nothing has.
    public var shapes: [ShapeID]
    /// Of one of them, the row called; nil where it is the shape as a whole that's called.
    public var row: String?
    /// Whether the row's name is all there is to it: the call goes on past it (`create(`), so only a row called so is called.
    public var isFinished: Bool

    public init(words: String? = nil, owner: String? = nil, shapes: [ShapeID], row: String? = nil, isFinished: Bool = false) {
        self.words = words
        self.owner = owner
        self.shapes = shapes
        self.row = row
        self.isFinished = isFinished
    }
}

/// What ⌘L's list, opened on a shape of one kind or a row of one, offers to make for the words typed ("" for none yet), and what those
/// words call a thing that's there.
public struct ConnectMakingsContribution {
    let called: @MainActor (_ words: String, _ from: ConnectEnd, CanvasEditor) -> ConnectCalled?
    let makings: @MainActor (_ words: String, _ from: ConnectEnd, CanvasEditor) -> [ConnectMaking]
}

/// At most one contribution a kind. A kind with none is offered only what's there, and a drag from it let go on nothing draws nothing.
public enum ConnectMakings {}

extension ConnectMakings: KeyedExtensionPoint {
    public typealias Contribution = ConnectMakingsContribution
    public static var owner: PluginID { .ports }
    public static func uniqueKeys(of _: ConnectMakingsContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: ConnectMakingsContribution, for target: ShapeTarget) -> String { "connect makings" + (target == .any ? "" : " → \(target)") }
}

extension ConnectMakings: KitSwitched {}

extension ShapeRegistrar {
    /// What ⌘L's list, opened on a shape of this kind or a row of one, offers to make and join, best first, for the words typed (""
    /// while none are), never what is there already by that name. A port's drag from one let go on nothing opens the list there.
    /// `called` is what those words call of what is there (`ConnectCalled`): the shape or row called so comes first, whatever else begins
    /// as the words do, and a call written out finds what it calls however it's said. Nil for words that call nothing. A making says
    /// whether the words are the whole of it (`ConnectMaking.isWhole`): those come right after what is called, the others after what
    /// says every word.
    public mutating func connectMakings(called: @escaping @MainActor (_ words: String, _ from: ConnectEnd, CanvasEditor) -> ConnectCalled? = { _, _, _ in nil },
                                        _ makings: @escaping @MainActor (_ words: String, _ from: ConnectEnd, CanvasEditor) -> [ConnectMaking]) {
        contribute(ConnectMakingsContribution(called: called, makings: makings), to: ConnectMakings.self)
    }
}

extension PluginRegistrar {
    /// The same for a kind another plugin registers (`ShapeRegistrar.connectMakings`): what joins a shape of it may be another plugin's to say.
    /// Switched off with this plugin's kit, not the kind's.
    public mutating func connectMakings<P: ShapeProps>(_: P.Type, _ makings: @escaping @MainActor (_ words: String, _ from: ConnectEnd, CanvasEditor) -> [ConnectMaking]) {
        contribute(ConnectMakingsContribution(called: { _, _, _ in nil }, makings: makings), to: ConnectMakings.self, for: .kind(P.kind))
    }
}

extension CanvasEditor {
    /// What can be made from `source`, for the words typed: its kind's, while the kit it's in is on and the board takes shapes.
    func connectMakings(_ words: String, from source: ConnectEnd) -> [ConnectMaking] {
        guard makesFromConnections(source.shape) else { return [] }
        return document[source.shape].flatMap { contributions(to: ConnectMakings.self, for: $0.kind).first }?.makings(words, source, self) ?? []
    }

    /// What the words typed from `source` call a thing that may be there, where its kind says: the list looks for it besides the words.
    func connectCalled(_ words: String, from source: ConnectEnd) -> ConnectCalled? {
        document[source.shape].flatMap { contributions(to: ConnectMakings.self, for: $0.kind).first }?.called(words, source, self)
    }

    /// Whether a connection from `shape` may go on to something made for it.
    func makesFromConnections(_ shape: ShapeID) -> Bool {
        guard !isBoardReadOnly, let kind = document[shape]?.kind else { return false }
        return !contributions(to: ConnectMakings.self, for: kind).isEmpty
    }

    /// A connection drawn from a port, let go on nothing at `point` (world units): ⌘L's list opens there, where something could be
    /// made for what it starts from, with the connection, as it was drawn (`drawn`, no shape of the board), still shown until the list
    /// closes; or, where the one thing there is to make says so (`ConnectMaking.isMadeAtOnce`), it's made there with no list.
    /// Let go near where it was pressed, inside the shape it starts from (a database's own room) or on one it can't end on, it's a
    /// drag given up: nothing, as for a kind nothing is made for.
    public func connectionLetGo(_ connection: Connection, drawn: AnyShapeRecord, at point: CGPoint) {
        guard let picker = connectPicker, makesFromConnections(connection.shape),
              hypot(point.x - connection.origin.x, point.y - connection.origin.y) * camera.zoom >= ConnectionsStyle.letGoReach,
              shapeContext.geometry(of: connection.shape)?.bounds.contains(point) != true,
              shape(at: point, where: { !self.registry.isContainer($0) }) == nil else { return }
        let source = asJoined(ConnectEnd(connection.shape, part: connection.part))
        let makings = connectMakings("", from: source)
        if makings.count == 1, let only = makings.first, only.isMadeAtOnce { return picker.make(only, from: source, letGo: point) }
        picker.open(on: source, letGo: ConnectLetGo(point: point, drawn: drawn))
    }
}

/// Where a port's drag let go on nothing, and the connection as it was drawn then.
struct ConnectLetGo {
    let point: CGPoint
    let drawn: AnyShapeRecord
}

// MARK: Making it

extension CanvasEditor {
    /// Makes `making` and joins `source` to it, one step of its name: a shape beside the row or shape it's joined from, level with it
    /// (`Surroundings.landing(joinedFrom:of:meeting:)`), or, for a drag let go, where that was; a row in its shape. Nothing is made
    /// where the connection can't be: the step comes to nothing, and what refused shakes. What it made, the connection's end there.
    /// Public for a plugin whose menu makes what its kind's ports make (an answer kept as a note).
    @discardableResult
    public func make(_ making: ConnectMaking, from source: ConnectEnd, letGo: CGPoint? = nil) -> ConnectEnd? {
        let source = asJoined(source)
        switch making.made {
        case .row(let row, let shape, let adding):
            var plan = ConnectPlan(step: making.step, from: source, to: ConnectEnd(shape, part: row))
            plan.adding = adding
            // A person's pick, which makes a shape it can reach only so what a pill needs, as a pick of the shape does.
            return connect(source, to: plan.to, plan: plan, fulfil: true) == nil ? nil : plan.to
        case .shape(let placement, let row):
            return undoHistory.group(making.step) {
                let was = isSayingStep
                isSayingStep = true
                defer { isSayingStep = was }
                let holder = making.staysWithSource && letGo == nil ? openHolder(of: source.shape) : nil
                guard let rect = landing(of: placement, joinedAt: row, from: source, letGo: letGo, reach: making.reach, growing: holder) else { return nil }
                let whole = document
                if let holder { grow(holder, toHold: rect, asFarInAs: source.shape) }
                // What room was made for it, given back.
                @MainActor func putBack() {
                    let moved = whole.shapes.filter { document[$0.id] != $0 }
                    if !moved.isEmpty { transact { for old in moved { $0.update(old.id) { $0 = old } } } }
                }
                guard let made = place(placement.settled(), in: rect) else {
                    putBack()
                    return nil
                }
                let end = ConnectEnd(made, part: row)
                guard case .plan(let plan) = connectPlan(from: source, to: end), connect(plan.from, to: plan.to, plan: plan) != nil else {
                    // Nothing joins it: the board is as it was.
                    transact { $0.takeBack([made]) }
                    putBack()
                    return nil
                }
                return end
            }
        }
    }

    /// What holds a shape and takes others wherever there is room.
    private func openHolder(of shape: ShapeID) -> ShapeID? {
        shapeContext.container(of: shape).flatMap { holder in document[holder].map { registry.isRegion($0) && !isReadOnly(holder) } == true ? holder : nil }
    }

    /// Grows `holder` to hold `rect` as far in from its edges as the shape `near` in it is.
    private func grow(_ holder: ShapeID, toHold rect: CGRect, asFarInAs near: ShapeID) {
        guard let edge = document[holder].flatMap(registry.contentRoom), let bounds = shapeContext.geometry(of: near)?.bounds else { return }
        let inset = min(bounds.minX - edge.minX, bounds.minY - edge.minY, edge.maxX - bounds.maxX, edge.maxY - bounds.maxY)
        transact { _ = $0.grow(holder, toHold: rect, inset: min(max(inset, ConnectionsStyle.leastHeldInset), ConnectionsStyle.mostHeldInset)) }
    }

    /// Where a shape made for a connection from `source` goes, at the size its placement gives it: where a drag let go, its near side
    /// there with the line the connection meets it at; else beside the source.
    private func landing(of placement: Placement, joinedAt row: PartID?, from source: ConnectEnd, letGo: CGPoint?, reach: CGFloat?, growing: ShapeID?) -> CGRect? {
        // Laid out as it will be, to say how far down the connection comes in.
        let model = placement.shape(at: .zero)
        guard let drawn = shapeContext.layingOut(with: [model]).over(CanvasDocument(shapes: [model])).geometry(of: model.id), drawn.bounds.isFinite,
              let near = shapeContext.geometry(of: source.shape) else { return nil }
        let size = drawn.bounds.size
        let meets = (row.flatMap { drawn.parts.frame($0)?.rect.midY } ?? drawn.entries.first?.point.y ?? drawn.bounds.midY) - drawn.bounds.minY
        if let letGo {
            let comesFromLeft = letGo.x >= near.bounds.midX
            return CGRect(x: comesFromLeft ? letGo.x : letGo.x - size.width, y: letGo.y - meets, width: size.width, height: size.height)
        }
        guard let surroundings = Surroundings(on: board, moving: size, in: self) else { return nil }
        let line = source.part.flatMap { near.parts.frame($0)?.rect }
            ?? CGRect(x: near.bounds.minX, y: near.entries.first?.point.y ?? near.bounds.midY, width: near.bounds.width, height: 0)
        // Beside it as Insert puts a shape, in what holds it, where no place beside the row is clear.
        let holder = openHolder(of: source.shape)
        return (surroundings.landing(joinedFrom: line, of: source.shape, meeting: meets, keeping: registry.roomKeptBelow(placement.kind), reach: reach, growing: growing != nil)
                ?? surroundings.near(source.shape, within: holder, put: PutBeside.inView(of: self, panned: true)))?.rect
    }
}
