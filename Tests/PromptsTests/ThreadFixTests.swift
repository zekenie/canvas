import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Draw
import Foundation
import FullPage
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

/// Arrows the harness can make from a menu, which needs someone that makes edges: a note kept by name is made and joined.
@MainActor private func keptArrows() -> Contributor {
    Contributor(id: "draw-engine") { registrar in
        registrar.drawEdges(kind: { _ in Link.kind }, sides: { _, _ in [:] }, ends: { record, _ in
            guard let link = record.typed(as: Link.self), let from = link.props.from, let to = link.props.to else { return nil }
            return (from, to)
        }, make: { request, existing, _ throws(DrawError) in existing ?? AnyShapeRecord(ShapeRecord(Link(from: request.from, to: request.to))) })
    }
}

private let long = (1...8).map { "Line \($0) of the answer." }.joined(separator: "\n\n")

/// A prompt on a skill of one file, with a card under it.
@MainActor private struct Room {
    let desk: Desk, prompt: ShapeID, skill: ShapeID, main: ShapeID, under: ShapeID, away: ShapeID
    var editor: CanvasEditor { desk.editor }

    init() throws {
        desk = try Desk(extra: [keptArrows()])
        (skill, main) = desk.h.skill(saying: "Say why.\n")
        prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.join(prompt, to: skill)
        desk.h.wait(300)
        let foot = desk.editor.shapeContext.frame(of: prompt)!.maxY
        under = desk.h.memo("Under", "Under it", at: CGPoint(x: 720, y: foot + 60))
        away = desk.h.memo("Away", "Away", at: CGPoint(x: 1300, y: 0))
        desk.h.wait(300)
        editor.undoHistory.seal()
    }

    var top: CGFloat { editor.shapeContext.frame(of: under)!.minY }
    var gap: CGFloat { top - editor.shapeContext.frame(of: prompt)!.maxY }
    var awayX: CGFloat { editor.shapeContext.frame(of: away)!.minX }
    var shapes: [AnyShapeRecord] { Array(editor.document.shapes) }

    func move(_ x: CGFloat) { editor.transact("Move") { $0.update(away, as: Memo.self) { $0.props.frame.origin.x = x } } }

    func comes(_ words: String, file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<200 where desk.runsOf(prompt).first?.text.contains(words) != true {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
            desk.h.wait(50)
        }
        expect(desk.runsOf(prompt).first?.text.contains(words) == true, "\(desk.runsOf(prompt))", file: file, line: line)
        desk.h.wait(400)
    }

    func release() {
        spinRunLoop(until: { desk.model.waiting > 0 }, timeout: 5)
        desk.model.release()
    }

    /// Runs, holding the answer after its first words.
    func started(file: StaticString = #fileID, line: UInt = #line) {
        desk.model.queue(script: [.text("One."), .hold, .text("\n\n" + long), .end(.endTurn)])
        desk.run(prompt)
        comes("One.", file: file, line: line)
    }

    func finish() {
        release()
        desk.over(prompt)
        desk.h.wait(1000)
    }
}

