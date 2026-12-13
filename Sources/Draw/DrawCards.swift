import Canvas
import CoreGraphics
import DrawScript
import Topology

// How the stand-ins a run's edges go through show what they stand for: by its name, a pill, or whole, a card (a reference's mirror),
// where the edge says so (`look:`, `scale:`) and, unsaid, where two arrows or more go into it: what that much passes between is worth
// reading side by side. One nobody asked for is a pill again where there's no room for it. Draw knows no look of any kind: which
// properties say it, and how one takes it, are the kind's (`StandIns.cardKeys`, `showCard`). A card is measured here, from the size
// what it stands for takes in this run, since the board can't lay it out before that is on it.

extension Drawing {
    // MARK: What an edge writes

    /// The kind whose look an edge may write where it says no `via:`: the first that has one.
    private var lookMaker: ShapeKind? { standIns?.makers.first { standIns?.cardKeys($0) != nil } }

    /// The attributes an edge may write of the stand-in it goes through.
    var lookKeys: [String] { lookMaker.flatMap { standIns?.cardKeys($0) }.map { [$0.look] + $0.also } ?? [] }

    /// What an edge writes of the look of the stand-in it goes through, read by that kind's schema, and the kind; nothing for an edge
    /// that writes none.
    mutating func writtenLook(of edge: EdgeStatement, written: String, _ statement: Statement) throws(DrawError) -> (settings: JSONObject, kind: ShapeKind?) {
        guard let edgeKind, !edge.attributes.isEmpty, let kind = edge.viaKind.map({ ShapeKind(rawValue: $0) }) ?? lookMaker, let keys = standIns?.cardKeys(kind) else { return ([:], nil) }
        var settings: JSONObject = [:]
        let connector = vocabulary(of: edgeKind), vocabulary = vocabulary(of: kind)
        for attribute in edge.attributes where ([keys.look] + keys.also).contains(attribute.key) && !connector.isAttribute(attribute.key) {
            guard !edge.isStraight else {
                throw DrawError(statement, .invalidValue, "\(written): \(attribute.key): is how the \(kind) an edge goes through looks, and this one is drawn straight",
                                hint: "leave \(attribute.key): out, or \(EdgeKey.via.rawValue): \(EdgeStatement.straight)")
            }
            do throws(ValueRefusal) {
                let value = try vocabulary.value(of: attribute)
                try fits(value, attribute.key, kind, vocabulary)
                settings[attribute.key] = value
            } catch {
                throw DrawError(statement, .invalidValue, "\(written): \(error.message)", hint: error.hint)
            }
        }
        return (settings, settings.isEmpty ? nil : kind)
    }

    /// Keeps what an edge writes of its stand-in's look, by the stand-in: the one it is sent through, or the one it is drawn through
    /// already. One drawn straight is refused as it's drawn (`connection(for:…)`).
    mutating func keep(_ look: JSONObject, of edge: EdgeItem, _ statement: Statement) throws(DrawError) {
        let drawn = boardConnections().filter { !deleted.contains($0.record.id) }
        guard let id = edge.standIn?.id ?? addressedMatches(from: edge.from, to: edge.to, bothHeads: edge.edge.bothHeads, among: drawn, in: target.document, identity: edge.identity,
                                                            apart: edge.apart, parts: (edge.fromPart, edge.toPart)).lazy.compactMap(\.standIn).first?.id else { return }
        if let record = target.document[id], deleted.contains(id) == false { try writable(record, statement, named(record), so: "it can't be changed") }
        looks[id] = ((looks[id]?.settings ?? [:]).merging(look) { $1 }, statement)
    }

    // MARK: The stand-ins of the run

    /// Gives the run's stand-ins the look their edges write, or their arrows make of them, each with the room it then takes.
    mutating func showCards() {
        guard !measuring, standIns != nil, items.contains(where: { $0.standsFor != nil }) else { return }
        for index in items.indices where items[index].standsFor != nil { showCard(index) }
    }

    private mutating func showCard(_ index: Int) {
        guard let (record, frame) = shown(items[index].record), record != items[index].record else { return }
        show(index, as: record, in: frame)
    }

    private mutating func show(_ index: Int, as record: AnyShapeRecord, in frame: CGRect) {
        guard let box = record.box else { return }
        items[index].record = record
        items[index].room = frame.size
        items[index].roomOffset = CGPoint(x: frame.minX - box.minX, y: frame.minY - box.minY)
        guard let stood = items[index].stood else { return }
        (items[index].placed, items[index].zones, items[index].joined) = frame.size == stood.rect.size ? (stood.rect, stood.zones, nil) : (nil, [], stood.joined)
    }

    /// Whether a stand-in of the run is a card because of its arrows, and nobody's words.
    func isCardUnasked(_ index: Int) -> Bool {
        let record = items[index].record
        return items[index].standsFor != nil && looks[record.id] == nil && standIns?.card(record) != nil && items[index].existing.flatMap { standIns?.card($0) } == nil
    }

    /// Has a card nobody asked for show its name after all, for this run: there is no room for it. One of the board's is as it was.
    mutating func foldCard(_ index: Int) {
        var record = items[index].existing ?? items[index].record
        standIns?.hideCard(&record)
        unfolded.insert(record.id)
        show(index, as: record, in: record.box ?? .zero)
    }

