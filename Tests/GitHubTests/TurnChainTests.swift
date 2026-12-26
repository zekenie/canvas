import Foundation
import GitHub
import TestKit

/// An open pull request of acme/shop's from `head` into `base`.
private func open(_ number: Int, _ head: String, into base: String = "main", fork: Bool = false) -> OpenPull {
    OpenPull(name: name("acme/shop#\(number)"), id: "PR_\(number)", headBranch: head, base: base, isFromFork: fork)
}

private func chain(_ number: Int, _ pulls: [OpenPull], trunk: String? = nil) -> [Int]? {
    StackFacts.chain(containing: name("acme/shop#\(number)"), among: pulls, defaultBranch: trunk)?.rows.map(\.name.number)
}

@MainActor let turnChainTests = Suite("Chains made by hand", [
    test("each going into the branch of the one below, the lowest first, from whichever it is asked by") {
        let pulls = [open(3, "c", into: "b"), open(1, "a"), open(2, "b", into: "a"), open(9, "other")]
        for number in 1...3 { expectEqual(chain(number, pulls), [1, 2, 3], "\(number)") }
        let facts = try require(StackFacts.chain(containing: name("acme/shop#2"), among: pulls))
        expectEqual(facts.base, "main")
        expectEqual(facts.number, nil)
        expect(!facts.isGitHubs)
        expectEqual(facts.rows.map(\.state), [.open, .open, .open])
    },
    test("one alone is no chain, nor is one that isn't open, nor another repository's branch") {
        expectEqual(chain(1, [open(1, "a")]), nil)
        expectEqual(chain(5, [open(1, "a")]), nil)
        let web = OpenPull(name: name("acme/web#2"), id: "PR_web_2", headBranch: "b", base: "a")
        expectEqual(chain(1, [open(1, "a"), web]), nil)
    },
    test("a fork's branch is never one to go into, though a fork's pull request can sit on top") {
        expectEqual(chain(2, [open(1, "a", fork: true), open(2, "b", into: "a")]), nil)
        expectEqual(chain(2, [open(1, "a"), open(2, "b", into: "a", fork: true)]), [1, 2])
    },
    test("a branch with two going into it is where a chain ends") {
        let pulls = [open(1, "a"), open(2, "b", into: "a"), open(3, "c", into: "b"), open(4, "d", into: "b")]
        expectEqual(chain(1, pulls), [1, 2])
        expectEqual(chain(2, pulls), [1, 2])
        expectEqual(chain(3, pulls), nil)
        // What sits on one of the two is a chain of its own.
        expectEqual(chain(5, pulls + [open(5, "e", into: "c")]), [3, 5])
    },
    test("branches that go round in a circle are no chain") {
        expectEqual(chain(1, [open(1, "a", into: "b"), open(2, "b", into: "a")]), nil)
        expectEqual(chain(1, [open(1, "a", into: "a")]), nil)
    },
    test("a release from main or the default branch doesn't make a stack of everything") {
        let release = [open(1, "main", into: "production"), open(2, "fix", into: "main")]
        expectEqual(chain(2, release), nil)
        let trunk = [open(1, "trunk", into: "production"), open(2, "fix", into: "trunk")]
        expectEqual(chain(2, trunk), [1, 2])
        expectEqual(chain(2, trunk, trunk: "trunk"), nil)
    },
])
