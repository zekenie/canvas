import Adornments
import AppKit
import Canvas
import CanvasTesting
import Clipboard
import CoreGraphics
import Formulas
import LanguageModels
import Mentions
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// A skill and its notes as shipped: a copy of the skill has its own of the notes in it.

/// A skill on a shipped board whose page uses a note outside it, answered and at rest.
@MainActor private struct UsedNote {
    let h: EditorHarness, skill: ShapeID, page: ShapeID, note: ShapeID

    init(_ pasteboard: NSPasteboard) {
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        h.editor.turn(PromptKit.self, on: true)
        let h = h
        @MainActor func put<P: ShapeProps>(_ props: P, _ title: String, in home: ShapeID? = nil) -> ShapeID {
            var record = ShapeRecord(props)
            record[TitleProperty.self] = title
            h.editor.transact { $0.insert(record) }
            if let home { h.editor.put([record.id], in: home) }
            return record.id
        }
        skill = put(Skill(frame: CGRect(x: 0, y: 0, width: 900, height: 500)), "commit-message")
        page = put(SkillFile(frame: CGRect(x: 24, y: 40, width: 420, height: 100), text: ""), "SKILL.md", in: skill)
        note = put(StickyNote(frame: CGRect(x: 1200, y: 200, width: 200, height: 120), text: MentionText(plain: "plainly")), "tone")
        h.editor.transact("Draw") { [page] tx in
            tx.byAgent = true
            tx.update(page, as: SkillFile.self) { $0.props.text = "Be {{tone}}.\n" }
        }
        spinRunLoop(until: { h.scheduler.advance(by: .milliseconds(200)); return h.editor.formulas?.isBusy != true && !Said(h.editor).said(page).isEmpty }, timeout: 20)
        h.wait(2000)
        h.editor.undoHistory.seal()
    }
}

/// What the pages of an editor say.
@MainActor private struct Said {
    let editor: CanvasEditor
    init(_ editor: CanvasEditor) { self.editor = editor }
    private func text(_ page: ShapeID) -> String { editor.file.record(page)?.typed(as: SkillFile.self)?.props.text ?? "" }
    func said(_ page: ShapeID) -> [String] { PullMarker.all(in: text(page)).flatMap { editor.promptBoard?.answer(to: $0.id, on: page)?.lines.map(\.text) ?? [] } }
    /// The page as its folder and a prompt have it.
    func out(_ page: ShapeID) -> String { PulledLines(editor.file[PulledLinesProperty.self]).writtenOut(text(page), of: page) }
    var pages: [ShapeID] { editor.document.shapes.filter { $0.kind == SkillFile.kind }.map(\.id) }
}

@MainActor private func used(_ body: @MainActor (UsedNote, NSPasteboard) throws -> Void) throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try body(UsedNote(pasteboard), pasteboard)
}

