import Foundation
import GitHub
import TestKit

private let failing = pull("acme/shop#451") { $0.checks = Checks(with(.failed, "migrations")) }
private let merged = pull("acme/shop#440") { $0.state = .merged; $0.head = commit("1a2b3c4") }
/// The job of `failing`'s failed check.
private let job = 9217

private func shows(_ about: String?, on card: Says.Subject = .pull(name("acme/shop#451")), pulls: [PullFacts] = [failing, merged],
                   repository: Known<RepoFacts> = .facts(shop(), asOf: nil), noticed: Noticed = Noticed()) -> Bool {
    Says.shows(about, on: card, pull: { asked in pulls.first { $0.name == asked }.map { .facts($0, asOf: nil) } ?? .waiting }, repo: { _ in repository },
               noticed: { _ in noticed })
}

private let stackCard = Says.Subject.stack(StackName(name("acme/shop#447")), rows: [name("acme/shop#447"), name("acme/shop#451")])
private let repositoryCard = Says.Subject.repository(repo("acme/shop"))

@MainActor let saysTests = Suite("Says", [
    test("a line shows while the card's own is open at that commit and the job it names is the latest") {
        expect(shows("451@9c1d2ef;9217"))
        expect(shows("451@9c1d2ef"))
        expect(!shows("451@1111111;9217"))
        expect(!shows("451@9c1d2ef;9000"))
        expect(!shows("451@9c1d2ef;9217,9000"))
        var over = failing
        over.state = .merged
        expect(!shows("451@9c1d2ef", pulls: [over]))
        over.state = .closed
        expect(!shows("451@9c1d2ef", pulls: [over]))
    },
    test("a job run again keeps the line until its check answers") {
        var again = failing
        again.checks = Checks(with(.running, "migrations", job: 9500))
        let seen = Noticed(failedHere: ["migrations": job], head: commit("9c1d2ef"))
        expect(shows("451@9c1d2ef;9217", pulls: [again], noticed: seen))
        expect(!shows("451@9c1d2ef;9217", pulls: [again]))
        expect(!shows("451@9c1d2ef;9217", pulls: [again], noticed: Noticed(failedHere: ["e2e": job], head: commit("9c1d2ef"))))
        expect(!shows("451@9c1d2ef;9217", pulls: [again], noticed: Noticed(failedHere: ["migrations": job], head: commit("1111111"))))
        again.checks = Checks(passing())
        expect(!shows("451@9c1d2ef;9217", pulls: [again], noticed: seen))
    },
    test("another it names is at its commit, open or merged, and every one it names has to hold") {
        expect(shows("451@9c1d2ef 440@1a2b3c4"))
        expect(!shows("451@9c1d2ef 440@9999999"))
        var closed = merged
        closed.state = .closed
        expect(!shows("451@9c1d2ef 440@1a2b3c4", pulls: [failing, closed]))
        expect(!shows("451@9c1d2ef 440@1a2b3c4", pulls: [failing]))
    },
    test("the first is the card's own: its number on a pull request, a row on a stack, the main branch on a repository") {
        expect(!shows("440@1a2b3c4"))
        expect(!shows("main@6b0a3f1"))
        expect(shows("451@9c1d2ef 440@1a2b3c4", on: stackCard))
        expect(!shows("440@1a2b3c4", on: stackCard))
        expect(shows("main@6b0a3f1 440@1a2b3c4", on: repositoryCard))
        expect(!shows("451@9c1d2ef", on: repositoryCard))
        // A row that merged takes the line with it.
        var over = failing
        over.state = .merged
        expect(!shows("451@9c1d2ef", on: stackCard, pulls: [over]))
    },
    test("a line about the main branch holds while its commit and the jobs it names do") {
        let red = shop { $0.main.checks = Checks(with(.failed, "build", job: 9301)) }
        expect(shows("main@6b0a3f1;9301", on: repositoryCard, repository: .facts(red, asOf: nil)))
        expect(!shows("main@6b0a3f1;9301", on: repositoryCard))
        expect(!shows("main@7777777", on: repositoryCard))
        expect(shows("451@9c1d2ef main@6b0a3f1"))
    },
    test("facts that aren't fresh keep showing what was so, and of nothing known nothing shows") {
        expect(shows("main@6b0a3f1", on: repositoryCard, repository: .facts(shop(), asOf: .ago(days: 1))))
        expect(shows("main@6b0a3f1", on: repositoryCard, repository: .trouble(.offline, last: shop())))
        expect(!shows("main@6b0a3f1", on: repositoryCard, repository: .waiting))
        expect(!shows("451@9c1d2ef", pulls: []))
    },
    test("text that is no token shows nothing") {
        for about in [nil, "", " ", "451", "451@", "@9c1d2ef", "451@9c1d2ef;", "451@9c1d2ef;e2e", "451@9c1d2ef then some words", "451@9c1d2ef\n",
                      "99999999999999999999@9c1d2ef", "451@9c1d2ef;99999999999999999999", "💥@💥"] {
            expect(!shows(about), about ?? "nothing")
        }
    },
    test("the token for a card names its commit and what failed there") {
        expectEqual(Says.token(for: failing).text, "451@9c1d2ef;9217")
        expect(shows(Says.token(for: failing).text))
        expectEqual(Says.token(for: shop()).text, "main@6b0a3f1")
    },
])
