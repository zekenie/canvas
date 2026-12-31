import AppKit
@_spi(Host) import Canvas
@_spi(Host) import CanvasUI
import CanvasRPC
import CanvasTesting
import Clipboard
import Foundation
import LanguageModels
import Prompts
import ShippedTesting
import TestKit
import Titles

/// The shipped app's server over a board with the kit on, as an agent has it at the command line.
@MainActor private final class Desk {
    private let pasteboard = NSPasteboard.withUniqueName()
    let model = ScriptedLanguageModel()
    let board: BoardDocument
    private let server: CommandServer
    var editor: CanvasEditor { board.editor }

    init() throws {
        try configureBoards(pasteboard: pasteboard, model: model)
        board = newBoard()
        server = try startCommandServer(boards: [board], frontmost: board)
        editor.turn(PromptKit.self, on: true)
    }

    func close() {
        server.stop()
        board.close()
        pasteboard.releaseGlobally()
    }

    @discardableResult
    func run(_ arguments: [String], input: String? = nil) throws -> ProcessOutput {
        try canvas(server, arguments, input: input)
    }

    @discardableResult
    func draw(_ script: String, _ options: [String] = [], file: StaticString = #fileID, line: UInt = #line) throws -> JSON {
        let result = try run(["draw", "-"] + options, input: script)
        expectEqual(result.status, 0, result.error + result.output, file: file, line: line)
        return try JSON(text: result.output)
    }

    func rows(_ text: String, file: StaticString = #fileID, line: UInt = #line) throws -> [JSON] {
        let result = try run(["query", text])
        expectEqual(result.status, 0, result.error + result.output, file: file, line: line)
        return try require(try JSON(text: result.output)["rows"]?.arrayValue, file: file, line: line)
    }

    func titles(_ text: String, file: StaticString = #fileID, line: UInt = #line) throws -> [String] {
        try rows(text, file: file, line: line).compactMap { $0["title"]?.stringValue }
    }

    func calculate(_ formula: String) throws -> String {
        let result = try run(["calculate", formula])
        return result.output + result.error
    }

    func says(_ formula: String, _ words: String, file: StaticString = #fileID, line: UInt = #line) throws {
        let said = try calculate(formula)
        expect(said.contains(words), said, file: file, line: line)
    }

    func id(_ title: String, file: StaticString = #fileID, line: UInt = #line) throws -> ShapeID {
        try require(editor.document.shapes.first { $0[TitleProperty.self] == title }?.id, "a shape named \(title)", file: file, line: line)
    }

    /// The person presses Run: no command does.
    func press(_ prompt: ShapeID, answering words: String) throws {
        model.queue(script: [.text(words), .end(.endTurn)])
        try require(editor.promptParts?.runs).run([prompt])
    }

    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, until done: () -> Bool) {
        spinRunLoop(until: done, timeout: 20)
        expect(done(), what, file: file, line: line)
    }
}

