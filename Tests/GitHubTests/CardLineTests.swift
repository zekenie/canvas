import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import GitHub
import TableOfContents
import TestKit

// The cards as lines of what another shape draws (`ContentsState.lines(of:most:)`), read here off a pull request's own board.

private let frame = CGRect(x: 0, y: 0, width: 360, height: 121)

@MainActor private func lines(_ shapes: [AnyShapeRecord], _ desk: CardDesk) throws -> (h: EditorHarness, board: BoardID) {
    let owner = ShapeID()
    let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: owner, PullRequestCard(frame: frame, pull: name("acme/shop#1"))))]),
                          children: [owner: CanvasDocument(shapes: shapes)])
    return (try desk.harness(file: file), BoardID(owner: owner))
}

private func pull(_ text: String?, headline: String = "") -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(PullRequestCard(frame: frame, pull: text.map(name), headline: headline)))
}

@MainActor let cardLineTests = Suite("Cards as lines", [
    test("a pull request's line is its mark, GitHub's title and its number; with neither title nor headline its whole name, and unnamed what it is") {
        let desk = CardDesk()
        desk.faces = [name("acme/shop#431"): HandFaces.failed, name("acme/shop#455"): HandFaces.review,
                      name("acme/shop#460"): CardFace(lines: [.init(.offline, "Offline")])]
        let (h, board) = try lines([pull("acme/shop#431"), pull("acme/shop#455"), pull("acme/shop#12", headline: "Kept here"), pull("acme/shop#460"), pull(nil)], desk)
        let said = try require(h.editor.tableOfContents).lines(of: board, most: 9).lines
        expectEqual(said.map(\.words), ["Upgrade to React 20", "Email a receipt for refunds", "Kept here", "acme/shop#460", "Pull Request"])
        expectEqual(said.map(\.trailing), ["#431", "#455", "#12", nil, nil])
        expectEqual(said.map(\.symbol), ["xmark.circle.fill", "eye", "arrow.triangle.pull", "arrow.triangle.pull", "arrow.triangle.pull"])
        expectEqual(said.map { $0.color != nil }, [true, false, false, false, false], "a quiet mark is the drawer's own quiet")
        expectEqual(said.map(\.isPlaceholder), [false, false, false, false, true])
        expectEqual(said[0].spoken, "e2e failed, 1 of 31", "what its mark means, heard")
        expectEqual(said[1].spoken, "your turn, Waiting on you, 1 day")
        expectEqual(said[2...].map(\.spoken), [nil, nil, nil], "why GitHub can't be asked is no news of it")
    },
    test("a stack's is its heading, a repository's its name and how its branch stands, a search's its words and how many it found") {
        let desk = CardDesk(), size = CGRect(x: 0, y: 0, width: 360, height: 289)
        let of = try require(StackName("acme/shop#447 stack")), found = try require(SearchText("is:open label:bug"))
        desk.stacks[of.pull] = HandFaces.stack
        desk.repositories = [repo("acme/shop"): HandFaces.red, repo("acme/web"): CardFace(lines: [.init(.release, "v2")])]
        desk.searches[found] = HandFaces.search
        let (h, board) = try lines([
            AnyShapeRecord(ShapeRecord(StackCard(frame: size, of: of))), AnyShapeRecord(ShapeRecord(RepositoryCard(frame: size, repo: repo("acme/shop")))),
            AnyShapeRecord(ShapeRecord(RepositoryCard(frame: size, repo: repo("acme/web")))), AnyShapeRecord(ShapeRecord(SearchCard(frame: size, query: found))),
        ], desk)
        let said = try require(h.editor.tableOfContents).lines(of: board, most: 9).lines
        expectEqual(said.map(\.words), ["New login", "acme/shop", "acme/web", found.text])
        expectEqual(said.map(\.trailing), ["#447", nil, nil, "20"])
        expectEqual(said.map(\.color).map { $0 != nil }, [true, true, false, false])
        expectEqual(said[1].symbol, "xmark.circle.fill")
        expect(said[2].symbol != "tag", "a release is no news of its branch")
    },
    test("a card on a board that isn't shown is asked about, and its line is said again as GitHub answers, with the canvas drawn") {
        let desk = CardDesk()
        desk.github.put(shop())
        let (h, board) = try lines([AnyShapeRecord(ShapeRecord(RepositoryCard(frame: frame, repo: repo("acme/shop"))))], desk)
        let contents = try require(h.editor.tableOfContents)
        let revision = h.editor.revision
        let before = try require(contents.lines(of: board, most: 1).lines.first)
        desk.settle(h)
        let after = try require(contents.lines(of: board, most: 1).lines.first)
        expect(before.symbol != "checkmark")
        expectEqual(after.symbol, "checkmark")
        expectEqual(h.editor.revision, revision, "with no commit")
    },
])
