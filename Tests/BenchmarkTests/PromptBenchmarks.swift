import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import FullPage
import Geometry
import LanguageModels
import Mentions
import Prompts
import ShippedTesting
import StickyNotes
import SwiftUI
import TestKit
import Titles

// The Prompt kit on a full board: 30 skills of 10 files each and 50 prompts. A frame, a key typed in a page, a commit elsewhere, and the
// file opened and first drawn. And a long talk: a word that comes to its last turn, and a letter of the reply to it.

extension Budget {
    /// The file of 30 skills and 50 prompts decoded, put in place and drawn once: every page in view laid out. The thread's CPU, release.
    static let skillsOpen = 150.0
    /// A key typed in a page of that board: the commit, what follows from it in its step, and the frame after.
    static let skillsKey = frame
    /// A shape moved away from every skill, and the frame after.
    static let skillsElsewhere = frame
    /// A word come to the last turn of a prompt of 60, every turn open, and the frame after: what one turn costs, not the talk.
    static let threadWord = frame
    /// A letter typed in that prompt's box, and the frame after.
    static let threadKey = frame
    /// A word come to the last of 60 turns on the prompt's full page, and a letter typed in its box there: the page read again, the one block
    /// that says it laid out, and the whole window drawn (more than a screen redraws).
    static let threadPageWord = 3 * frame
    static let threadPageKey = 3 * frame
}

private struct ThreadHost: View {
    let editor: CanvasEditor
    let focus: CanvasFocus
    @State private var sidebar = false
    @State private var inspector = false

    var body: some View {
        CanvasRepresentable(editor: editor, focus: focus)
            .modifier(BoardChrome(editor: editor, showsSidebar: $sidebar, showsInspector: $inspector, onExit: focus.take))
            .transaction { $0.disablesAnimations = true }
    }
}

private let prose = (1...6).map { "Say what changed and why it did, in the present tense (\($0))." }.joined(separator: "\n")

@MainActor private func skillsFile(registry: Registry) -> (file: CanvasFile, page: ShapeID, skill: ShapeID, note: ShapeID) {
    let editor = CanvasEditor(registry: registry, scheduler: ManualScheduler())
    var pages: [ShapeID] = [], skills: [ShapeID] = []
    var note = ShapeRecord(PromptCard(frame: CGRect(x: -900, y: 0, width: 360, height: 46), text: "Elsewhere"))
    note[TitleProperty.self] = "Elsewhere"
    editor.transact { [note] transaction in
        transaction.insert(note)
        for index in 0..<30 {
            let origin = CGPoint(x: CGFloat(index % 6) * 560, y: CGFloat(index / 6) * 2400)
            var skill = ShapeRecord(Skill(frame: CGRect(origin: origin, size: CGSize(width: 468, height: 2200))))
            skill[TitleProperty.self] = "skill-\(index)"
            transaction.insert(skill)
            skills.append(skill.id)
            for file in 0..<10 {
                let path = file == 0 ? "SKILL.md" : "part-\(file).md"
                let links = (1..<10).map { "[part-\($0).md](part-\($0).md)" }.joined(separator: " ")
                let text = file == 0 ? "---\nname: skill-\(index)\ndescription: Writes things\n---\n\nRead \(links) first.\n\n## Subject\n\n\(prose)\n"
                    : "# Part \(file)\n\n\(prose)\n"
                let frame = CGRect(x: origin.x + 24, y: origin.y + 40 + CGFloat(file) * 210, width: 420, height: 60)
                if let id = transaction.addFile(SkillFile(frame: frame, text: text), at: FilePath(path)!, to: skill.id) { pages.append(id) }
            }
        }
        for index in 0..<50 {
            let prompt = PromptCard(frame: CGRect(x: 3500, y: CGFloat(index) * 260, width: 360, height: 46), text: MentionText([.text("Write a commit message for change \(index).")]))
            transaction.insert(ShapeRecord(prompt))
        }
    }
    return (editor.file, pages[1], skills[0], note.id)
}

