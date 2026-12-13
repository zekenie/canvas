import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Geometry
import Palette
import TestKit

// What the plugins that draw values share: where each stands, how one is lit, and how a formula is written out.

/// Chores that show what is typed on them in rows of 20, the first at the top; types their formulas.
private let rowsPlugin = Contributor(id: "rows") { registrar in
    registrar.forShapes(holding: Typed.self) { scope in
        scope.formulaPlaces { _, record in
            guard let box = record.box else { return [] }
            return (record[Typed.self]?.values.keys.sorted() ?? []).enumerated().map { row, key in
                FormulaPlace(key, CGRect(x: box.minX + 4, y: box.minY + CGFloat(row) * 20, width: 40, height: 19))
            }
        }
    }
    registrar.forShapes(holding: Recipes.self) { scope in
        scope.formulaPlaces { _, record in
            (record[Recipes.self]?.fields ?? []).filter { $0.formula != nil }.map { FormulaPlace($0.key, .zero, .formula) }
        }
    }
}

@MainActor private final class Redraws: CanvasEditorDelegate {
    var count = 0
    func editorNeedsDisplay(_ editor: CanvasEditor) { count += 1 }
    func editorCursorDidChange(_ editor: CanvasEditor) {}
    func editorEditingDidChange(_ editor: CanvasEditor) {}
}

/// Each piece of a formula: what is read between `[ ]`, words between `" "`, what is wrong between `! !`.
private func pieces(_ text: String, problem: FormulaProblem? = nil) -> String {
    FormulaPiece.of(text, problem: problem).map { piece in
        let said: String = switch piece.part {
        case .reference: "[\(piece.text)]"
        case .words: "\"\(piece.text)\""
        case .quiet: piece.text
        }
        return piece.isWrong ? "!\(said)!" : said
    }.joined()
}

