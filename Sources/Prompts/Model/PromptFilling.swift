import Canvas
import Foundation
import Mentions

extension MentionText {
    /// The blanks of each of its runs of words, by the run's place: what's code is worked out over them all, a pill among them being a letter,
    /// so a span or a block with a mention in it is still one.
    var blankRuns: [[PageText.Blank]] {
        var whole = "", starts: [Int] = [], length = 0
        for run in runs {
            starts.append(length)
            let words = if case .text(let words) = run { words } else { "\u{FFFC}" }
            whole += words
            length += words.utf16.count
        }
        var found = [[PageText.Blank]](repeating: [], count: runs.count), at = 0
        for blank in PageText.blanks(in: whole) where !blank.name.contains("\u{FFFC}") {
            while at + 1 < starts.count, starts[at + 1] <= blank.range.lowerBound { at += 1 }
            found[at].append(PageText.Blank(name: blank.name, range: blank.range.lowerBound - starts[at]..<blank.range.upperBound - starts[at]))
        }
        return found
    }
}

extension PromptAsking {
    /// The names between braces in its words (`{{change}}`), each once, as they first come: a row each. None that's in code.
    public var names: [String] {
        var seen: Set<String> = []
        return text.blankRuns.flatMap { $0 }.map(\.name).filter { seen.insert($0).inserted }
    }

    /// What's in the row of a name.
    public func values(of name: String) -> [PromptValue] { blanks.first { $0.name == name }?.values ?? [] }

    /// The rows its words have, without those of names they had once.
    var askedBlanks: [PromptBlank] { names.compactMap { name in blanks.first { $0.name == name } } }

    /// Its words with each blank that holds one card as that card's mention: how a turn reads once it's asked.
    var said: MentionText { said(filled: [:]) }

    /// As it went for one run: where a name holds several cards, that run's. A card with words to say says them, and is no pill: the words it
    /// was asked with (`heard`), else those `noted` has now. A card it was asked with is called what it was called then.
    func said(filled: [String: PromptValue], noted: (ShapeID) -> String? = { _ in nil }) -> MentionText {
        let then = Dictionary(heard.map { ($0.card, $0) }) { first, _ in first }
        let blanks = then.isEmpty && text.runs.count == 1 && self.blanks.isEmpty && filled.isEmpty ? [] : text.blankRuns
        return MentionText(text.runs.enumerated().flatMap { place, run -> [MentionRun] in
            guard case .text(let words) = run else {
                // A mention of a row keeps the name it was written with.
                guard case .mention(let target, _) = run, target.part == nil, let heard = then[target.shape] else { return [run] }
                return [.mention(target, label: heard.name)]
            }
            let source = words as NSString
            var runs: [MentionRun] = [], from = 0
            for blank in blanks.indices.contains(place) ? blanks[place] : [] {
                let held = filled[blank.name].map { [$0] } ?? values(of: blank.name)
                guard held.count == 1 else { continue }
                runs.append(.text(source.substring(with: NSRange(from..<blank.range.lowerBound))))
                let heard = then[held[0].card]
                if let words = heard == nil ? noted(held[0].card) : heard?.words {
                    runs.append(.text(NamedNote.standing(words, at: blank.range, in: source)))
                } else {
                    runs.append(.mention(PartAddress(held[0].card), label: heard?.name ?? held[0].label))
                }
                from = blank.range.upperBound
            }
            return runs + [.text(source.substring(from: from))]
        })
    }
}

extension PromptAsking {
    /// Fills the row of a name with a note. One that was never filled, unless the note was picked (`isPicked`): a row emptied stays empty.
    mutating func fill(_ name: String, with note: NamedNote, isPicked: Bool = false) {
        let row = PromptBlank(name: name, values: [PromptValue(card: note.id, label: note.name)])
        guard let at = blanks.firstIndex(where: { $0.name == name }) else { return blanks.append(row) }
        if isPicked, blanks[at].values.isEmpty { blanks[at] = row }
    }
}

extension PromptCard {
    /// One of its turns as it's to be asked: with the words typed over it, where there are some. With no turn, what's being written.
    func asked(at turn: PartID?) -> (any PromptAsking)? {
        guard let turn else { return self }
        return edit(of: turn) ?? everyTurn.first { $0.id == turn }
    }

