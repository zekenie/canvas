import Foundation

/// What the hub keeps on this Mac between launches, as `facts.json`: what GitHub said, what this Mac noticed itself, and when an agent last
/// looked at a card. No comment's words are in any of it, as none is ever asked for. What this launch has asked is beside each and never written.
struct HubStore: Codable, Sendable {
    /// Another one, or a file that can't be read, is dropped: it's all asked for again.
    static let current = 1
    /// Unseen this long, a thing is forgotten.
    static let kept: TimeInterval = 30 * 86400

    var version = HubStore.current
    var viewer: String?
    var pulls: [String: PullEntry] = [:]
    /// By the pull request a card names each by.
    var stacks: [String: StackEntry] = [:]
    var repositories: [String: RepoEntry] = [:]
    var branches: [String: BranchEntry] = [:]
    /// By the words searched for.
    var searches: [String: SearchEntry] = [:]
    /// By its name (`ItemName.key`).
    var items: [String: ItemEntry] = [:]
    var plate: Plate?
    var plateAt: Date?
    /// By the card's id.
    var visits: [String: Visit] = [:]
    /// How many requests the account had left, as last said. This launch's.
    var allowanceLeft: Int?
    /// When the plate was asked for and got no answer in time. This launch's.
    var plateUnansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case version, viewer, pulls, stacks, repositories, branches, searches, items, plate, plateAt, visits }

    /// Without what nothing has shown for `kept`.
    func forgetting(at now: Date) -> HubStore {
        let since = now.addingTimeInterval(-Self.kept)
        var store = self
        store.pulls = pulls.filter { $0.value.seenAt > since }
        store.stacks = stacks.filter { $0.value.seenAt > since }
        store.repositories = repositories.filter { $0.value.seenAt > since }
        store.branches = branches.filter { $0.value.seenAt > since }
        store.searches = searches.filter { $0.value.seenAt > since }
        store.items = items.filter { $0.value.seenAt > since }
        store.visits = visits.filter { $0.value.at > since }
        return store
    }
}

extension HubStore {
    /// A file from before there were searches, or items, is read all the same: what this Mac noticed itself can't be asked for again.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = try container.decode(Int.self, forKey: .version)
        viewer = try container.decodeIfPresent(String.self, forKey: .viewer)
        pulls = try container.decode([String: PullEntry].self, forKey: .pulls)
        stacks = try container.decode([String: StackEntry].self, forKey: .stacks)
        repositories = try container.decode([String: RepoEntry].self, forKey: .repositories)
        branches = try container.decode([String: BranchEntry].self, forKey: .branches)
        searches = try container.decodeIfPresent([String: SearchEntry].self, forKey: .searches) ?? [:]
        items = try container.decodeIfPresent([String: ItemEntry].self, forKey: .items) ?? [:]
        plate = try container.decodeIfPresent(Plate.self, forKey: .plate)
        plateAt = try container.decodeIfPresent(Date.self, forKey: .plateAt)
        visits = try container.decode([String: Visit].self, forKey: .visits)
    }
}

struct PullEntry: Codable, Sendable {
    var name: PullName
    var id: String?
    var facts: PullFacts?
    /// The last pulse's (`PullPulse.print`).
    var print: String?
    /// When the whole facts were last asked, and when they were last known to be what GitHub says.
    var fetchedAt: Date?
    var confirmedAt: Date?
    var noticed = Noticed()
    /// What was last said of whether it merges, on any commit, for what's newly so to be told from what was at first sight.
    var lastMergeable: PullFacts.Mergeable?
    var lastMergeState: PullFacts.MergeState?
    /// The checks seen to pass on the commit it's at, which become `noticed.passedBefore` at the next.
    var passedHere: Set<String> = []
    var seenAt: Date
    /// When the plate said it last moved.
    var plateStamp: Date?