@MainActor let skillNotesShippedTests = Suite("A skill's notes, as shipped", [
    test("a skill duplicated after its note was deleted says the note's last words too") {
        try used { it, _ in
            let s = Said(it.h.editor)
            it.h.editor.deleteShapes([it.note])
            it.h.wait(2000)
            _ = it.h.editor.duplicate([it.skill], offsetBy: CGPoint(x: 0, y: 1500))
            it.h.wait(3000)
            let copy = try require(s.pages.first { $0 != it.page })
            expectEqual(s.said(copy), ["plainly"])
            expect(s.out(copy).hasSuffix("Be plainly.\n"), s.out(copy))
        }
    },
    test("a skill copied into another file says what its note said") {
        try used { it, pasteboard in
            it.h.editor.selection = it.skill
            it.h.editor.perform(.copy)
            let there = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
            there.editor.turn(PromptKit.self, on: true)
            there.editor.perform(.paste)
            for _ in 0..<20 { there.wait(200) }
            let s = Said(there.editor), page = try require(s.pages.first)
            expectEqual(s.said(page), ["plainly"])
            expect(s.out(page).hasSuffix("Be plainly.\n"), s.out(page))
        }
    },
    test("a skill cut and pasted back after its note went says the last words") {
        try used { it, _ in
            let s = Said(it.h.editor)
            it.h.editor.deleteShapes([it.note])
            it.h.wait(2000)
            it.h.editor.selection = it.skill
            it.h.editor.perform(.cut)
            it.h.wait(2000)
            it.h.editor.perform(.paste)
            it.h.wait(3000)
            let page = try require(s.pages.first)
            expectEqual(s.said(page), ["plainly"])
            expect(s.out(page).hasSuffix("Be plainly.\n"), s.out(page))
        }
    },
    test("a copy of the skill has its own of the notes in it, and shares those outside") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        h.editor.turn(PromptKit.self, on: true)
        @MainActor func put<P: ShapeProps>(_ props: P, _ title: String, in home: ShapeID? = nil) -> ShapeID {
            var record = ShapeRecord(props)
            record[TitleProperty.self] = title
            h.editor.transact { $0.insert(record) }
            if let home { h.editor.put([record.id], in: home) }
            return record.id
        }
        @MainActor func note(_ words: String, _ title: String, x: CGFloat, in home: ShapeID? = nil) -> ShapeID {
            put(StickyNote(frame: CGRect(x: x, y: 200, width: 200, height: 120), text: MentionText(plain: words)), title, in: home)
        }
        let skill = put(Skill(frame: CGRect(x: 0, y: 0, width: 900, height: 500)), "commit-message")
        let page = put(SkillFile(frame: CGRect(x: 24, y: 40, width: 420, height: 100), text: ""), "SKILL.md", in: skill)
        let outside = note("plainly", "tone", x: 1200), held = note("British", "spelling", x: 500, in: skill)
        @MainActor func text(_ page: ShapeID) -> String { h.editor.document[page]?.typed(as: SkillFile.self)?.props.text ?? "" }
        @MainActor func names(_ page: ShapeID) -> [ShapeID] {
            let kept = h.editor.document[page]?[FormulasProperty.self]?.bySlot ?? [:]
            return kept.sorted { $0.key < $1.key }.flatMap { slot -> [ShapeID] in slot.value.formula.map { Array($0.names.values) } ?? [] }
        }
        h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(page, as: SkillFile.self) { $0.props.text = "{{tone}} and {{spelling}}" }
        }
        spinRunLoop(until: { h.scheduler.advance(by: .milliseconds(200)); return h.editor.formulas?.isBusy != true && names(page).count == 2 }, timeout: 20)
        expectEqual(Set(names(page)), [outside, held])
        let copy = try require(h.editor.duplicate([skill], offsetBy: CGPoint(x: 0, y: 1200)).first)
        let contents = h.editor.shapeContext.contents(of: copy).compactMap { h.editor.document[$0] }
        let copied = try require(contents.first { $0.kind == SkillFile.kind }?.id), own = try require(contents.first { $0.kind == StickyNote.kind }?.id)
        expect(own != held)
        spinRunLoop(until: { h.scheduler.advance(by: .milliseconds(200)); return h.editor.formulas?.isBusy != true && Set(names(copied)) == [outside, own] }, timeout: 20)
        expectEqual(Set(names(copied)), [outside, own], text(copied))
        let used = { @MainActor (id: ShapeID) in h.editor.adornmentFrames(of: id).compactMap { $0.label.text } }
        expectEqual(used(outside), ["tone", "SKILL.md", "+1"])
        expectEqual(used(held), ["spelling", "SKILL.md"])
        expectEqual(used(own), ["spelling", "SKILL.md"])
    },
    test("a prompt an agent writes has its blank filled by the note of its name, and copied with the skill it takes the copy of the note") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
        h.editor.turn(PromptKit.self, on: true)
        @MainActor func put<P: ShapeProps>(_ props: P, _ title: String) -> ShapeID {
            var record = ShapeRecord(props)
            record[TitleProperty.self] = title
            h.editor.transact { $0.insert(record) }
            return record.id
        }
        let skill = put(Skill(frame: CGRect(x: 0, y: 0, width: 900, height: 500)), "commit-message")
        let note = put(StickyNote(frame: CGRect(x: 500, y: 200, width: 200, height: 120), text: MentionText(plain: "under five lines")), "length")
        h.editor.put([note], in: skill)
        let prompt = put(PromptCard(frame: CGRect(x: 1200, y: 0, width: 360, height: 46), text: ""), "")
        h.editor.transact("Draw") { tx in
            tx.byAgent = true
            tx.update(prompt, as: PromptCard.self) { $0.props.text = "Keep it {{length}}." }
        }
        @MainActor func held(_ id: ShapeID) -> [ShapeID] { h.editor.document[id]?.typed(as: PromptCard.self)?.props.values(of: "length").map(\.card) ?? [] }
        h.wait(1000)
        expectEqual(held(prompt), [note])
        @MainActor func message(_ id: ShapeID) -> [String] { h.editor.promptParts?.prompt?.request(of: id, at: nil)?.runs.map(\.message) ?? [] }
        expectEqual(message(prompt), ["Keep it under five lines."])
        let copies = h.editor.duplicate([skill, prompt], offsetBy: CGPoint(x: 0, y: 1200))
        let other = try require(copies.first { h.editor.document[$0]?.kind == PromptCard.kind })
        let own = try require(copies.flatMap { h.editor.shapeContext.contents(of: $0) }.first { h.editor.document[$0]?.kind == StickyNote.kind })
        expect(own != note)
        expectEqual(held(other), [own])
        let alone = try require(h.editor.duplicate([prompt], offsetBy: CGPoint(x: 600, y: 0)).first)
        expectEqual(held(alone), [note])
    },
])
