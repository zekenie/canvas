import Foundation

/// Words of a page's line set strong or slanted, their marks with them: `**must**`, `*may*`, `__must__`, `_may_`.
public struct PageEmphasis: Equatable, Sendable {
    /// Marks and all, UTF-16.
    public let range: Range<Int>
    /// How long the mark at each end is.
    public let marks: Int
    public let isStrong: Bool
    public let isSlanted: Bool

    /// Those of a line, outer before inner. A mark in `except` (code, a link, a pull) is only a character.
    public static func all(in line: String, except: [Range<Int>]) -> [PageEmphasis] {
        guard line.utf8.contains(where: { $0 == UInt8(ascii: "*") || $0 == UInt8(ascii: "_") }) else { return [] }
        let words = NSMutableString(string: line)
        // One character for each, so every place stays where it is, and one that ends no word.
        for range in except { words.replaceCharacters(in: NSRange(range), with: String(repeating: "\u{E000}", count: range.count)) }
        let whole = NSRange(location: 0, length: words.length)
        return kinds.flatMap { kind in
            kind.pattern.matches(in: words as String, range: whole).map {
                PageEmphasis(range: Range($0.range)!, marks: kind.marks, isStrong: kind.marks > 1, isSlanted: kind.marks != 2)
            }
        }
    }

    /// A mark opens before a word and closes after one; `_` only where no letter is on its other side, as in `a_name_like_this` it's a letter.
    private static let kinds: [(marks: Int, pattern: NSRegularExpression)] = [
        (3, #"(?<![\\*])\*{3}(?=[^\s*]).*?(?<=[^\s*\\])\*{3}(?!\*)"#),
        (2, #"(?<![\\*])\*\*(?=[^\s*]).*?(?<=[^\s\\])\*\*(?!\*)"#),
        (2, #"(?<![\\\w])__(?=[^\s_]).*?(?<=[^\s\\])__(?!\w)"#),
        (1, #"(?<![\\*\w])\*(?=[^\s*])[^*]*?(?<=[^\s\\])\*(?![*\w])"#),
        (1, #"(?<![\\\w])_(?=[^\s_])[^_]*?(?<=[^\s\\])_(?!\w)"#),
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }
}
