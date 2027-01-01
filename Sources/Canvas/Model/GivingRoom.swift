import CoreGraphics
import Geometry

// Giving back the room that what opens in place took (a file's headings, a mirror; `MakesRoomAsItGrows.opened(_:)`, and what a plugin
// says opened or closed with nothing written, `Transaction.turnedInPlace(_:isOpen:)`). A shape that opens pushes what's below it down as any
// that grows does (MakingRoom.swift), and the file keeps what it pushed, how far, and between which heights of it (`RoomTaken`). As it
// closes under those heights again all of that goes back up by as much, and what grew to hold it is as short again: opened and closed, in
// any order and with the file saved between, everything is where it was. What's typed in it while it's open is taken and given back with the
// rest. What has since been put somewhere is off the list, and stays: what goes back stops under anything that's in its way now, and has
// the rest of its way back once what's in the way closes too. A shape that gets shorter with nothing closed gives nothing back.
//
// One that was open from the start pushed nothing by it, so closing it moves nothing; the room it leaves is noted (`Opened.room`), and it
// opens into that again: closed and opened, everything is where it was too.
//
// What stands in a line (LiningUp.swift) is where the line has it, and is never on the list. The container that keeps the line is: it's as
// tall as what opens in it makes it, and what that pushes round it goes back up as it closes.

/// What each shape that's open in place has pushed, for as long as it's open: the core's, kept with the file, so what's closed after the
/// file is opened again gives back the same. Read with `editor.roomTaken(by:over:)`.
enum RoomTaken: FileProperty {
    static let key: PropertyKey = "room-taken"
    static var defaultValue: TakenRoom { TakenRoom() }
}

/// What `RoomTaken` keeps.
struct TakenRoom: SchemaDefined, Equatable {
    static let properties = Properties<TakenRoom> {
        Property("opened", \.opened)
        Property("waiting", \.waiting)
        Property("tall", \.tall)
    }
    /// What's open, in the order it opened.
    var opened: [Opened]
    /// What couldn't go all its way back as what pushed it closed: something was in the way.
    var waiting: [Waiting]
    /// The containers that couldn't be as short again, what's in them being in the way.
    var tall: [Waiting]

    init(opened: [Opened] = [], waiting: [Waiting] = [], tall: [Waiting] = []) { (self.opened, self.waiting, self.tall) = (opened, waiting, tall) }
    init() { self.init(opened: []) }

    /// A shape that's open, and what it pushed as it grew.
    struct Opened: SchemaDefined, Equatable {
        static let properties = Properties<Opened> {
            Property("shape", \.shape).required()
            Property("layers", \.layers)
            Property("room", \.room)
        }
        var shape: ShapeID
        var layers: [Layer]
        /// How far under the top of its box there was room for its foot as it closed, where opening it had taken less than closing it left:
        /// it opens into that again, and pushes only by the rest. 0 for one with none.
        var room: Double

        init(shape: ShapeID, layers: [Layer], room: Double = 0) { (self.shape, self.layers, self.room) = (shape, layers, room) }
        /// How far under the top of its box its foot was when it was tallest.
        var top: CGFloat { CGFloat(layers.lazy.map(\.to).max() ?? 0) }
        init() { self.init(shape: ShapeID(), layers: []) }
    }

    /// One growth: how far under the top of its box its foot was before it and after, and what that pushed or grew.
    struct Layer: SchemaDefined, Equatable {
        static let properties = Properties<Layer> {
            Property("from", \.from).required()
            Property("to", \.to).required()
            Property("pushed", \.pushed)
            Property("grown", \.grown)
        }
        var from: Double
        var to: Double
        /// What it moved down.
        var pushed: [Push]
        /// The containers that grew to hold that.
        var grown: [Push]

        /// It moved nothing, or all of that has been put somewhere since.
        var isEmpty: Bool { pushed.isEmpty && grown.isEmpty }

        init(from: Double, to: Double, pushed: [Push] = [], grown: [Push] = []) {
            (self.from, self.to, self.pushed, self.grown) = (from, to, pushed, grown)
        }
        init() { self.init(from: 0, to: 0) }
    }

    /// A shape and how far a growth took it, or its foot, in world units.
    struct Push: SchemaDefined, Equatable {
        static let properties = Properties<Push> {
            Property("shape", \.shape).required()
            Property("by", \.by).required()
            Property("lapped", \.lapped)
        }
        var shape: ShapeID
        var by: Double
        /// It lay over something it was pushed clear of (what a container held hung out of it): that's no hindrance on its way back.
        var lapped: Bool

