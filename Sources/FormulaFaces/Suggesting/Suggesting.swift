import AppKit
import Canvas
import Colors
import DetailPanel
import Formulas
import FormulaWords
import Foundation
import FuzzyMatching
import Geometry
import Queries
import QueryTranslation
import Titles
import Topology
import Types

// What the list by a formula being written offers, in this order: what mends a slip the caret is past; where shapes stand where a number
// goes, the values they hold, each with its answer; with nothing written yet or words, whole formulas in words, each with the answer it
// gives on the shape it is tried on (at most five); where several stand where one goes, what makes one of them; then the names that go on
// from what is typed, each with what it comes to; in braces, what a query can say there (`SuggestingNames.swift`); functions once a letter is
// typed; and the words themselves, for the model. At most six rows. The lit one is tried on the board (`SuggestingTake.swift`).

/// A row of the list before it is a choice: what it says, what it comes to, and what picking it does.
struct Suggestion {
    enum Take {
        /// A range of the text changed to other words: a slip mended, a name or a word put in place of the one being typed.
        case mend(Range<Int>, String)
        /// A whole formula in place of the text; it brings its name where a value is being named, if what is typed there begins its words.
        case formula(String, name: String?, words: String)
        /// Words to be asked of the model.
        case ask(String)
    }

    enum About {
        case none
        /// Said as it is: a function's line, a kind.
        case text(String)
        /// What is asked of the engine, which the row says once it has landed.
        case asks(SuggestionAsk)
    }

    var words: String
    var about: About = .none
    var take: Take
    var hint: String?
    /// A whole formula the board shows while the row is lit, and what a value made of it would be called.
    var formula: String?
    var name: String?
    /// It is left out once what it comes to is a slip: of another kind than the field's, or read by what it would read.
    var isTrial = false
}

extension InPlaceWriting {
    // MARK: What is listed

    /// The rows under the field: why a name or a slip can't be kept, what the choices of a kind are, else what can come next.
    func listing(_ session: WritingSession, shown problem: FormulaProblem?) -> [WritingChoice] {
        if session.isAsking { return [WritingChoice(note: WritingWords.interpreting)] }
        if let failure = session.askFailure { return [WritingChoice(note: failure)] }
        // A list Escape shut stays shut until something is typed.
        if session.isListShut, session.taken == nil, session.choices.isEmpty { return [] }
        if let problem { return slip(problem, in: session) }
        if let taken = session.taken { return [WritingChoice(note: taken)] }
        if !session.choices.isEmpty { return session.choices }
        guard !session.isListShut, session.isFormula || (session.role == .new && session.isEmpty) else { return [] }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        defer { listingCost = max(listingCost, clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) }
        return suggested(for: session)
    }

    /// Reads what the shape answers to as the list first needs it; the list is made again as it lands.
    func beginSuggesting(_ session: WritingSession) {
        if session.facts == nil, session.factsTask == nil { readFacts(session) }
    }

    private func readFacts(_ session: WritingSession) {
        guard let index, let key = names(for: session) else { return }
        session.factsTask?.cancel()
        let shape = session.shape, giver = session.giver
        session.factsTask = waiting(for: session) { [weak editor] () -> SuggestionFacts? in
            guard let editor else { return nil }
            return await SuggestionFacts.read(key, for: shape, ofType: giver, index: index, editor: editor)
        } then: { field, session, facts in
            session.factsTask = nil
            guard let facts else { return }
            // What the rows came to on another shape is nothing to show while they are worked out on this one.
            if facts.sample != session.sample { session.answers = [:] }
            session.facts = facts
            session.ideasKey = ""
            session.asked = []
            field.refresh(session)
        }
    }

    /// The file is another than the list was made from: what the shape answers to is read again, and what the rows come to asked again, once
    /// it has been still for a moment. The list says what it said until that lands.
    func freshen(_ session: WritingSession) {
        guard session.facts != nil || session.factsTask != nil else { return }
        session.freshening?.cancel()
        session.freshening = editor.scheduler.schedule(after: WritingStyle.still) { [weak self, weak session] in
            guard let self, let session, self.session === session, !session.isEnding else { return }
            session.freshening = nil
            session.areTitlesOld = true
            readFacts(session)
            evaluate(session)
        }
    }