    /// What was typed over a turn and not asked yet.
    func edit(of turn: PartID) -> PromptTurn? { edits.first { $0.id == turn } }

    /// Changes what `asked(at:)` reads. A turn itself isn't written over: what it would say instead is, until it's asked.
    mutating func ask(at turn: PartID?, _ change: (inout any PromptAsking) -> Void) {
        guard let turn else {
            var asking: any PromptAsking = self
            change(&asking)
            (text, blanks) = (asking.text, asking.blanks)
            return
        }
        guard let was = everyTurn.first(where: { $0.id == turn }) else { return }
        var asking: any PromptAsking = edit(of: turn) ?? was
        change(&asking)
        // Words back to what was asked are no edit.
        let isAsAsked = asking.text == was.text && asking.blanks == was.blanks
        let edited = isAsAsked ? nil : PromptTurn(id: turn, text: asking.text, blanks: asking.blanks)
        if let at = edits.firstIndex(where: { $0.id == turn }) {
            if let edited { edits[at] = edited } else { edits.remove(at: at) }
        } else if let edited {
            edits.append(edited)
        }
    }

    /// Every turn it holds, those of Before first: what their answers are kept by.
    var everyTurn: [PromptTurn] { (before?.turns ?? []) + turns }

    /// Changes one of its turns, on whichever side of the talk it is.
    mutating func change(_ turn: PartID, _ body: (inout PromptTurn) -> Void) {
        if let at = turns.firstIndex(where: { $0.id == turn }) { body(&turns[at]) }
        else if let at = before?.turns.firstIndex(where: { $0.id == turn }) { body(&before!.turns[at]) }
    }

    /// The card with the side that's looked at as its turns, and the other as what's Before: for reading only.
    func sided(_ showsBefore: Bool) -> PromptCard {
        guard showsBefore, let before, before.from <= turns.count else { return self }
        let parting = before.parting(among: turns.count)
        var card = self
        card.turns = Array(turns.prefix(parting)) + before.turns
        card.before = PromptBranch(from: parting, turns: Array(turns.dropFirst(parting)))
        return card
    }

    /// Puts `turn` after the first `index` turns of the side that's looked at (`onBefore`), which makes it Now. What was Now from where the two
    /// part is Before, but a side with nothing good never pushes out one that has something.
    mutating func ask(_ turn: PromptTurn, after index: Int, onBefore: Bool, kept: KeptAnswers) {
        let now = turns, was = before, shown = sided(onBefore).turns
        turns = Array(shown.prefix(index)) + [turn]
        // Asked from an earlier turn, what was typed over that one and those after it goes with them.
        let stands = Set(shown.prefix(index).map(\.id))
        edits.removeAll { !stands.contains($0.id) }
        let isReply = index == shown.count, isOnBefore = onBefore && was != nil
        // A reply to Now parts nothing.
        guard !isReply || isOnBefore else { return }
        let parting = isOnBefore ? min(index, was?.parting(among: now.count) ?? 0) : index
        var sides = [PromptBranch(from: parting, turns: Array(now.dropFirst(parting)))]
        // What was replied to is Now, so it isn't kept twice.
        if let was, !(isReply && isOnBefore) {
            sides.append(was.from >= parting ? PromptBranch(from: parting, turns: Array(now[parting..<max(parting, min(was.from, now.count))]) + was.turns) : was)
        }
        before = sides.first { $0.turns.contains { kept[$0].contains { $0.isGood && !$0.text.isEmpty } } }
            ?? sides.first { $0.turns.contains { kept[$0].contains { !$0.text.isEmpty } } }
    }

    /// Takes away a turn of the side that's looked at, and what came after it: of that side alone. Only a turn both sides share takes both;
    /// where Now has nothing left after they part, what was Before is the talk.
    mutating func delete(from turn: PartID, onBefore: Bool) {
        if onBefore, let was = before, let place = was.turns.firstIndex(where: { $0.id == turn }) {
            before?.turns.removeSubrange(place...)
            if place == 0 { before = nil }
        } else if let place = turns.firstIndex(where: { $0.id == turn }) {
            if let was = before, place == was.from, !onBefore {
                turns = Array(turns.prefix(place)) + was.turns
                before = nil
            } else {
                turns.removeSubrange(place...)
                if let was = before, place < was.from { before = nil }
            }
        }
        let held = Set(everyTurn.map(\.id))
        edits.removeAll { !held.contains($0.id) }
    }

