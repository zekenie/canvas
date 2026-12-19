import FuzzyMatching
import TestKit

// The matcher every list ranks typed text with: its tiers, the matched characters, and the passes a
// list with many labels makes. Mentions' `@` picker, slash commands and a code editor's completions
// are built on it (MentionsTests, SlashCommandsTests and DetailPanelTests hold each whole).

@MainActor let fuzzyMatcherTests = Suite("Fuzzy matcher", [

    test("the matcher's tiers, with the characters matched, case and diacritics ignored") {
        expectEqual(FuzzyMatcher.match("grocery list", in: "Grocery List"), FuzzyMatch(score: FuzzyRanking.exact, matched: [0..<12]))
        expectEqual(FuzzyMatcher.match("groc", in: "Grocery List"), FuzzyMatch(score: FuzzyRanking.prefix, matched: [0..<4]))
        expectEqual(FuzzyMatcher.match("gro li", in: "Grocery List"), FuzzyMatch(score: FuzzyRanking.wordPrefixes, matched: [0..<3, 8..<10]))
        expectEqual(FuzzyMatcher.match("cery", in: "Grocery List"), FuzzyMatch(score: FuzzyRanking.substring, matched: [3..<7]))
        let subsequence = try require(FuzzyMatcher.match("grcy", in: "Grocery List"))
        expect(subsequence.score > FuzzyRanking.typo && subsequence.score <= FuzzyRanking.subsequence)
        expectEqual(FuzzyMatcher.match("gorcery", in: "Grocery List"), FuzzyMatch(score: FuzzyRanking.typo, matched: [0..<7]))
        expectEqual(FuzzyMatcher.match("CAFÉ", in: "cafe")?.score, FuzzyRanking.exact)
        expectEqual(FuzzyMatcher.match("zebra", in: "Grocery List"), nil)
        expectEqual(FuzzyMatcher.match(" ", in: "Grocery List"), nil)
    },

    test("a list's matches: each label's best tier, the typo's only when the others found fewer than 8") {
        let found = FuzzyMatcher.matches("app", in: ["apple", "pineapple", "banana", "Apricot pie"])
        expectEqual(found.prefix(3).map { $0?.score }, [FuzzyRanking.prefix, FuzzyRanking.substring, nil])
        expectEqual(found[0]?.matched, [0..<3])
        let subsequence = try require(found[3])
        expect(subsequence.score > FuzzyRanking.typo && subsequence.score <= FuzzyRanking.subsequence, "\(subsequence.score)")
        expectEqual(FuzzyMatcher.matches("", in: ["apple", "fig"]).map { $0 == nil }, [true, true], "an empty query matches nothing")
        // "mnago" is "mango" with two letters swapped: a typo, found while few others match.
        expectEqual(FuzzyMatcher.matches("mnago", in: ["mango", "melon"]).map { $0?.score }, [FuzzyRanking.typo, nil])
        let many = Array(repeating: "mn a g o", count: 8) + ["mango"]
        let crowded = FuzzyMatcher.matches("mnago", in: many)
        expectEqual(crowded.prefix(8).compactMap { $0 }.count, 8, "subsequences")
        expectEqual(crowded[8]?.score, nil, "eight found above it: the typo's tier isn't tried")
    },

    test("rank: the tiers over every label a list gives, then the typo's over those left, for a query of four or more") {
        let labels = ["mango", "melon", "mnago pie", "mango", "kiwi"]
        var keys: [UInt32] = [], starts = [0]
        for label in labels {
            _ = FuzzyMatcher.appendKeys(of: label, to: &keys)
            starts.append(keys.count)
        }
        @MainActor func ranked(_ query: String, passingOver skipped: Set<Int> = []) -> [(index: Int, score: Int)] {
            var found: [(index: Int, score: Int)] = []
            FuzzyMatcher.Query(query).withView { q in
                keys.withUnsafeBufferPointer { keys in
                    FuzzyMatcher.rank(q, count: labels.count, wantSpans: false, label: { i in
                        skipped.contains(i) ? nil : UnsafeBufferPointer(rebasing: keys[starts[i]..<starts[i + 1]])
                    }) { index, score, spans in
                        expect(spans.isEmpty, "no spans unless asked")
                        found.append((index, score))
                    }
                }
            }
            return found
        }
        let mnago = ranked("mnago")
        expectEqual(mnago.map(\.index), [2, 0, 3], "the prefix in the first pass, then the typos in the second")
        expectEqual(mnago.map(\.score), [FuzzyRanking.prefix, FuzzyRanking.typo, FuzzyRanking.typo])
        expectEqual(ranked("mnago", passingOver: [0, 2]).map(\.index), [3], "a label the list leaves out is never matched")
        expectEqual(ranked("mna").map(\.index), [2], "under four characters, no typo's pass (mango would be one)")
    },
    test("short for a label is letters left out of its words, or the first of each, from a word's start and skipping none; not letters scattered through it") {
        for (query, label) in [("grcy", "Grocery List"), ("gl", "Grocery List"), ("glst", "Grocery List"), ("lst", "Grocery List"), ("pp", "The pricing page"),
                               ("GRCY", "grocery"), ("cafe", "Café"), ("rs", "RefundsService"), ("grocery", "Grocery List")] {
            expect(FuzzyMatcher.isAbbreviation(query, of: label), "\(query) of \(label)")
        }
        for (query, label) in [("scent", "Spring concert, our notes"), ("rcy", "Grocery List"), ("tp", "The new page of it"),
                               ("legal", "Let everyone know the gala is at lunch"), ("gro li", "Grocery List"), ("", "Grocery List"), ("grcyz", "Grocery"), ("a", "")] {
            expect(!FuzzyMatcher.isAbbreviation(query, of: label), "\(query) of \(label)")
        }
    },
])

