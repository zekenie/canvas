import Adornments
import AppKit
import Canvas
import Formulas
import Titles

// What a shape that is not a note says of its values, as words in a line: a frame's tab after its title, the foot of a subboard's card, an
// arrow's pill. One value is its name, quiet, then a faint `=` where it is worked out, then the value in the ink of the line; what stands
// under it, where the shape says something of its own over a formula, is struck out beside it. Each is a part of its shape whose id is the
// `FormulaCell`, which is how it is lit, pointed at and written over.

/// What stands for the values a line has no room for: a press on it opens the panel's values.
struct MoreValues: Hashable, Sendable {
    let shape: ShapeID
}

@MainActor
enum ElsewhereWords {
    /// The room in a line: between a name and what follows it, an `=` and its value, and one value and the next.
    struct Gaps {
        let name: CGFloat
        let mark: CGFloat
        let values: CGFloat

        /// A tab's and a pill's, in 11-point type.
        static let label = Gaps(name: 5, mark: 3, values: 10)
        /// A card's foot's, in 13.
        static let foot = Gaps(name: 6, mark: 5, values: 14)
    }

    /// The room between a value and what is struck out beside it.
    private static let struckGap: CGFloat = 8

    /// What a value says after its name: the words, what they are inked in, and whether a faint `=` is before them. Nil for an answer that has
    /// yet to come, which says nothing.
    private struct Said {
        let text: String
        var ink = AdornmentPart.Ink.value
        var isWorked = false

        init?(_ value: SaidValue) {
            switch value.words {
            case .typed(let text): self.text = text
            case .box(let on): text = Self.word(for: on)
            case .nothing: (text, ink) = ("–", .name)
            // A formula left half written; a value with no name yet is only what was typed.
            case .draft(let text): (self.text, ink, isWorked) = (text, value.key.isEmpty ? .value : .name, !value.key.isEmpty)
            case .worked(.value(let text)): (self.text, isWorked) = (text, true)
            case .worked(.box(let on)): (text, isWorked) = (Self.word(for: on), true)
            case .worked(.nothing(let text)): (self.text, ink, isWorked) = (text, .name, true)
            case .worked(.trouble(let short, _, let waits)): (text, ink) = (short, waits ? .name : .wrong)
            case .worked(.coming): return nil
            }
        }

        private static func word(for on: Bool) -> String { on ? "yes" : "no" }
    }

    /// One value as a part of its shape's line, with `gap` before it.
    private static func part(of value: SaidValue, on shape: ShapeID, gap: CGFloat, gaps: Gaps) -> AdornmentPart {
        func word(_ text: String, _ ink: AdornmentPart.Ink, _ gap: CGFloat = 0, id: FormulaCell.Content? = nil) -> AdornmentPart.Word {
            AdornmentPart.Word(cut(text), ink: ink, gap: gap, id: id.map { AdornmentPartID(FormulaCell(shape, value.key, $0)) })
        }
        // A name a type gives is changed at the type: only a shape's own is a place of its own.
        var words = [word(name(of: value), value.key.isEmpty ? .missing : .name, id: value.isOwn ? .name : nil)]
        if let said = Said(value) {
            if said.isWorked { words.append(word("=", .mark, gaps.name)) }
            words.append(word(said.text, said.ink, said.isWorked ? gaps.mark : gaps.name))
        }
        if let covered = value.covered { words.append(word(covered, .struck, struckGap, id: .covered)) }
        return AdornmentPart(AdornmentPartID(FormulaCell(shape, value.key)), words: words, gap: gap, spoken: spoken(of: value))
    }

    private static func name(of value: SaidValue) -> String { value.key.isEmpty ? FieldWords.valueName : value.name }

    /// `points, 24, worked out`: what VoiceOver says of a value, all of it where the line cuts it.
    static func spoken(of value: SaidValue) -> String {
        var said = [name(of: value)]
        switch value.words {
        case .worked(.trouble(_, let message, _)): said.append(message)
        case .draft(let text) where !value.key.isEmpty: said += [FieldWords.draft, text]
        default:
            if let words = Said(value) { said += words.isWorked ? [words.text, FieldWords.workedOut] : [words.text] }
        }
        if let covered = value.covered { said.append("typed over \(covered)") }
        return said.joined(separator: ", ")
    }

    /// What a pill says of a value after its type's name: `4`, `= 24`.
    static func short(_ value: SaidValue) -> String {
        guard let said = Said(value) else { return "" }
        return cut(said.isWorked ? "= " + said.text : said.text)
    }

    /// The value alone as a part, as a pill says it after its type's name.
    static func part(saying value: SaidValue, on shape: ShapeID, gap: CGFloat) -> AdornmentPart {
        AdornmentPart(AdornmentPartID(FormulaCell(shape, value.key)), words: [AdornmentPart.Word(short(value), ink: .value)], gap: gap, spoken: spoken(of: value))
    }

    /// The values a shape says in a line, as its parts: what is worked out first, then what is typed. Nil for none. `first`: the first of them
    /// alone, the others counted. `showsColor`: the dot of the color its own formula gives it comes first (a tab's), by itself where it says
    /// no value (but for a line of `first`, an arrow's, which is there for its value).
    static func line(of record: AnyShapeRecord, in book: FieldBook, gaps: Gaps, beginsLine: Bool, first: Bool = false, showsColor: Bool = false) -> AdornmentValues? {
        let said = SaidValue.inALine(book.said(of: record))
        let dot = showsColor ? book.editor.flatMap { ColorDots.given(to: record.id, in: $0) }.flatMap { $0.source == .own ? $0 : nil } : nil
        guard !said.isEmpty || (dot != nil && !first) else { return nil }
        var parts = (first ? said.prefix(1) : said[...]).enumerated().map { index, value in
            part(of: value, on: record.id, gap: beginsLine && index == 0 && dot == nil ? 0 : gaps.values, gaps: gaps)
        }
        let counted = parts.count
        if let dot { parts.insert(ColorDots.part(of: record.id, spoken: ColorDots.spoken(dot), gap: beginsLine ? 0 : gaps.values), at: 0) }
        return AdornmentValues(parts, more: AdornmentPartID(MoreValues(shape: record.id)), unseen: said.count - counted)
    }

    /// A value, and the name of one, is cut where a line gives it no more than a row's pill does.
    private static func cut(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > TypesStyle.pillValueLimit ? String(line.prefix(TypesStyle.pillValueLimit - 1)) + "…" : line
    }
}
