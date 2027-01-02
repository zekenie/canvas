import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

extension Desk {
    /// Puts the keys on one half of a turn, by its place among the halves of its kind.
    @MainActor fileprivate func onto(_ who: String, _ index: Int = 0, of prompt: ShapeID) throws {
        editor.selection = prompt
        let halves = editor.shapeParts(of: prompt).filter { $0.title.hasPrefix("\(who): ") }
        let part = try require(halves.indices.contains(index) ? halves[index] : nil, "\(buttons(prompt))")
        expect(editor.focusPart(part.id, of: prompt))
    }

    /// Words typed over a turn and left there.
    @MainActor fileprivate func reword(_ turn: String, on prompt: ShapeID, adding words: String) throws {
        try press("You: \(turn)", on: prompt)
        try Typing(h, prompt).type(words)
        editor.endEditing()
    }

    /// An answer's dot dragged onto something and let go.
    @MainActor fileprivate func drag(_ prompt: ShapeID, answer: Int, to point: CGPoint) {
        editor.selection = prompt
        h.move(to: h.view(dot(prompt, of: answer)))
        h.press()
        h.drag(to: h.view(point), speed: 2)
        h.release()
        h.wait(400)
    }
}

@MainActor private func words(_ desk: Desk, _ memo: ShapeID) -> String? { desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText() }

/// A prompt asked and replied to.
@MainActor private func talked(_ pasteboard: NSPasteboard? = nil) throws -> (desk: Desk, prompt: ShapeID) {
    let desk = try Desk(pasteboard: pasteboard), prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
    desk.answer(prompt, "First")
    desk.answer(prompt, to: "Shorter", "Second")
    desk.editor.undoHistory.seal()
    return (desk, prompt)
}