    /// Whether the line asks the model: more than a word, none of them joining, and it doesn't read.
    func isSaying(_ session: WritingSession) -> Bool {
        guard session.isFormula, session.problem != nil, SuggestionReading.isWords(session.text) else { return false }
        let words = session.text.split(whereSeparator: \.isWhitespace)
        return words.count > 1 && !words.contains { ["and", "or", "not"].contains($0.lowercased()) }
    }

    /// Whether there is a model to ask.
    var canAsk: Bool { editor.formulaWords?.isAvailable == true }

    private func suggested(for session: WritingSession) -> [WritingChoice] {
        beginSuggesting(session)
        guard let facts = session.facts else { return [] }
        let text = session.text, blank = text.trimmed.isEmpty, isSaying = isSaying(session)
        var rows: [Suggestion] = []
        if blank || SuggestionReading.isWords(text) { rows += ideaRows(session, facts: facts, typed: blank ? nil : text) }
        if let many = session.many, !blank { rows += ways(of: many, in: session).filter { way in !rows.contains { $0.formula == way.formula } } }
        let isNaming = session.role == .new && session.isInName
        if session.isFormula, !isNaming, !isSaying, rows.count < Self.ideasListed {
            rows += continuations(session, facts: facts, force: blank)
        }
        // Formulas whose words are only near those typed come after every name: a name being typed is what is meant.
        if !blank, rows.count < WritingStyle.listLines, SuggestionReading.isWords(text) {
            rows += ideaRows(session, facts: facts, typed: text, isNear: true).filter { near in !rows.contains { $0.formula == near.formula } }
        }
        if isSaying, canAsk { rows.append(Suggestion(words: text.trimmed, take: .ask(text.trimmed))) }
        var asks: [SuggestionAsk] = [], choices: [WritingChoice] = []
        for suggestion in rows {
            guard choices.count < WritingStyle.listLines else { break }
            if case .asks(let ask) = suggestion.about { asks.append(ask) }
            if let choice = choice(for: suggestion, in: session) { choices.append(choice) }
        }
        answers(of: asks, for: session)
        // On a type, whose shape the formulas are tried on heads them.
        if session.giver != nil, choices.contains(where: { $0.formula != nil }), let sample = session.sample { return [WritingChoice(heading: title(of: sample))] + choices }
        return choices
    }

    /// A row as the list has it: what it comes to once that is known, and what lighting and picking it does.
    private func choice(for suggestion: Suggestion, in session: WritingSession) -> WritingChoice? {
        var row = WritingRow(words: suggestion.words, hint: suggestion.hint)
        var answer: String?
        switch suggestion.about {
        case .none: break
        case .text(let text): row.about = text
        case .asks(let ask):
            if let said = session.answers[ask.key] {
                if suggestion.isTrial, said.isSlip { return nil }
                if let dot = dot(of: said) { row.dot = dot } else { row.about = said.words }
                answer = said.words
            }
        }
        if case .ask = suggestion.take {
            row.words = WritingWords.ask(row.words)
            row.isAsk = true
        }
        let take = suggestion.take, formula = suggestion.formula
        return WritingChoice(row: row, formula: formula, name: suggestion.name, answer: answer, pick: { [weak self, weak session] in
            guard let self, let session else { return }
            apply(take, in: session)
        }, tries: formula.flatMap { formula in
            // A line being added is nowhere in the file yet: the row lights what it reads, and says what it comes to.
            guard session.role == .cell else { return nil }
            return { [weak self, weak session] in
                guard let self, let session else { return {} }
                return tryOnBoard(formula, in: session)
            }
        })
    }

    /// The functions of the language, which the plugins that ship settle.
    var functions: [FormulaFunction] { functionTable.functions }

    // MARK: A slip

