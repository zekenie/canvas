@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Foundation
import TestKit

// Changes that come one upon another: a second while a run has the first in hand, wherever that stands; one made by whoever hears of
// an answer; several in one step.

/// A change to the shop, made by itself.
private struct Change {
    let name: String
    let make: @MainActor (EditorHarness) throws -> Void

    init(_ name: String, _ make: @escaping @MainActor (EditorHarness) throws -> Void) {
        self.name = name
        self.make = make
    }
}

/// Two changes, the second of which meets what the first began.
private let pairs: [(first: Change, then: Change)] = [
    (Change("an order's total") { $0.type(1_000, in: "total", of: id(20)) }, Change("the same again") { $0.type(8, in: "total", of: id(20)) }),
    (Change("a type deleted") { h in h.editor.transact { $0.delete(inFile: [id(2)]) } }, Change("and back") { $0.editor.undo() }),
    (Change("a type deleted") { h in h.editor.transact { $0.delete(inFile: [id(1)]) } }, Change("and an order typed on") { $0.type(5, in: "total", of: id(21)) }),
    (Change("a loop made") { $0.give("{\"Acme\"}.unpaid", in: "total", of: id(22)); $0.give("sum({\"Bolt\"}.orders.total)", in: "unpaid", of: id(10)) },
     Change("and opened by what is typed") { $0.type(3, in: "unpaid", of: id(10)) }),
    (Change("a loop made") { $0.give("{\"Two\"}.total", in: "total", of: id(20)); $0.give("{\"One\"}.total", in: "total", of: id(21)) },
     Change("and gone round another way") { $0.give("{\"Three\"}.total", in: "total", of: id(21)); $0.give("{\"One\"}.total", in: "total", of: id(22)) }),
    (Change("a value called something else") { $0.relabel(id(2), "total", "amount") }, Change("and another called that") { $0.relabel(id(2), "paid", "total") }),
    (Change("a type's formula") { $0.recast(id(1), "averageOrder", "sum(orders.total)") }, Change("and one that doesn't read") { $0.recast(id(1), "averageOrder", "sum(orders.total") }),
    (Change("a shape renamed") { $0.give("{\"One\"}.total", in: "first", of: id(11)); $0.rename(id(20), "Four") }, Change("and another called that") { $0.rename(id(22), "One") }),
    (Change("an arrow drawn") { $0.link(id(40), from: id(22), to: id(10), of: [id(3)]) }, Change("and the first let go") { h in h.editor.transact { $0.delete(inFile: [id(32)]) } }),
    (Change("a customer deleted") { h in h.editor.transact { $0.delete(inFile: [id(10)]) } }, Change("and another file") { $0.editor.replaceFile(with: try shop().editor.file) }),
]

