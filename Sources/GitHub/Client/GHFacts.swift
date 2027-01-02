import Foundation

// GitHub's answers as the facts the kit goes by. A pull request or a list's entry whose repository's name isn't one is left out, as one that
// isn't there.

extension GHAnswer.Pull {
    func facts(mergeState: String?, checks: [GHAnswer.Context]) -> PullFacts? {
        guard let repo = RepoName(repository.nameWithOwner), let commit = commits.nodes.first?.commit else { return nil }
        let events = asks.nodes.sorted { $0.createdAt < $1.createdAt }
        let requests = events.filter { $0.type == "ReviewRequestedEvent" }.compactMap { event in
            Self.reviewer(event.requestedReviewer).map { Ask($0, by: event.actor?.login, at: event.createdAt) }
        }
        // Asked now says who; only the events say when, the latest that names the same one.
        let asked = (reviewRequests?.nodes ?? []).compactMap { request -> Ask? in
            guard let reviewer = Self.reviewer(request.requestedReviewer) else { return nil }
            let event = requests.last { Self.isSame($0.of, reviewer) }
            return Ask(reviewer, by: event?.by, at: event?.at)
        }.sorted { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
        return PullFacts(
            name: PullName(repo: repo, number: number), id: id, title: title, author: Self.person(author),
            state: Self.state(state), isDraft: isDraft, createdAt: createdAt, readyAt: events.last { $0.type == "ReadyForReviewEvent" }?.createdAt,
            mergedAt: mergedAt, mergedBy: mergedBy?.login, closedAt: closedAt, additions: additions, deletions: deletions,
            head: headRefOid, headAt: commit.arrivedAt, headBranch: headRefName, isFromFork: isCrossRepository, base: baseRefName, defaultBranch: repository.defaultBranchRef?.name,
            pushes: pushes.nodes.compactMap { push in
                guard let by = push.actor?.login, let before = push.beforeCommit?.oid, let after = push.afterCommit?.oid else { return nil }
                return Push(by: by, at: push.createdAt, before: before, after: after)
            }.sorted { $0.at < $1.at },
            mergeable: Self.mergeable(mergeable), mergeState: Self.mergeState(mergeState), decision: decision, canMerge: Self.canMerge(repository.viewerPermission),
            mergeMethod: mergeMethod, autoMergeAt: autoMergeRequest?.enabledAt, queuedAt: mergeQueueEntry?.enqueuedAt, asked: asked, askedBefore: requests,
            reviews: (latestOpinionatedReviews?.nodes ?? []).compactMap(Self.review).filter { $0.says == .approved || $0.says == .changesRequested }.sorted { $0.at < $1.at },
            myReview: viewerLatestReview.flatMap(Self.review),
            threads: reviewThreads.nodes.compactMap(Self.thread), remarks: comments.nodes.map(Self.remark).sorted { $0.at < $1.at },
            // Just pushed, the last commit listed can still be the one before, whose checks say nothing of the head.
            comments: totalCommentsCount ?? 0, checks: commit.oid == headRefOid ? commit.checks(checks) : Checks(), stack: stack?.facts)
    }

    /// The last few comments of a thread that are kept.
    static let keptRemarks = 5

    static func person(_ actor: GHAnswer.Actor?) -> Person {
        // An account that was deleted has no author.
        actor.map { Person($0.login, isBot: $0.type == "Bot") } ?? Person("ghost")
    }

    static func state(_ state: String) -> PullFacts.State {
        switch state {
        case "MERGED": .merged
        case "CLOSED": .closed
        default: .open
        }
    }

    static func mergeable(_ mergeable: String) -> PullFacts.Mergeable {
        switch mergeable {
        case "MERGEABLE": .yes
        case "CONFLICTING": .conflicting
        default: .unknown
        }
    }

    static func mergeState(_ state: String?) -> PullFacts.MergeState {
        switch state {
        case "CLEAN": .clean
        case "HAS_HOOKS": .hasHooks
        case "UNSTABLE": .unstable
        case "BEHIND": .behind
        case "BLOCKED": .blocked
        case "DIRTY": .dirty
        case "DRAFT": .draft
        default: .unknown
        }
    }

    private var decision: PullFacts.Decision? {
        switch reviewDecision {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "REVIEW_REQUIRED": .reviewRequired
        default: nil
        }
    }

    static func canMerge(_ permission: String?) -> Bool { ["ADMIN", "MAINTAIN", "WRITE"].contains(permission) }

    /// What the viewer last merged by there, or the repository's default, while it's still allowed; else the first that is.
    private var mergeMethod: String? {
        let allowed = [("squash", repository.squashMergeAllowed), ("merge", repository.mergeCommitAllowed), ("rebase", repository.rebaseMergeAllowed)]
        if let preferred = repository.viewerDefaultMergeMethod?.lowercased(), allowed.contains(where: { $0.0 == preferred && $0.1 != false }) { return preferred }
        return allowed.first { $0.1 == true }?.0
    }

    /// Nil for an app, which nobody waits on. A team this account can't see comes as null.
    private static func reviewer(_ asked: GHAnswer.Asked?) -> Reviewer? {
        if asked?.type == "Bot" { return nil }
        if asked?.type == "User", let login = asked?.login { return .person(login) }
        if asked?.type == "Team", let slug = asked?.combinedSlug { return .team(slug) }
        return .someone
    }

    private static func isSame(_ a: Reviewer, _ b: Reviewer) -> Bool {
        switch (a, b) {
        case (.person(let a), .person(let b)), (.team(let a), .team(let b)): a.caseInsensitiveCompare(b) == .orderedSame
        case (.someone, .someone): true
        default: false
        }
    }

    /// Nil for one not sent yet.
    private static func review(_ review: GHAnswer.Review) -> Review? {
        let says: Review.Verdict? = switch review.state {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "COMMENTED": .commented
        case "DISMISSED": .dismissed
        default: nil
        }
        guard let says, let at = review.submittedAt else { return nil }
        return Review(id: review.fullDatabaseId.flatMap { Int($0) }, by: person(review.author), says: says, at: at, commit: review.commit?.oid,
                      counts: review.authorCanPushToRepository, onLines: review.comments.totalCount)
    }

    private static func remark(_ comment: GHAnswer.Comment) -> Remark {
        Remark(id: comment.fullDatabaseId.flatMap { Int($0) }, by: person(comment.author), at: comment.createdAt,
               isMember: ["OWNER", "MEMBER", "COLLABORATOR"].contains(comment.authorAssociation))
    }

    private static func thread(_ thread: GHAnswer.Thread) -> CommentThread? {
        let sent = thread.comments.nodes.filter { $0.state != "PENDING" }.sorted { $0.createdAt < $1.createdAt }
        if sent.isEmpty { return nil }
        return CommentThread(isResolved: thread.isResolved, isMine: sent.contains { $0.viewerDidAuthor == true }, remarks: sent.suffix(keptRemarks).map(remark))
    }
}

extension GHAnswer.Stack {
    /// Nil where none of its pull requests can be read.
    var facts: StackFacts? {
        let rows = entries.nodes.sorted { $0.position < $1.position }.compactMap { entry -> StackFacts.Row? in
            guard let pull = entry.pullRequest, let repo = RepoName(pull.repository.nameWithOwner) else { return nil }
            return StackFacts.Row(name: PullName(repo: repo, number: pull.number), id: pull.id, state: GHAnswer.Pull.state(pull.state), mergedAt: pull.mergedAt,
                                  mergedBy: pull.mergedBy?.login)
        }
        return rows.isEmpty ? nil : StackFacts(number: number, id: id, base: baseRefName, rows: rows)
    }
}

extension GHAnswer.Head {
    /// When it got there: the earliest of its checks' suites, else when it was committed.
    var arrivedAt: Date { checkSuites?.nodes.map(\.createdAt).min() ?? committedDate }

