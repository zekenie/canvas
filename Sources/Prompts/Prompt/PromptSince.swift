import Canvas
import Foundation
import Mentions

// What has changed since a prompt's turns were asked, worked out from what each run was sent (`prompt-answers`), the answers before it among
// that, against the file as it is. Nothing of it is stored and no dates are read, so it can't disagree with a page, and undoing an edit takes it back.

struct PromptSince: Equatable {
    /// The places among each turn's runs of those that were sent something whose words differ now: of both sides of the talk.
    var old: [PartID: Set<Int>] = [:]
    /// The files that changed after each turn of the side that's looked at: before the next was sent, or since.
    var changed: [PartID: [PromptChange]] = [:]
}

/// A file of a skill, a skill's line of the list, or a card a turn held, that was other words for one turn than for the next.
struct PromptChange: Hashable {
    /// As the model names the file; a skill's `SKILL.md` by the skill's name, where several are about.
    let path: String
    let file: ShapeID
    let added: Int
    let removed: Int
    /// The lines of its page that are new, by their places.
    let lines: Set<Int>
    /// What was taken out and what was put in, in the order they stand.
    var shown: [Line] = []

    struct Line: Hashable {
        let isNew: Bool
        let words: String
    }

    /// How much was put in and taken out, as it's said: a count for each there is, on a card and on its full page alike.
    var counts: [Count] {
        (added > 0 ? [Count(words: "+\(added)", spoken: "\(added) added", isAdded: true)] : [])
            + (removed > 0 ? [Count(words: "−\(removed)", spoken: "\(removed) removed", isAdded: false)] : [])
    }

    struct Count {
        let words, spoken: String
        let isAdded: Bool
    }
}

/// What a turn was given of one file.
private struct Given {
    /// As the change is called.
    let name: String
    let isSkill: Bool
    /// Its words, by their id among the file's texts; nil for a skill that was offered and not loaded.
    var words: String?
    /// The line a skill was offered by, likewise; nil for a file, and for a skill that was loaded without being offered.
    var listing: String?
}

