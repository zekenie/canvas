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
    test("a rule widens the table to read whole, up to 460, in its step; past that it's cut short until the caret is in it") {
        let b = try KitBench()
        let jobs = b.table("jobs", ["job_id uuid", "number int"])
        b.begin(jobs)
        b.type("check (number > 0 and number < 1000000)")
        b.press(.return)
        let whole = b.width(jobs)
        expect(whole > 300 && whole < 400, "39 characters of 7.8 and the insets: \(whole)")
        let long = (1...12).map { "number <> \($0)" }.joined(separator: " and ")
        b.type("check (\(long))")
        expect(try laidOut(b.editor, jobs).width > 1000, "as wide as the line while it's typed")
        b.press(.return)
        expectEqual(b.width(jobs), 460)
        expectEqual(try laidOut(b.editor, jobs).width, 460)
        b.press(.down, times: 2)
        expect(try laidOut(b.editor, jobs).width > 1000, "the caret in it")
        b.press(.escape)
        expectEqual(try laidOut(b.editor, jobs).width, 460)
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
