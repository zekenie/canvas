import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import DetailPanel
import Formulas
import Foundation
import Geometry
import Queries
import Selection
import TestKit
import Titles
import Types
import Validation

// What a shape that is not a note says of its values: a frame's tab after its title, an arrow's pill, the foot of a card. Each value is a part of
// its shape, whose id is its `FormulaCell`: its words (the name quiet, a faint `=` where it is worked out, the value, what stands under it
// struck out), its place for whoever lights or writes it, the look it is lit in, a press that opens it, and ⌥Tab. The kinds are the tests' own:
// a pen (a box whose title is a tab, of types), a ledger (a card with a foot) and the bonds.

struct Pen: BoxShapeProps {
    static let kind: ShapeKind = "pen"
    static let properties = Properties<Pen> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor
struct PenDefinition {}

extension PenDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Pen>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.15, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
    }
}

struct PensPlugin: CanvasPlugin {
    var id: PluginID { "pens" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PenDefinition()) { pen in
            pen.title(placeholderInPill: "Pen")
            pen.titleTab { _, _ in TitleTabLook(surface: NSColor(white: 0.15, alpha: 1), edge: NSColor(white: 1, alpha: 0.2)) }
            pen.typeable(fillsFromWords: false)
        }
    }
}

struct Ledger: BoxShapeProps {
    static let kind: ShapeKind = "ledger"
    static let properties = Properties<Ledger> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    /// A shorter one has no room for its foot.
    static let leastWithFoot: CGFloat = 60
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor
struct LedgerDefinition {}

extension LedgerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Ledger>, in context: RenderContext) {
        context.cg.setFillColor(NSColor(white: 0.14, alpha: 1).cgColor)
        context.cg.fill(shape.frame)
        if shape.frame.height >= Ledger.leastWithFoot { context.valuesFoot(of: shape, in: shape.frame)?.draw(in: context.cg) }
    }
}

struct LedgersPlugin: CanvasPlugin {
    var id: PluginID { "ledgers" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(LedgerDefinition()) { ledger in
            ledger.title()
            ledger.typeable(fillsFromWords: false)
            ledger.valuesFoot { $0.frame.height < Ledger.leastWithFoot ? nil : $1.shapeContext.frame(of: $0) }
        }
    }
}

@MainActor private func plugins() -> [any CanvasPlugin] {
    [RowSlipsPlugin(), BondsPlugin(), QueriesPlugin(), TitleQueriesPlugin(), ValidationQueriesPlugin(), TypeQueriesPlugin(), FormulasPlugin(),
     TypeFormulasPlugin(), TypeFormulaRowsPlugin(), TypeFormulaElsewherePlugin(), PensPlugin(), LedgersPlugin(), PocketsPlugin()]
}

@MainActor private func harness() throws -> EditorHarness {
    let h = try EditorHarness(plugins: typePlugins() + plugins())
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 400))
    return h
}

/// Until every answer stands.
@MainActor private func settle(_ editor: CanvasEditor) {
    for _ in 0..<50 where editor.formulas?.isBusy == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
}

extension CanvasEditor {
    /// A pen, titled, of these types, holding these values.
    @discardableResult
    fileprivate func addPen(_ title: String?, of types: [ShapeID] = [], _ values: JSONObject = [:], at origin: CGPoint = CGPoint(x: 100, y: 100),
                            width: CGFloat = 400, height: CGFloat = 200) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pen(CGRect(origin: origin, size: CGSize(width: width, height: height)))))
        record[TitleProperty.self] = title
        if !types.isEmpty { record[IsAProperty.self] = types.map(TypeLink.init) }
        if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
        transact { $0.insert(record) }
        return record.id
    }

    @discardableResult
    fileprivate func addLedger(_ title: String?, _ values: JSONObject = [:], at origin: CGPoint = CGPoint(x: 100, y: 100), width: CGFloat = 400) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Ledger(CGRect(origin: origin, size: CGSize(width: width, height: 200)))))
        record[TitleProperty.self] = title
        if !values.isEmpty { record[FieldValuesProperty.self] = FieldValues(values) }
        transact { $0.insert(record) }
        return record.id
    }

    fileprivate func setValues(_ id: ShapeID, _ values: JSONObject) {
        transact { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(values) } }
    }

    /// A shape's tab, as it is laid out.
    fileprivate func tab(of id: ShapeID) -> AdornmentFrame? {
        adornmentFrames(of: id).first { $0.adornment == .of(TitleTab.self) }
    }
}

