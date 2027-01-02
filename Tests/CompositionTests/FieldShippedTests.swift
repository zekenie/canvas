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
import Locking
import Mentions
import Selection
import StickyNotes
import Subboards
import TestKit
import TextEditing
import Titles
import Types

// The field a value, a formula or a name is written in, in the shipped app, over each place that says values: a note's rows, a frame's tab,
// the foot of a subboard's card, an arrow's pill and a type's rows; and what ends it there that only the app has.

/// Where the pictures go, `WRITING_PICTURES`, beside those of FormulaFacesTests; nil: each is drawn in memory.
private let pictures: URL? = ProcessInfo.processInfo.environment["WRITING_PICTURES"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }

extension Story {
    /// Berlin and Prague, the line between them, which says its hours, and one of the Train type, which has a relation's pill; and a card
    /// with what it holds counted along its foot.
    static func journey() throws -> Story {
        let s = Story()
        for (title, nights, x) in [("Berlin", 3.0, 60.0), ("Prague", 2, 560), ("Vienna", 4, 1_010)] {
            s.add(title, StickyNote(frame: CGRect(x: x, y: 120, width: 190, height: 117), givenHeight: 117)) {
                $0[TitleProperty.self] = title
                $0[FieldValuesProperty.self] = FieldValues(["nights": .number(nights)])
            }
        }
        s.type(named: "Train", #"{"type": "object", "properties": {"hours": {"type": "number"}, "cost": {"type": "number"}}}"#, CGRect(x: 800, y: 480, width: 240, height: 120))
        let train = try s.id("Train")
        s.editor.transact { $0.update(train) { $0[RelationshipProperty.self] = true } }
        try s.arrow("Berlin", "Prague")
        try s.arrow("Prague", "Vienna")
        let (walk, ride) = (try s.id("Berlin → Prague"), try s.id("Prague → Vienna"))
        s.editor.transact {
            $0.update(walk) { $0[FieldValuesProperty.self] = FieldValues(["hours": 4]) }
            $0.update(ride) { $0[IsAProperty.self] = [TypeLink(train)]; $0[FieldValuesProperty.self] = FieldValues(["hours": 5, "cost": 30]) }
        }
        s.add("Types", Subboard(frame: CGRect(x: 100, y: 420, width: 300, height: 190))) {
            $0[TitleProperty.self] = "Types"
            $0[FieldValuesProperty.self] = FieldValues(["files": 133])
            $0[FormulasProperty.self] = ShapeFormulas(["lines": KeptFormula(FormulaText("28000 + 649", order: .labelsFirst))])
        }
        s.begin()
        return s
    }

    func place(_ title: String, _ slot: String, _ content: FormulaCell.Content = .value) throws -> FormulaPlace {
        let cell = FormulaCell(try id(title), slot, content)
        return try require(editor.formulaPlace(for: cell), "\(content) of \(slot) on \(title) stands nowhere")
    }

    func look(at center: CGPoint, zoom: CGFloat) {
        let size = editor.viewportSize
        editor.camera = Camera(origin: CGPoint(x: center.x - size.width / 2 / zoom, y: center.y - size.height / 2 / zoom), zoom: zoom)
        settle()
    }

    /// The field as it stands on the screen, and its text.
    func field() throws -> (text: EditingTextView, box: CGRect) {
        canvas.layoutSubtreeIfNeeded()
        let view = try require(editor.card?.view, "a field is open"), text = try require(window.firstResponder as? EditingTextView, "it has the keyboard")
        return (text, view.convert(view.bounds, to: canvas))
    }

    /// Where the first letter of the field stands on the screen.
    func firstLetter() throws -> CGRect {
        let text = try field().text, layout = try require(text.layoutManager), container = try require(text.textContainer)
        layout.ensureLayout(for: container)
        let rect = layout.boundingRect(forGlyphRange: NSRange(location: 0, length: 1), in: container)
        return text.convert(rect.offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y), to: canvas)
    }

    /// The window round a shape, in both appearances, at twice its size.
    func shoot(_ name: String, around title: String, margin: CGFloat = 60) throws {
        try shoot(name, area: editor.camera.toView(try require(editor.shapeContext.frame(of: try id(title)))).insetBy(dx: -margin, dy: -margin))
    }

