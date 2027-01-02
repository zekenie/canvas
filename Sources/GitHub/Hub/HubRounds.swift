import Foundation

// One round of asking: everything that's due, in the order each answer is needed by the next, and when something is next due. Each batch is
// put in place as it lands, and the boards are told then.

/// How often each thing is asked, in seconds, as measured against what an hour of GitHub's requests allows.
enum Pace {
    static let pulse: TimeInterval = 60
    /// No board in a window, or few requests left.
    static let slow: TimeInterval = 300
    /// One whose checks run, for the first few minutes of it.
    static let running: TimeInterval = 20
    static let runningFor: TimeInterval = 300
    /// The whole facts again, for what a pulse doesn't show: a resolved thread, a branch behind.
    static let sweep: TimeInterval = 900
    /// A repository, a branch, a search, anything else with a page.
    static let repositories: TimeInterval = 300
    static let plate: TimeInterval = 300
    static let viewer: TimeInterval = 300
    /// What wasn't there, or couldn't be seen.
    static let missing: TimeInterval = 900
    /// After GitHub hasn't made up its mind on whether a pull request merges, from the first time it said so.
    static let unsettled: [TimeInterval] = [2, 6, 15]
    static let offline: [TimeInterval] = [15, 30, 60, 120, 300]
    /// What was asked for by itself and got no answer in time, before it's asked again; and the plate, which no card says that of.
    static let unanswered: TimeInterval = 300
    static let unansweredPlate: TimeInterval = 60
    /// So many of those in a row and GitHub is slow for everything: the round stops there.
    static let slowForAll = 3
    static let signedOut: TimeInterval = 300
    static let limited: TimeInterval = 900
    static let few = 1000
    static let fewest = 200
    static let atOnce = 3
}

private struct Asked: Sendable {
    let name: PullName
    let id: String
}

extension GitHubHub {
    // MARK: When

    /// When something wanted is next to be asked; nil with nothing wanted.
    func nextDue(at now: Date) -> Date? {
        let wants = allWants()
        guard !wants.isEmpty else { return nil }
        if let retryAt, retryAt > now { return retryAt }
        if trouble != nil { return max(now, holdUntil ?? now) }
        var next = viewerAt?.addingTimeInterval(Pace.viewer) ?? now
        func due(_ date: Date?) { if let date { next = min(next, date) } }
        for name in wanted(wants) {
            guard let entry = store.pulls[name.key] else { continue }
            due(wholeDue(entry, at: now))
            due(pulseDue(entry, at: now))
        }
        for name in wants.stacks {
            // Only one GitHub doesn't say with the pull request that names it is asked for by itself.
            guard let pull = store.pulls[name.pull.key]?.facts, pull.stack == nil else { continue }
            due(stackDue(store.stacks[name.pull.key], at: now))
        }
        for name in wants.repositories { due(store.repositories[name.key].map { repositoryDue($0, at: now) }) }
        for branch in wants.branches { due(store.branches[branch.key].map { branchDue($0, at: now) }) }
        for search in wants.searches { due(store.searches[search.text].map { searchDue($0, at: now) }) }
        for item in wants.items { due(store.items[item.key].map { itemDue($0, at: now) }) }
        if wants.plate { due(plateDue(at: now)) }
        return max(next, holdUntil ?? next)
    }

    /// Every pull request whose facts are kept up: those shown, and the rows of the stacks shown.
    private func wanted(_ wants: GitHubWants) -> Set<PullName> {
        wants.pulls.union(rows(of: wants.stacks))
    }

    private func rows(of stacks: Set<StackName>) -> Set<PullName> {
        Set(stacks.flatMap { [$0.pull] + (store.stacks[$0.pull.key]?.facts?.rows.map(\.name) ?? []) })
    }

    private func wholeDue(_ entry: PullEntry, at now: Date) -> Date? {
        if let unanswered = entry.unansweredAt { return unanswered.addingTimeInterval(Pace.unanswered) }
        if entry.isDue { return now }
        if let missed = entry.missedAt { return missed.addingTimeInterval(Pace.missing) }
        // With no id, it's the id that's asked for.
        guard let facts = entry.facts else { return now }
        if let since = entry.unsettledAt, entry.retries < Pace.unsettled.count { return since.addingTimeInterval(Pace.unsettled[entry.retries]) }
        if facts.state == .merged { return nil }
        if facts.state == .closed, !entry.isAsked { return now }
        return entry.fetchedAt?.addingTimeInterval(Pace.sweep) ?? now
    }

