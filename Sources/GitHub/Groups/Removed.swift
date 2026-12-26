import Canvas
import Foundation

// What was taken off a file, kept in the file so no group offers it again: written by the deletion itself, so undoing the deletion forgets.

/// A pull request somebody took off a board.
public struct RemovedPull: SchemaDefined, Hashable {
    public static let properties = Properties<RemovedPull> {
        Property("id", \.id)
        Property("at", \.at).required()
        Property("name", \.name).required()
    }
    /// GitHub's own id for it; empty for one nothing was ever answered about, which its name stands for.
    public var id: String
    public var at: Date
    public var name: String

    public init(id: String, at: Date, name: String) {
        self.id = id
        self.at = at
        self.name = name
    }

    public init() { self.init(id: "", at: Date(timeIntervalSince1970: 0), name: "") }

    func matches(id other: String?, name pull: PullName) -> Bool {
        if !id.isEmpty, let other, !other.isEmpty { return id == other }
        return PullName(name) == pull
    }
}

public enum GitHubRemoved: FileProperty {
    public static let key: PropertyKey = "github-removed"
    public static var defaultValue: [RemovedPull] { [] }
}

@MainActor
enum Removals {
    /// The delete's own step: every pull request on the cards of `ids`, and on the cards of the boards that go with them, but what's finished.
    static func record(_ ids: Set<ShapeID>, _ transaction: inout Transaction) {
        guard let board = transaction.shapes.service(GitHubBoard.self), let groups = transaction.shapes.service(GitHubGroups.self),
              !groups.isClearing else { return }
        let owning = transaction.shapes.registry.boardOwningKinds
        var names: [PullName] = [], owners: [ShapeID] = []
        func take(_ record: AnyShapeRecord) {
            names += pulls(on: record, board.hub)
            if owning.contains(record.kind) { owners.append(record.id) }
        }
        for id in ids { if let record = transaction.document[id] { take(record) } }
        // Handlers don't run for what's on a board that goes with its owner.
        var next = 0
        while next < owners.count {
            let contents = transaction.contents(ofBoardOwnedBy: owners[next])
            next += 1
            for record in contents.shapes { take(record) }
        }
        var seen: Set<PullName> = []
        let gone = names.filter { seen.insert($0).inserted && !isFinished($0, board.hub) }.map { name in
            let facts = board.hub.answer(name).facts
            let id = facts?.id ?? board.hub.plate?.everyone.first { $0.name == name }?.id
            return (name: name, entry: RemovedPull(id: id ?? "", at: board.hub.now, name: (facts?.name ?? name).text))
        }
        guard !gone.isEmpty else { return }
        var removed = transaction.fileValue(GitHubRemoved.self)
        removed.removeAll { old in gone.contains { old.matches(id: $0.entry.id, name: $0.name) } }
        write(removed + gone.map(\.entry), board.hub, &transaction)
    }

    /// Writes what's removed, dropping what has finished since: nothing offers that again anyway.
    static func write(_ removed: [RemovedPull], _ hub: GitHubHub, _ transaction: inout Transaction) {
        transaction.setFileValue(GitHubRemoved.self, to: removed.filter { entry in PullName(entry.name).map { !isFinished($0, hub) } ?? false })
    }

    private static func isFinished(_ name: PullName, _ hub: GitHubHub) -> Bool {
        hub.answer(name).facts.map { $0.state != .open } ?? false
    }

    /// The pull requests a card stands for: its own, or its stack's rows (the one it names, while they aren't known).
    private static func pulls(on record: AnyShapeRecord, _ hub: GitHubHub) -> [PullName] {
        if let name = record.typed(as: PullRequestCard.self)?.props.pull { return [name] }
        guard let name = record.typed(as: StackCard.self)?.props.of else { return [] }
        return hub.answer(name).facts?.rows.map(\.name) ?? [name.pull]
    }
}