/// The foot of a ledger: 30 tall along the bottom of its card, which has no border.
private func foot(of card: CGRect) -> CGRect { CGRect(x: card.minX, y: card.maxY - 30, width: card.width, height: 30) }

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

/// The shapes something was asked of, in order.
@MainActor private final class Asked {
    var shapes: [ShapeID] = []
}

/// What a press on a value opened: the editor says every cell it is asked to open, and takes it.
@MainActor private final class Opened {
    var openings: [FormulaOpening] = []
    var stepped: [Int] = []
}

@MainActor private func listening(_ editor: CanvasEditor) -> Opened {
    let opened = Opened()
    editor.formulaLight?.opens = { opening in
        opened.openings.append(opening)
        return true
    }
    editor.formulaLight?.steps = { offset in
        opened.stepped.append(offset)
        return true
    }
    return opened
}

@MainActor let elsewhereTabTests = Suite("A frame's tab says its values", [
    test("after its title, in a line: each value a part named as it reads, its name a place of its own, and nothing of it on a shape that holds none or zoomed out") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", ["cost": .number(1480), "owner": .string("Dana")])
        let bare = h.editor.addPen("Empty", at: CGPoint(x: 100, y: 400))
        let tab = try require(h.editor.tab(of: pen))
        expectEqual(tab.label.text, "Sprint 12")
        expectEqual(tab.parts.map(\.spoken), ["cost, 1480", "owner, Dana"])
        expectEqual(tab.parts.map(\.id), [AdornmentPartID(FormulaCell(pen, "cost")), AdornmentPartID(FormulaCell(pen, "owner"))])
        let cost = tab.parts[0]
        expectEqual(cost.words.map(\.text), ["cost", "1480"])
        expectEqual(cost.words.map(\.ink), [.name, .value])
        expectEqual(cost.words[0].id, AdornmentPartID(FormulaCell(pen, "cost", .name)), "a value's own name is a place of its own")
        expectEqual(h.editor.tab(of: bare)?.parts.count, 0, "none to say")
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expectEqual(h.editor.tab(of: pen)?.parts.count, 0, "zoomed out the title alone")
    },
    test("a value worked out says a faint `=`; one typed over a formula's says what the formula came to, struck out beside it, which is a place too") {
        let h = try harness()
        let type = h.editor.addSlipType(#"{"type": "object", "properties": {"x": {"type": "number", "x-canvas-formula": "2 * 12"}}}"#, title: "Probe")
        let pen = h.editor.addPen("Sprint 12", of: [type])
        settle(h.editor)
        var tab = try require(h.editor.tab(of: pen))
        expectEqual(tab.parts.map(\.spoken), ["x, 24, worked out"])
        expectEqual(tab.parts[0].words.map(\.text), ["x", "=", "24"])
        expectEqual(tab.parts[0].words.map(\.ink), [.name, .mark, .value])
        expectEqual(tab.parts[0].words[0].id, nil, "a name a type gives is changed at the type")
        h.editor.setValues(pen, ["x": .number(50)])
        settle(h.editor)
        tab = try require(h.editor.tab(of: pen))
        expectEqual(tab.parts.map(\.spoken), ["x, 50, typed over 24"])
        expectEqual(tab.parts[0].words.map(\.text), ["x", "50", "24"])
        expectEqual(tab.parts[0].words.map(\.ink), [.name, .value, .struck])
        expectEqual(tab.parts[0].words[2].id, AdornmentPartID(FormulaCell(pen, "x", .covered)))
    },
    test("what doesn't fit is `+n ›`, which opens the panel's values; the title is never cut for a value") {
        let h = try harness()
        let values: JSONObject = ["cost": .number(1480), "hours": .number(12), "owner": .string("Dana Whitfield"), "stage": .string("review")]
        let pen = h.editor.addPen("Sprint 12", values, width: 260)
        let tab = try require(h.editor.tab(of: pen))
        let more = try require(tab.parts.last)
        expectEqual(more.isMore, true)
        let shown = tab.parts.filter { !$0.isMore }
        expectEqual(more.spoken, "\(values.count - shown.count) more")
        expectEqual(tab.label.text, "Sprint 12", "whole")
        expect(tab.rect.maxX <= 100 + 260 - 4 + 0.01, "inside the edge")
        let narrow = h.editor.addPen("A longer title than the pen is wide", values, at: CGPoint(x: 100, y: 400), width: 120)
        expectEqual(h.editor.tab(of: narrow)?.parts.count, 0, "a title cut short is not cut shorter for values, which have no room")
        h.editor.selection = nil
        let opened = listening(h.editor)
        h.editor.selection = pen
        let part = try require(h.editor.shapeParts(of: pen).first { $0.title.hasSuffix(" more") })
        part.press(h.editor)
        expectEqual(opened.openings.count, 0, "it opens no value")
        expectEqual(h.editor.selection, pen)
        expectEqual(h.editor.detailPanel?.chosenTab(for: Pen.kind), .of(TypesTab.self), "the panel's values")
    },
    test("each stands somewhere, for whoever lights or writes it: the value, a name of its own, what is struck out, and where the next goes after the tab, at the zoom shown") {
        let h = try harness()
        let type = h.editor.addSlipType(#"{"type": "object", "properties": {"x": {"type": "number", "x-canvas-formula": "2 * 12"}}}"#, title: "Probe")
        let pen = h.editor.addPen("Sprint 12", of: [type], ["cost": .number(1480)])
        settle(h.editor)
        h.editor.setValues(pen, ["cost": .number(1480), "x": .number(50)])
        settle(h.editor)
        let tab = try require(h.editor.tab(of: pen))
        @MainActor func places() throws -> [FormulaPlace] { h.editor.formulaPlaces(of: try require(h.editor.document[pen])) }
        let found = try places()
        expectEqual(found.map { "\($0.slot):\($0.content)" }.sorted(), [":new", "cost:name", "cost:value", "x:covered", "x:value"])
        for place in found where place.content != .new { expect(tab.rect.insetBy(dx: -4, dy: -4).contains(place.rect), "\(place.slot) \(place.content) on the tab") }
        let new = try require(found.first { $0.content == .new })
        expectEqual(new.slot, "")
        expect(new.rect.minX >= tab.rect.maxX, "after the tab: nothing in it moves")
        expectEqual(new.rect.height, tab.rect.height)
        expectEqual(found.first { $0.slot == "cost" && $0.content == .value }?.wordsSize, 11)
        h.editor.camera = Camera(origin: .zero, zoom: 0.5)
        expectEqual(try places().first { $0.slot == "cost" && $0.content == .value }?.wordsSize, 22, "a tab keeps its size on screen")
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expectEqual(try places().count, 0, "none zoomed out")
    },
    test("a name and a value are cut where a line gives one no more than a pill has, and said whole: the next value is never pushed off by a long one") {
        let h = try harness()
        let long = String(repeating: "word ", count: 12).trimmingCharacters(in: .whitespaces), name = "a name with more letters than fit"
        let pen = h.editor.addPen("Sprint 12", [name: .string(long)], width: 700)
        let part = try require(h.editor.tab(of: pen)?.parts.first)
        expectEqual(part.words.map(\.text.count), [24, 24])
        expect(part.words.allSatisfy { $0.text.hasSuffix("…") }, "\(part.words.map(\.text))")
        expectEqual(part.spoken, "\(name), \(long)")
    },
    test("a formula left half written says its `=` and what was typed, quiet; one with no name yet, an amber `name` where the name goes and what was typed") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", width: 700)
        let writer = try require(h.editor.fieldWriter)
        writer.put([pen: HeldValue(formula: KeptFormula(draft: "sum(cost"))], as: "total")
        writer.put([pen: HeldValue(formula: KeptFormula(draft: "180"))], as: "")
        settle(h.editor)
        let parts = try require(h.editor.tab(of: pen)).parts
        let total = try require(parts.first { $0.id == AdornmentPartID(FormulaCell(pen, "total")) })
        expectEqual(total.words.map(\.text), ["total", "=", "sum(cost"])
        expectEqual(total.words.map(\.ink), [.name, .mark, .name])
        expectEqual(total.spoken, "total, a formula left half written, sum(cost")
        let nameless = try require(parts.first { $0.id == AdornmentPartID(FormulaCell(pen, "")) })
        expectEqual(nameless.words.map(\.text), ["name", "180"])
        expectEqual(nameless.words.map(\.ink), [.missing, .value])
        expectEqual(nameless.words[0].id, AdornmentPartID(FormulaCell(pen, "", .name)), "its name is a place: where one is given it")
        expectEqual(nameless.spoken, "name, 180")
    },
    test("a frame with no room for a tab has a place for its next value all the same, where its tab would begin") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", width: 34, height: 40)
        expect(h.editor.tab(of: pen) == nil, "no tab")
        let place = try require(h.editor.formulaPlaces(of: try require(h.editor.document[pen])).first)
        expectEqual(place.content, .new)
        expectEqual(place.rect.origin, CGPoint(x: 110, y: 91))
        expectEqual(place.rect.height, 18)
        h.editor.camera = Camera(origin: .zero, zoom: 2)
        expectEqual(h.editor.formulaPlaces(of: try require(h.editor.document[pen])).first?.wordsSize, 5.5, "as large on screen at every zoom")
    },
    test("an answer that is a shape is said by its title, and again when the shape is renamed: on a tab, along a foot and in a pill") {
        let h = try harness()
        let slip = h.editor.addSlip("", at: CGPoint(x: 40, y: 600))
        h.editor.transact { $0.update(slip) { $0[TitleProperty.self] = "Dana" } }
        let pen = h.editor.addPen("Sprint 12"), ledger = h.editor.addLedger("Types", at: CGPoint(x: 600, y: 100)), bond = h.editor.addBond(pen, ledger)
        let writer = try require(h.editor.fieldWriter)
        for id in [pen, ledger, bond] { writer.put([id: HeldValue(formula: KeptFormula(FormulaText("first({row-slip})")))], as: "owner") }
        settle(h.editor)
        @MainActor func said() -> [String] { [pen, ledger, bond].flatMap { h.editor.shapeParts(of: $0).map(\.title) } }
        expectEqual(said(), Array(repeating: "owner, Dana, worked out", count: 3))
        h.editor.transact { $0.update(slip) { $0[TitleProperty.self] = "Kofi" } }
        settle(h.editor)
        expectEqual(said(), Array(repeating: "owner, Kofi, worked out", count: 3))
    },
    test("a type's field given another label is said so at once by every shape of it: on a tab, along a foot and in a pill") {
        let h = try harness()
        let type = h.editor.addSlipType(#"{"type": "object", "properties": {"spent": {"type": "number"}}}"#, title: "Purchase", at: CGPoint(x: 40, y: 600))
        let pen = h.editor.addPen("Sprint 12"), ledger = h.editor.addLedger("Types", at: CGPoint(x: 600, y: 100)), bond = h.editor.addBond(pen, ledger)
        h.editor.transact { transaction in
            for id in [pen, ledger, bond] {
                transaction.update(id) {
                    $0[IsAProperty.self] = [TypeLink(type)]
                    $0[FieldValuesProperty.self] = FieldValues(["spent": .number(12)])
                }
            }
        }
        // Beside the chip of the type, the one value.
        @MainActor func said() -> [String] { [pen, ledger, bond].flatMap { h.editor.shapeParts(of: $0).map(\.title).filter { $0 != "Purchase" } } }
        expectEqual(said(), Array(repeating: "spent, 12", count: 3))
        expect(try require(h.editor.fieldDefiner).renameField("spent", to: "Cost so far", in: type))
        expectEqual(said(), Array(repeating: "Cost so far, 12", count: 3))
        h.editor.undo()
        expectEqual(said(), Array(repeating: "spent, 12", count: 3))
    },
    test("a value is lit by its mark, in the look of a value an answer was worked out from, and nothing else is drawn") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", ["cost": .number(1480), "owner": .string("Dana")])
        let size = CGSize(width: 800, height: 400)
        let before = renderBitmap(h.editor, size: size)
        let cell = FormulaCell(pen, "owner")
        h.editor.formulaLight?.marks = [cell: FormulaMark(.answer)]
        let after = renderBitmap(h.editor, size: size)
        let part = try require(h.editor.tab(of: pen)?.parts.first { $0.id == AdornmentPartID(cell) })
        let box = h.editor.camera.toView(part.rect)
        expect(changedPixels(before, after, in: box.insetBy(dx: -2, dy: -2).integral) > 100, "its box")
        expectEqual(changedPixels(before, after, in: CGRect(origin: .zero, size: size)) - changedPixels(before, after, in: box.insetBy(dx: -2, dy: -2).integral), 0, "nowhere else")
        let inside = pixel(after, at: CGPoint(x: box.minX + 1, y: box.midY))
        expect(abs(inside[0] - 140) < 12 && abs(inside[1] - 33) < 12 && abs(inside[2] - 164) < 12, "purple: \(inside)")
    },
    test("a value that lands on one of 1,000 frames makes that one's tab again and no other's, and a frame drawn again makes none") {
        let asked = Asked()
        // Asked before Types' for what follows a title, it follows none: it only notes whose tab is made.
        let notes = Contributor(id: "notes-tabs") { r in
            r.forShapes(holding: FieldValuesProperty.self) { valued in
                valued.titleTabFollowers { record, _ in
                    asked.shapes.append(record.id)
                    return nil
                }
            }
        }
        let h = try EditorHarness(plugins: typePlugins() + [notes] + plugins())
        h.editor.viewportDidResize(to: CGSize(width: 1600, height: 1000))
        var pens: [ShapeID] = []
        h.editor.transact { transaction in
            for index in 0..<1_000 {
                let origin = CGPoint(x: CGFloat(index % 40) * 110, y: CGFloat(index / 40) * 110)
                var record = AnyShapeRecord(ShapeRecord(id: ShapeID(), Pen(CGRect(origin: origin, size: CGSize(width: 100, height: 60)))))
                record[TitleProperty.self] = "P\(index)"
                record[FieldValuesProperty.self] = FieldValues(["n": .number(Double(index))])
                transaction.insert(record)
                pens.append(record.id)
            }
        }
        let writer = try require(h.editor.fieldWriter), size = CGSize(width: 1600, height: 1000)
        writer.put([pens[0]: HeldValue(formula: KeptFormula(FormulaText("n + 1")))], as: "next")
        writer.put([pens[1]: HeldValue(formula: KeptFormula(FormulaText("first({pen[title=P0]}).n + 1")))], as: "next")
        h.editor.camera = Camera(origin: .zero, zoom: 0.4)
        settle(h.editor)
        _ = renderBitmap(h.editor, size: size)
        expect(Set(asked.shapes).count > 900, "each drawn once: \(Set(asked.shapes).count)")
        asked.shapes = []
        _ = renderBitmap(h.editor, size: size)
        expectEqual(asked.shapes, [], "drawn again, none is made again")
        h.editor.setValues(pens[0], ["n": .number(41)])
        settle(h.editor)
        _ = renderBitmap(h.editor, size: size)
        expectEqual(Set(asked.shapes), [pens[0], pens[1]], "the one written, and the one whose answer read it")
    },
])

