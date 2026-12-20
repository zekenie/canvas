import Canvas
import Foundation
import LineRows

/// Words as typed, one line (a name, a summary, a parameter's type, a scope): `code` for code.
struct WordsGrammar: LineGrammar {
    var code = false

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<String> {
        let text = line.string.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return LineReading(row: nil) }
        return LineReading(row: text, spans: code ? ColumnGrammar.placedWords(of: line.string).map { LineSpan($0.range, .code) } : [])
    }

    func print(_ text: String, in context: LineContext) -> LineText { LineText(text) }

    func spoken(_ text: String, in context: LineContext) -> String { text }
}