    /// Pasted from another file, where its answers stayed: it goes back to what was first asked, to be asked here, with none of the talk that
    /// followed. Answers the person wrote over came with it, so the talk stands as far as the turns that have one, counted from the first, and
    /// what was asked next is what's asked here: never a turn with no answer, which would read as stopped and be sent with nothing said of it.
    mutating func startOver() {
        func stands(_ turns: [PromptTurn]) -> Int { turns.prefix { !$0.edited.allSatisfy(\.isBlank) }.count }
        let old = before.map { Array(turns.prefix($0.parting(among: turns.count))) + $0.turns } ?? []
        let side = [turns, old].first { stands($0) > 0 } ?? (turns.isEmpty ? old : turns)
        let kept = stands(side)
        if side.indices.contains(kept) { (text, blanks) = (side[kept].text, side[kept].blanks) }
        turns = side.prefix(kept).map { turn in
            var turn = turn
            // Of several runs, those with words are all there are: nothing says how many there were.
            turn.edited = turn.edited.filter { !$0.isBlank }.enumerated().map { EditedAnswer(run: $0.offset, text: $0.element.text) }
            return turn
        }
        (edits, before) = ([], nil)
    }

    /// The words it goes by where it says one thing of itself: the first it was asked.
    var opening: any PromptAsking { turns.first ?? (self as any PromptAsking) }
}

extension Transaction {
    /// Puts a card in a prompt, in the row `name`, or, with none, in the first with nothing in it; where there's none of those, as an `@` after its
    /// words. A card a row has already isn't put in it twice. False for the prompt itself, and where it can't be written. `label` is what the
    /// card is called; `turn` is the turn whose words and rows they are, with none what's being written. `answer` is the turn of a prompt `card`
    /// whose answer is put, and `run` which of its runs, where that isn't its latest: a mention can't say which, so with no row for it the words
    /// get a blank of its own.
    @discardableResult
    public mutating func put(_ card: ShapeID, called label: String, in prompt: ShapeID, at name: String? = nil, of turn: PartID? = nil,
                             answer: PartID? = nil, run: Int? = nil) -> Bool {
        guard card != prompt, let props = document[prompt]?.typed(as: PromptCard.self)?.props.asked(at: turn) else { return false }
        let value = PromptValue(card: card, label: label, turn: answer, run: run)
        /// The words with `more` after them, a space between where there's none.
        func after(_ words: MentionText, _ more: [MentionRun]) -> MentionText {
            let isApart = words.isBlank || words.runs.last.map { if case .text(let words) = $0 { words.last?.isWhitespace == true } else { false } } == true
            return MentionText(words.runs + (isApart ? [] : [.text(" ")]) + more)
        }
        guard let name = name ?? props.names.first(where: { props.values(of: $0).isEmpty }) else {
            guard answer != nil else {
                guard !props.text.mentioned.contains(card) else { return true }
                return write(prompt, turn) { $0.text = after($0.text, [.mention(PartAddress(card), label: label)]) }
            }
            guard !props.blanks.contains(where: { row in props.names.contains(row.name) && row.values.contains(value) }) else { return true }
            var name = "answer", next = 1
            while props.names.contains(name) { (name, next) = ("answer \(next + 1)", next + 1) }
            return write(prompt, turn) {
                $0.text = after($0.text, [.text("{{\(name)}}")])
                $0.blanks.removeAll { $0.name == name }
                $0.blanks.append(PromptBlank(name: name, values: [value]))
            }
        }
        guard !props.values(of: name).contains(where: { $0.card == card && $0.turn == answer && $0.run == run }) else { return true }
        return write(prompt, turn) {
            if let row = $0.blanks.firstIndex(where: { $0.name == name }) { $0.blanks[row].values.append(value) } else { $0.blanks.append(PromptBlank(name: name, values: [value])) }
        }
    }

    private mutating func write(_ prompt: ShapeID, _ turn: PartID?, _ body: (inout any PromptAsking) -> Void) -> Bool {
        let before = document[prompt]
        update(prompt, as: PromptCard.self) { $0.props.ask(at: turn, body) }
        return document[prompt] != before
    }
}
