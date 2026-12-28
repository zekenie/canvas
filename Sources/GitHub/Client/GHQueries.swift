/// The documents `GHClient` asks, measured against GitHub. Every value goes in a variable; the only text made here is an alias and a
/// variable's name, from an index. No comment's words, log or description is ever asked for.
enum GHQueries {
    static let viewer = "query { viewer { login } }"

    /// The checks of a commit, a page of them.
    private static let contexts = """
        fragment Contexts on StatusCheckRollupContextConnection { totalCount pageInfo { hasNextPage endCursor } nodes { __typename
          ... on CheckRun { name status conclusion startedAt completedAt databaseId checkSuite { status workflowRun { databaseId runAttempt event workflow { name } } } }
          ... on StatusContext { context state createdAt } } }
        """

    /// A head commit: when it got there, and its checks.
    private static let head = """
        fragment Head on Commit { id oid committedDate
          checkSuites(first: 100) { totalCount nodes { status conclusion createdAt workflowRun { databaseId } } }
          statusCheckRollup { state contexts(first: 100) { ...Contexts } } }
        \(contexts)
        """

    private static let reviewer = "requestedReviewer { __typename ... on User { login } ... on Team { combinedSlug } }"
    private static let review = "fullDatabaseId state submittedAt commit { oid } authorCanPushToRepository comments { totalCount } author { login __typename }"
    private static let stackFields = """
        id number baseRefName entries(first: 100) { nodes { position pullRequest { id number state mergedAt mergedBy { login } repository { nameWithOwner } } } }
        """
    /// `mergeStateStatus` is slow, so it's asked only of those that need it, apart.
    private static let mergeStates = "merging: nodes(ids: $merging) { ... on PullRequest { id mergeStateStatus } }"

    /// Everything a pull request is known by.
    static let pulls = """
        query($ids: [ID!]!, $merging: [ID!]!) {
          nodes(ids: $ids) { ... on PullRequest {
            id number title state isDraft createdAt mergedAt closedAt additions deletions totalCommentsCount
            author { login __typename } mergedBy { login }
            repository { nameWithOwner defaultBranchRef { name } viewerPermission viewerDefaultMergeMethod mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed }
            baseRefName headRefName headRefOid isCrossRepository mergeable reviewDecision
            autoMergeRequest { enabledAt } mergeQueueEntry { enqueuedAt }
            stack { \(stackFields) }
            reviewRequests(first: 50) { nodes { \(reviewer) } }
            viewerLatestReview { \(review) }
            latestOpinionatedReviews(first: 30) { nodes { \(review) } }
            reviewThreads(last: 50) { nodes { isResolved
              comments(last: 10) { nodes { fullDatabaseId createdAt state viewerDidAuthor authorAssociation author { login __typename } } } } }
            comments(last: 30) { nodes { fullDatabaseId createdAt authorAssociation author { login __typename } } }
            asks: timelineItems(last: 20, itemTypes: [REVIEW_REQUESTED_EVENT, READY_FOR_REVIEW_EVENT]) { nodes { __typename
              ... on ReviewRequestedEvent { createdAt actor { login } \(reviewer) }
              ... on ReadyForReviewEvent { createdAt } } }
            pushes: timelineItems(last: 10, itemTypes: [HEAD_REF_FORCE_PUSHED_EVENT]) { nodes {
              ... on HeadRefForcePushedEvent { createdAt actor { login } beforeCommit { oid } afterCommit { oid } } } }
            commits(last: 1) { nodes { commit { ...Head } } }
          } }
          \(mergeStates)
        }
        \(head)
        """

    /// The little that's asked every minute: everything here is in a pulse's print, so what a card shows that isn't here (a thread resolved)
    /// waits for the whole facts to be asked again.
    static let pulses = """
        query($ids: [ID!]!, $merging: [ID!]!) {
          nodes(ids: $ids) { ... on PullRequest {
            id updatedAt state isDraft mergedAt baseRefName headRefOid mergeable reviewDecision totalCommentsCount
            autoMergeRequest { enabledAt } mergeQueueEntry { enqueuedAt } stack { id size }
            commits(last: 1) { nodes { commit {
              statusCheckRollup { state contexts { checkRunCountsByState { state count } statusContextCountsByState { state count } } }
              checkSuites(first: 100) { nodes { status conclusion updatedAt workflowRun { databaseId } } } } } }
          } }
          \(mergeStates)
        }
        """

