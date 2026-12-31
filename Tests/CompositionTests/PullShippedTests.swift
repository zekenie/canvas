import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Formulas
import Geometry
import LanguageModels
import Clipboard
import Prompts
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// Pulled lines on the shipped list: the formula a page holds opens in the product's own formula field, over its lines.

/// A page of a skill that pulls two notes' titles, in a window.
@MainActor private struct PulledPage {
    let editor: CanvasEditor
    let window: NSWindow
    let page: ShapeID
    let notes: [ShapeID]
    private let scheduler = ManualScheduler()

    init(_ pasteboard: NSPasteboard) throws {
        editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, pasteboard: pasteboard, model: ScriptedLanguageModel())
        window = windowed(editor).0
        editor.turn(PromptKit.self, on: true)
        var skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 0, width: 520, height: 500)))
        skill[TitleProperty.self] = "examples"
        var page = ShapeRecord(SkillFile(frame: CGRect(x: 24, y: 40, width: 420, height: 200), text: "# Good ones\n\n<!--pull:a1-->\n"))
        page[TitleProperty.self] = "examples.md"
        let notes = ["One", "Two"].enumerated().map { index, title in
            var note = ShapeRecord(StickyNote(frame: CGRect(x: 600, y: CGFloat(index) * 220, width: 200, height: 200)))
            note[TitleProperty.self] = title
            return note
        }
        page[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText("{sticky-note}.title"))])
        editor.transact { transaction in
            transaction.insert(skill)
            transaction.insert(page)
            for note in notes { transaction.insert(note) }
        }
        editor.put([page.id], in: skill.id)
        editor.undoHistory.seal()
        (self.page, self.notes) = (page.id, notes.map(\.id))
        wait("answered") { lights(of: page.id) == notes.map { [$0.id] } }
    }

    func wait(_ what: String, file: StaticString = #fileID, line: UInt = #line, until done: () -> Bool) {
        spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(200))
            return done()
        }, timeout: 20)
        expect(done(), "\(what): \(editor.shapeParts(of: page).map(\.title))", file: file, line: line)
    }

    func parts(of page: ShapeID) -> [ShapePart] { editor.shapeParts(of: page).filter { $0.id.base is PulledRow } }
    func lights(of page: ShapeID) -> [[ShapeID]] { parts(of: page).map(\.lights) }
    func focus(_ index: Int) throws { expect(editor.focusPart(try require(parts(of: page).dropFirst(index).first).id, of: page)) }
}

@MainActor private func pulledPage(_ body: @MainActor (PulledPage) throws -> Void) throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    try body(PulledPage(pasteboard))
}

@MainActor let pullShippedTests = Suite("Pulled lines, as shipped", [
    test("Return on a line opens the formula over the pull's lines, and Escape closes it") {
        try pulledPage { it in
            try it.focus(0)
            KeyDriver(it.window).send(Chord("\r"))
            it.wait("open") { it.editor.formulaLight?.writing?.cell == FormulaCell(it.page, "$pull:a1") }
            try shoot(it.window.contentView, "formula-open")
            it.window.type("\u{1b}")
            it.wait("closed") { it.editor.formulaLight?.writing == nil }
        }
    },
    test("⌘↓ on a line goes to its note") {
        try pulledPage { it in
            try it.focus(1)
            KeyDriver(it.window).send(Chord(.down, .command))
            expectEqual(it.editor.selectedShapeIDs, [it.notes[1]])
        }
    },
    test("Delete on a line takes the pull, and off one the page") {
        try pulledPage { it in
            try it.focus(1)
            KeyDriver(it.window).send(.delete)
            expectEqual(it.editor.document[it.page]?.typed(as: SkillFile.self)?.props.text, "# Good ones\n\n")
            expect(it.editor.document[it.page]?[FormulasProperty.self] == nil)
            it.editor.undo()
            it.wait("back") { it.lights(of: it.page).count == 2 }
            it.editor.selectedShapeIDs = [it.page]
            KeyDriver(it.window).send(.delete)
            expect(it.editor.document[it.page] == nil)
        }
    },
    test("a duplicate of the page keeps up by a formula of its own") {
        try pulledPage { it in
            let copy = try require(it.editor.duplicate([it.page], offsetBy: CGPoint(x: 20, y: 20)).first)
            it.wait("its lines") { it.lights(of: copy) == it.notes.map { [$0] } }
            it.editor.transact { $0.update(copy, as: SkillFile.self) { $0.props.text = "" } }
            expect(it.editor.document[copy]?[FormulasProperty.self] == nil)
            expect(it.editor.document[it.page]?[FormulasProperty.self]?["$pull:a1"] != nil)
        }
    },
])

/// Where `PROMPT_SHOTS` says, as the kit's own pictures.
@MainActor private func shoot(_ view: NSView?, _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["PROMPT_SHOTS"], let view else { return }
    let picture = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: picture)
    try picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("pull/\(name).png"))
}