    private func pulseDue(_ entry: PullEntry, at now: Date) -> Date? {
        guard entry.id != nil, entry.missedAt == nil, entry.facts?.state == .open else { return nil }
        let isSlow = !isSeen || (store.allowanceLeft ?? .max) < Pace.few
        let isRunning = entry.runningSince.map { now.timeIntervalSince($0) < Pace.runningFor } == true
        return entry.pulsedAt?.addingTimeInterval(isSlow ? Pace.slow : isRunning ? Pace.running : Pace.pulse) ?? now
    }

    private func stackDue(_ entry: StackEntry?, at now: Date) -> Date {
        if let unanswered = entry?.unansweredAt { return unanswered.addingTimeInterval(Pace.unanswered) }
        guard let entry, !entry.isDue else { return now }
        return entry.askedAt?.addingTimeInterval(Pace.repositories) ?? now
    }

    private func repositoryDue(_ entry: RepoEntry, at now: Date) -> Date {
        listDue(entry.isDue, entry.askedAt, entry.missedAt, entry.unansweredAt, at: now)
    }

    private func branchDue(_ entry: BranchEntry, at now: Date) -> Date {
        listDue(entry.isDue, entry.askedAt, entry.missedAt, entry.unansweredAt, at: now)
    }

    private func searchDue(_ entry: SearchEntry, at now: Date) -> Date {
        listDue(entry.isDue, entry.askedAt, nil, entry.unansweredAt, at: now)
    }

    private func itemDue(_ entry: ItemEntry, at now: Date) -> Date {
        listDue(entry.isDue, entry.askedAt, entry.missedAt, entry.unansweredAt, at: now)
    }

    private func listDue(_ isDue: Bool, _ askedAt: Date?, _ missedAt: Date?, _ unansweredAt: Date?, at now: Date) -> Date {
        if let unansweredAt { return unansweredAt.addingTimeInterval(Pace.unanswered) }
        if isDue { return now }
        if let missedAt { return missedAt.addingTimeInterval(Pace.missing) }
        return askedAt?.addingTimeInterval(Pace.repositories) ?? now
    }

    /// The plate is asked for by whose it is, so not before that's known.
    private func plateDue(at now: Date) -> Date? {
        guard viewer != nil else { return nil }
        if let unanswered = store.plateUnansweredAt { return unanswered.addingTimeInterval(Pace.unansweredPlate) }
        return store.plateAt?.addingTimeInterval(Pace.plate) ?? now
    }

    private func isIn(_ date: Date?) -> Bool { date.map { $0.timeIntervalSince(now) < 0.01 } == true }

    // MARK: The round

    func askEverythingDue() async {
        if trouble != nil || isIn(viewerAt?.addingTimeInterval(Pace.viewer) ?? now) { await askViewer() }
        guard !isHalted else { return }
        let wants = allWants()
        see(wants)
        await askIDs(wanted(wants))
        await askPulses(wanted(wants).filter { store.pulls[$0.key].map { isIn(pulseDue($0, at: now)) } == true })
        await askWhole(wanted(wants))
        await askStacks(wants.stacks)
        // The rows a stack turned out to have.
        await askIDs(rows(of: wants.stacks))
        await askWhole(rows(of: wants.stacks))
        await askRepositories(wants.repositories)
        await askBranches(wants.branches)
        if wants.plate, isIn(plateDue(at: now)) { await askPlate() }
        let shown = wanted(wants).union(wants.plate ? Set(store.plate?.everyone.map(\.name) ?? []) : [])
        await askMergeStates(shown, rows: rows(of: wants.stacks))
        await recordPulses(shown)
        // What got no answer before goes last, each by itself: waiting for it holds nothing else back.
        let again = shown.filter { store.pulls[$0.key]?.unansweredAt != nil }
        if !again.isEmpty {
            await askIDs(again, again: true)
            await askWhole(again, again: true)
            // Those whose id was what had no answer.
            await askWhole(again)
            await askMergeStates(again, rows: rows(of: wants.stacks))
            await recordPulses(again)
        }
        await askAllowance()
        // GitHub answers again only once a whole round has gone through: till then the wait goes on growing, and cards say what they said.
        guard !isHalted else { return }
        failures = 0
        if trouble != nil {
            trouble = nil
            changes.everything = true
        }
        // Last, and no part of whether GitHub answers: a few it fails on stop only those left.
        await askItems(wants.items)
        await askSearches(wants.searches)
    }

