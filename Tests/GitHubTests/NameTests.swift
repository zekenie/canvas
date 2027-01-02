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
        for wrong in ["https://example.com/acme/shop/pull/1", "https://github.com.evil.example/acme/shop/pull/1", "acme/shop", "acme/shop#431", "and/or",
                      "see https://github.com/acme/shop", "https://github.com/", "https://github.com/acme/shop/wiki/Runbook and more", "priya"] {
            expectEqual(GitHubLink(link: wrong), nil, wrong)
        }
        expectEqual(GitHubLink("acme/shop#431"), .pull(name("acme/shop#431")))
        expectEqual(GitHubLink("acme/shop#447 stack"), .stack(StackName("acme/shop#447")!))
        expectEqual(GitHubLink("acme/shop"), .repository(repo("acme/shop")))
    },
    test("any other page of github.com is what it is: a name that says which, and the same one by any link to it") {
        let page = "https://github.com/acme/shop"
        for (link, text) in [
            ("\(page)/issues/12#issuecomment-9", "acme/shop#12"), ("\(page)/commit/9C1D2EF0000000000000000000000000000000aa", "acme/shop@9c1d2ef"),
            ("\(page)/tree/zed/refunds-v2", "acme/shop:zed/refunds-v2"), ("\(page)/blob/main/orders/refund.py#L3-L9", "acme/shop/orders/refund.py"),
            ("\(page)/releases/tag/v4.12.0", "acme/shop v4.12.0"), ("\(page)/actions/runs/921/job/7", "acme/shop run 921"), ("https://github.com/priya", "priya"),
            ("https://github.com/orgs/acme", "acme"), ("\(page)/wiki/Runbook", "acme/shop/wiki/Runbook"), ("https://github.com/marketplace/actions", "marketplace/actions"),
        ] {
            guard case .item(let item)? = GitHubLink(link: link) else { expect(false, link); continue }
            expectEqual(item.text, text, link)
            expect(GitHubLink(link: item.url.absoluteString) == .item(item), "its page is it: \(item.url)")
        }
        expectEqual(ItemName("https://github.com/Acme/Shop/issues/12#issuecomment-1"), ItemName("acme/shop#12"), "one, whoever links to it")
        expect(ItemName("\(page)/blob/main/a.py") != ItemName("\(page)/blob/main/b.py"))
        for short in ["acme/shop#460", "acme/shop@9c1d2ef", "acme/shop:refunds-v2", "acme/shop v4.12.0", "acme/shop run 921", "priya"] {
            expectEqual(ItemName(short)?.text, short)
        }
        for wrong in ["", " ", "https://example.com/a/b", "two words here"] { expect(ItemName(wrong) == nil, wrong) }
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
