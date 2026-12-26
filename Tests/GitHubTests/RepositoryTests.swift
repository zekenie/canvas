import Adornments
import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import DetailPanel
import Geometry
import GitHub
import Selection
import TestKit
import TextEditing
import Titles

// A repository's card: how it's drawn, by its pixels, how one is made, and what opens it. A card at (100, 100) is 360 × 90, its rows 24 apart from 109.

private let size = CGSize(width: 600, height: 300)
private let page = "https://github.com/acme/shop"

extension EditorHarness {
    @discardableResult
    fileprivate func repository(_ name: String, at corner: CGPoint = CGPoint(x: 100, y: 100)) -> ShapeID {
        let record = ShapeRecord(RepositoryCard(frame: CGRect(origin: corner, size: CGSize(width: 360, height: 90)), repo: RepoName(name)))
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }
}

@MainActor private func drawn(_ face: CardFace?, zoom: CGFloat = 1, dark: Bool = false) throws -> NSBitmapImageRep {
    let desk = CardDesk(), h = try desk.harness()
    desk.repositories[repo("acme/shop")] = face ?? CardFace(isWaiting: true)
    h.repository("acme/shop")
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return renderBitmap(h.editor, size: size, dark: dark)
}

@MainActor private func placed(_ h: EditorHarness) throws -> TitleField {
    expect(h.key("g"), "G is the tool")
    h.click(at: CGPoint(x: 500, y: 400))
    return try require(h.editor.makeEditingView()?.view as? TitleField)
}

@MainActor private func give(_ text: String, to field: TitleField) {
    field.field.insertText(text, replacementRange: NSRange(location: 0, length: field.field.string.utf16.count))
    field.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
}