    private func askViewer() async {
        viewerAt = now
        do throws(GitHubTrouble) {
            let login = try await client.viewer()
            if let before = store.viewer, before.caseInsensitiveCompare(login) != .orderedSame {
                // Another account: what was known may not be theirs to see.
                let visits = store.visits
                store = HubStore()
                store.visits = visits
                plate = nil
                surroundings = nil
                see(allWants())
                changes.everything = true
            }
            store.viewer = login
            viewer = login
            if trouble != nil {
                for key in store.pulls.keys { store.pulls[key]?.pulsedAt = nil }
            }
            unansweredInARow = 0
            retryAt = nil
            // This answer says these are over; that GitHub is reached again takes a whole round to say.
            switch trouble {
            case .signedOut, .notInstalled, .limited:
                trouble = nil
                changes.everything = true
            default: break
            }
            tell()
        } catch {
            // Asked for first again, once the wait is over. No card can say whose turn it is without it, so no answer in time is
            // said on them, as a server's error is.
            viewerAt = nil
            failed(error == .tooMuch ? .server(504) : error)
        }
    }

    private func failed(_ error: GitHubTrouble) {
        isHalted = true
        switch error {
        // Nothing is wrong with GitHub: what wasn't answered is asked again a little later.
        case .cancelled, .tooMuch, .notFound:
            retryAt = now.addingTimeInterval(Pace.offline[2])
            return
        case .offline, .server:
            failures += 1
            retryAt = now.addingTimeInterval(Pace.offline[min(failures, Pace.offline.count) - 1])
        case .signedOut, .notInstalled:
            retryAt = now.addingTimeInterval(Pace.signedOut)
        case .limited(let until):
            retryAt = until.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(Pace.limited)
        }
        if trouble != error {
            trouble = error
            changes.everything = true
        }
        tell()
    }

    /// One asked for by itself got no answer in time, and says so: the rest goes on, unless that's so of a few in a row.
    private func unanswered() {
        unansweredInARow += 1
        if unansweredInARow >= Pace.slowForAll { failed(.tooMuch) } else { tell() }
    }

    /// Asks `items` in batches of `size`, a few at once, halving a batch that was too much. `alone` marks one that was still too much by
    /// itself.
    private func inBatches<Item: Sendable>(_ items: [Item], of size: Int, _ ask: @escaping @MainActor ([Item]) async throws(GitHubTrouble) -> Void,
                                           alone: @escaping @MainActor (Item) -> Void) async {
        let batches = stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
        for start in stride(from: 0, to: batches.count, by: Pace.atOnce) {
            let atOnce = batches[start..<min(start + Pace.atOnce, batches.count)].map { batch in Task { await self.one(batch, ask, alone: alone) } }
            for asking in atOnce { await asking.value }
        }
    }

    private func one<Item: Sendable>(_ batch: [Item], _ ask: @MainActor ([Item]) async throws(GitHubTrouble) -> Void,
                                     alone: @MainActor (Item) -> Void) async {
        guard !isHalted else { return }
        do throws(GitHubTrouble) {
            try await ask(batch)
            unansweredInARow = 0
            tell()
        } catch {
            guard error == .tooMuch else { return failed(error) }
            guard batch.count > 1 else {
                alone(batch[0])
                return unanswered()
            }
            await one(Array(batch[..<(batch.count / 2)]), ask, alone: alone)
            await one(Array(batch[(batch.count / 2)...]), ask, alone: alone)
        }
    }

    // MARK: Pull requests

    /// `again` for those that got no answer before, and only them: the others are asked together.
    private func askIDs(_ names: Set<PullName>, again: Bool = false) async {
        let unknown = names.filter { name in
            guard let entry = store.pulls[name.key], entry.id == nil, (entry.unansweredAt != nil) == again else { return false }
            if let unanswered = entry.unansweredAt { return isIn(unanswered.addingTimeInterval(Pace.unanswered)) }
            return entry.isDue || isIn(entry.missedAt?.addingTimeInterval(Pace.missing) ?? now)
        }
        await inBatches(unknown.sorted(), of: again ? 1 : GitHubBatch.pulses) { [self] batch async throws(GitHubTrouble) in
            let found = try await client.ids(of: batch)
            for name in batch {
                if let id = found[name] {
                    let before = answer(name)
                    store.pulls[name.key]?.id = id
                    store.pulls[name.key]?.missedAt = nil
                    store.pulls[name.key]?.unansweredAt = nil
                    if answer(name) != before { changes.pulls.insert(name) }
                } else {
                    missed(name)
                }
            }
        } alone: { [self] name in
            gotNoAnswer(name)
        }
    }

