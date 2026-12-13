import Draw
import TestKit

// What a restatement leaves out of the words it replaces (`TextDropped`): sentences and lines, by their words, so a rewrap or a
// reorder says nothing and a reworded sentence is named.

@MainActor let drawDroppedTests = Suite("draw: words a rewrite drops", [
    test("nothing is dropped by the same words, rewrapped, reordered, or in another case") {
        let old = "Refunds happen that night. No questions asked.\nOrders are held."
        expectEqual(TextDropped.dropped(from: old, to: old), [])
        expectEqual(TextDropped.dropped(from: old, to: "Orders are\nheld. no questions asked. REFUNDS happen that night."), [])
        expectEqual(TextDropped.dropped(from: old, to: "Nothing is lost: orders are held, refunds happen that night, and no questions asked."), [])
        expectEqual(TextDropped.dropped(from: "Anything.", to: ""), ["Anything."], "a text rewritten to nothing drops it all")
        expectEqual(TextDropped.dropped(from: "", to: "New words."), [])
    },
    test("a sentence the new words have no sign of is named, in the order it was written, and a line of a list") {
        expectEqual(TextDropped.dropped(from: "Refunds happen that night. No questions asked. Orders are held.", to: "Orders are held. Refunds happen that night."),
                    ["No questions asked."])
        expectEqual(TextDropped.dropped(from: "- one\n- two\n- three", to: "- one\n- three"), ["- two"])
        expectEqual(TextDropped.dropped(from: "Refunds happen that night.", to: "Refunds are paid next week."), ["Refunds happen that night."],
                    "a reworded sentence is named")
    },
    test("a number or an abbreviation's dot is no sentence's end") {
        expectEqual(TextDropped.dropped(from: "Costs 1.5 dollars. Ask Dr. Who.", to: "Ask Dr. Who. Costs 1.5 dollars."), [])
    },
    test("at most three are named, each cut at sixty characters, then how many more") {
        let long = String(repeating: "word ", count: 40) + "end."
        let shown = TextDropped.dropped(from: long, to: "x")
        expectEqual(shown.count, 1)
        expectEqual(shown[0].count, TextDropped.width)
        expect(shown[0].hasSuffix("…"), shown[0])
        expectEqual(TextDropped.dropped(from: "A one. B two. C three. D four. E five.", to: "nothing alike"),
                    ["A one.", "B two.", "C three.", "and 2 more"])
    },
])
