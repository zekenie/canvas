import Foundation

extension StackFacts {
    /// The chain made by hand that `name` is in: open pull requests of one repository, each going into the branch of the one below, the lowest
    /// first. Nil where there are fewer than two, or they go round in a circle. A branch with two going into it is where a chain ends, a
    /// branch in somebody's fork is never one to go into, and neither is `main`, `master` or the repository's `defaultBranch` (a pull request
    /// from one of those, to release it, doesn't make everything else a stack on it).
    public static func chain(containing name: PullName, among open: [OpenPull], defaultBranch: String? = nil) -> StackFacts? {
        let pulls = open.filter { $0.name.repo == name.repo }
        guard let start = pulls.first(where: { $0.name == name }) else { return nil }
        let trunks = Set(["main", "master"] + [defaultBranch].compactMap { $0 })
        func canBeBelow(_ pull: OpenPull) -> Bool { !pull.isFromFork && !trunks.contains(pull.headBranch) }
        func above(_ pull: OpenPull) -> [OpenPull] {
            canBeBelow(pull) ? pulls.filter { $0.base == pull.headBranch && $0.name != pull.name } : []
        }
        /// The one `pull` sits on: the only one of its base branch, with nothing else on it.
        func below(_ pull: OpenPull) -> OpenPull? {
            let found = pulls.filter { $0.headBranch == pull.base && $0.name != pull.name && canBeBelow($0) }
            return found.count == 1 && above(found[0]).count == 1 ? found[0] : nil
        }

        var rows = [start], seen: Set = [start.name]
        while let lower = below(rows[0]) {
            guard seen.insert(lower.name).inserted else { return nil }
            rows.insert(lower, at: 0)
        }
        while let top = rows.last, above(top).count == 1, let upper = above(top).first, below(upper)?.name == top.name {
            guard seen.insert(upper.name).inserted else { return nil }
            rows.append(upper)
        }
        guard rows.count > 1 else { return nil }
        return StackFacts(base: rows[0].base, rows: rows.map { Row(name: $0.name, id: $0.id) })
    }
}