    /// Whether two arrows or more go into a stand-in, as the run leaves the board. One of the board's that is a pill though as many ran
    /// into it already is one for somebody's reason: only the step from one to two makes a card of it.
    private func isShownWhole(_ id: ShapeID) -> Bool {
        guard !options.program, !unfolded.contains(id) else { return false }
        let new = edgesThrough[id]?.count ?? 0
        guard target.document[id] != nil else { return new > 1 }
        let there = connectionsNow().filter { ($0.from == id || $0.to == id) && !deleted.contains($0.record.id) }.count
        return there < 2 && there + new > 1
    }

    /// A stand-in as the run has it shown, and the frame it is laid out in where its box is; nil where nothing says, or it can't be.
    private func shown(_ record: AnyShapeRecord) -> (record: AnyShapeRecord, frame: CGRect)? {
        guard let standIns, let keys = standIns.cardKeys(record.kind), let box = record.box, let far = standIns.directTarget(of: record), let size = sizeLeft(of: far) else { return nil }
        guard let look = looks[record.id]?.settings else {
            let isCard = standIns.card(record) != nil
            // One of the board's that is a card stays one.
            guard target.document[record.id].flatMap(standIns.card) == nil, isCard != isShownWhole(record.id) else { return nil }
            var made = isCard ? target.document[record.id] ?? record : record
            guard isCard else { return standIns.showCard(&made, of: size, afresh: true).map { (made, $0) } }
            standIns.hideCard(&made)
            return (made, box)
        }
        guard var made = try? registry.shape(record, setting: look) else { return nil }
        // Its box is its name's, whatever it shows under it.
        made.box = box
        let isAfresh = standIns.card(record) == nil && !keys.also.contains { look[$0] != nil }
        guard look[keys.look] == nil || standIns.card(made) != nil else { return (made, box) }
        return standIns.showCard(&made, of: size, afresh: isAfresh).map { (made, $0) }
    }

    /// How large the run leaves a shape, on whichever board it is.
    private func sizeLeft(of id: ShapeID) -> CGSize? {
        items.first { $0.record.id == id }?.room ?? framesLosingRows()[id]?.size ?? target.shapes.frame(of: id)?.size ?? editor.frame(inFile: id)?.size
    }

    // MARK: The board's

    /// The board's stand-ins whose look the run's edges change, made shapes of the run: each where it stands, where there is room for it
    /// and its arrows, else landed again beside its shape (`landPills`). One a shape of the run was pushed past (`passed`) stays, or
    /// that shape would be out of the way of nothing: a pill still, where nobody asked for the card. And the cards what they stand for
    /// grows over something else on the board (`outgrownCards`), landed again.
    mutating func showStandingCards(_ passed: Set<ShapeID>) {
        guard !measuring, standIns != nil else { return }
        let outgrown = outgrownCards()
        for id in Set(looks.keys).union(edgesThrough.keys).union(outgrown.keys).sorted(by: { $0.description < $1.description }) where itemByID[id] == nil && !deleted.contains(id) {
            guard let record = target.document[id], !target.isReadOnly(record), let (made, frame) = shown(record) ?? outgrown[id].map({ (record, $0.frame) }),
                  made != record || outgrown[id] != nil,
                  let arrow = connectionsNow().first(where: { ($0.from == id || $0.to == id) && !deleted.contains($0.record.id) }),
                  let statement = looks[id]?.statement ?? edgesThrough[id]?.first.map({ edges[$0].statement }) ?? outgrown[id]?.statement else { continue }
            let there = target.shapes.frame(of: id) ?? frame, isLarger = !there.contains(frame), index = items.count
            put(StandingStandIn(record: record, arrow: arrow), at: (there, holders(of: there, without: [id]) ?? []), statement)
            show(index, as: made, in: frame)
            guard !isLarger || hasRoom(frame, for: id) && reachesItsLabels(index, at: frame), let holders = holders(of: frame, without: [id]) ?? (isLarger ? nil : []) else {
                if passed.contains(id), isCardUnasked(index) { foldCard(index) }
                continue
            }
            (items[index].placed, items[index].zones, items[index].joined) = (frame, holders, nil)
        }
    }

    /// The board's cards of what the run makes larger (a table given columns) that would lie over something they are clear of now, each
    /// with the frame it would take there and the statement that has it grow.
    private func outgrownCards() -> [ShapeID: (frame: CGRect, statement: Statement)] {
        guard !options.program, let standIns else { return [:] }
        var grown: [ShapeID: ShapeItem] = [:]
        for item in items {
            guard let was = item.existing.flatMap({ target.shapes.frame(of: $0.id)?.size }), item.room.width > was.width || item.room.height > was.height else { continue }
            grown[item.record.id] = item
        }
        guard !grown.isEmpty else { return [:] }
        var found: [ShapeID: (frame: CGRect, statement: Statement)] = [:]
        for record in target.document.shapes where standIns.card(record) != nil && itemByID[record.id] == nil {
            guard let item = standIns.directTarget(of: record).flatMap({ grown[$0] }), let there = target.shapes.frame(of: record.id) else { continue }
            var made = record
            guard let frame = standIns.showCard(&made, of: item.room, afresh: false), holders(of: there, without: [record.id]) != nil,
                  holders(of: frame, without: [record.id]) == nil || !hasRoom(frame, for: record.id) else { continue }
            found[record.id] = (frame, item.statement)
        }
        return found
    }

    /// Whether nothing the run puts down is on `rect`, or nearer to it than a stand-in goes.
    private func hasRoom(_ rect: CGRect, for id: ShapeID) -> Bool {
        let kept = rect.insetBy(dx: -LayoutProblem.horizontalClearance, dy: -LayoutProblem.impliedListStep)
        return !items.contains { $0.record.id != id && $0.free != nil && !registry.isContainer($0.record) && $0.placed?.intersects(kept) == true }
    }
}