        init(shape: ShapeID, by: Double, lapped: Bool = false) { (self.shape, self.by, self.lapped) = (shape, by, lapped) }
        init() { self.init(shape: ShapeID(), by: 0) }
    }

    /// What's left of a way back, and what it waits for: something open that keeps what's in the way there, or is it.
    struct Waiting: SchemaDefined, Equatable {
        static let properties = Properties<Waiting> {
            Property("shape", \.shape).required()
            Property("by", \.by).required()
            Property("until", \.until)
        }
        var shape: ShapeID
        var by: Double
        var until: [Until]

        init(shape: ShapeID, by: Double, until: [Until]) { (self.shape, self.by, self.until) = (shape, by, until) }
        init() { self.init(shape: ShapeID(), by: 0, until: []) }
    }

    /// `shape` closed so that its foot is less than `under` under the top of its box.
    struct Until: SchemaDefined, Equatable {
        static let properties = Properties<Until> {
            Property("shape", \.shape).required()
            Property("under", \.under).required()
        }
        var shape: ShapeID
        var under: Double

        init(shape: ShapeID, under: Double) { (self.shape, self.under) = (shape, under) }
        init() { self.init(shape: ShapeID(), under: 0) }
    }

    /// Below this, in world units, two heights are one (`Transaction.roomEpsilon`).
    static let epsilon = 0.001

    subscript(_ id: ShapeID) -> Opened? { opened.first { $0.shape == id } }

    var isEmpty: Bool { opened.isEmpty && waiting.isEmpty && tall.isEmpty }

    /// Everything on it that was pushed.
    var pushed: Set<ShapeID> { Set(opened.lazy.flatMap(\.layers).flatMap(\.pushed).map(\.shape)).union(waiting.lazy.map(\.shape)) }

    /// Everything it names.
    var shapes: Set<ShapeID> {
        pushed.union(opened.lazy.map(\.shape)).union(opened.lazy.flatMap(\.layers).flatMap(\.grown).map(\.shape)).union(tall.lazy.map(\.shape))
    }

    /// How much more `id` has pushed than it fills with its foot `foot` under the top of its box: lines typed in it and taken out again.
    func spare(under id: ShapeID, at foot: CGFloat) -> CGFloat { max(0, (self[id]?.top ?? 0) - foot) }

    /// How much more room there is for it past that, by what closed.
    func free(under id: ShapeID, at foot: CGFloat) -> CGFloat { self[id].map { max(0, CGFloat($0.room) - max(foot, $0.top)) } ?? 0 }

    /// How much of what `id` pushed it pushed as it grew over `height`, end to end.
    func extent(of id: ShapeID, over height: CGFloat) -> CGFloat {
        var sum: CGFloat = 0, reached = height
        for layer in self[id]?.layers.sorted(by: { $0.from < $1.from }) ?? [] where CGFloat(layer.to) > reached && !layer.isEmpty {
            sum += CGFloat(layer.to) - max(reached, CGFloat(layer.from))
            reached = CGFloat(layer.to)
        }
        return sum
    }

    /// How far `other` stands pushed already by what `id` grew over `height`: the room it grows back into.
    func standing(_ other: ShapeID, under id: ShapeID, over height: Double) -> Double {
        guard let one = self[id] else { return 0 }
        return one.layers.reduce(0) { sum, layer in
            guard layer.to > height, let push = layer.pushed.first(where: { $0.shape == other }) else { return sum }
            return sum + min(push.by, layer.to - max(height, layer.from))
        }
    }

    /// Notes more that `id` pushed. A growth that goes on from the last, and moved the same as far as it went, is one with it.
    mutating func add(_ layer: Layer, to id: ShapeID) {
        var layer = layer
        layer.pushed.sort { $0.shape.description < $1.shape.description }
        layer.grown.sort { $0.shape.description < $1.shape.description }
        guard let at = opened.firstIndex(where: { $0.shape == id }) else { return opened.append(Opened(shape: id, layers: [layer])) }
        /// Everything went as far as the growth did.
        func isEven(_ layer: Layer) -> Bool { (layer.pushed + layer.grown).allSatisfy { abs($0.by - layer.to + layer.from) < Self.epsilon && !$0.lapped } }
        guard let last = opened[at].layers.last, abs(last.to - layer.from) < Self.epsilon, isEven(last), isEven(layer),
              last.pushed.map(\.shape) == layer.pushed.map(\.shape), last.grown.map(\.shape) == layer.grown.map(\.shape) else { return opened[at].layers.append(layer) }
        let end = opened[at].layers.count - 1
        opened[at].layers[end].to = layer.to
        for index in layer.pushed.indices { opened[at].layers[end].pushed[index].by += layer.pushed[index].by }
        for index in layer.grown.indices { opened[at].layers[end].grown[index].by += layer.grown[index].by }
    }

