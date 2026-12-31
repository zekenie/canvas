import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Find
import Frames
import GitHub
import LanguageModels
import Mentions
import Prompts
import References
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import Titles

// Reference pills as the app has them, put in a prompt: each sends what its original would, from another board.

@MainActor let promptPillShippedTests = Suite("References in a prompt, as shipped", [
    test("pills for a note, a frame, a skill and a row on another board send and are called as their originals are; one that looks for its shape does too") {
        let registry = try Registry(plugins: ShippedPlugins.plugins(model: ScriptedLanguageModel()) + [ledgersPlugin])
        let scheduler = ManualScheduler()
        let editor = CanvasEditor(registry: registry, document: CanvasDocument(), scheduler: scheduler)
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        editor.turn(PromptKit.self, on: true)
        var vault = ShapeRecord(Subboard(frame: CGRect(x: 0, y: 0, width: 240, height: 180)))
        vault[TitleProperty.self] = "vault"
        editor.transact { $0.insert(vault) }
        let board = BoardID(owner: vault.id)
        var note = ShapeRecord(StickyNote(frame: CGRect(x: 0, y: 0, width: 200, height: 200), text: "Write like a log."))
        note[TitleProperty.self] = "Voice"
        var frame = ShapeRecord(Frame(frame: CGRect(x: 300, y: 0, width: 300, height: 300)))
        frame[TitleProperty.self] = "Examples"
        let inside = ShapeRecord(StickyNote(frame: CGRect(x: 320, y: 40, width: 200, height: 200), text: "Good one"))
        var skill = ShapeRecord(Skill(frame: CGRect(x: 0, y: 500, width: 400, height: 300)))
        skill[TitleProperty.self] = "tone"
        let row = RosterRow(name: "refund")
        var ledger = ShapeRecord(Ledger(CGRect(x: 700, y: 0, width: 200, height: 80), rows: [row]))
        ledger[TitleProperty.self] = "Stripe"
        editor.transact(on: board) { t in
            t.insert(note); t.insert(frame); t.insert(inside); t.insert(skill); t.insert(ledger)
            t.setContainer(inside.id, to: frame.id)
            t.addFile(SkillFile(frame: CGRect(x: 24, y: 540, width: 340, height: 100), text: "Be brief.\n"), at: .main, to: skill.id)
        }
        @MainActor func ask(_ props: Reference, _ y: CGFloat) -> ShapeID {
            let pill = editor.add(props)
            let prompt = editor.add(PromptCard(frame: CGRect(x: 700, y: y, width: 360, height: 100), text: "{{a}}"))
            editor.transact("Fill") { _ = $0.put(pill, called: "old name", in: prompt, at: "a") }
            return prompt
        }
        @MainActor func pill(_ target: ShapeID, _ label: String, row: PartID? = nil, _ y: CGFloat) -> ShapeID {
            var props = Reference(frame: CGRect(origin: CGPoint(x: 400, y: y), size: Reference.defaultSize))
            ReferenceEdits.pick(&props, ReferenceTarget(id: target, label: label, row: row))
            return ask(props, y)
        }
        @MainActor func direct(_ card: ShapeID) -> ShapeID {
            let prompt = editor.add(PromptCard(frame: CGRect(x: 1200, y: 0, width: 360, height: 100), text: "{{a}}"))
            editor.transact("Fill") { _ = $0.put(card, called: "c", in: prompt, at: "a") }
            return prompt
        }
        @MainActor func message(_ prompt: ShapeID) -> String? { editor.promptParts?.prompt?.request(of: prompt, at: nil)?.runs.first?.message }
        @MainActor func said(_ prompt: ShapeID) -> String? { editor.shapeParts(of: prompt).map(\.title).first { $0.hasPrefix("a:") } }
        // A row with one note says its words and the name it came from; a skill says its name.
        let voice = "a: Write like a log., from Voice, note"
        for (original, name, row, y) in [(note.id, "Voice", voice, 0), (frame.id, "Examples", "a: Good one, from Examples, note", 150), (skill.id, "tone", "a: tone", 300)]
            as [(ShapeID, String, String, CGFloat)] {
            let prompt = pill(original, name, y)
            expectEqual(message(prompt), message(direct(original)), name)
            expect(message(prompt)?.isEmpty == false, name)
            expectEqual(said(prompt), row)
        }
        let entry = pill(ledger.id, "refund", row: row.id, 450)
        expectEqual(message(entry), "refund", "a row says its name, not the whole of its shape")
        expectEqual(said(entry), "a: refund")
        let looking = ask(Reference(frame: CGRect(x: 400, y: 600, width: 200, height: 40), words: "the voice", query: #"sticky-note"Voice""#), 600)
        expect(spinRunLoop(until: { scheduler.advance(by: .milliseconds(200)); return message(looking) == message(direct(note.id)) }, timeout: 20), "\(String(describing: message(looking)))")
        expectEqual(said(looking), voice)
    },
    test("a pull request goes by its title everywhere on a prompt, before it's asked and after, in its words as in its row, for the eye, Find and VoiceOver") {
        let model = ScriptedLanguageModel(answers: ["One", "Two"]), scheduler = ManualScheduler()
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, model: model)
        editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
        editor.turn(PromptKit.self, on: true)
        let title = "Keep the zoom when a board reopens", other = "Drag an arrow by its label"
        let pull = editor.add(PullRequestCard(frame: CGRect(x: 700, y: 0, width: 360, height: 121), pull: PullName("acme/canvas#212"), headline: title))
        let second = editor.add(PullRequestCard(frame: CGRect(x: 700, y: 200, width: 360, height: 121), pull: PullName("acme/canvas#215"), headline: other))
        let words = MentionText([.text("Sum up {{change}}, unlike "), .mention(PartAddress(pull), label: "acme/canvas#212")])
        let prompt = editor.add(PromptCard(frame: CGRect(x: 0, y: 0, width: 360, height: 100), text: words))
        editor.transact("Fill") { t in [(pull, "acme/canvas#212"), (second, "acme/canvas#215")].forEach { _ = t.put($0.0, called: $0.1, in: prompt, at: "change") } }
        @MainActor func pills() -> [String] { editor.mentionPills(of: prompt).map(\.label) }
        @MainActor func faults(_ text: String) -> Bool { text.contains("acme/") }
        @MainActor func read() -> [String] {
            editor.shapeParts(of: prompt).map(\.title) + (editor.accessibleDescription(of: prompt)?.value.map { [$0] } ?? [])
        }
        @MainActor func finds(_ query: String) -> Bool { editor.findWords(query, on: prompt) != nil }
        expectEqual(pills(), [title])
        expect(finds("Keep the zoom") && !finds("canvas#212"))
        expect(!read().contains(where: faults), "\(read())")

        // The words typed in show it too, and write what a board holds.
        expect(editor.beginEditing(prompt))
        let typed = try require(editor.makeEditingView()?.firstResponder as? MentionTextView<AnyMentionable>)
        expectEqual(typed.textStorage?.mention(at: (typed.string as NSString).length - 1)?.pill.shownLabel, title)
        expectEqual(typed.mentionText, words)
        editor.endEditing()

        try require(editor.promptParts?.runs).run([prompt])
        expect(spinRunLoop(until: { scheduler.advance(by: .milliseconds(50)); return editor.promptBoard?.standing(of: prompt) == .finished }, timeout: 20))
        expectEqual(pills(), [title], "a sentence asked for two says its blank")
        let rows = editor.shapeParts(of: prompt).map(\.title)
        expect(rows.contains { $0.hasPrefix(title) } && rows.contains { $0.hasPrefix(other) }, "\(rows)")
        editor.promptBoard?.look(at: prompt) { $0.picked = 1 }
        expectEqual(pills(), [other, title])
        expectEqual(try require(PromptInWords(prompt, in: editor)).header, "\(other), all runs")
        expect(finds("Drag an arrow") && !finds("canvas#21"))
        expect(!read().contains(where: faults), "\(read())")
    },
])
