import Adornments
import AppKit
import Boards
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import ContextMenus
import DetailPanel
import Geometry
import GitHub
import Keyboard
import Selection
import SlashCommands
import TestKit
import TextEditing
import Titles

// A search's card: how it's drawn, by its pixels, how one is made and changed, and what's found one by one. A card at (100, 100) is 360 × 162, its
// six rows 24 apart from 108.

private let size = CGSize(width: 600, height: 400)
private let text = "is:open label:incident"
/// The middle of row `index`.
private func middle(_ index: Int) -> CGPoint { CGPoint(x: 260, y: 120 + CGFloat(index) * 24) }
private func row(_ index: Int) -> CGRect { CGRect(x: 135, y: 110 + CGFloat(index) * 24, width: 100, height: 20) }

@MainActor private func drawn(_ face: CardFace?, height: CGFloat = 162, zoom: CGFloat = 1, dark: Bool = false) throws -> NSBitmapImageRep {
    let desk = CardDesk(), h = try desk.harness()
    desk.searches[searched(text)] = face ?? CardFace(isWaiting: true)
    h.search(text, height: height)
    h.editor.camera = Camera(origin: .zero, zoom: zoom)
    return renderBitmap(h.editor, size: size, dark: dark)
}

@MainActor private func give(_ text: String, to field: TitleField) {
    field.field.insertText(text, replacementRange: NSRange(location: 0, length: field.field.string.utf16.count))
    field.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
}

@MainActor private func field(_ h: EditorHarness) throws -> TitleField { try require(h.editor.makeEditingView()?.view as? TitleField) }

@MainActor private func placed(_ h: EditorHarness) throws -> TitleField {
    h.editor.setTool(ToolID(SearchCard.kind.rawValue))
    h.click(at: CGPoint(x: 500, y: 400))
    return try field(h)
}

@MainActor let searchDrawingTests = Suite("A search's card, drawn", [
    test("a row each, how it stands before it and which it is after, dim in both appearances; the last row is how many more") {
        for dark in [false, true] {
            let rep = try drawn(HandFaces.search, dark: dark)
            expectEqual(pixel(rep, at: CGPoint(x: 300, y: 104))[0], dark ? 143 : 248)
            for index in 0..<5 {
                expect(ink(rep, in: row(index)) > 60, "row \(index)")
                expect(ink(rep, in: CGRect(x: 110, y: row(index).minY, width: 18, height: 20)) > 10, "its mark, \(index)")
                expect(ink(rep, in: CGRect(x: 390, y: row(index).minY, width: 58, height: 20)) > 40, "which, \(index)")
            }
            expect(ink(rep, in: CGRect(x: 135, y: row(5).minY, width: 40, height: 20)) > 20, "+15 ›")
            expectEqual(ink(rep, in: CGRect(x: 200, y: row(5).minY, width: 240, height: 20)), 0, "and nothing else there")
        }
    },
    test("with room for all it found it shows all, and no foot; one that's old says since when in the last row") {
        var face = HandFaces.search
        face.count = 6
        expect(ink(try drawn(face), in: CGRect(x: 390, y: row(5).minY, width: 58, height: 20)) > 40, "the sixth")
        face.foot = "offline"
        let old = try drawn(face)
        expect(ink(old, in: CGRect(x: 390, y: row(5).minY, width: 58, height: 20)) > 40, "offline")
        expect(ink(old, in: CGRect(x: 135, y: row(5).minY, width: 40, height: 20)) > 20, "+1 ›, whose row it took")
        face.found.removeLast(4)
        face.count = 2
        let few = try drawn(face)
        expectEqual(ink(few, in: CGRect(x: 135, y: row(5).minY, width: 100, height: 20)), 0)
        expect(ink(few, in: CGRect(x: 390, y: row(5).minY, width: 58, height: 20)) > 40, "at the foot, however few")
    },
    test("nothing found is said, a card nothing is known of has bars, and zoomed out it's its paper and bars") {
        let empty = try drawn(CardFace(lines: [.init(nil, "Nothing found", isQuiet: true)]))
        expect(ink(empty, in: row(0)) > 60)
        expectEqual(ink(empty, in: row(1)), 0)
        let waiting = try drawn(nil)
        for index in 0..<3 {
            let bar = pixel(waiting, at: CGPoint(x: 150, y: 120 + CGFloat(index) * 24))
            expect(bar[0] < 235 && bar[0] > 190, "a grey bar: \(bar)")
        }
        let far = try drawn(HandFaces.search, zoom: 0.2)
        for index in 0..<6 {
            let bar = pixel(far, at: CGPoint(x: 29, y: 24 + CGFloat(index) * 4.8))[0]
            expect(index == 5 ? bar == 248 : bar < 240, "row \(index): \(bar)")
        }
    },
    test("a frame lays nothing out again") {
        let desk = CardDesk(), h = try desk.harness()
        desk.searches[searched(text)] = HandFaces.search
        h.search(text)
        _ = renderBitmap(h.editor, size: size)
        let before = CardLayouts.laidOut
        _ = renderBitmap(h.editor, size: size)
        expectEqual(CardLayouts.laidOut, before)
    },
])

