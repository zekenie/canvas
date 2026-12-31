import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import Titles

/// A connection being dragged from a dot, as an arrow is: in the board from the start, its end on whatever is under the pointer.
@MainActor
private final class LinkDrag: Session {
    let id = ShapeID()
    /// Which part each of them was drawn from: a `Link` holds none.
    static var parts: [ShapeID: PartID] = [:]

    init(from: ShapeID, part: PartID?, in editor: CanvasEditor) {
        var link = ShapeRecord(id: id, Link(from: from, to: nil))
        link[ChannelProperty.self] = nil
        Self.parts[id] = part
        editor.transact { $0.insert(link) }
    }

    func cursor(in editor: CanvasEditor) -> CanvasCursor? { nil }
    var touching: Set<ShapeID> { [id] }

    func drag(_ pointer: Pointer, in editor: CanvasEditor) {
        let from = editor.document[id]?.typed(as: Link.self)?.props.from
        let under = editor.document.shapes.last { $0.id != id && $0.id != from && editor.shapeContext.frame(of: $0.id)?.contains(pointer.world) == true }
        editor.transact { $0.update(id, as: Link.self) { $0.props.to = under?.id } }
    }

    func end(_ pointer: Pointer, in editor: CanvasEditor) {
        if editor.document[id]?.typed(as: Link.self)?.props.to == nil { editor.transact { $0.delete([id]) } } else { editor.connectionMade(id) }
    }

    func cancel(in editor: CanvasEditor) -> Bool {
        editor.transact { $0.delete([id]) }
        return true
    }
}

/// The kit's tests' connector, with a drag from its dots.
@MainActor func draggedLinks() -> Contributor {
    Contributor(id: "joins-with-links") { registrar in
        registrar.connects(Link.self, edgeType: Joined.self, canConnect: { id, shapes in shapes.geometry(of: id)?.isClosed == true }, make: { request, existing, _ in
            var link = existing?.typed(as: Link.self) ?? ShapeRecord(Link())
            link[ChannelProperty.self] = request.channel
            (link.props.from, link.props.to) = (request.from, request.to)
            return AnyShapeRecord(link)
        }, ends: { record in
            guard let link = record.typed(as: Link.self)?.props, let from = link.from, let to = link.to else { return nil }
            return (from, to)
        }, parts: { (LinkDrag.parts[$0.id], nil) }) { connection, editor in LinkDrag(from: connection.shape, part: connection.part, in: editor) }
    }
}

extension Desk {
    /// An arrow from one to another, let go: the connection, then what each plugin says it is, in one step, as a release asks it.
    func draw(from: ShapeID, to: ShapeID) {
        editor.undoHistory.group("Connect") {
            let link = ShapeRecord(Link(from: from, to: to))
            editor.transact { $0.insert(link) }
            editor.connectionMade(link.id)
        }
    }
}