@MainActor let elsewherePressTests = Suite("A value said elsewhere, pressed and reached by keys", [
    test("a press on a value, released, opens it where it stands, the shape selected; a drag from it moves the shape and opens nothing") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", ["cost": .number(1480), "owner": .string("Dana")])
        let opened = listening(h.editor)
        let tab = try require(h.editor.tab(of: pen))
        let cost = try require(tab.parts.first { $0.id == AdornmentPartID(FormulaCell(pen, "cost")) })
        h.move(to: cost.rect.center)
        expectEqual(h.editor.hoveredPart?.id.base as? FormulaCell, FormulaCell(pen, "cost"), "the pointer on it says so")
        h.click(at: cost.rect.center)
        expectEqual(opened.openings.map(\.cell), [FormulaCell(pen, "cost")])
        expectEqual(opened.openings.first?.part, .value)
        expectEqual(h.editor.selection, pen)
        h.click(at: tab.parts[0].words[0].rect.center)
        expectEqual(opened.openings.last?.cell, FormulaCell(pen, "cost", .name), "its name: another place")
        h.click(at: CGPoint(x: tab.rect.minX + 3, y: tab.rect.midY))
        expectEqual(opened.openings.count, 2, "on the title: what it was")
        h.press(at: cost.rect.center)
        h.drag(to: CGPoint(x: cost.rect.midX + 30, y: cost.rect.midY + 40))
        h.release()
        expectEqual(opened.openings.count, 2, "nothing opened by a drag")
        expectEqual(h.editor.document[pen]?.box?.origin, CGPoint(x: 130, y: 140), "the shape moved")
    },
    test("every value is a part of its shape (⌥Tab), named as its line says it: Return opens it, ← and → go over the names its formula reads, Tab goes on to the next") {
        let h = try harness()
        let pen = h.editor.addPen("Sprint 12", ["cost": .number(1480), "owner": .string("Dana")])
        let opened = listening(h.editor)
        h.editor.selection = pen
        expectEqual(h.editor.shapeParts(of: pen).map(\.title), ["cost, 1480", "owner, Dana"])
        h.editor.focusAdjacentPart(.next)
        expectEqual(h.editor.focusedPart?.title, "cost, 1480")
        expect(h.editor.pressFocusedPart())
        expectEqual(opened.openings.map(\.cell), [FormulaCell(pen, "cost")])
        let closed = try require(opened.openings.first).closed
        closed(.tabbed(back: false))
        expectEqual(h.editor.focusedPart?.title, "owner, Dana", "the keyboard goes on")
        closed(.tabbed(back: true))
        expectEqual(h.editor.focusedPart?.title, "cost, 1480", "and back")
        closed(.kept)
        expectEqual(h.editor.focusedPart?.title, "cost, 1480", "kept: it stays where it was")
        let focused = try require(h.editor.focusedPart)
        expectEqual(focused.adjust?(h.editor, PartStep(direction: CGPoint(x: 1, y: 0))), true)
        expectEqual(focused.adjust?(h.editor, PartStep(direction: CGPoint(x: -1, y: 0))), true)
        expectEqual(focused.adjust?(h.editor, PartStep(direction: CGPoint(x: 0, y: 1))), false, "↑ and ↓ are the shape's")
        expectEqual(opened.stepped, [1, -1])
        expectEqual(h.editor.focusedPart?.rect, try require(h.editor.tab(of: pen)?.parts.first).rect, "its ring goes round the value")
    },
])