@MainActor let repositoryTests = Suite("A repository's card", [
    test("it is bright only while main's checks fail, in red, and dim otherwise, in both appearances") {
        let mark = CGRect(x: 110, y: 111, width: 18, height: 20), paper = CGPoint(x: 300, y: 104)
        for dark in [false, true] {
            let red = try drawn(HandFaces.red, dark: dark), passing = try drawn(HandFaces.passing, dark: dark)
            expectEqual(pixel(red, at: paper)[0], 235)
            expectEqual(pixel(passing, at: paper)[0], dark ? 143 : 248)
            expect(has([188, 0, 20], red, in: mark) && !has([188, 0, 20], passing, in: mark), "red, dark: \(dark)")
            for rep in [red, passing] {
                for index in 0..<3 { expect(ink(rep, in: CGRect(x: 135, y: 111 + CGFloat(index) * 24, width: 80, height: 20)) > 60, "row \(index)") }
            }
        }
    },
    test("zoomed out at 20% it's its paper and bars, red where main failed; and before anything's known, grey bars") {
        for dark in [false, true] {
            let far = try drawn(HandFaces.red, zoom: 0.2, dark: dark)
            expect(has([217, 45, 45], far, in: CGRect(x: 24, y: 23, width: 20, height: 3)), "red")
            expectEqual(pixel(far, at: CGPoint(x: 88, y: 36))[0], 235)
        }
        let waiting = try drawn(nil)
        for index in 0..<3 {
            let bar = pixel(waiting, at: CGPoint(x: 150, y: 121 + CGFloat(index) * 24))
            expect(bar[0] < 230 && bar[0] > 190, "a grey bar: \(bar)")
        }
    },
    test("G and a click put one down with a field; a link to a repository or its name and Return name it, in one step, and what isn't one stays, marked") {
        for typed in ["https://github.com/acme/shop", "acme/shop"] {
            let h = try CardDesk().harness(), typing = try placed(h)
            expectEqual(typing.placeholder, "Paste a link")
            expectEqual(typing.field.accessibilityLabel(), "Repository link")
            for wrong in ["acme/shop#431", "https://example.com/acme/shop", "shop"] {
                give(wrong, to: typing)
                expect(typing.isWrong, wrong)
                expectEqual(h.editor.announcements.last, "Not a repository")
            }
            give(typed, to: typing)
            expectEqual(h.repositories.map { $0.props.repo?.text }, ["acme/shop"])
            expectEqual(h.repositories.first?.props.frame.size, CGSize(width: 360, height: 90))
            expectEqual(h.editor.undoHistory.undoName, "Add Repository")
            h.editor.undo()
            expectEqual(h.repositories.count, 0)
        }
    },
    test("/repo takes one after it; one that's here already is selected, from the command, the field and a paste, and a link pasted is one") {
        let desk = CardDesk(), h = try desk.harness()
        expect(h.slash("repo", "https://github.com/acme/shop"))
        let id = try require(h.repositories.first?.id)
        expectEqual(h.editor.undoHistory.undoName, "Add Repository")
        for again in [{ expect(h.slash("repo", "ACME/shop")) }, { give("acme/shop", to: try placed(h)) },
                      { desk.paste("https://github.com/acme/shop", in: h) }] as [() throws -> Void] {
            h.editor.selectedShapeIDs = []
            try again()
            expectEqual(h.repositories.map(\.id), [id])
            expectEqual(h.editor.selectedShapeIDs, [id])
        }
        expect(!h.slash("repo", "acme/shop#7"), "a pull request isn't one")
        desk.paste("https://github.com/acme/web\nhttps://github.com/acme/shop/pull/431", in: h)
        expectEqual(h.repositories.map { $0.props.repo?.text }, ["acme/shop", "acme/web"])
        expectEqual(h.pulls, ["acme/shop#431"])
    },
    test("Return, a double-click, ⇧⌘O and its menu open it on GitHub") {
        let desk = CardDesk(), h = try desk.harness(), inside = CGPoint(x: 200, y: 150)
        h.repository("acme/shop")
        h.click(at: inside)
        h.click(at: inside, clickCount: 2)
        expect(h.key("\r"))
        h.editor.perform(.openOnGitHub)
        let menu = try require(h.secondaryClick(at: inside))
        expectEqual(menu.outline.filter { $0.contains("Open") }, ["Open on GitHub"])
        try menu.choose("Open on GitHub")
        expectEqual(desk.opened.map(\.absoluteString), Array(repeating: page, count: 4))
    },
    test("it says what GitHub does of main, is as big whatever that is, and is named in the pill over it") {
        let desk = CardDesk(), h = try desk.harness(), id = h.repository("acme/shop")
        let frame = h.editor.shapeContext.frame(of: try require(h.editor.document[id]))
        expectEqual(h.editor.accessibleDescription(of: id)?.value, "Loading")
        desk.github.put(shop { $0.main.checks = Checks(with(.failed, "build", at: .ago(minutes: 22))) })
        desk.pass(120, h)
        let said = try require(h.editor.accessibleDescription(of: id))
        expectEqual(said.label, "acme/shop, Repository, your turn")
        expect(said.value?.hasPrefix("build failed on main, ") == true && said.value?.hasSuffix("v4.12.0, yesterday. 18 open pull requests") == true, said.value ?? "")
        expectEqual(h.editor.shapeContext.frame(of: try require(h.editor.document[id])), frame)
        let pill = try require(h.editor.adornmentFrames(of: id).first?.label)
        expectEqual(pill.text, "acme/shop")
        expectEqual(pill.systemImage, "book.closed")
    },
    test("while a check of main is failed, its page is that check's, and the repository's where the check has no page") {
        for (checks, path) in [(Checks(with(.failed, "build", at: .ago(minutes: 22))), "/actions/runs/921/job/9217"), (Checks([Check("deploy/preview", .failed)]), "")] {
            let desk = CardDesk(), h = try desk.harness(), id = h.repository("acme/shop")
            desk.github.put(shop { $0.main.checks = checks })
            desk.pass(120, h)
            h.editor.selectedShapeIDs = [id]
            h.editor.perform(.openOnGitHub)
            expectEqual(desk.opened.map(\.absoluteString), [page + path])
        }
    },
    test("its panel says what the card says, and its button opens it") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        desk.repositories[repo("acme/shop")] = HandFaces.red
        let record = ShapeRecord(RepositoryCard(frame: CGRect(x: 100, y: 150, width: 360, height: 90), repo: RepoName("acme/shop")))
        w.editor.transact { $0.insert(record) }
        w.editor.selectedShapeIDs = [record.id]
        w.window.settle()
        expectEqual(w.hosting.controls(.staticText).map { $0.label ?? $0.title ?? "" },
                    ["acme/shop", "Info: Your turn", "Error: build failed on main, 22 min", "v4.12.0, yesterday", "18 open pull requests"])
        try require(w.hosting.controls(.button).first { $0.label == "Open on GitHub" }).press()
        expectEqual(desk.opened.map(\.absoluteString), [page])
    },
    test("with the kit off there's no tool and no /repo, and a card there still opens") {
        let desk = CardDesk(), h = try desk.harness(on: false), id = h.repository("acme/shop")
        expect(!h.key("g"))
        expect(!h.slash("repo", "acme/web"))
        h.editor.selectedShapeIDs = [id]
        expect(h.key("\r"))
        expectEqual(desk.opened.map(\.absoluteString), [page])
    },
])