extension CanvasEditor {
    /// `card` has the side that's looked at as its turns. Of Before nothing is said past its last turn: the talk as it was ends there.
    func promptSince(_ prompt: ShapeID, of card: PromptCard, isBefore: Bool) -> PromptSince {
        let file = file, kept = file[PromptAnswersProperty.self]
        var since = PromptSince()
        guard card.everyTurn.contains(where: { kept[$0.id].contains { !$0.text.isEmpty } }) else {
            cardChanges(card, isBefore: isBefore, into: &since)
            return since
        }
        // What would be sent now: a file is written out only where it was sent.
        let joined = skillsJoined(to: prompt, card), skills = joined.skills, pulls = GuardedPulls(file[PulledLinesProperty.self])
        let byPage = Dictionary(skills.joined.compactMap { skill in skill.page.map { ($0, skill) } }) { first, _ in first }
        var written: [ShapeID: String?] = [:]
        /// A file's words as they'd go now, found by the file it was or else by the path it had, in its skill where that's known; nil for one that
        /// has gone, or has none to give.
        func now(_ id: ShapeID?, at path: String, in home: ShapeID? = nil) -> String? {
            var held: SkillContents.File?
            for skill in skills.offered where held == nil && (home == nil || skill.skill == home) {
                let contents = joined.contents[skill.skill], inside = skills.path(skill.relative(path), of: skill)
                held = id.flatMap { contents?[$0] }
                    ?? contents?.files.first { file in file.path.map { skills.path($0.text, of: skill) == inside } == true }
            }
            guard let held else { return nil }
            if let found = written[held.id] { return found }
            let found = Self.words(of: held, pulls: pulls)
            written[held.id] = .some(found)
            return found
        }
        /// Whether what was kept is other than `text`. What's no longer kept says nothing.
        func differs(_ id: String?, from text: String?) -> Bool { kept.text(id).map { Self.bare($0) != text.map(Self.bare) } == true }
        var cards: [CardAnswer: CardWords?] = [:]
        func words(of value: PromptValue) -> CardWords? {
            if let found = cards[value.answer] { return found }
            let found = try? sentWords(of: value).get()
            cards[value.answer] = .some(found)
            return found
        }
        /// Whether the skills a run was given are others now, or say other words: one joined or taken away, hidden by another's name, its line
        /// of the list, or what was loaded of it. A file it never opened doesn't count.
        func isOld(skillsOf answer: PromptAnswer) -> Bool {
            var left = skills.joined
            for read in answer.read where read.skill != nil {
                guard let at = left.firstIndex(where: { read.file == nil ? $0.page == nil && $0.name == read.skill : $0.page == read.file }) else { return true }
                let skill = left.remove(at: at)
                if read.hidden != skill.isHidden { return true }
                if differs(read.listing, from: skill.listing) || read.wasGiven && differs(read.text, from: skills.words(of: skill)) { return true }
            }
            // Those joined since: one with no words is loaded nowhere, and so has no row.
            return left.contains { $0.isHidden || skills.picks || !$0.text.isEmpty }
        }
        /// Whether what a run was given is other words now.
        func isOld(_ answer: PromptAnswer, to turn: PromptTurn) -> Bool {
            if isOld(skillsOf: answer) { return true }
            if answer.read.contains(where: { $0.skill == nil && $0.wasGiven && differs($0.text, from: now($0.file, at: $0.path, in: $0.home)) }) { return true }
            // What was said again for the turns before is what would go again now: gone from its skill it goes as it was, with its skill not at all.
            for read in answer.carried {
                if let home = read.home, !skills.offered.contains(where: { $0.skill == home }) { return true }
                if let text = now(read.file, at: read.path, in: read.home), differs(read.text, from: text) { return true }
            }
            guard let message = kept.text(answer.message) else { return false }
            let filled = Dictionary(turn.blanks.compactMap { blank in answer.filled[blank.name].map { (blank.name, $0) } }) { first, _ in first }
            var said: [CardAnswer: CardWords] = [:]
            for value in filled.values + turn.text.mentioned.map({ PromptValue(card: $0, label: "") }) {
                guard let found = words(of: value) else { return true }
                said[value.answer] = found
            }
            return Self.message(turn.text, filled: filled, words: said, notes: noteWords(filled)) != message
        }
        /// Whether an answer before it that it went on from says other words than went with it: the person wrote over one since, or put one back.
        func isOld(_ answer: PromptAnswer, after earlier: ArraySlice<PromptTurn>) -> Bool {
            var place = answer.from
            for turn in earlier.reversed() {
                if turn.edit(of: place).map(KeptAnswers.id) != answer.went[turn.id.description] { return true }
                let answers = kept[turn.id]
                place = answers.indices.contains(place) ? answers[place].from : 0
            }
            return false
        }
        let parting = card.before?.parting(among: card.turns.count) ?? 0
        for (side, start) in [(card.turns, 0), (card.turns.prefix(parting) + (card.before?.turns ?? []), parting)] {
            for index in start..<side.count {
                let turn = side[index]
                for (place, answer) in kept[turn.id].enumerated() where !answer.passed && !answer.text.isEmpty
                    && (isOld(answer, to: turn) || isOld(answer, after: side[..<index])) { since.old[turn.id, default: []].insert(place) }
            }
        }
        let given = card.turns.compactMap { turn in Self.given(turn.id, kept: kept).map { (turn: turn.id, files: $0) } }
        for (index, one) in given.enumerated() {
            let next = index + 1 < given.count ? given[index + 1].files : nil
            if next == nil, isBefore { continue }
            for (id, was) in Self.ordered(one.files) {
                if let next, next[id] == nil { continue }
                let skill = byPage[id]
                /// What was given and what was given next, or would be now; nil where they're the same or one can't be said.
                func pair(_ then: String?, _ after: String?, _ current: String?) -> (old: String, new: String)? {
                    Self.differing(kept.text(then), next == nil ? current : kept.text(after))
                }
                let words = pair(was.words, next?[id]?.words, skill.map { skills.words(of: $0) } ?? now(id, at: was.name))
                let listing = pair(was.listing, next?[id]?.listing, skill?.listing)
                guard words != nil || listing != nil else { continue }
                since.changed[one.turn, default: []].append(change(was.name, of: id, words: words, listing: listing))
            }
        }
        cardChanges(card, isBefore: isBefore, into: &since)
        return since
    }