    /// Takes off what `id` pushed as it grew over `height`, and says what: each once.
    mutating func takeBack(_ id: ShapeID, over height: Double) -> (pushed: [Push], grown: [Push]) {
        guard let at = opened.firstIndex(where: { $0.shape == id }) else { return ([], []) }
        var pushed: [ShapeID: Push] = [:], grown: [ShapeID: Push] = [:]
        func cut(_ pushes: inout [Push], by most: Double, into back: inout [ShapeID: Push]) {
            for index in pushes.indices {
                let by = min(pushes[index].by, most)
                pushes[index].by -= by
                var sum = back[pushes[index].shape] ?? Push(shape: pushes[index].shape, by: 0)
                sum.by += by
                sum.lapped = sum.lapped || pushes[index].lapped
                back[sum.shape] = sum
            }
            pushes.removeAll { $0.by <= Self.epsilon }
        }
        var layers: [Layer] = []
        for var layer in opened[at].layers {
            if layer.to > height + Self.epsilon {
                let isWhole = layer.from >= height - Self.epsilon, most = isWhole ? .infinity : layer.to - height
                cut(&layer.pushed, by: most, into: &pushed)
                cut(&layer.grown, by: most, into: &grown)
                if isWhole { continue }
                layer.to = height
            }
            layers.append(layer)
        }
        opened[at].layers = layers
        return (Array(pushed.values), Array(grown.values))
    }

    /// Whether `id` is where it is, or as tall, for something that's open, itself or another: it isn't where it stays.
    func isKept(_ id: ShapeID) -> Bool {
        waiting.contains { $0.shape == id } || opened.contains { one in
            !one.layers.isEmpty && one.shape == id || one.layers.contains { $0.pushed.contains { $0.shape == id } || $0.grown.contains { $0.shape == id } }
        }
    }

    /// What `id` is where it is for, or as tall: those that pushed it, what it waits for itself, and `foot`, itself, for one that may close.
    func reasons(for id: ShapeID, foot: CGFloat?) -> [Until] {
        var reasons = (waiting + tall).first { $0.shape == id }?.until ?? []
        for one in opened {
            let to = one.layers.filter { $0.pushed.contains { $0.shape == id } || $0.grown.contains { $0.shape == id } }.map(\.to).max()
            if let to { reasons.append(Until(shape: one.shape, under: to)) }
        }
        if let foot { reasons.append(Until(shape: id, under: Double(max(foot, self[id]?.top ?? 0)))) }
        return reasons
    }

    /// Takes off what waited for `id` to close to `height`: it's on its way again, till it's put back on.
    mutating func takeWaiting(for id: ShapeID, at height: CGFloat) -> (pushed: [Push], grown: [Push]) {
        func take(_ list: inout [Waiting]) -> [Push] {
            func isOver(_ one: Waiting) -> Bool { one.until.contains { $0.shape == id && CGFloat($0.under) > height + CGFloat(Self.epsilon) } }
            defer { list.removeAll(where: isOver) }
            return list.filter(isOver).map { Push(shape: $0.shape, by: $0.by) }
        }
        return (take(&waiting), take(&tall))
    }

    /// `id` opens from `height`: what waited for it to close under more than that waits now for it to close under that, so opened and closed
    /// again it gives back only what it takes.
    mutating func opens(_ id: ShapeID, from height: CGFloat) {
        func lower(_ list: inout [Waiting]) {
            for one in list.indices { for at in list[one].until.indices where list[one].until[at].shape == id { list[one].until[at].under = min(list[one].until[at].under, Double(height)) } }
        }
        lower(&waiting)
        lower(&tall)
    }