@MainActor let meetingTests = Suite("Kept answers, changes that meet", [
    test("a change that comes while another is anywhere in hand leaves what both say") {
        for (first, then) in pairs {
            // As far as the first run goes by itself, a few steps at a time.
            for steps in [0, 1, 2, 4, 8, 16, 32] {
                let h = try shop(), mirror = Mirror(h), what = "\(first.name), cut after \(steps), \(then.name)"
                h.settleFormulas()
                h.formulas.cutsRuns = { steps }
                try first.make(h)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
                try then.make(h)
                h.formulas.cutsRuns = nil
                h.settleFormulas()
                expectRight(h, what)
                expectEqual(mirror.missed(h), [], what)
            }
        }
    },
    test("and one that comes as the other is on its way home") {
        for (first, then) in pairs {
            let h = try shop(), mirror = Mirror(h), what = "\(first.name), \(then.name)"
            h.settleFormulas()
            try h.sendAway { try first.make(h) }
            try then.make(h)
            h.settleFormulas()
            expectRight(h, what)
            expectEqual(mirror.missed(h), [], what)
        }
    },
    test("whoever writes to the file for an answer it hears of is heard in turn, and the last word is the file's") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        // Orders are paid off, one for each time it is told, until none is owed for. A write waits a turn: the file may be in delivery.
        h.formulas.onChange { [weak h] change in
            guard let h, change.slots[id(10)]?.contains("unpaid") == true, h.formulas.answer(of: id(10), "unpaid")?.value != .number(0) else { return }
            guard let owed = [id(20), id(21), id(40), id(41)].first(where: { h.editor.shape(inFile: $0)?[Typed.self]?.values["paid"] != true }) else { return }
            Task { @MainActor in h.type(true, in: "paid", of: owed) }
        }
        h.editor.transact { transaction in
            for n in [40, 41] {
                transaction.insert(record(id(n), Chore(unit), "Order \(n)", of: [id(2)], ["total": 10]))
                transaction.insert(record(id(n + 10), Link(from: id(n), to: id(10)), of: [id(3)]))
            }
        }
        spinRunLoop(until: {
            h.wait(200)
            return h.shows(id(10), "unpaid") == "0" && !h.formulas.isBusy
        }, timeout: 10)
        expectRight(h)
        expectEqual(mirror.missed(h), [])
    },
    test("a loop that is made and opened in one step was never there, and one that undo brings back is") {
        let h = try shop(), mirror = Mirror(h)
        h.settleFormulas()
        mirror.forget()
        h.editor.undoHistory.group("Try") {
            h.give("{\"Two\"}.total", in: "total", of: id(20))
            h.type(nil, in: "total", of: id(21))
            h.give("{\"One\"}.total", in: "total", of: id(21))
            h.type(nil, in: "total", of: id(20))
            h.give(nil, in: "total", of: id(20))
            h.type(32, in: "total", of: id(20))
        }
        h.settleFormulas()
        expect(!mirror.told.contains { $0.slots[id(20)]?.contains("total") == true && mirror.answers[id(20)]?["total"]?.problem != nil })
        expectEqual(h.shows(id(21), "total"), "32")
        expectRight(h, "opened")
        h.type(nil, in: "total", of: id(20))
        h.give("{\"Two\"}.total", in: "total", of: id(20))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(21), "total")?.problem?.kind, .loop)
        h.editor.undo()
        h.settleFormulas()
        expectEqual(h.shows(id(21), "total"), "–", "of one with nothing typed")
        h.editor.redo()
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(20), "total")?.problem?.kind, .loop)
        expectRight(h, "brought back")
        expectEqual(mirror.missed(h), [])
    },
    test("two editors of one file each have the answers of their own, whatever is under way in the other") {
        let one = try shop(), other = try EditorHarness(plugins: goods(), file: one.editor.file)
        one.settleFormulas()
        one.sendAway { one.type(100, in: "total", of: id(20)) }
        other.sendAway { other.editor.transact { $0.delete(inFile: [id(31)]) } }
        one.settleFormulas()
        other.settleFormulas()
        expectEqual(one.shows(id(10), "averageOrder"), "82")
        expectEqual(other.shows(id(10), "averageOrder"), "32")
        expectRight(one)
        expectRight(other)
    },
    test("a formula as deep as may be, and one at the end of a long line of others, are worked out off the main actor") {
        let h = try shop(), deep = String(repeating: "abs(", count: FormulaTree.maxDepth - 3) + "sum(orders.total)" + String(repeating: ")", count: FormulaTree.maxDepth - 3)
        let line = 2_000
        h.editor.transact { transaction in
            for n in 0 ..< line { transaction.insert(record(id(1_000 + n), Chore(unit), "Step \(n)")) }
        }
        h.settleFormulas()
        h.sendAway {
            h.give(deep, in: "deep", of: id(10))
            h.editor.transact { transaction in
                for n in 0 ..< line {
                    let text = n == 0 ? "{\"Acme\"}.deep" : "{#\(id(1_000 + n - 1).rawValue.uuidString)}.far + 1"
                    transaction.update(inFile: id(1_000 + n)) { $0[FormulasProperty.self] = ShapeFormulas(["far": KeptFormula(FormulaText(text))]) }
                }
            }
        }
        h.settleFormulas()
        expectEqual(h.shows(id(10), "deep"), "96")
        expectEqual(h.formulas.answer(of: id(1_000 + line - 1), "far")?.value, .number(Double(96 + line - 1)))
    },
])
