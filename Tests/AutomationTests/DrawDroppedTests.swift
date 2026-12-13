import Draw
import TestKit

// What a restatement leaves out of the words it replaces (`TextDropped`): clauses, by how much of their words is left, so a rewrap,
// a reorder or a reworded sentence says nothing.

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
                    "one word kept is no sign of it")
        expectEqual(TextDropped.dropped(from: "A late order is refunded that night.", to: "That order is the first: are the others late? Is it theirs?"),
                    ["A late order is refunded that night."], "nor are short words any text has")
    },
    test("a clause gone from a sentence that stays is named alone, neighbors as one, and a name in code is a word") {
        expectEqual(TextDropped.dropped(from: "A run claims a task, and a rejected attempt puts it back to open.", to: "A run claims a task."),
                    ["and a rejected attempt puts it back to open."])
        expectEqual(TextDropped.dropped(from: "Holds the truck, starts_at, ends_at; kept a year.", to: "Holds the truck, kept for a year."),
                    ["starts_at, ends_at"])
        expectEqual(TextDropped.dropped(from: "Holds job_id, truck_id", to: "Holds job_id, trucks"), ["truck_id"])
    },
    test("an ordinary rewrite that loses nothing says nothing: a word changed, a sentence reworded, merged or split, a list grown") {
        for (old, new) in [
            ("A patient books a slot with a doctor.", "A patient books an appointment with a doctor."),
            ("Refunds take 3 days to arrive.", "Refunds take 5 days to arrive."),
            ("The kitchen prints a ticket when an order is paid.", "Once an order is paid, the kitchen's printer makes a ticket."),
            ("Order is sent to kitchens", "Orders are sent to the kitchen"),
            ("Holds the customer, the items", "Holds the customer, the items and the tip"),
            ("- customer\n- items", "- customer: name and phone\n- items: each with a price"),
            ("Boats leave at six. They return by noon.", "Boats leave at six and return by noon."),
            ("Boats leave at six and return by noon.", "Boats leave at six. They return by noon."),
            ("Maybe Postgres, or maybe DynamoDB?", "Postgres. DynamoDB was turned down: we need joins."),
            ("Who approves a refund?", "The shift lead approves a refund."),
            ("Status: open", "Status: closed"),
        ] {
            expectEqual(TextDropped.dropped(from: old, to: new), [], new)
        }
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