    /// The window round a place on the board, 480 by 200 points.
    func shoot(_ name: String, at rect: CGRect) throws {
        let rect = editor.camera.toView(rect)
        try shoot(name, area: CGRect(x: rect.midX - 180, y: rect.midY - 80, width: 480, height: 200))
    }

    private func shoot(_ name: String, area: CGRect) throws {
        let area = area.intersection(canvas.bounds).integral
        // What a formula comes to is said once it is worked out.
        if editor.inPlaceWriting?.isWriting == true { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1)) }
        // What the pointer lit before the field was under it has gone.
        scheduler.advance(by: .seconds(1))
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            canvas.layoutSubtreeIfNeeded()
            let rep = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width * 2), pixelsHigh: Int(area.height * 2), bitsPerSample: 8,
                                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = area.size
            try require(window.appearance).performAsCurrentDrawingAppearance { canvas.cacheDisplay(in: area, to: rep) }
            guard let pictures else { continue }
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            try require(rep.representation(using: .png, properties: [:])).write(to: pictures.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
        }
        window.appearance = nil
    }
}

/// Who asks a document whether it may close.
private final class Asked: NSObject {
    var answer: Bool?
    @objc func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?) { answer = shouldClose }
}

/// A place that says values: whose, which, and how large its words are on screen at a zoom.
private struct Surface {
    let name: String
    let board: @MainActor () throws -> Story
    let title: String
    let slot: String
    var content = FormulaCell.Content.value
    let says: String
    let size: @Sendable (CGFloat) -> CGFloat
}

@MainActor private let surfaces: [Surface] = [
    Surface(name: "tab", board: Story.sprints, title: "Sprint 12", slot: "capacity", says: "22") { _ in 11 },
    Surface(name: "foot", board: Story.journey, title: "Types", slot: "files", says: "133") { 13 * $0 },
    Surface(name: "pill", board: Story.journey, title: "Berlin → Prague", slot: "hours", says: "4") { 11 * $0 },
    Surface(name: "relation", board: Story.journey, title: "Prague → Vienna", slot: "hours", says: "5") { 11 * $0 },
    Surface(name: "answer", board: Story.sprints, title: "Crash on save", slot: "points", says: "6") { 14 * $0 },
]

