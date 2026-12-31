import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit

/// The board and the talk the design's pictures of a thread have.
@MainActor
struct Thread {
    let desk: Desk
    let prompt: ShapeID, skill: ShapeID, main: ShapeID, examples: ShapeID, change: ShapeID
    static let first = "Update zoom persistence logic\n\nStores the zoom level on close and restores it on load."
    static let second = "A board opens at the zoom you left it at\n\nIt used to go back to 100% every time, so you lost your place."
    static let reply = "Say what someone will notice, not what the code does"

    init(_ desk: Desk? = nil) throws {
        let desk = try desk ?? Desk()
        self.desk = desk
        let it = desk.h.skill(saying: String(repeating: "Say why, not what. ", count: 20))
        (skill, main) = it
        examples = desk.h.file("examples.md", String(repeating: "An example line here. ", count: 25), in: it.skill, at: CGPoint(x: 24, y: 200))
        _ = desk.h.file("scripts/condense.py", "print(1)", in: it.skill, at: CGPoint(x: 24, y: 340))
        change = desk.h.memo(MentionText([.text(String(repeating: "+ keep the zoom\n", count: 9))]), "Keep the zoom when a board reopens", at: CGPoint(x: 1600, y: 0))
        prompt = desk.h.prompt("Write the commit message for {{change}}", at: CGPoint(x: 700, y: 60))
        desk.models(["claude-sonnet-5-6"], on: prompt)
        desk.editor.transact { [prompt] in $0.update(prompt, as: PromptCard.self) { $0.props.effort = "medium" } }
        desk.join(prompt, to: skill)
    }

    func ask() {
        desk.fill(prompt, "change", with: [(change, "Keep the zoom when a board reopens")])
        desk.run(prompt, [.read("examples.md"), .text(Self.first), .end(.endTurn)])
    }

    func followUp() { desk.answer(prompt, to: Self.reply, Self.second) }

    /// The card alone, with room about it for its pill and its ring.
    func picture(_ name: String, selected: Bool = false, dark: Bool = false) throws {
        guard shotsFolder != nil else { return }
        try desk.picture(of: prompt, name, selected: selected, dark: dark)
    }
}

extension Desk {
    func picture(of prompt: ShapeID, _ name: String, selected: Bool = false, dark: Bool = false) throws {
        h.wait(60)
        editor.selectedShapeIDs = selected ? [prompt] : []
        let frame = try require(editor.shapeContext.frame(of: prompt)).insetBy(dx: -30, dy: -46)
        editor.camera.origin = frame.origin
        try shoot(renderBitmap(editor, size: frame.size, scale: 2, dark: dark), name)
        editor.camera.origin = .zero
    }
}

