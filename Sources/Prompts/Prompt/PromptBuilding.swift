import Canvas
import Foundation
import LanguageModels
import Mentions
import Titles

// What a press of the button would send, made from the file as it is: the one place that says what a model gets.
//
// - `skills` are those joined, in the order they stand: each one's line of the list (its name and description) and its `SKILL.md` without its
//   front matter, its pulled lines written out (one that would run a command left out). Where the model chooses, the system prompt is the words
//   that say how to load one and the list, and each `SKILL.md` is a file to read; else it's every `SKILL.md` whole. `/name` first in a turn's
//   words puts that one before them. Of two of a name only one is offered: the person's own at home over any other, else the upper one.
// - `earlier` is every turn before, as it was said and answered; what was read for one goes again, as the file is now. With several answers, a
//   run goes on from the one of its cards on its model.
// - `message` is the words asked, each `{{name}}` and `@` card replaced by the card's words: a card with a title or more than a line stands
//   apart, under its title (`## title`).
// - `files` are every other file of the skills' folders, linked or not, to be read by path where the model asks, under the skill's name where
//   there are several. A script and a file that isn't
//   text are there to be refused, in the words given. Nothing is run.
// The app adds no words of its own to any of them, but those that offer skills.

extension CanvasEditor {
    /// What `prompt` would send now, asking what's being written on it, or one of its `turn`s anew; nil for a shape that isn't one, or hasn't it.
    func promptRequest(of prompt: ShapeID, at turn: PartID? = nil, catalog: ModelCatalog, method: SignInMethod?) -> PromptRequest? {
        guard let card = promptBoard?.shownCard(of: prompt), let props = card.asked(at: turn) else { return nil }
        let settings = PromptSettings(card, catalog: catalog), names = props.names
        var obstacles: [PromptRequest.Obstacle] = []
        var words: [CardAnswer: CardWords] = [:]
        /// A card's words, or what keeps them from being sent.
        func take(_ value: PromptValue, blank: String?) -> Bool {
            switch sentWords(of: value) {
            case .success(let found): words[value.answer] = found
            case .failure(.gone): obstacles.append(.gone(blank: blank, label: value.label))
            case .failure(.notText): obstacles.append(.notText(blank: blank, label: value.label))
            case .failure(.noAnswer): obstacles.append(.noAnswer(prompt: value.card))
            }
            return words[value.answer] != nil
        }
        if props.text.isBlank { obstacles.append(.noWords) }
        for case .mention(let target, let label) in props.text.runs { _ = take(PromptValue(card: target.shape, label: label), blank: nil) }
        var rows: [(name: String, held: [PromptValue])] = [], notes: [ShapeID: String] = [:]
        let sent = skillsSent(to: prompt, card), before = turn.map { id in Array(card.turns.prefix { $0.id != id }) } ?? card.turns
        let threads = threads(before, on: settings.models, skills: sent.skills, files: sent.files)
        var count = threads.count
        for name in names {
            let values = props.values(of: name)
            if values.isEmpty { obstacles.append(.needed(blank: name)) }
            // A note goes by its words, and a frame of them is one of each.
            let held = values.flatMap { value -> [PromptValue] in
                guard let inside = rowNotes(value.card) else { return take(value, blank: name) ? [value] : [] }
                return inside.compactMap { note in
                    guard let said = noteSaid(note) else {
                        obstacles.append(.notText(blank: name, label: value.label))
                        return nil
                    }
                    // One note stays the card that was put in, so a reference is seen to stand for another.
                    let one = inside.count == 1 ? value : PromptValue(card: note, label: file.record(note).flatMap(noteName) ?? value.label)
                    notes[one.card] = said
                    return one
                }
            }
            guard !held.isEmpty else { continue }
            rows.append((name, held))
            let (more, isPast) = count.multipliedReportingOverflow(by: held.count)
            count = isPast ? .max : more
        }
        // Rows of cards multiply past any limit: past ours, only each row's first card is made, which says what would be sent.
        let isTooMany = count > PromptRequest.mostRuns
        var combinations: [[String: PromptValue]] = [[:]]
        for (name, held) in rows {
            combinations = combinations.flatMap { filled in held.prefix(isTooMany ? 1 : held.count).map { filled.merging([name: $0]) { $1 } } }
        }
        obstacles += settings.retired.map { .retired(model: $0) }
        if isTooMany { obstacles.append(.tooMany(runs: count)) }
        let skills = sent.skills.naming(sent.skills.named(in: props.text.plainText()))
        let runs = combinations.flatMap { filled in
            threads.prefix(isTooMany ? settings.models.count : threads.count).map { thread in
                PromptRequest.Run(model: thread.model, effort: settings.effort, filled: thread.filled.merging(filled) { $1 }, skills: skills, earlier: thread.earlier,
                                  from: thread.from, message: Self.message(props.text, filled: filled, words: words, notes: notes), files: sent.files)
            }
        }
        // Past what the model takes, leaving it room to answer; Claude Code adds words of its own.
        let added = method == .claudeCode ? ClaudeCodeModel.addedTokens(reading: !sent.files.isEmpty) : 0
        for model in settings.models {
            guard let limit = catalog[model]?.maxInputTokens, runs.contains(where: { $0.model == model && $0.tokens + added > limit / 10 * 9 }) else { continue }
            obstacles.append(.tooLong(model: model, most: limit))
        }
        return PromptRequest(at: turn, runs: runs, count: count, obstacles: obstacles, heard: heard(props, sending: rows.flatMap(\.held), words: words, notes: notes))
    }