@MainActor let threadFixTests = Suite("The thread, its second round", [
    test("room for an answer is never put in the step of something else done meanwhile: undoing that never takes it back") {
        let room = try Room()
        room.started()
        room.move(1400)
        room.finish()
        let grown = room.top
        expect(room.gap >= 54, "\(room.gap)")
        expectEqual(room.editor.undoHistory.undoName, "Make Room")
        let after = room.shapes
        room.editor.undo()
        expectEqual(room.awayX, 1400, "the move is not what was undone")
        expectEqual(room.editor.undoHistory.undoName, "Move")
        room.editor.redo()
        expectEqual(room.shapes, after)
        expectEqual(room.top, grown)
    },
    test("room for an answer goes into the run's own step while that's the newest, under words being typed, which stay one step of their own") {
        let room = try Room(), desk = room.desk
        room.started()
        let typing = try Typing(desk.h, room.prompt)
        typing.type("Sho")
        let during = room.top
        room.finish()
        expect(room.top > during && room.gap >= 54, "made while typing: \(room.gap)")
        typing.type("rter")
        room.editor.endEditing()
        let made = room.top, after = room.shapes
        room.editor.undo()
        expectEqual(desk.card(room.prompt).text.plainText(), "", "all that was typed, in one")
        expectEqual(room.top, made, "and none of the room")
        room.editor.undo()
        expectEqual(desk.turns(room.prompt), [])
        expect(room.top < during, "the run takes its room with it: \(room.top)")
        room.editor.redo()
        room.editor.redo()
        expectEqual(room.shapes, after)
    },
    test("room that waited for typing to end joins the run's own step, so the first Undo takes back what was typed") {
        let room = try Room(), desk = room.desk
        let foot = room.editor.shapeContext.frame(of: room.under)!.maxY
        let other = desk.h.prompt("", at: CGPoint(x: 700, y: foot + 40))
        desk.h.wait(300)
        room.editor.undoHistory.seal()
        room.started()
        let typing = try Typing(desk.h, other)
        typing.type("draft here")
        let waiting = room.top
        room.finish()
        expectEqual(room.top, waiting, "moving the note would move what's typed in, so it waits")
        room.editor.endEditing()
        desk.h.wait(1000)
        expect(room.gap >= 54, "\(room.gap)")
        let made = room.top, after = room.shapes
        let typedAt = room.editor.shapeContext.frame(of: other)!.minY
        expect(typedAt >= room.editor.shapeContext.frame(of: room.under)!.maxY, "and the card under the note is clear of it")
        room.editor.undo()
        desk.h.wait(1000)
        expectEqual(desk.card(other).text.plainText(), "", "what was typed is what's undone")
        expectEqual(room.top, made, "and the note stays clear of the answer")
        expectEqual(room.editor.shapeContext.frame(of: other)!.minY, typedAt)
        room.editor.redo()
        expectEqual(room.shapes, after)
        room.editor.undo()
        room.editor.undo()
        desk.h.wait(1000)
        expectEqual(desk.turns(room.prompt), [], "the run takes its room with it")
        expectEqual(room.top, foot - room.editor.shapeContext.frame(of: room.under)!.height)
        expectEqual(room.editor.shapeContext.frame(of: other)!.minY, foot + 40)
    },
    test("what needs no move of what's typed in is moved off the answered card as the answer lands") {
        let room = try Room(), desk = room.desk
        let other = desk.h.prompt("", at: CGPoint(x: 700, y: 2000))
        desk.h.wait(300)
        room.editor.undoHistory.seal()
        room.started()
        let typing = try Typing(desk.h, other)
        typing.type("draft")
        room.finish()
        expect(room.gap >= 54, "\(room.gap)")
        room.editor.endEditing()
        room.editor.undo()
        expectEqual(desk.card(other).text.plainText(), "")
        expect(room.gap >= 54, "\(room.gap)")
    },
    test("an answer landing while a page is typed on doesn't end the typing's step: one Undo takes back all that was typed") {
        let room = try Room(), desk = room.desk
        room.started()
        let typed = try TypedPage(desk.h, room.main)
        try typed.caret(after: "Say why.")
        typed.type(" And")
        expect(desk.kept(room.prompt).isEmpty, "not landed yet")
        room.release()
        desk.over(room.prompt)
        desk.h.wait(1000)
        expect(!desk.kept(room.prompt).isEmpty, "landed, in the middle of typing")
        typed.type(" how")
        room.editor.endEditing()
        expect(typed.source.hasSuffix("Say why. And how\n"), typed.source)
        room.editor.undo()
        expect(typed.source.hasSuffix("Say why.\n"), typed.source)
    },
    test("Run Again moves what's under the card only by what the card ends taller, however often, from the board and from the full page") {
        for place in ["the board", "the full page"] {
            let room = try Room(), desk = room.desk
            desk.answer(room.prompt, long)
            desk.h.wait(1000)
            let w = Window(desk.editor)
            var height: CGFloat { room.editor.shapeContext.frame(of: room.prompt)!.height }
            let top = room.top, was = height
            if place == "the full page" { w.open(room.prompt) }
            for again in 1...3 {
                let answered = desk.model.answered
                desk.model.queue(script: [.hold, .text(long), .end(.endTurn)])
                if place == "the board" {
                    try desk.press("Run Again", on: room.prompt)
                } else {
                    w.window.settle()
                    let view = try require(w.all(NSTextView.self).first { $0.string.hasPrefix("Line 1") }, "\(w.texts)")
                    let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
                    let item = try require(view.menu(for: event)?.items.first { $0.title == "Run Again" }, "no Run Again")
                    _ = item.target?.perform(item.action, with: item)
                }
                // Laid out without its answer by the time the model is asked, and then long enough for any room to be made.
                desk.until { desk.model.waiting > 0 }
                desk.h.wait(1000)
                room.release()
                desk.until { desk.model.answered == answered + 1 && desk.board.runs(of: room.prompt) == nil }
                desk.h.wait(1000)
                // A second answer has its dot to pick it by, so the card ends that much taller, and no more moves than that.
                expectEqual(room.top - top, height - was, "run \(again), from \(place)")
                expect(height - was < 40, "\(height) after \(was)")
            }
            desk.editor.closePage()
        }
    },
    test("what's put in the room a shorter card left is moved out of its way when it grows back") {
        let room = try Room(), desk = room.desk
        desk.answer(room.prompt, long)
        desk.h.wait(1000)
        desk.model.queue(script: [.hold, .text(long), .end(.endTurn)])
        try desk.press("Run Again", on: room.prompt)
        // The card is laid out without its answer by the time the model is asked.
        desk.until { desk.model.waiting > 0 }
        desk.h.wait(1000)
        var foot: CGFloat { room.editor.shapeContext.frame(of: room.prompt)!.maxY }
        let put = foot + 80
        room.editor.transact("Move") { $0.update(room.under, as: Memo.self) { $0.props.frame.origin.y = put } }
        room.release()
        desk.over(room.prompt)
        desk.h.wait(1000)
        expect(room.top > foot && foot > put, "clear of the card: \(room.top) under \(foot)")
    },
    test("keeping one of several answers from the full page leaves the card on the board as it was") {
        let room = try Room(), desk = room.desk
        desk.models(["m-one", "m-two"], on: room.prompt)
        desk.model.queue("uno")
        desk.model.queue("dos")
        desk.run(room.prompt)
        desk.until { desk.kept(room.prompt).map(\.text).sorted() == ["dos", "uno"] && desk.board.runs(of: room.prompt) == nil }
        desk.h.wait(1000)
        for answer in ["uno", "dos"] {
            let shapes = room.shapes, look = desk.board.look(of: room.prompt), says = desk.says(room.prompt)
            let height = room.editor.shapeContext.frame(of: room.prompt)!.height
            let w = Window(desk.editor)
            w.open(room.prompt)
            let view = try require(w.all(NSTextView.self).first { $0.string == answer }, "\(w.texts)")
            let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            let item = try require(view.menu(for: event)?.items.first { $0.title == "Keep as Note" }, "no Keep as Note")
            _ = item.target?.perform(item.action, with: item)
            desk.h.wait(1000)
            w.window.settle()
            let kept = room.shapes.filter { shape in !shapes.contains { $0.id == shape.id } }.compactMap { $0.typed(as: Memo.self)?.props.text.plainText() }
            expectEqual(kept, [answer], "that one is kept")
            expectEqual(desk.board.look(of: room.prompt), look, answer)
            expectEqual(desk.says(room.prompt), says, "the card reads as it did")
            expectEqual(room.editor.shapeContext.frame(of: room.prompt)!.height, height, answer)
            desk.editor.closePage()
            room.editor.undo()
            expectEqual(room.shapes, shapes, "one Undo: \(answer)")
        }
    },
    test("a prompt put under another ends in view, and the view stays where it is when it's in view there already") {
        for way in ["⇧↩", "Try It", "Continue on New Card"] {
            // The view from above, where the place under the first card is out of it, and from where it's in it.
            for (top, inView) in [(-550, false), (-60, true)] as [(CGFloat, Bool)] {
                let desk = try Desk(), h = desk.h, it = h.skill()
                let x = try require(h.editor.shapeContext.frame(of: it.skill)).maxX + 80
                let first = h.prompt("a", at: CGPoint(x: x, y: 0))
                desk.join(first, to: it.skill)
                // One beside it already, so that another beside it would run its arrow through that one.
                if way == "⇧↩" { desk.join(h.prompt("b", at: CGPoint(x: x + 440, y: 0)), to: it.skill) }
                if way == "Continue on New Card" { desk.answer(first, "ok") }
                let under = try require(h.editor.shapeContext.frame(of: first))
                h.editor.camera.origin = CGPoint(x: x - 500, y: top)
                h.editor.selection = first
                h.wait(1000)
                let camera = h.editor.camera, were = Set(h.editor.document.shapes.filter { $0.kind == PromptCard.kind }.map(\.id))
                switch way {
                case "⇧↩":
                    h.hold(.shift)
                    h.key("\r")
                    h.hold([])
                case "Try It":
                    h.editor.selection = it.skill
                    h.hold(.command)
                    h.key("\r")
                    h.hold([])
                default:
                    let half = try require(h.editor.shapeParts(of: first).first { $0.title.hasPrefix("Claude: ") })
                    expect(h.editor.focusPart(half.id, of: first))
                    h.wait(1000)
                    h.editor.camera = camera
                    h.editor.perform("continueFromTurn", on: [first])
                }
                h.wait(1000)
                let made = try require(h.editor.document.shapes.first { $0.kind == PromptCard.kind && !were.contains($0.id) }, way)
                let frame = try require(h.editor.shapeContext.frame(of: made.id))
                expect(frame.minX == under.minX && frame.minY > under.maxY, "\(way) goes under: \(frame), \(under)")
                expect(h.editor.clearView.contains(h.editor.camera.toView(frame)), "\(way): in view, \(frame) from \(h.editor.camera.origin)")
                if inView { expectEqual(h.editor.camera, camera, "\(way): it was in view there") }
            }
        }
    },
    test("a line a change brings makes its room in that change's step") {
        let room = try Room(), desk = room.desk
        desk.answer(room.prompt, "Short.")
        desk.h.wait(1000)
        room.editor.undoHistory.seal()
        let was = room.shapes, top = room.top
        desk.h.write(room.main, "Say why.\nBriefly.\n")
        desk.h.wait(1000)
        expect(room.top > top && room.gap >= 54, "\(room.gap)")
        room.editor.undo()
        desk.h.wait(1000)
        expectEqual(room.shapes, was)
    },
    test("a reply undone while it streams is stopped, and Redo brings it back stopped, to run again") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: .zero)
        desk.answer(prompt, "First")
        desk.h.wait(1000)
        desk.write("More", on: prompt)
        desk.editor.undoHistory.seal()
        desk.model.queue(script: [.text("Half"), .hold, .text(" whole"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.editor.undo()
        desk.settle()
        expectEqual(desk.turns(prompt), ["Write it"])
        expectEqual(desk.board.runs(of: prompt), nil)
        expectEqual(desk.model.waiting, 0, "the request is let go")
        expectEqual(desk.board.standing(of: prompt), .finished)
        expect(desk.editor.canRedo, "what was undone is still to redo")
        desk.editor.redo()
        desk.settle()
        expectEqual(desk.turns(prompt), ["Write it", "More"])
        expectEqual(desk.says(prompt), ["Half", "stopped"])
        expectEqual(desk.button(prompt), "Run Again")
        desk.model.release()
        desk.settle()
    },
    test("undo of a reply leaves the card's side as it was where turning it over had made no room") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: .zero)
        desk.answer(prompt, "First")
        desk.h.wait(1000)
        desk.answer(prompt, to: "More", "Second")
        desk.h.wait(1000)
        desk.editor.undoHistory.seal()
        desk.runs.turn(prompt)
        desk.runs.turn(prompt)
        desk.editor.undo()
        desk.h.wait(1000)
        expect(!desk.board.look(of: prompt).isTurned)
        expectEqual(desk.card(prompt).text.plainText(), "More")
        desk.editor.redo()
        expect(!desk.board.look(of: prompt).isTurned)
    },
    test("one click on the reply box of a card that isn't picked puts the caret in it") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 100, y: 100))
        desk.answer(prompt, "First")
        desk.h.wait(1000)
        desk.editor.selection = nil
        let skill = try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("skill") }, "\(desk.buttons(prompt))")
        desk.h.click(at: desk.h.view(CGPoint(x: skill.rect.minX + 60, y: skill.rect.minY - 14)))
        expectEqual(desk.editor.editingShapeID, prompt)
        let editing = try require(desk.editor.makeEditingView()), text = try require(editing.firstResponder as? EditingTextView)
        expectEqual(text.accessibilityLabel(), "Reply")
        desk.editor.endEditing()
    },
    test("one click on the words of a card never run, that isn't picked, puts the caret where it was clicked, and a drag from them moves the card") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it for me", at: CGPoint(x: 100, y: 100))
        desk.editor.selection = nil
        // Just before the first word: the card's words are a padding in from its corner.
        let start = CGPoint(x: 100 + 15, y: 100 + 22)
        desk.h.press(at: desk.h.view(start))
        desk.h.drag(to: desk.h.view(CGPoint(x: start.x + 80, y: start.y)))
        desk.h.release()
        expectEqual(desk.editor.editingShapeID, nil)
        expectEqual(desk.editor.document[prompt]?.box?.origin, CGPoint(x: 180, y: 100), "a drag moves it")
        desk.editor.selection = nil
        desk.h.wait(1000)
        desk.h.click(at: desk.h.view(CGPoint(x: start.x + 80, y: start.y)))
        expectEqual(desk.editor.editingShapeID, prompt)
        let editing = try require(desk.editor.makeEditingView()), text = try require(editing.firstResponder as? EditingTextView)
        expectEqual(text.selectedRange(), NSRange(location: 0, length: 0), "where it was clicked")
        desk.editor.endEditing()
    },
    test("Keep Thread as Note of an open thread keeps the card it was about in the blank's place") {
        let desk = try Desk(extra: [keptArrows()]), prompt = desk.h.prompt("Write it for {{change}}", at: .zero)
        let notes = ["Drag a label", "Nudge"].enumerated().map { desk.h.memo("About it", $1, at: CGPoint(x: 700, y: 200 * CGFloat($0))) }
        desk.fill(prompt, "change", with: [(notes[0], "Drag a label"), (notes[1], "Nudge")])
        desk.model.fallback = { _ in .success(ModelResponse(text: "Done.")) }
        desk.run(prompt)
        desk.over(prompt)
        desk.h.wait(400)
        let row = try require(desk.buttons(prompt).first { $0.hasSuffix(", finished") }, "\(desk.buttons(prompt))")
        try desk.press(row, on: prompt)
        let shown = desk.words(prompt).turns[0].you, was = Set(desk.editor.document.shapes.map(\.id))
        expect(!shown.contains("{{"), shown)
        expect(desk.editor.perform("keepThreadAsNote", on: [prompt]))
        let kept = desk.editor.document.shapes.filter { !was.contains($0.id) }.compactMap { $0.typed(as: Memo.self)?.props.text }
        let thread = try require(kept.first, "a note was made")
        expectEqual(thread.plainText(), "> \(shown)\n\nDone.")
    },
    test("the turn where the two part has no fold to press, since it's never folded") {
        let desk = try Desk(), prompt = desk.h.prompt("", at: .zero)
        let answer = String(repeating: "A line that goes on.\n", count: 12)
        desk.answer(prompt, to: "Ask 1", answer)
        desk.answer(prompt, to: "Ask 2", answer)
        desk.model.queue("Again.\n" + answer)
        desk.runs.run(prompt, from: desk.card(prompt).turns[1].id)
        desk.over(prompt)
        for index in 3...6 { desk.answer(prompt, to: "Ask \(index)", answer) }
        let words = desk.words(prompt)
        expect(words.turns.contains { $0.you == "Ask 2" }, "\(words.turns.map(\.you))")
        expect(!words.folds.contains { $0.contains("Ask 2") }, "\(words.folds)")
        expect(words.folds.contains { $0.contains("Ask 1") }, "\(words.folds)")
        // One opened to be asked anew stays open too.
        try desk.press(try require(words.folds.first { $0.contains("Ask 1") }), on: prompt)
        desk.editor.selection = prompt
        try desk.press("You: Ask 1", on: prompt)
        _ = desk.editor.makeEditingView()
        expect(!desk.words(prompt).folds.contains { $0.contains("Ask 1") }, "\(desk.words(prompt).folds)")
        desk.editor.endEditing()
    },
    test("`changed` moves the view only when what it names is out of sight or too small to read") {
        let desk = try Desk()
        let (skill, main) = desk.h.skill(saying: "Say why.\n"), prompt = desk.h.prompt("Write it", at: CGPoint(x: 560, y: 0))
        desk.join(prompt, to: skill)
        desk.answer(prompt, "First")
        desk.h.write(main, "Say why.\nBriefly.\n")
        desk.h.wait(1000)
        desk.editor.selection = prompt
        let was = desk.editor.cameraTarget
        try desk.press("changed SKILL.md, 1 added", on: prompt)
        desk.h.wait(1000)
        expectEqual(desk.editor.cameraTarget, was, "it's in sight")
        expectEqual(desk.board.newLines(of: main), [1])
        for zoom: CGFloat in [0.2, 1] {
            desk.editor.camera = zoom < 1 ? Camera(zoom: zoom) : Camera(origin: CGPoint(x: -3000, y: 0))
            let far = desk.editor.cameraTarget
            try desk.press("changed SKILL.md, 1 added", on: prompt)
            desk.h.wait(1000)
            expect(desk.editor.cameraTarget != far, "at \(zoom)")
        }
    },
    test("a note held as words by one turn and as a pill by the next says nothing has changed while nothing has") {
        let desk = try Desk(), prompt = desk.h.prompt("Use {{tone}}", at: .zero)
        let note = desk.h.memo("plain words", "tone", at: CGPoint(x: 700, y: 0))
        desk.fill(prompt, "tone", with: [(note, "tone")])
        desk.answer(prompt, "First")
        desk.editor.transact("Typing") { $0.update(prompt, as: PromptCard.self) { $0.props.text = MentionText([.text("And "), .mention(PartAddress(note), label: "tone")]) } }
        desk.answer(prompt, "Second")
        desk.h.wait(400)
        expectEqual(desk.words(prompt).turns.map { $0.claude.filter { $0.hasPrefix("changed") || $0.hasPrefix("from before") } }, [[], []])
        // Changed, each is said for what it was held as.
        desk.editor.transact("Typing") { $0.update(note, as: Memo.self) { $0.props.text = "loud words" } }
        desk.h.wait(400)
        expectEqual(desk.words(prompt).turns.map { $0.claude.filter { $0.hasPrefix("changed") }.count }, [1, 1])
    },
    test("what's done to a turn of Before on the full page leaves the card on the board as it was looked at") {
        for act in ["Keep Thread as Note", "Keep as Note", "Delete from Here", "Continue on New Card", "Run Again"] {
            let room = try Room(), desk = room.desk
            desk.answer(room.prompt, long)
            desk.h.wait(1000)
            desk.h.write(room.main, "Say why, briefly.\n")
            desk.answer(room.prompt, "Short.")
            desk.h.wait(1000)
            // Room for the short side alone: looking at Before would push what's under it down.
            let foot = room.editor.shapeContext.frame(of: room.prompt)!.maxY
            room.editor.transact("Move") { $0.update(room.under, as: Memo.self) { $0.props.frame.origin.y = foot + 60 } }
            room.editor.undoHistory.seal()
            let w = Window(desk.editor)
            w.open(room.prompt)
            let view = try require(w.all(NSTextView.self).first { $0.accessibilityLabel() == "Claude, from before your change" || $0.string.hasPrefix("Line 1") }, "\(w.texts)")
            let event = try require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            let item = try require(view.menu(for: event)?.items.first { $0.title == act }, "no \(act)")
            let top = room.top, was = room.shapes, before = desk.card(room.prompt).before
            if act == "Run Again" { desk.model.queue("Once more.") }
            _ = item.target?.perform(item.action, with: item)
            if act == "Run Again" { desk.until { desk.turns(room.prompt) == ["Write it"] && desk.board.runs(of: room.prompt) == nil && desk.latest(room.prompt) == "Once more." } }
            desk.h.wait(1000)
            w.window.settle()
            expect(!desk.board.look(of: room.prompt).showsBefore, act)
            if act.hasPrefix("Keep") {
                // What's kept is the side it was asked of.
                let kept = desk.editor.document.shapes.filter { shape in !was.contains { $0.id == shape.id } }.compactMap { $0.typed(as: Memo.self)?.props.text.plainText() }
                expect(kept.count == 1 && kept[0].contains("Line 8"), "\(act): \(kept)")
            }
            // A run brings an answer and takes what room that needs; Before's, which is far taller, takes none.
            if act == "Run Again" { expect(room.top < top + 100, "\(room.top)") } else if act != "Delete from Here" { expectEqual(room.top, top, act) }
            expect(room.editor.undoHistory.undoName != "Show Before" && room.editor.undoHistory.undoName != "Show Now", "\(act): \(room.editor.undoHistory.undoName ?? "nil")")
            if act == "Delete from Here" { expect(desk.card(room.prompt).before != before, act) }
            desk.editor.closePage()
            if desk.editor.board != .root { _ = desk.editor.showBoard(.root) }
            room.editor.undo()
            expectEqual(room.shapes, was, "one Undo: \(act)")
        }
    },
])
