import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Find
import Foundation
import Geometry
import Highlights
import Neighbors
import TestKit

// `canvas highlight`: what it is given, what it answers, and what it refuses.

/// A shop of a few shapes, and a board under it.
private struct Shop {
    let orders = ShapeID(), payments = ShapeID(), refunds = ShapeID(), policy = ShapeID(), dotted = ShapeID(), arrowed = ShapeID()
    let backend = ShapeID(), api = ShapeID(), reads = ShapeID(), key = ShapeID(), back = ShapeID()

    var file: CanvasFile {
        CanvasFile(root: CanvasDocument(shapes: [
            leaf("orders", at: CGPoint(x: 0, y: 0), says: "every order", id: orders),
            roster("payments", at: CGPoint(x: 300, y: 0), rows: ["id", "order_id", "stripe id"], id: payments),
            roster("refunds", at: CGPoint(x: 600, y: 0), rows: ["id", "payment_id"], id: refunds),
            leaf("Refund policy", at: CGPoint(x: 0, y: 300), says: "Within 30 days of delivery", id: policy, size: CGSize(width: 260, height: 80)),
            leaf("v1.2 plan", at: CGPoint(x: 300, y: 300), id: dotted), leaf("a -> b", at: CGPoint(x: 600, y: 300), id: arrowed),
            named(AnyShapeRecord(ShapeRecord(id: backend, Pocket(CGRect(x: 0, y: 500, width: 100, height: 60)))), "Backend"),
            wire(orders, payments, says: "looks up", id: reads), wire(payments, refunds, id: key), wire(refunds, payments, id: back),
        ]), children: [backend: CanvasDocument(shapes: [leaf("API", at: CGPoint(x: 2000, y: 2000), id: api)])])
    }
}

/// `canvas highlight` and what follows it, as the app's server runs it.
@MainActor private func run(_ h: EditorHarness, _ line: String...) throws -> Result<JSON, RPCError> { try run(h, line) }

@MainActor private func run(_ h: EditorHarness, _ line: [String]) throws -> Result<JSON, RPCError> {
    let spec = try require(h.editor.registry.automationCommands.first { $0.name == "highlight" })
    let params = try spec.params(from: line, standardInput: { "" }), editor = h.editor
    return try awaitResult { () async -> Result<JSON, RPCError> in
        do throws(RPCError) {
            return .success(try await editor.registry.runAutomationCommand("highlight", params: .object(params), editor: editor))
        } catch {
            return .failure(error)
        }
    }
}

@MainActor private func refusal(_ h: EditorHarness, _ line: String...) throws -> RPCError {
    switch try run(h, line) {
    case .success(let json): throw Ran(json: json)
    case .failure(let error): return error
    }
}

private struct Ran: Error { let json: JSON }