@MainActor let askedTests = Suite("What a turn was asked", [
    test("a sent turn says the words and names that went, whatever its notes say since, and a line says what has changed") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let desk = try Desk(pasteboard: pasteboard), tone = desk.h.memo("plain words", "tone", at: CGPoint(x: 0, y: 900))
        let cats = desk.h.memo("x", "cats", at: CGPoint(x: 0, y: 1100))
        let prompt = desk.h.prompt(MentionText([.text("Use {{tone}} on "), .mention(cats, label: "cats")]), at: CGPoint(x: 700, y: 0))
        desk.fill(prompt, "tone", with: [(tone, "tone")])
        desk.answer(prompt, "Plain answer")
        let said = "Use plain words on cats"
        expectEqual(desk.words(prompt).turns.map(\.you), [said])
        desk.editor.transact("Typing") {
            $0.update(tone, as: Memo.self) { $0.props.text = "SHOUTING" }
            $0.update(cats) { $0[TitleProperty.self] = "dogs" }
        }
        desk.h.wait(1000)
        expectEqual(desk.words(prompt).turns.map(\.you), [said])
        expectEqual(Array(desk.says(prompt).suffix(3)), ["from before your change", "changed tone, 1 added, 1 removed", "changed cats"],
                    "the note's words, and the name the mentioned one goes under")
        try desk.onto("You", of: prompt)
        expect(desk.editor.perform("copyTurn", on: [prompt]))
        expectEqual(pasteboard.string(forType: .string), said, "Copy Turn")
        desk.editor.selection = nil
        let find = try require(desk.editor.find)
        find.open()
        find.query = "plain words on"
        while find.isIndexing { desk.h.wait(0) }
        _ = try awaitResult { await find.settled() }
        expectEqual(find.total, 1, "Find reads the turn as it went")
        find.close()
        // What goes on in the talk is what went, and the old turn stays as it was.
        desk.answer(prompt, to: "Again", "Second")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Use plain words on\n\n## cats\n\nx", "Plain answer", "Again"], "the message as it was")
        expectEqual(desk.words(prompt).turns.map(\.you), [said, "Again"])
        let memo = desk.h.memo("", at: CGPoint(x: 40, y: 500))
        desk.h.hold(.option)
        desk.draw(from: prompt, to: memo)
        desk.h.hold([])
        expectEqual(words(desk, memo), "> Use plain words on cats\n\nPlain answer\n\n> Again\n\nSecond", "Keep Thread as Note, the renamed card as it was called")
    },
    test("a sent turn's pill is drawn, and measured, under the name it went by") {
        let desk = try Desk(), cats = desk.h.memo("x", "cats", at: CGPoint(x: 0, y: 1100))
        let prompt = desk.h.prompt(MentionText([.text("About "), .mention(cats, label: "cats")]), at: CGPoint(x: 700, y: 0))
        desk.answer(prompt, "Purr")
        @MainActor func band() throws -> Data {
            desk.h.wait(1000)
            let half = desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("You: ") }
            let rect = half?.rect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
            expect(rect.width > 100, "\(rect)")
            desk.editor.camera.origin = rect.origin
            defer { desk.editor.camera.origin = .zero }
            return try require(renderBitmap(desk.editor, size: rect.size, scale: 1, dark: false).tiffRepresentation)
        }
        desk.editor.selectedShapeIDs = []
        let sent = try band()
        desk.editor.transact { $0.update(cats) { $0[TitleProperty.self] = "a considerably longer name than it was asked by" } }
        expect(try band() == sent, "the band is as it was: \(desk.words(prompt).turns.map(\.you))")
    },
    test("a sent turn's pill shows on its band in light and in dark, whichever it was drawn in first") {
        let desk = try Desk(), cats = desk.h.memo("x", "cats", at: CGPoint(x: 0, y: 900))
        let prompt = desk.h.prompt(MentionText([.text("Say it to "), .mention(cats, label: "cats")]), at: CGPoint(x: 0, y: 0))
        desk.answer(prompt, "First")
        desk.editor.selectedShapeIDs = []
        let placed = try require(desk.editor.registry.mentionTextPlacements(of: try require(desk.editor.document[prompt]), in: desk.editor.shapeContext).first)
        let string = placed.style.measuredString(placed.text, width: placed.box.width, names: placed.names)
        let pill = try require(placed.style.lineRects(of: [NSRange(location: 10, length: 1)], in: string, size: placed.box.size)[0].first).offsetBy(dx: placed.box.minX, dy: placed.box.minY)
        for dark in [true, false, true] {
            let picture = renderBitmap(desk.editor, size: CGSize(width: 400, height: 200), scale: 1, dark: dark)
            @MainActor func white(_ x: CGFloat, _ y: CGFloat) -> CGFloat { picture.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.deviceRGB)?.redComponent ?? 0 }
            // Between its edge and its symbol, and as far past it on the band.
            let fill = white(pill.minX + 2, pill.midY), band = white(pill.maxX + 10, pill.midY)
            expect(abs(fill - band) > 0.04, "\(fill) on \(band), dark \(dark)")
        }
    },
    test("words changed on a turn and left wait there: a reply written since is what's sent, and with the box empty the button asks them") {
        let (desk, prompt) = try talked()
        try desk.reword("Write it", on: prompt, adding: " well")
        desk.write("Add an example", on: prompt)
        expectEqual(desk.button(prompt), "Reply")
        desk.answer(prompt, "Third")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Write it", "First", "Shorter", "Second", "Add an example"])
        expectEqual(desk.words(prompt).turns.map(\.you), ["Write it well", "Shorter", "Add an example"], "and the words changed are still there")
        expectEqual(desk.button(prompt), "Run Again")
        desk.answer(prompt, "Anew")
        expectEqual(desk.turns(prompt), ["Write it well"])
    },
    test("the full page shows the words changed on a turn, which are what its button would send") {
        let (desk, prompt) = try talked()
        try desk.reword("Write it", on: prompt, adding: " well")
        let w = Window(desk.editor)
        w.open(prompt)
        expect(w.texts.contains("Write it well") && !w.texts.contains("Write it"), "\(w.texts)")
    },
    test("words changed over two turns are each kept, until that turn is asked or what came before it is") {
        let (desk, prompt) = try talked()
        try desk.reword("Write it", on: prompt, adding: " warmly")
        desk.editor.undoHistory.seal()
        try desk.reword("Shorter", on: prompt, adding: " still")
        expectEqual(desk.words(prompt).turns.map(\.you), ["Write it warmly", "Shorter still"])
        expectEqual(desk.button(prompt), "Run Again")
        desk.answer(prompt, "Anew")
        expectEqual(desk.turns(prompt), ["Write it warmly"], "the first that's changed is asked, and what followed it goes")
        expectEqual(desk.card(prompt).edits, [])
    },
    test("Delete from Here on the turn being answered stops its run") {
        let desk = try Desk(), prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.answer(prompt, "First")
        desk.write("More", on: prompt)
        desk.model.queue(script: [.text("Half"), .hold, .text(" whole"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        try desk.onto("You", 1, of: prompt)
        desk.editor.perform("deleteFromTurn", on: [prompt])
        desk.until { desk.model.waiting == 0 }
        expectEqual(desk.turns(prompt), ["Write it"])
        expect(desk.board.runs(of: prompt) == nil && desk.board.standing(of: prompt) != .running, "\(desk.board.standing(of: prompt))")
        desk.end([prompt])
    },
    test("{{name}} in code is only characters: it asks for nothing, and a card of that name doesn't take its place") {
        let desk = try Desk()
        _ = desk.h.memo("29 December", "date", at: CGPoint(x: 0, y: 900))
        let prompt = desk.h.prompt("", at: CGPoint(x: 700, y: 0))
        let typing = try Typing(desk.h, prompt)
        typing.type("Write `{{date}}` as it is")
        desk.editor.endEditing()
        desk.answer(prompt, "ok")
        expectEqual(desk.model.requests.map { $0.messages.map(\.text) }, [["Write `{{date}}` as it is"]])
        expectEqual(desk.card(prompt).turns.first?.blanks ?? [], [])
    },
    test("Keep Thread as Note keeps the side of the talk that shows") {
        let desk = try Desk(), it = desk.h.skill(saying: "Say why.\n"), prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.join(prompt, to: it.skill)
        desk.answer(prompt, "OLD answer")
        desk.h.write(it.main, "Say why, briefly.\n")
        desk.answer(prompt, "NEW answer")
        try desk.press("Before", on: prompt)
        let memo = desk.h.memo("", at: CGPoint(x: 700, y: 500))
        desk.h.hold(.option)
        desk.draw(from: prompt, to: memo)
        desk.h.hold([])
        expectEqual(words(desk, memo), "> Write it\n\nOLD answer")
    },
    test("an earlier answer's dot on another prompt sends that answer, and the last one's whatever it comes to say") {
        let (desk, prompt) = try talked()
        let blank = desk.h.prompt("Use {{it}}", at: CGPoint(x: 700, y: 400)), none = desk.h.prompt("Say it", at: CGPoint(x: 200, y: 400))
        let latest = desk.h.prompt("Use {{it}}", at: CGPoint(x: 200, y: 700))
        for (card, answer, at) in [(blank, 0, CGPoint(x: 800, y: 440)), (none, 0, CGPoint(x: 300, y: 440)), (latest, 1, CGPoint(x: 300, y: 740))] {
            desk.drag(prompt, answer: answer, to: at)
            expect(!desk.card(card).blanks.flatMap(\.values).isEmpty, "\(desk.card(card))")
        }
        expectEqual(desk.card(blank).blanks.flatMap(\.values).map { $0.turn == desk.card(prompt).turns[0].id }, [true])
        expectEqual(desk.card(latest).blanks.flatMap(\.values).map(\.turn), [nil])
        expectEqual(desk.card(none).text.plainText(), "Say it {{answer}}", "a mention can't say which answer")
        desk.answer(prompt, to: "Longer", "Third")
        desk.answer(blank, "ok")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Use First"])
        desk.answer(none, "ok")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Say it First"])
        desk.answer(latest, "ok")
        expectEqual(desk.model.lastRequest?.messages.map(\.text), ["Use Third"])
    },
])

@MainActor let shownTests = Suite("What a talk shows and lights", [
    test("what's lit is what the rows of the last turn say on the side that shows") {
        let desk = try Desk(), it = desk.h.skill(saying: "Say why.\n"), examples = desk.h.file("examples.md", "One", in: it.skill, at: CGPoint(x: 24, y: 200))
        let prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.join(prompt, to: it.skill)
        desk.run(prompt, [.read("examples.md"), .text("First"), .end(.endTurn)])
        desk.editor.selection = prompt
        desk.settle()
        expectEqual([desk.board.isRead(it.main), desk.board.isRead(examples)], [true, true])
        // The next turn has the skill already and reads nothing: no row, so nothing lit.
        desk.answer(prompt, to: "Shorter", "Second")
        desk.settle()
        expectEqual([desk.board.isRead(it.main), desk.board.isRead(examples)], [false, false], "\(desk.says(prompt))")
        try desk.onto("Claude", of: prompt)
        desk.settle()
        expectEqual([desk.board.isRead(it.main), desk.board.isRead(examples)], [true, true], "the turn the keys are on")
        desk.editor.selection = nil
        desk.h.write(it.main, "Say why, briefly.\n")
        let first = desk.card(prompt).turns[0].id
        desk.model.queue("Anew")
        desk.runs.run(prompt, from: first)
        desk.until { desk.latest(prompt) == "Anew" && desk.board.runs(of: prompt) == nil }
        desk.editor.selection = prompt
        desk.settle()
        expectEqual([desk.board.isRead(it.main), desk.board.isRead(examples)], [true, false])
        try desk.press("Before", on: prompt)
        try desk.press("Now", on: prompt)
        try desk.press("Before", on: prompt)
        desk.settle()
        expectEqual([desk.board.isRead(it.main), desk.board.isRead(examples)], [false, false], "Before's last turn has no rows")
    },
    test("Run Again from a turn of an opened thread asks that thread alone, by its menu as by its button") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: .zero)
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: "\(request.model.id ?? "")")) }
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        try desk.onto("You", of: prompt)
        let was = desk.model.requests.count
        desk.editor.perform("runFromTurn", on: [prompt])
        desk.until { desk.model.requests.count > was && desk.board.runs(of: prompt) == nil }
        expectEqual(desk.model.requests.dropFirst(was).map(\.model), [.named("claude-opus-5-6")])
        expectEqual(desk.words(prompt).header, "Claude Opus 5.6, all runs", "and it stays open")
    },
    test("what's sent lists every answer a reply goes on from, each under its model, and what's said once once") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: .zero)
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: request.model == .named("claude-opus-5-6") ? "from Opus" : "from Sonnet")) }
        desk.run(prompt)
        desk.over(prompt)
        desk.write("And again", on: prompt)
        try desk.press(try require(desk.count(prompt)), on: prompt)
        let rows = desk.buttons(prompt).filter { $0.hasPrefix("you ") || $0.hasPrefix("claude ") }.map { String($0.prefix(upTo: $0.lastIndex(of: ",")!)) }
        expectEqual(rows, ["you Say it", "claude Claude Opus 5.6 · from Opus", "claude Claude Sonnet 5.6 · from Sonnet", "you And again"])
    },
    test("what's sent has each message once and in the talk's order after a reply to one thread and then to all") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: .zero)
        desk.models(["claude-sonnet-5-6", "claude-opus-5-6"], on: prompt)
        desk.model.fallback = { _ in .success(ModelResponse(text: "yes")) }
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        desk.write("Only you", on: prompt)
        desk.run(prompt)
        desk.over(prompt)
        try desk.press("Claude Opus 5.6, all runs", on: prompt)
        desk.write("Both", on: prompt)
        desk.run(prompt)
        desk.over(prompt)
        desk.write("More", on: prompt)
        try desk.press(try require(desk.count(prompt)), on: prompt)
        let rows = desk.buttons(prompt).filter { $0.hasPrefix("you ") }.map { String($0.prefix(upTo: $0.lastIndex(of: ",")!)) }
        expectEqual(rows.map { $0.components(separatedBy: " · ").last! }.map { $0.hasPrefix("you ") ? String($0.dropFirst(4)) : $0 }, ["Say it", "Only you", "Both", "More"], "\(rows)")
    },
    test("Before and Now change the side alone: an opened thread is open on the other, by its cards and model; only one that isn't there is the list") {
        let desk = try Desk(), prompt = desk.h.prompt("Say {{it}}", at: .zero)
        let notes = ["One", "Two"].map { desk.h.memo(MentionText(plain: $0), $0, at: CGPoint(x: 900, y: 0)) }
        desk.fill(prompt, "it", with: [(notes[0], "One"), (notes[1], "Two")])
        desk.model.fallback = { request in .success(ModelResponse(text: "\(request.messages.last?.text ?? "") \(request.model.id ?? "")")) }
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.run(prompt)
        desk.over(prompt)
        // Asked anew the other way about, and of one model that wasn't asked before.
        let turn = desk.card(prompt).turns[0].id
        desk.models(["claude-haiku-5-5", "claude-sonnet-5-6"], on: prompt)
        desk.runs.run(prompt, from: turn)
        desk.until { desk.model.requests.count == 8 && desk.board.runs(of: prompt) == nil }
        try desk.press("Two · Claude Sonnet 5.6, finished", on: prompt)
        @MainActor func shown() -> [String?] { [desk.words(prompt).header, desk.words(prompt).turns.last?.claude.first { $0.hasPrefix("Say ") }] }
        let open = ["Two · Claude Sonnet 5.6, all runs", "Say Two claude-sonnet-5-6"]
        expectEqual(shown(), open)
        try desk.press("Before", on: prompt)
        expectEqual(shown(), open)
        try desk.press("Now", on: prompt)
        expectEqual(shown(), open)
        try desk.press("Two · Claude Sonnet 5.6, all runs", on: prompt)
        try desk.press("One · Claude Haiku 5.5, finished", on: prompt)
        try desk.press("Before", on: prompt)
        expectEqual(shown(), [nil, nil], "it wasn't asked then")
        try desk.press("Now", on: prompt)
        expectEqual(shown(), [nil, nil])
    },
    test("a run that never got through leaves no skill said to have gone with it") {
        let desk = try Desk(), it = desk.h.skill(saying: "Say why.\n"), prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
        desk.join(prompt, to: it.skill)
        desk.model.queue(.network("no route"))
        desk.run(prompt)
        desk.over(prompt)
        expectEqual(desk.says(prompt), ["Offline"])
        desk.model.queue(script: [.waiting(.overloaded, seconds: 12), .hold, .text("ok"), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        expectEqual(desk.says(prompt), ["busy, trying again in 12 s"])
        desk.model.release()
        desk.over(prompt)
        desk.until { desk.board.runs(of: prompt) == nil }
        expectEqual(desk.says(prompt).first, "loaded commit-message 3")
    },
    test("a turn's several runs have room under them, before the next turn and before how many are done") {
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: .zero)
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6"], on: prompt)
        desk.model.fallback = { request in .success(ModelResponse(text: "\(request.messages.count)")) }
        desk.run(prompt)
        desk.over(prompt)
        desk.write("Again", on: prompt)
        desk.run(prompt)
        desk.until { desk.model.requests.count == 4 && desk.board.runs(of: prompt) == nil }
        let parts = desk.editor.shapeParts(of: prompt)
        let row = try require(parts.first { $0.title == "Claude Sonnet 5.6, finished" }, "\(desk.buttons(prompt))")
        let next = try require(parts.last { $0.title.hasPrefix("You: ") })
        expect(next.rect.minY - row.rect.maxY >= 4, "\(next.rect.minY - row.rect.maxY)")
    },
])

