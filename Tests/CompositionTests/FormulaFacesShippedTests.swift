import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import CoreGraphics
import FormulaFaces
import Formulas
import Foundation
import Geometry
import LanguageModels
import Locking
import Neighbors
import Selection
import ShippedTesting
import TestKit
import Types

// Resting on an answer, on the shipped list with real notes and arrows: Neighbors' light gives way to the answer's and takes the board
// back with the board dimmed all the while, and is as it would be without FormulaFaces wherever no answer is; the keys light an answer
// in a note being edited and on a locked one.

@MainActor let formulaFacesShippedTests = Suite("Resting on an answer, shipped", [
    test("from a shape's neighbors to its answer, over the rest of the shape and back: the board is never whole in between, and one light shows at a time") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        let acme = try t.cell("Acme", "averageOrder"), placed = try require(t.names["#1042 →"])
        t.h.move(to: try t.point(beside: "#1041"))
        t.wait(600)
        expect(t.editor.outlines.dim?.focus[acme.shape] == 1, "Acme is what the order points to, with the board dimmed")
        expectEqual(t.editor.outlines.dim?.focus[placed], nil)
        expectEqual(t.editor.formulaFaces?.look, nil)

        /// How far the board is from dimmed as the pointer goes somewhere and time passes: 0 is dimmed, 1 whole.
        @MainActor func far(after point: CGPoint) -> [CGFloat] {
            t.h.move(to: point)
            return (0..<60).map { _ in
                t.wait(8)
                return t.editor.boardDim?.rest ?? 1
            }
        }
        expectEqual(Set(far(after: try t.point(on: acme))), [0])
        expectEqual(t.editor.formulaFaces?.look?.cell, acme)
        expectEqual(t.editor.formulaFaces?.pillInfo?.text, "avg(orders.total)")
        expectEqual(t.editor.formulaLight?.marks[acme]?.part, .answer)
        expectEqual(t.editor.outlines.dim?.focus[placed], 1, "the arrow of the other order it read")

        expectEqual(Set(far(after: try t.point(beside: "Acme"))), [0])
        expectEqual(t.editor.formulaFaces?.look?.cell, acme, "the rest of the shape is the light's")

        expectEqual(Set(far(after: try t.point(beside: "#1041"))), [0])
        expectEqual(t.editor.formulaFaces?.look, nil)
        expect(t.editor.formulaLight?.marks.isEmpty == true)
        expectEqual(t.editor.outlines.dim?.focus[placed], nil, "the order's neighbors alone")
        expectEqual(t.editor.outlines.dim?.focus[acme.shape], 1)
    },
    test("wherever no answer is, hovering lights what it lights without FormulaFaces, at every moment of it") {
        @MainActor func story(faces: Bool) throws -> [String] {
            let t = try FormulaTable(faces: faces) { $0.addOrdersBoard() }
            defer { t.window.close() }
            let called = Dictionary(uniqueKeysWithValues: t.names.map { ($1, $0) })
            var seen: [String] = []
            @MainActor func look(_ label: String, _ ms: Int) {
                for _ in 0..<(ms / 20) {
                    t.wait(20)
                    let shown = t.editor.outlines
                    let groups = shown.tinted.map { group in "\(group.shapes.map { called[$0] ?? "?" }.sorted()) \(group.color.description) \(group.width.map { "\($0)" } ?? "-")" }
                    let dim = shown.dim.map { dim in "\(dim.rest) \(dim.focus.map { "\(called[$0] ?? "?") \($1)" }.sorted())" } ?? "whole"
                    seen.append("\(label): \(groups.sorted()) \(dim)")
                }
            }
            t.h.move(to: try t.point(beside: "#1041"))
            look("#1041", 400)
            t.h.move(to: try t.point(beside: "Acme"))
            look("Acme", 400)
            t.h.move(to: try t.point(on: t.cell("#1042", "total")))
            look("a value of #1042 that was typed", 400)
            t.h.hold(.option)
            look("upstream", 400)
            t.h.hold([])
            t.h.move(to: try t.point(beside: "Initech"))
            look("Initech", 400)
            t.h.move(to: CGPoint(x: 760, y: 880))
            look("nothing", 400)
            return seen
        }
        let with = try story(faces: true), without = try story(faces: false)
        expectEqual(with.count, without.count)
        for (one, other) in zip(with, without) { expectEqual(one, other) }
        expect(Set(with).count > 6, "something lights, and is let go")
    },
    test("in a note being edited Tab on the answer lights it; → and ← go over the names it reads; ⇧Tab lets it go and editing goes on; Escape ends both") {
        let t = try FormulaTable { $0.addPlanBoard() }
        defer { t.window.close() }
        let launch = try t.cell("Launch", "ends")
        let row = try require(t.editor.rowBook?.rows(of: launch.shape).first { $0.name == "days" })
        t.editor.selection = launch.shape
        expect(t.editor.beginEditing(launch.shape, at: CGPoint(x: row.valueRect.minX + 6, y: row.rect.midY)))
        t.wait(0)
        let driver = KeyDriver(t.window), formula = "max(after.ends, 0) + days"
        @MainActor func asked() -> String? { t.editor.formulaFaces?.look?.only.map { String(Array(formula)[$0]) } }
        driver.send(.tab)
        t.wait(200)
        expectEqual(t.editor.formulaFaces?.look?.cell, launch)
        expectEqual(t.editor.formulaFaces?.pillInfo?.text, formula)
        expectEqual(t.editor.outlines.dim?.focus[try require(t.names["Test"])], 1)
        driver.send(.right)
        t.wait(200)
        expectEqual(asked(), "after.ends")
        driver.send(.right)
        t.wait(200)
        expectEqual(asked(), "days")
        expectEqual(t.editor.outlines.dim?.focus[try require(t.names["Test"])], 0.3, "what another name read is left faint")
        driver.send(.left)
        driver.send(.left)
        t.wait(200)
        expectEqual(asked(), nil)
        expectEqual(t.editor.formulaFaces?.look?.cell, launch)
        driver.send(.backTab)
        t.wait(400)
        expectEqual(t.editor.formulaFaces?.look, nil)
        expect(t.editor.outlines.dim == nil)
        expectEqual(t.editor.editingShapeID, launch.shape)
        driver.send(.tab)
        t.wait(200)
        expectEqual(t.editor.formulaFaces?.look?.cell, launch)
        driver.send(.escape)
        t.wait(400)
        expectEqual(t.editor.formulaFaces?.look, nil)
        expectEqual(t.editor.editingShapeID, nil)
    },
    test("an answer that waits for another is said in white on its box, as any answer is") {
        let t = try FormulaTable { editor in
            let names = editor.addPlanBoard()
            editor.formulaArrow(names["Design"]!, names["Build"]!, of: names["After"])
            editor.selectedShapeIDs = []
            return names
        }
        defer { t.window.close() }
        let test = try t.cell("Test", "ends")
        let place = t.editor.camera.toView(try require(t.editor.formulaPlace(of: test)))
        @MainActor func whites() -> Int {
            let drawn = renderBitmap(t.editor, size: CGSize(width: 1_180, height: 672))
            return stride(from: place.minX, to: place.maxX, by: 1).reduce(0) { count, x in
                count + stride(from: place.minY, to: place.maxY, by: 1).filter { y in pixel(drawn, at: CGPoint(x: x, y: y)).prefix(3).allSatisfy { $0 > 215 } }.count
            }
        }
        expectEqual(t.editor.formulas?.answer(of: test.shape, test.slot)?.problem?.line, "Build is in a loop.")
        let before = whites()
        t.h.move(to: try t.point(on: test))
        t.wait(600)
        expectEqual(t.editor.formulaLight?.marks[test]?.part, .answer)
        expect(whites() > before + 40, "\(whites()) after \(before)")
    },
    test("on a locked note ⌥Tab reaches the answer and lights it, and Escape lets it go") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        let acme = try t.cell("Acme", "averageOrder")
        t.editor.lock([acme.shape])
        t.editor.selection = acme.shape
        t.wait(0)
        t.window.makeFirstResponder(t.canvas)
        let driver = KeyDriver(t.window)
        for _ in 0..<12 where t.editor.formulaFaces?.look == nil {
            driver.send(.optionTab)
            t.wait(0)
        }
        t.wait(200)
        expectEqual(t.editor.formulaFaces?.look?.cell, acme)
        expectEqual(t.editor.formulaLight?.marks[acme]?.part, .answer)
        driver.send(.escape)
        t.wait(400)
        expectEqual(t.editor.formulaFaces?.look, nil)
    },
    test("a type's formula lights every note it is for, with what each read") {
        let t = try FormulaTable { $0.addOrdersBoard() }
        defer { t.window.close() }
        t.h.move(to: try t.point(on: t.cell("Customer", "averageOrder", .formula)))
        t.wait(600)
        let focus = try require(t.editor.outlines.dim).focus
        expectEqual(Set(t.names.filter { focus[$1] != nil && !$0.contains("→") }.keys),
                    ["Customer", "Acme", "Globex", "Initech", "#1041", "#1042", "#1043", "#1044", "#1045"])
    },
    test("a step's end lights the steps it waits for, farther back fainter, and the one another outlasted fainter still, along the arrows that lead there") {
        let t = try FormulaTable { $0.addPlanBoard() }
        defer { t.window.close() }
        t.h.move(to: try t.point(on: t.cell("Launch", "ends")))
        t.wait(600)
        let focus = try require(t.editor.outlines.dim).focus
        @MainActor func strength(_ name: String) throws -> Double { Double(focus[try require(t.names[name])] ?? 0) }
        expectEqual(try strength("Launch"), 1)
        expectEqual(try strength("Test"), 1)
        expectClose(try strength("Build"), 0.85, within: 0.001)
        expectClose(try strength("Copy"), 0.255, within: 0.001)
        expectClose(try strength("Design"), 0.7225, within: 0.001)
        expect(try strength("Launch → Test") >= strength("Test → Build"))
        expect(try strength("Test → Build") > strength("Test → Copy"))
    },
])