    private func gotNoAnswer(_ name: PullName) {
        let before = answer(name)
        store.pulls[name.key]?.unansweredAt = now
        if answer(name) != before { changes.pulls.insert(name) }
    }

    /// The viewer's own and what's asked of them first.
    private func ordered(_ names: some Sequence<PullName>) -> [Asked] {
        let asked = Set(store.plate?.asked.map(\.name) ?? [])
        func rank(_ name: PullName) -> Int {
            if isViewers(name) { 0 } else if asked.contains(name) { 1 } else { 2 }
        }
        return names.sorted { (rank($0), $0) < (rank($1), $1) }.compactMap { name in
            store.pulls[name.key]?.id.map { Asked(name: name, id: $0) }
        }
    }

    private func isViewers(_ name: PullName) -> Bool {
        guard let viewer else { return false }
        return store.pulls[name.key]?.facts?.author.isLogin(viewer) == true
    }

    private func askPulses(_ names: Set<PullName>) async {
        let rows = rows(of: allWants().stacks)
        let due = ordered(names)
        lastPulseAt = due.isEmpty ? lastPulseAt : now
        for item in due { store.pulls[item.name.key]?.pulsedAt = now }
        await inBatches(due, of: GitHubBatch.pulses) { [self] batch async throws(GitHubTrouble) in
            let merging = Set(batch.filter { isViewers($0.name) || rows.contains($0.name) }.map(\.id))
            let sent = now
            let pulses = try await client.pulses(batch.map(\.id), merging: merging)
            for item in batch {
                guard var entry = store.pulls[item.name.key] else { continue }
                let before = answer(item.name)
                if let pulse = pulses[item.id], let facts = entry.facts {
                    if entry.print.map({ $0 != pulse.print }) == true || facts.head != pulse.head {
                        entry.isDue = true
                        entry.newPrint = pulse.print
                    } else {
                        entry.confirmedAt = sent
                        entry.isAsked = true
                        entry.print = pulse.print
                        entry.newPrint = nil
                    }
                } else {
                    // Gone, or not to be seen: asking for the whole says.
                    entry.isDue = true
                }
                store.pulls[item.name.key] = entry
                if answer(item.name) != before { changes.pulls.insert(item.name) }
            }
        } alone: { _ in
            // The next pulse is its next asking.
        }
    }

    private func askWhole(_ names: Set<PullName>, again: Bool = false) async {
        let rows = rows(of: allWants().stacks)
        let due = ordered(names.filter { name in
            store.pulls[name.key].map { ($0.unansweredAt != nil) == again && isIn(wholeDue($0, at: now)) } == true
        })
        await inBatches(due, of: again ? 1 : GitHubBatch.whole) { [self] batch async throws(GitHubTrouble) in
            let merging = Set(batch.filter { isViewers($0.name) || rows.contains($0.name) }.map(\.id))
            try await askWhole(batch, merging: merging)
        } alone: { [self] item in
            gotNoAnswer(item.name)
        }
    }

    private func askWhole(_ batch: [Asked], merging: Set<String>) async throws(GitHubTrouble) {
        // An answer says how things were when it was asked for: one that was under way is no answer to who asks after.
        let sent = now
        // Cleared before the call, so that a refresh asked for during it stands.
        for item in batch { store.pulls[item.name.key]?.isDue = false }
        let found: [String: PullFacts]
        do throws(GitHubTrouble) {
            found = try await client.pulls(batch.map(\.id), merging: merging)
        } catch {
            for item in batch { store.pulls[item.name.key]?.isDue = true }
            throw error
        }
        for item in batch {
            if let facts = found[item.id] {
                take(facts, for: item.name, sent: sent, asksMergeState: merging.contains(item.id))
            } else {
                missed(item.name)
            }
        }
    }

    /// Whose it is, and which are rows, is known only once they're in: those whose merge state wasn't asked are asked again with it.
    private func askMergeStates(_ names: Set<PullName>, rows: Set<PullName>) async {
        let lacking = names.filter { name in
            guard let entry = store.pulls[name.key], let facts = entry.facts, facts.state == .open, entry.isAsked, entry.unansweredAt == nil else {
                return false
            }
            return facts.mergeState == .unknown && entry.unsettledAt == nil && (isViewers(name) || rows.contains(name))
        }
        await inBatches(ordered(lacking), of: GitHubBatch.whole) { [self] batch async throws(GitHubTrouble) in
            try await askWhole(batch, merging: Set(batch.map(\.id)))
        } alone: { [self] item in
            gotNoAnswer(item.name)
        }
    }