    static let stack = "query($id: ID!) { node(id: $id) { ... on PullRequestStack { \(stackFields) } } }"

    /// `ISSUE_ADVANCED` is GitHub's whole syntax, as its own lists take it: `ISSUE` finds nothing for a search with an `OR` or parentheses.
    static let search = """
        query($search: String!, $most: Int!) { search(query: $search, type: ISSUE_ADVANCED, first: $most) { issueCount nodes { __typename
          ... on PullRequest { number title state isDraft updatedAt repository { nameWithOwner } }
          ... on Issue { number title state stateReason updatedAt repository { nameWithOwner } } } } }
        """

    static let branch = """
        query($owner: String!, $name: String!, $ref: String!) { repository(owner: $owner, name: $name) { ref(qualifiedName: $ref) { name target { ...Head } } } }
        \(head)
        """

    static let openPulls = """
        query($owner: String!, $name: String!, $after: String) { repository(owner: $owner, name: $name) { nameWithOwner
          pullRequests(states: OPEN, first: 100, after: $after, orderBy: {field: UPDATED_AT, direction: DESC}) {
            pageInfo { hasNextPage endCursor } nodes { id number headRefName baseRefName isCrossRepository } } } }
        """

    /// Pull requests' ids, `count` of them: `r0` is of `$owner0`, `$name0` and `$number0`.
    static func ids(_ count: Int) -> String {
        let variables = (0..<count).map { "$owner\($0): String!, $name\($0): String!, $number\($0): Int!" }
        let asked = (0..<count).map { "r\($0): repository(owner: $owner\($0), name: $name\($0)) { pullRequest(number: $number\($0)) { id } }" }
        return "query(\(variables.joined(separator: ", "))) { \(asked.joined(separator: " ")) }"
    }

    /// `count` repositories: `r0` is of `$owner0` and `$name0`.
    static func repositories(_ count: Int) -> String {
        let variables = (0..<count).map { "$owner\($0): String!, $name\($0): String!" }
        let asked = (0..<count).map { "r\($0): repository(owner: $owner\($0), name: $name\($0)) { ...Repo }" }
        return """
            query(\(variables.joined(separator: ", "))) { \(asked.joined(separator: " ")) }
            fragment Repo on Repository { id nameWithOwner createdAt viewerPermission latestRelease { tagName publishedAt } pullRequests(states: OPEN) { totalCount }
              defaultBranchRef { name target { ...Head } } }
            \(head)
            """
    }

    /// The next page of the checks of `count` commits: `c0` is of `$commit0`, after `$after0`.
    static func moreChecks(_ count: Int) -> String {
        let variables = (0..<count).map { "$commit\($0): ID!, $after\($0): String!" }
        let asked = (0..<count).map { "c\($0): node(id: $commit\($0)) { ... on Commit { statusCheckRollup { contexts(first: 100, after: $after\($0)) { ...Contexts } } } }" }
        return """
            query(\(variables.joined(separator: ", "))) { \(asked.joined(separator: " ")) }
            \(contexts)
            """
    }

    /// A page of each of the plate's lists still being read, by name: `mine` is searched with `$mine`, after `$mineAfter`.
    static func plate(_ lists: [String]) -> String {
        let variables = lists.map { "$\($0): String!, $\($0)After: String" }
        let asked = lists.map {
            """
            \($0): search(query: $\($0), type: ISSUE, first: 100, after: $\($0)After) { pageInfo { hasNextPage endCursor }
              nodes { ... on PullRequest { id number title updatedAt repository { nameWithOwner } } } }
            """
        }
        return "query(\(variables.joined(separator: ", "))) {\n\(asked.joined(separator: "\n"))\n}"
    }
}