@MainActor let runShotsTests = Suite("Pictures of a thread", [
    test("a thread, from what's first written to a second answer") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk, prompt = it.prompt
        try it.picture("01-write", selected: true)
        desk.fill(prompt, "change", with: [(it.change, "Keep the zoom when a board reopens")])
        try it.picture("01-filled")
        desk.model.queue(script: [.hold, .read("examples.md"), .text("Update zoom persistence logic\n\nStores the zoom level on"), .hold, .text(" close and restores it on load."), .end(.endTurn)])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.h.wait(4000)
        try it.picture("02-thinking")
        desk.model.release()
        desk.until { desk.model.waiting == 1 }
        for dark in [false, true] { try it.picture("02-writing" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.model.release()
        desk.over(prompt)
        for dark in [false, true] { try it.picture("03-answered" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.write(Thread.reply, on: prompt)
        try it.picture("04-reply", selected: true)
        desk.model.queue(Thread.second)
        desk.run(prompt)
        desk.over(prompt)
        for dark in [false, true] { try it.picture("05-again" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.runs.turn(prompt)
        for dark in [false, true] { try it.picture("06-sent" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        try desk.press(desk.buttons(prompt).first { $0.hasPrefix("loaded ") } ?? "", on: prompt)
        try it.picture("06-sent-open", selected: true)
        desk.runs.turn(prompt)
        let parts = desk.editor.shapeParts(of: prompt)
        desk.editor.selection = prompt
        desk.editor.focusPart(try require(parts.first { $0.title.hasPrefix("You: Say what") }).id, of: prompt)
        try it.picture("16-picked", selected: true)
        // Opened to be changed.
        try require(parts.first { $0.title.hasPrefix("You: Write") }).press(desk.editor)
        _ = desk.editor.makeEditingView()
        for dark in [false, true] { try it.picture("15-edit-turn" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.editor.endEditing()
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.frame.size.width = 200 } }
        try it.picture("narrow")
    },
    test("a card in a reply") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk
        it.ask()
        desk.write("Shorter, like {{example}}", on: it.prompt)
        try it.picture("07-blank", selected: true)
        desk.fill(it.prompt, "example", with: [(it.change, "Keep the zoom when a board reopens")])
        try it.picture("07-filled", selected: true)
        desk.model.queue(Thread.second)
        desk.run(it.prompt)
        desk.over(it.prompt)
        try it.picture("07-asked", selected: true)
    },
    test("each way it goes wrong") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk, prompt = it.prompt
        it.ask()
        desk.write(Thread.reply, on: prompt)
        @MainActor func ends(_ script: [ScriptedStep], _ name: String) throws {
            desk.run(prompt, script)
            try it.picture(name)
        }
        try ends([.text("A board opens at the zoom"), .end(.maxTokens)], "21-cut-off")
        try ends([.end(.refusal)], "21-declined")
        try ends([.fail(.network("x"))], "21-offline")
        try ends([.fail(.outOfCredit)], "21-out-of-credit")
        try ends([.fail(.usageLimit(message: "Claude usage limit reached", resets: Date(timeIntervalSinceNow: 7200)))], "21-limit")
        try ends([.read("scripts/condense.py"), .read("style.md"), .text("A board opens at the zoom you left it at"), .end(.endTurn)], "21-refused-files")
        desk.model.queue(script: [.text("A board opens"), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        desk.end([prompt])
        try it.picture("21-stopped")
        desk.model.queue(script: [.waiting(.overloaded, seconds: 6), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        try it.picture("21-busy")
        desk.end([prompt])
        desk.model.signedIn = nil
        desk.write("And shorter", on: prompt)
        desk.run(prompt)
        desk.until { desk.board.notice(of: prompt) != nil }
        try it.picture("21-signed-out")
        desk.runs.turn(prompt)
        try it.picture("21-signed-out-back")
        desk.runs.turn(prompt)
        desk.board.say(nil as CardNotice?, of: prompt)
        desk.write(String(repeating: "word ", count: 900_000), on: prompt)
        try it.picture("21-too-long")
    },
    test("a long talk folds") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk
        it.ask()
        for index in 0..<12 { desk.answer(it.prompt, to: "Again, the \(index)th way someone might say all of it", String(repeating: "A line of an answer that goes on for a while.\n", count: 6)) }
        for dark in [false, true] { try it.picture("19-long" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        try desk.press(try require(desk.words(it.prompt).folds.last), on: it.prompt)
        try it.picture("19-opened")
        try desk.press(try require(desk.words(it.prompt).folds.first), on: it.prompt)
        try it.picture("19-earlier")
    },
    test("several runs, a row each") {
        guard shotsFolder != nil else { return }
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 640, y: 60))
        desk.models(["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5"], on: prompt)
        desk.model.queue(script: [.text("uno")])
        desk.model.queue(script: [.hold])
        desk.model.queue(.network("x"))
        desk.run(prompt)
        desk.until { desk.model.answered == 2 && desk.model.waiting == 1 }
        for dark in [false, true] { try desk.picture(of: prompt, "several" + (dark ? "-dark" : ""), dark: dark) }
        desk.end([prompt])
        try desk.press("Claude Opus 5.6, finished", on: prompt)
        try desk.picture(of: prompt, "several-one")
    },
    test("around the skill") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk, prompt = it.prompt, changed = String(repeating: "Say why, not what. ", count: 20) + "\nSay what someone will notice.\n"
        it.ask()
        it.followUp()
        desk.h.write(it.main, changed)
        for dark in [false, true] { try it.picture("08-change" + (dark ? "-dark" : ""), dark: dark) }
        desk.editor.selectedShapeIDs = []
        let run = try require(desk.editor.shapeParts(of: prompt).first { $0.id == AnyHashable("run") }).rect
        desk.h.move(to: desk.h.view(CGPoint(x: run.midX, y: run.midY)))
        try it.picture("09-lit")
        desk.h.move(to: desk.h.view(CGPoint(x: -500, y: -500)))
        // Asked again, the two sides part at the press, the new one still being written.
        desk.model.queue(script: [.text("A board opens at the zoom you left it at\n\nIt used to "), .hold])
        desk.run(prompt)
        desk.until { desk.model.waiting == 1 }
        try it.picture("09-run-again", selected: true)
        desk.end([prompt])
        desk.answer(prompt, Thread.second)
        for dark in [false, true] { try it.picture("10-now" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        try desk.press("Before", on: prompt)
        for dark in [false, true] { try it.picture("11-before" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        try desk.press("Now", on: prompt)
        // Continued from the first answer, under it.
        desk.editor.selection = prompt
        desk.editor.focusPart(try require(desk.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("Claude: ") }).id, of: prompt)
        desk.editor.perform("continueFromTurn", on: [prompt])
        let card = try require(desk.editor.document.shapes.last { $0.kind == PromptCard.kind }?.id)
        try desk.picture(of: card, "17-new-card", selected: true)
    },
    test("a change between two turns, and three threads") {
        guard shotsFolder != nil else { return }
        let it = try Thread(), desk = it.desk, prompt = it.prompt
        it.ask()
        it.followUp()
        desk.h.write(it.main, String(repeating: "Say why, not what. ", count: 20) + "\nSay what someone will notice.\n")
        desk.answer(prompt, to: "Now the other one", "You can drag an arrow by its label\n\nThe label moved but the arrow stayed, so it looked broken.")
        for dark in [false, true] { try it.picture("12-go-on" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        let names = ["Keep the zoom when a board reopens", "Drag an arrow by its label", "Undo brings back a deleted board"]
        let cards = names.enumerated().map { desk.h.memo("+ a change\n", $1, at: CGPoint(x: 1600, y: 300 + Double($0) * 200)) }
        let three = desk.h.prompt("Write the commit message for {{change}}", at: CGPoint(x: 700, y: 1400))
        desk.models(["claude-sonnet-5-6"], on: three)
        desk.join(three, to: it.skill)
        desk.fill(three, "change", with: Array(zip(cards, names)))
        for name in names { desk.model.queue("Fix \(name)") }
        desk.run(three)
        desk.over(three)
        desk.write(Thread.reply, on: three)
        desk.model.queue("A board opens at the zoom you left it at")
        desk.model.queue(script: [.hold])
        desk.model.queue(script: [.hold])
        desk.run(three)
        desk.until { desk.model.waiting >= 1 }
        for dark in [false, true] { try desk.picture(of: three, "22-three" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.end([three])
        try desk.press(try require(desk.buttons(three).last { $0.hasPrefix(names[1] + ", ") }), on: three)
        desk.write("Shorter", on: three)
        for dark in [false, true] { try desk.picture(of: three, "23-one" + (dark ? "-dark" : ""), selected: true, dark: dark) }
        desk.model.queue("Drag by the label")
        desk.run(three)
        desk.over(three)
        try desk.press(desk.buttons(three).first { $0.hasSuffix(", all runs") } ?? "", on: three)
        try desk.picture(of: three, "23-back", selected: true)
    },
    test("words of every script") {
        guard shotsFolder != nil else { return }
        let desk = try Desk(), prompt = desk.h.prompt("Say it", at: CGPoint(x: 640, y: 60))
        desk.answer(prompt, "# שלום לכולם\n\nזה משפט ארוך בעברית שנשבר לשורה שנייה כשאין לו מקום.\n\n- 日本語の行\n- 👩‍👩‍👧‍👦 a family 🏳️‍🌈\n\n" + String(repeating: "unbroken", count: 20))
        try desk.picture(of: prompt, "scripts")
    },
    test("a dot dragged off an answer says what letting go will do") {
        let it = try Thread(), desk = it.desk, prompt = it.prompt
        let memo = desk.h.memo("mine", at: CGPoint(x: 1200, y: 460))
        it.ask()
        it.followUp()
        desk.editor.selection = prompt
        desk.editor.camera.origin = CGPoint(x: 600, y: 0)
        desk.h.move(to: desk.h.view(desk.dot(prompt, of: 0)))
        try shoot(renderBitmap(desk.editor, size: CGSize(width: 900, height: 700), scale: 2), "18-dots")
        desk.h.press()
        desk.h.drag(to: desk.h.view(CGPoint(x: 1240, y: 250)), speed: 2)
        try shoot(renderBitmap(desk.editor, size: CGSize(width: 900, height: 700), scale: 2), "18-keep-as-note")
        desk.h.drag(to: desk.h.view(CGPoint(x: 1300, y: 520)), speed: 2)
        try shoot(renderBitmap(desk.editor, size: CGSize(width: 900, height: 700), scale: 2), "18-add-to-note")
        desk.h.release()
        desk.h.wait(400)
        expect(desk.editor.document[memo]?.typed(as: Memo.self)?.props.text.plainText().contains("Stores the zoom level") == true)
    },
])
