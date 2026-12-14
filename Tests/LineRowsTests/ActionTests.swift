import AppKit
import Canvas
import CanvasTesting
import LineRows
import TestKit
import TextEditing

// An action row in a line's list ("New type Problem"): listed after every word whatever its score, done by Return (or a click),
// as Tab does it too (Tab picks either, the list's rule), while Return never picks a word; done, the host is handed the action and
// the range of the words it was offered for, and the words can stand for what it made. The session's part (one step with the
// line's commit, the caret kept) is held by the kit's tests, whose grammars offer one.

@MainActor private final class ActionField {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 40), styleMask: [.titled], backing: .buffered, defer: false)
    let field = LineField()
    var done: [(action: LineAction, range: NSRange)] = []
    let action = LineAction(step: "New Tally") { _ in PartAddress(ShapeID()) }
    /// Whether the grammar says the action is the default (nothing else is called what's typed).
    var isDefault = false

    init() {
        window.isReleasedWhenClosed = false
        field.frame = CGRect(x: 0, y: 0, width: 400, height: 20)
        window.contentView = field
        field.offering = { [unowned self] in
            let length = (field.string as NSString).length
            return LineOffers(range: NSRange(location: 0, length: length), query: field.string,
                              items: [.action("New tally \(field.string)", action, isDefault: isDefault), LineOffer(CaretCompletion(label: "zebra", insert: "zebra"))])
        }
        field.onAction = { [unowned self] action, range in done.append((action, range)) }
        window.makeFirstResponder(field)
    }

    func type(_ text: String) {
        window.type(text)
        window.settle()
    }

    func press(_ chord: Chord) {
        window.press(chord)
        window.settle()
    }
}

@MainActor let actionTests = Suite("Action rows", [
    test("an action is listed after the words, whatever its score; Return does it, handing the host the words' range; the words then stand for what it made") {
        let a = ActionField()
        a.type("ze")
        expectEqual(a.field.listedOffers, ["zebra", "New tally ze"], "the action last though it was offered first")
        a.press(.down)
        expectEqual(a.field.highlightedOffer, "New tally ze")
        a.press(.return)
        expectEqual(a.done.count, 1)
        expectEqual(a.done.first?.action, a.action)
        expectEqual(a.done.first?.range, NSRange(location: 0, length: 2))
        expectEqual(a.field.string, "ze", "an action puts no words in")
        let made = PartAddress(ShapeID())
        a.field.stand(for: made, at: NSRange(location: 0, length: 2))
        expectEqual(a.field.line.references.map(\.target), [made])
    },
    test("Tab picks either, the list's rule: on an action it does it; Return on a word goes on to the line, as every line's list") {
        let a = ActionField()
        a.type("New")
        a.press(.down)
        expectEqual(a.field.highlightedOffer, "New tally New")
        a.press(.tab)
        expectEqual(a.done.count, 1, "Tab does the action")
        a.field.selectAll(nil)
        a.type("zeb")
        expectEqual(a.field.highlightedOffer, "zebra")
        a.press(.return)
        expectEqual(a.done.count, 1)
        expect(!a.field.string.contains("zebra"), "Return never picks a word: \(a.field.string)")
    },
    test("apis 16, 17: an action the grammar says is the default is highlighted though listed last, so Return does it") {
        let a = ActionField()
        a.isDefault = true
        a.type("ze")
        expectEqual(a.field.listedOffers, ["zebra", "New tally ze"], "still last")
        expectEqual(a.field.highlightedOffer, "New tally ze", "and highlighted")
        a.press(.return)
        expectEqual(a.done.count, 1, "Return does it")
    },
    test("an action the grammar doesn't say is the default is never done by a key that didn't go to it: listed alone, Return is the line's and Tab goes on; ↓ goes to it, and Return does it then") {
        let a = ActionField()
        var keys: [LineKey] = []
        a.field.onKey = { key in keys.append(key); return true }
        a.type("Integer")
        expectEqual(a.field.listedOffers, ["New tally Integer"])
        expectEqual(a.field.highlightedOffer, nil, "nothing highlighted by itself")
        a.press(.return)
        expectEqual(keys, [.commit], "Return writes the line")
        a.type("s")
        expectEqual(a.field.highlightedOffer, nil)
        a.press(.tab)
        expectEqual(keys, [.commit, .next], "Tab goes on to the next stop")
        expectEqual(a.done.count, 0)
        a.type(" ")
        a.press(.down)
        expectEqual(a.field.highlightedOffer, "New tally Integers ", "↓ goes to it")
        a.press(.return)
        expectEqual(a.done.count, 1)
        expectEqual(keys, [.commit, .next])
    },
    test("apis 18, 19: the caret come to the end of a dashed name (words that name nothing yet) opens its offers; elsewhere, and in an undashed name, it doesn't") {
        let a = ActionField()
        a.isDefault = true
        a.field.show(LineText("Refund more"))
        a.field.highlights = [TextHighlight(range: NSRange(location: 0, length: 6), fill: .clear, stroke: .gray, isDashed: true)]
        a.field.setSelectedRange(NSRange(location: 3, length: 0))
        expect(a.field.listedOffers.isEmpty, "inside it: nothing opens")
        a.field.setSelectedRange(NSRange(location: 6, length: 0))
        expectEqual(a.field.highlightedOffer, "New tally Refund more", "at its end: the offers, the action highlighted")
        a.press(.escape)
        a.field.highlights = [TextHighlight(range: NSRange(location: 0, length: 6), fill: .gray)]
        a.field.setSelectedRange(NSRange(location: 11, length: 0))
        a.field.setSelectedRange(NSRange(location: 6, length: 0))
        expect(a.field.listedOffers.isEmpty, "a solid pill names something: nothing opens")
    },
    test("apis 16: the list anchors at the offers' anchor where the query leaves out a quote their range has, else at the query's start") {
        let a = ActionField()
        a.field.show(LineText("\"Refund\""), caret: 8)
        a.field.offering = {
            LineOffers(range: NSRange(location: 0, length: 8), query: "Refund", items: [LineOffer(CaretCompletion(label: "Refunds", insert: "Refunds"))], anchor: 1)
        }
        a.field.refreshOffers()
        expectEqual(a.field.listedOffers, ["Refunds"])
        expectEqual(a.field.listAnchorLocation, 1, "after the opening quote, the caret being after the closing one")
        a.field.offering = {
            LineOffers(range: NSRange(location: 0, length: 8), query: "Refund", items: [LineOffer(CaretCompletion(label: "Refunds", insert: "Refunds"))])
        }
        a.field.refreshOffers()
        expectEqual(a.field.listAnchorLocation, 2, "without it, the caret less the query's length")
    },
    test("apis 18: a caret the session places at the end of a dashed name (arriving on a row by Tab or ↑ ↓) opens nothing, so Tab and the arrows go on; the person moving it there does") {
        let a = ActionField()
        a.isDefault = true
        a.field.show(LineText("Refund more"))
        a.field.highlights = [TextHighlight(range: NSRange(location: 0, length: 6), fill: .clear, stroke: .gray, isDashed: true)]
        a.field.placing { a.field.setSelectedRange(NSRange(location: 6, length: 0)) }
        expect(a.field.listedOffers.isEmpty, "placed: nothing opens")
        a.field.setSelectedRange(NSRange(location: 3, length: 0))
        a.field.setSelectedRange(NSRange(location: 6, length: 0))
        expectEqual(a.field.highlightedOffer, "New tally Refund more", "moved there: the offers")
    },
])