@MainActor let elsewherePillTests = Suite("An arrow's pill says its values", [
    test("an arrow of no relationship says the first of its values in a pill of its own, and `+n ›` for the rest; a relationship's value is a part of the pill that is a button") {
        let h = try harness()
        let a = h.editor.addSlip("A", at: CGPoint(x: 100, y: 100)), b = h.editor.addSlip("B", at: CGPoint(x: 600, y: 100))
        let bond = h.editor.addBond(a, b)
        @MainActor func pill() -> AdornmentFrame? { h.editor.adornmentFrames(of: bond).first { $0.adornment == .of(ValuesPill.self) } }
        expectEqual(pill() == nil, true, "nothing to say")
        h.editor.setValues(bond, ["hours": .number(4)])
        var frame = try require(pill())
        expectEqual(frame.parts.map(\.spoken), ["hours, 4"])
        expectEqual(frame.parts[0].words.map(\.ink), [.name, .value])
        expect(frame.label.tint != nil, "gray")
        expectEqual(frame.parts[0].wordsSize, 11, "in the arrow's own units, as its words are")
        h.editor.setValues(bond, ["hours": .number(4), "stops": .number(2), "tolls": .number(12)])
        frame = try require(pill())
        expectEqual(frame.parts.map(\.spoken), ["hours, 4", "2 more"])
        expectEqual(frame.parts.last?.isMore, true)
        let places = h.editor.formulaPlaces(of: try require(h.editor.document[bond]))
        expect(places.contains { $0.slot == "hours" && $0.content == .value }, "a place for each: \(places)")
        expectEqual(places.first { $0.content == .new }?.rect, frame.rect, "and where the next goes: on its pill")
        let opened = listening(h.editor)
        h.click(at: try require(frame.parts.first).rect.center)
        expectEqual(opened.openings.map(\.cell), [FormulaCell(bond, "hours")])
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expectEqual(h.editor.adornmentFrames(of: bond).count, 0, "no pill zoomed out, as none")
    },
    test("with no value to say it has a place for the next all the same: the middle of its line") {
        let h = try harness()
        let a = h.editor.addSlip("A", at: CGPoint(x: 100, y: 100)), b = h.editor.addSlip("B", at: CGPoint(x: 600, y: 300))
        let bond = h.editor.addBond(a, b), line = try require(h.editor.shapeContext.geometry(of: bond)).outline
        let bare = try require(h.editor.formulaPlaces(of: try require(h.editor.document[bond])).first)
        expectEqual(bare.content, .new)
        expectClose(bare.rect.midX, (line[0].x + line[1].x) / 2, within: 0.01)
        expectClose(bare.rect.midY, (line[0].y + line[1].y) / 2, within: 0.01)
    },
])

