import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Keyboard
import Palette
import Queries
import Selection
import TestKit
import Titles
import Topology
import Validation

// The boards the tests and the pictures show: customers and their orders, steps that follow each other, a trip's costs with no types.

func id(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))!) }

/// A card: its words, what it is of, what is typed on it, and the formulas it has of its own.
func card(_ n: Int, _ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, of types: [Int] = [], _ typed: [String: JSONValue] = [:],
          own: [String: String] = [:]) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id(n), Card(CGRect(x: x, y: y, width: width, height: height))))
    record[Caption.self] = title
    record[Sorts.self] = types.isEmpty ? nil : types.map(id)
    record[Typed.self] = typed.isEmpty ? nil : TypedValues(values: typed)
    record[FormulasProperty.self] = own.isEmpty ? nil : ShapeFormulas(own.mapValues { KeptFormula(FormulaText($0)) })
    return record
}

/// A type: its fields, each with a formula or none, in the color of its chip.
func type(_ n: Int, _ title: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, tint: UInt32,
          _ fields: [(String, String?)], join: Recipe.Join? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id(n), Card(CGRect(x: x, y: y, width: width, height: height))))
    record[Caption.self] = title
    record[Recipes.self] = Recipe(fields: fields.map { name, formula in
        Recipe.Field(key: name.split(separator: " ").enumerated().map { $0.offset == 0 ? String($0.element) : $0.element.capitalized }.joined(), label: name, formula: formula,
                     kind: ["paid": "yesNo", "done": "yesNo", "placed": "day", "due": "day", "name": "text", "region": "text"][name] ?? "number")
    }, tint: tint, join: join)
    return record
}

/// An arrow from one card to another, of a relationship if it names one.
func wire(_ n: Int, _ from: Int, _ to: Int, of relationship: Int? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id(n), Wire(from: id(from), to: id(to))))
    record[Sorts.self] = relationship.map { [id($0)] }
    return record
}

/// Customers and their orders, as the first of the approved pictures lays them out: Acme's two orders, Globex's three, Initech none.
func customers() -> [AnyShapeRecord] {
    let join = Recipe.Join(from: id(2), to: id(1), fromRow: "placed by", toRow: "orders")
    var relationship = type(3, "Placed by", -2_000, -2_000, 10, 10, tint: 0x5555DD, [])
    relationship[Recipes.self] = Recipe(fields: [], tint: 0x5555DD, join: join)
    let orders: [(Int, String, Double, String, Bool, CGFloat)] = [
        (21, "#1041", 32, "2026-11-03", true, 44), (22, "#1042", 65, "2026-11-20", true, 222), (23, "#1043", 110, "2026-10-12", true, 400),
        (24, "#1044", 70, "2026-11-28", false, 578), (25, "#1045", 60, "2026-12-09", false, 756),
    ]
    var records: [AnyShapeRecord] = [
        wire(30, 21, 11, of: 3), wire(31, 22, 11, of: 3), wire(32, 23, 12, of: 3), wire(33, 24, 12, of: 3), wire(34, 25, 12, of: 3),
        type(1, "Customer", 40, 92, 250, 150, tint: 0x2FA7A7, [("name", nil), ("region", nil), ("average order", "avg(orders.total)")]),
        type(2, "Order", 40, 588, 250, 150, tint: 0xD9A511, [("total", nil), ("placed", nil), ("paid", nil)]),
        relationship,
        card(11, "Acme", 420, 160, 250, 130, of: [1], ["name": "Acme", "region": "West"]),
        card(12, "Globex", 420, 516, 250, 130, of: [1], ["name": "Globex", "region": "East"]),
        card(13, "Initech", 420, 732, 250, 130, of: [1], ["name": "Initech", "region": "West"]),
    ]
    for (number, title, total, placed, paid, y) in orders {
        records.append(card(number, title, 900, y, 220, 128, of: [2], ["total": .number(total), "placed": .string(placed), "paid": .bool(paid)]))
    }
    return records
}

