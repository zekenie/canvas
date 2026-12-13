import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import TestKit
import Titles
import Types

// What making a list costs the main thread, on a board of three hundred notes with costs and a total that a hundred and fifty of them
// point at: the names, the values of other shapes by their titles, and the whole formulas in words; what the engine works out for each
// row is off the main thread. The budget is 2 ms in a release build; a debug build, which these tests are, is allowed four times that.

@MainActor let suggestingCostTests = Suite("Suggesting: what a list costs", [
    test("a list made as the field opens and as each letter is typed holds the main thread for a few milliseconds") {
        let rig = try WritingRig()
        defer { rig.close() }
        var all: [ShapeID] = []
        for n in 0..<300 {
            all.append(rig.slab("Cost \(n)", at: CGPoint(x: CGFloat(n % 20) * 56, y: 700 + CGFloat(n / 20) * 30), size: CGSize(width: 50, height: 26), values: ["cost": .number(Double(n % 9))]))
        }
        let total = rig.slab("Total", at: CGPoint(x: 400, y: 100))
        for shape in all.prefix(150) { rig.wire(shape, total) }
        rig.settle()
        expect(rig.open(FormulaCell(total, "", .new), typed: "="))
        rig.land()
        for letter in ["c", "o", "s", "t", " ", "1"] {
            rig.write(letter)
        }
        let cost = rig.editor.inPlaceWriting?.listingCost ?? 0
        expect(cost < 8_000_000, "the most a list took: \(Double(cost) / 1e6) ms")
        rig.press(.escape)
        rig.press(.escape)
    },
    test("a letter costs little on a file of ten thousand shapes of a type, as many plain ones with values, and two hundred types") {
        let rig = try WritingRig()
        defer { rig.close() }
        let big = rig.bigFile()
        let places: [(String, FormulaCell, FormulaOpening.Part, String, [String])] = [
            ("a plain shape's value", FormulaCell(big.plain, "", .new), .value, "=", ["c", "o", "s", "t", " ", "7", "+", "{", "\"", "C", "o", "s"]),
            ("a value of one of the type", FormulaCell(big.item, "", .new), .value, "=", ["t", "o", "t", "*", "{", ":", "i", "s"]),
            ("the type's formula", FormulaCell(big.type, "worked", .formula), .formula, " ", ["t", "o", "t", "a", "l", "+", "C", "o", "s", "t"]),
        ]
        for (words, cell, part, first, letters) in places {
            expect(rig.open(cell, part: part, typed: first), words)
            rig.land()
            var costs: [Double] = []
            for letter in letters {
                costs.append(threadCPUTime { rig.type(letter) }.milliseconds)
                rig.land()
            }
            // What lists cost is the whole of it on the main thread; the rest of a letter is the file being written, which the type's formula
            // makes the engine work out for every shape of the type.
            let list = Double(rig.editor.inPlaceWriting?.listingCost ?? 0) / 1e6
            expect(list < 8, "\(words): the most a list took the main thread: \(list) ms")
            if cell.content != .formula {
                let median = costs.sorted()[costs.count / 2]
                expect(median < 25, "\(words): half of the letters cost \(median) ms or more")
            }
            rig.press(.escape)
            rig.press(.escape)
        }
    },
])

extension WritingRig {
    /// Ten thousand shapes of a type, as many of none that hold a value, and two hundred types, the first of which the shapes are of.
    func bigFile() -> (type: ShapeID, item: ShapeID, plain: ShapeID) {
        let type = type("Order", [("total", Self.number, nil), ("paid", Self.yesNo, nil), ("worked", Self.number, "total * 2")])
        var records: [AnyShapeRecord] = []
        func slab(_ title: String, _ n: Int, _ row: Int, _ change: (inout AnyShapeRecord) -> Void) -> ShapeID {
            var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Slab(frame: CGRect(x: CGFloat(n % 100) * 60, y: CGFloat(row + n / 100) * 40, width: 50, height: 30))))
            record[TitleProperty.self] = title
            change(&record)
            records.append(record)
            return record.id
        }
        var item: ShapeID?, plain: ShapeID?
        for n in 0..<10_000 {
            item = slab("#\(n)", n, 30) { $0[IsAProperty.self] = [TypeLink(type)]; $0[FieldValuesProperty.self] = FieldValues(["total": .number(Double(n % 90))]) }
            plain = slab("Cost \(n)", n, 140) { $0[FieldValuesProperty.self] = FieldValues(["cost": .number(Double(n % 9))]) }
        }
        for n in 1..<200 {
            _ = slab("Kind \(n)", n, 250) { $0[TypeSchemaProperty.self] = SchemaText("{\"title\": \"Kind \(n)\", \"type\": \"object\", \"properties\": {\"size\": {\"type\": \"number\"}, \"field \(n)\": {\"type\": \"number\"}}}") }
        }
        editor.transact { transaction in records.forEach { transaction.insert($0) } }
        settle()
        return (type, item ?? type, plain ?? type)
    }
}

extension Duration {
    fileprivate var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