    // This launch's.
    var isAsked = false
    /// Asked for now: its pulse moved, or somebody wants it.
    var isDue = false
    var missedAt: Date?
    /// When its id or its whole facts, asked for by themselves, got no answer in time: it's left alone a while, and says so.
    var unansweredAt: Date?
    var pulsedAt: Date?
    /// The last pulse's print, where it differs: it becomes `print` once the whole facts are in, so that they're still asked for if that
    /// fails, or the app quits before.
    var newPrint: String?
    /// Since when GitHub hasn't made up its mind on whether it merges, and how often it has been asked again.
    var unsettledAt: Date?
    var retries = 0
    var runningSince: Date?

    init(name: PullName, seenAt: Date) {
        self.name = name
        self.seenAt = seenAt
    }

    private enum CodingKeys: String, CodingKey {
        case name, id, facts, print, fetchedAt, confirmedAt, noticed, lastMergeable, lastMergeState, passedHere, seenAt, plateStamp
    }
}

struct StackEntry: Codable, Sendable {
    var facts: StackFacts?
    /// When what `facts` says was asked, and when it was last known to be so.
    var factsAt: Date?
    var confirmedAt: Date?
    var seenAt: Date

    // This launch's.
    var isAsked = false
    var isDue = false
    /// When it was last asked for by its own id, or worked out from the open pull requests.
    var askedAt: Date?
    var unansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case facts, factsAt, confirmedAt, seenAt }
}

struct RepoEntry: Codable, Sendable {
    var facts: RepoFacts?
    /// Of its main branch: only the checks seen to fail on the commit it's at.
    var noticed = Noticed()
    var confirmedAt: Date?
    var seenAt: Date

    var isAsked = false
    var isDue = false
    var askedAt: Date?
    var missedAt: Date?
    var unansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case facts, noticed, confirmedAt, seenAt }

    mutating func notice(_ main: BranchFacts) {
        if noticed.head != main.head { noticed = Noticed(head: main.head) }
        for check in main.checks.failed { noticed.failedHere[check.name] = check.job ?? 0 }
    }
}

struct BranchEntry: Codable, Sendable {
    var facts: BranchFacts?
    var confirmedAt: Date?
    var seenAt: Date

    var isAsked = false
    var isDue = false
    var askedAt: Date?
    var missedAt: Date?
    var unansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case facts, confirmedAt, seenAt }
}

struct SearchEntry: Codable, Sendable {
    var facts: SearchFacts?
    var confirmedAt: Date?
    var seenAt: Date

    var isAsked = false
    var isDue = false
    var askedAt: Date?
    var unansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case facts, confirmedAt, seenAt }
}

struct ItemEntry: Codable, Sendable {
    var facts: ItemFacts?
    var confirmedAt: Date?
    var seenAt: Date

    var isAsked = false
    var isDue = false
    var askedAt: Date?
    var missedAt: Date?
    var unansweredAt: Date?

    private enum CodingKeys: String, CodingKey { case facts, confirmedAt, seenAt }
}

/// When an agent last looked at a card it watches, how often it said it would, and what it was told then.
public struct Visit: Codable, Equatable, Sendable {
    public var at: Date
    public var every: TimeInterval
    public var told: String?

    public init(at: Date, every: TimeInterval, told: String? = nil) {
        self.at = at
        self.every = every
        self.told = told
    }

    /// From when nobody is watching: three visits missed, fifteen minutes at least.
    public var isOverdueFrom: Date { at.addingTimeInterval(max(3 * every, 15 * 60)) }
}

/// The kit's files: in folders only this user can enter, each readable by them alone, each written whole.
enum HubFiles {
    static func write(_ data: Data, to url: URL) throws {
        let files = FileManager.default, folder = url.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        let draft = folder.appending(path: ".\(UUID().uuidString)", directoryHint: .notDirectory)
        guard files.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        guard rename(draft.path, url.path) == 0 else {
            try? files.removeItem(at: draft)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

/// Writes `facts.json`, one write at a time, off the main thread.
struct HubWriter: Sendable {
    private let queue = DispatchQueue(label: "infinite-canvas.github.facts", qos: .utility)

    func write(_ store: HubStore, to url: URL) {
        queue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            guard let data = try? encoder.encode(store) else { return }
            // A failure keeps it in memory: the next change writes it all again.
            try? HubFiles.write(data, to: url)
        }
    }

    /// Returns once every write asked for is done.
    func finish() { queue.sync {} }
}
