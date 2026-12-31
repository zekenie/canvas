import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Formulas
import Geometry
import LanguageModels
import Mentions
import Prompts
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// The Prompt kit: the states of one track, added to `galleryStates` (GalleryTypesLook.swift) as `promptStates`, files `Prompt-*`: a skill and a
// prompt beside it, in each of the ways a prompt stands.

/// A skill of three files, one not linked and one with a formula's line, a note the formula finds, and a prompt.
@MainActor
private func board(_ stage: GalleryStage) throws -> (skill: ShapeID, prompt: ShapeID) {
    let editor = stage.editor
    editor.turn(PromptKit.self, on: true)
    var skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 468, height: 560)))
    skill[TitleProperty.self] = "commit-message"
    let prompt = ShapeRecord(PromptCard(frame: CGRect(x: 560, y: 40, width: 360, height: 46), text: "Write a commit message for the zoom change."))
    var note = ShapeRecord(StickyNote(frame: CGRect(x: 560, y: 380, width: 200, height: 160), text: "Keep the zoom per board"))
    note[TitleProperty.self] = "Zoom"
    editor.transact { [skill, note] transaction in
        transaction.insert(skill)
        transaction.insert(prompt)
        transaction.insert(note)
        let files: [(String, String, CGFloat)] = [
            ("SKILL.md", "---\nname: commit-message\ndescription: Writes commit messages for this project\n---\n\nRead [examples.md](examples.md) first.\n\n## Subject\n\nSay why.\n", 40),
            ("examples.md", "# Good\n\n<!--pull:a-->\n", 340), ("notes.md", "Nothing links here.", 476),
        ]
        for (path, text, y) in files {
            let file = transaction.addFile(SkillFile(frame: CGRect(x: 24, y: y, width: 420, height: 60), text: text), at: FilePath(path)!, to: skill.id)
            if path == "examples.md", let file { transaction.update(file) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a": KeptFormula(FormulaText("{sticky-note}.title"))]) } }
        }
    }
    stage.spin()
    return (skill.id, prompt.id)
}

/// Presses Run, the answer as `script` says it, and waits for it to stand as `standing`.
@MainActor
private func run(_ prompt: ShapeID, _ script: [ScriptedStep], until standing: PromptStanding, on stage: GalleryStage) throws {
    stage.model.queue(script: script)
    try require(stage.editor.promptParts?.runs).run([prompt])
    // The runner says an answer's words on the editor's clock, a few times a second.
    spinRunLoop(until: {
        stage.scheduler.advance(by: .seconds(1))
        return stage.editor.promptBoard?.standing(of: prompt) == standing
    }, timeout: 20)
    stage.scheduler.advance(by: .seconds(1))
    stage.spin()
}

/// Writes a blank in the prompt and a note named for it, which fills it.
@MainActor
@discardableResult
private func length(in prompt: ShapeID, on stage: GalleryStage) throws -> ShapeID {
    var note = ShapeRecord(StickyNote(frame: CGRect(x: 780, y: 380, width: 200, height: 160), text: "under five lines"))
    note[TitleProperty.self] = "length"
    stage.editor.transact { [note] in
        $0.insert(note)
        $0.update(prompt, as: PromptCard.self) { $0.props.text = "Write a commit message for the zoom change. Keep it {{length}}." }
        _ = $0.put(note.id, called: "length", in: prompt, at: "length")
    }
    stage.spin()
    return note.id
}

private let size = CGSize(width: 980, height: 620)

@MainActor
private func shot(_ file: String, _ draws: String, _ then: @escaping @MainActor (GalleryStage, ShapeID) throws -> Void = { _, _ in }) -> GalleryState {
    GalleryState(file, draws, size: size) { stage in
        let made = try board(stage)
        try then(stage, made.prompt)
        stage.look(at: CGPoint(x: -20, y: -30))
        _ = stage.picture()
        stage.spin()
        return .image(stage.picture())
    }
}

let promptStates: [GalleryState] = MainActor.assumeIsolated {
    [
        shot("Prompt-ready", "a skill (a page that links one file, a formula's line in it, one not linked) and a prompt not yet run"),
        shot("Prompt-running", "the prompt while its answer is written") { stage, prompt in
            try run(prompt, [.text("Keep the zoom"), .hold, .end(.endTurn)], until: .running, on: stage)
        },
        shot("Prompt-finished", "the prompt with its answer under what it was asked, and its box for a reply") { stage, prompt in
            try run(prompt, [.text("Keep the zoom when a board reopens"), .end(.endTurn)], until: .finished, on: stage)
        },
        shot("Prompt-thread", "a thread of two turns: the skill loaded and a file read, an answer, a reply and its answer, and the box for the next") { stage, prompt in
            let skill = try require(stage.editor.document.shapes.first { $0.typed(as: Skill.self) != nil }?.id)
            stage.editor.transact { _ = $0.join(prompt, to: skill, by: stage.editor.registry) }
            try run(prompt, [.read("examples.md"), .text("Keep the zoom when a board reopens\n\nA board used to open at 100% wherever you had left it."), .end(.endTurn)], until: .finished, on: stage)
            stage.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.text = "Say what someone will notice" } }
            try run(prompt, [.text("A board opens at the zoom you left it at"), .end(.endTurn)], until: .finished, on: stage)
        },
        shot("Prompt-note-row", "a blank filled by the note with its name, the row showing the note's words") { stage, prompt in
            try length(in: prompt, on: stage)
        },
        shot("Prompt-note-old", "the answer once that note says something else: from before your change, and the button asks again") { stage, prompt in
            let note = try length(in: prompt, on: stage)
            try run(prompt, [.text("Keep the zoom when a board reopens"), .end(.endTurn)], until: .finished, on: stage)
            stage.editor.transact { $0.update(note, as: StickyNote.self) { $0.props.text = "one line" } }
            stage.spin()
        },
        shot("Prompt-failed", "the prompt when the call failed") { stage, prompt in
            try run(prompt, [.fail(.overloaded)], until: .failed, on: stage)
        },
        shot("Prompt-kit-off", "the same board with the kit off: everything drawn, no Try It") { stage, _ in
            stage.editor.turn(PromptKit.self, on: false)
            stage.spin()
        },
    ]
}