    /// `by` more of its way back is left to `id`. With nothing to wait for, it stays where it is.
    mutating func wait(_ id: ShapeID, by: CGFloat, for reasons: [Until], isTall: Bool) {
        guard !reasons.isEmpty else { return }
        func add(to list: inout [Waiting]) {
            var one = Waiting(shape: id, by: Double(by), until: [])
            if let at = list.firstIndex(where: { $0.shape == id }) {
                let same = list.remove(at: at)
                (one.by, one.until) = (one.by + same.by, same.until)
            }
            for reason in reasons where reason.shape != id || isTall {
                if let at = one.until.firstIndex(where: { $0.shape == reason.shape }) { one.until[at].under = max(one.until[at].under, reason.under) } else { one.until.append(reason) }
            }
            if !one.until.isEmpty { list.append(one) }
        }
        if isTall { add(to: &tall) } else { add(to: &waiting) }
    }

    /// Whether `id` stands where it is for `pusher`: pushed by it, or waiting for it.
    func holds(_ id: ShapeID, pushedBy pusher: ShapeID) -> Bool {
        self[pusher]?.layers.contains { $0.pushed.contains { $0.shape == id } } == true || waiting.contains { $0.shape == id && $0.until.contains { $0.shape == pusher } }
    }

    /// It has been put somewhere: nothing takes it back from there, but what went `along` with it.
    mutating func letGo(_ id: ShapeID, along: (ShapeID) -> Bool = { _ in false }) {
        for one in opened.indices where !along(opened[one].shape) {
            for layer in opened[one].layers.indices { opened[one].layers[layer].pushed.removeAll { $0.shape == id } }
        }
        waiting.removeAll { $0.shape == id && !$0.until.contains { along($0.shape) } }
    }

    /// There's room for its foot as far as `room` under the top of its box, with nothing to give back for it.
    mutating func setRoom(_ room: CGFloat, under id: ShapeID) {
        if let at = opened.firstIndex(where: { $0.shape == id }) { opened[at].room = Double(room) } else if room > 0 {
            opened.append(Opened(shape: id, layers: [], room: Double(room)))
        }
    }

    /// Nothing of it is open: what it pushed and hasn't given back stays.
    mutating func close(_ id: ShapeID) {
        if let at = opened.firstIndex(where: { $0.shape == id }) { opened[at].layers = [] }
    }

    /// Without those it says nothing of, and those that are gone.
    mutating func tidy(isThere: (ShapeID) -> Bool) {
        for one in opened.indices where opened[one].layers.allSatisfy(\.isEmpty) { opened[one].layers = [] }
        opened.removeAll { $0.layers.isEmpty && $0.room == 0 || !isThere($0.shape) }
        for index in waiting.indices { waiting[index].until.removeAll { !isThere($0.shape) } }
        for index in tall.indices { tall[index].until.removeAll { !isThere($0.shape) } }
        waiting.removeAll { $0.until.isEmpty || !isThere($0.shape) }
        tall.removeAll { $0.until.isEmpty || !isThere($0.shape) }
    }
}

extension CanvasEditor {
    /// How much of the room under a shape that's open in place it took as it grew taller than `height`, which it gives back as it closes to
    /// that; nil for one with nothing to give back, as far as the file knows.
    public func roomTaken(by id: ShapeID, over height: CGFloat = 0) -> CGFloat? {
        let taken = file[RoomTaken.self]
        return taken[id]?.layers.isEmpty == false ? taken.extent(of: id, over: height) : nil
    }

    /// How tall a shape that's open in place was at its tallest, as it last pushed what's below it; nil for one with nothing to give back.
    public func roomMade(for id: ShapeID) -> CGFloat? {
        file[RoomTaken.self][id].flatMap { $0.layers.isEmpty ? nil : $0.top }
    }

    /// What the open step let go of is on the record again if, as the step closes, everything the record has is where it was before it: a drag
    /// that was given up, or a nudge there and back, put nothing anywhere.
    func takeBackLetGo() {
        undoHistory.finishing(LetGo()) { [weak self] in
            guard let self, let step = undoHistory.openDelta, let value = step.fileValues[RoomTaken.key] else { return }
            var file = file
            let now = file[RoomTaken.self]
            file.fileValues[RoomTaken.key] = value.before
            let was = file[RoomTaken.self]
            guard step.boards.isEmpty, step.shapeIDs.isDisjoint(with: was.shapes), now.shapes.isSubset(of: was.shapes) else { return }
            transact { $0.setFileValue(RoomTaken.self, to: was) }
        }
    }
}

