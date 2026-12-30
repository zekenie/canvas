// The matcher's last tier: the words typed are the label's, but out of order, run together or with a typo in each
// (`subboard create`, `createfrmae` and `snedback`, of `create-subboard`, `create-frame` and `send-to-back`). It is tried with
// the typo's (`FuzzyMatcher.forgiving`), so only where the tiers above found few, and ranks under it, so it never comes
// before what those find.

extension FuzzyRanking {
    /// Each word of the query is words of the label, in whatever order the query has them: this much for no typo, and
    /// `wordsTypoCost` less for each, never under `wordsLeast`. Under the typo's tier, so it comes after everything above.
    public static let words = 80
    public static let wordsTypoCost = 10
    public static let wordsLeast = 10
    /// How far into a label it looks, in letters: a title's length twice over. What's longer is a line of text, found by how it begins.
    static let wordsReach = 160

    /// How many typos a query word of so many letters may have: none under `typoMinimumQuery`, one from there however long it is.
    /// Two would make words spelled right find others (`shipping` Snapping, `reviewer` Review).
    static func typosAllowed(letters: Int) -> Int { letters < typoMinimumQuery ? 0 : 1 }
}

extension FuzzyMatcher {
    /// What may stand between two words of a query: a space, a hyphen, an underscore, an apostrophe.
    static func partsWords(_ scalar: UInt32) -> Bool { [0x20, 0x2D, 0x5F, 0x27, 0x2019].contains(scalar) }

    /// A letter a word begins with, as one of 64 bits (two letters may share one: it only rules words out).
    static func opening(_ letter: UInt32) -> UInt64 { 1 << UInt64(letter & 63) }

    /// The tiers of the second pass, for what the others didn't match: one typo in the query as it was typed, else its words on
    /// their own.
    static func forgiving(_ q: QueryView, _ L: UnsafeBufferPointer<UInt32>, _ spans: inout [Range<Int>], wantSpans: Bool) -> Int? {
        typo(q, L, &spans, wantSpans: wantSpans) ?? words(q, L, &spans, wantSpans: wantSpans)
    }

