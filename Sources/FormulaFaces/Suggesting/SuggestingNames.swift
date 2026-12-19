import AppKit
import Canvas
import Colors
import DetailPanel
import Formulas
import FuzzyMatching
import Queries
import QueryTranslation
import TextEditing
import Titles
import Topology
import Types

// The names that can come next at the caret, each with what it comes to: the shape's own, those of what a path or a query before the caret
// leads to, and in a test in brackets those of the thing tested; one shape's value by its title; the words of a query and the titles
// between its quotes; the colors where a color is written. Those that begin with what is typed come first, then those near it
// (NearWords.swift). Picking one puts it in place of the whole of the word the caret is in.

extension InPlaceWriting {
    /// The names, words of a query and titles that can come next at the caret.
    func continuations(_ session: WritingSession, facts: SuggestionFacts, force: Bool) -> [Suggestion] {
        let characters = Array(session.text), caret = session.view.entry.caret
        switch SuggestionReading.spot(in: session.text, caret: caret) {
        case .quoted(let word, let quote):
            guard givesColor(session) else { return [] }
            return colors(from: word) { color in (range: (caret - word.count)..<SuggestionReading.end(ofQuoted: quote, in: characters, from: caret), text: color + String(quote)) }
        case .query(let word, let titles?, let quote?): return self.titles(from: word, of: titles, quote: quote, in: session, facts: facts)
        case .query(let word, _, _): return queryWords(from: word, in: session)
        case .name(let spot):
            let names = names(for: spot, in: session, facts: facts, force: force)
            guard spot.isRoot, !spot.isInner, givesColor(session), let book = editor.colors else { return names }
            // Where a color is what is written, a word that begins one's name is the color, in quotes.
            let word = SuggestionReading.word(in: spot.run, among: book.names.map(\.name))
            return word.count > 1 ? names + colors(from: word) { ((caret - word.count)..<SuggestionReading.end(ofName: word, in: characters, from: caret, as: $0), "'\($0)'") } : names
        }
    }

    // MARK: Names

    private struct Candidate {
        let label: String
        /// Its kind, which says what it is in a test, where it comes to something else for each thing tested.
        var kind: FormulaKind?
    }