    /// The cards a turn holds, as they are as it's asked: what each is called, a note's words as they stand in the sentence, and what goes for
    /// it. `sent` are the cards its blanks send, a frame's notes each by itself.
    private func heard(_ asked: any PromptAsking, sending sent: [PromptValue], words: [CardAnswer: CardWords], notes: [ShapeID: String]) -> [PromptHeard] {
        var heard: [PromptHeard] = [], had: Set<ShapeID> = []
        func hear(_ value: PromptValue, words said: String?) {
            guard had.insert(value.card).inserted else { return }
            let went = said ?? words[value.answer]?.titled
            // A prompt's one answer never says anything else.
            heard.append(PromptHeard(card: value.card, name: promptName(of: value), words: said,
                                     sent: value.turn == nil ? went.map(KeptAnswers.id) ?? "" : ""))
        }
        for value in sent { hear(value, words: notes[value.card]) }
        // A frame of several is named in the sentence, and its notes are what went.
        for value in asked.askedBlanks.flatMap(\.values) { hear(value, words: noted(value.card)) }
        for case .mention(let target, let label) in asked.text.runs { hear(PromptValue(card: target.shape, label: label), words: nil) }
        return heard
    }

    /// The talks a new turn may go on from, on each model: one where there's no turn before it, else one for each lot of cards the last was asked
    /// with, from the answer of that model, or from its first where the model has none.
    private func threads(_ turns: [PromptTurn], on models: [String], skills: PromptRequest.Skills, files: [PromptRequest.File])
        -> [(model: String, filled: [String: PromptValue], from: Int, earlier: [PromptRequest.Exchange])] {
        guard let last = turns.last else { return models.map { ($0, [:], 0, []) } }
        let file = file, kept = file[PromptAnswersProperty.self], answers = kept[last.id]
        var lots: [(cards: [String: ShapeID], places: [Int])] = []
        for (place, answer) in answers.enumerated() {
            let cards = answer.filled.mapValues(\.card)
            if let lot = lots.firstIndex(where: { $0.cards == cards }) { lots[lot].places.append(place) } else { lots.append((cards, [place])) }
        }
        if lots.isEmpty { lots = [([:], [])] }
        var made: [Int: [PromptRequest.Exchange]] = [:]
        return lots.flatMap { lot in
            models.map { model in
                let from = lot.places.first { answers[$0].model == model } ?? lot.places.first { !answers[$0].passed } ?? lot.places.first ?? 0
                let earlier = made[from] ?? exchanges(turns, to: from, kept: kept, skills: skills, files: files)
                made[from] = earlier
                return (model, answers.indices.contains(from) ? answers[from].filled : [:], from, earlier)
            }
        }
    }

