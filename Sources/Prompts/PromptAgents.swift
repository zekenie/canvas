import Canvas
import CanvasRPC
import Formulas
import Mentions
import Queries

// What a query reads of prompts. `:running`, `:finished` and `:failed` are how one stands: a run going, or what the last time it ran came
// to (one stopped by hand is none of the three, and one cut off has failed). `:answered` has a kept answer, and its rows say the words, as
// `answer`, with `answers` too where it ran more than once at a time and `turns` where it's a thread: the one way an agent reads what was
// answered. All four read the file and what's running of it, never who is looking, so a stored query and a formula may use them.
//
// A page's text reads as the page shows it: each pull as the note's words, never its marker. An agent that writes such a text back keeps the
// pulls of the lines it leaves as they are (`SkillKeeper`).

/// What runs and answers of the file come to, as a query takes them up.
struct PromptStandings: QueryFileFact {
    let runs: [ShapeID: TurnRuns]
    let asked: Set<ShapeID>
    let kept: KeptAnswers
    /// The words of the one note in a blank of a thread's turns.
    var noted: [ShapeID: String] = [:]

    static func current(in editor: CanvasEditor) -> PromptStandings {
        let asked = editor.promptBoard?.asked() ?? []
        var standings = PromptStandings(runs: editor.promptBoard?.allRuns ?? [:], asked: asked, kept: editor.withoutObservingDocument { editor.file[PromptAnswersProperty.self] })
        for prompt in asked {
            guard let turns = editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.turns, turns.count > 1 else { continue }
            for card in turns.flatMap(\.blanks).flatMap(\.values).map(\.card) where standings.noted[card] == nil { standings.noted[card] = editor.noted(card) }
        }
        return standings
    }

    static func revision(in editor: CanvasEditor) -> Int? { editor.service(PromptStandingsRevision.self)?.revision }

    func standing(of prompt: AnyShapeRecord) -> PromptStanding {
        prompt.typed(as: PromptCard.self).map { PromptStanding(of: $0.props, live: runs[prompt.id], kept: kept) } ?? .notRun
    }

    /// Those that could stand any way but not run.
    var ran: Set<ShapeID> { asked }

    func answer(of prompt: AnyShapeRecord) -> PromptAnswer? { prompt.typed(as: PromptCard.self).flatMap { kept.latest(of: $0.props) } }

    /// What each run of the last turn said, where there's more than one.
    func answers(of prompt: AnyShapeRecord) -> [String] {
        let last = prompt.typed(as: PromptCard.self)?.props.turns.last.map { kept[$0.id].filter { !$0.passed } } ?? []
        return last.count > 1 ? last.map(\.text) : []
    }

    /// A thread's turns in order, none for a prompt asked once: what each asked, and what Claude answered where it did.
    func turns(of prompt: AnyShapeRecord) -> [JSON] {
        guard let turns = prompt.typed(as: PromptCard.self)?.props.turns, turns.count > 1 else { return [] }
        return turns.map { turn in
            var members: [String: JSON] = ["you": .string(turn.said(filled: [:]) { noted[$0] }.plainText())]
            let said = kept[turn.id].filter { !$0.text.isEmpty }
            if let answer = said.first(where: { $0.outcome == .finished }) ?? said.first { members["claude"] = .string(answer.text) }
            return .object(members)
        }
    }
}

/// What pages' pulls say, as a query takes up the file.
struct PulledPages: QueryFileFact {
    let shown: ShownPulls

    static func current(in editor: CanvasEditor) -> PulledPages { PulledPages(shown: editor.shownPulls) }
    static func revision(in editor: CanvasEditor) -> Int? { editor.promptBoard?.shownRevision ?? 0 }
}

/// Counts the changes to how prompts stand and what they answered, and has the formulas look again at a change no commit brought.
@MainActor
final class PromptStandingsRevision {
    private(set) var revision = 0

    init(editor: CanvasEditor) {
        editor.promptBoard?.whenSaid { [weak self, weak editor] _, said in
            guard said == .standing else { return }
            self?.revision &+= 1
            editor?.formulas?.factsDidChange()
        }
    }
}

extension PromptStandingsRevision: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        // What a prompt's turns are says which answer is its last.
        if changes.fileValues.contains(PromptAnswersProperty.key)
            || changes.changed.subtracting(changes.moved).union(changes.elsewhere).contains(where: { editor.shape(inFile: $0)?.kind == PromptCard.kind }) { revision &+= 1 }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { revision &+= 1 }
    }
}

@MainActor
enum PromptAgents {
    static func register(into registrar: inout PluginRegistrar) {
        registrar.service { PromptStandingsRevision(editor: $0) }
        registrar.queryTextFormat(mediaType: PullMarker.mediaType, describes: "notes a page pulls in read as their words", reads: .file,
                                  prepare: { $0.fact(PulledPages.self).shown }, readOf: { text, page, shown in shown.writtenOut(text, of: page) })
        for (word, summary, standing) in [("running", "a prompt with a run going", PromptStanding.running),
                                          ("finished", "a prompt whose last run finished", .finished),
                                          ("failed", "a prompt whose last run failed, was declined or was cut off", .failed)] {
            registrar.queryPseudoClass(word, summary, example: "prompt-card:\(word)", reads: .file,
                                       prepare: { $0.fact(PromptStandings.self) },
                                       seeds: { $0.ran },
                                       matches: { shape, prompts in prompts.standing(of: shape.record) == standing ? .yes : .no })
        }
        registrar.queryPseudoClass("answered", "a prompt with an answer kept; its row says it as `answer`", example: "prompt-card:answered", reads: .file,
                                   prepare: { $0.fact(PromptStandings.self) },
                                   seeds: { $0.ran },
                                   matches: { shape, prompts in prompts.answer(of: shape.record) != nil ? .yes : .no },
                                   members: ["answer", "answers", "turns"],
                                   rowMembers: { shape, prompts in
                                       guard let answer = prompts.answer(of: shape.record) else { return [:] }
                                       var members: [String: JSON] = ["answer": .string(answer.text)]
                                       let answers = prompts.answers(of: shape.record)
                                       if !answers.isEmpty { members["answers"] = .array(answers.map { .string($0) }) }
                                       let turns = prompts.turns(of: shape.record)
                                       if !turns.isEmpty { members["turns"] = .array(turns) }
                                       return members
                                   })
    }
}