@MainActor let searchMakingTests = Suite("Making and changing a search", [
    test("its tool and a click put one down with a field; any words and Return are the search, in one step, and a link to something else stays, marked") {
        let h = try CardDesk().harness(), typing = try placed(h)
        expectEqual(typing.placeholder, "Search GitHub")
        expectEqual(typing.field.accessibilityLabel(), "GitHub search")
        give("https://github.com/acme/shop", to: typing)
        expect(typing.isWrong)
        expectEqual(h.editor.announcements.last, "Not a search")
        give("is:open  label:incident", to: typing)
        expectEqual(h.searches.map { $0.props.query?.text }, [text])
        expectEqual(h.searches.first?.props.frame.size, CGSize(width: 360, height: 162))
        expectEqual(h.editor.undoHistory.undoName, "Add Search")
        h.editor.undo()
        expectEqual(h.searches.count, 0)
        let again = try placed(h)
        again.field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(h.searches.count, 0, "Escape")
    },
    test("/search takes the search after it, whatever is in it; one that's here already is selected") {
        let desk = CardDesk(), h = try desk.harness(), whole = #"is:open "on call" (org:acme OR author:@me) -label:"won't fix""#
        expect(h.slash("search", whole))
        expectEqual(h.searches.map { $0.props.query?.text }, [whole])
        expectEqual(h.editor.undoHistory.undoName, "Add Search")
        let id = h.searches[0].id
        h.editor.selectedShapeIDs = []
        expect(h.slash("search", whole))
        expectEqual(h.searches.map(\.id), [id])
        expectEqual(h.editor.selectedShapeIDs, [id])
        expect(!h.slash("search", "https://github.com/acme/shop"))
        h.editor.selectedShapeIDs = []
        expect(h.slash("search"), "with nothing after it, its field")
        expect(h.editor.makeEditingView()?.view is TitleField)
    },
    test("links with a search on them are pasted as searches, among others, and a list with none is left a text") {
        let desk = CardDesk(), h = try desk.harness()
        desk.paste("https://github.com/acme/shop/pulls?q=is%3Aopen+draft%3Afalse\nhttps://github.com/acme/shop/pull/431", in: h)
        expectEqual(h.searches.map { $0.props.query?.text }, ["repo:acme/shop is:pr is:open draft:false"])
        expectEqual(h.pulls, ["acme/shop#431"])
        desk.paste("https://github.com/acme/shop/pulls?q=is%3Aopen+draft%3Afalse", in: h)
        expectEqual(h.searches.count, 1, "it's here already")
        desk.paste("https://github.com/acme/shop/pulls", in: h)
        expectEqual(h.searches.count, 1)
        desk.paste("https://github.com/pulls/reviews", in: h)
        expectEqual(h.searches.last?.props.query?.text, "is:pr review-requested:@me state:open archived:false sort:updated-desc", "one of the person's own lists")
        for words in ["a+or+b", "a+OR+b"] { desk.paste("https://github.com/pulls?q=is%3Apr+(\(words))", in: h) }
        expectEqual(h.searches.suffix(2).map { $0.props.query?.text }, ["is:pr (a or b)", "is:pr (a OR b)"], "another case is another search")
    },
    test("Edit Search types it again where its name is, in one step: Return changes it and keeps its size, Escape and nothing typed keep it") {
        let desk = CardDesk(), h = try desk.harness(), id = h.search(text, height: 300)
        h.editor.selectedShapeIDs = [id]
        h.editor.perform(.init("editSearch"))
        var typing = try field(h)
        expectEqual(typing.field.string, text)
        let wide = typing.chipWidth
        typing.field.insertText("is:pr", replacementRange: NSRange(location: 0, length: typing.field.string.utf16.count))
        expectEqual(typing.chipWidth, wide, "the pill under it never shows past it")
        give("is:pr", to: typing)
        expectEqual(h.searches.map { $0.props.query?.text }, ["is:pr"])
        expectEqual(h.searches[0].props.frame.height, 300)
        expectEqual(h.editor.undoHistory.undoName, "Edit Search")
        h.editor.undo()
        expectEqual(h.searches[0].props.query?.text, text)
        let step = h.editor.undoHistory.undoName
        for leave in [{ $0.field.insertText("x", replacementRange: NSRange(location: 0, length: 1)); $0.field.doCommand(by: #selector(NSResponder.cancelOperation(_:))) },
                      { give("", to: $0) }, { give(text, to: $0) }] as [(TitleField) -> Void] {
            h.editor.perform(.init("editSearch"))
            typing = try field(h)
            leave(typing)
            expectEqual(h.editor.editingShapeID, nil)
            expectEqual(h.searches.map { $0.props.query?.text }, [text])
            expectEqual(h.editor.undoHistory.undoName, step)
        }
        h.editor.freeze([id])
        expect(!h.editor.canPerform(.init("editSearch")))
    },
    test("with the kit off there's no tool and no /search, and a card there still lists and opens") {
        let desk = CardDesk(), h = try desk.harness(on: false)
        desk.searches[searched(text)] = HandFaces.search
        let id = h.search(text)
        expect(!h.slash("search", "is:pr"))
        expectEqual(h.editor.shapeItems(of: id).count, 6)
        h.editor.selectedShapeIDs = [id]
        expect(h.key("\r"))
        expectEqual(desk.opened.map(\.absoluteString), [searched(text).url.absoluteString])
    },
])

/// A search's card, its rows by hand.
@MainActor
private struct Incidents {
    let desk = CardDesk(), h: EditorHarness, id: ShapeID
    init() throws {
        h = try desk.harness()
        desk.searches[searched(text)] = HandFaces.search
        id = h.search(text)
        h.editor.selectedShapeIDs = []
    }
    var opened: [String] { desk.opened.map(\.absoluteString) }
    var selected: [String]? { h.editor.selectedItems?.ids.map { ($0.base as? FoundName)?.short ?? "more" } }
    func select(_ rows: Int...) {
        h.editor.selectedShapeIDs = [id]
        h.editor.selectItems(rows.map { AnyHashable(HandFaces.search.found[$0].name) }, of: id)
    }
}

@MainActor let searchRowTests = Suite("What a search found", [
    test("a click on one of the card selected selects it, ↑ and ↓ go from one to the next and to how many more, and Escape goes back to the card") {
        let b = try Incidents()
        b.h.click(at: middle(1))
        expectEqual(b.selected, nil)
        b.h.wait(600)
        b.h.click(at: middle(1))
        expectEqual(b.selected, ["web#428"])
        expect(b.h.key(String(KeyChord.upArrow.key)))
        expectEqual(b.selected, ["shop#431"])
        for _ in 0..<5 { expect(b.h.key(String(KeyChord.downArrow.key))) }
        expectEqual(b.selected, ["more"])
        expect(b.h.key("\r"))
        expectEqual(b.opened, [searched(text).url.absoluteString], "the line opens the search")
        b.h.escape()
        expectEqual(b.selected, nil)
        expectEqual(b.h.editor.selectedShapeIDs, [b.id])
    },
    test("Return and a double-click open an issue's page and a pull request's; ⇧⌘O does the row's, one at a time, and the card's is the search") {
        let b = try Incidents()
        b.select(0)
        expect(b.h.key("\r"))
        b.select(1)
        expect(b.h.key("\r"))
        b.h.editor.perform(.openOnGitHub)
        b.h.wait(600)
        b.h.click(at: middle(2))
        b.h.click(at: middle(2), clickCount: 2)
        expectEqual(b.opened, ["https://github.com/acme/shop/issues/431", "https://github.com/acme/web/pull/428", "https://github.com/acme/web/pull/428",
                               "https://github.com/acme/shop/issues/460"])
        b.select(0, 1)
        expect(!b.h.editor.canPerform(.openOnGitHub))
    },
    test("a pull request with something drawn in its card opens as that") {
        let b = try Incidents(), card = b.h.card("acme/web#428", at: CGPoint(x: 600, y: 100))
        b.h.editor.transact(on: BoardID(owner: card)) { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))) }
        b.select(1)
        expect(b.h.key("\r"))
        expectEqual(b.h.editor.board, BoardID(owner: card))
        expectEqual(b.opened, [])
    },
    test("Add to Board puts the pull requests selected beside the search, all in one step, once each; an issue has no card to put") {
        let b = try Incidents()
        b.select(1)
        let menu = try require(b.h.secondaryClick(at: middle(1)))
        expectEqual(menu.outline.filter { ["Open on GitHub", "Edit Search", "Add to Board"].contains($0) }, ["Edit Search", "Add to Board", "Open on GitHub"])
        try menu.choose("Add to Board")
        expectEqual(b.h.pulls, ["acme/web#428"])
        expectEqual(b.h.editor.undoHistory.undoName, "Add Pull Request")
        expectEqual(b.h.editor.selectedShapeIDs, b.h.cards.map(\.id))
        let card = b.h.cards[0].props.frame, search = CGRect(x: 100, y: 100, width: 360, height: 162)
        expect(!card.intersects(search) && card.insetBy(dx: -120, dy: -120).intersects(search), "beside it: \(card)")
        b.select(1, 3, 4)
        b.h.editor.perform(.init("addFound"))
        expectEqual(b.h.pulls, ["acme/web#428", "acme/shop#455", "acme/web#419"])
        expectEqual(Set(b.h.editor.selectedShapeIDs), Set(b.h.cards.map(\.id)))
        expectEqual(b.h.editor.undoHistory.undoName, "Add Pull Requests")
        b.h.editor.undo()
        expectEqual(b.h.pulls, ["acme/web#428"])
        b.select(0)
        expect(!b.h.editor.canPerform(.init("addFound")), "an issue")
        b.select(0, 1)
        expect(!b.h.editor.canPerform(.init("addFound")), "an issue among them")
        b.h.editor.selectedShapeIDs = [b.id]
        expect(!b.h.editor.canPerform(.init("addFound")), "no row")
    },
    test("none is moved or deleted, and rows are where they're drawn as GitHub finds something else") {
        let b = try Incidents()
        b.select(0)
        let before = b.h.editor.document.shapes
        b.h.editor.perform(.delete)
        expectEqual(b.h.editor.document.shapes, before)
        b.desk.searches = [:]
        b.desk.github.searches[searched(text)] = SearchFacts(found: [found("acme/shop#1"), found("acme/shop#2")])
        b.desk.pass(3, b.h)
        expectEqual(b.h.editor.shapeItems(of: b.id).compactMap { ($0.id.base as? FoundName)?.number }, [1, 2])
        b.desk.github.searches[searched(text)] = SearchFacts(found: [found("acme/shop#2")])
        b.desk.pass(302, b.h)
        expectEqual(b.h.editor.shapeItems(of: b.id).compactMap { ($0.id.base as? FoundName)?.number }, [2])
        expectEqual(b.h.editor.document.shapes, before, "nothing of GitHub's is in the file")
    },
    test("VoiceOver hears the search, how many there are, then each, whole; its pill is the search, quiet") {
        let b = try Incidents(), said = try require(b.h.editor.accessibleDescription(of: b.id))
        expectEqual(said.label, "\(text), Search")
        expectEqual(said.value, "20 found")
        expectEqual(b.h.editor.shapeItems(of: b.id).map(\.title), [
            "Refunds fail on partial orders, shop#431, open issue", "Retry the webhook on a 502, web#428, open pull request",
            "Checkout hangs on Safari, shop#460, open issue", "Email a receipt for refunds, shop#455, draft pull request",
            "Faster product search, web#419, merged pull request", "15 more",
        ])
        let pill = try require(b.h.editor.adornmentFrames(of: b.id).first?.label)
        expectEqual(pill.text, text)
        expectEqual(pill.systemImage, "magnifyingglass")
    },
    test("its panel lists every one it knows of, and has Edit Search and Open on GitHub") {
        let desk = CardDesk(), w = try CardWindow(desk)
        defer { w.window.close() }
        desk.searches[searched(text)] = HandFaces.search
        let record = ShapeRecord(SearchCard(frame: CGRect(x: 100, y: 150, width: 360, height: 162), query: searched(text)))
        w.editor.transact { $0.insert(record) }
        w.editor.selectedShapeIDs = [record.id]
        w.window.settle()
        let words = w.hosting.controls(.staticText).map { $0.label ?? $0.title ?? "" }
        expectEqual(Array(words.prefix(2)), [text, "20 found"])
        let buttons = w.hosting.controls(.button).compactMap(\.label)
        expect(buttons.contains("Edit Search") && buttons.contains("Open on GitHub"), "\(buttons)")
        try require(w.hosting.controls(.button).first { $0.label == "Edit Search" }).press()
        w.window.settle()
        expectEqual(w.field?.string, text)
    },
])