    /// The turns as they go again, ending in the last one's answer at a place. A skill the model read, or that was put in, goes again where it
    /// was, once, as it is now; one that's loaded from the start is there already, and one that's been taken off isn't said at all.
    private func exchanges(_ turns: [PromptTurn], to place: Int, kept: KeptAnswers, skills: PromptRequest.Skills, files: [PromptRequest.File])
        -> [PromptRequest.Exchange] {
        var place = place, chain: [(turn: PromptTurn, answer: PromptAnswer?)] = []
        for turn in turns.reversed() {
            let answers = kept[turn.id], answer = answers.indices.contains(place) ? answers[place] : nil
            place = answer?.from ?? 0
            // A turn the thread was passed over for isn't part of its talk.
            if answer?.passed == true { continue }
            chain.append((turn, answer))
        }
        let always = Set(skills.loaded.compactMap(\.page))
        var had: Set<ShapeID> = []
        return chain.reversed().map { turn, answer in
            // What a turn with no answer read isn't in the talk, so a later turn that reads it says it.
            let read = (answer?.text.isEmpty == false ? answer?.read ?? [] : []).filter(\.wasGiven).compactMap { read -> PromptRequest.Exchange.Read? in
                if read.skill != nil {
                    guard let skill = skills.offered.first(where: { $0.page == read.file }), let page = skill.page, !always.contains(page),
                          had.insert(page).inserted else { return nil }
                    return .init(skills.path(FilePath.main.text, of: skill), skills.words(of: skill))
                }
                // A file is its skill's: one of a skill that's been taken off isn't said at all.
                if let home = read.home, !skills.offered.contains(where: { $0.skill == home }) { return nil }
                // By the file it was, else one at its path in the same skill; gone, it goes as it was read.
                let now = files.first { $0.file == read.file }
                    ?? skills.offered.first { $0.skill == read.home }.flatMap { skill in
                        let path = skills.path(skill.relative(read.path), of: skill)
                        return files.first { $0.skill == skill.skill && $0.path.text == path }
                    }
                if let now, case .text(let text) = now.content { return .init(now.path.text, text, file: now.file, in: now.skill) }
                return kept.text(read.text).map { .init(read.path, $0, file: read.file, in: read.home) }
            }
            return .init(turn: turn.id, you: kept.text(answer?.message) ?? message(of: turn), read: read, claude: answer?.text ?? "")
        }
    }

    /// A turn that nothing says how it was sent, its notes as they were asked and its other cards' words as they are.
    private func message(of turn: PromptTurn) -> String {
        let filled = Dictionary(turn.blanks.compactMap { blank in blank.values.first.map { (blank.name, $0) } }) { first, _ in first }
        let cards = filled.values + turn.text.mentioned.map { PromptValue(card: $0, label: "") }
        let words = Dictionary(cards.compactMap { value in (try? sentWords(of: value).get()).map { (value.answer, $0) } }) { first, _ in first }
        let then = Dictionary(turn.heard.compactMap { heard in heard.words.map { (heard.card, $0) } }) { first, _ in first }
        return Self.message(turn.text, filled: filled, words: words, notes: noteWords(filled).merging(then) { $1 })
    }

    /// The words of the notes in a turn's blanks, a frame of notes by its first: one run's.
    func noteWords(_ filled: [String: PromptValue]) -> [ShapeID: String] {
        Dictionary(filled.values.compactMap { value in rowNotes(value.card)?.first.map { (value.card, noteSaid($0) ?? "") } }) { first, _ in first }
    }

    /// The skills joined to a prompt as a run has them, by their `SKILL.md`s alone, and what each one's folder holds.
    func skillsJoined(to prompt: ShapeID, _ card: PromptCard) -> (skills: PromptRequest.Skills, contents: [ShapeID: SkillContents]) {
        let file = file, pulls = GuardedPulls(file[PulledLinesProperty.self]), joined = skills(triedBy: prompt)
        var contents: [ShapeID: SkillContents] = [:]
        let read = joined.compactMap { skill -> PromptRequest.Skill? in
            guard let held = SkillContents(of: skill, in: file) else { return nil }
            contents[skill] = held
            let text = held.main.flatMap { Self.words(of: $0, pulls: pulls) } ?? ""
            return PromptRequest.Skill(skillName(skill), skill: skill, page: held.main?.id, description: PromptRequest.Skill.description(of: text),
                                       FrontMatter.body(of: text))
        }
        // Of two of a name, the one Claude Code would load: the person's own at home over the project's, else the upper one.
        var chosen: [String: ShapeID] = [:]
        for one in read where chosen[one.name] == nil || isAtHome(one.skill) && !isAtHome(chosen[one.name]) { chosen[one.name] = one.skill }
        let skills = PromptRequest.Skills(read.map { one in
            chosen[one.name] == one.skill ? one : PromptRequest.Skill(one.name, skill: one.skill, page: one.page, one.text, isHidden: true)
        }, picks: card.claudePicks(among: joined.count))
        return (skills, contents)
    }

    /// The words of a skill's file as they're sent: a page written out; nil for one that isn't text, or is too large to hold.
    static func words(of file: SkillContents.File, pulls: GuardedPulls) -> String? {
        text(of: file.props.asset.map(\.data) ?? Data(pulls.writtenOut(file.props.text, of: file.id).utf8))
    }

