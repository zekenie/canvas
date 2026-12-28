import AppKit
import Canvas
import Foundation
import Observation

/// What a board shows, or a command asks, of GitHub.
public struct GitHubWants: Equatable, Sendable {
    public var pulls: Set<PullName>
    /// Each asked with the pull request that names it, its rows too.
    public var stacks: Set<StackName>
    public var repositories: Set<RepoName>
    /// A branch whose checks matter: the base of a stack that may be landed.
    public var branches: Set<BaseBranch>
    public var searches: Set<SearchText>
    /// What's on the person's plate, on a board or not.
    public var plate: Bool

    public init(pulls: Set<PullName> = [], stacks: Set<StackName> = [], repositories: Set<RepoName> = [], branches: Set<BaseBranch> = [],
                searches: Set<SearchText> = [], plate: Bool = false) {
        self.pulls = pulls
        self.stacks = stacks
        self.repositories = repositories
        self.branches = branches
        self.searches = searches
        self.plate = plate
    }

    public var isEmpty: Bool { pulls.isEmpty && stacks.isEmpty && repositories.isEmpty && branches.isEmpty && searches.isEmpty && !plate }

    mutating func formUnion(_ other: GitHubWants) {
        pulls.formUnion(other.pulls)
        stacks.formUnion(other.stacks)
        repositories.formUnion(other.repositories)
        branches.formUnion(other.branches)
        searches.formUnion(other.searches)
        plate = plate || other.plate
    }
}

public struct BaseBranch: Hashable, Sendable {
    public let repository: RepoName
    public let name: String

    public init(_ name: String, of repository: RepoName) {
        self.repository = repository
        self.name = name
    }

    var key: String { "\(repository.key)/\(name)" }
}

/// What a batch of answers changed, as boards are told it.
struct GitHubChanges {
    var pulls: Set<PullName> = []
    var repositories: Set<RepoName> = []
    var searches: Set<SearchText> = []
    /// Cards an agent began or stopped watching.
    var cards: Set<ShapeID> = []
    var plate = false
    /// What can be asked changed (trouble, or whose account it is): everything may read differently.
    var everything = false

    var isEmpty: Bool { pulls.isEmpty && repositories.isEmpty && searches.isEmpty && cards.isEmpty && !plate && !everything }
}

/// A board's hold on the hub: what it shows, whose timers the hub may go by, and where it hears of changes.
@MainActor
final class GitHubLease {
    fileprivate(set) var wants = GitHubWants()
    let scheduler: any Scheduler
    /// Whether the board is in a window.
    let isSeen: @MainActor () -> Bool
    let heard: @MainActor (GitHubChanges) -> Void

    init(scheduler: any Scheduler, isSeen: @escaping @MainActor () -> Bool, heard: @escaping @MainActor (GitHubChanges) -> Void) {
        self.scheduler = scheduler
        self.isSeen = isSeen
        self.heard = heard
    }
}

/// What's known of GitHub, for the whole app: one, held by the plugin's value, and read by a service of each editor (`GitHubBoard`). It asks
/// for what open boards show, keeps it on this Mac, and tells the boards what changed. It writes no board, ever.
@MainActor
@Observable
public final class GitHubHub {
    @ObservationIgnored public let client: any GitHubClient
    /// Where it's kept between launches (`facts.json`, `allowed/`); nil for memory only.
    @ObservationIgnored public let folder: URL?
    @ObservationIgnored let clock: @Sendable () -> Date
    /// What a person answered agents, on this Mac.
    @ObservationIgnored public let answers: Answers

    /// Whose account it is, once it's known.
    public internal(set) var viewer: String?
    /// Why nothing can be asked now; nil while it can.
    public internal(set) var trouble: GitHubTrouble?
    public internal(set) var plate: Plate?
    /// +1 each time what's known changes: what a view that reads it here observes.
    public private(set) var revision = 0

    @ObservationIgnored var store = HubStore()
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private let writer = HubWriter()
    @ObservationIgnored private var saving: ScheduledTask?
    @ObservationIgnored var isUnsaved = false