    /// Each query word begins at a label word of its own, with that word's first letter, and goes on through it and the words
    /// after it as though nothing stood between them, whole words passed over (`sendback`, `send-to-back`: the word gone on to
    /// begins with its own first letter too) and the last one as far as it was typed, with at most `typosAllowed` letters
    /// changed, added, left out or swapped with the next. The
    /// longest query word takes its label word first, so one that begins another (`s`, `send`) never takes the only one the
    /// other fits.
    static func words(_ q: QueryView, _ L: UnsafeBufferPointer<UInt32>, _ spans: inout [Range<Int>], wantSpans: Bool) -> Int? {
        // Most labels are too short, or have no word that begins as some word of the query does: both are found out in one pass over
        // the label's keys, before any word is looked for.
        guard q.openings != 0, q.characterCount >= FuzzyRanking.typoMinimumQuery, q.letters.count <= L.count + 2 * q.letterWords.count else { return nil }
        var openings: UInt64 = 0
        for key in L where key & wordStart != 0 { openings |= opening(key) }
        guard q.openings & ~openings == 0 else { return nil }
        var search = WordSearch(label: UnsafeBufferPointer(rebasing: L.prefix(FuzzyRanking.wordsReach)), wantSpans: wantSpans)
        var typos = 0
        for (index, word) in q.letterWords.enumerated() {
            guard let cost = search.place(UnsafeBufferPointer(rebasing: q.letters[word]), isLast: index == q.letterWords.count - 1) else { return nil }
            typos += cost
        }
        if wantSpans { spans = search.matched.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) } }
        return max(FuzzyRanking.wordsLeast, FuzzyRanking.words - FuzzyRanking.wordsTypoCost * typos)
    }

    /// The places of a query's words in one label, a word at a time.
    private struct WordSearch {
        let label: UnsafeBufferPointer<UInt32>
        let wantSpans: Bool
        /// Where the query words placed so far begin: no two at one label word.
        private var starts: [Int] = []
        /// The letters matched, as ranges of the label's keys, in no order.
        private(set) var matched: [Range<Int>] = []
        /// How many steps are left: a label of one word over and over has too many ways to pass words over to try them all.
        private var steps = 300

        init(label: UnsafeBufferPointer<UInt32>, wantSpans: Bool) {
            self.label = label
            self.wantSpans = wantSpans
        }

        /// Places a word with as few typos as it can have; nil where it has no place. How many it took.
        mutating func place(_ word: UnsafeBufferPointer<UInt32>, isLast: Bool) -> Int? {
            let opening = FuzzyMatcher.wordStart | word[0]
            for typos in 0...FuzzyRanking.typosAllowed(letters: word.count) {
                for start in label.indices where label[start] == opening && !starts.contains(start) {
                    guard goes(on: word, 1, at: letter(from: start + 1), typos: typos) else { continue }
                    if !isLast { starts.append(start) }
                    take(start..<start + 1)
                    return typos
                }
            }
            return nil
        }

        /// Whether the word from its letter `i` is the label from `p` (a letter, or the end) with at most `typos` more. Letters alike are
        /// taken as they come, as a typo is never better spent on one (one left out of a doubled letter right before a word passed over is
        /// missed for it); where a label word ends, any later one that begins so may follow.
        private mutating func goes(on word: UnsafeBufferPointer<UInt32>, _ i: Int, at p: Int, typos: Int) -> Bool {
            steps -= 1
            guard steps > 0 else { return false }
            // To the first letter that isn't alike, or the end of the label's word (where one starts its key says so, and is no letter).
            var i = i, end = p
            while i < word.count, end < label.count, label[end] == word[i] {
                i += 1
                end += 1
            }
            if i == word.count { return take(p..<end) }
            if end > p { return goes(on: word, i, at: letter(from: end), typos: typos) && take(p..<end) }
            let isEnd = p == label.count
            if !isEnd, label[p] & FuzzyMatcher.wordStart != 0 {
                // Between two words of the label: the next one, or a later one.
                // A plain loop: a range's iterator is most of what a step costs in a debug build.
                let opening = FuzzyMatcher.wordStart | word[i]
                var next = p
                while next < label.count {
                    if label[next] == opening, goes(on: word, i + 1, at: letter(from: next + 1), typos: typos) { return take(next..<next + 1) }
                    next += 1
                }
                if label[p] == opening { return false }
            }
            guard typos > 0 else { return false }
            if !isEnd {
                let after = letter(from: p + 1)
                if after < label.count, i + 1 < word.count, letter(after) == word[i], letter(p) == word[i + 1],
                   goes(on: word, i + 2, at: letter(from: after + 1), typos: typos - 1) { return take(p..<p + 1) && take(after..<after + 1) }  // two swapped
                if goes(on: word, i + 1, at: after, typos: typos - 1) { return take(p..<p + 1) }  // changed
                if goes(on: word, i, at: after, typos: typos - 1) { return take(p..<p + 1) }      // left out of the query
            }
            return goes(on: word, i + 1, at: p, typos: typos - 1)                                       // added in the query
        }

        private func letter(_ p: Int) -> UInt32 { label[p] & FuzzyMatcher.scalarBits }

        /// The first letter from `p` on, whatever stands before it; the label's count at its end.
        private func letter(from p: Int) -> Int {
            var p = p
            while p < label.count, !FuzzyMatcher.isWordScalar(letter(p)) { p += 1 }
            return p
        }

        /// Notes letters matched; true, for a match to end in.
        @discardableResult
        private mutating func take(_ letters: Range<Int>) -> Bool {
            if wantSpans, !letters.isEmpty { matched.append(letters) }
            return true
        }
    }
}
