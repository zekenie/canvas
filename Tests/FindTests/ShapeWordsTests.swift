@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Find
import Geometry
import TestKit

/// A disc that shows what a test says: its texts in order, the one that names it first, each drawn on a line of its own.
@MainActor final class SaysPlugin: CanvasPlugin {
    nonisolated var id: PluginID { "says" }
    var name = ""
    var lines: [String] = []
    var textsRead = 0
    var rectsAsked = 0

    func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(adopting: ShapeCapability("that is a disc") { $0.kind == Disc.kind }) { discs in
            discs.findableTexts("name", names: true, texts: { [self] _, _ in
                textsRead += 1
                return name.isEmpty ? [] : [FindableText(field: "name", text: name)]
            }, rects: { [self] _, _, ranges, _ in rects(ranges, line: 0) })
            discs.findableTexts("lines", texts: { [self] _, _ in
                textsRead += 1
                return lines.enumerated().map { FindableText(field: "line \($0.offset)", text: $0.element) }
            }, rects: { [self] _, field, ranges, _ in rects(ranges, line: Int(field.dropFirst(5))! + 1) })
        }
    }

    private func rects(_ ranges: [Range<Int>], line: Int) -> [[CGRect]] {
        rectsAsked += 1
        return ranges.map { [CGRect(x: CGFloat($0.lowerBound), y: CGFloat(line) * 20, width: CGFloat($0.count), height: 16)] }
    }
}

@MainActor private func memoHarness(_ body: String, memos plugin: MemosPlugin = MemosPlugin(), id: ShapeID) throws -> EditorHarness {
    try findHarness(CanvasFile(root: CanvasDocument(shapes: memos([body], ids: [id]))), memos: plugin)
}

@MainActor private func saysHarness(_ name: String, _ lines: [String], id: ShapeID) throws -> (EditorHarness, SaysPlugin) {
    let says = SaysPlugin()
    says.name = name
    says.lines = lines
    let disc = AnyShapeRecord(ShapeRecord(id: id, Disc(CGRect(x: 100, y: 100, width: 80, height: 80))))
    return (try findHarness(CanvasFile(root: CanvasDocument(shapes: [disc])), more: [says]), says)
}

