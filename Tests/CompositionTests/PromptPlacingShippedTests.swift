import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Connections
import Geometry
import LanguageModels
import Mentions
import Neighbors
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles

/// A board with the kit on, its arrows the app's.
@MainActor private struct Column {
    let h: EditorHarness
    var editor: CanvasEditor { h.editor }

    init() {
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel()) }
        editor.viewportDidResize(to: CGSize(width: 1400, height: 1000))
        editor.turn(PromptKit.self, on: true)
    }

    func put(_ props: some ShapeProps, _ title: String? = nil) -> ShapeID {
        var record = ShapeRecord(props)
        if let title { record[TitleProperty.self] = title }
        editor.transact { $0.insert(record) }
        h.wait(1)
        return record.id
    }

    func skill(_ name: String, at x: CGFloat, _ y: CGFloat) -> ShapeID { put(Skill(frame: CGRect(x: x, y: y, width: 400, height: 300)), name) }

    func prompt(at x: CGFloat, _ y: CGFloat, trying skills: [ShapeID]) -> ShapeID {
        let made = put(PromptCard(frame: CGRect(x: x, y: y, width: 360, height: 100), text: "Write {{change}}, {{tone}}"))
        for skill in skills { editor.transact { _ = $0.join(made, to: skill, by: editor.registry) } }
        h.wait(1)
        return made
    }

    func frame(_ id: ShapeID) throws -> CGRect { try require(editor.shapeContext.frame(of: id)) }

    /// The prompt `make` made, put down with its editing ended.
    func made(_ make: () -> Void) throws -> ShapeID {
        let before = Set(editor.document.shapes.map(\.id))
        make()
        h.wait(1)
        editor.endEditing()
        h.wait(400)
        return try require(editor.document.shapes.first { $0.kind == PromptCard.kind && !before.contains($0.id) }?.id)
    }

    func beside(_ prompt: ShapeID) throws -> ShapeID {
        editor.selection = prompt
        return try made { h.key(Chord(.return, .shift)) }
    }

    func tried(_ skill: ShapeID) throws -> ShapeID {
        editor.selection = skill
        return try made { editor.perform(.trySkill) }
    }

    /// The cards an arrow runs through that aren't its own.
    func crossed() -> [String] {
        let shapes = editor.document.shapes, context = editor.shapeContext
        return shapes.flatMap { arrow -> [String] in
            guard let ends = editor.registry.connectionEnds(of: arrow), let line = editor.registry.strokes(of: arrow, in: context)?.line else { return [] }
            return shapes.compactMap { card in
                guard ![ends.from, ends.to].contains(card.id), card.container != ends.from, let frame = context.frame(of: card),
                      line.copy(strokingWithWidth: 4, lineCap: .butt, lineJoin: .round, miterLimit: 1).intersects(CGPath(rect: frame, transform: nil)) else { return nil }
                return "\(card.kind.rawValue) at \(frame)"
            }
        }
    }
}

private let kept: CGFloat = 80