/// A skill, its two files and a prompt that tries it, as a script draws them.
private let drawn = #"""
    skill "commits" size: 520x600
    skill-file "SKILL.md" in "commits" text: "---\nname: commits\ndescription: Writes commit messages\n---\n\nRead [examples.md](examples.md) first."
    skill-file "examples.md" in "commits" below "SKILL.md" text: "# Good\n\nKeep the zoom"
    prompt-card "Try" right of "commits" text: "Write one."
    edge "commits" -> "Try"
    """#

@MainActor let promptAroundShippedTests = Suite("The Prompt kit and the rest of the app", [
    test("canvas draw makes a skill, its files and a prompt that tries it, edits a file by its path, and canvas query reads and counts them") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.draw(drawn)
        expectEqual(try desk.titles("skill"), ["commits"])
        expectEqual(try desk.titles("skill-file:inside(skill)"), ["SKILL.md", "examples.md"])
        expectEqual(try desk.titles("prompt-card"), ["Try"])
        expectEqual(try desk.rows("prompt-card").first?["properties"]?["text"], "Write one.")
        expectEqual(desk.editor.skillLinks(in: try desk.id("commits"))?.unlinked, [], "examples.md is linked")

        // The same path in two skills is told apart by its skill.
        try desk.draw(#"""
            skill "review" size: 520x400 right of "Try"
            skill-file "SKILL.md" in "review" text: "Read the diff."
            """#)
        try desk.draw(#"skill-file "commits" > "SKILL.md" text: "---\nname: commits\ndescription: Writes a commit message\n---\n\nRead [examples.md](examples.md) first.""#)
        let texts = try desk.rows(#"skill-file[title="SKILL.md"]"#).compactMap { $0["properties"]?["text"]?.stringValue }
        expectEqual(texts.count, 2, "\(texts)")
        expect(texts.contains { $0.contains("Writes a commit message") } && texts.contains { $0.hasSuffix("Read the diff.") }, "\(texts)")
        // Lines a formula finds are put in a page by a marker in its words and the formula of the marker's name.
        try desk.draw(#"""
            sticky-note "Zoom" below "commits" text: "Keep the zoom"
            skill-file "commits" > "examples.md" text: "# Good\n\n<!--pull:good-->\n" formulas: {"$pull:good": "{sticky-note}.title"}
            """#)
        let page = try desk.id("examples.md")
        desk.wait("pulled") { desk.editor.file[PulledLinesProperty.self]["good", on: page]?.isEmpty == false }
        expectEqual(desk.editor.file[PulledLinesProperty.self]["good", on: page]?.count, 1)
        try desk.says("count({skill-file})", "\"answer\": 3")
        try desk.says("count({skill})", "\"answer\": 2")
        try desk.says(#"join({skill}, ", ")"#, "commits")
    },
    test("nothing at the command line starts a run, and an answer is read and counted once the person has pressed Run") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.draw(drawn)
        let prompt = try desk.id("Try")

        // Every way a command has of writing a prompt: drawn, restated, rehearsed, kept as a checkpoint, taken back and put back.
        try desk.draw(#"prompt-card "Try" text: "Write one, please.""#)
        try desk.draw(#"prompt-card "Another" below "Try" text: "Run me" models: ["claude-haiku-5-5"]"#)
        expectEqual(try desk.run(["rehearse", "-"], input: #"["prompt-card \"Third\" text: \"Go\""]"#).status, 0)
        expectEqual(try desk.run(["checkpoint"]).status, 0)
        expectEqual(try desk.run(["undo"]).status, 0)
        expectEqual(try desk.run(["redo"]).status, 0)
        for script in [#"prompt-card "Try" answers: "Done""#, #"prompt-card "Try" run: true"#] {
            let refused = try desk.run(["draw", "-"], input: script)
            expectEqual(refused.status, 1, refused.output)
        }
        expectEqual(desk.editor.file.latestAnswer(of: prompt), nil)
        expectEqual(desk.model.requests.count, 0, "nothing was sent")
        expectEqual(try desk.titles("prompt-card:running, prompt-card:finished, prompt-card:failed, prompt-card:answered"), [])

        // The person presses Run.
        try desk.press(prompt, answering: "Keep the zoom when a board reopens")
        desk.wait("answered") { desk.editor.promptBoard?.standing(of: prompt) == .finished }
        expectEqual(try desk.titles("prompt-card:running"), [])
        expectEqual(try desk.titles("prompt-card:finished"), ["Try"])
        expectEqual(try desk.rows("prompt-card:answered").map { $0["answer"] }, ["Keep the zoom when a board reopens"])
        try desk.says("count({prompt-card:finished})", "\"answer\": 1")
        try desk.says("count({prompt-card:failed})", "\"answer\": 0")

        desk.model.queue(script: [.fail(.overloaded)])
        let another = try desk.id("Another")
        try require(desk.editor.promptParts?.runs).run([another])
        desk.wait("failed") { desk.editor.promptBoard?.standing(of: another) == .failed }
        expectEqual(try desk.titles("prompt-card:failed"), ["Another"])
        try desk.says("count({prompt-card:failed})", "\"answer\": 1")

        // A thread's row says every turn; one asked once says none.
        let one = try desk.rows("prompt-card:answered")
        expect(!one.isEmpty && one.allSatisfy { $0["turns"] == nil }, "\(one)")
        try desk.draw(#"prompt-card "Try" text: "Shorter""#)
        try desk.press(prompt, answering: "Keep the zoom")
        desk.wait("replied") { desk.editor.file.latestAnswer(of: prompt)?.text == "Keep the zoom" }
        let thread = try desk.rows("prompt-card:answered").first { $0["title"] == "Try" }
        expectEqual(thread?["answer"], "Keep the zoom")
        expectEqual(thread?["turns"], .array([.object(["you": "Write one, please.", "claude": "Keep the zoom when a board reopens"]),
                                              .object(["you": "Shorter", "claude": "Keep the zoom"])]))
        // An answer the person wrote over is what every way of reading it has, and one they made something of didn't fail.
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns[0].edited = [EditedAnswer(text: "Hold the zoom")] } }
        desk.editor.transact { $0.update(another, as: PromptCard.self) { $0.props.turns[0].edited = [EditedAnswer(text: "By hand")] } }
        let edited = try desk.rows("prompt-card:answered"), first = edited.first { $0["title"] == "Try" }
        expectEqual(first?["answer"], "Keep the zoom")
        expectEqual(first?["turns"]?.arrayValue?.first, .object(["you": "Write one, please.", "claude": "Hold the zoom"]))
        expectEqual(edited.first { $0["title"] == "Another" }?["answer"], "By hand")
        expectEqual(try desk.titles("prompt-card:failed"), [])
        try desk.says("count({prompt-card:finished})", "\"answer\": 2")
        desk.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns[0].edited = [] } }
        desk.editor.transact { $0.update(another, as: PromptCard.self) { $0.props.turns[0].edited = [] } }
        // A turn that was asked is read as it went, whatever its note says since.
        try desk.draw(#"sticky-note "tone" text: "plainly""#)
        try desk.draw(#"prompt-card "Say" text: "Say it {{tone}}.""#)
        let say = try desk.id("Say")
        try desk.press(say, answering: "Plainly")
        desk.wait("said") { desk.editor.file.latestAnswer(of: say)?.text == "Plainly" }
        try desk.draw(#"prompt-card "Say" text: "Again""#)
        try desk.press(say, answering: "Again then")
        desk.wait("said again") { desk.editor.file.latestAnswer(of: say)?.text == "Again then" }
        try desk.draw(#"sticky-note "tone" text: "loudly""#)
        let said = try desk.rows("prompt-card:answered").first { $0["title"] == "Say" }
        expectEqual(said?["turns"], .array([.object(["you": "Say it plainly.", "claude": "Plainly"]), .object(["you": "Again", "claude": "Again then"])]))
        // A copy of it says what it was told, and neither it nor what's drawn over one starts a run.
        let before = desk.model.requests.count
        let copy = try require(desk.editor.duplicate([prompt]).first)
        try desk.draw(#"prompt-card "Another" text: "Write another.""#)
        expectEqual(desk.editor.file.latestAnswer(of: copy)?.text, "Keep the zoom")
        expectEqual(desk.model.requests.count, before)
    },
    test("a formula on the board follows a run as it goes on and ends, with nothing committed as it starts") {
        let desk = try Desk()
        defer { desk.close() }
        try desk.draw(drawn)
        try desk.draw(#"sticky-note "Going" below "Try" formulas: {"going": "count({prompt-card:running})"}"#)
        @MainActor func going() -> JSON? { (try? desk.rows(#"sticky-note[title="Going"]"#))?.first?["computed"]?["going"] }
        desk.wait("none going") { going() == 0 }
        let prompt = try desk.id("Try")
        desk.model.queue(script: [.hold, .text("Done"), .end(.endTurn)])
        try require(desk.editor.promptParts?.runs).run([prompt])
        desk.wait("one going: \(String(describing: going()))") { going() == 1 }
        desk.model.release()
        desk.wait("none again: \(String(describing: going()))") { going() == 0 }
    },
])