    /// What a slip the caret is past offers: what it was probably meant as; and, where shapes stand where a number or a day goes, the
    /// values they hold, each with what the formula comes to with it.
    private func slip(_ problem: FormulaProblem, in session: WritingSession) -> [WritingChoice] {
        beginSuggesting(session)
        let text = session.text, characters = Array(text)
        guard let range = problem.range, range.upperBound <= characters.count else { return [WritingChoice(note: problem.line)] }
        let word = String(characters[range])
        // Shapes where a value goes: which of theirs is meant. The ones there hold it, where the words are a path to them; else it is what
        // shapes there can hold.
        if case .value(let wanted)? = problem.wanted {
            let held = session.facts.flatMap { facts in names(at: range.lowerBound, after: word, in: session, facts: facts) }?.labels(of: wanted.kind) ?? []
            let before = String(characters[..<range.lowerBound]), after = String(characters[range.upperBound...])
            let ways = (held.isEmpty ? problem.options : held).prefix(5).map { name in
                let fixed = word + "." + FormulaText.saying(name, afterDot: true)
                return (fixed: fixed, ask: SuggestionAsk(text: before + fixed + after))
            }
            answers(of: ways.map(\.ask), for: session)
            let rows = useful(ways, in: session, asking: \.ask).compactMap { way in
                choice(for: Suggestion(words: way.fixed, about: .asks(way.ask), take: .mend(range, way.fixed)), in: session)
            }
            if !rows.isEmpty { return [WritingChoice(note: problem.message)] + rows }
        }
        guard let hint = problem.hint ?? likeliest(to: word, at: range, problem: problem, in: session) else { return [WritingChoice(note: problem.line)] }
        return [WritingChoice(problem.message, hint: hint) { [weak self, weak session] in
            guard let self, let session else { return }
            mend(range, with: hint, in: session)
        }]
    }

    /// What a mistyped name was probably meant as, where the names of the shapes it is for (the engine's hint) don't say: one the file has,
    /// where it can be said there.
    private func likeliest(to word: String, at range: Range<Int>, problem: FormulaProblem, in session: WritingSession) -> String? {
        guard problem.wanted == .name, let facts = session.facts else { return nil }
        var labels: [String] = []
        func add(_ set: NameSet) {
            for value in set.values where !labels.contains(value.label) { labels.append(value.label) }
            for row in set.rows where !labels.contains(row.label) { labels.append(row.label) }
        }
        add(facts.sampleSet)
        for list in FormulaNames.everyShapesLists { add(facts.set(ofList: list)) }
        for type in facts.everyType { add(type) }
        guard let near = Suggestions.closest(to: word, among: labels, limit: 1).first else { return nil }
        let before = Array(session.text)[..<range.lowerBound], said = FormulaText.saying(near, afterDot: before.last { !$0.isWhitespace } == ".")
        // In a test in brackets a name is the item's: one of it that takes `me.` to say can't be said there.
        if case .name(let spot) = SuggestionReading.spot(in: session.text, caret: range.upperBound), spot.isInner, said.hasPrefix("me.") { return nil }
        return said
    }

    // MARK: Several where one goes

    /// What makes one of several: each way, with what the formula comes to made so.
    private func ways(of problem: FormulaProblem, in session: WritingSession) -> [Suggestion] {
        let characters = Array(session.text), range = problem.range.flatMap { $0.upperBound <= characters.count ? $0 : nil } ?? 0..<characters.count
        let part = String(characters[range]).trimmed
        guard !part.isEmpty else { return [] }
        let before = String(characters[..<range.lowerBound]), after = String(characters[range.upperBound...])
        // What there can be several of, by what the engine says makes one of them.
        let options = problem.options, ways: [(function: String, words: String)] = options.contains("sum") ? [("sum", "sum"), ("avg", "average"), ("max", "largest"), ("count", "how many")]
            : options.contains("max") ? [("max", "latest"), ("min", "earliest"), ("count", "how many")]
            : options.contains("any") ? [("any", "any"), ("all", "all"), ("count", "how many")]
            : options.contains("join") ? [("first", "first"), ("join", "all, as one text"), ("count", "how many")] : [("count", "how many"), ("first", "first")]
        return ways.map { way in
            // How many of a row's there are is said of the row, not of a value of theirs.
            let counted = way.function == "count" ? session.ideas.first { $0.formula.hasPrefix("count(") && part.hasPrefix($0.formula.dropFirst(6).dropLast() + ".") } : nil
            let made = counted?.formula ?? "\(way.function)(\(part))", formula = before + made + after
            let idea = counted ?? session.ideas.first { $0.formula == made }, words = idea?.words ?? "\(way.words) of \(part)"
            return Suggestion(words: words, about: .asks(SuggestionAsk(text: formula)), take: .formula(formula, name: before.isEmpty && after.isEmpty ? idea?.name : nil, words: words),
                              formula: formula, isTrial: true)
        }
    }