    /// The pulse of what was just asked whole for the first time, for the next one to be held against.
    private func recordPulses(_ names: Set<PullName>) async {
        let rows = rows(of: allWants().stacks)
        let new = names.filter { name in
            guard let entry = store.pulls[name.key] else { return false }
            return entry.print == nil && entry.facts?.state == .open
        }
        await inBatches(ordered(new), of: GitHubBatch.pulses) { [self] batch async throws(GitHubTrouble) in
            let merging = Set(batch.filter { isViewers($0.name) || rows.contains($0.name) }.map(\.id))
            for item in batch { store.pulls[item.name.key]?.pulsedAt = now }
            let pulses = try await client.pulses(batch.map(\.id), merging: merging)
            for item in batch { store.pulls[item.name.key]?.print = pulses[item.id]?.print }
            lastPulseAt = now
        } alone: { _ in
        }
    }

    private func missed(_ name: PullName) {
        let before = answer(name)
        store.pulls[name.key]?.missedAt = now
        store.pulls[name.key]?.isAsked = true
        store.pulls[name.key]?.isDue = false
        store.pulls[name.key]?.unsettledAt = nil
        store.pulls[name.key]?.unansweredAt = nil
        if answer(name) != before { changes.pulls.insert(name) }
    }

    private func take(_ facts: PullFacts, for name: PullName, sent: Date, asksMergeState: Bool) {
        guard var entry = store.pulls[name.key] else { return }
        let before = answer(name), noticed = entry.noticed
        var facts = facts
        let old = entry.facts
        if old?.head != facts.head { (entry.unsettledAt, entry.retries) = (nil, 0) }
        var isUnsettled = false
        if facts.state == .open {
            // While GitHub works it out, what it last said of this commit stands, but for a yes.
            if facts.mergeable == .unknown {
                isUnsettled = true
                if let old, old.head == facts.head { facts.mergeable = old.mergeable }
            }
            if asksMergeState, facts.mergeState == .unknown {
                isUnsettled = true
                if let old, old.head == facts.head, ![.clean, .hasHooks, .unstable].contains(old.mergeState) { facts.mergeState = old.mergeState }
            } else if !asksMergeState, let old, old.head == facts.head {
                facts.mergeState = old.mergeState
            }
        }
        notice(facts, after: old, in: &entry)
        entry.facts = facts
        entry.fetchedAt = now
        entry.confirmedAt = sent
        entry.isAsked = true
        entry.missedAt = nil
        entry.unansweredAt = nil
        entry.print = entry.newPrint ?? entry.print
        entry.newPrint = nil
        entry.plateStamp = store.plate?.everyone.first { $0.name == name }?.updatedAt ?? entry.plateStamp
        if !isUnsettled {
            (entry.unsettledAt, entry.retries) = (nil, 0)
        } else if let since = entry.unsettledAt {
            if entry.retries < Pace.unsettled.count, isIn(since.addingTimeInterval(Pace.unsettled[entry.retries])) { entry.retries += 1 }
        } else {
            entry.unsettledAt = now
        }
        entry.runningSince = facts.state == .open && facts.checks.running > 0 ? entry.runningSince ?? now : nil
        store.pulls[name.key] = entry
        if answer(name) != before || entry.noticed != noticed { changes.pulls.insert(name) }
        // A row brings the stack as it is now; one that changed where it stands makes a chain made by hand be worked out again.
        for (key, stack) in store.stacks where stack.facts?.rows.contains(where: { $0.name == name }) == true {
            if let new = facts.stack, new.id != nil, new.id == stack.facts?.id {
                take(new, under: key, at: now, confirmed: sent)
            } else if stack.facts?.number == nil, old.map({ $0.state != facts.state || $0.base != facts.base }) == true {
                store.stacks[key]?.isDue = true
            } else if let id = stack.facts?.id, old?.stack?.id == id, key != name.key {
                // It has left: the one the stack is asked by says what's left of it, though it has merged.
                store.pulls[key]?.isDue = true
            }
        }
    }

