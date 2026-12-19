import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import Types

// What the list by a formula being written offers: whole formulas in words with their answers, the names that go on from what is typed
// with what they come to, what mends a slip, where shapes stand where a number goes, where several stand where one goes, words of a
// query in braces and the titles in its quotes, and functions. Each row is spoken with its answer.

@MainActor let suggestingNamesTests = Suite("Suggesting: what the list offers", [
    test("with nothing written a note's list is whole formulas in words, each with its answer, then its names with what each comes to") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.land()
        expectEqual(rig.rows, ["how many point here | 4", "average incoming cost | 773.33", "largest incoming cost | 1480", "cost | 2320",
                               "incoming | Flights, Hotel, three nights…", "outgoing | Each of us"],
                    "what points at it, as the mockup offers it, then the names there are, six rows at most")
        expectEqual(rig.lit, nil, "none lit until a key lights one")
        expect(rig.editor.inPlaceWriting?.listed.count == 6)
    },
    test("a type's new field lists them under the name of the shape they are tried on, and a name typed finds the ones that would be called so") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.land()
        expectEqual(rig.rows, ["Sprint 12", "how many are inside | 3", "average points inside | 4.67", "capacity minus points | 8", "largest points inside | 6"],
                    "what it holds first, then what is left of its limit, as the mockup has it")
        rig.write("left")
        expectEqual(rig.rows, ["Sprint 12", "capacity minus points | 8"], "named left")
        rig.press(.escape)
        rig.press(.escape)
        expect(!rig.isOpen)
    },
    test("words typed find the formula that says them, by what a person calls it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        for (words, found) in [("the biggest cost", "largest incoming cost | 1480"), ("mean cost", "average incoming cost | 773.33"), ("how many", "how many point here | 4")] {
            rig.write(words)
            expectEqual(rig.rows.first, found, words)
            rig.clear()
        }
    },
    test("names go on from what is typed, with what each comes to, and one that is written whole is not offered again") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("sum(inc")
        expectEqual(rig.rows, ["incoming | Flights, Hotel, three nights…"])
        rig.write("oming.")
        expectEqual(rig.rows, ["cost | 1480, 420…"], "after a dot, the values of what is read")
        rig.write("cost")
        expectEqual(rig.rows, [], "what is written whole")
    },
    test("a name can be of several words, and the most of them that begin one are what is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let plan = rig.slab("Plan", values: ["average cost": 7, "total cost": 5])
        expect(rig.open(FormulaCell(plan, "", .new), typed: "="))
        rig.write("2 * total co")
        expectEqual(rig.rows, ["total cost | 5"], "both words of the name")
        rig.write("st")
        expectEqual(rig.rows, [], "written whole")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a name mistyped, or with its words the other way round, is found after those that begin so, and takes the place of all that was typed; one written whole has nothing near it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let plan = rig.slab("Plan", values: ["average cost": 7, "total cost": 5])
        expect(rig.open(FormulaCell(plan, "", .new), typed: "="))
        for typed in ["totl", "toatl", "cost total", "totl cots", "ttlcost"] {
            rig.write("2 * " + typed)
            expectEqual(rig.rows.first, "total cost | 5", typed)
            rig.clear()
        }
        rig.write("2 * cos")
        expect(rig.rows.contains("total cost | 5") && rig.rows.contains("average cost | 7"), "found by a later word: \(rig.rows)")
        rig.clear()
        rig.write("2 * total cos")
        expectEqual(rig.rows, ["total cost | 5"], "words that begin a name are that name's, and the last of them alone finds no other")
        rig.clear()
        rig.write("2 * to")
        expect(!rig.rows.contains { $0.hasPrefix("average cost") }, "two letters find only what begins so: \(rig.rows)")
        rig.clear()
        rig.write("2 * total cost")
        expectEqual(rig.rows, [], "written whole")
        rig.clear()
        rig.write("2 * cost total")
        expectEqual(rig.lit, nil, "none is lit until a key lights one, so Return keeps what is typed")
        rig.press(.down)
        rig.press(.tab)
        expectEqual(rig.text, "2 * total cost")
        rig.clear()
        rig.write("avreage")
        expect(rig.rows.contains { $0.hasPrefix("avg | ") || $0.hasPrefix("average cost") }, "\(rig.rows)")
        rig.clear()
        rig.write("cuont")
        expect(rig.rows.contains { $0.hasPrefix("count | ") }, "a function: \(rig.rows)")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a title mistyped is found, of a shape and of a type, and so is a value said by one; words that fit no formula as typed find one they are near, which Return doesn't take") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("count({\"Flihgts")
        expectEqual(rig.rows, ["Flights"], "a shape by its title")
        rig.press(.down)
        rig.press(.tab)
        expectEqual(rig.text, "count({\"Flights\"")
        rig.clear()
        rig.write("1 + flihgts")
        expect(rig.rows.contains("Flights cost | 1480"), "\(rig.rows)")
        expect(!rig.rows.contains { $0.hasPrefix("Each of us") })
        rig.clear()
        rig.write("the bigest cost")
        expectEqual(rig.rows.first, "largest incoming cost | 1480")
        rig.press(.escape)
        rig.press(.escape)
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.write("count({:is-a(\"Sprnit")
        expectEqual(rig.rows, ["Sprint"], "a type")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a name being typed comes before a formula whose words are only near what is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let flights = rig.slab("Flights", at: CGPoint(x: 60, y: 60), values: ["cost": 1480]), food = rig.slab("Food", at: CGPoint(x: 60, y: 230), values: ["cost": 420])
        let trip = rig.slab("Trip", at: CGPoint(x: 420, y: 300), values: ["summary": 4, "address": 5])
        rig.wire(flights, trip)
        rig.wire(food, trip)
        rig.settle()
        expect(rig.open(FormulaCell(trip, "", .new), typed: "="))
        for (typed, name) in [("summ", "summary | 4"), ("summa", "summary | 4"), ("addr", "address | 5")] {
            rig.write(typed)
            expectEqual(rig.rows.first, name, typed)
            expect(rig.rows.dropFirst().contains { $0.hasPrefix("sum of incoming cost") }, "the formula is after it: \(rig.rows)")
            rig.clear()
        }
        rig.write("sum")
        expectEqual(rig.rows.first, "sum of incoming cost | 1900", "one the words fit is first, as ever")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a row found near what is typed stays lit as the rest of the file changes") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let other = rig.slab("Notes", at: CGPoint(x: 780, y: 60))
        expect(rig.open(FormulaCell(other, "", .new), typed: "="))
        rig.write("1 + flihgts")
        expectEqual(rig.rows, ["Flights cost | 1480"])
        rig.press(.down)
        expectEqual(rig.lit, 0)
        rig.editor.transact("Other") { $0.update(trip.food) { $0[FieldValuesProperty.self] = FieldValues(["cost": 421]) } }
        rig.land()
        expectEqual(rig.lit, 0, "the titles are read again, and the row is what it was until then")
        rig.press(.return)
        expectEqual(rig.text, "1 + {\"Flights\"}.cost")
        rig.editor.transact("Other") { $0.delete([trip.flights]) }
        rig.land()
        rig.clear()
        rig.write("1 + flihgts")
        expectEqual(rig.rows, [], "and what is gone is gone")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("after and, or and not a name is typed as at the start, and today and the functions are offered once a letter is typed") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("cost > 5 and not inc")
        expectEqual(rig.rows, ["incoming | Flights, Hotel, three nights…"])
        rig.clear()
        rig.write("t")
        expect(rig.rows.contains("today | Dec 12"), "\(rig.rows)")
        rig.clear()
        rig.write("su")
        expect(rig.rows.contains { $0.hasPrefix("sum | ") }, "\(rig.rows)")
    },
    test("one shape's value, by the title of the shape and then its name: what points at it first, and none that it points at") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("fl")
        expect(rig.rows.contains("Flights cost | 1480"), "\(rig.rows)")
        expect(!rig.rows.contains { $0.hasPrefix("Each of us") }, "Each of us waits for Total")
        let pick = try require(rig.rows.firstIndex(of: "Flights cost | 1480"))
        for _ in 0...pick { rig.press(.down) }
        rig.press(.tab)
        expectEqual(rig.text, "{\"Flights\"}.cost")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("in a test in brackets the names are those of what is tested, with what each is") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.write("count(inside[")
        expect(rig.rows.contains("points | Number"), "\(rig.rows)")
        expect(rig.rows.contains("due | Text"), "\(rig.rows)")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("in braces the words of the query language, and the titles of types and of shapes after a quote") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.write("count({:is")
        expect(rig.rows.contains(":is-a(\" | of a type"), "the start of a query of a type's shapes stands for the bare word: \(rig.rows)")
        expect(!rig.rows.contains { $0.hasPrefix(":is-a | ") }, "\(rig.rows)")
        rig.write("-a(\"")
        expectEqual(rig.rows, ["Bug", "Sprint", "Task"], "the types")
        rig.write("S")
        expectEqual(rig.rows, ["Sprint"])
        rig.press(.down)
        rig.press(.tab)
        expectEqual(rig.text, "count({:is-a(\"Sprint\")")
        rig.write("}[")
        rig.clear()
        rig.write(" * {\"Cra")
        expectEqual(rig.rows, ["Crash on save"], "a shape by its title")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a slip the caret is past is said with what was meant: the shapes' own names, and the file's where the type's don't say") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.write(" + sum(inside.pionts) * 2")
        expect(rig.rows.count == 1 && rig.rows[0].hasSuffix("points"), "\(rig.rows)")
        rig.press(.down)
        rig.press(.return)
        expect(rig.text.hasSuffix("sum(inside.points) * 2"), rig.text)
        rig.press(.escape)
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.each, "cost"), part: .formula))
        rig.write(" + cosst * 2")
        expectEqual(rig.rows, ["Nothing is called “cosst”. | cost"], "a value one note alone has: the list knows the file's names")
        rig.press(.down)
        rig.press(.return)
        expect(rig.text.hasSuffix("+ cost * 2"), rig.text)
        rig.write(" + cosst * 2")
        expectEqual(rig.rows.count, 1)
        rig.press(.escape)
        expectEqual(rig.rows, [], "Escape shuts the list of a slip")
        expect(rig.isOpen)
        rig.press(.escape)
        expect(!rig.isOpen, "and a second the field")
    },
    test("shapes where a number goes: the values they hold, each with what the formula comes to so") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.write("sum(inside)")
        rig.press(.return)
        expectEqual(rig.rows, ["“inside” is shapes, not numbers.", "inside.points | 14", "inside.severity | 3"])
        rig.press(.down)
        rig.press(.tab)
        expectEqual(rig.text, "sum(inside.points)")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("shapes where a value goes: of a query too, of a day as of a number, and a name that can't be said bare in quotes after the dot") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "points", .formula)))
        rig.clear()
        rig.write("max({:is-a(\"Bug\")}) + 1")
        expectEqual(rig.rows, ["“{:is-a(\"Bug\")}” is shapes, not numbers.", "{:is-a(\"Bug\")}.severity | 4", "{:is-a(\"Bug\")}.points | 7"], "and no capacity, which no bug has")
        rig.press(.escape)
        rig.press(.escape)
        let flight = rig.slab("Flight", at: CGPoint(x: 60, y: 700), values: ["2026 cost": 1480, "leaves": "2026-12-09", "paid by": "Ann"]), total = rig.slab("Total", at: CGPoint(x: 420, y: 700))
        rig.wire(flight, total)
        rig.settle()
        expect(rig.open(FormulaCell(total, "", .new), typed: "="))
        rig.write("month(incoming) + 1")
        expectEqual(rig.rows, ["“incoming” is shapes, not dates.", "incoming.leaves | 13"])
        rig.clear()
        rig.write("sum(incoming) + 1")
        expectEqual(rig.rows, ["“incoming” is shapes, not numbers.", "incoming.'2026 cost' | 1481"])
        rig.press(.down)
        rig.press(.return)
        expectEqual(rig.text, "sum(incoming.'2026 cost') + 1")
        // A choice is mended between its quotes, and a name after a dot is one that goes there.
        rig.clear()
        rig.write("sum(incoming.'2026 cots') + 1")
        expectEqual(rig.rows, ["None of them has a “2026 cots”. | '2026 cost'"])
        rig.press(.down)
        rig.press(.return)
        expectEqual(rig.text, "sum(incoming.'2026 cost') + 1")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("what titles a type's notes is offered their typed fields alone: none worked out, no row, nothing inside, no day, no formula in words") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.bug, "", .new), typed: "title = "))
        rig.land()
        expectEqual(rig.rows, ["severity | 3"], "not points, which a formula gives")
        rig.write("'Severity ' & se")
        expectEqual(rig.rows, ["severity | 3"])
        rig.press(.down)
        rig.press(.tab)
        expectEqual(rig.text, "'Severity ' & severity")
        for word in ["to", "ins", "poi", "inc"] {
            rig.write(" & \(word)")
            expect(rig.rows.allSatisfy { !$0.hasPrefix("today") && !$0.hasPrefix("inside") && !$0.hasPrefix("points") && !$0.hasPrefix("incoming") }, "\(word): \(rig.rows)")
        }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("what another program's function does is said in words, and no name of the board is offered for it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        for (typed, rows) in [
            ("sumif(incoming.cost) + 1", ["There is no “sumif”; put the test in brackets: sum(orders[paid].total)."]),
            ("average(incoming.cost) + 1", ["There is no “average”. | avg"]), ("len(incoming) + 1", ["There is no “len”."]),
        ] {
            rig.write(typed)
            expectEqual(rig.rows, rows)
            rig.clear()
        }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("several where one goes: what makes one of them, each with its answer") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        rig.write("incoming.cost")
        expectEqual(rig.rows, ["sum of incoming.cost | 2320", "average incoming cost | 773.33", "largest incoming cost | 1480", "how many point here | 4"])
        rig.press(.down)
        rig.press(.down)
        rig.press(.return)
        expectEqual(rig.text, "avg(incoming.cost)")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("with the caret at every place of a text with braces, quotes, brackets and names in other scripts, a list is made and holds six rows at most") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        _ = rig.slab("Étage", at: CGPoint(x: 60, y: 760), values: ["prix été": 4, "💰 合計": 9, "total and tax": 7])
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        for text in [
            "{\"A \\\"b\\\" {x}\"}.cost + 'q}' & {:is-a(\"Flights\")}[cost > 2].cost + max(incoming.cost) and not",
            "sum(incoming.'prix été') + {\"Étage\"}.💰 + ( [ ) ] } ' \" {",
            "if(cost < today and not cost, 'red') & '{' & \"}\" & incoming[cost > {\"Food\"}.cost].co",
        ] {
            rig.clear()
            rig.type(text)
            rig.land()
            let count = text.count
            for caret in 0...count {
                let units = String(text.prefix(caret)).utf16.count
                rig.field?.setSelectedRange(NSRange(location: units, length: 0))
                rig.land()
                expect(rig.rows.count <= 7, "at \(caret) of \(text): \(rig.rows)")
            }
        }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a name in another script, with a symbol, or one of the language's words is gone on from whole") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let place = rig.slab("Étage", at: CGPoint(x: 60, y: 760), values: ["prix été": 4, "💰 合計": 9, "total and tax": 7, "today": 1])
        _ = rig.wire(place, trip.total)
        rig.settle()
        expect(rig.open(FormulaCell(trip.total, "", .new), typed: "="))
        for (typed, row) in [("sum(incoming.prix é", "prix été | 4"), ("sum(incoming.tot", "total and tax | 7")] {
            rig.write(typed)
            expectEqual(rig.rows, [row], typed)
            rig.press(.down)
            rig.press(.return)
            rig.land()
            expect(rig.text.hasPrefix("sum(incoming."), rig.text)
            rig.clear()
        }
        rig.press(.escape)
        rig.press(.escape)
    },
    test("the shape the field is for is deleted while its list is up: the field goes and nothing waits for it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.insurance, "", .new), typed: "="))
        rig.write("sum(out")
        expect(!rig.rows.isEmpty, "a list is up")
        rig.editor.transact("Delete") { $0.delete([trip.insurance]) }
        rig.land()
        expect(!rig.isOpen, "the field is gone with its shape")
        expect(rig.editor.inPlaceWriting?.isWorking != true)
    },
])