    private func names(for spot: NameSpot, in session: WritingSession, facts: SuggestionFacts, force: Bool) -> [Suggestion] {
        guard let set = facts.names(at: spot, found: { found(by: $0, in: session) }) else { return [] }
        let isOwn = spot.isRoot && !spot.isInner, characters = Array(session.text), caret = session.view.entry.caret
        var candidates = set.values.filter { !(isOwn && $0.key == session.slot) }.map { Candidate(label: $0.label, kind: $0.kind) }
        // What titles a type's notes is made from their typed values alone.
        let titled = session.giver.flatMap { giver in lightSlot(of: session) == TitleSource.slot ? giver : nil }
        if let titled {
            guard isOwn else { return [] }
            candidates = candidates.filter { book?.problem(withTitle: FormulaText(FormulaText.saying($0.label)), of: titled) == nil }
        } else {
            candidates += set.rows.map { Candidate(label: $0.label) }
            if isOwn {
                let holds = session.sample.flatMap { editor.shape(inFile: $0)?.kind }.map(editor.registry.containingKinds.contains) ?? false
                candidates += FormulaNames.everyShapesLists.filter { $0 == FormulaNames.inside ? holds : !facts.list($0).isEmpty }.map { Candidate(label: $0) }
            }
        }
        let called = spot.isRoot ? functions.map(\.name) : []
        let word = spot.quote == nil ? SuggestionReading.word(in: spot.run, among: candidates.map(\.label) + called) : spot.run, typed = SuggestionReading.plain(word)
        guard force || !typed.isEmpty || !spot.isRoot || spot.isInner else { return [] }
        let start = caret - word.count
        /// The words a name takes the place of; nil for one that isn't gone on to from what is typed, or that stands there whole.
        func place(of label: String) -> Range<Int>? {
            let end = spot.quote.map { SuggestionReading.end(ofQuoted: $0, in: characters, from: caret) } ?? SuggestionReading.end(ofName: word, in: characters, from: caret, as: label)
            let plain = SuggestionReading.plain(label)
            return plain.hasPrefix(typed) && plain != SuggestionReading.plain(String(characters[start..<end])) ? start..<end : nil
        }
        var seen = Set<String>()
        candidates = candidates.filter { seen.insert(SuggestionReading.plain($0.label)).inserted }
        func row(of candidate: Candidate, at place: Range<Int>) -> Suggestion {
            let said = FormulaText.saying(candidate.label, afterDot: !isOwn)
            let insert = spot.quote.map { SuggestionReading.escaped(candidate.label, in: $0) + String($0) } ?? said
            let about: Suggestion.About = spot.isInner ? .text(candidate.kind?.words.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "") : .asks(SuggestionAsk(text: spot.path.text + said, isItems: true))
            return Suggestion(words: candidate.label, about: about, take: .mend(place, insert))
        }
        func todayRow(at place: Range<Int>) -> Suggestion { Suggestion(words: Self.today, about: .asks(SuggestionAsk(text: Self.today)), take: .mend(place, Self.today)) }
        func row(of function: FormulaFunction, at place: Range<Int>) -> Suggestion {
            let isCalled = characters[place.upperBound...].first == "("
            return Suggestion(words: function.name, about: .text(function.gives), take: .mend(place, function.name + (isCalled ? "" : "(")))
        }
        var rows = candidates.compactMap { candidate in place(of: candidate.label).map { row(of: candidate, at: $0) } }
        let saysValues = isOwn && titled == nil
        if saysValues {
            if typed.count > 1 { rows += shapeValues(from: word, at: start..<caret, in: session, facts: facts) }
            if let place = place(of: Self.today) { rows.append(todayRow(at: place)) }
        }
        let functions = spot.isRoot ? functions : []
        if !typed.isEmpty { rows += functions.compactMap { function in place(of: function.name).map { row(of: function, at: $0) } } }
        // Then what comes near what is typed: the names, today and the functions, and last what other shapes hold. What says more of the words
        // typed is first (`cost total` is the total cost, and not `cost` and then it).
        let labels = candidates.map(\.label) + functions.map(\.name) + (saysValues ? [Self.today] : [])
        func row(_ index: Int, at place: Range<Int>) -> Suggestion {
            let function = index - candidates.count
            return function < 0 ? row(of: candidates[index], at: place) : function < functions.count ? row(of: functions[function], at: place) : todayRow(at: place)
        }
        func without(_ others: [Suggestion], _ these: [Suggestion]) -> [Suggestion] { others.filter { other in !these.contains { $0.words == other.words } } }
        if let quote = spot.quote {
            let place = (caret - spot.run.count)..<SuggestionReading.end(ofQuoted: quote, in: characters, from: caret)
            rows += SuggestionReading.near(spot.run, among: labels).map { row($0, at: place) }
        } else if let near = SuggestionReading.nearName(in: spot.run, among: labels) {
            let found = near.found.map { index in
                row(index, at: (caret - near.word.count)..<SuggestionReading.end(ofName: near.word, in: characters, from: caret, as: labels[index]))
            }
            rows = near.word.count > word.count ? found + without(rows, found) : rows + without(found, rows)
        }
        if saysValues, rows.count < WritingStyle.listLines, !SuggestionReading.endsInName(spot.run, among: labels) {
            rows += without(nearShapeValues(spot.run, at: (caret - spot.run.count)..<caret, in: session, facts: facts), rows)
        }
        return rows
    }

    /// The names of what stands at a place of the formula after a path typed there.
    func names(at place: Int, after path: String, in session: WritingSession, facts: SuggestionFacts) -> NameSet? {
        guard case .name(var spot) = SuggestionReading.spot(in: session.text, caret: place), let path = SuggestionReading.path(of: path) else { return nil }
        spot.path = path
        return facts.names(at: spot, found: { found(by: $0, in: session) })
    }

    /// What one other shape of the file holds, said by its title: `{"Flights"}.cost`, those that point at the sample first, and none that it
    /// points at or that comes back to it, which would wait for it. A type's formula, which is for many shapes, is offered those of no type.
    private func shapeValues(from word: String, at range: Range<Int>, in session: WritingSession, facts: SuggestionFacts) -> [Suggestion] {
        guard let sample = session.sample, let titles = titles(for: session) else { return [] }
        return shown(titles.values(from: word, limit: Self.valuesAsked, first: facts.list("incoming"), besides: Set(facts.list("outgoing")).union([sample]), plainOnly: session.giver != nil),
                     at: range, in: session)
    }

    /// Those near what is typed (`flihgts`), once they are found.
    private func nearShapeValues(_ words: String, at range: Range<Int>, in session: WritingSession, facts: SuggestionFacts) -> [Suggestion] {
        // Too few letters to be near anything: the file isn't read for them.
        guard SuggestionReading.plain(words).count >= SuggestionReading.nearFrom, let sample = session.sample, let titles = titles(for: session) else { return [] }
        let wanted = FileTitles.Wanted.values(besides: Set(facts.list("outgoing")).union([sample]), plainOnly: session.giver != nil)
        return shown(near(words, wanted, of: titles, in: session).values, at: range, in: session)
    }