    /// Those of some formulas that come to something, once each has its answer: what comes to nothing is left out unless nothing else is
    /// there, and what doesn't read always.
    private func useful<Row>(_ rows: [Row], in session: WritingSession, asking ask: (Row) -> SuggestionAsk, keepsBlank: (Row) -> Bool = { _ in false }) -> [Row] {
        let answered = rows.compactMap { row in session.answers[ask(row).key].map { (row: row, said: $0) } }
        guard answered.count == rows.count else { return rows }
        let reads = answered.filter { !$0.said.isSlip }, useful = reads.filter { $0.said != .blank || keepsBlank($0.row) }
        return (useful.isEmpty ? reads : useful).map(\.row)
    }

    // MARK: Whole formulas in words

    /// Those the words typed fit, or, `isNear`, those they are near where they fit none (a typo in each word).
    private func ideaRows(_ session: WritingSession, facts: SuggestionFacts, typed: String?, isNear: Bool = false) -> [Suggestion] {
        guard lightSlot(of: session) != TitleSource.slot else { return [] }
        var ideas = currentIdeas(session, facts: facts)
        if session.role == .new, !givesColor(session) {
            // A name typed finds them too: what would be called that, or what its words say.
            let name = session.name.trimmed
            if !name.isEmpty, !session.isNameOffered, session.lent == nil {
                let near = ideas.filter { $0.name != "color" && (SuggestionReading.plain($0.name ?? "").hasPrefix(SuggestionReading.plain(name)) || WholeFormulas.fits($0, name)) }
                ideas = !near.isEmpty || session.isInName ? near : ideas.filter { $0.name != "color" }
            }
        }
        if let typed {
            let fitting = ideas.filter { WholeFormulas.fits($0, typed) }
            ideas = !isNear ? fitting : fitting.isEmpty ? ideas.filter { WholeFormulas.isNear($0, typed) } : []
        }
        let pool = Array(ideas.prefix(Self.ideasAsked))
        answers(of: pool.map { SuggestionAsk(text: $0.formula, fills: $0.fills) }, for: session)
        // A color that no shape of the sample has yet is still one the type may give.
        return useful(pool, in: session, asking: { SuggestionAsk(text: $0.formula, fills: $0.fills) }, keepsBlank: { $0.isColor && givesColor(session) }).prefix(Self.ideasListed).map { idea in
            Suggestion(words: idea.words, about: .asks(SuggestionAsk(text: idea.formula, fills: idea.fills)), take: .formula(idea.formula, name: idea.name, words: idea.words),
                       formula: idea.formula, name: idea.name, isTrial: true)
        }
    }

    /// At most this many whole formulas are listed, and this many are worked out to choose from.
    static let ideasListed = 5
    static let ideasAsked = 40

