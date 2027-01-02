import Canvas
import CoreGraphics
import Draw

// The one add behind the chip, the menu and the agent's command: one step, the cards in the group's holes first.

extension GitHubGroups {
    /// Puts cards of `items` in `group`, or beside what's on the board shown (nil), in one step: in the first hole that fits, else below, the
    /// group growing; first, in their order, in one that keeps a line. One the file has already is left where it is.
    @discardableResult
    public func add(_ items: [Item], to group: ShapeID?, byAgent: Bool = false) throws(Refusal) -> Added {
        var added = Added()
        guard let editor, let board = editor.gitHub else { return added }
        var asked: Set<Item> = []
        let items = items.filter { asked.insert($0).inserted }
        guard items.count <= Self.most else { throw .tooMany }
        let target: BoardID
        if let group {
            guard let record = editor.file.record(group), editor.registry.containingKinds.contains(record.kind), !record.isOpaque,
                  let on = editor.file.board(containing: group) else { throw .noGroup }
            target = on
        } else {
            target = editor.board
        }

        var new: [(item: Item, size: CGSize)] = [], held: [(item: Item, by: Int)] = []
        // Stacks first: a pull request one of them will hold, or a stack asked for by another of its rows, needs no card of its own.
        for item in items.filter(\.isStack) + items.filter({ !$0.isStack }) {
            if let card = card(of: item, on: target, board) {
                added.there.append((item, card))
            } else if let pull = item.pull, let stack = new.firstIndex(where: { rows(of: $0.item, board.hub).contains(pull) }) {
                held.append((item, stack))
            } else if let size = size(of: item) {
                new.append((item, size))
            }
        }
        guard !new.isEmpty else { return added }
        if let group, editor.isReadOnly(inFile: group) {
            editor.refuseChanges(to: [group])
            throw .readOnly
        }
        guard !editor.isReadOnly(board: target) else {
            if let owner = target.owner { editor.refuseChanges(to: [owner]) }
            throw .readOnly
        }

        let places = group.map { spots(for: new.map(\.size), in: $0, on: target) } ?? spots(for: new.map(\.size), on: target)
        guard places.count == new.count else { return added }
        let records = zip(new, places).map { record(of: $0.0.item, at: $0.1.box, board.hub) }
        let names = new.flatMap { rows(of: $0.item, board.hub) }
        let outside = places.filter { !$0.isHole }.map(\.box)
        let done = whole(on: target) { transaction in
            transaction.byAgent = byAgent
            for record in records { transaction.insert(record) }
            if let group, transaction.document[group].flatMap({ editor.registry.contentLine(of: $0) }) != nil {
                // An inbox: first in it, in the order asked for, and it is as big as they are.
                transaction.stand(records.map(\.id), at: LineSpot(in: group))
            } else if let group {
                transaction.setContainer(records.map(\.id), to: group)
                if let first = outside.first { transaction.grow(group, toHold: outside.reduce(first) { $0.union($1) }, inset: GroupLayout.inset) }
            }
            // Asked for by name: it was never taken off.
            var removed = transaction.fileValue(GitHubRemoved.self)
            let before = removed.count
            removed.removeAll { entry in names.contains { entry.matches(id: board.hub.answer($0).facts?.id, name: $0) } }
            if removed.count != before { Removals.write(removed, board.hub, &transaction) }
        }
        guard done else { throw .readOnly }
        added.made = zip(new, records).map { ($0.0.item, $0.1.id) }
        added.there += held.map { ($0.item, records[$0.by].id) }
        return added
    }

    /// One step on `target` that commits only whole: whether it did. What refused shakes where it's shown.
    private func whole(on target: BoardID, _ body: (inout Transaction) -> Void) -> Bool {
        guard let editor else { return false }
        if target == editor.board { return editor.transactWhole(GroupStyle.addStep) { body(&$0) } != nil }
        struct Refused: Error {}
        let done: Void? = try? editor.transact(on: target, GroupStyle.addStep) { transaction in
            body(&transaction)
            if !transaction.refusedShapes.isEmpty { throw Refused() }
        }
        return done != nil
    }

    /// The card the file has of `item` already, the one on `target` where there are several.
    private func card(of item: Item, on target: BoardID, _ board: GitHubBoard) -> ShapeID? {
        let cards: [ShapeID] = switch item {
        case .pull(let name): board.cards(of: name) + [board.stackCard(holding: name)].compactMap { $0 }
        case .stack(let name): [board.card(ofStack: name), board.stackCard(holding: name.pull)].compactMap { $0 }
        case .repository(let name): board.cards(of: name)
        }
        return cards.first { editor?.file.board(containing: $0) == target } ?? cards.first
    }

