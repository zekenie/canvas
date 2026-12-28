import Foundation

/// GitHub's answers, as `GHQueries` asks for them. What GitHub may leave null is optional here.
enum GHAnswer {
    /// An answer of GraphQL's: its data, whole or in part, and what it says went wrong.
    struct Graph<Asked: Decodable>: Decodable {
        var data: Asked?
        var errors: [Fault]?
    }

    struct Fault: Decodable {
        var type: String?
        var message: String?
    }

    /// A node that may not be there: null, or `{}` where it's of another kind than was asked for.
    struct Found<Value: Decodable>: Decodable {
        var value: Value?

        private struct Member: CodingKey {
            var stringValue: String
            var intValue: Int?
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        init(from decoder: any Decoder) throws {
            if try decoder.singleValueContainer().decodeNil() || decoder.container(keyedBy: Member.self).allKeys.isEmpty { return }
            value = try Value(from: decoder)
        }
    }

    struct Page: Decodable {
        var hasNextPage: Bool
        var endCursor: String?
    }

    /// A connection's nodes, without those that aren't there.
    struct List<Node: Decodable>: Decodable {
        var nodes: [Node]
        var totalCount: Int?
        var pageInfo: Page?

        private enum CodingKeys: CodingKey { case nodes, totalCount, pageInfo }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            nodes = try container.decodeIfPresent([Found<Node>].self, forKey: .nodes)?.compactMap(\.value) ?? []
            totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount)
            pageInfo = try container.decodeIfPresent(Page.self, forKey: .pageInfo)
        }
    }

    struct Actor: Decodable {
        var login: String
        var type: String?
        private enum CodingKeys: String, CodingKey {
            case login
            case type = "__typename"
        }
    }

    struct Login: Decodable { var login: String }
    struct Identified: Decodable { var id: String }
    struct Commit: Decodable { var oid: String }
    struct Count: Decodable { var totalCount: Int }

    struct Viewer: Decodable { var viewer: Login? }

    struct Named: Decodable { var pullRequest: Identified? }

    // MARK: A head commit and its checks

    struct Head: Decodable {
        var id: String
        var oid: String
        var committedDate: Date
        var checkSuites: List<Suite>?
        var statusCheckRollup: Rollup?
    }

    struct Suite: Decodable {
        var status: String
        var conclusion: String?
        var createdAt: Date
        var workflowRun: Run?
    }

    struct Rollup: Decodable {
        var state: String
        var contexts: List<Context>
    }

    struct Run: Decodable {
        var databaseId: Int?
        /// Which try of it this is.
        var runAttempt: Int?
        var event: String?
        var workflow: Workflow?

        struct Workflow: Decodable { var name: String }
    }

    /// A check run, or another service's status.
    struct Context: Decodable {
        var name: String?
        var status: String?
        var conclusion: String?
        var startedAt: Date?
        var completedAt: Date?
        var databaseId: Int?
        var checkSuite: RunSuite?
        var context: String?
        var state: String?
        var createdAt: Date?

        struct RunSuite: Decodable {
            var status: String
            var workflowRun: Run?
        }
    }

    /// The next pages of checks, `c0` and on.
    struct MoreChecks: Decodable {
        var statusCheckRollup: Contexts?
        struct Contexts: Decodable { var contexts: List<Context> }
    }

    // MARK: Pull requests

    struct Pulls: Decodable {
        var nodes: [Found<Pull>]
        var merging: [Found<MergeState>]
    }

    struct MergeState: Decodable {
        var id: String
        var mergeStateStatus: String
    }

    struct Pull: Decodable {
        var id: String
        var number: Int
        var title: String
        var state: String
        var isDraft: Bool
        var createdAt: Date
        var mergedAt: Date?
        var closedAt: Date?
        var additions: Int
        var deletions: Int
        var totalCommentsCount: Int?
        var author: Actor?
        var mergedBy: Login?
        var repository: Repository
        var baseRefName: String
        var headRefName: String
        var headRefOid: String
        var isCrossRepository: Bool
        var mergeable: String
        var reviewDecision: String?
        var autoMergeRequest: AutoMerge?
        var mergeQueueEntry: Queued?
        var stack: Stack?
        var reviewRequests: List<Request>?
        var viewerLatestReview: Review?
        var latestOpinionatedReviews: List<Review>?
        var reviewThreads: List<Thread>
        var comments: List<Comment>
        var asks: List<Event>
        var pushes: List<PushEvent>
        var commits: List<OfCommit>

        struct OfCommit: Decodable { var commit: Head }
        struct AutoMerge: Decodable { var enabledAt: Date? }
        struct Queued: Decodable { var enqueuedAt: Date? }

        struct Repository: Decodable {
            struct Branch: Decodable { var name: String }
            var nameWithOwner: String
            var defaultBranchRef: Branch?
            var viewerPermission: String?
            var viewerDefaultMergeMethod: String?
            var mergeCommitAllowed: Bool?
            var squashMergeAllowed: Bool?
            var rebaseMergeAllowed: Bool?
        }
    }

    struct Request: Decodable { var requestedReviewer: Asked? }

    struct Asked: Decodable {
        var type: String
        var login: String?
        var combinedSlug: String?
        private enum CodingKeys: String, CodingKey {
            case login, combinedSlug
            case type = "__typename"
        }
    }

    struct Review: Decodable {
        var fullDatabaseId: String?
        var state: String
        var submittedAt: Date?
        var commit: Commit?
        var authorCanPushToRepository: Bool
        var comments: Count
        var author: Actor?
    }

    struct Thread: Decodable {
        var isResolved: Bool
        var comments: List<Comment>
    }

    struct Comment: Decodable {
        var fullDatabaseId: String?
        var createdAt: Date
        /// A comment on a line is `PENDING` until its review is sent, and only its writer sees it.
        var state: String?
        var viewerDidAuthor: Bool?
        var authorAssociation: String
        var author: Actor?
    }

    /// A review asked for, or the pull request marked ready.
    struct Event: Decodable {
        var type: String
        var createdAt: Date
        var actor: Login?
        var requestedReviewer: Asked?
        private enum CodingKeys: String, CodingKey {
            case createdAt, actor, requestedReviewer
            case type = "__typename"
        }
    }

    struct PushEvent: Decodable {
        var createdAt: Date
        var actor: Login?
        var beforeCommit: Commit?
        var afterCommit: Commit?
    }

    struct Stack: Decodable {
        var id: String
        var number: Int
        var baseRefName: String
        var entries: List<Entry>

        struct Entry: Decodable {
            var position: Int
            var pullRequest: EntryPull?
        }

        struct EntryPull: Decodable {
            var id: String
            var number: Int
            var state: String
            var mergedAt: Date?
            var mergedBy: Login?
            var repository: Repository
            struct Repository: Decodable { var nameWithOwner: String }
        }
    }

    struct StackNode: Decodable { var node: Found<Stack>? }

    // MARK: Repositories, searches

    struct Repository: Decodable {
        var id: String
        var nameWithOwner: String
        var createdAt: Date
        var viewerPermission: String?
        var latestRelease: Release?
        var pullRequests: Count
        var defaultBranchRef: Ref?

        struct Release: Decodable {
            var tagName: String
            var publishedAt: Date?
        }
    }

    struct Ref: Decodable {
        var name: String
        var target: Head
    }

    struct Branch: Decodable {
        var repository: Holder?
        struct Holder: Decodable { var ref: Ref? }
    }

    struct OpenPulls: Decodable {
        var repository: Holder?

        struct Holder: Decodable {
            var nameWithOwner: String
            var pullRequests: List<Node>
        }

        struct Node: Decodable {
            var id: String
            var number: Int
            var headRefName: String
            var baseRefName: String
            var isCrossRepository: Bool
        }
    }

    struct Search: Decodable {
        var search: Results

        struct Results: Decodable {
            var issueCount: Int
            var nodes: [Found<Node>]
        }

        struct Node: Decodable {
            var type: String
            var number: Int
            var title: String
            var state: String
            var isDraft: Bool?
            var stateReason: String?
            var updatedAt: Date
            var repository: Listed.Repository
            private enum CodingKeys: String, CodingKey {
                case number, title, state, isDraft, stateReason, updatedAt, repository
                case type = "__typename"
            }
        }
    }

    struct Listed: Decodable {
        var id: String
        var number: Int
        var title: String
        var updatedAt: Date
        var repository: Repository
        struct Repository: Decodable { var nameWithOwner: String }
    }
}
