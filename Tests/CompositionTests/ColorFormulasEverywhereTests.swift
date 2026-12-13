import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Clipboard
import Colors
import Formulas
import Foundation
import Geometry
import LanguageModels
import Mentions
import Palette
import Queries
import References
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// Where a color's formula has to hold: a picture of the file, a copy into another file, each writer of a type's schema, a pill that stands
// for a shape it colors, and a file of ten thousand.

@MainActor private struct Sheet {
    let editor: CanvasEditor
    let model: ScriptedLanguageModel
    let scheduler = ManualScheduler()

    init(pasteboard: NSPasteboard? = nil, _ script: String? = nil) throws {
        model = ScriptedLanguageModel()
        let pasteboard = pasteboard ?? NSPasteboard.withUniqueName()
        editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: model)
        if let script { try draw(script) }
    }

    func draw(_ script: String) throws {
        _ = try drawnInProcess(script, on: editor)
        settle()
    }

    func settle() {
        scheduler.advance(by: .seconds(1))
        _ = spinRunLoop(until: { editor.formulas?.isBusy != true }, timeout: 20)
    }

    func id(_ title: String) throws -> ShapeID { try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, title).id }
    func color(_ title: String) throws -> ShapeColor? { try require(editor.colors).color(of: try require(editor.document[try id(title)])) }
    func schema(_ title: String) throws -> String { try require(editor.document[try id(title)]?[TypeSchemaProperty.self]?.text) }
    func formula(_ title: String) throws -> String? { editor.fieldDefiner?.formula(ofField: "$color", in: try id(title)).formula?.text }
}