@MainActor let fieldShippedTests = Suite("The field over every place that says values, shipped", [
    test("on a tab, a foot, a pill, a relation's pill and an answer in a note, at every zoom they say values at, a press opens the field with its words on those there") {
        for surface in surfaces {
            for zoom: CGFloat in [0.36, 0.7, 1, 1.6, 5] {
                let s = try surface.board()
                defer { s.close() }
                // Twice: a tab is as large on screen at any zoom, so its values are elsewhere on the board once zoomed.
                for _ in 0..<2 {
                    guard let at = s.editor.formulaPlace(for: FormulaCell(try s.id(surface.title), surface.slot))?.rect else { break }
                    s.look(at: CGPoint(x: at.midX, y: at.midY + 100 / zoom), zoom: zoom)
                }
                if s.editor.formulaPlace(for: FormulaCell(try s.id(surface.title), surface.slot)) == nil {
                    expect(zoom < 0.5, "\(surface.name) says nothing at \(zoom)")
                    continue
                }
                let place = try s.place(surface.title, surface.slot), rect = s.editor.camera.toView(place.rect), said = "\(surface.name) at \(zoom)"
                expectClose(place.wordsSize * zoom, surface.size(zoom), within: 0.2)
                try s.click(surface.title, surface.slot)
                guard s.editor.card != nil else {
                    expect(false, "\(said): nothing opened at \(rect)")
                    continue
                }
                let (text, box) = try s.field()
                expectEqual(text.string, surface.says, said)
                expectEqual(text.selectedRange().length, (surface.says as NSString).length, "all of it selected: \(said)")
                let letter = try s.firstLetter(), padding = place.wordsInset * zoom
                expect(abs(letter.midY - rect.midY) <= 1.5, "\(said): its line at \(letter.midY), the words at \(rect.midY)")
                expect(letter.minX >= rect.minX + padding - 1.5 && letter.minX <= rect.maxX, "\(said): its words from \(letter.minX), those there from \(rect.minX + padding)")
                expect(s.editor.unobscuredViewport.insetBy(dx: 7.5, dy: 7.5).contains(box), said)
                s.type("7")
                s.press(.return)
                let now = try s.says(surface.title)
                expect(now.contains { $0.hasPrefix("\(surface.slot) 7") }, "\(said): \(now)")
                expect(s.editor.formulaLight?.writing == nil && s.editor.canUndo, said)
                s.editor.undo()
                s.settle()
                expect(!s.editor.canUndo, "one step: \(said)")
            }
        }
    },
    test("a name and the next value on each of them: typed over where it stands, and a line after the last") {
        for (board, title, slot) in [(Story.sprints, "Sprint 12", nil), (Story.journey, "Types", "files"), (Story.journey, "Berlin → Prague", "hours")] as [(@MainActor () throws -> Story, String, String?)] {
            let s = try board()
            defer { s.close() }
            if let slot {
                try s.click(title, slot, .name)
                s.type("count")
                s.press(.return)
                let now = try s.says(title)
                expect(now.contains { $0.hasPrefix("count ") }, "\(title): \(now)")
                s.out()
                expect(s.editor.formulaLight?.open(FormulaOpening(FormulaCell(try s.id(title), "", .new))) == true, title)
                s.type("cost 5")
                s.press(.return)
                s.out()
                expectEqual(try s.says(title).count, now.count + 1, title)
            } else {
                // A name its type gives is the type's to change.
                expect(s.editor.formulaPlace(for: FormulaCell(try s.id(title), "capacity", .name)) == nil)
            }
        }
    },
    test("@ in a value typed on each of them mentions a shape, and a name nothing has makes its note, which goes as the value is taken back") {
        for (board, title) in [(Story.sprints, "Sprint 12"), (Story.journey, "Types"), (Story.journey, "Berlin → Prague"), (Story.journey, "Berlin")] as [(@MainActor () throws -> Story, String)] {
            let s = try board()
            defer { s.close() }
            s.add("Ann", StickyNote(frame: CGRect(x: 60, y: 640, width: 190, height: 90), givenHeight: 90)) { $0[TitleProperty.self] = "Ann" }
            s.settle()
            let shape = try s.id(title), ann = MentionText([.mention(try s.id("Ann"), label: "Ann")]).stored
            @MainActor func held(_ name: String) -> JSONValue? { s.editor.shape(inFile: shape)?[FieldValuesProperty.self]?[name] }
            expect(s.editor.formulaLight?.open(FormulaOpening(FormulaCell(shape, "", .new))) == true, title)
            s.type("owner: @ann")
            s.press(.return, .return)
            expectEqual(held("owner"), .string(ann), title)
            var now = try s.says(title)
            expect(now.contains("owner @Ann"), "\(title): \(now)")
            let count = s.editor.document.shapes.count
            s.type("editor @Bea")
            s.press(.return)
            expectEqual(s.editor.document.shapes.count, count + 1, "\(title): Return makes the note")
            expect(s.editor.inPlaceWriting?.isWriting == true, "\(title): and the line goes on")
            s.press(.return)
            now = try s.says(title)
            expect(now.contains("editor @Bea"), "\(title): \(now)")
            s.out()
            s.editor.undo()
            expectEqual(held("editor"), nil, title)
            s.editor.undo()
            expectEqual(s.editor.document.shapes.count, count, "\(title): \(s.editor.undoHistory.undoName ?? "nothing") is what is left")
            expectEqual(held("owner"), .string(ann), title)
        }
    },
    test("Tab in the field opened by its part goes on to the next part of the shape, and ⇧Tab to the one before") {
        let s = try Story.sprints()
        defer { s.close() }
        let twelve = try s.id("Sprint 12"), points = FormulaCell(twelve, "points"), capacity = FormulaCell(twelve, "capacity")
        try s.walk(to: "Sprint 12")
        s.walk(to: points)
        s.press(.return)
        expectEqual(s.editor.inPlaceWriting?.cell, points)
        s.press(.tab)
        expectEqual(s.editor.focusedPart?.id, AnyHashable(capacity))
        s.press(.return, .backTab)
        expectEqual(s.editor.focusedPart?.id, AnyHashable(points))
    },
    test("a list opens the card it has, and what has no card is shown in the panel: neither opens the field") {
        let s = try Story.trip()
        defer { s.close() }
        let flights = try s.id("Flights")
        s.editor.transact { $0.update(flights) { $0[FieldValuesProperty.self] = FieldValues(["legs": .array(["BER", "PRG"]), "seat": .object(["row": 12])]) } }
        s.settle()
        for slot in ["legs", "seat"] {
            expect(s.editor.formulaLight?.open(FormulaOpening(FormulaCell(flights, slot))) == true, slot)
            s.settle()
            expect(s.editor.inPlaceWriting?.isWriting == false, slot)
            expectEqual(s.editor.card?.shape, slot == "legs" ? flights : nil, slot)
            s.editor.closeCard()
            s.settle()
        }
    },
    test("the shape locked by a script closes the field, with what was written kept; so does going to another board") {
        let s = try Story.sprints()
        defer { s.close() }
        let twelve = try s.id("Sprint 12")
        try s.click("Sprint 12", "capacity")
        s.type("30")
        s.editor.transact("Lock") { $0.update(twelve) { $0[LockedProperty.self] = true } }
        s.settle()
        expect(s.editor.formulaLight?.writing == nil)
        expectEqual(try s.says("Sprint 12"), ["points = 24", "capacity 30"])
        try s.click("Sprint 12", "capacity")
        expect(s.editor.formulaLight?.writing == nil, "a locked one opens none")
        let j = try Story.journey()
        defer { j.close() }
        let berlin = try j.id("Berlin")
        expect(j.editor.formulaLight?.open(FormulaOpening(FormulaCell(berlin, "", .new))) == true)
        j.type("cost 80")
        j.editor.showBoard(BoardID(owner: try j.id("Types")))
        j.settle()
        expect(j.editor.formulaLight?.writing == nil && j.editor.card == nil)
        expectEqual(j.editor.shape(inFile: berlin)?[FieldValuesProperty.self]?["cost"], .number(80), "the line half typed is taken in")
    },
    test("the formula beside a type's chip, pressed: the dark field over it, what is typed told to every sprint, Escape and one undo") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.rest("Sprint 12", "points")
        let pill = s.editor.camera.toView(try require(s.editor.formulaFaces?.pillInfo, "the formula is said").rect)
        s.click(at: CGPoint(x: pill.minX + 6, y: pill.midY))
        let (text, box) = try s.field()
        expectEqual(text.string, "sum(inside.points)")
        expectClose(box.midY, pill.midY, within: 1)
        // After the `=`, which the pill and the field both say first.
        let equals = NSAttributedString(string: "= ", attributes: [.font: NSFont.systemFont(ofSize: 12)]).size().width
        expectClose(try s.firstLetter().minX, pill.minX + 9 + equals, within: 2.5)
        s.type(" * 2")
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 48, capacity 22", "points = 20, capacity 22"])
        s.out()
        s.editor.undo()
        s.settle()
        expectEqual(try s.costs("Sprint 12", "Sprint 13"), ["points = 24, capacity 22", "points = 10, capacity 22"])
        expect(!s.editor.canUndo)
    },
    test("the names a rename is tried on are ringed on their notes, and stay so as what the pointer lit goes") {
        let s = try Story.trip()
        defer { s.close() }
        for (title, line) in [("Flights", "cost 1480"), ("Hotel", "=3 * 140")] {
            try s.clickAdd(title)
            s.type(line)
            s.press(.return, .escape)
        }
        try s.rest("Hotel", "cost")
        expect(!(s.editor.formulaLight?.marks.isEmpty ?? true), "an answer rested on is lit")
        let name = FormulaCell(try s.id("Hotel"), "price", .name)
        try s.click("Flights", "cost", .name)
        s.type("price")
        s.press(.return)
        @MainActor func picture() throws -> Data {
            let rect = s.editor.camera.toView(try require(s.editor.formulaPlace(of: name))).insetBy(dx: -3, dy: -3)
            let rep = try require(s.canvas.bitmapImageRepForCachingDisplay(in: rect))
            s.canvas.cacheDisplay(in: rect, to: rep)
            return try require(rep.tiffRepresentation)
        }
        s.scheduler.advance(by: .seconds(1))
        expectEqual(s.editor.formulaLight?.marks, [name: FormulaMark(.read)])
        let ringed = try picture()
        s.editor.formulaLight?.marks = [:]
        expect(try picture() != ringed, "the ring is drawn")
    },
    test("Find taking the keyboard closes the field and keeps what was typed") {
        let s = try Story.trip()
        defer { s.close() }
        try s.clickAdd("Flights")
        s.type("cost 80")
        let other = NSTextField(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        try require(s.window.contentView).addSubview(other)
        s.window.makeFirstResponder(other)
        s.settle()
        expect(s.editor.formulaLight?.writing == nil)
        expectEqual(try s.says("Flights"), ["cost 80"])
    },
    test("the line that adds a value is pressed anywhere along it, on a note that is selected too, however near its edge the line is") {
        let s = Story()
        defer { s.close() }
        s.note("Flights", CGRect(x: 400, y: 300, width: 210, height: 117))
        s.begin()
        let flights = try s.id("Flights")
        for values in 1..<5 {
            for zoom: CGFloat in [0.6, 1] {
                let names = ["cost", "nights", "seats", "bags", "stops"].prefix(values)
                s.editor.transact { $0.update(flights) { $0[FieldValuesProperty.self] = FieldValues(Dictionary(uniqueKeysWithValues: names.map { ($0, 1) })) } }
                s.settle()
                let frame = try require(s.editor.shapeContext.frame(of: flights))
                s.look(at: CGPoint(x: frame.midX, y: frame.midY), zoom: zoom)
                s.editor.selection = flights
                let place = try s.place("Flights", "", .new).rect
                for part in [0.1, 0.5, 0.9] {
                    let point = CGPoint(x: place.minX + place.width * part, y: place.midY)
                    s.click(at: s.editor.camera.toView(point))
                    expect(s.editor.inPlaceWriting?.cell?.content == .new, "\(part) along the line, \(frame.maxY - place.midY) over the foot of a note of \(values) values at \(zoom)")
                    s.out()
                    s.editor.selection = flights
                }
            }
        }
    },
    test("the only value of a note being edited, a formula, emptied in the field: Return takes it away and leaves the caret in the note's words") {
        let s = try Story.trip()
        defer { s.close() }
        let hotel = try s.id("Hotel")
        try s.clickAdd("Hotel")
        s.type("cost = 3 * 140")
        s.press(.return, .escape)
        expectEqual(try s.says("Hotel"), ["cost = 420"])
        s.editor.selection = hotel
        // Its name, its answer, then the formula, in the pill that says it once the answer is lit.
        s.press(.return, .tab, .tab)
        s.land()
        s.press(.tab, .return)
        expectEqual(s.editor.inPlaceWriting?.cell, FormulaCell(hotel, "cost"))
        try s.selectAll()
        s.press(.delete, .return)
        expectEqual(try s.says("Hotel"), [])
        expectEqual(s.editor.editingShapeID, hotel)
        expect(s.window.firstResponder is MentionTextView<AnyMentionable>, String(describing: s.window.firstResponder))
        s.type("!")
        expectEqual(s.editor.document[hotel]?.typed(as: StickyNote.self)?.props.text.plainText().contains("!"), true)
        // With nothing left under its words, Tab goes on to the next note.
        s.press(.tab)
        expect(s.editor.editingShapeID != nil && s.editor.editingShapeID != hotel)
    },
    test("the window closed with a line half typed keeps it: what is saved has it") {
        try configureBoards()
        let board = BoardDocument()
        board.start(with: CanvasDocument())
        let note = board.editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 120)), title: "Flights")
        board.makeWindowControllers()
        let window = try require(board.windowControllers.first?.window)
        window.layoutIfNeeded()
        expect(board.editor.formulaLight?.open(FormulaOpening(FormulaCell(note, "", .new))) == true)
        window.type("cost 80")
        expect(board.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"] == nil, "it is in no file yet")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("field-\(UUID().uuidString).canvasboard")
        defer { try? FileManager.default.removeItem(at: url) }
        // As AppKit asks it on ⌘W and on quitting: the file is asked about with the line in it.
        let asked = Asked()
        (board.fileURL, board.fileType) = (url, boardType)
        board.canClose(withDelegate: asked, shouldClose: #selector(Asked.document(_:shouldClose:contextInfo:)), contextInfo: nil)
        runLoop { asked.answer != nil }
        expectEqual(board.editor.shape(inFile: note)?[FieldValuesProperty.self]?["cost"], .number(80))
        expect(board.editor.card == nil)
        board.close()
    },
])

