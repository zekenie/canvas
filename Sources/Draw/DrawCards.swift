import Canvas
import CoreGraphics
import DrawScript
import Topology

// How the stand-ins a run's edges go through show what they stand for: by its name, a pill, or whole, a card (a reference's mirror),
// where the edge says so (`look:`, `scale:`). Draw knows no look of any kind: which properties say it, and how one takes it, are the
// kind's (`StandIns.cardKeys`, `showCard`). A card is measured here, from the size what it stands for takes in this run, since the
// board can't lay it out before that is on it.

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

    /// Gives the run's stand-ins the look their edges write, each with the room it then takes.
    mutating func showCards() {
        guard !measuring, standIns != nil, items.contains(where: { $0.standsFor != nil }) else { return }
        for index in items.indices where items[index].standsFor != nil { showCard(index) }
    }

    private mutating func showCard(_ index: Int) {
        guard let (record, frame) = shown(items[index].record), record != items[index].record, let box = record.box else { return }
        items[index].record = record
        items[index].room = frame.size
        items[index].roomOffset = CGPoint(x: frame.minX - box.minX, y: frame.minY - box.minY)
    }

    /// A stand-in as the run's edges have it shown, and the frame it is laid out in where its box is; nil where nothing says, or it
    /// can't be.
    private func shown(_ record: AnyShapeRecord) -> (record: AnyShapeRecord, frame: CGRect)? {
        guard let standIns, let keys = standIns.cardKeys(record.kind), let box = record.box, let far = standIns.directTarget(of: record), let size = sizeLeft(of: far),
              let look = looks[record.id]?.settings, var made = try? registry.shape(record, setting: look) else { return nil }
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
    /// and its arrows, else landed again beside its shape (`landPills`).
    mutating func showStandingCards() {
        guard !measuring, standIns != nil else { return }
        for id in looks.keys.sorted(by: { $0.description < $1.description }) where itemByID[id] == nil && !deleted.contains(id) {
            guard let record = target.document[id], let (made, frame) = shown(record), made != record, let arrow = connectionsNow().first(where: { $0.from == id || $0.to == id }),
                  let statement = looks[id]?.statement else { continue }
            let isLarger = !(target.shapes.frame(of: id)?.contains(frame) ?? false)
            let holders = !isLarger || hasRoom(frame, for: id) ? holders(of: frame, without: [id]) ?? (isLarger ? nil : []) : nil
            put(StandingStandIn(record: record, arrow: arrow), at: holders.map { (frame, $0) }, statement)
            showCard(items.count - 1)
        }
    }

    /// Whether nothing the run puts down is on `rect`, or nearer to it than a stand-in goes.
    private func hasRoom(_ rect: CGRect, for id: ShapeID) -> Bool {
        let kept = rect.insetBy(dx: -LayoutProblem.horizontalClearance, dy: -LayoutProblem.impliedListStep)
        return !items.contains { $0.record.id != id && $0.free != nil && !registry.isContainer($0.record) && $0.placed?.intersects(kept) == true }
    }
}