/// What the open step finishes with (`CanvasEditor.takeBackLetGo`).
private struct LetGo: Hashable {}

extension Transaction {
    /// States that this step opens or closes something of `id` in place that no value of the shape says (how a card is looked at, which the
    /// layout reads live): what it grows by is given back as it closes, and what it gave is back as it's shorter now. `isOpen`: whether
    /// anything of it is open still. A shape that keeps what's open of it says so by its kind (`MakesRoomAsItGrows.opened(_:)`), and needs
    /// none of this. With `restedAs(_:for:)`, which says how tall it was.
    public mutating func turnedInPlace(_ id: ShapeID, isOpen: Bool) { turned[id] = isOpen }

    /// What's open in place in this step otherwise than before it, and whether anything still is: by its kind, and as `turnedInPlace` said.
    mutating func takeTurned() -> [ShapeID: Bool] {
        var all = turned
        turned = [:]
        for id in changes.changed where all[id] == nil && !changes.moved.contains(id) {
            guard let now = document[id], registry.roomMakingKinds.contains(now.kind), let was = startDocument[id], was.kind == now.kind,
                  let kind = registry.definition(for: now.kind) as? any MakesRoomAsItGrows else { continue }
            let open = kind.erasedOpened(now)
            if open != kind.erasedOpened(was) { all[id] = !open.isEmpty }
        }
        return all
    }

    /// Whether nothing of a shape was open before this step, by its kind.
    func wasShut(_ id: ShapeID) -> Bool {
        startDocument[id].flatMap { was in (registry.definition(for: was.kind) as? any MakesRoomAsItGrows)?.erasedOpened(was).isEmpty } == true
    }

