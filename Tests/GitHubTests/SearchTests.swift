@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Foundation
import GitHub
import TestKit

// A search of GitHub: its words and its links, what the client asks and makes of the answer, how a card says it, and when the hub asks again.

private func words(_ link: String) -> String? { if case .search(let search)? = GitHubLink(link: link) { search.text } else { nil } }
private func page(_ text: String) -> String { SearchText(text)!.url.absoluteString }

func searched(_ text: String) -> SearchText { SearchText(text)! }

func found(_ text: String, _ title: String = "Refunds fail on partial orders", issue: Bool = false, _ state: SearchFacts.Found.State = .open) -> SearchFacts.Found {
    let name = name(text)
    return SearchFacts.Found(name: FoundName(repo: name.repo, number: name.number, isIssue: issue), title: title, state: state, updatedAt: .ago(hours: 3))
}

@MainActor let searchNameTests = Suite("A search's words and links", [
    test("a search is one line of some words, up to 512 letters, and is the same one only letter for letter") {
        expectEqual(SearchText("  is:open \n label:incident ")?.text, "is:open label:incident")
        for blank in ["", "  ", "\n\t"] { expectEqual(SearchText(blank), nil) }
        expect(SearchText(String(repeating: "a", count: 512)) != nil)
        expectEqual(SearchText(String(repeating: "a", count: 513)), nil)
        expect(SearchText("a OR b") != SearchText("a or b"), "or is a word")
        expectEqual(String(decoding: try JSONEncoder().encode([searched("a b")]), as: UTF8.self), #"["a b"]"#)
        expect((try? JSONDecoder().decode([SearchText].self, from: Data(#"[" "]"#.utf8))) == nil)
    },
    test("a search page's link is its search, with the kind its tab lists where the words don't say one") {
        expectEqual(words("https://github.com/search?q=is%3Aopen+label%3Aincident&type=pullrequests"), "is:pr is:open label:incident")
        expectEqual(words("https://github.com/search?type=issues&q=label%3Abug"), "is:issue label:bug")
        expectEqual(words("https://github.com/search?q=is%3Apr+refund&type=issues"), "is:pr refund")
        expectEqual(words("https://github.com/search?q=is%3Apr%20refund"), "is:pr refund")
        for none in ["https://github.com/search?q=refund&type=code", "https://github.com/search?q=refund", "https://github.com/search?q=+&type=issues",
                     "https://github.com/search?type=issues", "https://github.com/search", "https://example.com/search?q=is%3Apr&type=issues"] {
            expectEqual(GitHubLink(link: none), nil, none)
        }
    },
    test("a search page's link finds what that page did: any of the repositories, owners or people it says, as nothing is in two at once") {
        func search(_ words: String) -> String { "https://github.com/search?type=pullrequests&q=" + words.replacing(" ", with: "+") }
        expectEqual(words(search("is:pr repo:acme/shop label:a repo:acme/web label:b")), "is:pr (repo:acme/shop OR repo:acme/web) label:a label:b")
        expectEqual(words(search("Repo:acme/shop org:beta user:zed owner:sam")), "is:pr (Repo:acme/shop OR org:beta OR user:zed OR owner:sam)")
        expectEqual(words(search("is:pr author:zed author:sam assignee:priya mentions:lena mentions:maya")),
                    "is:pr (author:zed OR author:sam) assignee:priya (mentions:lena OR mentions:maya)")
        expectEqual(words(search("is:pr language:swift state:open language:go state:closed status:success status:failure")),
                    "is:pr (language:swift OR language:go) (state:open OR state:closed) (status:success OR status:failure)")
        expectEqual(words(search(#"is:pr "a \" repo:b" repo:acme/shop repo:acme/web"#)), #"is:pr "a \" repo:b" (repo:acme/shop OR repo:acme/web)"#)
        expectEqual(words(search(#"is:pr "repo:a repo:b" repo:acme/shop -repo:acme/web NOT repo:acme/api"#)),
                    #"is:pr "repo:a repo:b" repo:acme/shop -repo:acme/web NOT repo:acme/api"#, "one it's in, and what's left out")
        expectEqual(words(search("is:pr repo:acme/shop OR repo:acme/web")), "is:pr repo:acme/shop OR repo:acme/web", "what that page can't read is as it was")
        expectEqual(words("https://github.com/pulls/search?q=is:pr+repo:acme/shop+repo:acme/web"), "is:pr repo:acme/shop repo:acme/web", "the lists want both, as they're asked")
    },
    test("the person's own lists are searches, by what's in the box of one or what it opens with, and never a repository") {
        let closed = "is%3Apr+author%3A%40me+state%3Aclosed+archived%3Afalse+sort%3Aupdated-desc"
        for page in ["pulls/authored", "pulls/reviews", "pulls/inbox", "pulls/search", "pulls/views/12", "Pulls/Authored"] {
            expectEqual(words("https://github.com/\(page)?q=\(closed)"), "is:pr author:@me state:closed archived:false sort:updated-desc", page)
        }
        for (page, asks) in ["authored": "author", "assigned": "assignee", "involves": "involves", "reviews": "review-requested"] {
            expectEqual(words("https://github.com/pulls/\(page)"), "is:pr \(asks):@me state:open archived:false sort:updated-desc")
        }
        expectEqual(words("https://github.com/pulls/authored?q=updated:>@today-7d"), "is:pr updated:>@today-7d")
        expectEqual(words("https://github.com/issues/assigned?q=assignee%3A%40me"), "assignee:@me", "a list of issues has both kinds")
        for none in ["https://github.com/pulls/inbox", "https://github.com/pulls/authored?q=", "https://github.com/issues/assigned", "https://github.com/pulls/views/12"] {
            expectEqual(GitHubLink(link: none), nil, none)
        }
    },
    test("a repository's list with a search in its box is that search of that repository, and an OR in it takes nothing in from elsewhere") {
        expectEqual(words("https://github.com/acme/shop/pulls?q=is%3Aopen+review%3Arequired"), "repo:acme/shop is:pr is:open review:required")
        expectEqual(words("github.com/acme/shop/issues?q=is%3Aissue+is%3Aopen#top"), "repo:acme/shop is:issue is:open")
        expectEqual(words("https://github.com/acme/shop/issues?q=is:issue+label:a+OR+label:b"), "repo:acme/shop (is:issue label:a OR label:b)")
        expectEqual(words("https://github.com/acme/shop/issues?q=is:issue+(label:a+OR+label:b)"), "repo:acme/shop is:issue (label:a OR label:b)")
        expectEqual(words(#"https://github.com/acme/shop/issues?q=is:issue+"this+OR+that""#), #"repo:acme/shop is:issue "this OR that""#)
        expectEqual(words("https://github.com/pulls?q=is%3Aopen+author%3A%40me"), "is:pr is:open author:@me")
        expectEqual(words("https://github.com/issues?q=is%3Aopen"), "is:open")
        expectEqual(words("https://github.com/acme/shop/issues?q=is%3Aopen"), "repo:acme/shop is:open", "a list of issues has both kinds")
        for none in ["https://github.com/acme/shop/pulls", "https://github.com/acme/shop/issues?q=", "https://github.com/pulls", "https://github.com/orgs/acme/issues?q=a",
                     "https://github.com/acme/shop/wiki?q=a", "https://github.com/acme/shop/pulls?q=is%3Aopen please look"] {
            expect(words(none) == nil, none)
        }
    },
    test("its page is one that takes all of it: a repository's own list where it's all about one, else the person's, of pull requests or of both") {
        expectEqual(page("is:pr is:open label:incident"), "https://github.com/pulls/search?q=is%3Apr%20is%3Aopen%20label%3Aincident")
        expectEqual(page("is:issue refund & return+"), "https://github.com/issues/search?q=is%3Aissue%20refund%20%26%20return%2B")
        expectEqual(page("is:pr (a OR b) updated:>@today-7d"), "https://github.com/pulls/search?q=is%3Apr%20%28a%20OR%20b%29%20updated%3A%3E%40today-7d")
        expectEqual(page("label:incident"), "https://github.com/issues/search?q=label%3Aincident", "both kinds")
        expectEqual(page("repo:acme/shop is:pr (a OR b)"), "https://github.com/acme/shop/pulls?q=repo%3Aacme%2Fshop%20is%3Apr%20%28a%20OR%20b%29")
        expectEqual(page("repo:acme/shop is:pr a OR b"), "https://github.com/pulls/search?q=repo%3Aacme%2Fshop%20is%3Apr%20a%20OR%20b", "not all of it is that repository's")
        expect(page("repo:acme/shop repo:acme/web is:issue").hasPrefix("https://github.com/issues/search?"))
        expect(page("is:issue NOT repo:acme/shop").hasPrefix("https://github.com/issues/search?"), "what's left out is no repository to go to")
        expect(page("is:issue NOT (repo:acme/shop is:pr) a").hasPrefix("https://github.com/issues/search?"))
        expect(page("repo:acme/web NOT repo:acme/shop NOT is:pr is:issue").hasPrefix("https://github.com/acme/web/issues?"))
        for text in ["is:pr is:open a+b & c=d", "repo:acme/shop is:issue (a OR b)", "is:pr (a OR b)", "label:incident", "is:pr repo:acme/shop repo:acme/web"] { expectEqual(words(page(text)), text, "there and back") }
    },
    test("asked for as a search, any words are one, and a link to anything else on github.com isn't") {
        expectEqual(SearchText(typed: "acme/shop")?.text, "acme/shop")
        expectEqual(SearchText(typed: "https://example.com/a")?.text, "https://example.com/a")
        expectEqual(SearchText(typed: "https://github.com/search?q=is%3Apr&type=issues")?.text, "is:pr")
        for none in ["https://github.com/acme/shop", "https://github.com/acme/shop/issues", "github.com/acme/shop/pull/4", " "] { expectEqual(SearchText(typed: none), nil, none) }
    },
    test("what's found is a pull request or an issue: numbered alike, only one of them has a pull request's name, each its own page") {
        let issue = FoundName(repo: repo("acme/shop"), number: 460, isIssue: true), pull = FoundName(repo: repo("acme/shop"), number: 431)
        expectEqual([issue.text, issue.short, issue.url.absoluteString], ["acme/shop#460", "shop#460", "https://github.com/acme/shop/issues/460"])
        expectEqual(issue.pull, nil)
        expectEqual(pull.url.absoluteString, "https://github.com/acme/shop/pull/431")
        expectEqual(pull.pull, name("acme/shop#431"))
    },
])

@MainActor let searchClientTests = Suite("Asking GitHub for a search", [
    test("the search is asked as a value, in the whole syntax, and everything it finds is read: each kind, each way it stands, and nothing where one can't be seen") {
        let transport = AnsweringTransport("""
        {"data":{"search":{"issueCount":20,"nodes":[
          {"__typename":"PullRequest","number":431,"title":"Add refunds","state":"OPEN","isDraft":false,"updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/shop"}},
          {"__typename":"PullRequest","number":432,"title":"A","state":"OPEN","isDraft":true,"updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/shop"}},
          {"__typename":"PullRequest","number":433,"title":"B","state":"MERGED","isDraft":false,"updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/shop"}},
          {"__typename":"PullRequest","number":434,"title":"C","state":"CLOSED","isDraft":true,"updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/shop"}},
          null, {},
          {"__typename":"Issue","number":460,"title":"Safari","state":"OPEN","stateReason":null,"updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/web"}},
          {"__typename":"Issue","number":461,"title":"D","state":"CLOSED","stateReason":"COMPLETED","updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/web"}},
          {"__typename":"Issue","number":462,"title":"E","state":"CLOSED","stateReason":"NOT_PLANNED","updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/web"}},
          {"__typename":"Issue","number":463,"title":"F","state":"CLOSED","stateReason":"DUPLICATE","updatedAt":"2026-12-09T08:00:00Z","repository":{"nameWithOwner":"acme/web"}}
        ]}}}
        """)
        let client = GHClient(transport: transport), text = #"is:open "a \" b" (org:acme OR author:@me)"#
        let facts = try answered { () throws(GitHubTrouble) in try await client.search(searched(text)) }.get()
        expectEqual(facts.count, 20)
        expectEqual(facts.found.map(\.name.short), ["shop#431", "shop#432", "shop#433", "shop#434", "web#460", "web#461", "web#462", "web#463"])
        expectEqual(facts.found.map(\.state), [.open, .draft, .merged, .closed, .open, .done, .notPlanned, .notPlanned])
        expectEqual(facts.found.map(\.name.isIssue), [false, false, false, false, true, true, true, true])
        expectEqual(facts.found[0].updatedAt, time("2026-12-09T08:00:00Z"))
        let asked = try require(transport.asked.first)
        expectEqual(asked.variables["search"], .string(text))
        expectEqual(asked.variables["most"], .number(50))
        expect(!asked.document.contains("acme") && asked.document.contains("ISSUE_ADVANCED") && !asked.document.contains("mutation"))
    },
    test("a day said from today, as github.com's lists take one, is asked for as the day it is where the person is; anything else is asked as it's typed") {
        @MainActor func asked(_ text: String, at now: String = "2026-12-09T12:00:00Z", in zone: String = "UTC") throws -> String? {
            let transport = AnsweringTransport(#"{"data":{"search":{"issueCount":0,"nodes":[]}}}"#), now = time(now)
            let client = GHClient(transport: transport, clock: { now }, timeZone: TimeZone(identifier: zone)!)
            _ = try answered { () throws(GitHubTrouble) in try await client.search(searched(text)) }.get()
            return try require(transport.asked.first).variables["search"]?.stringValue
        }
        for (typed, meant) in [
            "is:pr updated:>@today-7d sort:updated-desc": "is:pr updated:>2026-12-02 sort:updated-desc",
            "created:@today": "created:2026-12-09", "closed:<=@today-2w": "closed:<=2026-11-25", "merged:<@today-7m": "merged:<2026-05-09", "-updated:>=@today-1y": "-updated:>=2025-12-09",
            "created:@today-30d..@today": "created:2026-11-09..2026-12-09", "created:2026-01-01..@today-1d": "created:2026-01-01..2026-12-08", "created:@today-1w..*": "created:2026-12-02..*",
            "is:pr (updated:>@today-1d OR label:a)": "is:pr (updated:>2026-12-08 OR label:a)", "(label:a OR updated:>@today-1d)": "(label:a OR updated:>2026-12-08)",
            #"label:"on call" updated:>@today-1d"#: #"label:"on call" updated:>2026-12-08"#,
            #""a \" b" updated:>@today-1d"#: #""a \" b" updated:>2026-12-08"#,
        ] { expectEqual(try asked(typed), meant) }
        for typed in ["updated:>@today-7", "updated:>@Today-7d", "updated:>@today-7h", "updated:>@todays", "author:@me @today", #""updated:>@today-7d""#, "refund @today-7d"] {
            expectEqual(try asked(typed), typed)
        }
        expectEqual(try asked("updated:@today", at: "2026-12-09T23:30:00Z", in: "Pacific/Auckland"), "updated:2026-12-10")
        expectEqual(try asked("updated:@today", at: "2026-12-10T03:30:00Z", in: "America/Chicago"), "updated:2026-12-09")
        expectEqual(try asked("updated:@today-1m", at: "2026-03-31T12:00:00Z"), "updated:2026-02-28", "a month with no such day")
    },
])

@MainActor let searchFaceTests = Suite("What a search's card says", [
    test("it lists what was found, how each stands and which it is, never bright; how many there are is said beside") {
        let face = Faces.search(.facts(SearchFacts(count: 1047, found: [found("acme/shop#431"), found("acme/web#460", "Safari", issue: true, .done), found("acme/web#7", "", .draft)]), asOf: nil),
                                now: acmeNow, locale: Locale(identifier: "en_US"))
        expectEqual(face.tone, .dim)
        expectEqual(face.note, "1,047 found")
        expectEqual(face.count, 1047)
        expectEqual(face.foot, nil)
        expectEqual(face.lines, [])
        expectEqual(face.found.map(\.title), ["Refunds fail on partial orders", "Safari", "web#7"])
        expectEqual(face.found.map(\.mark), [.pulls, .done, .draft])
        expectEqual(face.found.map(\.words), ["open pull request", "closed issue", "draft pull request"])
        expectEqual(face.found[0].line, CardFace.Line(.pulls, "Refunds fail on partial orders", trailing: "shop#431"))
    },
    test("nothing found, nothing known and each trouble is a line; what's old says since when, at its foot") {
        func says(_ known: Known<SearchFacts>) -> CardFace { Faces.search(known, now: acmeNow, locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!) }
        expectEqual(says(.facts(SearchFacts(), asOf: nil)).lines, [CardFace.Line(nil, "Nothing found", isQuiet: true)])
        expect(says(.waiting).isWaiting)
        expectEqual(says(.trouble(.tooMuch, last: nil)).lines.map(\.words), ["GitHub didn't answer"])
        expectEqual(says(.trouble(.signedOut, last: SearchFacts(found: [found("acme/shop#431")]))).lines.map(\.words), ["Not signed in", "gh auth login"])
        let offline = says(.trouble(.offline, last: SearchFacts(found: [found("acme/shop#431")])))
        expectEqual([offline.foot, offline.note], ["offline", "1 found, offline"])
        let old = says(.facts(SearchFacts(found: [found("acme/shop#431")]), asOf: .ago(minutes: 30)))
        expect(old.foot?.hasPrefix("as of ") == true && old.note == "1 found, \(old.foot ?? "")", old.foot ?? "")
    },
])

@MainActor let searchHubTests = Suite("Keeping searches", [
    test("a search on a board is asked once, by itself, then every five minutes; the board draws it again only when it finds something else") {
        let world = try World()
        world.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431")])
        let board = world.open([searchCard("is:open"), searchCard("is:pr", at: 1), searchCard("is:open", at: 2)])
        world.pass(2)
        expectEqual(world.searches.sorted(), ["is:open", "is:pr"])
        expectEqual(world.hub.known(searched("is:open")).facts?.found.map(\.name.short), ["shop#431"])
        expectEqual(world.hub.known(searched("is:pr")), .facts(SearchFacts(), asOf: nil))
        let gitHub = try require(board.editor.gitHub), seen = gitHub.revision
        world.pass(290)
        expectEqual(world.searches.count, 2)
        world.pass(15)
        expectEqual(world.searches.count, 4)
        expectEqual(gitHub.revision, seen, "nothing new, nothing drawn")
        world.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431"), found("acme/shop#432")])
        world.pass(301)
        expect(gitHub.revision > seen)
        expectEqual(gitHub.redrawn.count, 2, "both cards of it, and not the other search's")
        expectEqual(world.github.calls.filter { if case .pulls = $0 { true } else { false } }.count, 0, "what's found isn't asked about by itself")
    },
    test("one GitHub fails on says so on its card alone, and what it said last stands") {
        let world = try World()
        world.github.put(pull("acme/shop#431"))
        world.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431")])
        let board = world.open([searchCard("is:open"), searchCard("is:pr", at: 1), pullCard("acme/shop#431", at: 2)])
        world.pass(2)
        world.github.fails = { if case .search(let text) = $0, text.text == "is:open" { .server(502) } else { nil } }
        world.pass(301)
        expectEqual(world.hub.trouble, nil)
        expectEqual(world.hub.known(searched("is:open")), .trouble(.tooMuch, last: SearchFacts(found: [found("acme/shop#431")])))
        expectEqual(world.hub.known(searched("is:pr")), .facts(SearchFacts(), asOf: nil))
        expect(world.hub.known(name("acme/shop#431")).fresh != nil)
        world.github.fails = nil
        world.pass(301)
        expectEqual(world.hub.known(searched("is:open")).facts?.count, 1)
        withExtendedLifetime(board) {}
    },
    test("searches are asked last, and three GitHub fails on hold nothing else back, nor keep an old trouble") {
        let world = try World()
        world.github.put(pull("acme/shop#431"))
        let board = world.open([searchCard("a"), searchCard("b", at: 1), searchCard("c", at: 2), pullCard("acme/shop#431", at: 3)])
        world.pass(2)
        func isSearch(_ call: ScriptedGitHub.Call) -> Bool { if case .search = call { true } else { false } }
        let first = try require(world.github.calls.firstIndex(where: isSearch))
        expect(world.github.calls[first...].allSatisfy(isSearch), "nothing after them")
        world.github.trouble = .offline
        world.pass(301)
        expectEqual(world.hub.trouble, .offline)
        world.github.trouble = nil
        world.github.fails = { if case .search = $0 { .server(502) } else { nil } }
        world.pass(301)
        expectEqual(world.hub.trouble, nil)
        expect(world.hub.known(name("acme/shop#431")).fresh != nil)
        withExtendedLifetime(board) {}
    },
    test("a refresh asks it now and says whether it's in, and one with nothing on a board is asked no more") {
        let world = try World()
        world.open()
        world.github.searches[searched("is:pr")] = SearchFacts(count: 3, found: [found("acme/shop#431")])
        let hub = world.hub
        expect(try awaitResult { await hub.refresh(GitHubWants(searches: [searched("is:pr")]), within: .seconds(8)) })
        expectEqual(hub.known(searched("is:pr")).facts?.count, 3)
        world.pass(700)
        expectEqual(world.searches, ["is:pr"])
        world.github.fails = { if case .search = $0 { .tooMuch } else { nil } }
        expect(!(try awaitResult { await hub.refresh(GitHubWants(searches: [searched("is:pr")]), within: .seconds(8)) }))
    },
    test("what's found is kept on this Mac, and a file kept before there were searches is read whole") {
        let folder = temporaryFolder(), file = folder.appending(path: "facts.json")
        do {
            let world = try World(folder: folder)
            world.github.put(pull("acme/shop#431"))
            world.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431")])
            world.open([searchCard("is:open"), pullCard("acme/shop#431", at: 1)])
            world.pass(3)
            world.hub.flush()
        }
        @MainActor func kept() throws -> (Int?, PullFacts?) {
            let world = try World(folder: folder)
            world.github.trouble = .offline
            world.open([searchCard("is:open"), pullCard("acme/shop#431", at: 1)])
            return (world.hub.known(searched("is:open")).facts?.count, world.hub.known(name("acme/shop#431")).facts)
        }
        let now = try kept()
        expectEqual(now.0, 1)
        expect(now.1 != nil)
        var old = try require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        expect(old.removeValue(forKey: "searches") != nil)
        try JSONSerialization.data(withJSONObject: old).write(to: file)
        let before = try kept()
        expectEqual(before.0, nil)
        expect(before.1 != nil, "the pull request is still known")
    },
])
