import Adornments
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Find
import Formulas
import Foundation
import Queries
import TestKit
import Titles
import Types
import Validation

// What a formula comes to, in what shows values and isn't a row: Find, the issue list, an arrow's pill, and the values other code asks for
// (`FieldBook.shown`). An answer lands with no commit to the shape it is of, so each of them hears of it from the answers.

private let customerSchema = #"{"properties": {"averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}, "region": {"type": "string"}}}"#
private let orderSchema = #"{"properties": {"total": {"type": "number"}}}"#
private let placedSchema = #"{"properties": {"share": {"type": "number", "x-canvas-formula": "to.total / sum(from.orders.total) * 100"}}}"#

/// A customer with two orders, their relationship's arrows saying each order's share of what the customer bought.
@MainActor private struct Shop {
    let editor: CanvasEditor
    let scheduler = ManualScheduler()
    let acme: ShapeID, first: ShapeID, second: ShapeID, placed: ShapeID, placedToo: ShapeID

    init() throws {
        var plugins = typePlugins()
        let types = try require(plugins.firstIndex { $0.id == .types }, "the types plugin")
        plugins.insert(FindPlugin(), at: types)
        plugins += [RowSlipsPlugin(), BondsPlugin(), RelaysPlugin(), PocketsPlugin(), QueriesPlugin(), TitleQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(),
                    TypeFormulasPlugin(), FieldFindPlugin(), IssueWalkPlugin(), IssueRowValuesPlugin()]
        editor = CanvasEditor(registry: try Registry(plugins: plugins), scheduler: scheduler)
        editor.viewportDidResize(to: CGSize(width: 1200, height: 900))
        let customer = editor.addSlipType(customerSchema, title: "Customer", at: CGPoint(x: 40, y: 40))
        let order = editor.addSlipType(orderSchema, title: "Order", at: CGPoint(x: 640, y: 40))
        let relationship = editor.addRelationshipType("Placed", at: CGPoint(x: 400, y: 40))
        editor.transact { $0.update(relationship) { $0[TypeSchemaProperty.self] = SchemaText(placedSchema) } }
        editor.addBond(customer, relationship, name: "orders")
        editor.addBond(relationship, order)
        acme = editor.addSlip("Acme", of: [customer], at: CGPoint(x: 40, y: 400))
        first = editor.addSlip("first", of: [order], at: CGPoint(x: 800, y: 300))
        second = editor.addSlip("second", of: [order], at: CGPoint(x: 800, y: 600))
        placed = editor.addBond(acme, first, of: [relationship])
        placedToo = editor.addBond(acme, second, of: [relationship])
        hold(["total": 30], on: first)
        hold(["total": 10], on: second)
        settle()
    }

    func hold(_ values: JSONObject, on id: ShapeID) { editor.transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(values) } } }

    func settle() {
        scheduler.advance(by: .zero)
        guard editor.formulas?.isBusy == true else { return }
        spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(200))
            return editor.formulas?.isBusy != true
        }, timeout: 5)
    }

    func search(_ query: String) throws -> [ShapeID] {
        let find = try require(editor.find)
        if !find.isActive { find.open() }
        find.query = query
        while find.isIndexing { scheduler.advance(by: .zero) }
        _ = try awaitResult { await find.settled() }
        return find.results.map(\.id)
    }

    func pill(of arrow: ShapeID) -> String? { editor.adornmentFrames(of: arrow).first { $0.adornment == .of(RelationshipPill.self) }?.label.note }
    func room(of arrow: ShapeID) -> CGFloat { editor.shapeContext.geometry(of: arrow)?.labelLead?.width ?? 0 }
    func shown(_ id: ShapeID) throws -> ShownValues { try require(editor.fieldBook).shown(of: try require(editor.shape(inFile: id))) }
    func issueRow(of id: ShapeID) throws -> String? { editor.registry.issueRowValue(of: try require(editor.shape(inFile: id)), in: editor) }
}

@MainActor let formulaAnswersTests = Suite("What a type's formulas come to, where values are shown", [
    test("the values of a note and of an arrow hold what their types' formulas come to, each told from a typed one, with no commit to either as it changes") {
        let shop = try Shop()
        expectEqual(try shop.shown(shop.acme).values, FieldValues(["averageOrder": 20]))
        expect(try shop.shown(shop.acme).isWorkedOut("averageOrder"))
        expectEqual(try shop.shown(shop.placed).values, FieldValues(["share": 75]))
        expect(!(try shop.shown(shop.first).isWorkedOut("total")), "a typed one")
        let acme = shop.editor.document[shop.acme]
        shop.hold(["total": 50], on: shop.second)
        shop.settle()
        expectEqual(try shop.shown(shop.acme).values, FieldValues(["averageOrder": 40]))
        expectEqual(try shop.shown(shop.placed).values, FieldValues(["share": 37.5]))
        expectEqual(shop.editor.document[shop.acme], acme, "nothing was written to it")
    },
    test("Find finds a worked-out value on the note and on the arrow that shows it, and follows it while it is open") {
        let shop = try Shop()
        expectEqual(try shop.search("75"), [shop.placed])
        expectEqual(try shop.search("20"), [shop.acme])
        shop.hold(["total": 50], on: shop.second)
        shop.settle()
        expectEqual(try shop.search("20"), [])
        expectEqual(try shop.search("40"), [shop.acme])
        expectEqual(try shop.search("37.5"), [shop.placed])
        shop.editor.undo()
        shop.settle()
        expectEqual(try shop.search("75"), [shop.placed])
    },
    test("an arrow's pill says a worked-out value, with room for it on the arrow, and says the new one as it lands") {
        let shop = try Shop()
        expectEqual(shop.pill(of: shop.placed), "= 75")
        expectEqual(shop.pill(of: shop.placedToo), "= 25")
        let room = shop.room(of: shop.placed)
        shop.hold(["total": 50], on: shop.second)
        shop.settle()
        expectEqual(shop.pill(of: shop.placed), "= 37.5")
        expect(shop.room(of: shop.placed) > room, "\(shop.room(of: shop.placed)) after \(room)")
        shop.editor.transact { $0.delete([shop.second]) }
        shop.settle()
        expectEqual(shop.pill(of: shop.placed), "= 100")
    },
    test("the issue list's row of a shape ends in a worked-out value, and its rows are drawn again as one lands") {
        let shop = try Shop()
        expectEqual(try shop.issueRow(of: shop.acme), "20")
        expectEqual(try shop.issueRow(of: shop.placed), "75")
        let customer = try require(shop.editor.document[shop.acme]?[IsAProperty.self]?.first).shape
        shop.editor.transact { $0.update(customer) { $0[TypeSchemaProperty.self] = SchemaText(customerSchema.replacingOccurrences(of: #"{"type": "string"}"#, with: #"{"type": "strin"}"#)) } }
        shop.settle()
        let walk = try require(shop.editor.service(IssueWalk.self))
        walk.begin()
        expect(walk.isRunning, "there is an issue to walk")
        let drawn = walk.textRevision
        shop.hold(["total": 50], on: shop.second)
        let written = walk.textRevision
        expect(written > drawn)
        shop.settle()
        expectEqual(try shop.issueRow(of: shop.acme), "40")
        expect(walk.textRevision >= written)
    },
])