@MainActor let elsewhereRelationshipTests = Suite("A relationship's pill says its first value", [
    test("the first with something in it, the fields of its types before its own, and one of its own where they have none; as a line says it") {
        let h = try harness()
        let a = h.editor.addSlip("A", at: CGPoint(x: 100, y: 100)), b = h.editor.addSlip("B", at: CGPoint(x: 600, y: 100))
        let type = h.editor.addSlipType(#"{"type": "object", "properties": {"role": {"type": "string"}}}"#, title: "Works on", at: CGPoint(x: 40, y: 600))
        h.editor.transact { $0.update(type) { $0[RelationshipProperty.self] = true } }
        let bond = h.editor.addBond(a, b, of: [type])
        @MainActor func pill() throws -> AdornmentFrame { try require(h.editor.adornmentFrames(of: bond).first { $0.adornment == .of(RelationshipPill.self) }) }
        expectEqual(try pill().parts.count, 0, "none")
        h.editor.setValues(bond, ["hours": .number(4)])
        expectEqual(try pill().parts.map(\.id), [AdornmentPartID(FormulaCell(bond, "hours"))], "one of its own")
        expectEqual(try pill().label.note, "4")
        expectEqual(try pill().parts.first?.spoken, "hours, 4")
        h.editor.setValues(bond, ["hours": .number(4), "role": .string("Lead")])
        expectEqual(try pill().label.note, "Lead", "its type's field first")
        let writer = try require(h.editor.fieldWriter)
        h.editor.setValues(bond, [:])
        writer.put([bond: HeldValue(formula: KeptFormula(FormulaText("2 * 12")))], as: "cost")
        settle(h.editor)
        expectEqual(try pill().label.note, "= 24")
        expectEqual(try pill().parts.first?.spoken, "cost, 24, worked out")
        expect(h.editor.formulaPlaces(of: try require(h.editor.document[bond])).contains { $0.slot == "cost" && $0.content == .value }, "and has a place, to be lit and opened")
    },
])

@MainActor let elsewhereFootTests = Suite("A card says its values along its foot", [
    test("under its picture: 30 tall, 12 in from the edge, each value a part, the picture fitted above, and the same in no kind that opted out") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133), "lines": .number(28649)])
        let card = try require(h.editor.document[ledger]?.box)
        let strip = foot(of: card)
        h.editor.selection = ledger
        let parts = h.editor.shapeParts(of: ledger)
        expectEqual(parts.map(\.title), ["files, 133", "lines, 28,649"])
        for part in parts { expect(strip.contains(part.rect), "\(part.title) in the foot: \(part.rect)") }
        expect(parts[0].rect.minX >= card.minX + 12 - 4 && parts[1].rect.minX > parts[0].rect.maxX, "from 12 in, in order")
        let places = h.editor.formulaPlaces(of: try require(h.editor.document[ledger]))
        expectEqual(places.map { "\($0.slot):\($0.content)" }.sorted(), [":new", "files:name", "files:value", "lines:name", "lines:value"], "a place each for the value and its own name, and the next value's")
        expectEqual(places.first?.wordsSize, 13)
        let after = try require(places.last)
        expect(after.rect.minX > parts[1].rect.maxX, "past the last")
    },
    test("drawn in the card's own units, lit by its mark; a card with none to say has no foot") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types")
        let size = CGSize(width: 800, height: 400)
        let plain = renderBitmap(h.editor, size: size)
        h.editor.setValues(ledger, ["files": .number(133), "lines": .number(28649)])
        let drawn = renderBitmap(h.editor, size: size)
        let strip = foot(of: try require(h.editor.document[ledger]?.box))
        expect(changedPixels(plain, drawn, in: strip) > 200, "its words")
        expectEqual(changedPixels(plain, drawn, in: CGRect(origin: .zero, size: size)) - changedPixels(plain, drawn, in: strip), 0, "nowhere else")
        let cell = FormulaCell(ledger, "files")
        h.editor.formulaLight?.marks = [cell: FormulaMark(.read)]
        let lit = renderBitmap(h.editor, size: size)
        let place = try require(h.editor.formulaPlace(of: cell))
        expect(changedPixels(drawn, lit, in: place.insetBy(dx: -3, dy: -3).integral) > 60, "its box")
        expectEqual(h.editor.selection == nil, true)
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        expectEqual(h.editor.formulaPlaces(of: try require(h.editor.document[ledger])).count, 0, "none zoomed out")
    },
    test("a card with no room for its foot says none of its values: no part of it, no place for one, till it has the room again") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133)])
        @MainActor func said() throws -> (parts: Int, places: Int) {
            (h.editor.shapeParts(of: ledger).filter { $0.title.hasPrefix("files") }.count, h.editor.formulaPlaces(of: try require(h.editor.document[ledger])).count)
        }
        h.editor.selection = ledger
        let whole = try said()
        expect(whole.parts == 1 && whole.places > 0, "\(whole)")
        h.editor.transact { $0.update(ledger, as: Ledger.self) { $0.props.frame.size.height = 40 } }
        expect(try said() == (0, 0))
        h.editor.transact { $0.update(ledger, as: Ledger.self) { $0.props.frame.size.height = 200 } }
        expect(try said() == whole)
    },
    test("its words are said again when they change while it isn't looked at: on a board not shown, and where the file is put in place") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133)]), pocket = h.add(Pocket(CGRect(x: 600, y: 100, width: 100, height: 100)))
        expectEqual(h.editor.shapeParts(of: ledger).map(\.title), ["files, 133"])
        let file = h.editor.file
        h.editor.setValues(ledger, ["files": .number(134)])
        expectEqual(h.editor.shapeParts(of: ledger).map(\.title), ["files, 134"])
        h.editor.showBoard(BoardID(owner: pocket))
        h.editor.transact(on: .root) { $0.update(ledger) { $0[FieldValuesProperty.self] = FieldValues(["files": .number(135)]) } }
        h.editor.showBoard(.root)
        expectEqual(h.editor.shapeParts(of: ledger).map(\.title), ["files, 135"], "another board shown")
        h.editor.replaceFile(with: file)
        expectEqual(h.editor.shapeParts(of: ledger).map(\.title), ["files, 133"], "the file put in place")
    },
    test("its words are set once and laid out once for a width: a drag, a pan and another shape's commit leave them") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133), "lines": .number(28649)])
        h.editor.selection = ledger
        let first = h.editor.shapeParts(of: ledger).map(\.rect)
        h.editor.transact { $0.update(ledger) { $0.box = $0.box?.offsetBy(dx: 50, dy: 20) } }
        expectEqual(h.editor.shapeParts(of: ledger).map(\.rect), first.map { $0.offsetBy(dx: 50, dy: 20) }, "they go with the card")
        h.editor.transact { $0.update(ledger) { $0.box?.size.width = 130 } }
        expectEqual(h.editor.shapeParts(of: ledger).map(\.title), ["files, 133", "1 more"], "a narrower one says fewer")
    },
    test("what stands for the rest is pressed on the card too, and a press beside it is the card's") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133), "lines": .number(28649)], width: 100)
        h.editor.selection = ledger
        let rest = try require(h.editor.shapeParts(of: ledger).first).rect
        h.editor.selection = nil
        h.click(at: CGPoint(x: 150, y: 150))
        expectEqual(h.editor.selection, ledger)
        expect(h.editor.detailPanel?.chosenTab(for: Ledger.kind) != .of(TypesTab.self), "the card's press")
        h.wait(1_000)
        h.click(at: rest.center)
        expectEqual(h.editor.detailPanel?.chosenTab(for: Ledger.kind), .of(TypesTab.self), "the panel's values")
    },
    test("a card too narrow for its first value says `+2 ›` alone, and a press on it opens the panel's values") {
        let h = try harness()
        let ledger = h.editor.addLedger("Types", ["files": .number(133), "lines": .number(28649)], width: 100)
        h.editor.selection = ledger
        let parts = h.editor.shapeParts(of: ledger)
        expectEqual(parts.map(\.title), ["2 more"])
        let opened = listening(h.editor)
        h.editor.focusAdjacentPart(.next)
        expect(h.editor.pressFocusedPart())
        expectEqual(opened.openings.count, 0)
        expectEqual(h.editor.detailPanel?.chosenTab(for: Ledger.kind), .of(TypesTab.self))
    },
])