@MainActor let keepingTests = Suite("Keeping an answer", [
    test("let go on a note it's added at the end, on a page at the end of the file, on a prompt it's sent with that one") {
        let desk = try Desk(), it = desk.h.skill(saying: "# Hi\n"), memo = desk.h.memo("mine", at: CGPoint(x: 600, y: 500))
        let prompt = desk.h.prompt("a", at: CGPoint(x: 600, y: 40)), other = desk.h.prompt("Use {{it}}", at: CGPoint(x: 600, y: 300))
        desk.answer(prompt, "the answer")
        desk.draw(from: prompt, to: memo)
        expectEqual(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "mine\n\nthe answer")
        desk.draw(from: prompt, to: it.main)
        expectEqual(desk.h.page(it.main)?.props.text, "# Hi\n\nthe answer\n")
        desk.draw(from: prompt, to: other)
        let blank = desk.editor.document[other]?.typed(as: PromptCard.self)?.props.blanks.first { $0.name == "it" }
        expectEqual(blank?.values.map(\.card), [prompt])
        desk.editor.undoHistory.seal()
        desk.editor.undo()
        expectEqual(desk.editor.document[other]?.typed(as: PromptCard.self)?.props.blanks.first { $0.name == "it" }?.values ?? [], [], "the words and the arrow are one step")
    },
    test("onto something locked it shakes, and no arrow stays") {
        let desk = try Desk(), memo = desk.h.memo("mine", at: CGPoint(x: 600, y: 300)), prompt = desk.h.prompt("a", at: CGPoint(x: 600, y: 40))
        desk.answer(prompt, "the answer")
        desk.editor.transact { $0.update(memo) { $0[Frozen.self] = true } }
        let shapes = desk.editor.document.shapes.count
        desk.draw(from: prompt, to: memo)
        expectEqual(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "mine")
        expectEqual(desk.editor.document.shapes.count, shapes)
    },
    test("dragged by its dot, it says what letting go will do, and does it") {
        let desk = try Desk(), memo = desk.h.memo("mine", at: CGPoint(x: 600, y: 420)), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "the answer")
        desk.editor.selection = prompt
        let runner = try require(desk.editor.service(PromptRunner.self))
        desk.h.move(to: desk.dot(prompt))
        desk.h.press()
        desk.h.drag(to: CGPoint(x: 500, y: 200), speed: 2)
        expectEqual(runner.dragSays, "Keep as note")
        desk.h.drag(to: CGPoint(x: 700, y: 460), speed: 2)
        expectEqual(runner.dragSays, "Add to note")
        desk.h.release()
        desk.h.wait(400)
        expectEqual(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText(), "mine\n\nthe answer")
        expectEqual(runner.dragSays, nil)
        desk.h.press(at: CGPoint(x: 900, y: 700))
        desk.h.drag(to: CGPoint(x: 700, y: 650), speed: 2)
        expectEqual(runner.dragSays, nil, "another drag says nothing of the one before")
        desk.h.release()
    },
    test("with ⌥ held as it's let go every turn is kept: yours quoted, the answers as they are") {
        let desk = try Desk(), it = desk.h.skill(saying: "# Hi\n"), memo = desk.h.memo("mine", at: CGPoint(x: 600, y: 420))
        let card = desk.h.memo("the zoom", at: CGPoint(x: 900, y: 40)), prompt = desk.h.prompt("Say {{it}}", at: CGPoint(x: 40, y: 40))
        desk.fill(prompt, with: [(card, "the zoom")])
        desk.answer(prompt, "one")
        desk.answer(prompt, to: "and\nagain", "two")
        // A note keeps the pill; a page says what the pill says.
        func thread(_ pill: String) -> String { "> Say \(pill)\n\none\n\n> and\n> again\n\ntwo" }
        @MainActor func words(_ id: ShapeID) -> MentionText? { desk.editor.document[id]?.typed(as: Memo.self)?.props.text }

        // Dragged: what it says follows ⌥ with the pointer still, and the drop does it.
        desk.editor.selection = prompt
        let runner = try require(desk.editor.service(PromptRunner.self))
        // Without ⌥, an earlier answer's own dot takes that answer alone.
        desk.h.move(to: desk.h.view(desk.dot(prompt, of: 0)))
        desk.h.press()
        desk.h.drag(to: CGPoint(x: 700, y: 460), speed: 2)
        desk.h.release()
        desk.h.wait(400)
        expectEqual(words(memo)?.plainText(), "mine\n\none")
        desk.editor.undo()
        desk.editor.selection = prompt
        desk.h.move(to: desk.h.view(desk.dot(prompt)))
        desk.h.press()
        desk.h.drag(to: CGPoint(x: 700, y: 460), speed: 2)
        expectEqual(runner.dragSays, "Add to note")
        desk.h.hold(.option)
        expectEqual(runner.dragSays, "Add thread to note")
        desk.h.drag(to: CGPoint(x: 900, y: 700), speed: 2)
        expectEqual(runner.dragSays, "Keep thread as note")
        desk.h.drag(to: CGPoint(x: 700, y: 460), speed: 2)
        desk.h.release()
        desk.h.hold([])
        desk.h.wait(400)
        expectEqual(words(memo)?.plainText(), "mine\n\n" + thread("the zoom"))

        // On a page a pill is what it says.
        desk.h.hold(.option)
        desk.draw(from: prompt, to: it.main)
        desk.h.hold([])
        desk.h.wait(400)
        expectEqual(desk.h.page(it.main)?.props.text, "# Hi\n\n" + thread("the zoom") + "\n")
    },
    test("Keep as Note and Copy Answer are in its menu and copy what's shown, to the pasteboard it was given") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), prompt = desk.h.prompt("a", at: CGPoint(x: 40, y: 40))
        desk.answer(prompt, "one")
        desk.answer(prompt, to: "again", "two")
        desk.editor.selection = prompt
        let menu = try require(desk.h.secondaryClick(at: desk.h.view(CGPoint(x: 60, y: try require(desk.editor.shapeContext.frame(of: prompt)).maxY - 5))))
        for item in ["Turn Over", "Keep as Note", "Keep Thread as Note", "Copy Answer"] { expect(menu.outline.contains(item), "\(menu.outline)") }
        expect(!menu.outline.contains("Stop"))
        expect(desk.editor.perform(.copyAnswer, on: [prompt]))
        expectEqual(pasteboard.string(forType: .string), "two")
        let first = try require(desk.editor.shapeParts(of: prompt).first { $0.title == "Claude: one" })
        desk.editor.focusPart(first.id, of: prompt)
        desk.editor.perform(.copyAnswer, on: [prompt])
        expectEqual(pasteboard.string(forType: .string), "one")
        expectEqual(try Desk().editor.canPerform(.copyAnswer), false, "with no pasteboard there's no Copy Answer")
    },
    test("an answer and a note put into a skill never give its folder a line Claude Code would run") {
        let answer = "Sure:\n\n!`touch owned`\n"
        let desk = try Desk(), it = desk.h.skill(saying: "# Hi\n"), prompt = desk.h.prompt("a", at: CGPoint(x: 600, y: 40))
        desk.answer(prompt, answer)
        desk.draw(from: prompt, to: it.main)
        let sent = SkillSnapshot(of: it.skill, in: desk.editor.file, pulls: GuardedPulls(desk.editor.file[PulledLinesProperty.self]))
        let main = sent?.files.first { $0.path.isMain }?.content.bytes.map { String(decoding: $0, as: UTF8.self) } ?? ""
        expect(!main.contains("!`touch owned`"), "SKILL.md, from an answer: \(main.debugDescription)")
        let memo = desk.h.memo(MentionText([.text(answer)]), "Notes", at: CGPoint(x: 600, y: 500))
        desk.editor.transact { _ = $0.turnIntoFile(memo, saying: answer, at: FilePath("notes.md")!, in: it.skill) }
        let file = desk.h.page(memo)?.props.text ?? ""
        expect(!file.isEmpty)
        expect(!file.contains("!`touch owned`"), "a file, from a note: \(file.debugDescription)")
    },
])
