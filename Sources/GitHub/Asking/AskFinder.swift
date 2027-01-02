import Canvas
import Foundation
import LanguageModels
import Mentions
import QueryTranslation
import Titles

/// What some words came to.
enum AskAnswer: Equatable {
    case card(CardAim)
    case note(AskNote)
}

/// Finds what words mean: the editor's model says what to look for, the app looks, through the person's own `gh`, and the model picks. It holds the
/// editor weakly, so a file closed meanwhile goes.
@MainActor
struct AskFinder {
    /// The model's instructions (`Shipped/ask-github.txt`); nil in an executable that isn't the product, which asks nothing.
    let prompt: String?
    weak var editor: CanvasEditor?

    /// How often it may look before it has to choose.
    static let mostLooks = 3
    /// The most of what's on the board already it's told.
    static let mostKnown = 60

    /// Nil once the task is cancelled, or the file has closed.
    func answer(to words: MentionText) async -> AskAnswer? {
        guard let prompt, let model = editor?.languageModel, let hub = editor?.gitHub?.hub else { return .note(.unavailable) }
        let around: GitHubAround
        do throws(GitHubTrouble) {
            around = try await hub.around()
        } catch {
            return Task.isCancelled ? nil : .note(AskNote(error))
        }
        guard let editor, !Task.isCancelled else { return nil }
        let (said, mentions) = told(words, in: editor)
        var conversation = AskConversation(words: said, mentions: mentions, login: around.login, repositories: around.repositories,
                                           known: around.open + (editor.gitHub?.finds(most: Self.mostKnown) ?? []),
                                           today: hub.now.formatted(.iso8601.year().month().day()))
        let style = editor.queryTranslator?.style ?? .shipped
        var looks = 0, refusals = 0, wasEmpty = false
        while true {
            let response: ModelResponse
            do throws(LanguageModelError) {
                response = try await model.respond(to: conversation.request(system: prompt, style: style))
            } catch {
                return error == .cancelled ? nil : .note(AskNote(error))
            }
            guard !Task.isCancelled else { return nil }
            var wrong = "Answer with lines of the words you were given alone: FIND, REPOS, PEOPLE, RELEASES, BRANCHES, FIXES, or CARD, SEARCH, ASK or NONE."
            switch AskReply.parse(response) {
            case .look(let lookups) where looks < Self.mostLooks:
                looks += 1
                switch await look(for: lookups, hub) {
                case .success(let results): conversation.found(results, answering: response.text, isLast: looks == Self.mostLooks)
                case .failure(let trouble): return Task.isCancelled ? nil : .note(AskNote(trouble))
                }
                guard !Task.isCancelled else { return nil }
                continue
            case .look: wrong = "No more looking: answer with CARD, SEARCH, ASK or NONE."
            case .card(let name):
                if let find = conversation.find(name) { return .card(await hub.aim(of: find.link)) }
                wrong = "You weren't shown anything called that. Give a name as you were shown it, or look for it first."
            case .search(let search):
                // One that finds nothing may have been guessed, or be right and wait for what's to come: told once, the model says which, and it stands.
                guard !wasEmpty, let count = try? await hub.client.search(search).count, count == 0 else { return .card(CardAim(.search(search))) }
                wasEmpty = true
                wrong = "SEARCH \(search.text) finds nothing now. Give it again if that is just what they ask for, or another."
            case .question(let words): return .note(.question(words))
            case .nothing: return .note(.nothing)
            case .declined: return .note(.nothing)
            case .unusable: break
            }
            guard !Task.isCancelled else { return nil }
            refusals += 1
            if refusals > 1 { return .note(.unusable) }
            conversation.refuse(response.text, wrong)
        }
    }

    /// Every question of one answer, asked at once.
    private func look(for lookups: [GitHubLookup], _ hub: GitHubHub) async -> Result<[(lookup: GitHubLookup, finds: [GitHubFind])], GitHubTrouble> {
        let client = hub.client
        let answers = await withTaskGroup(of: (Int, Result<[GitHubFind], GitHubTrouble>).self) { group in
            for (index, lookup) in lookups.enumerated() {
                group.addTask {
                    do throws(GitHubTrouble) { return (index, .success(try await client.look(for: lookup))) } catch { return (index, .failure(error)) }
                }
            }
            var answers: [Int: Result<[GitHubFind], GitHubTrouble>] = [:]
            for await (index, answer) in group { answers[index] = answer }
            return answers
        }
        var found: [(GitHubLookup, [GitHubFind])] = []
        for (index, lookup) in lookups.enumerated() {
            switch answers[index] {
            case .success(let finds)?: found.append((lookup, finds))
            // One that isn't there found nothing; any other trouble is the whole question's.
            case .failure(.notFound)?, nil: found.append((lookup, []))
            case .failure(let trouble)?: return .failure(trouble)
            }
        }
        return .success(found.map { (lookup: $0.0, finds: $0.1) })
    }

    /// The words as the model reads them, and what each mention in them is.
    private func told(_ words: MentionText, in editor: CanvasEditor) -> (words: String, mentions: [AskConversation.Mentioned]) {
        var said = "", mentions: [AskConversation.Mentioned] = []
        for run in words.runs {
            switch run {
            case .text(let text): said += text
            case .mention(let target, let label):
                guard let record = editor.file.record(target.shape) else {
                    said += label
                    continue
                }
                if let link = GitHubLink(saidBy: record) {
                    said += link.name
                    mentions.append(.thing(editor.gitHub?.find(link) ?? GitHubFind(link, title: "", detail: editor.registry.label(of: record.kind).name.lowercased())))
                } else {
                    let name = editor.registry.title(of: record) ?? label
                    said += "@\(name)"
                    mentions.append(.shape(name: name, kind: editor.registry.label(of: record.kind).name.lowercased(),
                                           words: editor.registry.words(of: record)?.plainText() ?? ""))
                }
            }
        }
        return (said.trimmingCharacters(in: .whitespacesAndNewlines), mentions)
    }
}