private let tasks = #"""
sticky-note "Task" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}}}" color: blue formulas: {"$color": "if(points > 4, 'red')"}
sticky-note "Big" below "Task" is: "Task" fieldValues: {"points": 8}
sticky-note "Small" right of "Big" is: "Task" fieldValues: {"points": 2}
"""#

@MainActor let colorFormulasEverywhereTests = Suite("Color formulas, everywhere", [
    test("a picture of a file draws the color a formula gives, worked out as it is drawn") {
        let sheet = try Sheet(tasks)
        let registry = try ShippedPlugins.registry(pasteboard: NSPasteboard.withUniqueName(), model: ScriptedLanguageModel())
        @MainActor func drawn(_ file: CanvasFile) throws -> (NSBitmapImageRep, CGPoint) {
            let picture = BoardPicture(file: file, registry: registry), size = picture.size(within: CGSize(width: 4_000, height: 4_000))
            let image = try require(picture.image(size: size, scale: 1, appearance: try require(NSAppearance(named: .aqua))))
            let region = try require(picture.framing(in: size)?.region)
            return (NSBitmapImageRep(cgImage: image), region.origin)
        }
        let one = try drawn(sheet.editor.file)
        let big = try sheet.id("Big")
        sheet.editor.transact("Points") { $0.update(big) { $0[FieldValuesProperty.self]?["points"] = 1 } }
        let other = try drawn(sheet.editor.file)
        @MainActor func changed(_ name: String) throws -> Int {
            changedPixels(one.0, other.0, in: try require(sheet.editor.frame(inFile: try sheet.id(name))).offsetBy(dx: -one.1.x, dy: -one.1.y))
        }
        expect(try changed("Big") > 10_000, "the paper, not a digit")
        expectEqual(try changed("Small"), 0)
    },
    test("a type and its shapes copied into another file are colored there as here; a color that file lacks is said there") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let here = try Sheet(pasteboard: pasteboard, tasks), there = try Sheet(pasteboard: pasteboard)
        expect(here.editor.defineColor(named: "Brand", value: RGB(hex: 0x336699)))
        try here.draw(#"sticky-note "Own" below "Small" formulas: {"$color": "'Brand'"}"#)
        expectEqual(try here.color("Own"), .named("Brand"))
        here.editor.selectedShapeIDs = here.editor.document.shapes.map(\.id)
        here.editor.copySelection()
        there.editor.paste()
        there.settle()
        expectEqual(try there.color("Big"), .named("red"))
        expectEqual(try there.color("Small"), .named("blue"))
        expectEqual(try there.formula("Task"), "if(points > 4, 'red')")
        expectEqual(try there.editor.document[there.id("Own")]?[FormulasProperty.self]?["$color"]?.formula?.text, "'Brand'")
    },
    test("a schema drawn whole, and one the model writes from new words, keep the color and the formula neither says") {
        let sheet = try Sheet(tasks)
        try sheet.draw(#"sticky-note "Task" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}, \"done\": {\"type\": \"boolean\"}}}""#)
        expect(try sheet.schema("Task").contains("done"))
        expectEqual(try sheet.formula("Task"), "if(points > 4, 'red')")
        expectEqual(try sheet.color("Task"), .named("blue"))
        expectEqual(try sheet.color("Big"), .named("red"))
        let task = try sheet.id("Task")
        sheet.model.queue(#"{"title": "Task", "type": "object", "properties": {"points": {"type": "number"}, "done": {"type": "boolean"}, "owner": {"type": "string"}}}"#)
        expect(sheet.editor.beginEditing(task))
        sheet.editor.transact("Typing") { $0.update(task, as: StickyNote.self) { $0.props.text = "a task: points, done, owner" } }
        sheet.editor.endEditing()
        sheet.settle()
        _ = spinRunLoop(until: { sheet.editor.typeSync?.status(of: task) == .idle && sheet.model.requests.count == 1 }, timeout: 5)
        expect(try sheet.schema("Task").contains("owner"))
        let asked = sheet.model.lastRequest.map { "\($0.messages)" } ?? ""
        expect(!asked.contains("$color") && !asked.contains("points > 4"), "what colors a type is no business of its words: \(asked)")
        expectEqual(try sheet.formula("Task"), "if(points > 4, 'red')")
        sheet.settle()
        expectEqual(try sheet.color("Task"), .named("blue"))
        expectEqual(try sheet.color("Big"), .named("red"))
        sheet.editor.undo()
        sheet.settle()
        expectEqual(try sheet.color("Big"), .named("red"))
    },
    test("a type built on another takes the color of one and the formula of the other, drawn either way round") {
        let sheet = try Sheet(#"""
        sticky-note "Work" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}}}" formulas: {"$color": "if(points > 4, 'red')"}
        sticky-note "Chore" right of "Work" is: "Work" schema: "{\"type\": \"object\", \"properties\": {}}" color: green
        sticky-note "Plain" below "Work" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}}}" color: purple
        sticky-note "Hot" right of "Plain" is: "Plain" schema: "{\"type\": \"object\", \"properties\": {}}" formulas: {"$color": "if(points > 4, 'red')"}
        sticky-note "Big chore" below "Plain" is: "Chore" fieldValues: {"points": 8}
        sticky-note "Small chore" right of "Big chore" is: "Chore" fieldValues: {"points": 1}
        sticky-note "Big hot" below "Big chore" is: "Hot" fieldValues: {"points": 8}
        sticky-note "Small hot" right of "Big hot" is: "Hot" fieldValues: {"points": 1}
        """#)
        expectEqual(try sheet.color("Big chore"), .named("red"), "the formula of the type it builds on")
        expectEqual(try sheet.color("Small chore"), .named("green"))
        expectEqual(try sheet.color("Big hot"), .named("red"))
        expectEqual(try sheet.color("Small hot"), .named("purple"), "the color of the type it builds on")
    },
    test("a reference's pill wears the color a formula gives its original, and follows it") {
        let sheet = try Sheet(tasks + "\n" + #"reference right of "Small" query: "[title=\"Big\"]""#)
        let pill = try require(sheet.editor.document.shapes.first { $0.kind == Reference.kind }).id
        sheet.editor.selectedShapeIDs = []
        let area = try require(sheet.editor.frame(inFile: pill)).insetBy(dx: -4, dy: -4)
        sheet.editor.camera = Camera(origin: CGPoint(x: area.minX - 100, y: area.minY - 100), zoom: 1)
        let pixels = sheet.editor.camera.toView(area)
        /// Whether the pill comes to have more pixels that lean one way than the other. What it stands for is looked up off the main
        /// thread, so it's drawn until it does.
        @MainActor func comes(toBeRed isRed: Bool) -> Bool {
            spinRunLoop(until: {
                sheet.settle()
                let image = renderBitmap(sheet.editor, size: CGSize(width: 1_400, height: 900))
                var red = 0, blue = 0
                for y in stride(from: Int(pixels.minY), to: Int(pixels.maxY), by: 2) {
                    for x in stride(from: Int(pixels.minX), to: Int(pixels.maxX), by: 2) {
                        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                        if color.redComponent > color.blueComponent + 0.05 { red += 1 }
                        if color.blueComponent > color.redComponent + 0.05 { blue += 1 }
                    }
                }
                return isRed ? red > 10 * max(blue, 10) : blue > 10 * max(red, 10)
            }, timeout: 20)
        }
        expect(comes(toBeRed: true), "red, as its original is")
        let big = try sheet.id("Big")
        sheet.editor.transact("Points") { $0.update(big) { $0[FieldValuesProperty.self]?["points"] = 1 } }
        expect(comes(toBeRed: false), "then the type's blue")
    },
    test("ten thousand notes recolored by one value are told of once each, in a moment") {
        let sheet = try Sheet(#"""
        sticky-note "Limit" formulas: {"most": "4"} fieldValues: {"cap": 4}
        sticky-note "Task" right of "Limit" schema: "{\"type\": \"object\", \"properties\": {\"points\": {\"type\": \"number\"}}}" color: blue formulas: {"$color": "if(points > sum({[title='Limit']}.cap), 'red')"}
        """#)
        let task = try sheet.id("Task"), limit = try sheet.id("Limit"), links = [TypeLink(task)]
        sheet.editor.transact("Many") { transaction in
            for index in 0 ..< 10_000 {
                var note = AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: CGFloat(index % 100) * 240, y: 600 + CGFloat(index / 100) * 240, width: 200, height: 200))))
                note[IsAProperty.self] = links
                note[FieldValuesProperty.self] = FieldValues(["points": 3])
                transaction.insert(note)
            }
        }
        sheet.settle()
        let notes = sheet.editor.document.shapes.filter { $0[IsAProperty.self]?.isEmpty == false }
        let book = try require(sheet.editor.colors)
        expectEqual(notes.count, 10_000)
        expect(notes.allSatisfy { book.color(of: $0) == .named("blue") })
        // As the answers land, a share at a time: each shape in one of them.
        var told: [Int] = []
        sheet.editor.formulas?.onChange { told.append($0.slots.values.count { $0.contains("$color") }) }
        let spent = threadCPUTime {
            sheet.editor.transact("Cap") { $0.update(limit) { $0[FieldValuesProperty.self]?["cap"] = 2 } }
            sheet.settle()
        }
        expect(notes.allSatisfy { book.color(of: $0) == .named("red") })
        expectEqual(told.reduce(0, +), 10_000, "each shape is told of once")
        expect(spent < .seconds(2), "\(spent)")
        // A frame asks only for the colors of what is in view, once the board is laid out.
        _ = renderBitmap(sheet.editor, size: CGSize(width: 800, height: 600))
        let frame = threadCPUTime { _ = renderBitmap(sheet.editor, size: CGSize(width: 800, height: 600)) }
        expect(frame < .milliseconds(500), "\(frame)")
    },
])