    /// What this Mac notices itself, as GitHub gives no date or no trace for it.
    private func notice(_ facts: PullFacts, after old: PullFacts?, in entry: inout PullEntry) {
        if let old, old.head != facts.head {
            // A commit nothing was seen to pass on leaves what's expected as it was.
            if !entry.passedHere.isEmpty { entry.noticed.passedBefore = entry.passedHere.sorted() }
            entry.passedHere = []
            entry.noticed.failedHere = [:]
        }
        if entry.noticed.head != facts.head { entry.noticed.headSeenAt = now }
        entry.noticed.head = facts.head
        for check in facts.checks.all {
            switch check.result {
            case .passed: entry.passedHere.insert(check.name)
            case .failed: entry.noticed.failedHere[check.name] = check.job ?? 0
            case .running, .skipped: break
            }
        }
        switch facts.mergeable {
        case .conflicting: if entry.lastMergeable == .yes { entry.noticed.conflictsSince = now }
        case .yes: entry.noticed.conflictsSince = nil
        case .unknown: break
        }
        switch facts.mergeState {
        case .behind:
            if let last = entry.lastMergeState, last != .behind { entry.noticed.behindSince = now }
        case .unknown: break
        default: entry.noticed.behindSince = nil
        }
        if facts.mergeable != .unknown { entry.lastMergeable = facts.mergeable }
        if facts.mergeState != .unknown { entry.lastMergeState = facts.mergeState }
    }

    // MARK: Stacks

    private func askStacks(_ names: Set<StackName>) async {
        var open: [RepoName: [OpenPull]] = [:]
        for name in names.sorted(by: { $0.pull < $1.pull }) where !isHalted {
            guard let entry = store.pulls[name.pull.key], let pull = entry.facts else { continue }
            if let stack = pull.stack {
                take(stack, under: name.pull.key, at: entry.fetchedAt, confirmed: entry.confirmedAt)
                store.stacks[name.pull.key]?.isDue = false
                continue
            }
            let kept = store.stacks[name.pull.key]
            guard isIn(stackDue(kept, at: now)) else { continue }
            store.stacks[name.pull.key]?.isDue = false
            store.stacks[name.pull.key]?.askedAt = now
            let sent = now
            do throws(GitHubTrouble) {
                // GitHub's own, which the pull request that names it has left, is asked for by its id.
                if kept?.facts?.isGitHubs == true, let id = kept?.facts?.id, let stack = try await client.stack(id: id) {
                    take(stack, under: name.pull.key, at: now, confirmed: sent)
                } else {
                    if open[name.pull.repo] == nil { open[name.pull.repo] = try await openPulls(of: name.pull.repo) }
                    take(chain(holding: name.pull, pull, after: kept?.facts, among: open[name.pull.repo] ?? []), under: name.pull.key, at: now, confirmed: sent)
                }
                unansweredInARow = 0
                tell()
            } catch {
                store.stacks[name.pull.key]?.isDue = true
                guard error == .tooMuch else {
                    failed(error)
                    continue
                }
                store.stacks[name.pull.key]?.unansweredAt = now
                changes.pulls.formUnion([name.pull] + (kept?.facts?.rows.map(\.name) ?? []))
                unanswered()
            }
        }
    }

    private func openPulls(of repo: RepoName) async throws(GitHubTrouble) -> [OpenPull] {
        do throws(GitHubTrouble) {
            return try await client.openPulls(of: repo)
        } catch {
            if error == .notFound { return [] }
            throw error
        }
    }

    /// A chain made by hand: the open ones as their branches have them now, over those this Mac saw merge.
    private func chain(holding name: PullName, _ pull: PullFacts, after kept: StackFacts?, among open: [OpenPull]) -> StackFacts {
        let before = kept?.rows ?? []
        let isOpen = Set(open.map(\.name))
        let anchor = ([name] + before.map(\.name)).first { isOpen.contains($0) }
        // The last one open is a chain of its own over those that merged.
        let last = anchor.flatMap { anchor in open.first { $0.name == anchor } }
        var stack = anchor.flatMap { StackFacts.chain(containing: $0, among: open, defaultBranch: pull.defaultBranch) }
            ?? StackFacts(base: last?.base ?? kept?.base ?? pull.base, rows: last.map { [StackFacts.Row(name: $0.name, id: $0.id)] } ?? [])
        let isThere = Set(stack.rows.map(\.name))
        var below: [StackFacts.Row] = []
        for row in before where !isThere.contains(row.name) && !isOpen.contains(row.name) {
            let facts = store.pulls[row.name.key]?.facts
            if facts?.state == .closed { continue }
            // Gone from the open ones and not yet asked since: kept where it was until it says why.
            if facts?.state != .merged { store.pulls[row.name.key]?.isDue = true }
            below.append(row)
        }
        stack.rows = below + stack.rows
        if stack.rows.isEmpty { stack.rows = [StackFacts.Row(name: name, id: pull.id)] }
        for index in stack.rows.indices {
            guard let facts = store.pulls[stack.rows[index].name.key]?.facts else { continue }
            stack.rows[index].state = facts.state
            stack.rows[index].mergedAt = facts.mergedAt
            stack.rows[index].mergedBy = facts.mergedBy
        }
        return stack
    }