    /// The pull requests a card of `item` stands for.
    private func rows(of item: Item, _ hub: GitHubHub) -> [PullName] {
        switch item {
        case .pull(let name): [name]
        case .stack(let name): hub.answer(name).facts?.rows.map(\.name) ?? [name.pull]
        case .repository: []
        }
    }

    /// The size a card of `item` is put down at: nil where nothing here draws its kind.
    private func size(of item: Item) -> CGSize? {
        guard let editor, editor.registry.definition(for: item.link.card.kind) != nil else { return nil }
        return editor.size(of: item.link)
    }

    private func record(of item: Item, at box: CGRect, _ hub: GitHubHub) -> AnyShapeRecord {
        switch item {
        // In GitHub's own letters, where they're known.
        case .pull(let name): AnyShapeRecord(ShapeRecord(PullRequestCard(frame: box, pull: hub.answer(name).facts?.name ?? name)))
        case .stack(let name): AnyShapeRecord(ShapeRecord(StackCard(frame: box, of: rows(of: item, hub).first.map(StackName.init) ?? name)))
        case .repository(let name): AnyShapeRecord(ShapeRecord(RepositoryCard(frame: box, repo: name)))
        }
    }

    /// Places in `group` for cards of `sizes`, one after another, the group taken to grow for each that's outside it.
    private func spots(for sizes: [CGSize], in group: ShapeID, on target: BoardID) -> [(box: CGRect, isHole: Bool)] {
        guard let reading = editor?.reading(of: target), var frame = reading.document[group]?.box else { return [] }
        var members: [GroupLayout.Member] = reading.document.shapes.compactMap { record in
            guard reading.shapes.container(of: record.id) == group, let box = reading.shapes.geometry(of: record.id)?.bounds ?? record.box,
                  !box.isNull, !box.isInfinite else { return nil }
            return GroupLayout.Member(box: box, isCard: record.isGitHubCard)
        }
        return sizes.map { size in
            let spot = GroupLayout.place(size, in: frame, among: members)
            members.append(GroupLayout.Member(box: spot.box, isCard: true))
            if !spot.isHole {
                frame.size = CGSize(width: max(frame.width, spot.box.maxX + GroupLayout.inset - frame.minX),
                                    height: max(frame.height, spot.box.maxY + GroupLayout.inset - frame.minY))
            }
            return spot
        }
    }

    /// Places for cards of `sizes` beside what's on `target`, as one block.
    private func spots(for sizes: [CGSize], on target: BoardID) -> [(box: CGRect, isHole: Bool)] {
        guard let editor else { return [] }
        let block = GroupLayout.block(sizes)
        guard let around = Surroundings(on: target, moving: block.size, in: editor) else { return [] }
        let content = around.reading.document.shapes.reduce(CGRect.null) { all, record in
            around.reading.shapes.geometry(of: record.id).map { all.union($0.bounds) } ?? all
        }
        let corner = (content.isNull ? around.anywhere() : around.near(content) ?? around.anywhere()).rect.origin
        return block.boxes.map { ($0.offsetBy(dx: corner.x, dy: corner.y), true) }
    }
}

extension GitHubGroups.Item {
    /// Nil for a search: what it finds may be held, never the search.
    init?(_ link: GitHubLink) {
        switch link {
        case .pull(let name): self = .pull(name)
        case .stack(let name): self = .stack(name)
        case .repository(let name): self = .repository(name)
        case .search, .item: return nil
        }
    }

    var isStack: Bool { if case .stack = self { true } else { false } }

    /// The pull request it is, or names its stack by.
    var pull: PullName? {
        switch self {
        case .pull(let name): name
        case .stack(let name): name.pull
        case .repository: nil
        }
    }

    var link: GitHubLink {
        switch self {
        case .pull(let name): .pull(name)
        case .stack(let name): .stack(name)
        case .repository(let name): .repository(name)
        }
    }
}

extension AnyShapeRecord {
    /// Whether it's one of the kit's cards.
    var isGitHubCard: Bool { [PullRequestCard.kind, StackCard.kind, RepositoryCard.kind, SearchCard.kind].contains(kind) }
}