@MainActor let searchReadTests = Suite("An agent's searches", [
    test("github search answers what GitHub finds, in its order, with the card of what's here, and puts nothing on the board") {
        let desk = try Agents(), card = desk.card("acme/shop#431"), before = desk.editor.document.shapes
        desk.github.put(pull("acme/shop#431"))
        desk.github.searches[searched("is:open (a OR b)")] = SearchFacts(count: 20, found: [
            found("acme/web#460", "Safari", issue: true), found("acme/shop#431", "Refunds"), found("acme/web#7", "Old", issue: true, .notPlanned),
        ])
        let answer = try desk.answer("github search", "is:open (a OR b)")
        expectEqual(answer["search"], "is:open (a OR b)")
        expectEqual(answer["count"], 20)
        expectEqual(answer["stale"], false)
        let rows = answer["found"]?.arrayValue ?? []
        expectEqual(rows.map { $0["name"]?.stringValue }, ["acme/web#460", "acme/shop#431", "acme/web#7"])
        expectEqual(rows.map { $0["is"]?.stringValue }, ["issue", "pull request", "issue"])
        expectEqual(rows.map { $0["state"]?.stringValue }, ["open", "open", "closed as not planned"])
        expectEqual(rows.map { $0["card"]?.stringValue }, [nil, Agents.id(card), nil])
        expectEqual(desk.editor.document.shapes, before)
        expectEqual(try desk.answer("github search", "https://github.com/pulls?q=is%3Aopen")["search"], "is:pr is:open", "a link's")
        expectEqual(try desk.answer("github search", "nothing")["found"], [])
    },
    test("one that says nothing, or is a link to something else, is refused; one GitHub doesn't answer says why") {
        let desk = try Agents()
        expect(try desk.refusal("github search", " ").hasPrefix("invalid_value: a search is some words"))
        expect(try desk.refusal("github search", "https://github.com/acme/shop").hasPrefix("invalid_value: "))
        expect(!desk.github.calls.contains { if case .search = $0 { true } else { false } }, "none of it asked")
        desk.github.fails = { if case .search = $0 { .server(502) } else { nil } }
        expectEqual(try desk.refusal("github search", "is:open"), "unavailable: the search got no answer: GitHub didn't answer")
    },
    test("what was found before stands while GitHub doesn't answer, and says it's old") {
        let desk = try Agents()
        desk.github.searches[searched("is:open")] = SearchFacts(found: [found("acme/shop#431")])
        try desk.answer("github search", "is:open")
        desk.github.trouble = .offline
        let answer = try desk.answer("github search", "is:open")
        expectEqual(answer["stale"], true)
        expectEqual(answer["trouble"], "Offline")
        expectEqual(answer["found"]?.arrayValue?.count, 1)
    },
    test("the read lists the board's searches by themselves: they're no card to land, watch or clear, and a search isn't added") {
        let desk = try Agents(), id = desk.searchCard("is:open")
        desk.github.searches[searched("is:open")] = SearchFacts(count: 3, found: [found("acme/shop#431")])
        let read = try desk.read()
        expectEqual(read["cards"], [])
        expectEqual(read["searches"], [["id": .string(Agents.id(id)), "search": "is:open", "count": 3]])
        desk.searchCard("is:draft")
        expectEqual(try desk.answer("github", "[count>1]")["searches"]?.arrayValue?.map { $0["search"] }, ["is:open"], "those a query finds")
        expectEqual(try desk.answer("github", "pull-request")["searches"], nil)
        expectEqual(read["stale"], false)
        for command in ["github allow land", "github unwatch"] {
            expect(try desk.refusal(command, arguments: ["--card", Agents.id(id)] + (command.hasSuffix("land") ? ["--no"] : [])).hasPrefix("invalid_value: "), command)
        }
        expectEqual(try desk.allowances(id), [])
        expect(try desk.refusal("github add", "https://github.com/pulls?q=is%3Aopen").hasPrefix("invalid_value: "))
        expectEqual(try desk.answer("github clear")["kept"], [])
        expectEqual(desk.editor.document.shapes.count, 2)
    },
])