@MainActor let fieldPictureTests = Suite("Pictures of the field, shipped", [
    test("over a tab, a foot, a pill, a relation's pill and a note's answer, at three zooms") {
        for surface in surfaces {
            for zoom: CGFloat in [0.7, 1, 1.6] {
                let s = try surface.board()
                defer { s.close() }
                let at = try s.place(surface.title, surface.slot).rect
                s.look(at: CGPoint(x: at.midX + 60, y: at.midY + 60), zoom: zoom)
                s.editor.selection = nil
                if zoom == 1 { try s.shoot("f-\(surface.name)-before", at: at) }
                try s.click(surface.title, surface.slot)
                try s.shoot("f-\(surface.name)-\(Int(zoom * 100))", at: at)
                if zoom == 1 {
                    s.type("=")
                    try s.shoot("f-\(surface.name)-formula", at: at)
                }
            }
        }
    },
    test("a type's rows: the formula beside its name, under it where it is long, the next field and its kinds") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.shoot("f-type-before", around: "Sprint")
        try s.click("Sprint", "points", .formula)
        try s.shoot("f-type", around: "Sprint")
        s.type(" + sum(incoming.points) + count(inside)")
        try s.shoot("f-type-long", around: "Sprint")
        s.out()
        s.editor.undo()
        s.settle()
        try s.clickAdd("Sprint")
        try s.shoot("f-type-add", around: "Sprint")
        s.type("left")
        s.press(.return)
        try s.shoot("f-type-kinds", around: "Sprint", margin: 130)
        s.type("=capacity - points")
        try s.shoot("f-type-add-formula", around: "Sprint")
    },
    test("the formula beside a type's chip, opened; the shapes typed over it; a name and the list of the others it can go on") {
        let s = try Story.sprints()
        defer { s.close() }
        try s.rest("Sprint 12", "points")
        try s.shoot("f-opened-before", at: try s.place("Sprint 12", "points").rect)
        let pill = s.editor.camera.toView(try require(s.editor.formulaFaces?.pillInfo).rect)
        s.click(at: CGPoint(x: pill.minX + 6, y: pill.midY))
        try s.shoot("f-opened", at: try s.place("Sprint 12", "points").rect)
        s.type(" + sum(inside.severity)")
        try s.shoot("f-opened-long", at: try s.place("Sprint 12", "points").rect)
        s.out()
        s.editor.undo()
        s.settle()
        for title in ["Sprint 12", "Sprint 13"] {
            try s.click(title, "points")
            s.type("5")
            s.press(.return)
        }
        try s.click("Sprint", "points", .overs)
        try s.shoot("f-overs", around: "Sprint", margin: 130)
        s.out()
        let trip = try Story.trip()
        defer { trip.close() }
        for (title, line) in [("Flights", "cost 1480"), ("Hotel", "=3 * 140"), ("Food", "cost 420")] {
            try trip.clickAdd(title)
            trip.type(line)
            trip.press(.return, .escape)
        }
        try trip.click("Flights", "cost", .name)
        trip.type("price")
        try trip.shoot("f-name", around: "Flights")
        trip.press(.return)
        try trip.shoot("f-name-list", around: "Flights", margin: 120)
        trip.out()
    },
    test("a note's next value: the faint line, the name offered, a value, a formula, a slip, a name it has, a name missing") {
        let s = try Story.trip()
        defer { s.close() }
        try s.clickAdd("Flights")
        try s.shoot("f-add-empty", around: "Flights")
        s.type("cost 1480")
        try s.shoot("f-add-typed", around: "Flights")
        s.press(.return, .escape)
        // The line after the value it has, which the pointer on that brings out.
        s.mouse(.mouseMoved, at: try s.point(FormulaCell(try s.id("Flights"), "cost")))
        try s.shoot("f-add-faint", around: "Flights")
        try s.clickAdd("Insurance")
        try s.shoot("f-add-open", around: "Insurance")
        s.type("=4 * 45")
        try s.shoot("f-add-formula", around: "Insurance")
        s.press(.return, .escape)
        try s.shoot("f-add-done", around: "Insurance")
        try s.clickAdd("Insurance")
        s.type("=sum(cosst) + 1")
        try s.shoot("f-add-slip", around: "Insurance")
        s.out()
        try s.clickAdd("Flights")
        s.type("cost 3")
        s.press(.return)
        try s.shoot("f-add-taken", around: "Flights")
    },
])