@MainActor let commandTests = Suite("canvas highlight", [
    test("a title, a row, words as they read, an arrow by its ends, a path and an id, spelled as a script spells them or as they read") {
        let s = Shop(), h = try highlightHarness(s.file)
        let rows = try require(h.editor.shape(inFile: s.payments)?.typed(as: Roster.self)).props.rows
        let words = try require(h.editor.findWords("within 30 days", on: s.policy))
        let table: [(String, [HighlightTarget])] = [
            ("orders", [HighlightTarget(s.orders)]),
            ("\"orders\"", [HighlightTarget(s.orders)]),
            ("#\(s.orders)", [HighlightTarget(s.orders)]),
            ("\"payments\".order_id", [HighlightTarget(s.payments, .row(rows[1].id))]),
            ("\"payments\".\"stripe id\"", [HighlightTarget(s.payments, .row(rows[2].id))]),
            ("payments.order_id", [HighlightTarget(s.payments, .row(rows[1].id))]),
            ("payments.stripe id", [HighlightTarget(s.payments, .row(rows[2].id))]),
            ("\"Refund policy\".\"within 30 days\"", [HighlightTarget(s.policy, .words(words))]),
            ("Refund policy.\"within 30 days\"", [HighlightTarget(s.policy, .words(words))]),
            ("v1.2 plan", [HighlightTarget(s.dotted)]),
            ("a -> b", [HighlightTarget(s.arrowed)]),
            ("\"orders\" -> \"payments\"", [HighlightTarget(s.reads)]),
            ("orders -> payments", [HighlightTarget(s.reads)]),
            ("payments <- orders", [HighlightTarget(s.reads)]),
            ("payments <-> refunds", [HighlightTarget(s.key), HighlightTarget(s.back)]),
            ("#\(s.reads)", [HighlightTarget(s.reads)]),
            ("\"Backend\" > \"API\"", [HighlightTarget(s.api)]),
            ("API", [HighlightTarget(s.api)]),
        ]
        for (text, targets) in table {
            _ = try run(h, text).get()
            expectEqual(h.highlights.current?.targets, targets, text)
            h.highlights.dismiss()
            h.editor.showBoard(.root)
        }
    },
    test("what matches nothing is refused with what is near it, and nothing is highlighted") {
        let s = Shop(), h = try highlightHarness(s.file)
        let table: [(String, String, String, String?)] = [
            ("ordrs", "unknown_title", "there's no shape called \"ordrs\"", "did you mean \"orders\"?"),
            ("\"payments\".orderid", "unknown_row", "\"payments\" has no row called \"orderid\"", "order_id"),
            ("payments.orderid", "unknown_row", "\"payments\" has no row called \"orderid\"", "order_id"),
            ("\"Refund policy\".\"within 40 days\"", "unknown_words", "\"Refund policy\" doesn't say \"within 40 days\"", "Within 30 days of delivery"),
            ("\"v1.2 plan\".\"anything\"", "unknown_words", "\"v1.2 plan\" doesn't say \"anything\"", "it shows no words: name it alone"),
            ("payments -> orders", "unknown_arrow", "no arrow goes from \"payments\" to \"orders\"", "one goes the other way: \"orders\" -> \"payments\""),
            ("orders -> refunds", "unknown_arrow", "no arrow goes from \"orders\" to \"refunds\"", "canvas query '\"orders\":points-to(*)' lists what \"orders\" points to"),
            ("\"orders", "invalid_params", "isn't closed", nil),
        ]
        for (text, reason, message, hint) in table {
            let error = try refusal(h, text)
            expectEqual(error.reason, reason, text)
            expect(error.message.contains(message), "\(text): \(error.message)")
            if let hint { expect(error.hint?.contains(hint) == true, "\(text): \(error.hint ?? "none")") }
        }
        expectEqual(h.shown, nil)
        expectEqual(try refusal(h, "--off", "orders").reason, "invalid_params")
    },
    test("of two that are called that, a row of one or its words is refused as the name alone is: which one isn't said") {
        let h = try highlightHarness(CanvasFile(root: CanvasDocument(shapes: [
            roster("payments", at: .zero, rows: ["id"]), roster("payments", at: CGPoint(x: 300, y: 0), rows: ["id"]), leaf("v1", at: CGPoint(x: 600, y: 0), says: "x.y is here"),
        ])))
        let alone = try refusal(h, "payments")
        expectEqual(alone.reason, "ambiguous_title")
        for text in ["payments.id", "\"payments\".id", "payments.\"some words\""] {
            let error = try refusal(h, text)
            expectEqual(error.reason, "ambiguous_title", text)
            expectEqual(error.message, alone.message, text)
        }
        expect(try run(h, "v1.x.y").isSuccess, "a title before the last dot that nothing has is passed over for a shorter one")
    },
    test("the answer says what is highlighted, on which board, and what they see of it") {
        let s = Shop(), h = try highlightHarness(s.file)
        h.editor.camera.origin = CGPoint(x: -100, y: -100)
        let first = try run(h, "payments.order_id", "Refund policy.\"within 30 days\"", "orders -> payments", "--say", "  Here ").get()
        expectEqual(first, try JSON(text: """
            {"board": {"shows": "root", "showsPath": ["root"]}, "style": "marker", "view": "stayed", "highlighted": [
              {"id": "\(s.payments)", "kind": "roster", "title": "payments", "board": "root", "row": "order_id"},
              {"id": "\(s.policy)", "kind": "leaf", "title": "Refund policy", "board": "root", "words": "Within 30 days"},
              {"id": "\(s.reads)", "kind": "wire", "title": "looks up", "board": "root", "connection": {
                "type": "wire", "from": {"id": "\(s.orders)", "title": "orders"}, "to": {"id": "\(s.payments)", "title": "payments"}}}]}
            """))
        expectEqual(h.highlights.current?.words, "  Here ")
        let second = try run(h, "API").get()
        expectEqual(second["view"]?.stringValue, "later")
        expectEqual(second["notes"], .array([.string("it follows the one before it, each seen for a moment")]))
        h.play(2000)
        expectEqual(h.shown, [s.api])
        let third = try run(h, "orders").get()
        expectEqual(third["view"]?.stringValue, "later")
        h.play(2000)
        h.press(at: CGPoint(x: 900, y: 600))
        h.release()
        h.press(at: h.view(CGPoint(x: 100, y: 50)))
        h.drag(to: CGPoint(x: 400, y: 300))
        let busy = try run(h, "API").get()
        expectEqual(busy["view"]?.stringValue, "label")
        expectEqual(busy["notes"], .array([.string("they are typing or dragging, so the view stayed: a label at its edge leads there")]))
        h.release()
        let off = try run(h, "--off").get()
        expectEqual(off["highlighted"]?.arrayValue?.first?["title"]?.stringValue, "API")
        expectEqual(off["view"], nil)
        expectEqual(h.shown, nil)
        expectEqual(try run(h, "--off").get()["highlighted"], .array([]), "nothing was")
        h.editor.setOnScreen(false)
        expectEqual(try run(h, "orders").get()["notes"], .array([.string("their window can't be seen now: it plays when they look")]))
    },
    test("what it leads to, as many steps as asked, is lit, and the answer lists the nearest, how many steps away, and says how many can't be seen from there") {
        let t = Town(), h = try highlightHarness(t.file)
        let near = try run(h, "payments", "--upstream", "1", "--downstream", "1").get()
        expectEqual(near["downstream"], try JSON(text: """
            {"count": 1, "nearest": [{"id": "\(t.ledger)", "kind": "leaf", "title": "ledger", "board": "\(t.data)", "inside": ["Data"], "steps": 1}]}
            """))
        expectEqual(near["upstream"]?["count"]?.numberValue, 4)
        expectEqual(near["upstream"]?["elsewhere"]?.numberValue, 3)
        expectEqual(near["notes"], .array([.string("3 of what is lit are on other boards: labels at the view's edge lead there")]))
        expectEqual(h.highlights.current?.reach?.up.things.count, 4)
        h.play(2000)
        let all = try run(h, "payments", "--upstream", "ALL").get(), nearest = all["upstream"]?["nearest"]?.arrayValue ?? []
        expectEqual(all["downstream"], nil)
        expectEqual(all["upstream"]?["count"]?.numberValue, 6)
        expectEqual(nearest.map { $0["steps"]?.numberValue }, [1, 1, 1, 1, 2, 2])
        expectEqual(Set(nearest.compactMap { $0["title"]?.stringValue }), ["audit", "orders", "charge", "refund", "retry", "receipt"])
        // Nothing leads to the end of a line, and nothing on from the start of one.
        let none = try run(h, "receipt", "--upstream", "all").get()
        expectEqual(none["upstream"], .object(["count": .number(0), "nearest": .array([])]))
        expectEqual(none["notes"]?.arrayValue?.last, .string("no arrow leads to it, so nothing more is lit"))
        expectEqual(try run(h, "ledger", "--downstream", "2").get()["notes"]?.arrayValue?.last, .string("no arrow leads on from it, so nothing more is lit"))
    },
    test("of several on different boards the first one's is shown, and the answer says how the rest are there") {
        let t = Town(), h = try highlightHarness(t.file)
        let shown = try run(h, "audit", "payments", "charge", "receipt").get()
        expectEqual(shown["board"]?["shows"], .string("root"))
        expectEqual(shown["highlighted"]?.arrayValue?.compactMap { $0["board"]?.stringValue }, ["root", t.data.description, t.billing.description, t.mail.description])
        expectEqual(shown["notes"], .array([.string(
            "\"payments\", \"charge\" and \"receipt\" are on another board than the first: a reference there, or the card that holds it, is marked instead")]))
        h.play(2000)
        let away = try run(h, "ledger", "audit").get()
        expectEqual(away["board"]?["shows"], .string(t.data.description))
        expectEqual(away["notes"], .array([.string("\"audit\" can't be seen from the first one's board: a label at the view's edge leads there")]))
    },
    test("a number of steps that isn't one is refused, and so is asking where an arrow leads") {
        let s = Shop(), h = try highlightHarness(s.file)
        for (line, message) in [(["orders", "--upstream", "0"], "--upstream takes a number of steps, or all, not \"0\""),
                                (["orders", "--downstream", "some"], "--downstream takes a number of steps, or all, not \"some\""),
                                (["orders -> payments", "--upstream", "all"], "only shapes and their rows lead anywhere, not an arrow"),
                                (["--off", "--upstream", "all"], "--off takes down what is highlighted, and names nothing")] {
            guard case .failure(let error) = try run(h, line) else { throw Ran(json: .array(line.map { .string($0) })) }
            expectEqual(error.message, message)
        }
        expectEqual(h.shown, nil)
        // With a shape named beside it, that is what leads somewhere.
        let both = try run(h, "orders -> payments", "refunds", "--upstream", "1").get()
        expectEqual(both["upstream"]?["nearest"]?.arrayValue?.compactMap { $0["title"]?.stringValue }, ["payments"])
    },
    test("its help lists each style with what it is for, in the style's own words") {
        let h = try highlightHarness(CanvasFile(root: CanvasDocument()))
        let spec = try require(h.editor.registry.automationCommands.first { $0.name == "highlight" })
        let choices = try require(spec.arguments.first { $0.option == "--style" }).choices
        expectEqual(choices.map(\.value), HighlightStyle.allCases.map(\.rawValue))
        expectEqual(choices.map(\.description), HighlightStyle.allCases.map { $0.schemaDescription ?? "" })
        let help = spec.help().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for style in HighlightStyle.allCases { expect(help.contains(try require(style.schemaDescription)), style.rawValue) }
    },
])

extension Result {
    fileprivate var isSuccess: Bool { if case .success = self { true } else { false } }
}
