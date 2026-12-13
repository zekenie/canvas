import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import TestKit

// What an answer came from, as strengths: the pure walk over the engine's workings of one formula for one shape, the values, shapes and
// arrows it lights and how strongly, with nothing of the editor in it.

/// The walk's strengths for one formula, worked out for a shape: the first level only.
@MainActor private func lit(_ stage: Stage, _ shape: Int, _ slot: String, _ formula: String? = nil, only: Range<Int>? = nil) throws -> FormulaReach {
    let index = stage.index, editor = stage.editor
    let text = try formula.map { FormulaText($0) } ?? require(index.formula(of: id(shape), slot), "no formula for \(slot)")
    let walk = ReachWalk(slot: { shape, name, order in
        guard let record = editor.shape(inFile: shape) else { return nil }
        return ReachNames.slot(of: name, in: index.key(of: record).flatMap { index.names(for: $0) }, typedKeys: index.typedKeys(of: record) + Array(index.sources(of: shape).keys), order: order)
    }, givesFormula: { shape, slot in index.sources(of: shape)[slot] != nil })
    return try awaitResult {
        let evaluation = try require(await index.working(text, filling: slot, on: id(shape)))
        let working = try require(evaluation.working, "no working")
        let tree = try require(try? FormulaTree(reading: text.text))
        var reach = FormulaReach()
        _ = walk.add(ReachWalk.Level(shape: id(shape), slot: slot, tree: tree, order: text.order, working: working), only: only, to: &reach)
        return reach
    }
}

private func cells(_ reach: FormulaReach, _ part: FormulaMark.Part) -> Set<String> {
    Set(reach.cells.filter { $0.value.part == part }.map { "\(two($0.key.shape)).\($0.key.slot)" })
}

private func arrows(_ reach: FormulaReach, leftOut: Bool = false) -> Set<String> {
    two(reach.arrows.filter { $0.value.isLeftOut == leftOut }.keys)
}

/// What a reach lights, a line for each shape, arrow and value, as `litTable` has them.
private func lines(_ reach: FormulaReach) -> Set<String> {
    func said(_ strength: CGFloat) -> String { String(format: "%g", (Double(strength) * 1e4).rounded() / 1e4) }
    let parts: [FormulaMark.Part: String] = [.answer: "answer", .read: "read", .left: "left", .trouble: "trouble"]
    return Set(reach.shapes.map { "\(two($0.key)) \(said($0.value.strength))\($0.value.isLeftOut ? " out" : "")\($0.value.isApart ? " apart" : "")" }
        + reach.arrows.map { "→\(two($0.key)) \(said($0.value.strength))\($0.value.isLeftOut ? " out" : "")" }
        + reach.cells.map { "\(two($0.key.shape)).\($0.key.slot) \(parts[$0.value.part] ?? "") \(said($0.value.strength))" })
}

