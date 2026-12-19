import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
@_spi(Host) import CanvasUI
import Draw
import DrawScript
import Engineering
import Find
import Geometry
import LineRows
import Selection
import TestKit
import TextEditing
import Titles

// A line reads back what it prints, and what's shown at rest agrees with editing: a pasted column of several words (a type,
// a default, a name) edited on its line keeps every word; and the card writes such a type and default whole.

extension KitBench {
    /// The caret on `table`'s column `name`, editing it.
    func go(to table: ShapeID, column name: String) throws {
        if editor.editingShapeID != table { begin(table) }
        view?.go(to: .row(try require(columns(table).first { $0.name == name }?.id, "no column \(name)")))
        window.settle()
    }

    /// A table titled `name` holding `columns` as given, in a step of its own.
    @discardableResult
    func table(_ name: String, columns: [Column], at origin: CGPoint = CGPoint(x: 100, y: 100)) -> ShapeID {
        let id = h.add(DatabaseTable(frame: CGRect(origin: origin, size: CGSize(width: 300, height: 100)), columns: columns), titled: name)
        editor.undoHistory.seal()
        return id
    }
}

@MainActor let wholeLineTests = Suite("A line reads back what it prints; rest agrees with editing", [
    test("a pasted column of several words, renamed on its line, keeps its type and its default: Rename Column") {
        let b = try KitBench()
        let held = [
            Column(name: "created_at", type: "timestamp with time zone", default: "''::character varying"),
            Column(name: "order date", type: "Order Status", nullable: true),
            Column(name: "due", type: "date", default: "now() + interval '1 day'"),
            Column(name: "label", type: "varchar(255) binary"),
        ]
        let items = b.table("Line Items", columns: held)
        try b.go(to: items, column: "created_at")
        expectEqual(b.field.string, "created_at timestamp with time zone default ''::character varying", "printed as SQL writes it")
        b.field.setSelectedRange(NSRange(location: 0, length: 7))
        b.type("made")
        b.press(.down)
        expectEqual(b.undoName, "Rename Column")
        var renamed = held[0]
        renamed.name = "made_at"
        renamed.id = b.columns(items)[0].id
        expectEqual(b.columns(items)[0], renamed, "every word as it was")
        expectEqual(b.field.string, "\"order date\" \"Order Status\" null", "a name and a type of several words quoted")
        b.field.setSelectedRange(NSRange(location: 1, length: 5))
        b.type("placed")
        b.press(.down)
        expectEqual(b.undoName, "Rename Column")
        expectEqual(b.columns(items)[1].name, "placed date")
        expectEqual(b.columns(items)[1].type, "Order Status", "its type as it was")
        expectEqual(b.field.string, "due date default \"now() + interval '1 day'\"")
        b.field.setSelectedRange(NSRange(location: 0, length: 3))
        b.type("due_on")
        b.press(.down)
        expectEqual(b.columns(items)[2].default, "now() + interval '1 day'")
        expectEqual(b.field.string, "label \"varchar(255) binary\"", "a type SQL's words don't explain, quoted")
        b.field.setSelectedRange(NSRange(location: 0, length: 5))
        b.type("tag")
        b.press(.down)
        expectEqual(b.columns(items)[3].type, "varchar(255) binary")
        expectEqual(b.undoName, "Rename Column")
        b.press(.escape)
    },
    test("typed as SQL writes them: timestamp with time zone, double precision, character varying(255)? and a cast default are each one part") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"])
        b.begin(orders)
        for line in ["placed_at timestamp with time zone not null default now()", "ratio double precision",
                     "note character varying(255)? default ''::character varying"] {
            b.type(line)
            b.press(.return)
        }
        b.press(.escape)
        expectEqual(b.columns(orders).dropFirst().map(\.type), ["timestamp with time zone", "double precision", "character varying(255)"])
        expectEqual(b.columns(orders).dropFirst().map(\.unread), ["", "", ""], "no word left over")
        expectEqual(b.columns(orders).last?.nullable, true)
        expectEqual(b.columns(orders).last?.default, "''::character varying")
    },
    test("the card writes a type and a default of several words whole") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk", "state text"])
        let card = try b.openCard(orders, column: "state")
        try require(card.field(of: "type")).selectAll(nil)
        b.type("timestamp with time zone")
        if card.field(of: "type")?.offerList != nil { b.press(.escape) }
        b.press(.down)
        expectEqual(b.columns(orders).last?.type, "timestamp with time zone")
        expectEqual(b.columns(orders).last?.unread, "")
        card.go(to: "default")
        b.type("now() + interval '1 day'")
        b.press(.tab)
        expectEqual(b.columns(orders).last?.default, "now() + interval '1 day'")
        expectEqual(b.columns(orders).last?.type, "timestamp with time zone", "the type kept whole by a default's change")
        b.press(.escape)
    },
    test("an endpoint's path keeps its least room: the body's pill gives way first, then the response, and a short path keeps its own width (G26)") {
        let least: CGFloat = 96, gap: CGFloat = 8, pillGap: CGFloat = 6 // APIStyle's
        let response: CGFloat = 80, body: CGFloat = 90
        @MainActor func shown(path: CGFloat, room: CGFloat, response: CGFloat = response, body: CGFloat = body) -> [Bool] {
            let kept = APIDrawing.shown(path: path, response: response, body: body, room: room)
            return [kept.response, kept.body]
        }
        // The path's room is what's left of `room` past the pills, less the gap, and the pill gap each pill has after it.
        let both = response + body, spare = gap - pillGap
        expectEqual(shown(path: 200, room: both + least + spare), [true, true], "room for everything and the least of the path")
        expectEqual(shown(path: 200, room: both + least + spare - 1), [true, false], "a point short: the body goes")
        expectEqual(shown(path: 200, room: response + least + spare - 1), [false, false], "a point short of the response: the path alone")
        expectEqual(shown(path: 40, room: both + 40 + spare), [true, true], "a path shorter than the least keeps its own width")
        expectEqual(shown(path: 40, room: both + 40 + spare - 1), [true, false])
        expectEqual(shown(path: 200, room: body + least + spare, response: 0), [false, true], "no response: the body alone")
        expectEqual(shown(path: 200, room: 50, response: 0, body: 0), [false, false], "nothing at the right: nothing to show")
        expectEqual(shown(path: 200, room: body + least + spare - 1, response: 0), [false, false], "no response, no room for the body")
    },
    test("a path with no room past a piece is cut in that piece, so it ends in an ellipsis and never reads as a shorter path (G26)") {
        @MainActor func rooms(_ room: CGFloat) -> [CGFloat] { APIDrawing.rooms(of: [100, 30, 40], in: room, ellipsis: 7) }
        expectEqual(rooms(170), [100, 30, 40], "room for all of it")
        expectEqual(rooms(169), [100, 30, 39], "the last piece is cut")
        expectEqual(rooms(137), [100, 30, 7], "its ellipsis alone")
        expectEqual(rooms(136), [100, 29.5], "no room for one: the parameter before is cut")
        expectEqual(rooms(103), [99.5], "and the words before it")
        expectEqual(rooms(60), [60])
        expectEqual(APIDrawing.rooms(of: [100], in: 100, ellipsis: 7), [100], "one that fits needs no room for an ellipsis")
    },
    test("only a line's first → is a key's: its target in the pill, a later → and its target plain; a first that names no table leaves none") {
        let b = try KitBench()
        b.table("customers", ["id uuid pk"])
        b.table("accounts", ["id uuid pk"], at: CGPoint(x: 100, y: 400))
        let orders = b.table("orders", ["id uuid pk"], at: CGPoint(x: 500, y: 100))
        b.begin(orders)
        b.type("ref_id uuid -> customers.id -> accounts.id")
        let text = b.field.string as NSString
        let first = text.range(of: "customers.id"), second = text.range(of: "accounts.id")
        expect(b.field.highlights.contains { $0.range == first }, "the first target in its pill")
        expect(!b.field.highlights.contains { $0.range == second }, "a later one is words")
        b.press(.return)
        b.type("a_id uuid -> nowhere.x -> customers.id")
        let none = (b.field.string as NSString).range(of: "customers.id")
        expect(!b.field.highlights.contains { $0.range == none }, "the first names nothing: the line has no key, and no pill")
        b.press(.escape)
    },
    test("two tables of one name loose on one board are offered once after a key's arrow") {
        let b = try KitBench()
        b.table("users", ["id uuid pk"], at: CGPoint(x: 100, y: 400))
        b.table("users", ["id uuid pk"], at: CGPoint(x: 100, y: 700))
        let orders = b.table("orders", ["id uuid pk"], at: CGPoint(x: 100, y: 100))
        b.begin(orders)
        b.type("owner uuid -> us")
        expectEqual(b.field.listedOffers.filter { $0 == "users.id" }.count, 1)
        b.press(.escape)
    },
    test("a key to a column whose name has a space is printed and read as one word; the row renamed keeps its words and its target's") {
        let b = try KitBench()
        b.table("customers", ["id uuid pk", "\"first name\" text unique"])
        let orders = b.table("orders", ["id uuid pk"], at: CGPoint(x: 500, y: 100))
        b.begin(orders)
        b.type("buyer uuid -> customers.\"first name\" later")
        expectEqual(b.field.string, "buyer uuid → customers.\"first name\" later")
        b.press(.return)
        expectEqual(b.columns(orders).last?.unread, "→ customers.\"first name\" later", "one key's words, kept as the line says them")
        b.press(.up)
        b.field.setSelectedRange(NSRange(location: 0, length: 5))
        b.type("owner")
        b.press(.down)
        expectEqual(b.columns(orders).last?.unread, "→ customers.\"first name\" later")
        expectEqual(b.undoName, "Rename Column")
        b.press(.escape)
    },
    test("a column's type cleared in its card keeps the words it had after it; a quoted default in the card is the words between the quotes") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk", "price numeric check (price > 0)"])
        let card = try b.openCard(orders, column: "price")
        try require(card.field(of: "type")).selectAll(nil)
        b.press(.delete)
        if card.field(of: "type")?.offerList != nil { b.press(.escape) }
        b.press(.escape)
        expectEqual(b.columns(orders).last?.type, "", "no type")
        expectEqual(b.columns(orders).last?.unread, "check (price > 0)", "the words after it still words")
        let again = try b.openCard(orders, column: "price")
        again.go(to: "default")
        b.type("\"x y\"")
        b.press(.tab)
        expectEqual(b.columns(orders).last?.default, "x y", "as its line reads a quoted default")
        expectEqual(b.lines(orders).last, "price default \"x y\" check (price > 0)")
        b.press(.escape)
    },
    test("SQL's types of several words are offered once typed into past their first word, and a pick replaces the type from its first word; a flag isn't offered in the middle of one") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"])
        b.begin(orders)
        b.type("ratio doub")
        expect(!b.field.listedOffers.contains("double precision"), "its first word not whole yet: \(b.field.listedOffers)")
        b.type("le p")
        expect(b.field.listedOffers.contains("double precision"), "\(b.field.listedOffers)")
        b.type("re")
        expectEqual(b.field.listedOffers.first, "double precision")
        expect(!b.field.listedOffers.contains("pk"), "the type's second word isn't a flag's place")
        b.press(.tab)
        expectEqual(b.field.string, "ratio double precision")
        b.press(.return)
        expectEqual(b.columns(orders).last?.type, "double precision")
        b.type("at timestamp wi")
        expect(b.field.listedOffers.contains("timestamp with time zone"), "\(b.field.listedOffers)")
        b.press(.tab)
        expectEqual(b.field.string, "at timestamp with time zone")
        b.press(.escape)
    },
    test("types are offered in one word: scattered letters offer no spelling of several words, nor a long one beside its short name (UX walk 4 tables-4-3)") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"])
        b.begin(orders)
        b.type("id u")
        let u = b.field.listedOffers
        expect(u.contains("uuid") && !u.contains { $0.contains(" ") }, "\(u)")
        b.field.setSelectedRange(NSRange(location: 0, length: (b.field.string as NSString).length))
        b.type("created_at time")
        let time = b.field.listedOffers
        expect(time.contains("timestamptz") && time.contains("timetz") && !time.contains { $0.contains(" ") }, "\(time)")
        expectEqual(Set(time).count, time.count, "each once")
        b.field.setSelectedRange(NSRange(location: 0, length: (b.field.string as NSString).length))
        b.type("total in")
        let typed = b.field.listedOffers
        expect(typed.contains("integer") && !typed.contains { $0.contains(" ") }, "T2's one-word types, none of several words: \(typed)")
        b.field.setSelectedRange(NSRange(location: 0, length: (b.field.string as NSString).length))
        b.type("created_at timestamp w")
        expectEqual(Set(b.field.listedOffers.filter { $0.contains(" ") }), ["timestamp with time zone", "timestamp without time zone"])
        b.press(.escape)
        b.press(.escape)
    },
    test("a table widened to its longest name and type keeps the gap a row keeps at the default width between them (UX walk 4 firstminute-4-4)") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"])
        b.editor.camera = Camera(origin: .zero, zoom: 1)
        let name = "billing_address_line_one_and_then_some", type = "text"
        b.begin(orders)
        b.type("\(name) \(type)")
        b.press(.return)
        b.press(.escape)
        let width = try require(b.editor.document[orders]?.box?.width)
        let nameWidth = NSAttributedString(string: name, attributes: [.font: KitStyle.nameFont]).size().width
        let typeWidth = NSAttributedString(string: type, attributes: [.font: KitStyle.typeFont]).size().width
        expect(width >= KitStyle.nameInset + nameWidth + KitStyle.wholeGap + typeWidth + KitStyle.trailingInset - 2,
               "\(width) holds the name \(nameWidth), the gap \(KitStyle.wholeGap) and the type \(typeWidth)")
    },
    test("a shape put below a table, with no gap said, lands past the room the table keeps below it, as draw's solver spaces it (UX walk 4 paste-4-1)") {
        let b = try KitBench()
        let orders = b.table("orders", ["id uuid pk"])
        let bounds = try require(b.editor.shapeContext.geometry(of: orders)?.bounds)
        let surroundings = try require(Surroundings(on: b.editor.board, moving: CGSize(width: 100, height: 40), in: b.editor))
        let below = try require(surroundings.near(orders, sides: [.below])?.rect)
        expect(below.minY - bounds.maxY >= KitStyle.roomKeptBelow - 0.5, "\(below.minY - bounds.maxY) under it, the room is \(KitStyle.roomKeptBelow)")
    },
])