    /// The ideas for what the formula fills, made again where that changes (a line named `color` fills a color).
    private func currentIdeas(_ session: WritingSession, facts: SuggestionFacts) -> [Idea] {
        let fills = fills(of: session, facts: facts)
        let key = "\(fills) \(session.slot)"
        if session.ideasKey == key { return session.ideas }
        session.ideasKey = key
        let set = facts.set(of: facts.key)
        let slot = lightSlot(of: session)
        let hasTypes = !facts.key.givers.isEmpty
        let isNote = editor.shape(inFile: session.sample ?? session.shape).map { editor.registry.typeRows(of: $0.kind) != nil } ?? true
        let own = set.values.filter { $0.key != slot }
        let colors = ["red", "orange", "green"].filter { editor.colors?.named($0) != nil }
        let input = IdeaInput(fills: fills, isFresh: session.role == .new, own: own,
                              has: session.giver == nil && session.role == .new ? facts.sampleSet.values.map(\.label) : own.map(\.label),
                              formulas: facts.formulas, rows: set.rows, far: { facts.far(of: $0) },
                              inside: facts.set(ofList: "inside").numbers, insideCount: facts.list("inside").count,
                              incoming: hasTypes ? [] : facts.set(ofList: "incoming").numbers, incomingCount: hasTypes ? 0 : facts.list("incoming").count,
                              isPlace: !isNote, hasTypes: hasTypes, hasColorFormula: facts.names?.targets[FormulaNames.colorSlot]?.formula != nil,
                              numbers: facts.numbers(of: own), colors: colors)
        session.ideas = WholeFormulas.make(input)
        return session.ideas
    }

    /// What the formula on the line fills, as far as its name says.
    private func fills(of session: WritingSession, facts: SuggestionFacts) -> IdeaInput.Fills {
        if givesColor(session) { return .color }
        guard session.role != .new, let value = facts.names?.values.first(where: { $0.key == session.slot }) else { return .anything }
        return switch value.kind {
        case .number: .number
        case .day: .day
        case .yesNo: .yesNo
        case .text, .choice: .text
        case .any: .anything
        }
    }

    /// The slot a formula fills, `$color` for the color; `""` for a value that has no name yet.
    func lightSlot(of session: WritingSession) -> String {
        if session.role == .new {
            let name = session.name.trimmed
            return name.isEmpty ? "" : property(named: name, in: session) ?? ""
        }
        return session.slot
    }

    /// Whether what is written gives the color: the color's formula, or a line named so, though no formula is on it yet.
    func givesColor(_ session: WritingSession) -> Bool {
        if lightSlot(of: session) == FormulaNames.colorSlot { return true }
        guard session.role == .new, let record = editor.shape(inFile: session.shape) else { return false }
        return editor.formulaProperty(named: session.name.trimmed, on: record) == FormulaNames.colorSlot
    }
}

extension InPlaceWriting {
    // MARK: Several where one goes

    /// What the formula typed comes to on the shape it is tried on, where that is several values: the list then offers what makes one of
    /// them (`ways(of:in:)`). Asked of the engine off the main actor, once the typing pauses by being asked again.
    func evaluate(_ session: WritingSession) {
        session.evaluating?.cancel()
        session.evaluating = nil
        session.evaluatingText = nil
        guard session.isFormula, !session.isEmpty, session.problem == nil, let index else { return }
        beginSuggesting(session)
        guard let sample = session.sample else { return }
        let text = session.text, allowsSeveral = takesSeveral(session)
        session.evaluatingText = text
        session.evaluating = waiting(for: session) {
            await index.workings([FormulaAsk(FormulaText(text, order: .labelsFirst), on: sample, allowsSeveral: allowsSeveral, isExplained: false)])
        } then: { field, session, told in
            guard session.evaluatingText == text else { return }
            session.evaluatingText = nil
            let problem = told?.first?.problem
            let many = problem.flatMap { $0.kind == .value && !$0.options.isEmpty ? $0 : nil }
            guard many != session.many else { return }
            session.many = many
            field.refresh(session)
        }
    }

    /// Whether anything is being worked out for the list: what a row comes to, the names of what the shape holds, the titles of the file and which are near a
    /// word, the name of what is pointed at.
    public var isWorking: Bool {
        guard let session else { return false }
        return session.factsTask != nil || session.freshening != nil || session.titlesTask != nil || session.nearTask != nil || session.evaluatingText != nil || session.aimingCell != nil || session.answering > 0
    }

    /// Words are out with the model.
    public var isAsking: Bool { session?.isAsking ?? false }
}
