import Foundation
import GitHub
import TestKit

private let logins = ["acme/shop#447", "acme/shop#450", "acme/shop#451", "acme/shop#452"]

/// The login stack as the pictures have it: two merged, one approved with its migrations failing, a draft on top.
private func login() -> (StackFacts, [PullFacts]) {
    var facts = stack(logins, merged: 2)
    facts.rows[0].mergedAt = .ago(days: 3)
    facts.rows[1].mergedAt = .ago(days: 1)
    let rows = [
        pull("acme/shop#447", "Add the session model", by: "zed") { $0.state = .merged },
        pull("acme/shop#450", "Add the new login", by: "zed") { $0.state = .merged },
        pull("acme/shop#451", "Switch accounts to the new login", by: "zed") { pull in
            pull.decision = .approved
            pull.checks = Checks(with(.failed, "migrations", at: .ago(minutes: 20)))
        },
        pull("acme/shop#452", "Delete the old sessions table", by: "zed") { $0.isDraft = true },
    ]
    return (facts, rows)
}

private func face(_ known: Known<StackFacts>, _ rows: [PullFacts], viewer: String? = "zed", heading: String = "New login") -> CardFace {
    Faces.stack(StackName(name("acme/shop#447")), heading: heading, known, rows: rows.map { .facts($0, asOf: nil) }, viewer: viewer, now: acmeNow,
                locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Europe/London")!)
}

@MainActor let faceStackTests = Suite("Faces of stacks", [
    test("how many are merged, the turn that matters with its number, and rows from the last to merge down") {
        let (facts, rows) = login()
        let face = face(.facts(facts, asOf: nil), rows)
        expectEqual(face.title, "New login")
        expectEqual(face.note, "2 of 4 merged")
        expectEqual(face.tone, .bright)
        expectEqual(face.lines, [CardFace.Line(.failed, "#451 migrations failed", trailing: "20 min")])
        expectEqual(face.head, commit("9c1d2ef"))
        expectEqual(face.rows.map(\.name.number), [452, 451, 450, 447])
        expectEqual(face.rows.map(\.title), ["Delete the old sessions table", "Switch accounts to the new login", "Add the new login", "Add the session model"])
        expectEqual(face.rows.map(\.words), ["Draft", "Approved", "Merged yesterday", "Merged Sunday"])
        expectEqual(face.rows.map(\.place), [.open, .next, .merged, .merged])
        expectEqual(face.rows.map(\.checks), [CardFace.Line(.passed, "24 passed"), CardFace.Line(.failed, "migrations failed"), nil, nil])
    },
    test("the lowest row that is yours speaks, else the next to merge") {
        var (facts, rows) = login()
        facts.rows[0].mergedAt = .ago(days: 20)
        rows[2].checks = Checks(with(.running, "unit", "e2e", "build"))
        var card = face(.facts(facts, asOf: nil), rows)
        expectEqual(card.lines.first?.words, "#451 Checks running")
        expectEqual(card.tone, .dim)
        expectEqual(card.rows[1].checks, CardFace.Line(.running, "21 of 24 passed"))
        expectEqual(card.rows[3].words, "Merged 19 Nov")
        // One above that is yours takes the line.
        rows[3].isDraft = false
        rows[3].remarks = [remark("sam", at: .ago(minutes: 5))]
        card = face(.facts(facts, asOf: nil), rows)
        expectEqual(card.lines, [CardFace.Line(.comment, "#452 sam commented", trailing: "5 min")])
        expectEqual(card.tone, .bright)
        expectEqual(card.rows[0].words, "sam commented")
    },
    test("ready to merge is said only of the next, and one above that is ready says after which") {
        var (facts, rows) = login()
        facts = stack(logins, merged: 1)
        rows[1] = readyPull("acme/shop#450")
        rows[2] = readyPull("acme/shop#451")
        let ready = face(.facts(facts, asOf: nil), rows)
        expectEqual(ready.lines.first?.words, "#450 Ready to merge")
        expectEqual(ready.rows[1].words, "Approved")
        expectEqual(ready.rows[2].words, "Approved")
        // Once the next waits, the one above doesn't make the card yours.
        rows[1] = pull("acme/shop#450", by: "zed") { $0.asked = [ask("priya")] }
        let waiting = face(.facts(facts, asOf: nil), rows)
        expectEqual(waiting.lines.first?.words, "#450 Waiting on priya")
        expectEqual(waiting.tone, .dim)
        expectEqual(waiting.rows[2].words, "Waiting on priya")
    },
    test("somebody else's rows say where their review is") {
        var (facts, rows) = login()
        for index in rows.indices { rows[index].author = Person("priya") }
        rows[2].checks = Checks(passing())
        rows[2].decision = .reviewRequired
        rows[2].asked = [ask("zed")]
        let face = face(.facts(facts, asOf: nil), rows)
        expectEqual(face.lines.first?.words, "#451 Waiting on you")
        expectEqual(face.rows[1].words, "Waiting on you")
    },
    test("all merged says so and when, dim") {
        let facts = stack(logins, merged: 4, at: .ago(days: 2))
        let face = face(.facts(facts, asOf: nil), [])
        expectEqual(face.note, "4 of 4 merged")
        expectEqual(face.lines, [CardFace.Line(.merged, "Merged", trailing: "2 days")])
        expectEqual(face.tone, .dim)
        expectEqual(face.rows.map(\.title), ["#452", "#451", "#450", "#447"])
        expectEqual(face.rows.first?.words, "Merged Monday")
    },
    test("with nobody known as the viewer the rows say facts and no you") {
        var (facts, rows) = login()
        rows[3].isDraft = false
        rows[3].asked = [ask("zed")]
        let face = face(.facts(facts, asOf: nil), rows, viewer: nil)
        expectEqual(face.tone, .dim)
        expectEqual(face.lines, [])
        expectEqual(face.rows.map(\.words), ["Waiting on zed", "Approved", "Merged yesterday", "Merged Sunday"])
    },
    test("it says the branch they go into, and of a pull request in no stack, that it's in none, though a chain of one that GitHub calls a stack is one") {
        let (facts, rows) = login()
        expectEqual(face(.facts(facts, asOf: nil), rows).base, "main")
        let alone = face(.facts(stack(["acme/shop#451"], number: nil), asOf: nil), [rows[2]], heading: "")
        expectEqual(alone.note, "Not in a stack")
        expectEqual(alone.lines.first?.words, "#451 migrations failed")
        expectEqual(face(.facts(stack(["acme/shop#451"]), asOf: nil), [rows[2]]).note, "0 of 1 merged")
    },
    test("waiting, stale and in trouble, a stack says it as a card does") {
        let (facts, rows) = login()
        expectEqual(face(.waiting, [], heading: ""), CardFace(isWaiting: true))
        expectEqual(face(.facts(facts, asOf: .ago(hours: 2)), rows).lines.first?.trailing, "as of 11:20")
        let gone = face(.trouble(.notFound, last: facts), rows)
        expectEqual(gone.lines.map(\.words), ["Not found, or no access"])
        expectEqual(gone.rows, [])
        expectEqual(gone.title, "New login")
    },
])

@MainActor let faceRepositoryTests = Suite("Faces of repositories", [
    test("its main branch, its latest release and how many are open") {
        let face = repository(shop())
        expectEqual(face.title, nil)
        expectEqual(face.tone, .dim)
        expectEqual(face.head, commit("6b0a3f1"))
        expectEqual(face.lines, [CardFace.Line(.passed, "main is passing", trailing: "48 min"), CardFace.Line(.release, "v4.12.0", trailing: "yesterday"),
                                 CardFace.Line(.pulls, "18 open pull requests")])
    },
    test("it is bright only when a check on its main branch failed") {
        let red = repository(shop { $0.main.checks = Checks(with(.failed, "build", at: .ago(minutes: 22))) })
        expectEqual(red.tone, .bright)
        expectEqual(red.lines.first, CardFace.Line(.failed, "build failed on main", trailing: "22 min"))
        let two = repository(shop { $0.main.name = "trunk"; $0.main.checks = Checks(with(.failed, "lint", "e2e")) })
        expectEqual(two.lines.first?.words, "lint failed on trunk, 1 more")
        let running = repository(shop { $0.main.checks = Checks(with(.running, "build"), startedAt: .ago(minutes: 3)) })
        expectEqual(running.tone, .dim)
        expectEqual(running.lines.first, CardFace.Line(.running, "Checks running on main", trailing: "3 min"))
    },
    test("one, none, and no checks or release at all") {
        expectEqual(repository(shop { $0.open = 1 }).lines.last?.words, "1 open pull request")
        expectEqual(repository(shop { $0.open = 0 }).lines.last?.words, "No open pull requests")
        expectEqual(repository(shop { $0.open = 1204 }).lines.last?.words, "1,204 open pull requests")
        expectEqual(repository(shop { $0.main.checks = Checks(); $0.release = nil }).lines.map(\.words), ["18 open pull requests"])
    },
    test("waiting, stale and in trouble") {
        expectEqual(repository(.waiting), CardFace(isWaiting: true))
        expectEqual(repository(.facts(shop(), asOf: .ago(hours: 2))).lines.first?.trailing, "as of 11:20")
        let out = repository(.trouble(.signedOut, last: shop()))
        expectEqual(out.lines.map(\.words), ["Not signed in", "gh auth login"])
        expectEqual(out.tone, .dim)
    },
])

private func repository(_ known: Known<RepoFacts>) -> CardFace {
    Faces.repository(repo("acme/shop"), known, now: acmeNow, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "Europe/London")!)
}
private func repository(_ facts: RepoFacts) -> CardFace { repository(.facts(facts, asOf: nil)) }