    /// Puts a stack in place under `key`, unless what's there was asked after `asked`.
    private func take(_ stack: StackFacts, under key: String, at asked: Date?, confirmed: Date?) {
        guard var entry = store.stacks[key] else { return }
        let before = entry.facts.map { known($0, under: entry) }
        let wasUnanswered = entry.unansweredAt != nil
        entry.unansweredAt = nil
        if let asked, asked >= entry.factsAt ?? .distantPast {
            entry.facts = stack
            entry.factsAt = asked
        }
        if let confirmed {
            entry.confirmedAt = max(confirmed, entry.confirmedAt ?? confirmed)
            entry.isAsked = true
        }
        store.stacks[key] = entry
        for row in entry.facts?.rows ?? [] { see(row.name, id: row.id, at: now) }
        guard let facts = entry.facts, wasUnanswered || known(facts, under: entry) != before else { return }
        changes.pulls.formUnion(facts.rows.map(\.name))
        changes.pulls.formUnion(before?.facts?.rows.map(\.name) ?? [])
        // The one that names it may have left it, and is told all the same.
        if let name = PullName(key) { changes.pulls.insert(name) }
    }

    private func known(_ facts: StackFacts, under entry: StackEntry) -> Known<StackFacts> {
        let isFresh = entry.isAsked && trouble == nil
        return .facts(facts, asOf: isFresh ? nil : entry.confirmedAt)
    }

    // MARK: Repositories and the plate

    private func askRepositories(_ names: Set<RepoName>) async {
        let due = names.filter { name in store.repositories[name.key].map { isIn(repositoryDue($0, at: now)) } == true }
        await inBatches(due.sorted { $0.key < $1.key }, of: GitHubBatch.whole) { [self] batch async throws(GitHubTrouble) in
            for name in batch {
                store.repositories[name.key]?.isDue = false
                store.repositories[name.key]?.askedAt = now
            }
            let sent = now
            let found: [RepoName: RepoFacts]
            do throws(GitHubTrouble) {
                found = try await client.repositories(batch)
            } catch {
                for name in batch { store.repositories[name.key]?.isDue = true }
                throw error
            }
            for name in batch {
                let before = answer(name)
                store.repositories[name.key]?.unansweredAt = nil
                if let facts = found[name] {
                    store.repositories[name.key]?.facts = facts
                    store.repositories[name.key]?.notice(facts.main)
                    store.repositories[name.key]?.confirmedAt = sent
                    store.repositories[name.key]?.missedAt = nil
                } else {
                    store.repositories[name.key]?.missedAt = now
                }
                store.repositories[name.key]?.isAsked = true
                if answer(name) != before { changes.repositories.insert(name) }
            }
        } alone: { [self] name in
            let before = answer(name)
            store.repositories[name.key]?.unansweredAt = now
            if answer(name) != before { changes.repositories.insert(name) }
        }
    }

    private func askBranches(_ branches: Set<BaseBranch>) async {
        for branch in branches.sorted(by: { $0.key < $1.key }) where !isHalted {
            guard let entry = store.branches[branch.key], isIn(branchDue(entry, at: now)) else { continue }
            store.branches[branch.key]?.isDue = false
            store.branches[branch.key]?.askedAt = now
            let sent = now
            do throws(GitHubTrouble) {
                let found = try await self.branch(branch)
                store.branches[branch.key]?.unansweredAt = nil
                if let found {
                    if found != entry.facts || entry.unansweredAt != nil { changes.repositories.insert(branch.repository) }
                    store.branches[branch.key]?.facts = found
                    store.branches[branch.key]?.confirmedAt = sent
                }
                store.branches[branch.key]?.missedAt = found == nil ? now : nil
                store.branches[branch.key]?.isAsked = true
                unansweredInARow = 0
                tell()
            } catch {
                store.branches[branch.key]?.isDue = true
                guard error == .tooMuch else {
                    failed(error)
                    continue
                }
                store.branches[branch.key]?.unansweredAt = now
                changes.repositories.insert(branch.repository)
                unanswered()
            }
        }
    }

