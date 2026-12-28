import Canvas
import CoreGraphics
import Drawings
import Foundation
import Mentions
import Topology

// What's finished comes off when somebody says so: only cards that merged or closed before today, and only where nothing of the person's is on
// them. Whatever can't be told keeps the card.

extension GitHubGroups {
    /// Nil for a card that isn't finished, or whose facts aren't fresh.
    public func clearing(of card: ShapeID) -> Clearing? {
        guard let editor, let board = editor.gitHub, let record = editor.file.record(card),
              let finished = Self.finished(record, board.hub) else { return nil }
        // Today in the person's own time zone.
        guard finished < Calendar.current.startOfDay(for: board.hub.now) else { return .tomorrow }
        if let (why, shape) = keeper(of: record, in: editor) { return .kept(why, shape) }
        return .ready
    }

    /// Takes every card that's `ready` off the board shown, or `group`'s, in one step, and returns their names. `only`: of these alone.
    @discardableResult
    public func clear(in group: ShapeID? = nil, only: Set<ShapeID>? = nil, byAgent: Bool = false) -> [String] {
        guard let editor, let target = group.map({ editor.file.board(containing: $0) }) ?? editor.board else { return [] }
        let cards = cards(in: group).filter { only?.contains($0) != false && clearing(of: $0) == .ready }
        guard !cards.isEmpty else { return [] }
        let names = cards.compactMap { id -> String? in
            let record = editor.file.record(id)
            return record?.typed(as: PullRequestCard.self)?.props.pull?.text ?? record?.typed(as: StackCard.self)?.props.of?.text
        }
        isClearing = true
        defer { isClearing = false }
        editor.transact(on: target, GroupStyle.clearStep) { transaction in
            transaction.byAgent = byAgent
            transaction.delete(Set(cards))
        }
        return names
    }

    /// Whether `clear(in:)` would take anything.
    func canClear(in group: ShapeID?) -> Bool { cards(in: group).contains { clearing(of: $0) == .ready } }

    /// The pull request and stack cards on the board shown, or in `group` at any depth.
    func cards(in group: ShapeID?) -> [ShapeID] {
        guard let editor, let board = editor.gitHub else { return [] }
        let target: BoardID? = if let group { editor.file.board(containing: group) } else { editor.board }
        guard let target else { return [] }
        let here = board.cardShapes.filter { editor.file.board(containing: $0) == target }
        guard let group, !here.isEmpty, let shapes = editor.reading(of: target)?.shapes else { return here }
        return here.filter { containers(of: $0, shapes).contains(group) }
    }

    private func containers(of id: ShapeID, _ shapes: ShapeContext) -> [ShapeID] {
        var found: [ShapeID] = [], up = shapes.container(of: id)
        while let holder = up, !found.contains(holder) {
            found.append(holder)
            up = shapes.container(of: holder)
        }
        return found
    }

    /// When a card finished, on fresh facts: its pull request's, or every row's of its stack. Nil while any of it is open, or unknown.
    private static func finished(_ record: AnyShapeRecord, _ hub: GitHubHub) -> Date? {
        func finished(_ name: PullName) -> Date? { hub.answer(name).fresh.flatMap { $0.state == .open ? nil : $0.finishedAt } }
        if let name = record.typed(as: PullRequestCard.self)?.props.pull { return finished(name) }
        guard let name = record.typed(as: StackCard.self)?.props.of, let rows = hub.answer(name).fresh?.rows else { return nil }
        let ends = rows.map { row in row.state == .merged ? row.mergedAt ?? finished(row.name) : finished(row.name) }
        return ends.contains(nil) ? nil : ends.compactMap { $0 }.max()
    }

    /// What of the person's is on a card, in words, with the shape that says so: nil for nothing.
    private func keeper(of record: AnyShapeRecord, in editor: CanvasEditor) -> (String, ShapeID?)? {
        let id = record.id
        if editor.isReadOnly(inFile: id) { return (GroupWords.locked, id) }
        var inside: [ShapeID] = [], owners = [id], next = 0
        while next < owners.count {
            for shape in editor.contents(of: BoardID(owner: owners[next])).shapes {
                inside.append(shape.id)
                if editor.registry.boardOwningKinds.contains(shape.kind) { owners.append(shape.id) }
            }
            next += 1
        }
        if let pointing = pointing(at: [id] + inside, in: editor) { return pointing }
        if let bound = bound(to: id, in: editor) { return (GroupWords.arrow, bound) }
        if let lying = lying(on: id, in: editor) { return (GroupWords.lying, lying) }
        for shape in inside {
            if editor.isReadOnly(inFile: shape) { return (GroupWords.lockedInside, shape) }
            if editor.drawing(of: shape)?.isAsDrawn != true { return (GroupWords.wrote, shape) }
        }
        if record.typed(as: StackCard.self)?.props.heading.isEmpty == false, editor.drawing(of: id)?.isAsDrawn != true { return (GroupWords.heading, id) }
        return nil
    }

    /// An arrow, a mention or a reference from outside a card to it or to anything inside it.
    private func pointing(at shapes: [ShapeID], in editor: CanvasEditor) -> (String, ShapeID?)? {
        guard let topology = editor.topology else { return (GroupWords.unchecked, nil) }
        let own = Set(shapes)
        for shape in shapes {
            for edge in topology.edges(of: shape, .either) where !own.contains(edge.carrier) {
                let carrier = editor.file.record(edge.carrier)
                let words = edge.type == MentionEdge.id ? GroupWords.mentioned
                    : carrier.map { editor.registry.referencingKinds.contains($0.kind) } == true ? GroupWords.arrow : GroupWords.pointed
                return (words, edge.carrier)
            }
            if let pill = topology.standIns(naming: shape).first(where: { !own.contains($0) }) { return (GroupWords.referenced, pill) }
        }
        return nil
    }

    /// A shape bound to a card, which would go with it: an arrow with its other end free is no edge, so `pointing` doesn't see it.
    private func bound(to card: ShapeID, in editor: CanvasEditor) -> ShapeID? {
        guard let target = editor.file.board(containing: card), let reading = editor.reading(of: target) else { return nil }
        return reading.document.shapes.first { $0.boundShapes(in: reading.shapes).contains(card) }?.id
    }

    /// A shape put on top of a card that isn't another card or what holds it.
    private func lying(on card: ShapeID, in editor: CanvasEditor) -> ShapeID? {
        guard let target = editor.file.board(containing: card), let reading = editor.reading(of: target),
              let box = reading.shapes.geometry(of: card)?.bounds else { return nil }
        let order = target == editor.board ? editor.everyShape(in: box) : reading.paintOrder()
        guard let at = order.firstIndex(where: { $0.id == card }) else { return nil }
        let holders = Set(containers(of: card, reading.shapes))
        return order[(at + 1)...].first { shape in
            // What's bound to shapes is judged by what it's bound to.
            guard !shape.isGitHubCard, !holders.contains(shape.id), shape.boundShapes(in: reading.shapes).isEmpty,
                  let bounds = reading.shapes.geometry(of: shape.id)?.bounds else { return false }
            return bounds.minX < box.maxX && bounds.maxX > box.minX && bounds.minY < box.maxY && bounds.maxY > box.minY
        }?.id
    }
}
