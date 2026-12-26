@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import GitHub
import TestKit

private func permissions(_ url: URL) -> Int {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int ?? 0
}

/// A world keeping what it keeps in `folder`, with acme/shop#431 shown and written.
@MainActor
private func kept(in folder: URL) throws -> World {
    let world = try World(folder: folder)
    world.github.put(pull("acme/shop#431") { $0.remarks = [Remark(id: 7, by: Person("sam"), at: acmeNow)] })
    world.open([pullCard("acme/shop#431")])
    world.pass(3)
    world.hub.flush()
    return world
}

private let shop = PullName("acme/shop#431")!

@MainActor let hubFileTests = Suite("Hub: what's kept on this Mac", [
    test("it's written a moment after the last change, whole, for this user alone") {
        let folder = temporaryFolder().appending(path: "github", directoryHint: .isDirectory)
        let world = try World(folder: folder), file = folder.appending(path: "facts.json")
        world.github.put(pull("acme/shop#431"))
        world.open([pullCard("acme/shop#431")])
        world.pass(1)
        expect(!FileManager.default.fileExists(atPath: file.path))
        world.pass(1.5)
        spinRunLoop(until: { FileManager.default.fileExists(atPath: file.path) })
        expectEqual(permissions(folder), 0o700)
        expectEqual(permissions(file), 0o600)
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["facts.json"])
        let text = try String(contentsOf: file, encoding: .utf8)
        expect(text.contains("Add refunds to orders"))
        expect(text.contains(#""version":1"#))
    },
    test("it's read at the first board, never as the hub is made, and says when it's from until asked again") {
        let folder = temporaryFolder()
        let first = try kept(in: folder)
        let asked = first.clock.now
        let later = try World(folder: folder)
        later.clock.advance(7200)
        later.github.holds = true
        expectEqual(later.hub.known(shop), .waiting)
        expectEqual(later.hub.viewer, nil)
        later.open([pullCard("acme/shop#431")])
        expectEqual(later.hub.viewer, "zed")
        guard case .facts(let facts, let asOf?) = later.hub.known(shop) else { return expect(false, "\(later.hub.known(shop))") }
        expectEqual(facts.title, "Add refunds to orders")
        expect(asOf <= asked, "\(asOf)")
    },
    test("after a relaunch only what moved is asked whole, and what didn't is fresh at its pulse") {
        let folder = temporaryFolder()
        let first = try kept(in: folder)
        let later = try World(folder: folder)
        later.clock.advance(120)
        later.github.put(try require(first.github.pulls[shop]))
        later.open([pullCard("acme/shop#431")])
        later.pass(1)
        expect(later.wholes.isEmpty, "\(later.wholes)")
        expect(later.hub.known(shop).fresh != nil, "\(later.hub.known(shop))")
    },
    test("a file that can't be read, or of another version, is dropped") {
        for text in ["not json", #"{"version":2,"viewer":"sam","pulls":{},"stacks":{},"repositories":{},"branches":{},"visits":{}}"#] {
            let folder = temporaryFolder()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: folder.appending(path: "facts.json"))
            let world = try World(folder: folder)
            world.github.put(pull("acme/shop#431"))
            world.open([pullCard("acme/shop#431")])
            expectEqual(world.hub.viewer, nil, text)
            expectEqual(world.hub.known(shop), .waiting, text)
            world.pass(3)
            world.hub.flush()
            expect(try String(contentsOf: folder.appending(path: "facts.json"), encoding: .utf8).contains(#""viewer":"zed""#), text)
        }
    },
    test("what nothing has shown for thirty days is forgotten") {
        let folder = temporaryFolder()
        _ = try kept(in: folder)
        let later = try World(folder: folder)
        later.clock.advance(31 * 86400)
        later.github.holds = true
        later.open([pullCard("acme/shop#432")])
        expectEqual(later.hub.known(shop), .waiting)
    },
    test("what's noticed is kept, and the plate") {
        let folder = temporaryFolder()
        let world = try kept(in: folder)
        world.github.change(shop) { $0.mergeable = .conflicting }
        world.pass(65)
        world.hub.flush()
        let since = try require(world.hub.noticed(shop).conflictsSince)
        let later = try World(folder: folder)
        later.clock.advance(120)
        later.github.holds = true
        later.open([pullCard("acme/shop#431")])
        expectEqual(later.hub.noticed(shop).conflictsSince?.timeIntervalSince1970.rounded(), since.timeIntervalSince1970.rounded())
    },
    test("the folder is the environment's where it names one") {
        expectEqual(GitHubHub.standardFolder(environment: ["CANVAS_GITHUB_FOLDER": "/tmp/acme-github"]).path, "/tmp/acme-github")
        expect(GitHubHub.standardFolder(environment: [:]).path.hasSuffix("Library/Application Support/InfiniteCanvas/github"))
    },
    test("an agent's watch: overdue after three visits and fifteen minutes at least, kept, and gone once unwatched or merged") {
        let folder = temporaryFolder()
        let world = try kept(in: folder)
        let board = world.boards[0]
        let gitHub = try require(board.editor.gitHub)
        let card = try require(board.editor.document.shapes.first).id
        let visited = world.clock.now
        world.hub.watching(card: card, every: .seconds(120), told: "checks passed")
        expectEqual(gitHub.redrawn, [card])
        world.pass(14 * 60)
        expectEqual(gitHub.nobodyWatching(card: card), nil)
        world.pass(2 * 60)
        expectEqual(gitHub.nobodyWatching(card: card), visited)
        expectEqual(gitHub.redrawn, [card], "the tick drew it again")
        world.hub.flush()

        let later = try World(folder: folder)
        later.clock.advance(3600)
        later.github.holds = true
        later.open(board.editor.file)
        expectEqual(later.hub.visit(card: card)?.told, "checks passed")
        expectEqual(later.boards[0].editor.gitHub?.nobodyWatching(card: card)?.timeIntervalSince1970.rounded(), visited.timeIntervalSince1970.rounded())
        later.hub.watching(card: card, every: .seconds(600))
        expectEqual(later.hub.visit(card: card)?.told, "checks passed")
        later.clock.advance(29 * 60)
        expectEqual(later.boards[0].editor.gitHub?.nobodyWatching(card: card), nil)
        later.clock.advance(2 * 60)
        expect(later.boards[0].editor.gitHub?.nobodyWatching(card: card) != nil)
        later.hub.unwatch(card: card)
        expectEqual(later.boards[0].editor.gitHub?.nobodyWatching(card: card), nil)
        expectEqual(later.hub.visit(card: card), nil)

        world.hub.watching(card: card, every: .seconds(60))
        world.github.change(shop) { $0.state = .merged; $0.mergedAt = acmeNow }
        world.pass(20 * 60)
        expectEqual(gitHub.nobodyWatching(card: card), nil)
    },
])