    @ObservationIgnored private(set) var leases: [GitHubLease] = []
    @ObservationIgnored private var timer: ScheduledTask?
    @ObservationIgnored private var isAppVisible = true
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    /// A round of asking is under way.
    @ObservationIgnored public private(set) var isAsking = false
    /// While the plate is being asked for, or what's on it: it isn't known till then, though `plateAt` is set.
    @ObservationIgnored var isAskingPlate = false
    #if DEBUG
    /// How many rounds there have been (debug builds, for tests).
    @ObservationIgnored public private(set) var rounds = 0
    #endif
    @ObservationIgnored var changes = GitHubChanges()
    /// Nothing but what somebody waits for is asked before this: names just shown are asked together, and trouble is waited out.
    @ObservationIgnored var holdUntil: Date?
    @ObservationIgnored var retryAt: Date?
    @ObservationIgnored var failures = 0
    @ObservationIgnored var viewerAt: Date?
    @ObservationIgnored var lastPulseAt: Date?
    /// A call of the round under way got no answer, so nothing more is asked in it.
    @ObservationIgnored var isHalted = false
    /// How many in a row, each asked for by itself in the round under way, got no answer in time.
    @ObservationIgnored var unansweredInARow = 0
    @ObservationIgnored private var waiters: [Waiter] = []

    /// Made before any editor is, and asks for nothing until one reads it (`GitHubBoard`), whose timers it goes by. `clock` is the time of
    /// day, which a scheduler doesn't know.
    public nonisolated init(client: any GitHubClient, folder: URL? = nil, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.folder = folder
        self.clock = clock
        answers = Answers(folder: folder?.appending(path: "allowed", directoryHint: .isDirectory))
    }

    isolated deinit {
        for (center, observer) in observers { center.removeObserver(observer) }
    }

    /// The environment's name for the folder, for a test or a second app.
    public nonisolated static let folderKey = "CANVAS_GITHUB_FOLDER"

    /// The app's: `CANVAS_GITHUB_FOLDER` if it's set, else `~/Library/Application Support/InfiniteCanvas/github`.
    public nonisolated static func standardFolder(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let path = environment[folderKey], !path.isEmpty { return URL(filePath: path, directoryHint: .isDirectory) }
        return URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
            .appending(path: "Library/Application Support/InfiniteCanvas/github", directoryHint: .isDirectory)
    }

    public var now: Date { clock() }

    // MARK: What's known

