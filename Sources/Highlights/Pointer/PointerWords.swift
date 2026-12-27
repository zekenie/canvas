import AppKit
import CoreGraphics

/// A line of text drawn by its middle.
@MainActor
struct TextLine {
    private let text: NSAttributedString
    let width: CGFloat
    private let height: CGFloat

    /// Cut with an ellipsis where it is wider than `most`.
    init(_ string: String, _ font: NSFont, _ color: NSColor, most: CGFloat = .greatestFiniteMagnitude) {
        func set(_ string: String) -> NSAttributedString { NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color]) }
        var text = set(string)
        if text.size().width > most {
            let letters = Array(string)
            var fits = 0, over = letters.count
            while over - fits > 1 {
                let middle = (fits + over) / 2
                if set(String(letters[..<middle]) + "…").size().width <= most { fits = middle } else { over = middle }
            }
            text = set(String(letters[..<fits]) + "…")
        }
        self.text = text
        (width, height) = (text.size().width, text.size().height)
    }

    /// In a context whose y goes down.
    func draw(at x: CGFloat, middle y: CGFloat) { text.draw(at: CGPoint(x: x, y: y - height / 2)) }
}

/// The few words beside the pointer, set one way.
@MainActor
struct PointerWords {
    let lines: [TextLine]
    let size: CGSize

    private init(_ lines: [TextLine]) {
        self.lines = lines
        size = CGSize(width: ceil(lines.map(\.width).max() ?? 0) + PointerStyle.padding * 2,
                      height: PointerStyle.cap * 2 + PointerStyle.leading * CGFloat(lines.count - 1))
    }

    /// The ways to set them, the best first: on as few lines as they fit in, none longer than the words beside any highlight; and unless they
    /// are short on one line more, as even as they go, which is narrower and may have room where that has none.
    static func ways(_ words: String) -> [PointerWords] {
        let font = PointerStyle.wordsFont, most = HighlightsStyle.mostWordsWidth - PointerStyle.padding * 2
        func width(_ string: String) -> CGFloat { NSAttributedString(string: string, attributes: [.font: font]).size().width }
        // A word longer than a line is cut where it fills one.
        let words = words.split(whereSeparator: \.isWhitespace).flatMap { word -> [String] in
            guard width(String(word)) > most else { return [String(word)] }
            return word.reduce(into: [""]) { parts, letter in
                if width(parts[parts.count - 1] + String(letter)) > most { parts.append("") }
                parts[parts.count - 1].append(letter)
            }
        }
        guard !words.isEmpty else { return [] }
        let widths = words.map(width), space = width("a b") - width("ab")
        /// The words, as many on each line as fit in `room`.
        func set(in room: CGFloat) -> [[String]] {
            var lines: [[String]] = [], filled: CGFloat = 0
            for (word, wide) in zip(words, widths) {
                if lines.isEmpty || filled + space + wide > room {
                    lines.append([word])
                    filled = wide
                } else {
                    lines[lines.count - 1].append(word)
                    filled += space + wide
                }
            }
            return lines
        }
        /// On `count` lines, as narrow as that goes.
        func set(on count: Int) -> [[String]] {
            var narrow = widths.max() ?? 0, wide = widths.reduce(0) { $0 + space + $1 }
            if set(in: narrow).count <= count { return set(in: narrow) }
            while wide - narrow > 0.5 {
                let middle = (narrow + wide) / 2
                if set(in: middle).count <= count { wide = middle } else { narrow = middle }
            }
            return set(in: wide)
        }
        func made(_ lines: [[String]]) -> PointerWords { PointerWords(lines.map { TextLine($0.joined(separator: " "), font, .white, most: most) }) }
        var least = set(in: most)
        if least.count > HighlightsStyle.mostWordLines {
            least = Array(least[..<(HighlightsStyle.mostWordLines - 1)]) + [least[(HighlightsStyle.mostWordLines - 1)...].flatMap { $0 }]
            return [made(least)]
        }
        let first = made(set(on: least.count)), more = set(on: least.count + 1)
        guard first.size.width - PointerStyle.padding * 2 > PointerStyle.short, more.count == least.count + 1, more.count <= HighlightsStyle.mostWordLines else { return [first] }
        return [first, made(more)]
    }

    /// Where their pill is from the pointer's tip, whose body lies `out` of it.
    func box(_ out: CGPoint) -> CGRect {
        let from = PointerStyle.wordsFrom, cap = PointerStyle.cap
        return CGRect(x: out.x > 0 ? from.width : -from.width - size.width, y: out.y > 0 ? from.height - cap : -from.height + cap - size.height,
                      width: size.width, height: size.height)
    }
}