    /// A card a turn held that says something else than it did when the turn was asked: by the next turn that held it, or as it is now.
    private func cardChanges(_ card: PromptCard, isBefore: Bool, into since: inout PromptSince) {
        struct Held: Hashable {
            let answer: CardAnswer
            let isWords: Bool
        }
        /// What of a card a turn held: a prompt's one answer, where that's what was put in it.
        func value(_ heard: PromptHeard, in turn: PromptTurn) -> PromptValue {
            turn.blanks.lazy.flatMap(\.values).first { $0.card == heard.card } ?? PromptValue(card: heard.card, label: heard.name)
        }
        var now: [Held: (words: String?, sent: String)?] = [:]
        /// What a card would send now, as it did for a turn: a note in a row its words, any other its words under its title. Nil where it
        /// has gone, or has none to give.
        func current(_ heard: PromptHeard, _ value: PromptValue) -> (words: String?, sent: String)? {
            // By the way it was held too: one turn has a note's words and another its pill, and they don't say the same.
            let key = Held(answer: value.answer, isWords: heard.words != nil)
            if let found = now[key] { return found }
            var found: (words: String?, sent: String)?
            if file.record(heard.card) == nil {
                found = nil
            } else if heard.words != nil {
                let words = noted(heard.card) ?? ""
                found = (words, KeptAnswers.id(of: words))
            } else if case .success(let words) = sentWords(of: value) {
                found = (nil, KeptAnswers.id(of: words.titled))
            }
            now[key] = .some(found)
            return found
        }
        for (index, turn) in card.turns.enumerated() {
            for heard in turn.heard where !heard.sent.isEmpty {
                // Only one held in the same way says what it was then: a note in a row, a card's pill, or the same answer of a prompt.
                let held = value(heard, in: turn)
                let next = card.turns[(index + 1)...].lazy.compactMap { turn in
                    turn.heard.first { $0.card == heard.card && ($0.words == nil) == (heard.words == nil) && value($0, in: turn).answer == held.answer }
                }.first
                if next == nil, isBefore { continue }
                guard let after = next.map({ (words: $0.words, sent: $0.sent) }) ?? current(heard, held), after.sent != heard.sent else { continue }
                var added = 0, removed = 0, shown: [PromptChange.Line] = []
                // Only a note's words were kept as words: of any other card there's no saying which lines.
                if let old = heard.words, let new = after.words {
                    let was = old.split(separator: "\n", omittingEmptySubsequences: false), now = new.split(separator: "\n", omittingEmptySubsequences: false)
                    let difference = now.difference(from: was)
                    (added, removed) = (difference.insertions.count, difference.removals.count)
                    shown = Self.inOrder(difference, old: was, new: now)
                }
                since.changed[turn.id, default: []].append(PromptChange(path: heard.name, file: heard.card, added: added, removed: removed, lines: [], shown: shown))
            }
        }
    }

    /// What differs of the files both sides of a parted talk were given: what Before was given against what Now was.
    func promptChanges(from before: [PartID], to now: [PartID]) -> [PromptChange] {
        let kept = file[PromptAnswersProperty.self]
        func files(_ turns: [PartID]) -> [ShapeID: Given] {
            turns.reduce(into: [:]) { files, turn in files.merge(Self.given(turn, kept: kept) ?? [:]) { $1 } }
        }
        let was = files(before)
        return Self.ordered(files(now)).compactMap { id, is_ in
            guard let then = was[id] else { return nil }
            let words = Self.differing(kept.text(then.words), kept.text(is_.words)), listing = Self.differing(kept.text(then.listing), kept.text(is_.listing))
            return words == nil && listing == nil ? nil : change(is_.name, of: id, words: words, listing: listing)
        }
    }

