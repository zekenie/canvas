@_spi(Host) import Canvas
import CoreGraphics
import Foundation
import Frames
import GitHub
import Queries
import QueryTranslation
import TestKit
import Titles

// The live evaluation's file of GitHub's cards (scripts/query-prompts, QueryLiveTests; file `github`): what nothing on the board says and GitHub
// does, whose turn, what failed, what merged, asked of the values `canvas query-vocabulary` lists for the three kinds. A made-up GitHub, zed's:
//
//     To review  acme/shop#431 (priya's, asked of zed), acme/shop#436 (sam's, asked of zed, conflicts, 640 lines added)
//     Mine       acme/shop#440 (e2e failed), acme/shop#441 (a draft), acme/web#428 (approved by priya), acme/web#429 (sam asked)
//     loose      acme/shop#420 (zed's, merged), acme/web#410 (priya's, merged), acme/web#411 (lena's, closed)
//     stacks     acme/shop#447 stack (priya's two), acme/web#460 stack (lena's two)
//     repositories  acme/shop (main's e2e failed), acme/web (passing)

@MainActor
enum QueryGitHubBoard {
    static func name(_ text: String) -> PullName { PullName(text)! }

    static func client() -> ScriptedGitHub {
        let github = ScriptedGitHub(login: "zed"), now = Date(), day: TimeInterval = 86_400, head = String(repeating: "9c1d2ef0", count: 5)
        let green = Checks([Check("unit", .passed), Check("e2e", .passed)]), red = Checks([Check("unit", .passed), Check("e2e", .failed)])
        func pull(_ text: String, _ title: String, by author: String, _ change: (inout PullFacts) -> Void = { _ in }) -> PullFacts {
            var pull = PullFacts(name: name(text), id: "PR_\(text)", title: title, author: Person(author), createdAt: now - 4 * day, additions: 40, deletions: 6,
                                 head: head, headAt: now - 2 * day, headBranch: "\(author)/work", mergeState: .clean, decision: .reviewRequired, checks: green)
            change(&pull)
            return pull
        }
        func ask(_ login: String) -> Ask { Ask(.person(login), at: now - day) }
        func merged(_ pull: inout PullFacts) { (pull.state, pull.mergedAt, pull.closedAt) = (.merged, now - 3 * day, now - 3 * day) }
        github.put([
            pull("acme/shop#431", "Add refunds to orders", by: "priya") { $0.asked = [ask("zed")] },
            pull("acme/shop#436", "Move carts to the new table", by: "sam") { ($0.asked, $0.additions, $0.mergeable, $0.mergeState) = ([ask("zed")], 640, .conflicting, .dirty) },
            pull("acme/shop#440", "Retry payments", by: "zed") { $0.checks = red },
            pull("acme/shop#441", "Try a shorter checkout", by: "zed") { $0.isDraft = true },
            pull("acme/web#428", "Show stock on the cart page", by: "zed") {
                ($0.decision, $0.reviews) = (.approved, [Review(by: Person("priya"), says: .approved, at: now - day, commit: head)])
            },
            pull("acme/web#429", "Upgrade the date picker", by: "zed") { $0.asked = [ask("sam")] },
            pull("acme/shop#420", "Send receipts", by: "zed", merged),
            pull("acme/web#410", "Fix the footer", by: "priya", merged),
            pull("acme/web#411", "Dark mode", by: "lena") { ($0.state, $0.closedAt) = (.closed, now - 5 * day) },
        ])
        for (repository, author, numbers) in [("acme/shop", "priya", [447, 448]), ("acme/web", "lena", [460, 461])] {
            let rows = numbers.map { StackFacts.Row(name: name("\(repository)#\($0)"), id: "PR_\(repository)#\($0)", state: .open) }
            let stack = StackFacts(number: numbers[0], id: "S_\(numbers[0])", rows: rows)
            github.put(numbers.map { pull("\(repository)#\($0)", "Step \($0)", by: author) { $0.stack = stack } })
        }
        for (repository, checks) in [("acme/shop", red), ("acme/web", green)] {
            github.put(RepoFacts(name: RepoName(repository)!, id: "R_\(repository)", main: BranchFacts(head: head, headAt: now - 7_000, checks: checks), open: 6))
        }
        return github
    }

    static func file(in _: Registry) -> CanvasFile {
        var shapes: [AnyShapeRecord] = []
        func place(_ column: Int, _ row: Int, _ height: CGFloat = 121) -> CGRect { CGRect(x: 40 + column * 460, y: 80 + row * 180, width: 360, height: Int(height)) }
        for (column, title, pulls) in [(0, "To review", ["acme/shop#431", "acme/shop#436"]),
                                       (1, "Mine", ["acme/shop#440", "acme/shop#441", "acme/web#428", "acme/web#429"])] {
            let frame = ShapeID()
            var group = AnyShapeRecord(ShapeRecord(id: frame, Frame(frame: CGRect(x: 20 + column * 460, y: 40, width: 420, height: 780))))
            group[TitleProperty.self] = title
            shapes.append(group)
            for (row, pull) in pulls.enumerated() {
                let id = ShapeID()
                shapes.append(AnyShapeRecord(ShapeRecord(id: id, PullRequestCard(frame: place(column, row), pull: name(pull)))).copy(as: id, container: frame))
            }
        }
        for (row, pull) in ["acme/shop#420", "acme/web#410", "acme/web#411"].enumerated() {
            shapes.append(AnyShapeRecord(ShapeRecord(PullRequestCard(frame: place(2, row), pull: name(pull)))))
        }
        for (row, pull) in ["acme/shop#447", "acme/web#460"].enumerated() {
            shapes.append(AnyShapeRecord(ShapeRecord(StackCard(frame: place(3, row, 160), of: StackName(name(pull))))))
        }
        for (row, repository) in ["acme/shop", "acme/web"].enumerated() {
            shapes.append(AnyShapeRecord(ShapeRecord(RepositoryCard(frame: place(4, row), repo: RepoName(repository)!))))
        }
        return CanvasFile(root: CanvasDocument(shapes: shapes))
    }

    /// Waits until GitHub has said how every card is: thirteen of them, in ten seconds of real time at most.
    static func answered(_ queries: QueryState) async throws {
        for _ in 0..<200 {
            let known = try await queries.run(QueryRequest("[state], repository[branch]", limit: 1, properties: .none))
            if known.count == 13, known.warnings.allSatisfy({ $0.reason != .unanswered }) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        expect(false, "GitHub's answers never came")
    }
}
