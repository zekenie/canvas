import Foundation

// What a restatement leaves out of the words it replaces: `text:` on a shape that has words says all of them, so a sentence the
// new text doesn't carry is gone, and the run says which, on the shape's row (`DrawChange.dropped`), for the one that wrote it
// to see it. Sentences and lines, not words: a clause is what a rewrite loses.

public enum TextDropped {
    /// The most sentences a row names, and how many characters of each.
    public static let most = 3
    public static let width = 60

    /// The sentences of `old`, in order, that `new` has no sign of, each cut to `width`, and, past `most`, one more saying how many
    /// more. A sentence is a line, or a part of one that ends in `.`, `!` or `?` before a space; it's in the new text when its words
    /// are there as they were, or all of them are (reordered, rewrapped, another case).
    public static func dropped(from old: String, to new: String) -> [String] {
        guard old != new else { return [] }
        let now = words(of: new), kept = " " + now.joined(separator: " ") + " ", all = Set(now)
        var gone: [String] = []
        for sentence in sentences(of: old) {
            let own = words(of: sentence)
            guard !own.isEmpty, !kept.contains(" " + own.joined(separator: " ") + " "), !own.allSatisfy(all.contains) else { continue }
            gone.append(sentence)
        }
        let shown = gone.prefix(most).map { sentence -> String in
            sentence.count > width ? String(sentence.prefix(width - 1)) + "…" : sentence
        }
        return shown + (gone.count > most ? ["and \(gone.count - most) more"] : [])
    }

    private static func sentences(of text: String) -> [String] {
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
            if ".!?".contains(character), index + 1 < characters.count, characters[index + 1].isWhitespace { end() }
        }
        end()
        return found
    }

    private static func words(of text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
