import Foundation

// What a restatement leaves out of the words it replaces: `text:` on a shape that has words says all of them, so what the new
// text doesn't carry is gone, and the run says so, on the shape's row (`DrawChange.dropped`), for the one that wrote it to see.
// By the clause, since a clause is what a rewrite loses; and only one the new text has little of, since most rewrites reword,
// and a row that speaks of every one of them is read past.

public enum TextDropped {
    /// How many of them a row says, and how many characters of each.
    public static let most = 3
    public static let width = 60

    /// The clauses of `old` that `new` has no sign of, in order, neighbors in a sentence as one, each cut to `width`, and, past
    /// `most`, one more saying how many more. A sentence is a line, or a part of one that ends in `.`,
    /// `!` or `?` before a space, and a clause a part of one that ends in `,` or `;`.
    public static func dropped(from old: String, to new: String) -> [String] {
        guard old != new else { return [] }
        let now = Words(of: new)
        var gone: [String] = []
        for sentence in parts(of: old, endingIn: ".!?") {
            var run: [String] = []
            for clause in parts(of: sentence, endingIn: ",;") + [""] {
                if !clause.isEmpty, now.lack(clause) { run.append(clause); continue }
                if !run.isEmpty { gone.append(run.joined(separator: " ").trimmingCharacters(in: [",", ";"])) }
                run = []
            }
        }
        let shown = gone.prefix(most).map { $0.count > width ? String($0.prefix(width - 1)) + "…" : $0 }
        return shown + (gone.count > most ? ["and \(gone.count - most) more"] : [])
    }

    /// The parts of a text that end at a line's end, or at one of `ends` before a space, their spaces as one.
    private static func parts(of text: String, endingIn ends: String) -> [String] {
        var found: [String] = [], current = ""
        func end() {
            let said = current.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !said.isEmpty { found.append(said) }
            current = ""
        }
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            if character.isNewline { end(); continue }
            current.append(character)
            if ends.contains(character), index + 1 < characters.count, characters[index + 1].isWhitespace { end() }
        }
        end()
        return found
    }

    /// The words of a text, for whether another's clause is still in it.
    private struct Words {
        /// Each word by how it starts.
        private let all: [Substring: [String]]

        init(of text: String) { all = Dictionary(grouping: Set(Self.words(of: text))) { $0.prefix(Self.start) } }

        /// Whether at most half of the clause is here, a word weighing the square of its length: the long ones say what it is
        /// about, and "the" and "its" are in every text.
        func lack(_ clause: String) -> Bool {
            let own = Self.words(of: clause)
            func weight(_ words: [String]) -> Int { words.reduce(0) { $0 + $1.count * $1.count } }
            return !own.isEmpty && weight(own.filter(has)) * 2 <= weight(own)
        }

        /// Whether the word is here, or one that starts as it does for two thirds of the longer: "refunds" for "refunded".
        private func has(_ word: String) -> Bool {
            (all[word.prefix(Self.start)] ?? []).contains { other in
                word == other || zip(word, other).prefix { $0 == $1 }.count * 3 >= max(word.count, other.count) * 2
            }
        }

        /// The fewest letters two words share for one to stand for the other.
        private static let start = 3

        /// A name in code is a word (`driver_id`).
        private static func words(of text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "_" }.map(String.init)
        }
    }
}