@MainActor let promptPlacingShippedTests = Suite("Where another prompt goes, as shipped", [
    test("beside a prompt right of its skill it goes under it, left sides in line, and the next under that: no arrow of the skill runs through a card") {
        for isKey in [true, false] {
            let board = Column(), skill = board.skill("a", at: 0, 0), first = board.prompt(at: 520, 0, trying: [skill])
            let count = board.editor.document.shapes.count
            board.editor.selection = first
            let second = isKey ? try board.beside(first) : try board.made { board.editor.perform(.insertBeside) }
            let top = try board.frame(first), under = try board.frame(second)
            expectEqual(under.minX, top.minX)
            expectEqual(under.width, top.width)
            expect((20 ... kept).contains(under.minY - top.maxY), "right under it: \(under.minY - top.maxY)")
            expectEqual(board.editor.skills(triedBy: second), [skill])
            expectEqual(board.crossed(), [])
            board.editor.undo()
            expectEqual(board.editor.document.shapes.count, count, "one step")
            board.editor.redo()
            // From the first again: past the second.
            let third = try board.frame(try board.beside(first))
            expectEqual(third.minX, top.minX)
            expect(third.minY > under.maxY, "\(third) under \(under)")
            expectEqual(board.crossed(), [])
        }
    },
    test("where nothing is crossed there it stays to the right, and one that tries no skill goes where any shape would") {
        let board = Column(), skill = board.skill("a", at: 0, -420), first = board.prompt(at: 0, 0, trying: [skill])
        let top = try board.frame(first), right = try board.frame(try board.beside(first))
        expectEqual(right.minY, top.minY)
        expect(right.minX > top.maxX, "\(right)")
        expectEqual(board.crossed(), [])
        let plain = Column(), alone = plain.prompt(at: 0, 0, trying: []), beside = try plain.frame(try plain.beside(alone))
        expect(beside.minX > (try plain.frame(alone)).maxX)
    },
    test("it's below whatever is in the way: a note under the first, and one its arrow would run through") {
        let board = Column(), skill = board.skill("a", at: 0, 0), first = board.prompt(at: 700, 0, trying: [skill]), top = try board.frame(first)
        let under = board.put(StickyNote(frame: CGRect(x: 700, y: top.maxY + 30, width: 200, height: 120), text: "Keep it"))
        let between = board.put(StickyNote(frame: CGRect(x: 580, y: top.maxY + 240, width: 100, height: 120), text: "Keep it"))
        let second = try board.frame(try board.beside(first))
        expectEqual(second.minX, top.minX)
        expect(second.minY > (try board.frame(under)).maxY)
        expect(second.minY > (try board.frame(between)).maxY, "\(second)")
        expectEqual(board.crossed(), [])
    },
    test("with two skills neither's arrow runs through a card") {
        let board = Column(), one = board.skill("a", at: 0, 0), two = board.skill("b", at: 0, 380), first = board.prompt(at: 560, 160, trying: [one, two])
        let second = try board.beside(first), third = try board.beside(second)
        expectEqual(Set(board.editor.skills(triedBy: third)), [one, two])
        expectEqual(try [second, third].map { try board.frame($0).minX }, [560, 560])
        expectEqual(board.crossed(), [])
    },
    test("Try It puts the first right of the skill, level with it, and each after under the last, left sides in line") {
        let board = Column(), skill = board.skill("a", at: 0, 0)
        let first = try board.frame(try board.tried(skill)), second = try board.frame(try board.tried(skill)), third = try board.frame(try board.tried(skill))
        expectEqual([first.minX, first.minY], [480, 0])
        expectEqual([second.minX, third.minX], [480, 480])
        expect(second.minY > first.maxY && third.minY > second.maxY)
        expectEqual(board.crossed(), [])
    },
    test("Try It's place taken by a prompt put elsewhere, or on the way to one further out, it goes under that one; by a note, down past it") {
        for x in [540, 1100] as [CGFloat] {
            let board = Column(), skill = board.skill("a", at: 0, 0), there = board.prompt(at: x, 40, trying: [skill])
            let next = try board.frame(try board.tried(skill))
            expectEqual(next.minX, x)
            expect(next.minY > (try board.frame(there)).maxY)
            expectEqual(board.crossed(), [])
        }
        let board = Column(), skill = board.skill("a", at: 0, 0)
        let note = board.put(StickyNote(frame: CGRect(x: 500, y: 20, width: 200, height: 120), text: "Keep it")), next = try board.frame(try board.tried(skill))
        expectEqual(next.minX, 480)
        expect(next.minY > (try board.frame(note)).maxY)
        expectEqual(board.crossed(), [])
    },
    test("the skill under the pointer that clicked Try It lights its neighbors no more as the prompt is written, until the pointer moves") {
        let w = try PromptWalk()
        defer { w.board.close() }
        // As in the window that has the keys, which a test's never is.
        w.editor.typing = { [unowned editor = w.editor] in editor.editingShapeID != nil }
        var record = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 400, height: 300)))
        record[TitleProperty.self] = "a"
        w.editor.transact { $0.insert(record) }
        w.window.settle()
        let reach = try require(w.editor.reach), button = try w.part("Try It", of: record.id).rect
        w.point(at: CGPoint(x: button.midX, y: button.midY))
        w.wait("lit under the pointer") { reach.dims && reach.subject?.shape == record.id }
        try w.click("Try It", of: record.id)
        let made = try require(w.editor.editingShapeID)
        w.wait("the lights go as there's a prompt to write in") { !reach.dims && reach.subject == nil && w.editor.outlines.tinted.isEmpty }
        w.type("W")
        expectEqual(w.editor.document[made]?.typed(as: PromptCard.self)?.props.text, "W")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        expect(!reach.dims && reach.subject == nil && !reach.isAsking)
        w.point(at: w.pointer + CGPoint(x: 1, y: 0))
        w.wait("lit again") { reach.dims && reach.subject?.shape == record.id }
    },
])