    private func shown(_ values: [FileTitles.Value], at range: Range<Int>, in session: WritingSession) -> [Suggestion] {
        values.map { found in
            let said = "{" + SuggestionReading.title(found.title) + "}." + FormulaText.saying(found.label, afterDot: true)
            return Suggestion(words: "\(found.title) \(found.label)", about: .asks(SuggestionAsk(text: said, fills: session.role == .cell ? session.slot : nil)), take: .mend(range, said), isTrial: true)
        }
    }

    private static let today = "today"

    /// The most values of other shapes that are worked out for a list of them.
    private static let valuesAsked = 12

    // MARK: Colors

    /// The file's color names that go on from a word, then those near it, each with a dot of its color.
    private func colors(from word: String, placed: (String) -> (range: Range<Int>, text: String)) -> [Suggestion] {
        let typed = SuggestionReading.plain(word)
        let names = editor.colors?.names ?? []
        let near = SuggestionReading.near(word, among: names.map(\.name)).map { names[$0] }
        return (names.filter { SuggestionReading.plain($0.name).hasPrefix(typed) && SuggestionReading.plain($0.name) != typed } + near).map { color in
            let place = placed(color.name)
            return Suggestion(words: color.name, about: .asks(SuggestionAsk(text: "'\(color.name)'", fills: FormulaNames.colorSlot)), take: .mend(place.range, place.text))
        }
    }

    // MARK: In braces

    /// The titles of the file that go on from a word in a query's quotes, then those near it: those of types where it says what is of one.
    private func titles(from word: String, of titles: QueryTitles, quote: Character, in session: WritingSession, facts: SuggestionFacts) -> [Suggestion] {
        let caret = session.view.entry.caret, characters = Array(session.text), typed = SuggestionReading.plain(word)
        var found: [String]
        switch titles {
        case .types:
            let all = facts.typeTitles
            found = Array((all.filter { SuggestionReading.plain($0).hasPrefix(typed) } + SuggestionReading.near(word, among: all).map { all[$0] }).prefix(WritingStyle.listLines))
        case .shapes:
            guard let all = self.titles(for: session) else { return [] }
            found = all.titles(from: word, limit: WritingStyle.listLines)
            // One written whole is what was meant.
            if found.count < WritingStyle.listLines, !found.contains(where: { SuggestionReading.plain($0) == typed }) {
                found += near(word, .titles, of: all, in: session).titles.filter { !found.contains($0) }
            }
        }
        let end = SuggestionReading.end(ofQuoted: quote, in: characters, from: caret), isClosed = characters[end...].first == ")"
        return found.filter { $0 != String(characters[(caret - word.count)..<end]).dropLast(end > caret ? 1 : 0) }.map { title in
            Suggestion(words: title, take: .mend((caret - word.count)..<end, SuggestionReading.escaped(title, in: quote) + String(quote) + (titles == .types && !isClosed ? ")" : "")))
        }
    }

    /// How a query of the shapes a formula is about starts, then the words of the query language.
    private func queryWords(from word: String, in session: WritingSession) -> [Suggestion] {
        guard let vocabulary = editor.queries?.vocabulary else { return [] }
        let caret = session.view.entry.caret, characters = Array(session.text), place = (caret - word.count)..<caret
        var rows: [Suggestion] = []
        if characters[..<place.lowerBound].last(where: { !$0.isWhitespace }) == "{" {
            rows = WritingWords.queryStarts.filter { $0.text.hasPrefix(word) && $0.text != word }.map { Suggestion(words: $0.text, about: .text($0.about), take: .mend(place, $0.text)) }
        }
        let complete = QueryCompletions.completer(for: vocabulary, extraWords: [(":scope", WritingWords.scope)])
        guard let found = complete(word, word.utf16.count) else { return rows }
        let ranked = FuzzyMatcher.matches(word, in: found.items.map(\.label))
        let kept = found.items.indices.compactMap { index in ranked[index].map { (index, $0.score) } }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        return rows + kept.prefix(WritingStyle.listLines).map { found.items[$0.0] }.filter { item in !rows.contains { $0.words.hasPrefix(item.label) } }.map { item in
            Suggestion(words: item.label, about: .text(item.detail), take: .mend(place, item.insert))
        }
    }

    // MARK: The file's titles

    /// The shapes of the file by what they are called; nil while nobody has read them, which this asks for.
    private func titles(for session: WritingSession) -> FileTitles? {
        guard let index, session.titles == nil || session.areTitlesOld, session.titlesTask == nil else { return session.titles }
        session.areTitlesOld = false
        session.titlesTask = waiting(for: session) { [weak editor] () -> FileTitles? in
            guard let editor else { return nil }
            return await FileTitles.read(editor, index)
        } then: { field, session, titles in
            session.titlesTask = nil
            guard let titles else { return }
            session.titles = titles
            session.nearAsked = nil
            field.refresh(session)
        }
        return session.titles
    }
}
