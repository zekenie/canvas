import Canvas
import Formulas
import Foundation
import FuzzyMatching

// What is near a word being typed, for the rows after those that begin with it: by the one matcher every list ranks by (`FuzzyMatcher`), so
// letters left out, swapped or wrong, and a name's words in any order, find it (`totl`, `cost average`). The rows that begin with what is
// typed stay first and as they were, and a name written whole has none after it: what is typed is the name.

extension SuggestionReading {
    /// How many letters are typed before anything that doesn't begin with them is listed: two are in too many names to say one.
    static let nearFrom = 3

    /// Those of `labels` near what is typed and that don't begin with it, the best first, by their places. Of several words each is a word
    /// of the label; letters scattered through a label find it only as one word. None where one of them is what is typed.
    static func near(_ typed: String, among labels: [String]) -> [Int] {
        let letters = plain(typed), plains = labels.map(plain)
        guard letters.count >= nearFrom, !plains.contains(letters) else { return [] }
        let scores: [Int?]
        if typed.trimmed.contains(where: \.isWhitespace) {
            let query = FuzzyMatcher.Query(typed)
            scores = labels.map { FuzzyMatcher.match(query, in: FuzzyMatcher.Label($0), allowSubsequence: false)?.score }
        } else {
            scores = FuzzyMatcher.matches(typed, in: labels).map { $0?.score }
        }
        return labels.indices.filter { scores[$0] != nil && !plains[$0].hasPrefix(letters) }
            .sorted { a, b in (scores[b] ?? 0, a) < (scores[a] ?? 0, b) }
    }

    /// The most of a run's last words that say a name, whole or not, and the names they are near, the best first. Nil where none is (they only
    /// begin one, or say none), and where the last words are a name already.
    static func nearName(in run: String, among labels: [String]) -> (word: String, found: [Int])? {
        guard !endsInName(run, among: labels) else { return nil }
        let words = words(ofRun: run)
        let plains = labels.map(plain)
        for start in words.indices {
            let word = words[start...].joined(), found = near(word, among: labels)
            if !found.isEmpty { return (word, found) }
            let letters = plain(word)
            if !letters.isEmpty, plains.contains(where: { $0.hasPrefix(letters) }) { return nil }
        }
        return nil
    }

    /// Whether the last words of a run are one of the names, written whole.
    static func endsInName(_ run: String, among labels: [String]) -> Bool {
        let words = words(ofRun: run), plains = Set(labels.map(plain))
        return words.indices.contains { plains.contains(plain(words[$0...].joined())) }
    }
}

// MARK: The file's

extension FileTitles {
    /// What is asked of the file, near a word: its titles, or the values said by a title, which leave out what `values(from:)` does.
    enum Wanted: Hashable, Sendable {
        case titles
        case values(besides: Set<ShapeID>, plainOnly: Bool)
    }

    /// What was asked and what was found, the best first.
    struct Near: Sendable {
        var titles: [String] = []
        var values: [Value] = []
    }

    /// Labels as the matcher reads them, back to back, so a letter makes nothing for each.
    struct Labels: Sendable {
        private var keys: [UInt32] = []
        private var starts = [0]

        init(_ labels: [String]) {
            for label in labels {
                _ = FuzzyMatcher.appendKeys(of: label, to: &keys)
                starts.append(keys.count)
            }
        }

        /// The places of those a word is near, the best first.
        func near(_ word: String) -> [Int] {
            var found: [(index: Int, score: Int)] = []
            FuzzyMatcher.Query(word).withView { query in
                keys.withUnsafeBufferPointer { keys in
                    FuzzyMatcher.rank(query, count: starts.count - 1, wantSpans: false, label: { UnsafeBufferPointer(rebasing: keys[starts[$0]..<starts[$0 + 1]]) }) { index, score, _ in
                        found.append((index, score))
                    }
                }
            }
            return found.sorted { ($1.score, $0.index) < ($0.score, $1.index) }.map(\.index)
        }
    }

    /// The best few of the file near a word, off the main actor: it reads every title there is, where what begins with a word is looked up.
    @concurrent func near(_ word: String, _ wanted: Wanted, limit: Int) async -> Near {
        var near = Near()
        switch wanted {
        case .titles:
            for index in titleLabels.near(word) where near.titles.count < limit && !near.titles.contains(allTitles[index]) { near.titles.append(allTitles[index]) }
        case .values(let besides, let plainOnly):
            for index in valueLabels.near(word) {
                let value = allValues[index]
                guard near.values.count < limit else { break }
                if !besides.contains(value.shape), !(plainOnly && isOfType(value.shape)) { near.values.append(value) }
            }
        }
        return near
    }
}

extension InPlaceWriting {
    /// What of the file is near a word: what was found, or nothing while it is first looked for, and the list is made again as that
    /// lands. Asked again because the file was read again (`nearAsked` nil), it is what it was until then, so a row lit stays lit.
    func near(_ word: String, _ wanted: FileTitles.Wanted, of titles: FileTitles, in session: WritingSession) -> FileTitles.Near {
        guard SuggestionReading.plain(word).count >= SuggestionReading.nearFrom else { return FileTitles.Near() }
        let asked = WritingSession.NearAsked(word: word, wanted: wanted)
        let known = session.near.flatMap { $0.asked == asked ? $0.found : nil } ?? FileTitles.Near()
        guard session.nearAsked != asked else { return known }
        session.nearTask?.cancel()
        session.nearAsked = asked
        session.nearTask = waiting(for: session) {
            await titles.near(word, wanted, limit: WritingStyle.listLines)
        } then: { field, session, near in
            session.nearTask = nil
            session.near = (asked, near)
            field.refresh(session)
        }
        return known
    }
}