    /// Its checks, from every page of them that was read.
    func checks(_ contexts: [GHAnswer.Context]) -> Checks {
        let suites = checkSuites?.nodes ?? []
        // An app that's installed and has nothing to do leaves a suite queued for good, with no run.
        let working = suites.filter { !($0.status == "QUEUED" && $0.workflowRun == nil) }
        var order: [String] = []
        var latest: [String: GHAnswer.Context] = [:]
        for context in contexts {
            // The same check again is the same name in the same workflow for the same event, or the same status.
            let key = context.context.map { "status\n\($0)" }
                ?? "run\n\(context.name ?? "")\n\(context.checkSuite?.workflowRun?.workflow?.name ?? "")\n\(context.checkSuite?.workflowRun?.event ?? "")"
            if let seen = latest[key] {
                if context.isLater(than: seen) { latest[key] = context }
            } else {
                order.append(key)
                latest[key] = context
            }
        }
        let kept = order.compactMap { latest[$0] }
        var all = kept.map(\.check)
        // A cancelled check counts against the commit only where GitHub's rollup fails and nothing else says why: not the jobs a failure stopped.
        if ["FAILURE", "ERROR"].contains(statusCheckRollup?.state), !all.contains(where: { $0.result == .failed }) {
            for (index, context) in kept.enumerated() where context.conclusion == "CANCELLED" { all[index].result = .failed }
        }
        // A run's jobs are listed only as they start.
        let started = Set(all.filter { $0.result == .running }.compactMap(\.run))
        let unlisted = suites.count { suite in
            guard let run = suite.workflowRun, suite.status != "COMPLETED" else { return false }
            return run.databaseId.map { !started.contains($0) } ?? true
        }
        let isCut = (statusCheckRollup?.contexts.totalCount ?? 0) > contexts.count || (checkSuites?.totalCount ?? 0) > suites.count
        return Checks(all, isCut: isCut,
                      waitsSince: suites.filter { $0.conclusion == "ACTION_REQUIRED" }.map(\.createdAt).min(), startedAt: working.map(\.createdAt).min(),
                      unlisted: unlisted)
    }
}

extension GHAnswer.Context {
    fileprivate func isLater(than other: GHAnswer.Context) -> Bool {
        if let databaseId, let theirs = other.databaseId { return databaseId > theirs }
        return (createdAt ?? startedAt ?? .distantPast) > (other.createdAt ?? other.startedAt ?? .distantPast)
    }