@MainActor let promptBenchmarks = Suite("Prompt kit benchmarks", [
    test("a board of 30 skills and 50 prompts opens, and costs a key typed in a page and a commit elsewhere within a frame") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try Registry(plugins: shippedPlugins(pasteboard))
        let made = skillsFile(registry: registry)
        let codec = BoardCodec(registry: registry)
        let data = try codec.encode(made.file)
        let viewport = CGSize(width: 1440, height: 900)
        let context = try bitmapContext(viewport)

        var opened: EditorHarness?
        let open = try median(runs: 5, onThread: true) {
            let file = try codec.decode(data).file
            let h = EditorHarness { CanvasEditor(registry: registry, scheduler: $0) }
            h.editor.replaceFile(with: file, showing: .root)
            h.editor.viewportDidResize(to: viewport)
            h.editor.camera = Camera(origin: CGPoint(x: -40, y: -40), zoom: 0.5)
            draw(h.editor, into: context, size: viewport)
            opened = h
        }
        let h = try require(opened)
        h.wait(1)
        @MainActor func frame() { draw(h.editor, into: context, size: viewport) }
        h.editor.camera = Camera(origin: CGPoint(x: -40, y: -40), zoom: 1)
        frame()
        let standing = median(runs: 9, onThread: true) { frame() }

        var letters = 0
        let key = median(runs: 9, onThread: true) {
            letters += 1
            h.editor.transact("Typing", coalescing: AnyHashable("bench")) { transaction in
                transaction.update(inFile: made.page, as: SkillFile.self) { $0.props.text += "a" }
            }
            frame()
        }
        var step = 0.0
        let elsewhere = median(runs: 9, onThread: true) {
            step = step == 0 ? 10 : 0
            h.editor.transact("Move") { $0.update(made.note) { $0.box?.origin.x = -900 + step } }
            frame()
        }
        report(String(format: "30 skills of 10 files and 50 prompts (%d KB): opened and drawn %6.1f ms (budget %.0f), a frame %5.2f (budget %.0f), a key in a page %5.2f (budget %.0f), a commit elsewhere %5.2f (budget %.0f)",
                      data.count / 1024, open, Budget.skillsOpen, standing, Budget.frame, key, Budget.skillsKey, elsewhere, Budget.skillsElsewhere))
        expect(letters > 0)
        if holdsToBudgets {
            expect(open < Budget.skillsOpen, "opening took \(open) ms")
            expect(standing < Budget.frame, "a frame took \(standing) ms")
            expect(key < Budget.skillsKey, "a key in a page took \(key) ms")
            expect(elsewhere < Budget.skillsElsewhere, "a commit elsewhere took \(elsewhere) ms")
        }
    },
    test("a prompt of 60 turns on a skill, a note in each, costs a word come to its last and a letter of the reply within a frame") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let h = EditorHarness { [registry = try Registry(plugins: shippedPlugins(pasteboard))] in CanvasEditor(registry: registry, scheduler: $0) }
        let viewport = CGSize(width: 1440, height: 900), context = try bitmapContext(viewport)
        h.editor.viewportDidResize(to: viewport)
        // As a run keeps a talk: a note filled into each turn's blank, a skill joined, and with each answer what it was sent and read.
        let words = "plainly and short"
        var tone = ShapeRecord(StickyNote(frame: CGRect(x: 1200, y: 0, width: 260, height: 200), text: MentionText([.text(words)])))
        tone[TitleProperty.self] = "tone"
        var skill = ShapeRecord(Skill(frame: CGRect(x: -700, y: 0, width: 468, height: 520)))
        skill[TitleProperty.self] = "commit-message"
        h.editor.transact { [tone, skill] transaction in
            transaction.insert(tone)
            transaction.insert(skill)
            for (place, path) in ["SKILL.md", "examples.md"].enumerated() {
                let frame = CGRect(x: -676, y: 40 + CGFloat(place) * 240, width: 420, height: 60)
                _ = transaction.addFile(SkillFile(frame: frame, text: "\(prose)\n"), at: FilePath(path)!, to: skill.id)
            }
        }
        let turns = (0..<60).map { place in
            PromptTurn(text: MentionText([.text("Say it the \(place)th way, {{tone}}.")]), blanks: [PromptBlank(name: "tone", values: [PromptValue(card: tone.id, label: "tone")])],
                       heard: [PromptHeard(card: tone.id, name: "tone", words: words, sent: KeptAnswers.id(of: words))])
        }
        let prompt = h.editor.add(PromptCard(frame: CGRect(x: 40, y: 40, width: 420, height: 46)))
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns = turns } }
        let registry = h.editor.registry
        h.editor.transact { [skill] transaction in _ = transaction.join(prompt, to: skill.id, by: registry) }
        let request = try require(h.editor.promptParts?.prompt?.request(of: prompt, at: turns[0].id))
        let run = try require(request.runs.first), given = run.skills.words(of: try require(run.skills.joined.first))
        let messages = (0..<60).map { run.message.replacingOccurrences(of: " 0th ", with: " \($0)th ") }
        let texts = Dictionary((messages + [given, "\(prose)\n"]).map { (KeptAnswers.id(of: $0), $0) }) { first, _ in first }
        let reads = [FileRead(path: "SKILL.md", file: run.skills.joined.first?.page, skill: "commit-message", tokens: 100, text: KeptAnswers.id(of: given)),
                     FileRead(path: "examples.md", file: run.files.first?.file, tokens: 100, text: KeptAnswers.id(of: "\(prose)\n"), home: skill.id)]
        h.editor.transact { transaction in
            for (place, turn) in turns.enumerated().dropLast() {
                let answer = PromptAnswer(text: prose, message: KeptAnswers.id(of: messages[place]), read: reads, at: Date(timeIntervalSinceReferenceDate: 0))
                transaction.keep([answer], saying: texts, to: turn.id, of: turns.map(\.id))
            }
        }
        let board = try require(h.editor.promptBoard)
        board.look(at: prompt) { look in
            look.showsEarlier = true
            look.unfolded = Set(turns.map(\.id))
        }
        h.wait(1)
        let tall = try require(h.editor.shapeContext.frame(of: prompt)).maxY
        h.editor.camera = Camera(origin: CGPoint(x: 0, y: tall - 700), zoom: 1)
        @MainActor func frame() { draw(h.editor, into: context, size: viewport) }
        frame()

        var said = ""
        let word = median(runs: 15, onThread: true) {
            said += "word "
            board.say(TurnRuns(turns[59].id, [PromptRun(.writing, text: said)]), of: prompt)
            frame()
        }
        let key = median(runs: 15, onThread: true) {
            h.editor.transact("Typing", coalescing: AnyHashable("bench")) { transaction in
                transaction.update(prompt, as: PromptCard.self) { $0.props.text = MentionText($0.props.text.runs + [.text("a")]) }
            }
            frame()
        }
        report(String(format: "a prompt of 60 turns on a skill with a note in each, all open (%.0f points tall): a word that comes %5.2f ms (budget %.0f), a letter of the reply %5.2f (budget %.0f)",
                      tall, word, Budget.threadWord, key, Budget.threadKey))
        if holdsToBudgets {
            expect(word < Budget.threadWord, "a word took \(word) ms")
            expect(key < Budget.threadKey, "a letter took \(key) ms")
        }
    },
    test("the full page of a prompt of 60 turns costs a word come to its last and a letter of the reply within three frames") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let model = ScriptedLanguageModel()
        let registry = try Registry(plugins: ShippedPlugins.plugins(pasteboard: pasteboard, model: model))
        let h = EditorHarness { CanvasEditor(registry: registry, scheduler: $0) }
        h.editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        let turns = (0..<60).map { PromptTurn(text: MentionText([.text("Say it the \($0)th way someone might.")])) }
        let prompt = h.editor.add(PromptCard(frame: CGRect(x: 40, y: 40, width: 420, height: 46)))
        h.editor.transact { $0.update(prompt, as: PromptCard.self) { $0.props.turns = turns } }
        h.editor.transact { transaction in
            for turn in turns.dropLast() { transaction.keep([PromptAnswer(text: prose, at: Date(timeIntervalSinceReferenceDate: 0))], to: turn.id, of: turns.map(\.id)) }
        }
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: ThreadHost(editor: h.editor, focus: CanvasFocus()))
        hosting.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        window.contentView = hosting
        window.settle()
        @MainActor func draw() {
            hosting.layoutSubtreeIfNeeded()
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) { hosting.cacheDisplay(in: hosting.bounds, to: rep) }
        }
        model.queue(script: (0..<measuredRuns(9) + 2).flatMap { _ -> [ScriptedStep] in [.text("word "), .hold] })
        try require(h.editor.promptParts?.runs).run([prompt])
        h.editor.openPage(prompt)
        window.settle()
        let last = { hosting.descendants(NSTextView.self).map(\.string).filter { $0.hasPrefix("word ") }.map(\.count).max() ?? 0 }
        spinRunLoop(until: { h.wait(60); return last() > 0 }, timeout: 10)
        draw()
        var lengths = [last()]
        let word = median(runs: 9, prepare: {
            model.release()
            // The stream delivers on the main actor; the editor's clock, which draws what came, is the measured part.
            for _ in 0..<20 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
        }, onThread: true) {
            h.wait(60)
            draw()
            lengths.append(last())
        }
        expect(zip(lengths, lengths.dropFirst()).allSatisfy(<), "a word came each time: \(lengths)")
        try require(h.editor.promptParts?.runs).stop(prompt, at: nil)
        model.release()
        for _ in 0..<20 { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.002)) }
        h.wait(1000)
        draw()
        let key = median(runs: 9, onThread: true) {
            h.editor.transact("Typing", coalescing: AnyHashable("bench")) { transaction in
                transaction.update(prompt, as: PromptCard.self) { $0.props.text = MentionText($0.props.text.runs + [.text("a")]) }
            }
            draw()
        }
        report(String(format: "the full page of a prompt of 60 turns: a word that comes %5.2f ms (budget %.0f), a letter of the reply %5.2f (budget %.0f)",
                      word, Budget.threadPageWord, key, Budget.threadPageKey))
        if holdsToBudgets {
            expect(word < Budget.threadPageWord, "a word took \(word) ms")
            expect(key < Budget.threadPageKey, "a letter took \(key) ms")
        }
    },
])
