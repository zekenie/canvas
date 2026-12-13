import Canvas
import CanvasRPC
import CanvasTesting
import Formulas
import Foundation
import TestKit

@MainActor let dayTests = Suite("Days", [
    test("a day is its number from 1 January 1970, both ways, across leap years and before 1970") {
        expect(FormulaDay(year: 1970, month: 1, day: 1).number == 0)
        expect(FormulaDay(year: 2026, month: 12, day: 12).number == 20_799)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try require(TimeZone(identifier: "UTC"))
        // Foundation's calendar is the Julian one before October 1582.
        for number in stride(from: -141_000, through: 200_000, by: 97) {
            let day = FormulaDay(number: number)
            let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(number) * 86_400))
            expect(day.parts == (try require(parts.year), try require(parts.month), try require(parts.day)), "day \(number)")
            let (year, month, date) = day.parts
            expect(FormulaDay(year: year, month: month, day: date) == day, "back to \(number)")
        }
        for number in stride(from: -800_000, through: -141_000, by: 1009) {
            let (year, month, date) = FormulaDay(number: number).parts
            expect(FormulaDay(year: year, month: month, day: date).number == number, "back to \(number)")
        }
    },
    test("text is a day only as 2026-12-31 writes one, and only one the calendar has") {
        expect(FormulaDay(iso: "2026-12-31")?.iso == "2026-12-31")
        expect(FormulaDay(iso: "2024-02-29") != nil)
        for text in ["2026-02-29", "2026-13-01", "2026-00-10", "2026-01-00", "2026-1-01", "26-01-01", "2026-12-31T00:00", "2026/12/31", "+026-12-31", ""] {
            expect(FormulaDay(iso: text) == nil, "\"\(text)\" read as a day")
        }
    },
    test("a date with a time is the day it is written as, whatever its zone; words that begin with one are words") {
        for text in ["2026-12-31T00:00:00Z", "2026-12-31T00:00:00.000Z", "2026-12-31t23:59:00z", "2026-12-31T23:30:00-08:00", "2026-12-31T01:30+02:00", "2026-12-31"] {
            expectEqual(FormulaDay(typed: text)?.iso, "2026-12-31", text)
            expectEqual(FormulaValue(.string(text)), .day(FormulaDay(year: 2026, month: 12, day: 31)), text)
        }
        for text in ["2026-02-29T00:00:00Z", "2026-12-31T", "2026-12-31Tea at 4", "2026-12-31T09:30 lunch", "2026-12-31 09:30:00", "2026-12-31Tuesday:10", "T"] {
            expect(FormulaDay(typed: text) == nil, "\"\(text)\" read as a day")
            expectEqual(FormulaValue(.string(text)), .text(text))
        }
    },
    test("a month and a day past their end count on") {
        expect(FormulaDay(year: 2026, month: 13, day: 1).iso == "2027-01-01")
        expect(FormulaDay(year: 2026, month: 0, day: 1).iso == "2025-12-01")
        expect(FormulaDay(year: 2026, month: 3, day: 0).iso == "2026-02-28")
        expect(FormulaDay(year: 2026, month: -12, day: 31).iso == "2024-12-31")
    },
])