/// How many typos the last tier forgave of a score it gave; nil for a score another tier gave.
private func typos(_ match: FuzzyMatch?) -> Int? {
    guard let match, match.score <= FuzzyRanking.words else { return nil }
    return (FuzzyRanking.words - match.score) / FuzzyRanking.wordsTypoCost
}

/// The fewest typos with which `word` is some of the label's words run together, in their order, the last as far as it goes: every run of
/// neighbors, every part of the word it could be, and every run after it past a word left out, each measured whole. The rule as it's
/// stated, with nothing of how the matcher looks for it: each run begins with its own first letter. Nil for more than `most`.
private func naiveTypos(_ word: [Character], in label: [[Character]], most: Int, skipping: Bool = true) -> Int? {
    /// The edits between two words: a letter changed, added, left out, or swapped with the next.
    func distance(_ a: [Character], _ b: [Character]) -> Int {
        var table = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { table[i][0] = i }
        for j in 0...b.count { table[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                table[i][j] = min(table[i - 1][j] + 1, table[i][j - 1] + 1, table[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { table[i][j] = min(table[i][j], table[i - 2][j - 2] + 1) }
            }
        }
        return table[a.count][b.count]
    }
    /// The fewest for the word from its letter `i` on, its next run beginning at the label's word `first`.
    func fewest(from i: Int, at first: Int) -> Int? {
        guard word[i] == label[first][0] else { return nil }
        var best: Int?, run: [Character] = []
        for last in first..<label.count {
            for length in 1...label[last].count {
                best = min(best ?? .max, distance(Array(word[i...]), run + label[last].prefix(length)))
            }
            run += label[last]
            for next in label.indices where skipping && next > last + 1 {
                for split in word.indices where split > i {
                    guard let rest = fewest(from: split, at: next) else { continue }
                    best = min(best ?? .max, distance(Array(word[i..<split]), run) + rest)
                }
            }
        }
        return best
    }
    return label.indices.compactMap { fewest(from: 0, at: $0) }.min().flatMap { $0 <= most ? $0 : nil }
}

@MainActor let fuzzyWordsTests = Suite("Fuzzy matcher: words", [

    test("words in another order, run together, with words passed over, and a typo in each: found, under the typo's tier, fewest typos first") {
        let order = try require(FuzzyMatcher.match("subboard create", in: "create-subboard"))
        expectEqual(order, FuzzyMatch(score: FuzzyRanking.words, matched: [0..<6, 7..<15]), "the hyphen between them isn't matched")
        expectEqual(FuzzyMatcher.match("createfrmae", in: "create-frame"), FuzzyMatch(score: FuzzyRanking.words - 10, matched: [0..<6, 7..<12]),
                    "a typo in words run together")
        expectEqual(FuzzyMatcher.match("snedback", in: "send-to-back"), FuzzyMatch(score: FuzzyRanking.words - 10, matched: [0..<4, 8..<12]),
                    "with a word passed over")
        expectEqual(typos(FuzzyMatcher.match("movteo", in: "move-to")), 1, "two letters swapped across the hyphen")
        expectEqual(typos(FuzzyMatcher.match("lits grocrey", in: "Grocery List")), 2, "a typo in each word, and their order")
        expectEqual(typos(FuzzyMatcher.match("list-grocery", in: "Grocery List")), 0, "a hyphen typed parts two words")
        expectEqual(typos(FuzzyMatcher.match("id_customer", in: "customer_id")), 0, "and so does an underscore")
        expectEqual(typos(FuzzyMatcher.match("café le", in: "Le Cafe")), 0, "folded as every tier is")
        for written in ["create()", "create(order)", "{create}", "subboard/create"] {
            expectEqual(FuzzyMatcher.match(written, in: "create-subboard"), nil, "what is written out is no words: \(written)")
        }
        expect(FuzzyRanking.words < FuzzyRanking.typo && FuzzyRanking.typo < FuzzyRanking.subsequence)
    },

    test("what it doesn't forgive: a word under four letters, a second typo, a first letter, a word that isn't there, one label word for two, and a query under four characters") {
        expectEqual(FuzzyMatcher.match("bcak send", in: "send-to-back").map(\.score), FuzzyRanking.words - 10)
        for (query, label, why) in [("tp send", "send-to-back", "two letters have no typo"),
                                    ("kcab send", "send-to-back", "a first letter that isn't the word's"),
                                    ("bkca send", "send-to-back", "two typos in four letters"),
                                    ("back send now", "send-to-back", "a word that isn't there"),
                                    ("send sned", "send-to-back", "one word for two"),
                                    ("ck nd", "send-to-back", "the ends of words"),
                                    ("b s", "send back", "two characters")] {
            expectEqual(FuzzyMatcher.match(query, in: label), nil, why)
        }
        // One however long the word is: two made words spelled right find others.
        for (query, label) in [("connected", "connect"), ("reviewer", "Review"), ("engineer", "Engine"), ("customer", "Custom Fee"), ("shipping", "Snapping"),
                               ("meetings", "Key Meanings"), ("planning", "Placing Tests")] {
            expectEqual(FuzzyMatcher.match(FuzzyMatcher.Query(query), in: FuzzyMatcher.Label(label), allowSubsequence: false), nil, "\(query) is not \(label)")
        }
        expect(FuzzyMatcher.match("s send", in: "send spam") != nil, "the longer word takes its place first, whichever is typed first")
        expect(FuzzyMatcher.match("send s", in: "spam send") != nil)
    },

    test("a container's name may be found so, but never by scattered letters") {
        let label = FuzzyMatcher.Label("Sprint Two")
        expectEqual(FuzzyMatcher.match(FuzzyMatcher.Query("two sprint"), in: label, allowSubsequence: false)?.score, FuzzyRanking.words)
        expectEqual(FuzzyMatcher.match(FuzzyMatcher.Query("srtw"), in: label, allowSubsequence: false), nil)
    },

    test("a list tries it in the second pass alone: only with fewer than eight found, and after every label they found") {
        let found = FuzzyMatcher.matches("back send", in: ["send-to-back", "back sender", "lock"])
        expectEqual(found.map { $0?.score }, [FuzzyRanking.words, FuzzyRanking.prefix, nil])
        let crowded = FuzzyMatcher.matches("back send", in: Array(repeating: "back sender", count: 8) + ["send-to-back"])
        expectEqual(crowded[8], nil)
    },

    test("against every way of the rule, on random words") {
        var random = SplitMix(seed: 7)
        let letters = Array("abc")
        func word(_ lengths: ClosedRange<Int>) -> [Character] {
            (0..<Int.random(in: lengths, using: &random)).map { _ in letters.randomElement(using: &random)! }
        }
        var forgiven = 0, refused = 0, missed = 0
        for _ in 0..<4000 {
            let label = (0..<Int.random(in: 1...3, using: &random)).map { _ in word(1...5) }
            // Half of them words of the label run together with a few letters wrong, since random ones are seldom near.
            var typed = word(4...10)
            let near = label.filter { _ in Int.random(in: 0..<4, using: &random) > 0 }.flatMap { $0 }
            if near.count >= 4, Bool.random(using: &random) {
                typed = near
                for _ in 0..<Int.random(in: 0...3, using: &random) {
                    let at = Int.random(in: 1..<typed.count, using: &random), letter = letters.randomElement(using: &random)!
                    switch Int.random(in: 0..<4, using: &random) {
                    case 0: typed[at] = letter
                    case 1: typed.insert(letter, at: at)
                    case 2 where typed.count > 4: typed.remove(at: at)
                    default: if at + 1 < typed.count { typed.swapAt(at, at + 1) }
                    }
                }
            }
            let said = label.map { String($0) }.joined(separator: "-"), query = String(typed)
            let match = FuzzyMatcher.match(FuzzyMatcher.Query(query), in: FuzzyMatcher.Label(said), allowSubsequence: false)
            // What a tier above found isn't this one's.
            if let match, match.score > FuzzyRanking.words { continue }
            let rule = naiveTypos(typed, in: label, most: 1)
            if typos(match) != rule {
                // The one thing it misses: a letter left out of a doubled one, right before a word passed over.
                let unskipped = naiveTypos(typed, in: label, most: 1, skipping: false)
                expect(rule.map { $0 < typos(match) ?? .max } == true && typos(match) ?? .max <= unskipped ?? .max, "\(query) in \(said)")
                missed += 1
            }
            if match == nil { refused += 1 } else { forgiven += 1 }
        }
        expect(forgiven > 200 && refused > 200 && missed < 10, "\(forgiven) forgiven, \(refused) refused, \(missed) missed")
    },

    test("a label of one word over and over, and a long one, are given up on rather than tried every way") {
        let many = Array(repeating: "a", count: 60).joined(separator: " "), long = String(repeating: "ab ", count: 400)
        let spent = threadCPUTime {
            for _ in 0..<200 {
                _ = FuzzyMatcher.match("aaaaaaaaaab", in: many)
                _ = FuzzyMatcher.match("abababababx abababx", in: long)
            }
        }
        expect(spent < .milliseconds(900), "\(spent)")
    },
])
