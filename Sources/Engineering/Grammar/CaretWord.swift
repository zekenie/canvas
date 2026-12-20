import Foundation

// Where a caret is in a line's words: what every grammar's `offers(at:in:reading:context:)` starts from.

extension ColumnGrammar {
    /// Where `caret` is among `line`'s words (`placedWords`, whatever the line's grammar): the words, the index of the one the caret
    /// is in or at the end of (nil between words), how many words come before it, the range a pick replaces (empty at the caret
    /// between words) and what is typed of it, the word up to the caret.
    static func caretWord(in line: String, at caret: Int)
        -> (words: [(text: String, range: NSRange)], at: Int?, index: Int, range: NSRange, typed: String) {
        let words = placedWords(of: line)
        let at = words.firstIndex { caret >= $0.range.location && caret <= NSMaxRange($0.range) }
        let index = at ?? words.filter { NSMaxRange($0.range) < caret }.count
        let range = at.map { words[$0].range } ?? NSRange(location: caret, length: 0)
        let typed = at.map { String(words[$0].text.utf16.prefix(caret - words[$0].range.location)) ?? "" } ?? ""
        return (words, at, index, range, typed)
    }
}
