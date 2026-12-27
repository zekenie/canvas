import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import TestKit

// Shapes and rows named to a command another plugin adds: `AutomationContext.shapes(named:)` and `row(named:of:said:)`, refused in a
// script's own words.

/// `locate <shape> <row>`: the row's id.
private struct LocateParams: SchemaDefined {
    static let properties = Properties<LocateParams> {
        Property("shape", \.shape).required().description("The shape's name.")
        Property("row", \.row).required().description("The row's name.")
    }
    var shape = ""
    var row = ""
}

@MainActor private func locating() -> Contributor {
    Contributor(id: "locating") { registrar in
        registrar.automationCommand("locate", "Find a row.", params: LocateParams.self, positionals: ["shape", "row"]) { params, context throws(AutomationError) -> JSON in
            let shape = try context.shapes(named: [params.shape])[0]
            let row = try context.row(named: params.row, of: shape, said: "\"\(params.shape)\"")
            return ["shape": .string(shape.description), "row": .string(row.id.description), "name": .string(row.name)]
        }
    }
}

@MainActor let rowNameTests = Suite("A row named to another plugin's command", [
    test("found by its name, exactly or as a title is folded, on whichever board; else refused with the rows it's like, or as one the shape hasn't") {
        let rows = ["id", "total", "Total  Paid"].map { RosterRow(name: $0) }
        var orders = AnyShapeRecord(ShapeRecord(CanvasTesting.Roster(CGRect(x: 0, y: 0, width: 200, height: 120), rows: rows)))
        orders[Caption.self] = "orders"
        let tile = AnyShapeRecord(ShapeRecord(Tile(CGRect(x: 400, y: 0, width: 120, height: 80), label: "Tile")))
        let naming = Contributor(id: "naming") { registrar in
            registrar.drawNames(name: { record, _ in record.typed(as: Tile.self).map(\.props.label) ?? record[Caption.self] }, namingProperty: { _, _ in nil },
                                isDerived: { _, _ in false }, fold: fold)
            registrar.declare(Caption.self)
            registrar.optInEveryShape(to: Caption.self, where: { _ in true })
        }
        let editor = try makeEditor([RostersPlugin(), naming, locating()])
        editor.transact("Add") { transaction in for record in [orders, tile] { transaction.insert(record) } }
        @MainActor func locate(_ shape: String, _ row: String) throws -> Result<JSON, RPCError> { try run(["locate", shape, row], on: editor) }
        for (said, at) in [("total", 1), ("id", 0), ("Total Paid", 2)] {
            let found = try locate("orders", said).get()
            expectEqual(found["row"]?.stringValue, rows[at].id.description, said)
            expectEqual(found["shape"]?.stringValue, orders.id.description)
        }
        @MainActor func refused(_ shape: String, _ row: String) throws -> RPCError? { if case .failure(let error) = try locate(shape, row) { error } else { nil } }
        let near = try require(try refused("orders", "totals"))
        expectEqual(near.reason, "unknown_row")
        expect("\(near.message) \(near.hint ?? "")".contains("total"), "\(near.message) \(near.hint ?? "")")
        let none = try require(try refused("Tile", "total"))
        expect(none.message.contains("\"Tile\""), none.message)
        expectEqual(try refused("ordres", "total")?.reason, "unknown_title")
    },
])