/// Steps that follow each other: Launch is Design 3, Build 5 after it, Test 2 after Build or Copy, Launch 1 after Test.
func steps() -> [AnyShapeRecord] {
    let join = Recipe.Join(from: id(1), to: id(1), fromRow: "after", toRow: "before")
    var relationship = type(2, "After", -2_000, -2_000, 10, 10, tint: 0x888888, [])
    relationship[Recipes.self] = Recipe(fields: [], tint: 0x888888, join: join)
    let days: [(Int, String, Double, CGFloat, CGFloat)] = [(10, "Design", 3, 40, 410), (11, "Build", 5, 360, 300), (12, "Copy", 2, 360, 520), (13, "Test", 2, 660, 410), (14, "Launch", 1, 960, 410)]
    var records: [AnyShapeRecord] = [
        wire(30, 11, 10, of: 2), wire(31, 12, 10, of: 2), wire(32, 13, 11, of: 2), wire(33, 13, 12, of: 2), wire(34, 14, 13, of: 2),
        type(1, "Step", 40, 56, 250, 110, tint: 0x2F6FD9, [("days", nil), ("ends", "max(after.ends, 0) + days")]),
        relationship,
    ]
    for (number, title, count, x, y) in days { records.append(card(number, title, x, y, 180, 124, of: [1], ["days": .number(count)])) }
    return records
}

/// A trip's costs with no types: three notes that cost something, one that costs nothing yet, the total and each one's share.
func trip() -> [AnyShapeRecord] {
    [
        wire(30, 11, 15), wire(31, 12, 15), wire(32, 13, 15), wire(33, 14, 15), wire(34, 15, 16),
        card(11, "Flights", 60, 40, 210, 117, ["cost": 1480]),
        card(12, "Hotel", 60, 195, 210, 117, own: ["cost": "3 * 140"]),
        card(13, "Food", 60, 350, 210, 117, own: ["cost": "4 * 3 * 30"]),
        card(14, "Insurance", 60, 505, 210, 117),
        card(15, "Total", 500, 272, 210, 117, own: ["cost": "sum(incoming.cost)"]),
        card(16, "Each of us", 900, 272, 210, 117, own: ["cost": "incoming.cost / 4"]),
    ]
}

/// Two sprints, regions that hold what is in them, with tasks and bugs: a sprint adds up the points inside, a bug's are twice its severity.
func sprint() -> [AnyShapeRecord] {
    func region(_ n: Int, _ title: String, _ x: CGFloat, _ width: CGFloat) -> AnyShapeRecord {
        var record = AnyShapeRecord(ShapeRecord(id: id(n), Corral(CGRect(x: x, y: 56, width: width, height: 570))))
        record[Caption.self] = title
        record[Sorts.self] = [id(3)]
        record[Typed.self] = TypedValues(values: ["capacity": 22])
        return record
    }
    func task(_ n: Int, _ title: String, _ x: CGFloat, _ y: CGFloat, _ points: Double, _ due: String, _ done: Bool) -> AnyShapeRecord {
        card(n, title, x, y, 196, 110, of: [1], ["points": .number(points), "due": .string(due), "done": .bool(done)])
    }
    return [
        type(1, "Task", 40, 256, 240, 100, tint: 0x2F6FD9, [("points", nil), ("due", nil), ("done", nil)]),
        type(2, "Bug", 40, 486, 240, 122, tint: 0xD9A511, [("severity", nil), ("points", "severity * 2"), ("done", nil)]),
        type(3, "Sprint", 40, 56, 240, 100, tint: 0x3FA34D, [("capacity", nil), ("points", "sum(inside.points)")]),
        region(40, "Sprint 12", 330, 480), region(41, "Sprint 13", 850, 290),
        task(51, "Fix login", 362, 112, 5, "2026-12-09", false), task(52, "CSV export", 586, 112, 3, "2026-12-18", false),
        task(53, "Search", 362, 288, 8, "2026-12-21", false), task(54, "Invites", 586, 288, 2, "2026-12-08", true),
        card(55, "Crash on save", 362, 464, 196, 110, of: [2], ["severity": 3, "done": false]),
        task(56, "Billing page", 897, 112, 8, "2027-01-08", false), card(57, "Flicker", 897, 288, 196, 110, of: [2], ["severity": 1, "done": false]),
    ]
}