    public func known(_ name: PullName) -> Known<PullFacts> {
        _ = revision
        return answer(name)
    }
    /// The stack a pull request is in, whichever of its rows it's asked by.
    public func known(_ name: StackName) -> Known<StackFacts> {
        _ = revision
        return answer(name)
    }
    public func known(_ name: RepoName) -> Known<RepoFacts> {
        _ = revision
        return answer(name)
    }
    public func known(_ text: SearchText) -> Known<SearchFacts> {
        _ = revision
        return answer(text)
    }
    public func branch(_ name: String, of repo: RepoName) -> Known<BranchFacts> {
        _ = revision
        if let entry = store.branches[BaseBranch(name, of: repo).key] {
            return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil,
                         isUnanswered: entry.unansweredAt != nil)
        }
        let repository = answer(repo)
        return switch repository {
        case .facts(let facts, let asOf) where facts.main.name == name: .facts(facts.main, asOf: asOf)
        case .trouble(let trouble, let last): .trouble(trouble, last: last?.main.name == name ? last?.main : nil)
        default: .waiting
        }
    }
    public func noticed(_ name: PullName) -> Noticed {
        _ = revision
        return store.pulls[name.key]?.noticed ?? Noticed()
    }

    /// `known`, read without observing: for a board, which says itself what changed.
    func answer(_ name: PullName) -> Known<PullFacts> {
        guard let entry = store.pulls[name.key] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        // What's merged stays so.
        if let facts = entry.facts, facts.state == .merged { return .facts(facts, asOf: nil) }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil,
                     isUnanswered: entry.unansweredAt != nil, freshFor: entry.facts?.state == .closed ? Self.closedFreshFor : Self.freshFor)
    }

    func answer(_ name: RepoName) -> Known<RepoFacts> {
        guard let entry = store.repositories[name.key] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: entry.missedAt != nil,
                     isUnanswered: entry.unansweredAt != nil)
    }

    func answer(_ text: SearchText) -> Known<SearchFacts> {
        guard let entry = store.searches[text.text] else { return trouble.map { .trouble($0, last: nil) } ?? .waiting }
        return known(entry.facts, confirmed: entry.confirmedAt, isAsked: entry.isAsked, isMissing: false, isUnanswered: entry.unansweredAt != nil)
    }

    func answer(_ name: StackName) -> Known<StackFacts> {
        if let entry = stackEntry(holding: name.pull), let facts = entry.facts {
            // What has all merged stays so.
            if facts.rows.allSatisfy({ $0.state == .merged }) { return .facts(facts, asOf: nil) }
            // A stack of GitHub's is said by its pull requests, and one that has merged is never asked again: the pulse of a row that
            // hasn't, and is still in it, says so too.
            let rows = facts.isGitHubs ? facts.rows.filter { $0.state != .merged }.compactMap { store.pulls[$0.name.key] }
                .filter { $0.facts?.stack?.id == facts.id } : []
            let confirmed = (rows.filter(\.isAsked).compactMap(\.confirmedAt) + [entry.confirmedAt].compactMap { $0 }).max()
            return known(facts, confirmed: confirmed, isAsked: entry.isAsked, isMissing: false, isUnanswered: entry.unansweredAt != nil,
                         freshFor: facts.next == nil ? Self.closedFreshFor : Self.freshFor)
        }
        if trouble == nil, store.stacks[name.pull.key]?.unansweredAt != nil { return .trouble(.tooMuch, last: nil) }
        switch answer(name.pull) {
        case .facts(let facts, let asOf):
            return facts.stack.map { .facts($0, asOf: asOf) } ?? .waiting
        case .trouble(let trouble, let last):
            return .trouble(trouble, last: last?.stack)
        case .waiting:
            return .waiting
        }
    }

    /// The stack kept that holds `name`: the one asked by it, else any with it as a row.
    func stackEntry(holding name: PullName) -> StackEntry? {
        if let entry = store.stacks[name.key], entry.facts != nil { return entry }
        return store.stacks.values.filter { $0.facts?.rows.contains { $0.name == name } == true }
            .max { ($0.factsAt ?? .distantPast) < ($1.factsAt ?? .distantPast) }
    }

    /// Older than this, facts say when they're from: longer than any ordinary wait between two askings.
    private static let freshFor: TimeInterval = 600
    /// The same for what has closed, which has no pulse: a little over the sweep, the only time it's asked.
    private static let closedFreshFor = Pace.sweep + 60

    private func known<Facts: Equatable & Sendable>(_ facts: Facts?, confirmed: Date?, isAsked: Bool, isMissing: Bool, isUnanswered: Bool,
                                                    freshFor: TimeInterval = GitHubHub.freshFor) -> Known<Facts> {
        if isMissing { return .trouble(.notFound, last: facts) }
        if let trouble {
            switch trouble {
            case .offline, .server, .tooMuch: return facts.map { .facts($0, asOf: confirmed) } ?? .trouble(trouble, last: nil)
            default: return .trouble(trouble, last: facts)
            }
        }
        if isUnanswered { return .trouble(.tooMuch, last: facts) }
        guard let facts else { return .waiting }
        let isFresh = isAsked && confirmed.map { now.timeIntervalSince($0) <= freshFor } == true
        return .facts(facts, asOf: isFresh ? nil : confirmed)
    }

    // MARK: Leases

    func lease(scheduler: any Scheduler, isSeen: @escaping @MainActor () -> Bool, heard: @escaping @MainActor (GitHubChanges) -> Void) -> GitHubLease {
        load()
        watchTheApp()
        let lease = GitHubLease(scheduler: scheduler, isSeen: isSeen, heard: heard)
        leases.append(lease)
        return lease
    }

    func show(_ wants: GitHubWants, on lease: GitHubLease) {
        guard wants != lease.wants else { return }
        let before = allWants()
        lease.wants = wants
        see(wants)
        let new = !wants.pulls.isSubset(of: before.pulls) || !wants.stacks.isSubset(of: before.stacks)
            || !wants.repositories.isSubset(of: before.repositories) || !wants.branches.isSubset(of: before.branches)
            || !wants.searches.isSubset(of: before.searches) || (wants.plate && !before.plate)
        // Names just shown wait a moment for the others, and are asked together.
        if new, holdUntil.map({ $0 <= now }) ?? true { holdUntil = now.addingTimeInterval(0.5) }
        pump()
    }

    func release(_ lease: GitHubLease) {
        guard let index = leases.firstIndex(where: { $0 === lease }) else { return }
        leases.remove(at: index)
        if leases.isEmpty { save() } else if index == 0, isUnsaved { scheduleSave() }
        pump()
    }

    func allWants() -> GitHubWants {
        var all = GitHubWants()
        for lease in leases { all.formUnion(lease.wants) }
        for waiter in waiters { all.formUnion(waiter.wants) }
        return all
    }

    /// Makes an entry for everything wanted, and marks it seen.
    func see(_ wants: GitHubWants) {
        let now = now
        for name in wants.pulls { see(name, at: now) }
        for name in wants.stacks {
            see(name.pull, at: now)
            store.stacks[name.pull.key, default: StackEntry(seenAt: now)].seenAt = now
            for row in store.stacks[name.pull.key]?.facts?.rows ?? [] { see(row.name, id: row.id, at: now) }
        }
        for name in wants.repositories { store.repositories[name.key, default: RepoEntry(seenAt: now)].seenAt = now }
        for branch in wants.branches { store.branches[branch.key, default: BranchEntry(seenAt: now)].seenAt = now }
        for search in wants.searches { store.searches[search.text, default: SearchEntry(seenAt: now)].seenAt = now }
    }

    func see(_ name: PullName, id: String? = nil, at now: Date) {
        store.pulls[name.key, default: PullEntry(name: name, seenAt: now)].seenAt = now
        if let id, store.pulls[name.key]?.id == nil { store.pulls[name.key]?.id = id }
    }

    /// Whether some board is in a window the person can see: everything is asked less often when none is.
    var isSeen: Bool { isAppVisible && leases.contains { $0.isSeen() } }

    // MARK: Asking

    private struct Waiter {
        let id: UUID
        let wants: GitHubWants
        let asked: Date
        var isRiding = false
        let done: CheckedContinuation<Bool, Never>
        var timeout: ScheduledTask?
    }

    /// Asks everything of `what` now, and answers once it's in, or after `within`: false where it isn't whole.
    public func refresh(_ what: GitHubWants, within: Duration) async -> Bool {
        guard !what.isEmpty else { return true }
        load()
        if case .limited? = trouble, let retryAt, retryAt > now { return false }
        let id = UUID(), asked = now
        return await withCheckedContinuation { done in
            waiters.append(Waiter(id: id, wants: what, asked: asked, done: done))
            see(what)
            ask(now: what)
            let scheduler: any Scheduler = leases.first?.scheduler ?? TaskScheduler()
            // The round may still be waiting for something else.
            let timeout = scheduler.schedule(after: within) { [weak self] in self.map { $0.finish(id, isWhole: $0.isWhole(what, since: asked)) } }
            if let index = waiters.firstIndex(where: { $0.id == id }) { waiters[index].timeout = timeout }
            pump()
        }
    }

    /// Everything open boards show, asked now: what a person asks for.
    public func refreshNow() {
        guard !leases.isEmpty else { return }
        if case .limited? = trouble { return }
        ask(now: allWants())
        pump()
    }

    private func ask(now wants: GitHubWants) {
        retryAt = nil
        holdUntil = nil
        viewerAt = nil
        for name in wants.pulls { store.pulls[name.key]?.isDue = true }
        for name in wants.stacks {
            store.pulls[name.pull.key]?.isDue = true
            store.stacks[name.pull.key]?.isDue = true
            for row in store.stacks[name.pull.key]?.facts?.rows ?? [] { store.pulls[row.name.key]?.isDue = true }
        }
        for name in wants.repositories { store.repositories[name.key]?.isDue = true }
        for branch in wants.branches { store.branches[branch.key]?.isDue = true }
        for search in wants.searches { store.searches[search.text]?.isDue = true }
        if wants.plate {
            store.plateAt = nil
            store.plateUnansweredAt = nil
        }
        retryUnanswered(wants)
    }

    /// What got no answer is waited for no longer: of `wants`, or all of it. It goes on saying so until it's answered.
    private func retryUnanswered(_ wants: GitHubWants? = nil) {
        let pulls = wants.map { wants in
            let rows = wants.stacks.flatMap { [$0.pull] + (store.stacks[$0.pull.key]?.facts?.rows.map(\.name) ?? []) }
            return Set((wants.pulls + rows + (wants.plate ? store.plate?.everyone.map(\.name) ?? [] : [])).map(\.key))
        }
        func isAsked(_ key: String, _ unansweredAt: Date?, _ asked: Set<String>?) -> Bool { unansweredAt != nil && asked?.contains(key) != false }
        for (key, entry) in store.pulls where isAsked(key, entry.unansweredAt, pulls) { store.pulls[key]?.unansweredAt = .distantPast }
        let stacks = wants.map { Set($0.stacks.map(\.pull.key)) }
        for (key, entry) in store.stacks where isAsked(key, entry.unansweredAt, stacks) { store.stacks[key]?.unansweredAt = .distantPast }
        let repositories = wants.map { Set($0.repositories.map(\.key)) }
        for (key, entry) in store.repositories where isAsked(key, entry.unansweredAt, repositories) { store.repositories[key]?.unansweredAt = .distantPast }
        let branches = wants.map { Set($0.branches.map(\.key)) }
        for (key, entry) in store.branches where isAsked(key, entry.unansweredAt, branches) { store.branches[key]?.unansweredAt = .distantPast }
        let searches = wants.map { Set($0.searches.map(\.text)) }
        for (key, entry) in store.searches where isAsked(key, entry.unansweredAt, searches) { store.searches[key]?.unansweredAt = .distantPast }
    }

    private func finish(_ id: UUID, isWhole: Bool) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.timeout?.cancel()
        waiter.done.resume(returning: isWhole)
    }

    /// Whether all of `wants` was confirmed since then, and nothing is wrong.
    public func isWhole(_ wants: GitHubWants, since: Date) -> Bool {
        guard trouble == nil else { return false }
        func isIn(_ name: PullName) -> Bool {
            guard let entry = store.pulls[name.key] else { return false }
            if entry.facts?.state == .merged || entry.missedAt != nil { return true }
            // A pulse may have confirmed one whose whole facts got no answer.
            return entry.unansweredAt == nil && entry.confirmedAt.map { $0 >= since } == true
        }
        var pulls = wants.pulls
        for name in wants.stacks {
            pulls.insert(name.pull)
            pulls.formUnion(store.stacks[name.pull.key]?.facts?.rows.map(\.name) ?? [])
            if store.pulls[name.pull.key]?.missedAt == nil, store.stacks[name.pull.key]?.confirmedAt.map({ $0 >= since }) != true { return false }
        }
        if wants.plate {
            guard !isAskingPlate, store.plateAt.map({ $0 >= since }) == true else { return false }
            pulls.formUnion(store.plate?.everyone.map(\.name) ?? [])
        }
        return pulls.allSatisfy(isIn)
            && wants.repositories.allSatisfy { store.repositories[$0.key].map { $0.missedAt != nil || $0.confirmedAt.map { $0 >= since } == true } == true }
            && wants.branches.allSatisfy { store.branches[$0.key].map { $0.missedAt != nil || $0.confirmedAt.map { $0 >= since } == true } == true }
            && wants.searches.allSatisfy { store.searches[$0.text].map { $0.unansweredAt == nil && $0.confirmedAt.map { $0 >= since } == true } == true }
    }

    /// Asks what's due, or sets the timer for when something next is: on the first board's scheduler, so with no board nothing is scheduled.
    func pump() {
        guard !isAsking else { return }
        timer?.cancel()
        timer = nil
        let scheduler = leases.first?.scheduler
        guard scheduler != nil || !waiters.isEmpty else { return }
        let now = now
        // A hair early is on time: a timer's delay and the time of day don't round alike.
        if !waiters.isEmpty || nextDue(at: now).map({ $0.timeIntervalSince(now) < 0.01 }) == true {
            isAsking = true
            Task { @MainActor in await self.round() }
            return
        }
        guard let scheduler else { return }
        // Never far off: a board that has come into a window since is asked for more often.
        let delay = min(60, max(0.01, nextDue(at: now)?.timeIntervalSince(now) ?? 60))
        timer = scheduler.schedule(after: .seconds(delay)) { [weak self] in self?.pump() }
    }

    private func round() async {
        for index in waiters.indices { waiters[index].isRiding = true }
        holdUntil = nil
        isHalted = false
        unansweredInARow = 0
        #if DEBUG
        rounds += 1
        #endif
        await askEverythingDue()
        isUnsaved = true
        tell()
        isAsking = false
        for waiter in waiters.filter(\.isRiding) { finish(waiter.id, isWhole: isWhole(waiter.wants, since: waiter.asked)) }
        if leases.isEmpty { save() } else { scheduleSave() }
        pump()
    }

    /// Tells the boards that show any of what changed, once.
    func tell() {
        guard !changes.isEmpty else { return }
        let told = changes
        changes = GitHubChanges()
        revision += 1
        for lease in leases {
            let wants = lease.wants
            var shown = wants.pulls
            for name in wants.stacks { shown.formUnion(store.stacks[name.pull.key]?.facts?.rows.map(\.name) ?? []) }
            var told = told
            // What's on the plate is judged on its facts, which no card shows: news of one is news of the plate.
            if wants.plate, !told.plate, !told.pulls.isDisjoint(with: plate?.everyone.map(\.name) ?? []) { told.plate = true }
            if told.everything || !told.cards.isEmpty || told.plate && wants.plate || !told.pulls.isDisjoint(with: shown)
                || !told.repositories.isDisjoint(with: wants.repositories) || !told.searches.isDisjoint(with: wants.searches) {
                lease.heard(told)
            }
        }
    }

    // MARK: Answers

    /// Takes one answer back, for a list of them. False where its file is still there.
    @discardableResult
    public func takeBack(_ entry: Answers.Entry) -> Bool {
        defer { answersChanged() }
        return answers.takeBack(entry)
    }

    /// A kept answer was written or taken back: what reads them here reads again.
    func answersChanged() { revision += 1 }

    // MARK: Watching

    /// An agent looked at a card it watches, and says it will again in `every`. `told` is what it was told, so the next visit can answer
    /// only what changed; left out, what it was told last stays.
    public func watching(card: ShapeID, every: Duration, told: String? = nil) {
        load()
        let seconds = TimeInterval(every.components.seconds)
        store.visits[card.description] = Visit(at: now, every: seconds, told: told ?? store.visits[card.description]?.told)
        visited(card)
    }

    public func unwatch(card: ShapeID) {
        load()
        guard store.visits.removeValue(forKey: card.description) != nil else { return }
        visited(card)
    }

    public func visit(card: ShapeID) -> Visit? { store.visits[card.description] }

    private func visited(_ card: ShapeID) {
        changes.cards.insert(card)
        isUnsaved = true
        if !isAsking { tell() }
        if leases.isEmpty { save() } else { scheduleSave() }
    }

    // MARK: The app

    /// The app came forward: what's older than a few seconds is looked at again, and what stopped for want of `gh` or a network is retried.
    public func activated() {
        guard !leases.isEmpty else { return }
        if case .limited? = trouble {} else { retryAt = nil }
        if lastPulseAt.map({ now.timeIntervalSince($0) >= 15 }) ?? true { pulseAll() }
        pump()
    }

    /// The Mac woke: the network takes a moment.
    public func woke() {
        guard !leases.isEmpty else { return }
        if case .limited? = trouble {} else { retryAt = nil }
        pulseAll()
        holdUntil = now.addingTimeInterval(2)
        pump()
    }

    /// Whether any of the app's windows can be seen.
    public func visibilityChanged(_ isVisible: Bool) {
        isAppVisible = isVisible
        pump()
    }

    func pulseAll() {
        for key in store.pulls.keys { store.pulls[key]?.pulsedAt = nil }
        viewerAt = nil
        store.plateUnansweredAt = nil
        retryUnanswered()
    }

    private func watchTheApp() {
        guard observers.isEmpty else { return }
        func hear(_ name: Notification.Name, in center: NotificationCenter, _ body: @escaping @MainActor (GitHubHub) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { body(self) } }
            }))
        }
        hear(NSApplication.didBecomeActiveNotification, in: .default) { $0.activated() }
        hear(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter) { $0.woke() }
        hear(NSApplication.didChangeOcclusionStateNotification, in: .default) { $0.visibilityChanged(NSApp.occlusionState.contains(.visible)) }
        hear(NSApplication.willTerminateNotification, in: .default) { $0.flush() }
    }

    // MARK: On disk

    private var factsFile: URL? { folder?.appending(path: "facts.json", directoryHint: .notDirectory) }

    /// Read at the first board, never as the hub is made: Quick Look makes every plugin.
    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let factsFile, let data = try? Data(contentsOf: factsFile), let read = try? JSONDecoder().decode(HubStore.self, from: data),
              read.version == HubStore.current else { return }
        store = read.forgetting(at: now)
        viewer = store.viewer
        plate = store.plate
    }

    /// A second after the last change.
    private func scheduleSave() {
        guard isUnsaved, let scheduler = leases.first?.scheduler else { return }
        saving?.cancel()
        saving = scheduler.schedule(after: .seconds(1)) { [weak self] in self?.save() }
    }

    private func save() {
        saving?.cancel()
        saving = nil
        guard isUnsaved, let factsFile else { return }
        isUnsaved = false
        writer.write(store.forgetting(at: now), to: factsFile)
    }

    /// Writes what isn't written yet, and returns once it's on disk.
    public func flush() {
        save()
        writer.finish()
    }
}