    /// The skills joined to a prompt as a run has them, and every file of theirs that may be read: each `SKILL.md` among them where the model
    /// is to choose.
    private func skillsSent(to prompt: ShapeID, _ card: PromptCard) -> (skills: PromptRequest.Skills, files: [PromptRequest.File]) {
        let kept = file[PulledLinesProperty.self], skills = skillsJoined(to: prompt, card).skills
        var files: [PromptRequest.File] = []
        for one in skills.offered {
            for held in SkillSnapshot(of: one.skill, in: file, pulls: GuardedPulls(kept))?.files ?? [] {
                guard let path = FilePath(skills.path(held.path.text, of: one)) else { continue }
                if held.path.isMain {
                    // Loaded from the start, it's no file to read.
                    if skills.picks, !one.text.isEmpty { files.append(PromptRequest.File(path, of: held.id, .text(skills.words(of: one)))) }
                    continue
                }
                files.append(sent(held, at: path, in: one.skill, pulls: kept))
            }
        }
        return (skills, files)
    }

    /// Whether a skill is one of the person's own, saved where every project has it.
    private func isAtHome(_ skill: ShapeID?) -> Bool {
        if case .personal = skill.flatMap({ shape(inFile: $0)?.typed(as: Skill.self)?.tie?.place }) { true } else { false }
    }

    private static func text(of bytes: Data?) -> String? {
        bytes.flatMap { $0.contains(0) ? nil : String(data: $0, encoding: .utf8) }
    }

    private func sent(_ held: SkillSnapshot.File, at path: FilePath, in skill: ShapeID, pulls kept: KeptPulls) -> PromptRequest.File {
        let text = Self.text(of: held.content.bytes)
        let content: PromptRequest.File.Content
        if Self.isScript(held, text: text) {
            content = .refused(PromptSendingStyle.scriptRefusal)
        } else if let text {
            content = .text(text)
        } else if case .inFolder = held.content {
            content = .refused(PromptSendingStyle.largeRefusal)
        } else {
            content = .refused(PromptSendingStyle.binaryRefusal)
        }
        // The cards its pulled lines are of, for what's said of what's sent.
        let page = file.record(held.id)?.typed(as: SkillFile.self)?.props.text ?? ""
        let cards = Set(PullMarker.all(in: page).flatMap { kept[$0.id, on: held.id] ?? [] }.compactMap(\.source))
        let areNotes = cards.allSatisfy { card in file.record(card).map { registry.isTextCard($0.kind) } == true }
        return PromptRequest.File(path, of: held.id, content, in: skill, pulled: cards.count, areNotes: areNotes)
    }

    private static func isScript(_ file: SkillSnapshot.File, text: String?) -> Bool {
        if let mode = file.mode, mode & 0o111 != 0 { return true }
        // A page is words to read, wherever it's kept.
        return !file.path.isPage && (file.path.text.hasPrefix("scripts/") || text?.hasPrefix("#!") == true)
    }

    /// The words with what's put in them: a card of one line with no title stands in the sentence, any other apart from it.
    static func message(_ text: MentionText, filled: [String: PromptValue], words: [CardAnswer: CardWords], notes: [ShapeID: String] = [:]) -> String {
        var message = "", isApart = false
        func say(_ more: String) {
            guard !more.isEmpty else { return }
            if isApart {
                let rest = more.drop { $0.isWhitespace }
                guard !rest.isEmpty else { return }
                message += "\n\n" + rest
                isApart = false
            } else {
                message += more
            }
        }
        func put(_ card: CardWords) {
            let said = card.titled
            guard said.contains("\n") else { return say(said) }
            while message.last?.isWhitespace == true { message.removeLast() }
            message += message.isEmpty ? said : "\n\n" + said
            isApart = true
        }
        let blanks = text.blankRuns
        for (place, run) in text.runs.enumerated() {
            switch run {
            case .mention(let target, let label):
                if let card = words[CardAnswer(card: target.shape)] { put(card) } else { say("@" + label) }
            case .text(let written):
                let source = written as NSString
                var from = 0
                for blank in blanks[place] {
                    guard let value = filled[blank.name] else { continue }
                    let note = notes[value.card]
                    guard note != nil || words[value.answer] != nil else { continue }
                    say(source.substring(with: NSRange(from..<blank.range.lowerBound)))
                    if let note { say(NamedNote.standing(note, at: blank.range, in: source)) } else if let card = words[value.answer] { put(card) }
                    from = blank.range.upperBound
                }
                say(source.substring(from: from))
            }
        }
        return message
    }
}

/// What a model is told of a file it asks for and isn't given.
@MainActor
enum PromptSendingStyle {
    static let scriptRefusal = "Scripts don’t run here"
    static let binaryRefusal = "This file isn’t text"
    static let largeRefusal = "This file is too large to send"
}
