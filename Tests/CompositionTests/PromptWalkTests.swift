import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import Engineering
import Foundation
import FullPage
import Frames
import Geometry
import GitHub
import LanguageModels
import TextEditing
import Mentions
import Prompts
import Formulas
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// The Prompt kit's design, played from its first step to its last on one board, as a person does it: with the pointer, with the keys alone, and with each step
// taken back and done again.

extension PromptWalk {
    /// What a person has on the board before they start: a type of note with four of it in a frame, two of them liked, a note, a pull request, two notes a prompt
    /// could say and another note.
    func lay() throws {
        func note(_ title: String, _ text: String, _ frame: CGRect) -> ShapeID {
            var record = ShapeRecord(StickyNote(frame: frame, text: MentionText(plain: text)))
            record[TitleProperty.self] = title
            editor.transact { $0.insert(record) }
            return record.id
        }
        let type = note("Commit", "", CGRect(x: 20, y: 50, width: 280, height: 170))
        editor.transact { $0.update(type) { $0[TypeSchemaProperty.self] = SchemaText(#"{"type": "object", "properties": {"liked": {"type": "boolean"}}}"#) } }
        let commits = [("Hold ⌘ to number the shapes next to the one you’re on", "The owner wanted to get around a board without a mouse."),
                       ("Press X to keep the highlights on while you look around", "They used to vanish as soon as the pointer moved."),
                       ("Pull requests on the board keep themselves up to date", "The owner wanted one place to see what’s waiting on them."), ("Fix hover bug", "Fixes the bug.")]
        var held = [type]
        for (index, (title, text)) in commits.enumerated() {
            let id = note(title, text, CGRect(x: 20, y: 270 + CGFloat(index) * 220, width: 280, height: 170))
            editor.transact { $0.update(id) { $0[IsAProperty.self] = [TypeLink(type)]; $0[FieldValuesProperty.self] = FieldValues(["liked": .bool(index < 2)]) } }
            held.append(id)
        }
        var frame = ShapeRecord(Frame(frame: CGRect(x: 0, y: 0, width: 320, height: 1170)))
        frame[TitleProperty.self] = "Commits"
        editor.transact { $0.insert(frame) }
        editor.put(held, in: frame.id)
        _ = note("trailers", "Session: and its folder.\nThen Co-Authored-By, always last.", CGRect(x: 1240, y: 40, width: 240, height: 120))
        _ = note("length", "under five lines", CGRect(x: 1240, y: 1040, width: 240, height: 100))
        _ = note("longer", "as long as it needs", CGRect(x: 1240, y: 1180, width: 240, height: 100))
        editor.add(PullRequestCard(frame: CGRect(x: 1240, y: 760, width: 360, height: 121), pull: PullName("acme/canvas#212"), headline: "Keep the zoom when a board reopens"))
        _ = note("What’s new this week", "• Pull requests on the board keep themselves up to date\n• Press X to keep the highlights on while you look around",
                 CGRect(x: 1840, y: 900, width: 330, height: 200))
        window.settle()
        editor.undoHistory.seal()
    }
}

/// One play of the walkthrough, with the pointer or with the keys alone.
@MainActor private final class Play {
    enum Hands { case pointer, keys }

    let w: PromptWalk
    let hands: Hands
    /// Each step is taken back and done again.
    let takesBack: Bool
    private var number = 0
    /// How many steps changed the board, and were taken back.
    private(set) var takenBack = 0
    var editor: CanvasEditor { w.editor }

    init(_ hands: Hands, takesBack: Bool = false) throws {
        w = try PromptWalk()
        self.hands = hands
        self.takesBack = takesBack
        try w.lay()
        editor.camera = Camera(origin: CGPoint(x: -20, y: -60), zoom: 1)
        w.window.settle()
    }

    /// One step of the design. `at` puts the person where the step before left them, once it was taken back and done again.
    func step(_ name: String, showing shapes: [String] = [], at place: () throws -> Void = {}, _ body: () throws -> Void) throws {
        number += 1
        editor.undoHistory.seal()
        if takesBack { try place() }
        let before = editor.document
        try body()
        w.window.settle()
        if !shapes.isEmpty { w.look(at: try shapes.map { try w.named($0) }) }
        if takesBack { try takeBack(name, to: before) } else if hands == .pointer { try w.shoot(picture(name)) }
    }

    private func picture(_ name: String) -> String {
        "\(number < 10 ? "0" : "")\(number)-\(name.lowercased().filter { $0.isLetter || $0 == " " }.replacing(" ", with: "-"))"
    }

    /// A picture in the middle of the step under way.
    func shoot(_ name: String, _ part: String) throws { if hands == .pointer, !takesBack { try w.shoot("\(picture(name))-\(part)") } }

    /// ⌘Z until the board is as it was, and ⇧⌘Z as often again: it's as the step left it, and so is the folder.
    private func takeBack(_ name: String, to before: CanvasDocument) throws {
        while editor.editingShapeID != nil { w.press(.escape) }
        w.pause()
        let after = editor.document, keptAfter = SavedFolder(w)
        guard after != before else { return }
        takenBack += 1
        var steps: [String] = []
        while editor.document != before, steps.count < 12, editor.undoHistory.canUndo {
            steps.append(editor.undoHistory.undoName ?? "-")
            w.press(Chord("z", .command))
        }
        expect(steps.count <= 3, "\(name) takes \(steps.count) undos: \(steps)")
        _ = try require(editor.document == before ? true : nil, "\(name), taken back: \(difference(editor.document, before))")
        w.pause()
        for _ in steps { w.press(Chord("z", [.command, .shift])) }
        w.pause()
        _ = try require(editor.document == after ? true : nil, "\(name), done again: \(difference(editor.document, after))")
        // A pull is worked out off the main thread, and the folder is written once it is.
        w.wait("\(name), the folder") { w.pause(); return SavedFolder(w) == keptAfter }
    }

    /// What's not the same on two boards, by name.
    private func difference(_ a: CanvasDocument, _ b: CanvasDocument) -> String {
        let ids = Set(a.shapes.map(\.id) + b.shapes.map(\.id)).filter { a[$0] != b[$0] }
        func said(_ record: AnyShapeRecord?) -> String { record.map { "\($0[TitleProperty.self] ?? $0.kind.rawValue) \($0.props) \($0.stackingKey as Any)" } ?? "gone" }
        return ids.isEmpty ? "the order" : ids.map { "\n\(said(a[$0]))\n  is not \(said(b[$0]))" }.joined()
    }

    // MARK: Going about

    /// Goes to a shape by its name, which selects it; `titled` is what the list calls it.
    func go(to title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        try go(to: try w.named(title, file: file, line: line), titled: title, file: file, line: line)
    }

    func go(to id: ShapeID, titled title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        if hands == .pointer {
            w.look(at: [id], margin: 200)
            let frame = w.frame(id)
            // By its pill, where a click only ever selects; a skill's name is on its edge.
            w.click(at: CGPoint(x: frame.minX + 30, y: frame.minY - (editor.document[id]?.kind == Skill.kind ? 0 : 16) / editor.camera.zoom))
        } else {
            // Another of the name may come first.
            for down in 0..<4 where editor.selection != id || down == 0 {
                w.press(Chord("k", .command))
                w.type(title)
                w.wait("\(title) listed", file: file, line: line) { !w.jumps.isEmpty }
                for _ in 0..<down { w.press(.down) }
                w.press(.return)
                w.window.settle()
            }
        }
        expectEqual(editor.selection, id, "at \(title)", file: file, line: line)
    }

    /// Selects the prompt, which has no name for ⌘K to find it by: Tab goes on to it from the skill.
    func goToPrompt(file: StaticString = #fileID, line: UInt = #line) throws {
        guard hands == .keys else { return try go(to: prompt, titled: "Prompt", file: file, line: line) }
        try go(to: "commit-message", file: file, line: line)
        for _ in 0..<20 where editor.selection != prompt { w.press(.tab) }
        expectEqual(editor.selection, prompt, file: file, line: line)
    }

    /// Goes to a page and into its text, the caret at its end.
    func write(in title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        let id = try w.named(title, file: file, line: line)
        if editor.editingShapeID != id {
            try go(to: title, file: file, line: line)
            // Under a page's last line: a click on a note's words there would pick another note.
            if hands == .pointer { w.click(at: CGPoint(x: w.frame(id).maxX - 20, y: w.frame(id).maxY - 9)) } else { w.press(.return) }
        }
        expectEqual(editor.editingShapeID, id, file: file, line: line)
    }

    /// Presses a part of a shape: clicks it, or walks to it with ⌥Tab.
    func press(_ part: String, of id: ShapeID, titled title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        if hands == .pointer {
            w.look(at: [id])
            try w.click(part, of: id, file: file, line: line)
        } else {
            try walk(to: part, of: id, titled: title, file: file, line: line)
            w.press(.return)
        }
    }

    /// ⌥Tab until the keys are on a part of a shape.
    private func walk(to part: String, of id: ShapeID, titled title: String, file: StaticString, line: UInt) throws {
        if id == prompt { try goToPrompt(file: file, line: line) } else if editor.selection != id || editor.editingShapeID != nil { try go(to: id, titled: title, file: file, line: line) }
        for _ in 0..<60 where editor.focusedPart?.title.hasPrefix(part) != true { w.press(.optionTab) }
        expect(editor.focusedPart?.title.hasPrefix(part) == true, "\(part) among \(editor.shapeParts(of: id).map(\.title))", file: file, line: line)
    }

    func press(_ part: String, of title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        try press(part, of: try w.named(title, file: file, line: line), titled: title, file: file, line: line)
    }

    /// Opens the selected card to fill the window: the button by its name, or ⌘↓.
    func openFull(_ id: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        if hands == .pointer {
            w.look(at: [id])
            try w.click("Open Full Page", of: id, file: file, line: line)
        } else {
            w.press(Chord(.down, .command))
        }
        w.window.settle()
        expectEqual(editor.page, id, file: file, line: line)
    }

    /// ⌘[, back to the board with the card as it was.
    func closeFull(to id: ShapeID, file: StaticString = #fileID, line: UInt = #line) {
        w.press(Chord("[", .command))
        expectEqual(editor.page, nil, file: file, line: line)
        expectEqual(editor.selection, id, file: file, line: line)
    }

    /// Ticks a commit's `liked`, or unticks it.
    func tick(_ title: String, file: StaticString = #fileID, line: UInt = #line) throws {
        let id = try w.named(title, file: file, line: line)
        if hands == .pointer {
            w.look(at: [id])
            let row = try require(editor.rowBook?.rows(of: id).first, "a row", file: file, line: line)
            w.click(at: CGPoint(x: row.valueRect.minX + 8, y: row.rect.midY))
        } else {
            try go(to: title, file: file, line: line)
            // Out of its words, onto its one row.
            w.press(.return, .tab, Chord(" "), .escape)
        }
    }

    func all() throws {
        try make()
        try pull()
        try save()
        try tryIt()
        try keep()
        try later()
    }

    // MARK: Make it

    static let description = "Write this repository’s commit messages. Use when committing, or when asked to land a change on main."

    func make() throws {
        var skill: ShapeID?
        try step("Start a skill") {
            w.press(Chord("l"))
            if hands == .pointer { w.click(at: CGPoint(x: 400, y: 60)) } else { w.press(.return) }
            skill = w.shapes(Skill.kind).first?.id
            expect(skill != nil && editor.editingShapeID == skill, "named as it lands")
        }
        try step("Name it", showing: ["commit-message"], at: {
            // A double-click on its name.
            let tab = try require(skill.flatMap { editor.titlePillRect(of: $0) })
            w.click(at: CGPoint(x: tab.midX, y: tab.midY), count: 2)
        }) {
            w.type("commit message")
            w.press(.return)
            expectEqual(skill.flatMap { editor.document[$0]?[TitleProperty.self] }, "commit-message")
            expectEqual(FrontMatter(w.text("SKILL.md"))?.name, "commit-message")
        }
        let toDescription: () throws -> Void = { [self] in
            let page = try w.named("SKILL.md")
            try go(to: "SKILL.md")
            w.click(at: CGPoint(x: w.frame(page).midX, y: w.frame(page).minY + 60))
        }
        try step("Say when to use it", showing: ["commit-message"], at: toDescription) {
            w.type(Self.description)
            expectEqual(FrontMatter(w.text("SKILL.md"))?.description, Self.description)
        }
        try step("Write the instructions", showing: ["commit-message"], at: toDescription) {
            w.press(.return)
            // A Return more than the words have ends each list.
            w.type("# Commit messages\nSay why the change was made before what it does.\n\n## First line\n- One sentence, what changed\n\n\n## Body\n- What started it, and what was ruled out")
            expect(w.text("SKILL.md").hasSuffix("\n\n## First line\n- One sentence, what changed\n\n## Body\n- What started it, and what was ruled out"), w.text("SKILL.md"))
        }
        try step("Split off a file", showing: ["commit-message"], at: { try write(in: "SKILL.md") }) {
            w.type("\nBefore writing, read @examples")
            expectEqual(w.listed, ["New file “examples.md”"])
            w.press(.return)
            expect(w.text("SKILL.md").contains("\n- Before writing, read [examples.md](examples.md)"), w.text("SKILL.md"))
        }
        try step("Write that file", showing: ["commit-message"], at: { try write(in: "SKILL.md") }) {
            if hands == .pointer {
                w.click(at: try w.pillSpot(), count: 2)
                expectEqual(editor.selection, try w.named("examples.md"), "the link's file")
            }
            try write(in: "examples.md")
            w.type("# Good ones\nMatch how these sound, not what they’re about.")
            expectEqual(w.text("examples.md"), "# Good ones\nMatch how these sound, not what they’re about.")
        }
        try step("Pull examples off the board", showing: ["commit-message"], at: { try write(in: "examples.md") }) {
            w.type("\n=commits i liked")
            w.wait("what's liked is offered") { w.listed.contains { $0.contains("liked") } }
            expectEqual(w.listed.first, "Commits that are liked — 2 lines")
            try shoot("Pull examples off the board", "list")
            w.press(.return)
            w.wait("two lines") { pulled() == ["- Hold ⌘ to number the shapes next to the one you’re on", "- Press X to keep the highlights on while you look around"] }
        }
    }

    func pull(of page: String) -> PullAnswer? {
        guard let id = try? w.named(page), let marker = PullMarker.all(in: w.text(page)).first else { return nil }
        return editor.promptBoard?.answer(to: marker.id, on: id)
    }
    func pulled(_ page: String = "examples.md") -> [String] { pull(of: page)?.lines.map(\.text) ?? [] }

    func pull() throws {
        try step("It keeps up with the board", showing: ["commit-message", "Commits"]) {
            w.press(.escape)
            try tick("Pull requests on the board keep themselves up to date")
            w.wait("three lines") { pulled().count == 3 }
            w.pause()
            let examples = try w.named("examples.md")
            expectEqual(editor.promptBoard?.joined(examples).count, 1)
        }
        try step("Change what it pulls", showing: ["commit-message", "Commits"]) {
            try press("- Hold", of: "examples.md")
            w.wait("the formula, typed in") { editor.formulaLight?.writing != nil && w.typing?.string.hasSuffix(".title") == true }
            let field = try require(editor.card?.anchor, "the formula's field")
            let lines = try require(editor.shapeParts(of: try w.named("examples.md")).first { $0.title.hasPrefix("- Hold") }?.rect)
            expect(field.maxY <= lines.minY, "its row is above the lines it pulls: \(field) \(lines)")
            try shoot("Change what it pulls", "formula")
            for _ in ".title" { w.press(.delete) }
            w.press(.return)
            w.wait("whole notes") { pulled().first == "### Hold ⌘ to number the shapes next to the one you’re on\nThe owner wanted to get around a board without a mouse." }
            w.pause()
        }
        try step("Bring in a note", showing: ["commit-message"]) {
            let skill = try w.named("commit-message"), note = try w.named("trailers")
            if hands == .pointer {
                w.look(at: [skill, note])
                let at = w.frame(note), below = w.frame(try w.named("examples.md"))
                try w.drag(from: CGPoint(x: at.midX, y: at.midY), to: CGPoint(x: below.midX, y: below.maxY + 120)) { try shoot("Bring in a note", "drag") }
            } else {
                try go(to: "trailers")
                w.press(Chord("/"))
                w.type("move-to @commit-m")
                w.wait("where to is listed") { w.listed.contains { $0.hasPrefix("commit-message") } }
                // One takes it, and one runs the line.
                w.press(.return)
                w.press(.return)
            }
            expectEqual(editor.document[note]?.kind, StickyNote.kind, "a note stays a note")
            expectEqual(editor.document[note]?[TitleProperty.self], "trailers")
            expectEqual(editor.document[note]?.container, skill)
            try shoot("Bring in a note", "in")
            try write(in: "SKILL.md")
            w.type("\n\n\n## Landing on main\nEnd with these lines:\n{{tr")
            expect(w.listed.first?.hasPrefix("trailers — Session: and its folder.") == true, "\(w.listed)")
            w.press(.return)
            w.press(.escape)
            expect(w.text("SKILL.md").contains("\n\n## Landing on main\nEnd with these lines:\n<!--pull:"), w.text("SKILL.md"))
            w.wait("its words") { pulled("SKILL.md") == [Self.trailers] }
            w.pause()
        }
    }

    func save() throws {
        try step("Save it where Claude looks", showing: ["commit-message"]) {
            try press("Save To…", of: "commit-message")
            try w.choose("This project")
            w.wait("saved, with the note's words") { w.pause(); return w.saved("SKILL.md")?.contains("End with these lines:\n\(Self.trailers)") == true }
            expect(w.saved("trailers.md") == nil, "no file of its own")
            expect(w.saved("examples.md")?.contains("### Hold ⌘") == true, w.saved("examples.md") ?? "-")
        }
    }

    // MARK: Try it

    var prompt: ShapeID { w.shapes(PromptCard.kind).first?.id ?? ShapeID() }
    var said: String { PromptInWords(prompt, in: editor)?.turns.last?.claude.joined(separator: "\n") ?? "" }
    static let trailers = "Session: and its folder.\nThen Co-Authored-By, always last."
    static let first = "Update zoom persistence logic\n\nStores the zoom level on close and restores it on load."
    static let shorter = "Keep the zoom when a board reopens"
    static let second = "A board opens at the zoom you left it at\n\nIt used to go back to 100% every time, so you lost your place."
    /// What the person puts at the end of it.
    static let added = " It’s kept with the board."

    func tryIt() throws {
        try step("Pull out a prompt") {
            let skill = try w.named("commit-message")
            try go(to: "commit-message")
            if hands == .pointer {
                w.look(at: [skill], margin: 250)
                let frame = w.frame(skill), dot = CGPoint(x: frame.maxX + 12 / editor.camera.zoom, y: frame.midY)
                try w.drag(from: dot, to: CGPoint(x: frame.maxX + 120, y: frame.minY + 60)) { try shoot("Pull out a prompt", "drag") }
            } else {
                w.press(.commandReturn)
            }
            w.wait("a prompt") { w.shapes(PromptCard.kind).count == 1 }
            w.look(at: [skill, prompt])
            expectEqual(editor.skills(triedBy: prompt).first, skill)
            expectEqual(editor.editingShapeID, prompt)
        }
        let toWords: () throws -> Void = { [self] in
            try goToPrompt()
            w.press(.return)
        }
        try step("Write the prompt", at: toWords) {
            w.type("Write the commit message for {{change}}. Keep it {{length}}.")
            // Marked as it's typed, under whatever else marks the text.
            expectEqual((w.typing as? EditingTextView)?.highlights.count, 2)
            expectEqual(held("change"), [])
            // A note on the board is named length, so its row fills itself.
            expectEqual(held("length"), [try w.named("length")])
            w.look(at: [prompt, try w.named("length")])
        }
        try step("Put something in it", at: goToPromptAgain) {
            w.press(.escape)
            let pull = try require(w.shapes(PullRequestCard.kind).first?.id)
            if hands == .pointer {
                w.look(at: [prompt, pull])
                let row = try w.part("change", of: prompt).rect
                try w.drag(from: CGPoint(x: w.frame(pull).midX, y: w.frame(pull).midY), to: CGPoint(x: row.midX, y: row.midY)) { try shoot("Put something in it", "drag") }
            } else {
                try press("change", of: prompt, titled: "Prompt")
                w.type("acme")
                try w.shoot("\(picture("Put something in it"))-keys")
                w.press(.return)
            }
            expectEqual(editor.document[prompt]?.typed(as: PromptCard.self)?.props.values(of: "change").count, 1)
            expect(editor.document[pull] != nil, "it stays where it was")
        }
        try step("Try two lengths", at: goToPromptAgain) {
            while editor.editingShapeID != nil { w.press(.escape) }
            let longer = try w.named("longer")
            try goToPrompt()
            if hands == .pointer {
                w.look(at: [prompt, longer])
                let row = try w.part("length", of: prompt).rect
                try w.drag(from: CGPoint(x: w.frame(longer).midX, y: w.frame(longer).midY), to: CGPoint(x: row.midX, y: row.midY)) { try shoot("Try two lengths", "drag") }
            } else {
                try press("length", of: prompt, titled: "Prompt")
                w.type("longer")
                try w.shoot("\(picture("Try two lengths"))-keys")
                w.press(.return, .escape)
            }
            expectEqual(held("length").count, 2)
            expectEqual(editor.shapeParts(of: prompt).first { $0.id == AnyHashable("run") }?.title, "Run 2")
            w.look(at: [prompt])
        }
        // Picked again in the row's list, a note is taken out.
        try step("Take one out", at: goToPromptAgain) {
            try press("length", of: prompt, titled: "Prompt")
            w.type("longer")
            // The list stays open for another pick; Escape closes it.
            w.press(.return, .escape)
            expectEqual(held("length"), [try w.named("length")])
        }
        try step("See what’s sent") {
            let count = try require(editor.shapeParts(of: prompt).first { $0.title.contains("tokens") }?.title)
            while editor.editingShapeID != nil { w.press(.escape) }
            try press(count, of: prompt, titled: "Prompt")
            w.wait("turned over") { editor.accessibleDescription(of: prompt)?.value?.hasPrefix("What’s sent") == true }
            let sent = editor.accessibleDescription(of: prompt)?.value ?? ""
            // The note's words are in the sentence, with nothing about the note.
            let message = editor.promptParts?.prompt?.request(of: prompt, at: nil)?.runs.first?.message ?? ""
            expect(message.hasSuffix("Keep it under five lines."), message)
            for words in ["loaded commit-message", "you Write the commit message for", "unread examples.md, with 3 notes from the board, 0 until it asks"] { expect(sent.contains(words), "\(words) in \(sent)") }
            w.press(Chord("o"))
            w.wait("turned back") { editor.promptBoard?.look(of: prompt).isTurned == false }
        }
        try step("Run it") {
            w.press(.escape)
            w.model.queue(script: [.read("examples.md"), .text(Self.first), .end(.endTurn)])
            try goToPrompt()
            w.press(.commandReturn)
            w.wait("answered") { editor.promptBoard?.standing(of: prompt) == .finished }
            for words in [Self.first, "loaded commit-message", "read examples.md"] { expect(said.contains(words), said) }
            expect(!said.contains("trailers.md"), said)
            w.look(at: [try w.named("commit-message"), prompt])
        }
        try step("Say something back", at: toWords) {
            while editor.editingShapeID != nil { w.press(.escape) }
            w.model.queue(script: [.text(Self.shorter), .end(.endTurn)])
            try toWords()
            w.type("Shorter")
            w.press(.commandReturn)
            w.wait("answered back") { editor.promptBoard?.standing(of: prompt) == .finished && said.contains(Self.shorter) }
            expectEqual(turns.count, 2)
            w.press(.escape)
            w.look(at: [prompt])
        }
        try step("Fix a line and run again") {
            try write(in: "SKILL.md")
            if hands == .pointer { w.click(at: try w.spot(of: "what changed", end: true)) } else {
                while w.typing.map({ ($0.string as NSString).substring(to: $0.selectedRange().location).contains("## Body") }) == true { w.press(.up) }
                w.press(.up, .up, Chord(.right, .command))
            }
            w.type("\nSay what someone will notice in the app, never “Update” or “Fix”")
            expect(w.text("SKILL.md").contains("what changed\n- Say what someone will notice"), w.text("SKILL.md"))
            w.look(at: [try w.named("commit-message"), prompt])
            try shoot("Fix a line and run again", "line")
            w.press(.escape)
            w.model.queue(script: [.read("examples.md"), .text(Self.second), .end(.endTurn)])
            // It asks again from the first turn whose answer was from before the line.
            try press("Run Again", of: prompt, titled: "Prompt")
            w.wait("answered again") { editor.promptBoard?.standing(of: prompt) == .finished && said.contains("A board opens") }
            expectEqual(turns.count, 1)
            expect(editor.shapeParts(of: prompt).contains { $0.title == "Before" }, "\(editor.shapeParts(of: prompt).map(\.title))")
        }
        try step("Put the answer right") {
            try press("Claude: A board opens", of: prompt, titled: "Prompt")
            w.press(Chord(.down, .command))
            w.type(Self.added)
            try shoot("Put the answer right", "typing")
            w.press(.escape)
            expectEqual(turns.last?.edited.map(\.text), [Self.second + Self.added])
            expect(said.contains(Self.added) && said.contains("edited"), said)
            w.look(at: [prompt])
        }
    }

    private func held(_ blank: String) -> [ShapeID] {
        editor.document[prompt]?.typed(as: PromptCard.self)?.props.values(of: blank).map(\.card) ?? []
    }

    private var turns: [PromptTurn] { editor.document[prompt]?.typed(as: PromptCard.self)?.props.turns ?? [] }

    private func goToPromptAgain() throws { try goToPrompt() }

    // MARK: Keep it

    func words(_ id: ShapeID) -> String { editor.document[id]?.typed(as: StickyNote.self)?.props.text.plainText() ?? "" }

    func keep() throws {
        try step("Keep the answer") {
            let before = Set(w.shapes(StickyNote.kind).map(\.id))
            try goToPrompt()
            if hands == .pointer {
                w.look(at: [prompt], margin: 330)
                let frame = w.frame(prompt)
                try w.drag(from: answerDot(editor, prompt), to: CGPoint(x: frame.maxX + 90, y: frame.minY + 10)) { try shoot("Keep the answer", "drag") }
            } else {
                w.press(Chord("l", .command))
                w.type("keep as")
                expectEqual(w.listed, ["Keep as Note"])
                w.press(.return)
            }
            let made = try require(w.shapes(StickyNote.kind).first { !before.contains($0.id) }?.id, "a note, \(editor.document.shapes.map(\.kind))")
            expectEqual(words(made), Self.second + Self.added)
            w.look(at: [prompt, made])
        }
        try step("Add it to a note you have") {
            let note = try w.named("What’s new this week"), before = words(note)
            try goToPrompt()
            if hands == .pointer {
                w.look(at: [prompt, note])
                try w.drag(from: answerDot(editor, prompt), to: CGPoint(x: w.frame(note).midX, y: w.frame(note).midY)) { try shoot("Add it to a note you have", "drag") }
            } else {
                w.press(Chord("l", .command))
                w.type("What")
                w.press(.return)
            }
            expectEqual(words(note), before + "\n\n" + Self.second + Self.added)
            w.look(at: [prompt, note])
        }
    }

    // MARK: Later

    /// This repository's own canvas skill, in the project's folder.
    func laySkill() throws {
        let from = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: ".claude/skills/canvas")
        try FileManager.default.copyItem(at: from, to: w.project.appending(path: ".claude/skills/canvas"))
        w.watcher.fire()
        w.pause()
    }

    func later() throws {
        try laySkill()
        try step("Open one you have") {
            w.press(.escape)
            w.press(.escape)
            w.press(Chord("/"))
            w.type("skill can")
            w.wait("the canvas skill listed") { w.listed == ["canvas — this project"] }
            try shoot("Open one you have", "list")
            let before = w.shapes(SkillFile.kind).count
            w.press(.return)
            w.wait("opened") { (try? w.named("canvas")) != nil }
            let opened = try w.named("canvas"), box = w.frame(opened)
            expect(w.shapes(SkillFile.kind).count >= before + 9)
            expectEqual(editor.document.shapes.filter { $0.container == nil && $0.id != opened && $0.box != nil && w.frame($0.id).intersects(box) }.map(\.id), [], "clear of what's there")
            w.look(at: [opened])
        }
        try step("Read and edit a long page") {
            let page = try require(SkillContents(of: try w.named("canvas"), on: editor.document)?.main?.id)
            w.look(at: [page])
            try press("What will bite you", of: page, titled: "SKILL.md")
            expect(editor.shapeParts(of: page).contains { $0.title == "What will bite you, expanded" }, "\(editor.shapeParts(of: page).map(\.title))")
            // Into the part that's open, at its end.
            if hands == .pointer {
                w.look(at: [page])
                let next = try w.part("The other pages", of: page).rect
                w.click(at: CGPoint(x: next.maxX - 24, y: next.minY - 14))
            } else { w.press(.escape, .return, Chord(.down, .command)) }
            let was = editor.document[page]?.typed(as: SkillFile.self)?.props.text ?? ""
            w.type("\nMine.")
            let now = editor.document[page]?.typed(as: SkillFile.self)?.props.text ?? ""
            // Its last lines are a list, which goes on.
            expect(now.count == was.count + 8 && now.contains("\n- Mine.\n\n## The other pages"), "\(was.count) → \(now.count): \(now.components(separatedBy: "Mine.").first?.suffix(80) ?? "")")
            w.press(.escape)
            w.look(at: [page])
            // The whole of it, filling the window.
            try openFull(page)
            try shoot("Read and edit a long page", "full")
            if hands == .pointer, !takesBack { try w.shoot("\(picture("Read and edit a long page"))-full-dark", dark: true) }
            closeFull(to: page)
        }
        try step("Open a run the same way") {
            try goToPrompt()
            try openFull(prompt)
            try shoot("Open a run the same way", "full")
            if hands == .pointer, !takesBack { try w.shoot("\(picture("Open a run the same way"))-full-dark", dark: true) }
            closeFull(to: prompt)
        }
        // A card of another kit, far from the skill and gone after.
        editor.turn(EngineeringKit.self, on: true)
        _ = try drawnInProcess(#"api "Orders API" server: "api.shop.dev/v1" endpoints: "GET /orders\nPOST /orders\nGET /orders/{id}""#, on: editor)
        let api = try w.named("Orders API")
        try step("Open any long card this way") {
            if hands == .pointer {
                w.look(at: [api])
                let frame = w.frame(api)
                w.click(at: CGPoint(x: frame.midX, y: frame.minY + 8))
            } else {
                try go(to: "Orders API")
            }
            try openFull(api)
            try shoot("Open any long card this way", "full")
            closeFull(to: api)
        }
        editor.transact("Delete") { $0.delete([api]) }
        try step("Claude Code changes a file", showing: ["commit-message"]) {
            w.pause()
            try edit("SKILL.md") { $0.replacing("- What started it, and what was ruled out", with: "- What started it, and what was ruled out\n- Anything left for later") }
            w.wait("the card says so") { w.text("SKILL.md").contains("- Anything left for later") }
            expectEqual(editor.promptBoard?.newLines(of: try w.named("SKILL.md")).count, 1)
        }
        try step("A pulled line is changed", showing: ["commit-message"]) {
            w.pause()
            try edit("examples.md") { $0.replacing("Press X to keep the highlights on while you look around", with: "Add a shortcut to pin highlights") }
            let page = try w.named("examples.md")
            w.wait("it asks") { editor.promptBoard?.notice(of: page) != nil }
            expectEqual(editor.shapeParts(of: page).map(\.title).filter { $0.hasPrefix("Keep") }, ["Keep Formula", "Keep Text"])
            w.look(at: [try w.named("commit-message")])
            try shoot("A pulled line is changed", "asks")
            try press("Keep Formula", of: "examples.md")
            w.wait("put back") { w.pause(); return w.saved("examples.md")?.contains("Press X to keep") == true }
        }
        try step("Nothing to pull", showing: ["commit-message", "Commits"]) {
            for title in ["Hold ⌘ to number the shapes next to the one you’re on", "Press X to keep the highlights on while you look around", "Pull requests on the board keep themselves up to date"] { try tick(title) }
            w.wait("nothing") { pull(of: "examples.md") == .nothing("no liked commits") }
            w.wait("nor in the folder") { w.pause(); return w.saved("examples.md") == "# Good ones\nMatch how these sound, not what they’re about.\n" }
        }
        try step("Rename or remove a file", showing: ["commit-message"]) {
            let page = try w.named("examples.md"), main = try w.named("SKILL.md")
            if hands == .pointer {
                w.look(at: [page])
                w.click(at: CGPoint(x: w.frame(page).minX + 40, y: w.frame(page).minY - 16 / editor.camera.zoom), count: 2)
                w.press(Chord("a", .command))
                w.type("good-ones")
            } else {
                try go(to: "examples.md")
                w.press(Chord("/"))
                w.type("title good-ones")
            }
            w.press(.return)
            expectEqual(editor.document[page]?[TitleProperty.self], "good-ones.md")
            expect(w.text("SKILL.md").contains("[good-ones.md](good-ones.md)"), w.text("SKILL.md"))
            w.wait("so does the folder") { w.pause(); return w.saved("good-ones.md") != nil && w.saved("examples.md") == nil }
            try go(to: "good-ones.md")
            w.press(.delete)
            expect(editor.document[page] == nil)
            expect(editor.shapeParts(of: main).contains { $0.title == "good-ones.md, missing" }, "\(editor.shapeParts(of: main).map(\.title))")
            w.wait("in the Trash") { w.pause(); return w.saved("good-ones.md") == nil }
            expect(w.trash.trashed.contains("good-ones.md"))
        }
        try step("Run without signing in") {
            w.model.signedIn = nil
            try goToPrompt()
            w.press(.commandReturn)
            w.wait("it says so") { editor.promptBoard?.notice(of: prompt)?.words.contains("Not signed in") == true }
            expect(editor.shapeParts(of: prompt).contains { $0.title == "Not signed in to Claude: Settings…" }, "\(editor.shapeParts(of: prompt).map(\.title))")
            w.look(at: [prompt], margin: 200)
        }
    }

    /// Changes a file of the skill in its folder, as another program does.
    private func edit(_ path: String, _ change: (String) -> String) throws {
        let file = w.project.appending(path: ".claude/skills/commit-message/\(path)")
        try change(try String(contentsOf: file, encoding: .utf8)).write(to: file, atomically: true, encoding: .utf8)
        w.watcher.fire()
    }
}

/// What the skill's folder has, once it's been saved.
private struct SavedFolder: Equatable {
    var files: [String: String] = [:]

    @MainActor init(_ w: PromptWalk) {
        for path in ["SKILL.md", "examples.md", "good-ones.md"] { files[path] = w.saved(path) }
    }
}

@MainActor let promptWalkTests = Suite("The Prompt kit's design, played", [
    test("with the pointer") {
        let play = try Play(.pointer)
        defer { play.w.board.close() }
        try play.all()
    },
    test("with the keys alone") {
        let play = try Play(.keys)
        defer { play.w.board.close() }
        try play.all()
        expectEqual(play.w.clicks, 0)
    },
    test("each step undone and redone") {
        let play = try Play(.pointer, takesBack: true)
        defer { play.w.board.close() }
        try play.all()
        // All but what's no change to the board: what's sent, a turn asked again, an answer to a question, a run refused.
        expectEqual(play.takenBack, 27)
    },
])