    /// Takes what this step put somewhere, or took away, off the list of what goes back as something closes (`RoomTaken`): a shape is where
    /// a person or a program put it from then on. One that only went with its container, or with what pushed it (the two dragged together), or
    /// that making room moved, is on it still, and so is one that's in another container where it stood (a frame drawn round it). One put in
    /// a line is where the line has it, wherever that is.
    mutating func letGoOfPlaced() {
        var taken = fileValue(RoomTaken.self)
        guard !taken.isEmpty else { return }
        let pushed = taken.pushed, kinds = registry.containingKinds
        func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.x - b.x) < Self.roomEpsilon && abs(a.y - b.y) < Self.roomEpsilon }
        /// How far the step put a shape from where it was, room it made aside; nil for one that isn't there.
        func went(_ id: ShapeID) -> CGPoint? {
            guard let was = startDocument[id]?.box?.origin, let now = document[id]?.box?.origin else { return nil }
            return now - was - roomShift(of: id)
        }
        /// Whether it went by that with the container it's in and was.
        func isCarried(_ id: ShapeID, by way: CGPoint) -> Bool {
            guard let was = startDocument[id], let now = document[id], let holder = document.container(of: now, containingKinds: kinds),
                  holder == startDocument.container(of: was, containingKinds: kinds), let its = went(holder) else { return false }
            return isNear(way, its)
        }
        for id in changes.changed {
            let isPushed = pushed.contains(id), hasRoom = taken[id].map { $0.room > 0 } == true
            if isPushed, document[id]?.container.map(isLined) == true {
                hasLetGo = true
                taken.letGo(id)
                continue
            }
            guard isPushed || hasRoom, let way = went(id), !isNear(way, .zero), !isCarried(id, by: way) else { continue }
            hasLetGo = true
            if isPushed { taken.letGo(id) { went($0).map { isNear($0, way) } == true } }
            // What it left room over is somewhere else.
            if hasRoom { taken.setRoom(0, under: id) }
        }
        for id in changes.removed {
            if pushed.contains(id) { taken.letGo(id) }
            taken.opened.removeAll { $0.shape == id }
        }
        // A board that went took what's on it along.
        let isAnyBoardGone = !changes.boardsRemoved.isEmpty
        taken.tidy { !changes.removed.contains($0) && (!isAnyBoardGone || record(inFile: $0) != nil) }
        setFileValue(RoomTaken.self, to: taken)
    }

    /// Gives back what `id` pushed as it grew over `height` (how far its foot is under its box's top now), level by level as the push went,
    /// innermost first: each goes up by as much as it was pushed, or as far as it's clear of what's in its way now, and then what grew to hold
    /// it is shorter by as much, or as far as it still holds what's in it. What's left of the way back waits for what keeps it, and what waited
    /// for this goes on with it. `heights`: how tall each that grows in this step was, which it still is here: room for that is made after.
    /// Returns how far each went.
    mutating func giveBack(_ id: ShapeID, over height: CGFloat, from taken: inout TakenRoom, heights: [ShapeID: CGFloat]) -> [ShapeID: CGPoint] {
        let kinds = registry.containingKinds
        let (pushed, grown) = taken.takeBack(id, over: Double(height)), waited = taken.takeWaiting(for: id, at: height)
        var levels: [ShapeID?: [ShapeID: WayBack.Going]] = [:], shorter: [ShapeID: TakenRoom.Push] = [:]
        for (push, isWaiting) in pushed.map({ ($0, false) }) + waited.pushed.map({ ($0, true) }) {
            guard let record = document[push.shape], record.box != nil, !holds(record) else { continue }
            let level = document.container(of: record, containingKinds: kinds)
            var going = levels[level, default: [:]][push.shape] ?? WayBack.Going()
            if isWaiting { going.waited += CGFloat(push.by) } else { going.by += CGFloat(push.by) }
            going.lapped = going.lapped || push.lapped
            levels[level, default: [:]][push.shape] = going
        }
        for push in grown + waited.grown {
            guard let record = document[push.shape], registry.isContainer(record), !holds(record) else { continue }
            var sum = shorter[push.shape] ?? TakenRoom.Push(shape: push.shape, by: 0)
            (sum.by, sum.lapped) = (sum.by + push.by, sum.lapped || push.lapped)
            shorter[push.shape] = sum
            levels[push.shape, default: [:]].merge([:]) { some, _ in some }
        }
        var back: [ShapeID: CGPoint] = [:], way = WayBack(heights: heights)
        while let level = levels.keys.max(by: { depth(of: $0) < depth(of: $1) }) {
            let going = levels.removeValue(forKey: level) ?? [:]
            for (id, by) in goBack(going, in: level, &way, taken: &taken) { back[id] = CGPoint(x: 0, y: -by) }
            guard let level, let push = shorter[level] else { continue }
            // A line is shorter by what closes in it; what it's left with is stood up after (`makeRoom()`). One that has left it took its room along.
            if !isLined(level) { shorten(level, by: push, &way, taken: &taken) } else if document.containers(of: id, containingKinds: kinds).contains(level) { closeUp(level, by: push, &way) }
        }
        return back
    }

    /// What going back keeps from level to level: where the foot was of each shape that has gone, or is shorter, and which of them couldn't
    /// all the way.
    private struct WayBack {
        /// How tall those are that have yet to make room for what they grew by.
        let heights: [ShapeID: CGFloat]
        var feet: [ShapeID: CGFloat] = [:]
        var stayed: Set<ShapeID> = []

        /// A shape's frame, no taller than it was.
        func frame(of id: ShapeID, _ now: CGRect) -> CGRect {
            heights[id].map { CGRect(x: now.minX, y: now.minY, width: now.width, height: $0) } ?? now
        }

        /// How far one is to go: what's given back now, and what it waited for.
        struct Going {
            var by: CGFloat = 0
            var waited: CGFloat = 0
            var lapped = false
        }
    }

    /// The way back at one level, the shapes in `level` (a container, or the board): the highest first, each stopped by what it would land on
    /// that it's clear of now. Under something of this step that couldn't go all its way it keeps the gap it has, as when that was pushed.
    private mutating func goBack(_ all: [ShapeID: WayBack.Going], in level: ShapeID?, _ way: inout WayBack, taken: inout TakenRoom) -> [ShapeID: CGFloat] {
        let epsilon = Self.roomEpsilon, context = shapes
        var going = all.compactMap { id, going in document[id].flatMap { context.frame(of: $0) }.map { (id: id, going: going, frame: way.frame(of: id, $0), order: document.index(of: id) ?? 0) } }
        going.sort { ($0.frame.minY, $0.order) < ($1.frame.minY, $1.order) }
        var frames: [ShapeID: CGRect] = [:], waiting = Set(all.keys), back: [ShapeID: CGFloat] = [:]
        let reach = all.isEmpty ? 0 : (roomMakingKinds.map(registry.roomKeptBelow).max() ?? 0) + Style.roomReach
        for (id, going, frame, _) in going {
            waiting.remove(id)
            let whole = going.by + going.waited
            let area = CGRect(x: frame.minX, y: frame.minY - whole - reach, width: frame.width, height: whole + reach)
            let near = going.lapped ? [] : members(of: level, touching: area, moved: frames, in: context).filter { !waiting.contains($0.id) && $0.id != id }
                .map { (id: $0.id, frame: way.frame(of: $0.id, $0.frame)) }.sorted { ($0.frame.maxY, $0.id.description) < ($1.frame.maxY, $1.id.description) }
            /// Where it's clear, from `by` up to where it is, and what it's under there.
            func stop(at by: CGFloat) -> (top: CGFloat, under: ShapeID?) {
                var top = frame.minY - by, under: ShapeID?, isStopped = true
                while isStopped {
                    isStopped = false
                    for (other, at) in near {
                        // As far under it as it is now, before either goes.
                        let gap = frame.minY - (way.feet[other] ?? at.maxY)
                        guard gap > -epsilon, min(frame.maxX, at.maxX) - max(frame.minX, at.minX) > epsilon else { continue }
                        // It goes past what stands there of itself, where it lands clear of it, but never past what's on its own way back: they'd
                        // have changed places.
                        guard at.minY < top + frame.height - epsilon || way.stayed.contains(other) || taken.isKept(other) else { continue }
                        let kept = max(0, min(gap, max(Style.roomReach, roomKept(under: other))))
                        guard at.maxY + (way.stayed.contains(other) ? kept : 0) > top + epsilon else { continue }
                        (top, under, isStopped) = (at.maxY + kept, other, true)
                    }
                }
                return (top, under)
            }
            // What it waited for may still be in its way: then it goes as far as is given back now.
            var (top, under) = stop(at: whole)
            if going.waited > 0, going.by > 0 { top = min(top, stop(at: going.by).top) }
            let by = max(0, frame.minY - top)
            (frames[id], way.feet[id]) = (frame.offsetBy(dx: 0, dy: -by), frame.maxY)
            if by > epsilon { back[id] = by }
            guard whole - by > epsilon else { continue }
            way.stayed.insert(id)
            if let under { taken.wait(id, by: whole - by, for: reasons(for: under, taken: taken), isTall: false) }
        }
        var byDistance: [CGFloat: Set<ShapeID>] = [:]
        for (id, by) in back { byDistance[by, default: []].insert(id) }
        for (by, ids) in byDistance.sorted(by: { $0.key < $1.key }) { _ = displaced(ids, by: CGPoint(x: 0, y: -by)) }
        return back
    }

    /// Makes a container that grew to hold what was pushed in it shorter by as much, or as far as nothing in it comes to hang out.
    private mutating func shorten(_ level: ShapeID, by push: TakenRoom.Push, _ way: inout WayBack, taken: inout TakenRoom) {
        guard let holder = document[level], let edge = holder.box else { return }
        let epsilon = Self.roomEpsilon, foot = edge.maxY - CGFloat(push.by)
        var bottom = foot, lowest: ShapeID?
        if !push.lapped {
            let inside = Style.containerGap + registry.contentInsets(of: holder.kind).bottom
            for (id, now) in members(of: level, touching: nil, moved: [:], in: shapes) {
                let frame = way.frame(of: id, now)
                guard frame.maxY > foot + epsilon, frame.maxY <= edge.maxY + epsilon else { continue }
                if frame.maxY + inside > bottom { (bottom, lowest) = (frame.maxY + inside, id) }
            }
        }
        bottom = min(bottom, edge.maxY)
        way.feet[level] = edge.maxY
        if edge.maxY - bottom > epsilon { update(level) { $0.box?.size.height -= edge.maxY - bottom } }
        guard bottom - foot > epsilon else { return }
        way.stayed.insert(level)
        if let lowest { taken.wait(level, by: bottom - foot, for: reasons(for: lowest, taken: taken), isTall: true) }
    }

    /// Makes a container that keeps a line shorter by what it grew by for what's closed in it, whatever it holds: its line closes up.
    private mutating func closeUp(_ line: ShapeID, by push: TakenRoom.Push, _ way: inout WayBack) {
        guard let edge = document[line]?.box else { return }
        way.feet[line] = edge.maxY
        update(line) { $0.box?.size.height = max(0, edge.height - CGFloat(push.by)) }
    }

    /// What keeps `id` in the way: what's open that put it there, and itself where its kind may close.
    private func reasons(for id: ShapeID, taken: TakenRoom) -> [TakenRoom.Until] {
        let foot = document[id].flatMap { record -> CGFloat? in
            guard registry.roomMakingKinds.contains(record.kind), let top = record.box?.minY else { return nil }
            return shapes.frame(of: record).map { $0.maxY - top }
        }
        return taken.reasons(for: id, foot: foot)
    }

    /// Whether anything is under `id`, near enough to be pushed as it grows from `foot` to `room` under the top of its box, or farther only
    /// for something that's open. In a line there always is: round the container, if not in it, as that closes up with it.
    func isAnything(under id: ShapeID, from foot: CGFloat, to room: CGFloat, taken: TakenRoom) -> Bool {
        guard let record = document[id], let top = record.box?.minY, let frame = shapes.frame(of: record) else { return false }
        if let holder = record.container, isLined(holder) { return true }
        let band = CGRect(x: frame.minX, y: top + foot - Self.roomEpsilon, width: frame.width, height: room - foot + max(Style.roomReach, roomKept(under: id)))
        let level = document.container(of: record, containingKinds: registry.containingKinds)
        let context = shapes, away = taken.pushed.compactMap { id in
            document[id].flatMap { document.container(of: $0, containingKinds: registry.containingKinds) == level ? context.frame(of: $0) : nil }.map { (id: id, frame: $0) }
        }
        return (members(of: level, touching: band, moved: [:], in: context).filter { $0.frame.minY < band.maxY } + away).contains {
            $0.id != id && $0.frame.minY >= band.minY && min($0.frame.maxX, band.maxX) - max($0.frame.minX, band.minX) > 0
        }
    }

    /// The room a shape keeps clear under it as it grows, a container as making room grows it.
    private func roomKept(under id: ShapeID) -> CGFloat {
        document[id].map { max(registry.roomKeptBelow($0.kind), roomKept(belowGrown: $0.kind)) } ?? 0
    }

    /// The boxes at a level, each where it is now, or where `moved` has it: those that touch `area`, and perhaps more, or all of them for nil.
    func members(of level: ShapeID?, touching area: CGRect?, moved: [ShapeID: CGRect], in context: ShapeContext) -> [(id: ShapeID, frame: CGRect)] {
        let kinds = registry.containingKinds
        func member(_ id: ShapeID) -> (id: ShapeID, frame: CGRect)? {
            guard let record = document[id], record.box != nil, document.container(of: record, containingKinds: kinds) == level,
                  let frame = moved[id] ?? context.frame(of: record) else { return nil }
            return (id, frame)
        }
        if let level { return document.contents(of: level, containingKinds: kinds).compactMap(member) }
        guard let area, let near = layout?.nearby?(board, area) else { return document.shapes.map(\.id).compactMap(member) }
        return Set(near).union(changes.changed).union(changes.added).union(moved.keys).compactMap(member)
    }

    /// Those of the shapes pushed down, by how far, that lay over something before that they're clear of now: that's no hindrance on their
    /// way back. `pushers` are what grew.
    func lapped(_ moves: [ShapeID: CGFloat], in level: ShapeID?, by pushers: Set<ShapeID>) -> Set<ShapeID> {
        guard !moves.isEmpty else { return [] }
        let epsilon = Self.roomEpsilon, context = shapes
        let all = level == nil ? nil : members(of: level, touching: nil, moved: [:], in: context)
        return Set(moves.lazy.filter { id, by in
            guard let now = document[id].flatMap({ context.frame(of: $0) }) else { return false }
            let was = now.offsetBy(dx: 0, dy: -by).insetBy(dx: epsilon, dy: epsilon)
            return (all ?? members(of: level, touching: was, moved: [:], in: context)).contains {
                $0.id != id && moves[$0.id] == nil && !pushers.contains($0.id) && $0.frame.maxY <= now.minY + epsilon && $0.frame.intersects(was)
            }
        }.map(\.key))
    }
}

extension Registry {
    /// What the core gives a list with a kind that makes room as it grows: the file value that keeps what the open ones took.
    static func roomContributions(_ contributions: [RawContribution]) -> [RawContribution] {
        guard contributions.contains(where: { ($0.value as? ShapeRegistration)?.definition is any MakesRoomAsItGrows }) else { return [] }
        return [RawContribution(FilePropertyDeclaration(RoomTaken.self), to: CorePoints.FilePropertyDeclarations.self, for: .any, from: .core)]
    }
}