@MainActor let shapeWordsTests = Suite("Words one shape shows", [
    test("they are found as they read, at the right units of the text as it is, over whole characters") {
        // The text, what's asked, and what's found of the text (nil: nothing).
        let table: [(String, String, String?)] = [
            ("Refunds Within 30 Days", "within 30 days", "Within 30 Days"),
            ("the ﬁnal draft", "final draft", "ﬁnal draft"),
            ("a ﬁle", "file", "ﬁle"),
            ("a ﬁle", "ile", nil),
            ("Straße 4", "strasse", "Straße"),
            ("Straße 4", "stras", nil),
            ("Straße 4", "4", "4"),
            ("İstanbul office", "istanbul", "İstanbul"),
            ("İ then refunds", "refunds", "refunds"),
            ("Cafe\u{301} menu", "café", "Cafe\u{301}"),
            ("our cafe\u{301} menu", "cafe menu", "cafe\u{301} menu"),
            ("🇫🇷 refunds 👩‍👩‍👧", "refunds", "refunds"),
            ("flag 🇫🇷 here", "🇫🇷 here", "🇫🇷 here"),
            ("flag 🇫🇷 here", "🇫", nil),
            ("😀 within\n30   days 🇫🇷", "within 30 days", "within\n30   days"),
            ("a\u{00A0}b\tc", "  a b\n c ", "a\u{00A0}b\tc"),
            ("we don’t refund", "don't refund", "don’t refund"),
            ("we don't refund", "don’t refund", "don't refund"),
            ("sold “as is” only", "\"as is\"", "“as is”"),
            ("pages 3–5", "3-5", "3–5"),
            ("non\u{2011}refundable fee", "non-refundable", "non\u{2011}refundable"),
            ("Ｆｕｌｌ width", "full", "Ｆｕｌｌ"),
            ("refund policy", "refnd", nil),
            ("refund policy", "policy refund", nil),
            ("refund", "   \n ", nil),
            ("refund", "", nil),
        ]
        for (text, asked, expected) in table {
            let id = ShapeID()
            let h = try memoHarness(text, id: id)
            let found = h.editor.findWords(asked, on: id)
            expectEqual(found?.words, expected, "\(text.debugDescription) for \(asked.debugDescription)")
            guard let found else { continue }
            let units = Array(text.utf16)[found.range]
            expectEqual(Array(units), Array(found.words.utf16), "the range is the text's own: \(text.debugDescription)")
            expectEqual(h.editor.rects(of: found), [try require(memoRect(id, found.range, in: h.editor))])
        }
    },
    test("whole words come before a place inside a longer word, and a place inside one is found when it's all there is") {
        let id = ShapeID()
        let h = try memoHarness("concat then cat", id: id)
        expectEqual(h.editor.findWords("cat", on: id)?.range, 12..<15)
        expectEqual(h.editor.findWords("once", on: id), nil)
        expectEqual(h.editor.findWords("onca", on: id)?.range, 1..<5)
    },
    test("of a shape's texts, in their order, the one that names it is read last") {
        let id = ShapeID()
        let (h, _) = try saysHarness("Refund policy", ["about refunds", "refund policy: 30 days"], id: id)
        expectEqual(h.editor.findWords("refund policy", on: id)?.field, "line 1")
        expectEqual(h.editor.findWords("30 days", on: id)?.field, "line 1")
        expectEqual(h.editor.findWords("refund", on: id)?.field, "line 1", "a whole word after one inside a longer word")
        expectEqual(h.editor.findWords("about", on: id)?.field, "line 0")
        expectEqual(h.editor.findWords("policy 30", on: id), nil, "not from one text into the next")
    },
    test("a whole word in the title comes before a place inside a word elsewhere") {
        let id = ShapeID()
        let (h, _) = try saysHarness("Refund", ["refunds are slow"], id: id)
        expectEqual(h.editor.findWords("refund", on: id)?.field, "name")
    },
    test("nothing for a shape that was never there or shows no text, and no Find needed to have been opened") {
        let id = ShapeID(), box = ShapeRecord(Box(CGRect(x: 0, y: 300, width: 10, height: 10)))
        let h = try findHarness(CanvasFile(root: CanvasDocument(shapes: memos(["a pear"], ids: [id]) + [AnyShapeRecord(box)])))
        expectEqual(h.editor.findWords("pear", on: ShapeID()), nil)
        expectEqual(h.editor.findWords("pear", on: box.id), nil)
        expectEqual(h.editor.texts(near: "pear", on: box.id, limit: 3), [])
        expectEqual(h.editor.findWords("pear", on: id)?.words, "pear")
        #if DEBUG
        expectEqual(h.editor.find?.recordsRead, 0, "the index isn't built for it")
        #endif
    },
    test("a shape on another board is found, and drawn once its board is shown") {
        let pockets = PocketFile(root: ["a plum"], inA: ["a fig"], inA1: ["a ripe pear"], inB: [])
        let h = try findHarness(pockets.file)
        let id = pockets.inA1[0].id
        let found = try require(h.editor.findWords("ripe pear", on: id))
        expectEqual(h.editor.rects(of: found), [])
        h.editor.showBoard(pockets.a1Board)
        expectEqual(h.editor.rects(of: found), [try require(memoRect(id, 2..<11, in: h.editor))])
    },
    test("as the shape changes, the words are followed, or nothing is pointed at") {
        let id = ShapeID()
        let h = try memoHarness("a ripe pear", id: id)
        let found = try require(h.editor.findWords("ripe pear", on: id))
        @MainActor func shown() -> [CGRect] { h.editor.rects(of: found) }
        @MainActor func set(_ body: String) { h.editor.transact { $0.update(id, as: Memo.self) { $0.props.body = body } } }
        set("now a very Ripe  Pear")
        expectEqual(shown(), [try require(memoRect(id, 11..<21, in: h.editor))])
        set("a ripe plum")
        expectEqual(shown(), [])
        set("overripe pears, one ripe pear")
        expectEqual(shown(), [try require(memoRect(id, 20..<29, in: h.editor))], "the whole words, not the same letters inside others")
        h.editor.transact { $0.moveBox(id, to: CGPoint(x: 300, y: 300)) }
        expectEqual(shown(), [try require(memoRect(id, 20..<29, in: h.editor))])
        h.editor.transact { $0.delete([id]) }
        expectEqual(shown(), [])
        expectEqual(h.editor.findWords("ripe pear", on: id), nil)
        h.editor.undo()
        expectEqual(shown(), [try require(memoRect(id, 20..<29, in: h.editor))])
    },
    test("whole words that end up inside a longer word where they were are looked for again") {
        let id = ShapeID()
        let h = try memoHarness("the cat sat", id: id)
        let found = try require(h.editor.findWords("cat", on: id))
        h.editor.transact { $0.update(id, as: Memo.self) { $0.props.body = "one cater, a cat" } }
        expectEqual(h.editor.rects(of: found), [try require(memoRect(id, 13..<16, in: h.editor))])
    },
    test("asked again with no change, nothing is read or laid out; a commit does it once more") {
        let id = ShapeID(), plugin = MemosPlugin()
        let h = try memoHarness("a pear", memos: plugin, id: id)
        let found = try require(h.editor.findWords("pear", on: id))
        _ = h.editor.rects(of: found)
        expectEqual(plugin.textsRead, 1)
        expectEqual(plugin.rectsAsked, 1)
        for _ in 0..<3 { _ = h.editor.rects(of: found) }
        _ = h.editor.findWords("pear", on: id)
        expectEqual(plugin.textsRead, 1)
        expectEqual(plugin.rectsAsked, 1)
        h.editor.transact { $0.moveBox(id, to: CGPoint(x: 300, y: 300)) }
        _ = h.editor.rects(of: found)
        _ = h.editor.rects(of: found)
        expectEqual(plugin.textsRead, 2)
        expectEqual(plugin.rectsAsked, 2)
    },
    test("texts said to have changed with no commit are read again, and a text sized in view points follows the zoom") {
        let id = ShapeID()
        let (h, says) = try saysHarness("", ["a pear"], id: id)
        let found = try require(h.editor.findWords("pear", on: id))
        expectEqual(h.editor.rects(of: found), [CGRect(x: 102, y: 120, width: 4, height: 16)])
        says.lines = ["one more pear"]
        h.editor.find?.textsDidChange(of: [id])
        expectEqual(h.editor.rects(of: found), [CGRect(x: 109, y: 120, width: 4, height: 16)])

        let badges = BadgesPlugin()
        let box = ShapeRecord(Box(CGRect(x: 100, y: 100, width: 400, height: 400)))
        let other = try findHarness(CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(box)])), more: [badges])
        let badge = try require(other.editor.findWords("badge", on: box.id))
        expectEqual(other.editor.rects(of: badge).first?.minY, 80)
        other.editor.camera = Camera(origin: .zero, zoom: 0.25)
        expectEqual(other.editor.rects(of: badge).first?.minY, 20, "drawn as a skeleton, it is where its contribution says")
        expectEqual(badges.layouts, 2)
    },
    test("for words it doesn't show, its lines most like them, the title last among equals") {
        let id = ShapeID()
        let (h, _) = try saysHarness("Returns", ["Shipping is free\n  Returns within 30 days  \n\nNo refunds on gifts"], id: id)
        expectEqual(h.editor.texts(near: "within thirty days", on: id, limit: 1), ["Returns within 30 days"])
        expectEqual(h.editor.texts(near: "zzzz", on: id, limit: 9), ["Shipping is free", "Returns within 30 days", "No refunds on gifts", "Returns"])
        expectEqual(h.editor.texts(near: "free", on: id, limit: 0), [])
    },
    test("a shape's texts are read whole, each saying whether it names the shape, with no Find opened and on any board") {
        let id = ShapeID()
        let (h, says) = try saysHarness("Returns", ["Shipping is free\n  within 30 days", "No refunds"], id: id)
        let whole = [ShownText(text: "Returns", isName: true), ShownText(text: "Shipping is free\n  within 30 days", isName: false),
                     ShownText(text: "No refunds", isName: false)]
        expectEqual(h.editor.shownTexts(of: id), whole)
        says.name = ""
        h.editor.find?.textsDidChange(of: [id])
        expectEqual(h.editor.shownTexts(of: id), Array(whole.dropFirst()), "read again once they are said to have changed")
        expectEqual(h.editor.shownTexts(of: ShapeID()), [])
        let pockets = PocketFile(root: ["a plum"], inA: ["a fig"], inA1: ["a ripe pear"], inB: [])
        let far = try findHarness(pockets.file)
        expectEqual(far.editor.shownTexts(of: pockets.inA1[0].id), [ShownText(text: "a ripe pear", isName: false)])
    },
])