    private func branch(_ branch: BaseBranch) async throws(GitHubTrouble) -> BranchFacts? {
        do throws(GitHubTrouble) {
            return try await client.branch(branch.name, of: branch.repository)
        } catch {
            if error == .notFound { return nil }
            throw error
        }
    }

    /// Each by itself. One GitHub fails on is that card's trouble alone, as one it's slow for is: the rest of what's known stands.
    private func askSearches(_ searches: Set<SearchText>) async {
        let due = searches.filter { search in store.searches[search.text].map { isIn(searchDue($0, at: now)) } == true }
        await inBatches(due.sorted { $0.text < $1.text }, of: 1) { [self] batch async throws(GitHubTrouble) in
            for search in batch {
                store.searches[search.text]?.isDue = false
                store.searches[search.text]?.askedAt = now
                let sent = now
                let found: SearchFacts
                do throws(GitHubTrouble) {
                    found = try await client.search(search)
                } catch {
                    store.searches[search.text]?.isDue = true
                    if case .server = error { throw .tooMuch }
                    throw error
                }
                let before = answer(search)
                store.searches[search.text]?.facts = found
                store.searches[search.text]?.confirmedAt = sent
                store.searches[search.text]?.isAsked = true
                store.searches[search.text]?.unansweredAt = nil
                if answer(search) != before { changes.searches.insert(search) }
            }
        } alone: { [self] search in
            let before = answer(search)
            store.searches[search.text]?.unansweredAt = now
            if answer(search) != before { changes.searches.insert(search) }
        }
    }

    /// Each by itself, as each is a question of its own, and as a search's its trouble is that card's alone.
    private func askItems(_ items: Set<ItemName>) async {
        let due = items.filter { item in store.items[item.key].map { isIn(itemDue($0, at: now)) } == true }
        await inBatches(due.sorted { $0.key < $1.key }, of: 1) { [self] batch async throws(GitHubTrouble) in
            for item in batch {
                store.items[item.key]?.isDue = false
                store.items[item.key]?.askedAt = now
                let sent = now
                let found: ItemFacts?
                do throws(GitHubTrouble) {
                    found = try await client.item(item)
                } catch {
                    store.items[item.key]?.isDue = true
                    if case .server = error { throw .tooMuch }
                    throw error
                }
                let before = answer(item)
                store.items[item.key]?.unansweredAt = nil
                if let found {
                    store.items[item.key]?.facts = found
                    store.items[item.key]?.confirmedAt = sent
                }
                store.items[item.key]?.missedAt = found == nil ? now : nil
                store.items[item.key]?.isAsked = true
                if answer(item) != before { changes.items.insert(item) }
            }
        } alone: { [self] item in
            let before = answer(item)
            store.items[item.key]?.unansweredAt = now
            if answer(item) != before { changes.items.insert(item) }
        }
    }

    private func askPlate() async {
        guard !isHalted, let viewer else { return }
        store.plateAt = now
        store.plateUnansweredAt = nil
        isAskingPlate = true
        defer { isAskingPlate = false }
        do throws(GitHubTrouble) {
            let found = try await client.plate(of: viewer)
            unansweredInARow = 0
            if found != plate {
                changes.plate = true
                plate = found
                store.plate = found
            }
        } catch {
            // Not asked, so nothing kept of it is given as fresh.
            store.plateAt = nil
            guard error == .tooMuch else { return failed(error) }
            store.plateUnansweredAt = now
            return unanswered()
        }
        // Only what moved since its facts were asked is asked for whole. A pulse says of the rest, as checks move nothing the list dates.
        var unmoved: Set<PullName> = []
        for listed in plate?.everyone ?? [] {
            see(listed.name, id: listed.id, at: now)
            guard let entry = store.pulls[listed.name.key] else { continue }
            if entry.facts == nil || entry.plateStamp != listed.updatedAt {
                store.pulls[listed.name.key]?.isDue = true
            } else if entry.facts?.state != .merged {
                unmoved.insert(listed.name)
            }
        }
        tell()
        await askPulses(unmoved)
        await askWhole(Set(plate?.everyone.map(\.name) ?? []))
        // Nothing else asks for those on no board: the plate is asked for again once GitHub answers.
        if isHalted { store.plateAt = nil }
    }

    private func askAllowance() async {
        guard !isHalted, let left = await client.allowance else { return }
        store.allowanceLeft = left.left
        if left.left < Pace.fewest, left.renewsAt > now { failed(.limited(until: left.renewsAt)) }
    }
}
