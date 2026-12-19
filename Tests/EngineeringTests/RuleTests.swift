import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Connections
import Engineering
import Find
import Geometry
import LineRows
import Selection
import TestKit
import Titles

// A table's rules as rows of it: under its columns, below a thin line, in the types' grey code; typed among the columns as SQL
// writes them, and followed as the columns they name are renamed, taken out and moved. The grammar they're read and written in is
// RuleGrammarTests'.

/// How a rule's words go over onto more lines, as a table draws them.
@MainActor private let wrapping = LineWrapping(font: KitStyle.typeFont, pitch: 18, indent: 16, sides: KitStyle.nameInset + KitStyle.trailingInset, widest: 460)

extension KitBench {
    /// A table titled `name` with columns and rules, a line each, in a step of its own.
    @discardableResult
    func table(_ name: String, _ lines: [String], rules: [String], at origin: CGPoint = CGPoint(x: 100, y: 100)) -> ShapeID {
        let id = h.add(DatabaseTable(frame: CGRect(origin: origin, size: CGSize(width: 300, height: 100)), columns: lines.compactMap { ColumnGrammar.read($0) },
                                     rules: rules.map { TableRule(text: $0) }), titled: name)
        editor.undoHistory.seal()
        return id
    }

    func rules(_ id: ShapeID) -> [String] { editor.document[id]?.typed(as: DatabaseTable.self)?.props.rules.map(\.text) ?? [] }
    func width(_ id: ShapeID) -> CGFloat { editor.document[id]?.box?.width ?? 0 }

    /// The caret on the row that is column `name`, or the rule that says `name`, its line's words selected.
    func go(to name: String, of id: ShapeID) {
        guard let part = editor.registry.parts(of: editor.document[id]!)?.first(where: { $0.name == name })?.id else { return expect(false, "no row \(name)") }
        view?.go(to: .row(part))
        window.settle()
        field.setSelectedRange(NSRange(location: 0, length: (field.string as NSString).length))
    }

    func ids(_ names: [String], of id: ShapeID) -> [PartID] {
        let parts = editor.registry.parts(of: editor.document[id]!) ?? []
        return names.compactMap { name in parts.first { $0.name == name }?.id }
    }
}

private func grey(_ p: [Int]) -> Bool { abs(p[0] - p[2]) < 12 && p[0] > 70 && p[0] < 200 }