/// A prompt on a skill of two files, asked once with the second read for it.
@MainActor private func read() throws -> (desk: Desk, prompt: ShapeID, skill: ShapeID, examples: ShapeID) {
    let desk = try Desk(), it = desk.h.skill(saying: "Say why.\n"), examples = desk.h.file("examples.md", "One", in: it.skill, at: CGPoint(x: 24, y: 200))
    let prompt = desk.h.prompt("Write it", at: CGPoint(x: 700, y: 0))
    desk.join(prompt, to: it.skill)
    desk.run(prompt, [.read("examples.md"), .text("First"), .end(.endTurn)])
    desk.editor.undoHistory.seal()
    return (desk, prompt, it.skill, examples)
}

@MainActor private func sentFiles(_ desk: Desk) -> [String] { desk.model.lastRequest?.messages.flatMap(\.reads).map { "\($0)" } ?? [] }

@MainActor let fileReadTests = Suite("A file read for a turn", [
    test("is its skill's: gone from it, it goes as it was read, and the answer made since isn't from before a change") {
        let (desk, prompt, _, examples) = try read()
        desk.editor.transact("Delete") { $0.delete([examples]) }
        desk.answer(prompt, to: "Shorter", "Second")
        expectEqual(desk.model.lastRequest?.messages.flatMap(\.reads), [ModelFiles.File("examples.md", text: "One")])
        expect(!desk.says(prompt).contains("from before your change"), "\(desk.says(prompt))")
        desk.answer(prompt, to: "More", "Third")
        expect(!desk.says(prompt).contains("from before your change"), "carried once, and again: \(desk.says(prompt))")
    },
    test("of a skill that's taken off isn't sent, and another skill's file of the same path isn't sent for it") {
        let (desk, prompt, _, _) = try read()
        let other = desk.h.skill("changelog", at: CGRect(x: 0, y: 600, width: 520, height: 400))
        desk.h.file("SKILL.md", "Log it.\n", in: other, at: CGPoint(x: 24, y: 640))
        desk.h.file("examples.md", "CHANGELOG EXAMPLES", in: other, at: CGPoint(x: 24, y: 800))
        desk.editor.transact("Part") { $0.delete(inFile: Set(desk.editor.arrows(of: prompt))) }
        desk.join(prompt, to: other)
        desk.answer(prompt, to: "Shorter", "Second")
        expectEqual(sentFiles(desk), [])
        expect(!desk.says(prompt).contains("from before your change"), "\(desk.says(prompt))")
    },
])
