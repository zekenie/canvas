import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import TestKit

// A property with many slots on a shape, each of which may hold several values.

@MainActor let slotTests = Suite("Many slots", [
    test("a property with many slots takes a formula in each, and none by its name alone") {
        let h = try shop()
        h.give("sort(me.orders.total)", in: "$pick:a", of: id(10))
        h.give("count(orders)", in: "$pick:b", of: id(10))
        for slot in ["$pick", "$pick:", "$color:a"] { h.give("'red'", in: slot, of: id(10)) }
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "$pick:a")?.value, .list([.number(32), .number(64)]))
        expectEqual(h.formulas.answer(of: id(10), "$pick:b")?.value, .number(2))
        for slot in ["$pick", "$pick:", "$color:a"] { expectEqual(h.formulas.answer(of: id(10), slot), nil, slot) }
        expectEqual(h.formulas.sources(of: id(10))["$pick:a"], .own)
        expectRight(h)
    },

    test("several values are a list, one is itself and none is an empty list, and shapes stay shapes") {
        let h = try shop()
        h.give("orders", in: "$pick:all", of: id(10))
        h.give("orders", in: "$pick:one", of: id(11))
        h.give("orders[total > 1000]", in: "$pick:none", of: id(10))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "$pick:all")?.value, .list([.shape(id(20)), .shape(id(21))]))
        expectEqual(h.formulas.answer(of: id(11), "$pick:one")?.value, .shape(id(22)))
        expectEqual(h.formulas.answer(of: id(10), "$pick:none")?.value, .list([]))
        h.type(2000, in: "total", of: id(21))
        h.settleFormulas()
        expectEqual(h.formulas.answer(of: id(10), "$pick:none")?.value, .shape(id(21)))
        expectRight(h)
    },

    test("a working of such a slot comes to the list too, and a value's slot still takes one") {
        let h = try shop()
        h.settleFormulas()
        @MainActor func worked(_ slot: String) throws -> FormulaAnswer.Outcome? {
            let formula = FormulaText("orders.total", order: .labelsFirst)
            return try awaitResult(timeout: 20) { await h.formulas.working(formula, filling: slot, on: id(10))?.outcome }
        }
        expectEqual(try worked("$pick:new"), .value(.list([.number(32), .number(64)])))
        guard case .problem(let problem)? = try worked("averageOrder") else { return expect(false, "two totals where one value fits") }
        expectEqual(problem.short, "2 values")
    },

    test("the property a slot fills says what it is called") {
        let h = try shop()
        let kind = try require(h.editor.shape(inFile: id(10))).kind
        expectEqual(h.formulas.target("$pick:a", of: kind)?.caption(of: "$pick:a"), "picked")
        expectEqual(h.formulas.target("$color", of: kind)?.caption(of: "$color"), "color")
        for slot in ["$pick", "averageOrder"] { expect(h.formulas.target(slot, of: kind) == nil, slot) }
    },
])