/// What a stage's tests turn.
@MainActor
final class Settings {
    var reducesMotion = false
}

/// An editor over a board of cards, with every plugin resting on an answer needs, drawn in a window of a size, its answers landed.
@MainActor
struct Stage {
    let h: EditorHarness
    let settings = Settings()
    let size: CGSize

    var editor: CanvasEditor { h.editor }
    var faces: FormulaLooking { editor.formulaFaces! }
    var light: FormulaLight { editor.formulaLight! }
    var index: FormulaIndex { editor.formulas! }

    /// What each region of `sprint()` holds.
    static let sprints = [40: 51...55, 41: 56...57]

    /// - Parameter holding: the shapes each region holds, by their numbers.
    init(_ records: [AnyShapeRecord], size: CGSize = CGSize(width: 1_180, height: 912), reducesMotion: Bool = false, holding: [Int: ClosedRange<Int>] = [:],
         extra: [any CanvasPlugin] = []) throws {
        let settings = Settings()
        settings.reducesMotion = reducesMotion
        h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), AdornmentsPlugin(), ValidationPlugin(), TopologyPlugin(), QueriesPlugin(),
                                        FormulasPlugin(today: { FormulaDay(year: 2026, month: 12, day: 12) }), CorralsPlugin(), sheetsPlugin(),
                                        FormulaFacesPlugin(reducesMotion: { settings.reducesMotion }), FormulaIssuesPlugin()] + extra,
                              document: CanvasDocument(shapes: records))
        self.size = size
        if !holding.isEmpty {
            h.editor.transact("Put In") { transaction in
                for (region, held) in holding { for shape in held { transaction.setContainer(id(shape), to: id(region)) } }
            }
        }
        h.editor.viewportDidResize(to: size)
        // The first view of a board is fitted over a moment: let it be, and look from the origin at 100%.
        h.wait(1_000)
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        try settle()
    }

    /// Lets the answers land, and what is being looked at be worked out.
    func settle(file: StaticString = #fileID, line: UInt = #line) throws {
        h.wait(0)
        // Time passes only while the engine has work that waits for a rest in the changes.
        if index.isBusy {
            spinRunLoop(until: {
                self.h.wait(200)
                return !self.index.isBusy
            }, timeout: 10, file: file, line: line)
        }
        spinRunLoop(until: { !self.faces.isWorking }, timeout: 10, file: file, line: line)
    }

    /// Time passes, and what is asked of the engine is waited for.
    func wait(_ ms: Int) throws {
        h.wait(ms)
        try settle()
    }

    /// The pointer on a value, in view points: the middle of where it stands.
    func pointer(on cell: FormulaCell) throws -> CGPoint {
        let rect = try require(editor.formulaPlace(of: cell), "\(cell.slot) stands nowhere")
        return editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY))
    }

    /// Rests the pointer on a value for as long as lighting it takes.
    func rest(on cell: FormulaCell) throws {
        h.move(to: try pointer(on: cell))
        try wait(160)
    }

    /// The marks, as a value's strength and part: `read 1`.
    func marks(_ part: FormulaMark.Part) -> Set<String> {
        Set(light.marks.filter { $0.value.part == part }.map { "\(two($0.key.shape)).\($0.key.slot)" })
    }

    func dimmed() -> Dimming? { editor.outlines.dim }
}

/// A shape id as its two last digits, the number the boards gave it.
func two(_ id: ShapeID) -> String { String(id.rawValue.uuidString.suffix(2)) }

/// The shape ids as two digits, for a set of them.
func two(_ ids: some Sequence<ShapeID>) -> Set<String> { Set(ids.map(two)) }