@MainActor let ruleTests = Suite("A table's rules", [
    test("at rest they're under the columns, 8 further down, each a part named by what it says and no end of a connection; VoiceOver counts both; no gap where there is one sort alone") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int", "total int"], rules: ["unique (job_id, number)", "check (total >= 0)"])
        let record = try require(b.editor.document[jobs])
        let frames = try require(b.editor.shapeContext.geometry(of: jobs)?.parts)
        expectEqual(frames.map { $0.rect.minY - 100 }, [8, 32, 56, 88, 112])
        expectEqual(frames.map(\.isConnectable), [true, true, true, false, false])
        expectEqual(try laidOut(b.editor, jobs).height, 148, "8, three rows, 8, two rows, 12")
        let parts = try require(b.editor.registry.parts(of: record))
        expectEqual(parts.map { "\($0.kindWord) \($0.name)" },
                    ["Column job_id", "Column number", "Column total", "Rule unique (job_id, number)", "Rule check (total >= 0)"])
        expectEqual(parts.map(\.isConnectable), [true, true, true, false, false])
        expectEqual(b.editor.accessibleDescription(of: jobs)?.value, "3 columns, 2 rules")
        let one = b.table("one", ["a int"], rules: ["check (a > 0)"])
        expectEqual(b.editor.accessibleDescription(of: one)?.value, "1 column, 1 rule")
        let alone = b.table("alone", [], rules: ["check (a > 0)"])
        expectEqual(try laidOut(b.editor, alone).height, 44)
        expectEqual(b.editor.shapeContext.geometry(of: alone)?.parts.first?.rect.minY, 108)
    },
    test("made from properties, a rule that says what its columns say themselves is their mark, each names its columns as they're written, and the height is both blocks'") {
        let b = try KitBench()
        let rules = ["unique (email)", "check (EMAIL <> '')", "primary key (tenant, id)", "unique (tenant, missing)"].map { TableRule(text: $0) }
        let made = try b.editor.registry.shape(DatabaseTable.kind, properties: [
            "frame": [[0, 0], [260, 1]], "columns": try JSONValue(encoding: ColumnGrammar.read(lines: "id uuid pk\ntenant uuid null\nemail text\nlegacy int pk")),
            "rules": try JSONValue(encoding: rules),
        ])
        let table = try require(made.typed(as: DatabaseTable.self)?.props)
        expectEqual(table.columns.map(ColumnGrammar.print), ["id uuid pk", "tenant uuid pk", "email text unique", "legacy int"], "the key is the columns the rule names, none null")
        expectEqual(table.rules.map(\.text), ["check (email <> '')", "unique (tenant, missing)"])
        expectEqual(table.rules.map(\.id), [rules[1].id, rules[3].id])
        expectEqual(table.frame.height, 172, "8, four rows, 8, two rows, 12")
    },
    test("drawn in the types' grey from the names' inset, a thin line between them and the columns, cut short where the table ends, light and dark") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int", "total int"],
                           rules: ["unique (job_id, number)", "check (total >= 0 and number > 0 and total < 1000000)"])
        b.table("plain", ["job_id uuid", "number int", "total int"], at: CGPoint(x: 100, y: 300))
        for dark in [false, true] {
            let drawn = render(b.editor, dark: dark)
            // Rows at 108, 132 and 156; the gap from 180 to 188, the line at 184; rules at 188 and 212.
            expect(some(drawn, in: CGRect(x: 135, y: 192, width: 100, height: 16), grey), "the rule's text, dark \(dark)")
            expect(!some(drawn, in: CGRect(x: 110, y: 190, width: 20, height: 46), grey), "no mark in the gutter")
            expect(some(drawn, in: CGRect(x: 360, y: 216, width: 25, height: 16), grey), "the long one reaches the trailing inset")
            expect(!some(drawn, in: CGRect(x: 387, y: 190, width: 12, height: 46)) { $0[0] < 220 }, "and ends there")
            expectColor(pixel(drawn, at: CGPoint(x: 250, y: 184)), [207, 207, 207], "the line", within: 4)
            expectColor(pixel(drawn, at: CGPoint(x: 250, y: 182)), paper, "over it")
            expectColor(pixel(drawn, at: CGPoint(x: 107, y: 184)), paper, "it starts 14 in")
            expectColor(pixel(drawn, at: CGPoint(x: 250, y: 384)), paper, "none on a table with no rules")
        }
        b.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expect(b.editor.drawsSkeleton(of: jobs))
        for dark in [false, true] {
            let far = render(b.editor, size: CGSize(width: 200, height: 200), dark: dark)
            expect(some(far, in: CGRect(x: 41, y: 58, width: 30, height: 4)) { $0[0] < 200 }, "zoomed out, a bar where the rule is, dark \(dark)")
            expect(!some(far, in: CGRect(x: 33, y: 58, width: 6, height: 4)) { $0[0] < 200 }, "from the names' inset")
        }
    },
    test("typed under the last column a rule goes under the others, written one way, the next line under the last column again: Add Rule; one that says a column's unique or the key is their mark, no row") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["id uuid pk", "job_id uuid", "number int", "email text"])
        let before = b.editor.document[jobs]
        b.begin(jobs)
        b.type("CONSTRAINT positive CHECK (NUMBER > 0)")
        b.press(.return)
        expectEqual(b.rules(jobs), ["check (number > 0)"])
        expectEqual(b.undoName, "Add Rule")
        expectEqual(b.view?.stops.firstIndex(of: .waiting), 5, "the name, four columns, the waiting line")
        b.type("unique (job_id, number")
        b.press(.return)
        expectEqual(b.rules(jobs), ["check (number > 0)", "unique (job_id, number)"], "last, its bracket closed")
        b.type("unique (email)")
        b.press(.return)
        expectEqual(b.rules(jobs).count, 2)
        expectEqual(b.lines(jobs).last, "email text unique")
        expectEqual(b.undoName, "Add Rule")
        expectEqual(b.field.string, "")
        b.type("primary key (job_id, number)")
        b.press(.return)
        expectEqual(b.lines(jobs), ["id uuid", "job_id uuid pk", "number int pk", "email text unique"], "those and no others")
        b.type("state text")
        b.press(.return)
        expectEqual(b.lines(jobs).last, "state text")
        expectEqual(b.rules(jobs), ["check (number > 0)", "unique (job_id, number)"])
        expectEqual(b.undoName, "Add Column")
        b.press(.escape)
        for _ in 0..<5 { b.editor.undo() }
        expectEqual(b.editor.document[jobs], before, "a step each")
    },
    test("a column renamed on its line is renamed in its rules, one deleted takes those that name it: a step each, one Undo bringing back both; a rule's own line changes it") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int", "total int"], rules: ["unique (job_id, number)", "check (total >= 0)"])
        let before = b.editor.document[jobs]
        b.begin(jobs)
        b.go(to: "number", of: jobs)
        b.type("seq int")
        b.press(.down)
        expectEqual(b.rules(jobs), ["unique (job_id, seq)", "check (total >= 0)"])
        expectEqual(b.undoName, "Rename Column")
        b.go(to: "seq", of: jobs)
        b.press(Chord(Key.delete, .command))
        b.press(.delete)
        expectEqual(b.lines(jobs), ["job_id uuid", "total int"])
        expectEqual(b.rules(jobs), ["check (total >= 0)"])
        expectEqual(b.undoName, "Delete Column and 1 Rule")
        expectEqual(b.editor.announcements.last, "Delete Column and 1 Rule")
        b.go(to: "check (total >= 0)", of: jobs)
        b.type("check (total > 0)")
        b.press(.escape)
        expectEqual(b.rules(jobs), ["check (total > 0)"])
        expectEqual(b.undoName, "Change Rule")
        b.editor.undo()
        b.editor.undo()
        expectEqual(b.rules(jobs), ["unique (job_id, seq)", "check (total >= 0)"])
        b.editor.undo()
        expectEqual(b.editor.document[jobs], before)
    },
    test("rows selected on the canvas: a column deleted takes its rules, both selected are rows, a rule's ⌫, ⌥↑ and ⌥↓ its own steps") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int", "total int"], rules: ["unique (job_id, number)", "check (total >= 0)", "check (number > 0)"])
        b.editor.selectItems(b.ids(["number"], of: jobs).map(AnyHashable.init), of: jobs)
        b.press(.delete)
        expectEqual(b.rules(jobs), ["check (total >= 0)"])
        expectEqual(b.undoName, "Delete Column and 2 Rules")
        b.editor.undo()
        b.editor.selectItems(b.ids(["total", "check (number > 0)"], of: jobs).map(AnyHashable.init), of: jobs)
        b.press(.delete)
        expectEqual(b.rules(jobs), ["unique (job_id, number)"])
        expectEqual(b.undoName, "Delete Rows and 1 Rule", "the one that named total went along")
        b.editor.undo()
        b.editor.selectItems(b.ids(["check (number > 0)"], of: jobs).map(AnyHashable.init), of: jobs)
        b.press(Chord(Key.up, .option))
        expectEqual(b.rules(jobs), ["unique (job_id, number)", "check (number > 0)", "check (total >= 0)"])
        expectEqual(b.undoName, "Move Rule")
        b.press(.delete)
        expectEqual(b.undoName, "Delete Rule")
        expectEqual(b.rules(jobs), ["unique (job_id, number)", "check (total >= 0)"])
    },
    test("in a rule's brackets the table's columns are offered, those a unique names already left out; none after `unique ` alone; -> stays as typed") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int", "\"order date\" date", "meta jsonb"])
        b.begin(jobs)
        b.type("unique ")
        expectEqual(b.field.listedOffers, [], "a rule begun, no column called unique with a type to choose")
        b.type("(")
        expectEqual(b.field.listedOffers, ["job_id", "number", "order date", "meta"])
        b.type("jo")
        b.press(.tab)
        expectEqual(b.field.string, "unique (job_id")
        b.type(", ")
        expectEqual(b.field.listedOffers, ["number", "order date", "meta"])
        b.type("ord")
        b.press(.tab)
        expectEqual(b.field.string, "unique (job_id, \"order date\"", "in quotes, as the rule needs it")
        b.press(.return)
        expectEqual(b.rules(jobs), ["unique (job_id, \"order date\")"])
        b.type("check (num")
        expectEqual(b.field.listedOffers.first, "number")
        b.press(.tab)
        b.type(" > 0 and meta->'a' is not null)")
        b.press(.return)
        expectEqual(b.rules(jobs).last, "check (number > 0 and meta->'a' is not null)")
        b.type("exclude u")
        expectEqual(b.field.listedOffers, [], "using, not uuid")
        b.press(Chord(Key.delete, .command))
        b.type("state t")
        expect(b.field.listedOffers.contains("text"), "a column's line offers types as before")
    },
    test("a line typed over as the other sort: a column's written as a rule is a rule under the keys it had no more, a rule's written as a column a column") {
        let b = try KitBench(straps: true)
        let customers = b.table("customers", ["id uuid pk"], at: CGPoint(x: 600, y: 100))
        let jobs = b.table("jobs", ["id uuid pk", "customer_id uuid", "number int"], rules: ["unique (customer_id, number)", "check (number > 0)"])
        var strap = ShapeRecord(Strap(from: PartAddress(jobs, part: b.ids(["customer_id"], of: jobs)[0]), to: PartAddress(customers, part: b.ids(["id"], of: customers)[0])))
        strap[ChannelProperty.self] = ForeignKey.id
        b.editor.transact("Add Arrow") { $0.insert(strap) }
        let before = b.editor.document
        let row = b.ids(["customer_id"], of: jobs)[0]
        b.begin(jobs)
        b.go(to: "customer_id", of: jobs)
        b.type("unique (customer_id, id)")
        b.press(.up)
        expectEqual(b.lines(jobs), ["id uuid pk", "number int"])
        expectEqual(b.rules(jobs), ["check (number > 0)", "unique (customer_id, id)"], "what was typed stays, the rule that named the column went with it")
        expectEqual(b.ids(["unique (customer_id, id)"], of: jobs), [row], "the row it was")
        expectEqual(b.editor.document[strap.id], nil, "its key went with the column")
        expect(b.undoName?.hasPrefix("Add Rule, 1 Rule and 1 ") ?? false, b.undoName ?? "none")
        b.editor.undo()
        expectEqual(b.editor.document[jobs], before[jobs])
        expectEqual(b.editor.document[strap.id], before[strap.id])
        b.begin(jobs)
        b.go(to: "check (number > 0)", of: jobs)
        b.type("state text")
        b.press(.return)
        expectEqual(b.lines(jobs), ["id uuid pk", "customer_id uuid", "number int", "state text"])
        expectEqual(b.rules(jobs), ["unique (customer_id, number)"])
        expectEqual(b.undoName, "Add Column")
    },
    test("a rule widens the table to read whole, up to 460, in its step; past that its words go over onto more lines, each 18 under the last, in the line it's typed on as at rest") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int"])
        b.begin(jobs)
        b.type("check (number > 0 and number < 1000000)")
        b.press(.return)
        let whole = b.width(jobs)
        expect(whole > 300 && whole < 400, "39 characters of 7.8 and the insets: \(whole)")
        expectEqual(try laidOut(b.editor, jobs).height, KitStyle.height(rows: 4) + 8, "two columns, the waiting line and the rule, a line each")
        let long = "check (" + (1...12).map { "number <> \($0)" }.joined(separator: " and ") + ")"
        b.type(long)
        let lines = wrapping.lines(of: long, in: 460)
        expect(lines.count > 3, "\(lines.count) lines")
        let over = CGFloat(lines.count - 1) * 18
        expectEqual(b.field.linesShown, lines.count, "the field breaks it where it's drawn broken")
        expectEqual(try laidOut(b.editor, jobs).size, CGSize(width: 460, height: KitStyle.height(rows: 4) + 8 + over), "as it's typed, the waiting line as tall as its words")
        b.press(.return)
        expectEqual(b.width(jobs), 460)
        expectEqual(try laidOut(b.editor, jobs).height, KitStyle.height(rows: 5) + 8 + over, "the rule as tall, and the next waiting line")
        b.press(.escape)
        let resting = try laidOut(b.editor, jobs)
        expectEqual(resting.size, CGSize(width: 460, height: KitStyle.height(rows: 4) + 8 + over))
        let parts = try require(b.editor.shapeContext.geometry(of: jobs)).parts.shownFrames.map(\.rect)
        expectEqual(parts.map(\.height), [24, 24, 24, 24 + over])
        expectEqual(parts.map(\.minY), [8, 32, 64, 88].map { resting.minY + $0 })
        // The caret onto it and off it: nothing moves, and no step.
        let steps = b.undoName
        b.begin(jobs)
        b.go(to: long, of: jobs)
        expectEqual(try laidOut(b.editor, jobs), resting, "as at rest")
        expectEqual(b.field.linesShown, lines.count)
        b.press(.escape)
        expectEqual(b.undoName, steps)
    },
    test("the field breaks a rule where it's drawn broken, at any width: plain words, quoted ones with spaces, hyphens and other scripts in them, one longer than a line") {
        let b = try KitBench()
        let rules = ["check (status in ('pending', 'paid', 'shipped', 'refunded', 'partially-refunded', 'written off'))",
                     "check (region in ('Île-de-France', 'São Paulo', '東京都', '大阪府', 'Österreich', 'Ελλάδα', 'the rest of the world'))",
                     "check (code ~ '^[A-Z]{3}-[0-9]{4}/[a-z]+(_[a-z0-9]+)*@[a-z0-9.-]+\\.example\\.com$' and length(code) < 200)",
                     "check (url like 'https://example.com/a/very/long/path/that/never/ends/and/has/no/space/in/it/whatsoever%')",
                     "check (a + b - c * d / e >= 0 and a <> b and (c is null or d is not null))"]
        for width in [260, 300, 337, 400, 460, 520] as [CGFloat] {
            for rule in rules {
                let jobs = b.table("jobs", ["status text"], rules: [rule])
                b.editor.transact { $0.update(jobs, as: DatabaseTable.self) { $0.props.frame.size.width = width } }
                let resting = try laidOut(b.editor, jobs)
                b.begin(jobs)
                b.go(to: rule, of: jobs)
                let lines = wrapping.lines(of: rule, in: width)
                expectEqual(b.field.linesShown, lines.count, "\(width): \(rule)")
                expectEqual(b.field.lineStarts, lines.map(\.lowerBound), "\(width): \(rule)")
                expectEqual(try laidOut(b.editor, jobs), resting, "\(width): nothing moves as the caret comes")
                b.press(.escape)
                b.editor.transact { $0.delete([jobs]) }
            }
        }
    },
    test("in a rule gone over, ↑ and ↓ go through its lines before they leave it, and come onto the nearest; ⇧↓ still selects rows") {
        let b = try KitBench()
        let rule = "check (status in ('pending', 'paid', 'shipped', 'refunded', 'partially_refunded', 'written_off', 'void'))"
        let jobs = b.table("jobs", ["status text"], rules: ["unique (status, id)", rule, "check (length(status) > 0)"])
        b.editor.transact { $0.update(jobs, as: DatabaseTable.self) { $0.props.frame.size.width = 460 } }
        let starts = wrapping.lines(of: rule, in: 460).map(\.lowerBound)
        expectEqual(starts.count, 3)
        /// The line of the rule the caret is on; nil on another row.
        @MainActor func line() -> Int? { b.field.string == rule ? starts.lastIndex { $0 <= b.field.selectedRange().location } : nil }
        b.begin(jobs)
        b.go(to: "unique (status, id)", of: jobs)
        b.field.setSelectedRange(NSRange(location: 4, length: 0))
        var at: [Int?] = []
        for _ in 0..<4 {
            b.press(.down)
            at.append(line())
        }
        expectEqual(at, [0, 1, 2, nil], "down through it")
        expectEqual(b.field.string, "check (length(status) > 0)")
        at = []
        for _ in 0..<4 {
            b.press(.up)
            at.append(line())
        }
        expectEqual(at, [2, 1, 0, nil], "and back up")
        expectEqual(b.field.string, "unique (status, id)")
        b.press(.down)
        expectEqual(b.field.selectedRange().location, 19, "across from the end of the one above")
        // A press in its second line puts the caret there.
        let row = try require(b.editor.shapeContext.geometry(of: jobs)?.parts.shownFrames.dropFirst(2).first?.rect)
        b.field.placeSelection(at: CGPoint(x: 60, y: b.field.middle(ofLine: 1)))
        expectEqual(line(), 1)
        expectEqual(row.height, 24 + 2 * 18)
        // ⌘⌫ from its end clears the row, whatever lines it's on, and ⌫ deletes it, as on any row.
        b.field.setSelectedRange(NSRange(location: (rule as NSString).length, length: 0))
        b.press(Chord(Key.delete, .command))
        expectEqual(b.field.string, "")
        b.press(.delete)
        expectEqual(b.rules(jobs), ["unique (status, id)", "check (length(status) > 0)"])
        b.editor.undo()
        b.begin(jobs)
        b.go(to: "unique (status, id)", of: jobs)
        b.press(.down)
        b.press(Chord(Key.down, .shift))
        b.press(Chord(Key.down, .shift))
        expectEqual(b.editor.announcements.last, "2 rules selected", "⇧↓ takes rows, whatever line of one the caret is on")
        b.press(.escape)
    },
    test("a wrapped rule drawn and typed in the same places, light and dark: its second line further in, under the first") {
        let b = try KitBench()
        let rule = "check (status in ('pending', 'paid', 'shipped', 'refunded', 'written_off'))"
        let jobs = b.table("jobs", ["status text"], rules: [rule])
        b.editor.transact { $0.update(jobs, as: DatabaseTable.self) { $0.props.frame.size.width = 460 } }
        let row = try require(b.editor.shapeContext.geometry(of: jobs)?.parts.last?.rect)
        expectEqual(row.height, 42)
        for dark in [false, true] {
            let drawn = render(b.editor, dark: dark)
            expect(some(drawn, in: CGRect(x: row.minX + 35, y: row.minY + 4, width: 16, height: 16), grey), "the first line from the names' inset, dark \(dark)")
            expect(!some(drawn, in: CGRect(x: row.minX + 30, y: row.minY + 23, width: 18, height: 17), grey), "the second further in")
            expect(some(drawn, in: CGRect(x: row.minX + 51, y: row.minY + 23, width: 16, height: 17), grey), "and there")
        }
        /// Each row of pixels' ink, left of the caret: the same at rest and typed in where nothing moved.
        @MainActor func ink() throws -> [Int] {
            let words = CGRect(x: row.minX + 35, y: row.minY, width: 200, height: row.height)
            let rep = try require(b.canvas.bitmapImageRepForCachingDisplay(in: words))
            b.canvas.cacheDisplay(in: words, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / words.height
            return (0..<rep.pixelsHigh).map { y in
                (0..<rep.pixelsWide).reduce(0) { $0 + max(0, 200 - pixel(rep, at: CGPoint(x: CGFloat($1) / scale, y: CGFloat(y) / scale))[0]) }
            }
        }
        @MainActor func middles(_ ink: [Int]) -> [CGFloat] {
            [0..<ink.count * 22 / 42, (ink.count * 22 / 42)..<ink.count].map { part in
                let weight = part.reduce(0) { $0 + ink[$1] }
                return CGFloat(part.reduce(0) { $0 + ink[$1] * $1 }) / CGFloat(max(1, weight)) * 42 / CGFloat(ink.count)
            }
        }
        let resting = middles(try ink())
        b.begin(jobs)
        b.go(to: rule, of: jobs)
        b.field.setSelectedRange(NSRange(location: (rule as NSString).length, length: 0))
        b.window.settle()
        let typed = middles(try ink())
        expect(zip(resting, typed).allSatisfy { abs($0 - $1) < 0.15 }, "at rest \(resting), typed \(typed)")
        b.press(.escape)
    },
    test("a rule dragged among rules gone over drops where its line shows: under the second line of one, never through it") {
        let b = try KitBench()
        let long = "check (status in ('pending', 'paid', 'shipped', 'refunded', 'written_off'))"
        let jobs = b.table("jobs", ["status text"], rules: ["unique (status, id)", long, "check (length(status) > 0)"])
        b.editor.transact { $0.update(jobs, as: DatabaseTable.self) { $0.props.frame.size.width = 460 } }
        b.editor.selectedShapeIDs = [jobs]
        let over = b.rect(ofRow: 2, in: jobs), last = b.rect(ofRow: 3, in: jobs)
        expectEqual(over.height, 42)
        expectEqual(last.minY, over.maxY)
        b.click(at: b.middle(ofRow: 1, in: jobs))
        // In the second line of the long one, past its middle: the gap under it.
        b.drag(from: b.middle(ofRow: 1, in: jobs), to: CGPoint(x: over.midX, y: over.maxY - 6))
        b.h.release()
        expectEqual(b.rules(jobs), [long, "unique (status, id)", "check (length(status) > 0)"])
        expectEqual(b.rect(ofRow: 1, in: jobs).height, 42, "the long one, first now")
        expectEqual(b.undoName, "Move Rule")
    },
    test("a rule gone over, shown in a folded table for Find, has the +N line under all of it, where a hidden row stands and a click opens it; Find marks its words on the line they're on") {
        let h = try EditorHarness(plugins: kitPlugins(find: true))
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(EngineeringKit.self, on: true)
        let rule = TableRule(text: "check (status in ('pending', 'paid', 'shipped', 'refunded', 'written_off'))")
        let jobs = h.add(DatabaseTable(frame: CGRect(x: 100, y: 100, width: 460, height: 100), columns: ["id uuid pk", "status text"].compactMap { ColumnGrammar.read($0) }, rules: [rule]), titled: "jobs")
        let find = try require(h.editor.find)
        find.open()
        find.query = "written_off"
        var turns = 0
        while find.isIndexing, turns < 10_000 {
            h.wait(0)
            turns += 1
        }
        _ = try awaitResult { await find.settled() }
        let row = try require(h.editor.shapeContext.geometry(of: jobs)?.parts.last?.rect)
        let rects = find.rects(of: try require(find.currentHit).hit, in: jobs)
        expectEqual(rects.count, 1)
        expect(rects.allSatisfy { $0.midY == row.minY + 30 && $0.minX > row.minX + 50 }, "on its second line: \(rects) in \(row)")
        h.editor.selectedShapeIDs = [jobs]
        expect(h.editor.perform(.foldRows))
        let parts = try require(h.editor.shapeContext.geometry(of: jobs)?.parts)
        let shown = try require(parts.frame(rule.id)), hidden = try require(parts.first { !$0.isShown })
        expectEqual(shown.rect.height, 42, "peeking, as tall as its words")
        expectEqual(hidden.rect.minY, shown.rect.maxY, "what's hidden stands under it")
        expectEqual(h.editor.shapeParts(of: jobs).first { $0.title.contains("more") }?.rect, hidden.rect, "where the +N line is opened")
        expectEqual(try laidOut(h.editor, jobs).maxY, hidden.rect.maxY + 12)
        find.close()
    },
    test("a rule's words sit in its line where they're drawn at rest: nothing moves as the caret comes onto it") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int"], rules: ["unique (job_id, number)"])
        let row = try require(b.editor.shapeContext.geometry(of: jobs)?.parts.last?.rect)
        // The words' first half, clear of the caret at the end; the rows of pixels they ink.
        let words = CGRect(x: row.minX + 35, y: row.minY, width: 80, height: row.height)
        /// How far down the row the words' ink is, on average, in points: the same to a tenth of one where they haven't moved.
        @MainActor func middle(of words: CGRect) throws -> CGFloat {
            let rep = try require(b.canvas.bitmapImageRepForCachingDisplay(in: words))
            b.canvas.cacheDisplay(in: words, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / words.height
            var weight = 0, sum = 0
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide {
                    let ink = max(0, 200 - pixel(rep, at: CGPoint(x: CGFloat(x) / scale, y: CGFloat(y) / scale))[0])
                    weight += ink
                    sum += ink * y
                }
            }
            guard weight > 0 else { return .nan }
            return CGFloat(sum) / CGFloat(weight) / scale
        }
        let resting = try middle(of: words)
        b.begin(jobs)
        b.go(to: "unique (job_id, number)", of: jobs)
        b.field.setSelectedRange(NSRange(location: (b.field.string as NSString).length, length: 0))
        b.window.settle()
        let typed = try middle(of: words)
        expect(abs(typed - resting) < 0.1, "at rest \(resting), typed \(typed)")
    },
    test("columns moved out bring the rules that are theirs alone, and one of a column that stays goes; one the other table says already isn't said twice; rules alone make no table") {
        let b = try KitBench()
        let customers = b.table("customers", ["id uuid pk", "street text", "city text", "zip text"], rules: ["unique (street, city)", "check (city <> zip)", "check (zip <> '')"])
        let before = b.editor.document[customers]
        let rule = b.ids(["unique (street, city)"], of: customers)
        let made = try require(b.editor.moveRows(b.ids(["street", "city"], of: customers), of: customers, to: .beside([customers])))
        b.window.settle()
        expectEqual(b.lines(made), ["id uuid pk", "street text", "city text"])
        expectEqual(b.rules(made), ["unique (street, city)"])
        expectEqual(b.ids(["unique (street, city)"], of: made), rule, "the rule that was there")
        expectEqual(b.rules(customers), ["check (zip <> '')"])
        expectEqual(b.undoName, "Move Columns to New Table")
        b.editor.endEditing()
        b.editor.undo()
        expectEqual(b.editor.document[customers], before)
        let orders = b.table("orders", ["id uuid pk"], rules: ["UNIQUE (street, city)"], at: CGPoint(x: 600, y: 100))
        expectEqual(b.editor.moveRows(b.ids(["street", "city"], of: customers), of: customers, to: .into(orders, before: nil)), orders)
        expectEqual(b.lines(orders), ["id uuid pk", "street text", "city text"])
        expectEqual(b.rules(orders), ["UNIQUE (street, city)"], "said already")
        b.editor.undo()
        expectEqual(b.editor.moveRows(rule, of: customers, to: .beside([customers])), nil, "no table of rules")
        expectEqual(b.editor.document[customers], before)
        expectEqual(b.editor.moveRows(rule, of: customers, to: .into(orders, before: nil)), orders)
        expectEqual(b.rules(orders), ["UNIQUE (street, city)", "unique (street, city)"], "moved by itself, it goes")
        expectEqual(b.undoName, "Move Rule")
    },
    test("lines pasted into a table: a rule among them goes under the columns, one written over several lines is one; Paste Rows") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["id uuid pk"])
        b.begin(jobs)
        b.field.paste(text: "job_id uuid\nnumber int\nUNIQUE (job_id, number),\nCHECK (\n  number > 0\n  AND number < 100\n)\nstate text")
        expectEqual(b.lines(jobs), ["id uuid pk", "job_id uuid", "number int", "state text"])
        expectEqual(b.rules(jobs), ["unique (job_id, number)", "check (number > 0 and number < 100)"])
        expectEqual(b.undoName, "Paste Rows")
        // One it says already isn't said twice, and one whose bracket nothing closes takes no line after it.
        b.field.paste(text: "a int\nunique (job_id, number)\nunique (a, b\nb int")
        expectEqual(b.lines(jobs), ["id uuid pk", "job_id uuid", "number int", "state text", "a int", "b int"])
        expectEqual(b.rules(jobs), ["unique (job_id, number)", "check (number > 0 and number < 100)", "unique (a, b)"])
        b.editor.undo()
        b.editor.undo()
        expectEqual(b.lines(jobs), ["id uuid pk"])
        expectEqual(b.rules(jobs), [])
    },
    test("a rule of a column that isn't there yet is the column's mark once it is, and the step says only the column") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["id uuid pk"])
        b.editor.transact { $0.update(jobs, as: DatabaseTable.self) { $0.props.rules = [TableRule(text: "unique (code)")] } }
        b.begin(jobs)
        b.type("code text")
        b.press(.return)
        expectEqual(b.lines(jobs), ["id uuid pk", "code text unique"])
        expectEqual(b.rules(jobs), [])
        expectEqual(b.undoName, "Add Column")
    },
    test("folded to its keys, a table's rules are behind +N with the rest; Find finds one by its words, shown in its place while Find is open, marked where it's drawn") {
        let h = try EditorHarness(plugins: kitPlugins(find: true))
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(EngineeringKit.self, on: true)
        let rules = [TableRule(text: "unique (job_id, number)"), TableRule(text: "check (number > 0)")]
        let jobs = h.add(DatabaseTable(frame: CGRect(x: 100, y: 100, width: 300, height: 100), columns: ["id uuid pk", "job_id uuid", "number int"].compactMap { ColumnGrammar.read($0) },
                                       rules: rules), titled: "jobs")
        h.editor.selectedShapeIDs = [jobs]
        expect(h.editor.perform(.foldRows))
        expectEqual(h.editor.announcements.last, "jobs folded, 1 of 5 rows shown")
        expectEqual(try shown(h.editor, jobs)?.lines, [.row(0), .more(4)])
        expectEqual(try laidOut(h.editor, jobs).height, KitStyle.height(rows: 2), "no gap where no rule shows")
        let find = try require(h.editor.find)
        find.open()
        find.query = "check"
        var turns = 0
        while find.isIndexing, turns < 10_000 {
            h.wait(0)
            turns += 1
        }
        _ = try awaitResult { await find.settled() }
        expectEqual(find.fieldsHit(of: jobs), [rules[1].id.description])
        expectEqual(try shown(h.editor, jobs)?.lines, [.row(0), .row(4), .more(3)])
        let frame = try laidOut(h.editor, jobs)
        expectEqual(frame.height, KitStyle.height(rows: 3) + 8)
        let rects = find.rects(of: try require(find.currentHit).hit, in: jobs)
        expectEqual(rects.map(\.minX), [frame.minX + KitStyle.nameInset])
        let line = CGRect(x: frame.minX, y: frame.minY + 40, width: frame.width, height: 24)
        expect(rects.allSatisfy(line.contains), "on its line, past the gap: \(rects) in \(line)")
        find.close()
        expect(h.editor.perform(.unfoldRows))
        expectEqual(h.editor.announcements.last, "jobs unfolded, 5 rows shown")
    },
    test("a table's line reads back as it prints, a rule's and a column's: the column corpus, and rules typed every way") {
        let b = try KitBench()
        let context = LineContext(editor: b.editor, shape: b.table("orders", ["id uuid pk"]))
        let rules = ["UNIQUE(a,b)", "unique nulls not distinct (a, b)", "check ((total >= 0))", "constraint c check (a -> 'b' = 'x  y')", "exclude using gist (room with =, during with &&) where (not cancelled)",
                     "unique (\"order date\", b) where deleted_at is null", "check (a in ('x', 'y')", "primary key (a, b),"]
        let lost = EngineeringLines.table.losses(in: columnCorpus + rules, unread: { $0.column?.column.unread.split(separator: " ").map(String.init) ?? [] }, in: context)
        expect(lost.isEmpty, "lost: \(lost)")
        expectEqual(EngineeringLines.table.spoken(.rule(TableRule(text: "unique (a, b)")), in: context), "unique (a, b)")
    },
])
