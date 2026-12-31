import AppKit
import Canvas
import Mentions

/// A prompt as its page shows it: its turns as each side of it has them, the files their answers read and what its button would send. The list
/// down the side and what's read beside it are both made of this.
@MainActor
struct RunReading {
    struct Turn: Equatable {
        let id: PartID
        /// What was asked, its blanks filled, and what each pill of it says.
        let words: MentionText
        let names: [String]
        /// How each pill of it looks.
        let pills: [MentionResolution]
        let runs: [PromptRun]
        /// What each is called among them; empty where there's one.
        let runNames: [String]
        /// Its words were changed and not run, or an earlier turn's were: what's under it answers what was asked before.
        let isReplaced: Bool
        /// What changed of the files after it, before the next was sent or since.
        let changes: [PromptChange]

        var said: String { words.said(names) }
        @MainActor var firstLine: String { said.split(whereSeparator: \.isNewline).first.map(String.init) ?? ThreadStyle.you }
    }

    /// A file as the last answer that read it read it.
    struct File: Equatable {
        /// Its path, with the skill's name before it where two skills have one of the same.
        var name: String
        let path: String
        let skill: String?
        /// The file it was, by which what changed of it is found.
        let id: ShapeID?
        var text: String?
        var wasGiven: Bool
        var tokens: Int
    }

    let card: PromptCard
    /// Both sides' turns; then, where they part, what stands now and what stood before.
    let shared: [Turn], now: [Turn], before: [Turn]
    /// What differs of the files between the two sides, or else between one turn and the next: each file once, as it last changed.
    let changed: [PromptChange]
    /// The places among each turn's runs of those from before a change.
    let old: [PartID: Set<Int>]
    let files: [File]
    /// What the button would send now, and about how many tokens that is.
    let request: PromptRequest?
    let tokens: Int

    /// Where both sides were asked the same words where they part: said once, over the two.
    var sharesWords: Bool { now.first.map { one in before.first.map { $0.words == one.words && $0.names == one.names } == true } == true }

    func turn(_ id: PartID) -> Turn? { (shared + now + before).first { $0.id == id } }

    init?(_ prompt: ShapeID, in editor: CanvasEditor) {
        guard let runner = editor.promptRunner, let card = runner.card(prompt) else { return nil }
        self.card = card
        let since = editor.service(PromptState.self)?.since(prompt)
        func turns(_ asked: ArraySlice<PromptTurn>, after last: [PromptRun]?) -> [Turn] {
            var last = last, isReplaced = false
            return asked.map { turn in
                var runs = runner.runs(of: turn.id, on: prompt)
                // Nothing came of it that was kept.
                if runs.isEmpty { runs = [PromptRun(.ended(.stopped))] }
                let shown = PromptRun.shown(runs, after: last)
                last = runs
                // Words changed over a turn are what its button would send, so they're what's shown of it.
                let asked = card.edit(of: turn.id) ?? turn, words = editor.said(asked)
                isReplaced = isReplaced || asked != turn
                var pills: [MentionResolution] = []
                for case .mention(let target, _) in words.runs { pills.append(editor.mentions?.resolve(target.shape) ?? .missing) }
                // A turn that was asked says its cards by the names they went by, any other by those they have now.
                let names = asked.heard.isEmpty ? words.pillNames(editor.mentions) : words.labels
                let runNames = runs.count == 1 ? [] : runs.map { PromptRun.name(of: $0, among: runs, in: editor, heard: turn.heard) }
                return Turn(id: turn.id, words: words, names: names, pills: pills, runs: shown, runNames: runNames, isReplaced: isReplaced, changes: since?.changed[turn.id] ?? [])
            }
        }
        let from = card.before?.parting(among: card.turns.count) ?? card.turns.count
        shared = turns(card.turns[..<from], after: nil)
        let last = from > 0 ? runner.runs(of: card.turns[from - 1].id, on: prompt) : nil
        now = turns(card.turns[from...], after: last)
        before = turns((card.before?.turns ?? [])[...], after: last)
        var between = card.before.map { editor.promptChanges(from: $0.turns.map(\.id), to: card.turns.dropFirst(from).map(\.id)) }
            ?? card.turns.flatMap { since?.changed[$0.id] ?? [] }
        // What a turn's own line says changed and the two sides don't differ by, a card it held.
        let apart = Set(between.map(\.path))
        between += (shared + now + before).flatMap(\.changes).filter { !apart.contains($0.path) }
        // Lines there are to show: of a card that's only named as changed, the line goes to the card.
        between.removeAll { $0.shown.isEmpty }
        changed = between.enumerated().filter { one in !between.dropFirst(one.offset + 1).contains { $0.path == one.element.path } }.map(\.element)

        old = since?.old ?? [:]

        let kept = editor.file[PromptAnswersProperty.self]
        var files: [File] = []
        // What stands now is read last, so a file both sides read is as it is now. A skill that was only offered was never read.
        for read in (shared + before + now).flatMap(\.runs).flatMap(\.read) where read.skill == nil || read.isLoaded {
            let file = File(name: read.path, path: read.path, skill: read.skill, id: read.file, text: kept.text(read.text), wasGiven: read.wasGiven, tokens: read.tokens)
            if let at = files.firstIndex(where: { $0.path == file.path && $0.skill == file.skill }) { files[at] = file } else { files.append(file) }
        }
        let paths = Dictionary(grouping: files, by: \.path)
        self.files = files.map { file in
            var file = file
            if paths[file.path]?.count ?? 0 > 1, let skill = file.skill { file.name = "\(skill)/\(file.path)" }
            return file
        }
        request = editor.service(PromptState.self)?.front(of: prompt)?.request
        tokens = request?.runs.reduce(0) { $0 + $1.tokens } ?? 0
    }
}
