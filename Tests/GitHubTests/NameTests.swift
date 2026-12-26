import Canvas
import Foundation
import GitHub
import TestKit

@MainActor let nameTests = Suite("Names", [
    test("a pull request's name is a repository's, # and a number; nothing else reads as one") {
        let name = try require(PullName("acme/shop#431"))
        expectEqual(name.repo.text, "acme/shop")
        expectEqual(name.number, 431)
        expectEqual(name.text, "acme/shop#431")
        expectEqual(name.url.absoluteString, "https://github.com/acme/shop/pull/431")
        for wrong in ["", "431", "#431", "acme#431", "acme/shop", "acme/shop#", "acme/shop#0431", "acme/shop #431", "acme/shop#431 ", "acme/shop#-1", "acme/sh op#1",
                      "acme/shop#1#2", "a/b/c#1", "-acme/shop#1", "acme/..#1", "acme/shop#4$(x)", "ghe.acme.com/acme/shop#1", "acme/shop#1234567890"] {
            expectEqual(PullName(wrong), nil, wrong)
        }
    },
    test("a name is the same one whatever its case, and keeps the letters it was written in") {
        expectEqual(PullName("Acme/Shop#431"), PullName("acme/shop#431"))
        expectEqual(Set([PullName("Acme/Shop#431"), PullName("acme/shop#431")]).count, 1)
        expectEqual(PullName("Acme/Shop#431")?.text, "Acme/Shop#431")
        expect(PullName("acme/shop#431") != PullName("acme/shop#432"))
    },
    test("a stack's name says stack after a pull request's, reads with it or without, and is kept without") {
        expectEqual(StackName("acme/shop#447 stack")?.pull, PullName("acme/shop#447"))
        expectEqual(StackName("acme/shop#447"), StackName("acme/shop#447 stack"))
        expectEqual(StackName("acme/shop#447")?.text, "acme/shop#447 stack")
        expectEqual(StackName("acme/shop stack"), nil)
        expectEqual(String(decoding: try JSONEncoder().encode([StackName("acme/shop#447 stack")]), as: UTF8.self), #"["acme\/shop#447"]"#)
    },
    test("a link is read whatever page of a pull request it is of, and a page that's no pull request's or repository's own isn't") {
        for link in ["https://github.com/acme/shop/pull/431", "http://github.com/acme/shop/pull/431/", "https://www.github.com/acme/shop/pull/431/files?w=1#diff-2",
                     "github.com/acme/shop/pull/431/commits/9c1d2ef", " https://github.com/acme/shop/pull/431#issuecomment-1\n"] {
            expectEqual(GitHubLink(link: link), .pull(name("acme/shop#431")), link)
        }
        expectEqual(GitHubLink(link: "https://github.com/acme/shop"), .repository(repo("acme/shop")))
        expectEqual(GitHubLink(link: "https://github.com/acme/shop.git"), .repository(repo("acme/shop")))
        for wrong in ["https://github.com/acme", "https://github.com/acme/shop/issues/12", "https://github.com/acme/shop/pulls", "https://example.com/acme/shop/pull/1",
                      "https://github.com.evil.example/acme/shop/pull/1", "acme/shop", "acme/shop#431", "and/or", "see https://github.com/acme/shop",
                      "https://github.com/orgs/acme", "https://github.com/Settings/tokens", "https://github.com/marketplace/actions",
                      "https://github.com/features/actions", "https://github.com/sponsors/zed"] {
            expectEqual(GitHubLink(link: wrong), nil, wrong)
        }
        expectEqual(GitHubLink("acme/shop#431"), .pull(name("acme/shop#431")))
        expectEqual(GitHubLink("acme/shop#447 stack"), .stack(StackName("acme/shop#447")!))
        expectEqual(GitHubLink("acme/shop"), .repository(repo("acme/shop")))
    },
    test("a line's token is a pull request at a commit and the jobs that failed there, or the main branch's; ids alone") {
        let token = try require(AboutToken("451@9c1d2ef;9217,9218"))
        expectEqual(token.number, 451)
        expectEqual(token.jobs, [9217, 9218])
        expect(token.isCommit(commit("9c1d2ef")))
        expect(!token.isCommit(commit("9c1d2ee")))
        expectEqual(token.text, "451@9c1d2ef;9217,9218")
        expectEqual(AboutToken("main@6b0a3f1")?.number, nil)
        expectEqual(AboutToken.all(in: "451@9c1d2ef 440@1a2b3c4")?.map(\.text), ["451@9c1d2ef", "440@1a2b3c4"])
        for wrong in ["451", "451@", "451@xyz", "451@9c1d2ef;e2e", "trunk@9c1d2ef", "451@9c1d2ef; rm"] { expectEqual(AboutToken.all(in: wrong), nil, wrong) }
    },
])