@MainActor let showingTests = Suite("Showing formulas", [
    test("a shape's values stand where the plugins that draw them say, and nowhere on a skeleton") {
        let h = try EditorHarness(plugins: goods() + [rowsPlugin], document: CanvasDocument(shapes: [
            type(id(1), "Order", [field("total"), field("share", formula: "total / 2")]),
            record(id(10), Chore(CGRect(x: 100, y: 50, width: 80, height: 60)), "One", of: [id(1)], ["paid": true, "total": 32]),
        ]))
        let one = try require(h.editor.document[id(10)])
        expectEqual(h.editor.formulaPlaces(of: one), [FormulaPlace("paid", CGRect(x: 104, y: 50, width: 40, height: 19)),
                                                      FormulaPlace("total", CGRect(x: 104, y: 70, width: 40, height: 19))])
        expectEqual(h.editor.formulaPlace(of: FormulaCell(id(10), "total")), CGRect(x: 104, y: 70, width: 40, height: 19))
        expect(h.editor.formulaPlace(of: FormulaCell(id(10), "share")) == nil)
        expect(h.editor.formulaPlace(of: FormulaCell(id(10), "total", .formula)) == nil)
        expectEqual(h.editor.formulaPlace(of: FormulaCell(id(1), "share", .formula)), .zero, "a type shows its formula")
        h.editor.camera.zoom = 0.2
        expectEqual(h.editor.formulaPlaces(of: one), [], "a skeleton shows no values")
    },
    test("what is lit is drawn as it changes, and the value with the keyboard goes with its shape") {
        let h = try shop(), redraws = Redraws(), light = try require(h.editor.formulaLight)
        h.editor.delegate = redraws
        let cell = FormulaCell(id(20), "total")
        light.marks = [cell: FormulaMark(.read)]
        expectEqual(redraws.count, 1)
        light.marks = [cell: FormulaMark(.read)]
        expectEqual(redraws.count, 1, "the same again is nothing to draw")
        expectEqual(h.editor.formulaMark(of: cell), FormulaMark(.read))
        expect(h.editor.formulaMark(of: FormulaCell(id(20), "paid")) == nil)
        light.marks = [:]
        expectEqual(redraws.count, 2)
        expectEqual(light.step(by: 1), false, "nobody lights them")
        light.steps = { $0 == 1 }
        expectEqual([light.step(by: 1), light.step(by: -1)], [true, false])
        expectEqual(light.press(cell), false, "nobody has anything to do with it")
        light.presses = { $0 == cell }
        expectEqual([light.press(cell), light.press(FormulaCell(id(21), "total"))], [true, false])
        light.focused = cell
        h.editor.transact { $0.delete([id(21)]) }
        expectEqual(light.focused, cell)
        h.editor.transact { $0.delete([id(20)]) }
        expect(light.focused == nil)
    },
    test("what is to be written over is handed to whoever writes values, and to nobody where nobody does") {
        let h = try shop(), light = try require(h.editor.formulaLight)
        var opened: [FormulaOpening] = [], closes: [FormulaOpeningClose] = []
        let cell = FormulaCell(id(10), "averageOrder")
        expectEqual(light.open(FormulaOpening(cell)), false)
        light.opens = { opening in
            opened.append(opening)
            return opening.cell.slot != "unpaid"
        }
        expectEqual(light.open(FormulaOpening(cell, part: .formula, over: unit, typed: "=") { closes.append($0) }), true)
        expectEqual(light.open(FormulaOpening(FormulaCell(id(10), "unpaid"))), false, "it may refuse")
        expectEqual(opened.map(\.part), [.formula, .value])
        expectEqual(opened.map(\.rect), [unit, nil])
        expectEqual(opened.map(\.typed), ["=", nil])
        opened.first?.closed(.tabbed(back: true))
        expectEqual(closes, [.tabbed(back: true)])
    },
    test("whoever draws the words is told what is being written over them, the room it takes, and that it is over") {
        let h = try shop(), light = try require(h.editor.formulaLight)
        var told: [(ShapeID, CGFloat?)] = []
        light.onWriting { told.append(($0, light.writing?.height)) }
        light.writing = FormulaWriting(FormulaCell(id(1), "averageOrder", .formula), height: 20)
        light.writing = FormulaWriting(FormulaCell(id(1), "averageOrder", .formula), height: 20)
        light.writing = FormulaWriting(FormulaCell(id(1), "averageOrder", .formula), height: 40)
        light.writing = nil
        expectEqual(told.map(\.0), [id(1), id(1), id(1)], "and not for what is as it was")
        expectEqual(told.map(\.1), [20, 40, nil])
        light.writing = FormulaWriting(FormulaCell(id(10), "averageOrder"), height: 20)
        light.writing = FormulaWriting(FormulaCell(id(11), "averageOrder"), height: 20)
        expectEqual(Set(told.suffix(2).map(\.0)), [id(10), id(11)], "one left for another: both")
    },
    test("an answer's box is filled and what was read for it outlined, the fainter the further") {
        let answer = FormulaMarkLook(FormulaMark(.answer)), read = FormulaMarkLook(FormulaMark(.read))
        expectEqual(answer.fill?.alpha, 1)
        expectEqual(answer.ink, CGColor(gray: 1, alpha: 1))
        expect(read.ink == nil, "what was read keeps its own ink")
        expectEqual(read.line.alpha, 1)
        expectEqual(FormulaMarkLook(FormulaMark(.read, strength: 0.7)).line.alpha, 0.7)
        expectEqual(FormulaMarkLook(FormulaMark(.read, strength: 0.1)).line.alpha, 0.45, "never so faint that it can't be seen")
        let nothing = FormulaMarkLook(FormulaMark(.answer), isBlank: true)
        expect((nothing.fill?.alpha ?? 1) < 0.2 && nothing.lineWidth > 0 && nothing.ink == nil, "an answer that is nothing stays quiet")
        expectEqual(FormulaMarkLook(FormulaMark(.answer), isBlank: true, onDark: true).fill?.alpha, 1)
        expect(FormulaMarkLook(FormulaMark(.left)).fill == nil)
        // As bright on a dark ground as on paper.
        for (onDark, ground) in [(false, RGB(hex: 0xFFF9B1)), (true, RGB(hex: 0x1E1E1E))] {
            for part in [FormulaMark.Part.read, .trouble] {
                let line = try require(RGB(FormulaMarkLook(FormulaMark(part), onDark: onDark).line))
                expect(line.contrast(with: ground) >= 3, "\(part) on \(onDark ? "dark" : "paper"): \(line.contrast(with: ground))")
            }
        }
    },
    test("the box goes round the words, its line outside them") {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let cg = try require(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        FormulaMarkLook(FormulaMark(.read)).draw(around: CGRect(x: 10, y: 10, width: 40, height: 19), in: cg)
        let rep = NSBitmapImageRep(cgImage: try require(cg.makeImage()))
        @MainActor func alpha(_ x: Int, _ y: Int) -> Int { pixel(rep, at: CGPoint(x: x, y: y), scale: 1)[3] }
        expectEqual(alpha(30, 20), 33, "a wash inside")
        expectEqual(alpha(9, 20), 255, "the line just outside")
        expectEqual(alpha(30, 10), 255)
        expectEqual(alpha(7, 20), 0)
        expect((120...135).contains(alpha(51, 20)), "half a pixel of the line's one and a half")
    },
    test("what a formula reads stands out, and its functions, signs and numbers don't") {
        expectEqual(pieces("avg(orders.total)"), "avg([orders.total])")
        expectEqual(pieces("count(orders[not paid]) * 2"), "count([orders[not paid]]) * 2")
        expectEqual(pieces("if(average order > 50, \"red\", 'green')"), "if([average order] > 50, \"\"red\"\", \"'green'\")")
        expectEqual(pieces("{\"Acme\"}.region & yes"), "[{\"Acme\"}.region] & yes")
        expectEqual(pieces("today - placed"), "today - [placed]")
        expectEqual(pieces(""), "")
        let all = FormulaPiece.of("max(incoming.ends, 0) + days")
        expectEqual(all.map(\.text).joined(), "max(incoming.ends, 0) + days")
        expectEqual(all.compactMap { if case .reference(let range) = $0.part { range } else { nil } }, [4..<17, 24..<28])
    },
    test("a formula that doesn't read is told as far as it does, with what is wrong marked") {
        expectEqual(pieces("avg(orders.tot"), "avg([orders.tot]")
        expectEqual(pieces("placed by. + not me.total *"), "[placed by.] + not [me.total] *")
        expectEqual(pieces("if(paid, \"late"), "if([paid], \"late")
        let h = try shop(), key = FormulaNamesKey([id(1)])
        let slip = try require(h.formulas.problem(with: FormulaText("avg(ordrs.total)"), for: key))
        expectEqual(pieces("avg(ordrs.total)", problem: slip), "avg(![ordrs]![.total])")
        let late = try require(h.formulas.problem(with: FormulaText("sum(orders.total"), for: key))
        expectEqual(pieces("sum(orders.total", problem: late), "sum([orders.]![total]!")
    },
    test("the shapes a type's formula fills are those that say nothing of their own") {
        let h = try shop()
        h.settleFormulas()
        expectEqual(h.formulas.shapes(filledBy: id(1), "averageOrder"), [id(10), id(11)])
        expectEqual(h.formulas.shapes(filledBy: id(1), TintFormulas.kept), [id(11)], "Acme's color gave way to the type's")
        expectEqual(h.formulas.shapes(filledBy: id(2), "averageOrder"), [])
        h.type(12, in: "averageOrder", of: id(10))
        h.give("1 + 1", in: "unpaid", of: id(11))
        h.settleFormulas()
        expectEqual(h.formulas.shapes(filledBy: id(1), "averageOrder"), [id(11)])
        expectEqual(h.formulas.shapes(filledBy: id(1), "unpaid"), [id(10)])
    },
])