    /// What a turn was given of the files, as the first of its runs that answered has it; nil for one with no answer.
    private static func given(_ turn: PartID, kept: KeptAnswers) -> [ShapeID: Given]? {
        guard let answer = kept[turn].first(where: { !$0.passed && !$0.text.isEmpty }) else { return nil }
        let several = answer.read.filter { $0.skill != nil }.count > 1
        var files: [ShapeID: Given] = [:]
        for read in answer.read + answer.carried {
            guard let id = read.file, read.skill == nil ? read.wasGiven : !read.hidden else { continue }
            let name = read.skill.map { several ? $0 : FilePath.main.text } ?? read.path
            files[id] = Given(name: name, isSkill: read.skill != nil, words: read.wasGiven ? read.text : nil, listing: read.listing)
        }
        return files
    }

    /// The skills' pages first, then as their names go.
    private static func ordered(_ files: [ShapeID: Given]) -> [(key: ShapeID, value: Given)] {
        files.sorted { ($0.value.isSkill ? 0 : 1, $0.value.name) < ($1.value.isSkill ? 0 : 1, $1.value.name) }
    }

    private static func differing(_ old: String?, _ new: String?) -> (old: String, new: String)? {
        guard let old = old.map(bare), let new = new.map(bare), old != new else { return nil }
        return (old, new)
    }

    /// A skill's words without the line that says where its files are, which comes and goes with a second skill.
    private static func bare(_ words: String) -> String {
        guard words.hasPrefix(PromptRequest.Skills.baseDirectory), let end = words.range(of: "\n\n") else { return words }
        return String(words[end.upperBound...])
    }

    private func change(_ name: String, of id: ShapeID, words: (old: String, new: String)?, listing: (old: String, new: String)?) -> PromptChange {
        // The break that ends a file is no line of its own.
        func lines(_ text: String) -> [Substring] { text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0) }
        let text = file.record(id)?.typed(as: SkillFile.self)?.props.text ?? "", page = lines(text)
        var found: Set<Int> = [], added = 0, removed = 0, shown: [PromptChange.Line] = []
        if let words {
            let new = lines(words.new), difference = new.difference(from: lines(words.old))
            // Where they are on the page as it is now, which has its front matter over what was sent.
            let offset = page.count - new.count
            removed = difference.removals.count
            shown = Self.inOrder(difference, old: lines(words.old), new: new)
            for case .insert(let at, let line, _) in difference {
                added += 1
                if page.indices.contains(at + offset), page[at + offset] == line { found.insert(at + offset) }
                else if let place = page.firstIndex(of: line) { found.insert(place) }
            }
        }
        if let listing {
            // Its line of the list is what its front matter says of when to use it.
            (added, removed) = (added + 1, removed + 1)
            shown = [(false, listing.old), (true, listing.new)].map { PromptChange.Line(isNew: $0.0, words: Self.said(listing: $0.1)) } + shown
            if let field = FrontMatter(text)?.fields.first(where: { $0.key == "description" }) {
                let source = text as NSString
                let first = lines(source.substring(to: field.range.lowerBound)).count, count = lines(source.substring(with: NSRange(field.range))).count
                found.formUnion(first..<first + max(1, count))
            }
        }
        return PromptChange(path: name, file: id, added: added, removed: removed, lines: found, shown: shown)
    }

    /// The lines of a difference as they stand: what was taken out of a place over what was put there.
    private static func inOrder(_ difference: CollectionDifference<Substring>, old: [Substring], new: [Substring]) -> [PromptChange.Line] {
        var removed: Set<Int> = [], inserted: Set<Int> = []
        for change in difference {
            switch change {
            case .remove(let at, _, _): removed.insert(at)
            case .insert(let at, _, _): inserted.insert(at)
            }
        }
        var lines: [PromptChange.Line] = [], was = 0, now = 0
        while was < old.count || now < new.count {
            if removed.contains(was) {
                lines.append(PromptChange.Line(isNew: false, words: String(old[was])))
                was += 1
            } else if inserted.contains(now) {
                lines.append(PromptChange.Line(isNew: true, words: String(new[now])))
                now += 1
            } else {
                (was, now) = (was + 1, now + 1)
            }
        }
        return lines
    }

    /// A skill's line of the list, "- name: when to use it", as its description.
    private static func said(listing: String) -> String {
        guard let colon = listing.range(of: ": ") else { return listing }
        return "description: " + listing[colon.upperBound...]
    }
}
