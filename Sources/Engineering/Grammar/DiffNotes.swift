import Canvas
import CanvasRPC
import Foundation
import FuzzyMatching

// What a script's signs say that its writer likely didn't mean, for `canvas draw` to warn of: each is something a person who types the same
// in a card sees at once, and a script's writer doesn't. A sign with no space after it is part of the name (`+audit(order)`, how a diff is
// written, and how UML writes a public method), and a row taken out or changed that the card hasn't (`- findd`) is put in, marked so. Said
// once, as the line is written: a row the card has already says nothing. Pure.

/// A row as a script wrote it: what it's called, as the rows of a card of its kind are told apart, its mark, and what it says it was.
struct WrittenRow: Equatable {
    var name: String
    var diff: Diff?
    var was: String?

    init(_ name: String, _ diff: Diff? = nil, was: String? = nil) {
        (self.name, self.diff, self.was) = (name, diff, was)
    }

    init(_ name: String, _ row: some Diffed) { self.init(name, row.diff, was: row.was) }

    /// A JSON item's, called `name`, marked as it says.
    init(_ name: String, item: JSONValue) {
        let members = item.objectValue ?? [:]
        self.init(name, members["diff"]?.stringValue.flatMap(Diff.init(rawValue:)), was: members["was"]?.stringValue)
    }
}

extension DiffLines {
    /// What to say of `rows`, and of the lines or names they were written as (`texts`), a sentence each; `had` is what the card's rows
    /// are called, nil for a card the script makes, whose rows may come and go from its first.
    static func notes(_ texts: [String], _ rows: [WrittenRow], had: [String]?) -> [String] {
        let known = Set(had ?? [])
        var notes: [String] = []
        // Named with its sign; one the card has by that name already was said then.
        let named = texts.filter { text in
            let line = text.trimmingCharacters(in: .whitespaces)
            return spaced(line) != nil && !known.contains(String(line.prefix(1) + line.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" }))
        }
        if let first = named.first, let meant = spaced(first) {
            let sign = listed(named.map { $0.trimmingCharacters(in: .whitespaces) })
            notes.append("\(sign) \(named.count == 1 ? "is" : "are") named sign and all (a space after the sign marks the row: \"\(meant)\")")
        }
        guard let had else { return notes }
        for (diff, verb) in [(Diff.removed, "take out"), (.modified, "change")] {
            // One that says what it was is drawn whole, whether or not the card had it.
            let missing = rows.filter { $0.diff == diff && $0.was == nil && !$0.name.isEmpty && !known.contains($0.name) }.map(\.name)
            guard let first = missing.first else { continue }
            let guess = missing.count == 1 ? Suggestions.closest(to: first, among: had, limit: 1).first : nil
            notes.append("there's no \(listed(missing, last: "or")) to \(verb), so \(missing.count == 1 ? "it's" : "they're") put in, marked \(diff.rawValue)"
                + (guess.map { " (did you mean \"\($0)\"?)" } ?? ""))
        }
        return notes
    }

    /// A line that starts with a sign and no space after it, as it's written to mark its row; nil for any other, and where what follows the
    /// sign starts no name (an arrow, SQL's `--`).
    static func spaced(_ line: String) -> String? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard let diff = Diff(signOf: line), case let words = line.dropFirst(), let next = words.first,
              next.isLetter || next == "_" || next == "/" || next == "\"" else { return nil }
        return written(String(words), diff)
    }

    /// `"a", "b" and 2 more`: the first few of `names`, and how many more there are.
    private static func listed(_ names: [String], last: String = "and", most: Int = 3) -> String {
        let shown = names.prefix(most).map { "\"\($0)\"" }, more = names.count - shown.count
        let all = more > 0 ? shown + ["\(more) more"] : shown
        return all.count == 1 ? all[0] : all.dropLast().joined(separator: ", ") + " \(last) " + all[all.count - 1]
    }
}

extension Diff {
    /// The mark the first character of `text` is the sign of, whatever follows it.
    init?(signOf text: String) {
        guard let unit = text.utf16.first, let diff = Diff(sign: unit) else { return nil }
        self = diff
    }
}