    fileprivate var check: Check {
        if let context {
            let result: Check.Result = switch state {
            case "SUCCESS": .passed
            case "FAILURE", "ERROR": .failed
            default: .running
            }
            return Check(context, result, startedAt: createdAt, endedAt: result == .running ? nil : createdAt)
        }
        let result: Check.Result = if status != "COMPLETED" {
            .running
        } else {
            switch conclusion {
            case "SUCCESS", "NEUTRAL": .passed
            case "FAILURE", "TIMED_OUT", "STARTUP_FAILURE": .failed
            // It waits for somebody to do something.
            case "ACTION_REQUIRED": .running
            default: .skipped
            }
        }
        // Only a check of GitHub Actions' has a run, and with it a job.
        let run = checkSuite?.workflowRun
        return Check(name ?? "", result, startedAt: startedAt, endedAt: completedAt, job: run == nil ? nil : databaseId, run: run?.databaseId, event: run?.event, attempt: run?.runAttempt,
                     runEnded: run == nil || checkSuite?.status == "COMPLETED")
    }
}

extension GHAnswer.Repository {
    /// Nil where its name isn't one. One with no commit yet has a main branch with none.
    func facts(checks: [GHAnswer.Context]) -> RepoFacts? {
        guard let name = RepoName(nameWithOwner) else { return nil }
        let main = defaultBranchRef?.facts(checks: checks) ?? BranchFacts(head: "", headAt: createdAt)
        return RepoFacts(name: name, id: id, main: main,
                         release: latestRelease.flatMap { release in release.publishedAt.map { RepoFacts.Release(tag: release.tagName, at: $0) } },
                         open: pullRequests.totalCount, canMerge: GHAnswer.Pull.canMerge(viewerPermission))
    }
}

extension GHAnswer.Ref {
    func facts(checks: [GHAnswer.Context]) -> BranchFacts {
        BranchFacts(name: name, head: target.oid, headAt: target.arrivedAt, checks: target.checks(checks))
    }
}

extension GHAnswer.Listed {
    var entry: Plate.Entry? {
        RepoName(repository.nameWithOwner).map { Plate.Entry(name: PullName(repo: $0, number: number), id: id, title: title, updatedAt: updatedAt) }
    }
}

extension GHAnswer.Search.Results {
    var facts: SearchFacts { SearchFacts(count: issueCount, found: nodes.compactMap { $0.value?.found }) }
}

extension GHAnswer.Search.Node {
    var found: SearchFacts.Found? {
        guard let repo = RepoName(repository.nameWithOwner) else { return nil }
        let isIssue = type == "Issue"
        let state = SearchFacts.Found.State(state, isDraft: isDraft, reason: stateReason, isIssue: isIssue)
        return SearchFacts.Found(name: FoundName(repo: repo, number: number, isIssue: isIssue), title: title, state: state, updatedAt: updatedAt)
    }
}

extension SearchFacts.Found.State {
    init(_ state: String, isDraft: Bool?, reason: String?, isIssue: Bool) {
        self = switch state {
        case "OPEN": isDraft == true ? .draft : .open
        case "MERGED": .merged
        // An issue closes as done, unless it says it was for another reason; a pull request that closed went nowhere.
        default: isIssue && reason != "NOT_PLANNED" && reason != "DUPLICATE" ? .done : isIssue ? .notPlanned : .closed
        }
    }
}
