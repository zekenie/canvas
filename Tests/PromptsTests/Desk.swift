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

/// A board that runs its prompts against a scripted model.
@MainActor
struct Desk {
    let h: EditorHarness
    let model: ScriptedLanguageModel

    init(model: ScriptedLanguageModel = ScriptedLanguageModel(), pasteboard: NSPasteboard? = nil, reducesMotion: Bool = true, registry: Registry? = nil,
         extra: [any CanvasPlugin] = []) throws {
        self.model = model
        if let registry {
            h = EditorHarness { CanvasEditor(registry: registry, document: CanvasDocument(), scheduler: $0) }
        } else {
            h = try EditorHarness(plugins: Self.plugins(model, pasteboard: pasteboard, reducesMotion: reducesMotion) + extra)
        }
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(PromptKit.self, on: true)
        h.editor.undoHistory.seal()
    }

    static func plugins(_ model: ScriptedLanguageModel, pasteboard: NSPasteboard? = nil, reducesMotion: Bool = true) -> [any CanvasPlugin] {
        promptPlugins().map { plugin -> any CanvasPlugin in plugin.id == "joins-with-links" ? draggedLinks() : plugin
        }.map { plugin in
            if plugin is LanguageModelsPlugin { return LanguageModelsPlugin(model: model) }
            if plugin is PromptsPlugin {
                return PromptsPlugin(folders: SkillFolders(home: URL(filePath: "/nowhere", directoryHint: .isDirectory))) { reducesMotion }
            }
            return plugin
        } + (pasteboard.map { [LentPasteboard(pasteboard: $0)] } ?? [])
    }

    var editor: CanvasEditor { h.editor }
    var board: PromptBoard { editor.promptBoard! }
    var runs: any PromptRunning { editor.promptParts!.runs! }

    func card(_ prompt: ShapeID) -> PromptCard { editor.shape(inFile: prompt)!.typed(as: PromptCard.self)!.props }
    func turns(_ prompt: ShapeID) -> [String] { card(prompt).turns.map { $0.text.plainText() } }
    func runsOf(_ prompt: ShapeID) -> [PromptRun] { board.runs(of: prompt)?.runs ?? [] }
    /// What's kept of the last turn, one for each of its runs.
    func kept(_ prompt: ShapeID) -> [PromptAnswer] { card(prompt).turns.last.map { editor.file.answers(to: $0.id) } ?? [] }
    /// What a mention of it gives.
    func latest(_ prompt: ShapeID) -> String? { editor.file.latestAnswer(of: prompt)?.text }
    func buttons(_ prompt: ShapeID) -> [String] { editor.shapeParts(of: prompt).map(\.title).filter { !$0.hasPrefix("Arrow ") } }
    /// The button of its foot.
    func button(_ prompt: ShapeID) -> String? { editor.shapeParts(of: prompt).first { $0.id == AnyHashable("run") }?.title }
    /// How many tokens its foot says.
    func count(_ prompt: ShapeID) -> String? { editor.shapeParts(of: prompt).first { $0.id == AnyHashable("sent") }?.title }
    func words(_ prompt: ShapeID) -> PromptInWords { PromptInWords(prompt, in: editor)! }
    /// What's under the last turn: what was read, the answer, and how it stands.
    func says(_ prompt: ShapeID) -> [String] { words(prompt).turns.last?.claude ?? [] }

    /// Writes in the box, as typing there does.
    func write(_ words: String, on prompt: ShapeID) {
        editor.transact("Typing") { $0.update(prompt, as: PromptCard.self) { $0.props.text = MentionText([.text(words)]) } }
    }

    func models(_ models: [String], on prompt: ShapeID) { editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.models = models } } }

    /// Presses a button of a card, by its name.
    func press(_ title: String, on prompt: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        try require(editor.shapeParts(of: prompt).last { $0.title == title }, "no \(title) among \(buttons(prompt))", file: file, line: line).press(editor)
    }

    /// Where the dot of one of its answers is, oldest first; a negative one counts from the last.
    func dot(_ prompt: ShapeID, of index: Int = -1) -> CGPoint {
        let frame = editor.shapeContext.frame(of: prompt)!, answers = editor.shapeContext.geometry(of: prompt)!.parts.filter(\.isConnectable)
        return CGPoint(x: frame.maxX + 12, y: answers[index < 0 ? answers.count + index : index].rect.midY)
    }

    /// Clicks the middle of a button of a card, as the pointer does.
    func click(_ title: String, of prompt: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        let part = try require(editor.shapeParts(of: prompt).last { $0.title == title }, "no \(title) among \(buttons(prompt))", file: file, line: line)
        h.click(at: h.view(part.rect.center))
    }

    /// Turns the run loop until `done`, then lets the words of a moment be drawn.
    @discardableResult
    func until(_ done: () -> Bool, file: StaticString = #fileID, line: UInt = #line) -> Bool {
        let did = spinRunLoop(until: done, timeout: 5, file: file, line: line)
        h.wait(60)
        return did
    }

    /// Until its last press is over and kept.
    @discardableResult
    func over(_ prompt: ShapeID, file: StaticString = #fileID, line: UInt = #line) -> Bool {
        until({ self.board.runs(of: prompt) == nil && !self.kept(prompt).isEmpty }, file: file, line: line)
    }

    /// The arrow from a skill to a prompt that tries it.
    func join(_ prompt: ShapeID, to skill: ShapeID) {
        let registry = editor.registry
        editor.transact { _ = $0.join(prompt, to: skill, by: registry) }
    }

    func fill(_ prompt: ShapeID, _ blank: String = "it", with cards: [(ShapeID, String)], of turn: PartID? = nil) {
        editor.transact { tx in for (card, label) in cards { tx.put(card, called: label, in: prompt, at: blank, of: turn) } }
    }

    /// Lets the run loop take in what's on its way, where there's nothing to wait for.
    func settle() {
        for _ in 0..<20 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
        h.wait(60)
    }

    func run(_ prompts: ShapeID...) { runs.run(prompts) }

    /// Presses the button for an answer of `text`, to its end, what's asked first written in the box where any is given.
    func answer(_ prompt: ShapeID, to words: String? = nil, _ text: String, file: StaticString = #fileID, line: UInt = #line) {
        if let words { write(words, on: prompt) }
        let was = card(prompt).turns.last?.id
        model.queue(text)
        run(prompt)
        until({ self.card(prompt).turns.last?.id != was && self.board.runs(of: prompt) == nil && self.kept(prompt).last?.text == text }, file: file, line: line)
    }

    /// Presses the button and plays `script`, to its end.
    func run(_ prompt: ShapeID, _ script: [ScriptedStep], file: StaticString = #fileID, line: UInt = #line) {
        let answered = model.answered
        model.queue(script: script)
        run(prompt)
        until({ self.model.answered == answered + 1 && self.board.runs(of: prompt) == nil }, file: file, line: line)
    }

    /// Stops everything and waits for the turns taken to be given back, as a test that holds runs must before it ends.
    func end(_ prompts: [ShapeID]) {
        for prompt in prompts { runs.stop(prompt, at: nil) }
        model.release()
        settle()
    }
}

/// The editor's pasteboard, the test's own, as Clipboard lends the app's.
private struct LentPasteboard: CanvasPlugin {
    let pasteboard: NSPasteboard
    var id: PluginID { "lent-pasteboard" }

    func register(into registrar: inout PluginRegistrar) {
        let pasteboard = pasteboard
        registrar.pasteboard { _ in pasteboard }
    }
}