@MainActor let reachTests = Suite("What an answer lights", [
    test("a path that goes on from a call lights the values at its end, and not the titles of the shapes the call was given") {
        var records = steps()
        let index = try require(records.firstIndex { $0.id == id(13) })
        records[index][FormulasProperty.self] = ShapeFormulas(["x": KeptFormula(FormulaText("max(sort(after, days).ends, 0)"))])
        let stage = try Stage(records, reducesMotion: true)
        stage.light.focused = FormulaCell(id(13), "x")
        try stage.settle()
        let found = lines(try require(stage.faces.reach))
        expect(found.isSuperset(of: ["11 1", "11.ends read 1", "12 0.3", "12.ends read 0.3", "13.x answer 1", "→32 1", "→33 0.3"]), "\(found.sorted())")
        expect(!found.contains { $0.contains("$title") })
    },
    test("every formula of the boards lights what the table says: each shape, arrow and value at its strength, whole and a name at a time") {
        let boards = ["orders": customers(), "plan": steps(), "trip": trip(), "sprint": sprint()]
        for (name, records) in boards {
            for lit in litTable where lit.board == name {
                var records = records
                if let formula = lit.formula {
                    let index = try require(records.firstIndex { $0.id == id(lit.shape) })
                    var own = records[index][FormulasProperty.self]?.bySlot ?? [:]
                    own[lit.slot] = KeptFormula(FormulaText(formula))
                    records[index][FormulasProperty.self] = ShapeFormulas(own)
                }
                let stage = try Stage(records, reducesMotion: true, holding: name == "sprint" ? Stage.sprints : [:])
                stage.light.focused = FormulaCell(id(lit.shape), lit.slot)
                try stage.settle()
                if let only = lit.only {
                    let names = try require(stage.faces.pillInfo).names
                    let place = try require(names.firstIndex(of: only), "\(only) is none of \(names) in \(lit.formula ?? lit.slot)")
                    for _ in 0...place { expect(stage.light.step(by: 1)); try stage.settle() }
                }
                let found = lines(try require(stage.faces.reach))
                expectEqual(found.subtracting(lit.lines).sorted(), [], "lit and not in the table: \(name) \(lit.shape).\(lit.slot) \(lit.formula ?? "") \(lit.only.map { "\($0)" } ?? "")")
                expectEqual(lit.lines.subtracting(found).sorted(), [], "in the table and not lit: \(name) \(lit.shape).\(lit.slot) \(lit.formula ?? "") \(lit.only.map { "\($0)" } ?? "")")
            }
        }
    },
    test("an average reads the totals it was worked out from, over the arrows that led to them") {
        let stage = try Stage(customers())
        let reach = try lit(stage, 11, "averageOrder")
        expectEqual(cells(reach, .read), ["21.total", "22.total"])
        expectEqual(arrows(reach), ["30", "31"])
        expectEqual(cells(reach, .answer), ["11.averageOrder"])
        expectEqual(reach.readCount, 2)
    },
    test("a value lights where the formula reads it: one called as a word of the language, and one called what another is kept under") {
        var thing = type(1, "Thing", 40, 40, 250, 150, tint: 0x2F6FD9, [])
        thing[Recipes.self] = Recipe(fields: [
            Recipe.Field(key: "title", label: "title", kind: "text"), Recipe.Field(key: "points", label: "size"), Recipe.Field(key: "size", label: "points"),
            Recipe.Field(key: "heading", label: "heading", formula: "title & '!'", kind: "text"), Recipe.Field(key: "double", label: "double", formula: "points * 2"),
        ], tint: 0x2F6FD9)
        let stage = try Stage([thing, card(11, "One", 400, 40, 250, 150, of: [1], ["title": "inner", "points": 3, "size": 5])])
        expectEqual(stage.index.answer(of: id(11), "heading")?.value, .text("inner!"))
        expectEqual(cells(try lit(stage, 11, "heading"), .read), ["11.title"])
        expectEqual(stage.index.answer(of: id(11), "double")?.value, .number(6), "kept as the key is")
        expectEqual(cells(try lit(stage, 11, "double"), .read), ["11.points"], "whatever words it is shown in: \(stage.index.formula(of: id(11), "double")?.text ?? "none")")
    },
    test("a test leaves one out, and says which value did it, with the two it kept read") {
        let stage = try Stage(customers())
        let reach = try lit(stage, 12, "averageOrder", "sum(orders[not paid].total)")
        expectEqual(arrows(reach, leftOut: true), ["32"], "the arrow of the paid order, thin")
        expectEqual(cells(reach, .left), ["23.paid"])
        expectEqual(cells(reach, .read), ["24.total", "25.total"])
        expectEqual(reach.shapes[id(23)]?.isLeftOut, true)
        expectEqual(reach.shapes[id(23)]?.isApart, false, "an arrow led there")
    },
    test("the largest stays in full and the others it was weighed against step back") {
        let stage = try Stage(customers())
        let reach = try lit(stage, 12, "averageOrder", "max(orders.total)")
        expectEqual([23, 24, 25].map { reach.shapes[id($0)]?.strength }, [1, 0.3, 0.3])
        expectEqual([23, 24, 25].map { reach.cells[FormulaCell(id($0), "total")]?.strength }, [1, 0.3, 0.3])
        let first = try lit(stage, 12, "averageOrder", "first(orders.total)")
        expectEqual([23, 24, 25].map { first.shapes[id($0)]?.strength }, [1, 0.3, 0.3], "the first of the list gave it")
        let low = try lit(stage, 12, "averageOrder", "min(orders.total, 65)")
        expectEqual([23, 24, 25].map { low.shapes[id($0)]?.strength }, [0.3, 0.3, 1], "the smallest is 60, which stands under the constant")
    },
    test("where an argument that is worked out gave the answer, nothing that was read did; where it can't be known, what another beats is out all the same") {
        let stage = try Stage(customers())
        @MainActor func strengths(_ formula: String) throws -> [CGFloat?] {
            let reach = try lit(stage, 12, "averageOrder", formula)
            return [23, 24, 25].map { reach.shapes[id($0)]?.strength }
        }
        expectEqual(try strengths("max(orders.total, 100 * 2)"), [0.3, 0.3, 0.3])
        expectEqual(try strengths("max(orders.total, 10 * 2)"), [1, 0.3, 0.3])
        expectEqual(try strengths("max(orders.total, 100 * 2) / 2"), [1, 0.3, 0.3])
    },
    test("what one part turned away and another read is lit as read, and asked of the part, it shows what it left out") {
        let stage = try Stage(customers())
        let formula = "sum(orders[paid].total) / sum(orders.total)"
        let whole = try lit(stage, 12, "averageOrder", formula)
        expectEqual(arrows(whole, leftOut: true), [], "read anywhere wins")
        let first = try lit(stage, 12, "averageOrder", formula, only: 4..<22)
        expectEqual(arrows(first, leftOut: true), ["33", "34"], "the first part left the two unpaid ones out")
        let second = try lit(stage, 12, "averageOrder", formula, only: 26..<42)
        expectEqual(arrows(second, leftOut: true), [])
        expectEqual(first.shapes[id(24)]?.strength, 0.62 * 1, "turned away: faint")
        expectEqual(second.shapes[id(23)]?.strength, 1)
        expect((first.shapes[id(23)]?.strength ?? 0) > 0.3 - 1e-9, "what the other part read stays lit, at a third")
    },
    test("a count reads the shapes, and says their titles and not their values") {
        let stage = try Stage(customers())
        let reach = try lit(stage, 11, "averageOrder", "count(orders)")
        expectEqual(cells(reach, .read), ["21.$title", "22.$title"])
    },
    test("a note with nothing to give adds nothing, and its arrow says so") {
        let stage = try Stage(trip())
        let reach = try lit(stage, 15, "cost")
        expectEqual(arrows(reach, leftOut: true), ["33"])
        expectEqual(arrows(reach), ["30", "31", "32"])
        expectEqual(cells(reach, .read), ["11.cost", "12.cost", "13.cost"])
        expectEqual(reach.shapes[id(14)]?.isLeftOut, true)
    },
    test("what the largest of a list gave is the longest road, and the others are a third") {
        let stage = try Stage(steps())
        let reach = try lit(stage, 13, "ends")
        expectEqual([11, 12].map { reach.shapes[id($0)]?.strength }, [1, 0.3], "Build is where Test's 10 came from; Copy was weighed against it")
        expectEqual(arrows(reach), ["32", "33"])
    },
    test("its own value is lit where it stands, and what a sort goes by is not lit") {
        let stage = try Stage(steps())
        expectEqual(cells(try lit(stage, 14, "ends"), .read), ["13.ends", "14.days"])
        expectEqual(cells(try lit(stage, 14, "ends", "sum(sort(after, days).ends)"), .read), ["13.ends"], "not Test's days")
    },
])