@MainActor let valueTests = Suite("Values", [
    test("a typed value is what it says, and words that read as a day are that day") {
        expect(FormulaValue(.number(48.5)) == .number(48.5))
        expect(FormulaValue(.string("2026-12-31")) == .day(FormulaDay(year: 2026, month: 12, day: 31)))
        expect(FormulaValue(.string("TBD")) == .text("TBD"))
        expect(FormulaValue(.null).isBlank)
        expect(FormulaValue(.array([.number(1), .bool(true)])) == .list([.number(1), .yes(true)]))
        expect(FormulaValue(.object(["city": .string("Oslo")])) == .group(["city": .text("Oslo")]))
    },
    test("an answer as JSON reads back as it was") {
        let values: [FormulaValue] = [.blank, .number(0.1 + 0.2), .text("in a loop"), .yes(false), .day(FormulaDay(number: 20_000)), .list([.number(1)]), .group(["a": .blank])]
        for value in values { expect(FormulaValue(value.json) == value, "\(value)") }
    },
    test("a name is said bare, run together where a word of it means something else, and in quotes after a dot where it starts with a digit or is such a word") {
        for (name, first, later) in [("average order", "average order", "average order"), ("Цена", "Цена", "Цена"), ("total and tax", "totalAndTax", "totalAndTax"),
                                     ("cost/day", "costDay", "costDay"), ("2026 budget", "me.'2026 budget'", "'2026 budget'"), ("today", "me.'today'", "'today'")] {
            expect(FormulaText.saying(name) == first, "\(name): \(FormulaText.saying(name))")
            expect(FormulaText.saying(name, afterDot: true) == later, "\(name) after a dot: \(FormulaText.saying(name, afterDot: true))")
        }
    },
    test("a key is called by its words, in lower case, whatever parts them: a row and a formula call it the same") {
        for (key, words) in [("averageOrder", "average order"), ("unit_price", "unit price"), ("ship-to", "ship to"), ("postalURL", "postal url"), ("HTTPServer", "http server"),
                             ("address2Line", "address2 line"), ("Cost", "cost"), ("ID", "id"), ("_total", "total"), ("x", "x"), ("Цена", "цена"), ("_-_", "_-_"), ("", "")] {
            expect(FormulaText.words(ofKey: key) == words, "\(key): \(FormulaText.words(ofKey: key))")
        }
    },
    test("a choice of many is said by its first thirty and how many more there are") {
        let words = FormulaKind.choice((1...32).map { .number(Double($0)) }).words
        expect(words == "choice of " + (1...30).map(String.init).joined(separator: ", ") + " and 2 more", words ?? "none")
        expect(FormulaKind.choice([.text("East"), .text("West")]).words == "choice of East, West")
    },
    test("a problem is one line: its message, with what was meant asked after it") {
        expect(FormulaProblem(.slip, short: "doesn’t read", message: "Nothing is called “ordrs”.", hint: "orders").line == "Nothing is called “ordrs”; “orders”?")
        expect(FormulaProblem(.unfit, short: "isn’t East or West", message: "Region is East or West.").line == "Region is East or West.")
    },
])

@MainActor let keptTests = Suite("Kept formulas", [
    test("a shape's formulas are written by what they fill, with the shapes they name, and read back") {
        let acme = ShapeID()
        let kept = ShapeFormulas(["cost": KeptFormula(FormulaText("{\"Acme\"}.cost * 2", names: ["\"Acme\"": acme])), "days": KeptFormula(draft: "sum(after.")])
        let json = try JSONValue(encoding: kept)
        expect(json == .object([
            "cost": .object(["formula": .string("{\"Acme\"}.cost * 2"), "names": .object(["\"Acme\"": .string(acme.rawValue.uuidString)])]),
            "days": .object(["draft": .string("sum(after.")]),
        ]))
        expect(try JSONDecoder().decode(ShapeFormulas.self, from: JSONEncoder().encode(kept)) == kept)
    },
    test("an entry with nothing in it is no entry, and what can't be read of one is left out") {
        expect(ShapeFormulas(["cost": KeptFormula(), "": KeptFormula(FormulaText("1"))]).isEmpty)
        let written = #"{"cost": {"formula": "1 + 1", "names": {"\"A\"": "no id"}, "draft": 3}, "size": {}}"#
        expect(try JSONDecoder().decode(ShapeFormulas.self, from: Data(written.utf8)) == ShapeFormulas(["cost": KeptFormula(FormulaText("1 + 1"))]))
    },
    test("a copy's formulas name the copies, and keep the names of what wasn't copied") {
        let (acme, copy, globex) = (ShapeID(), ShapeID(), ShapeID())
        let kept = ShapeFormulas(["cost": KeptFormula(FormulaText("a + b", names: ["a": acme, "b": globex]))])
        let renamed = kept.renamingShapes { $0 == acme ? copy : nil }
        expect(renamed["cost"]?.formula?.names == ["a": copy, "b": globex])
        var named: Set<ShapeID> = []
        renamed.forEachNamedShape { named.insert($0) }
        expect(named == [copy, globex])
    },
])
