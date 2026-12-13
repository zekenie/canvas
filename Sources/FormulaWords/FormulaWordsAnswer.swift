import Foundation
import LanguageModels

/// What the model's answer to some words is: the formula, a line that says no formula is what they ask for, or nothing to use.
enum FormulaWordsAnswer: Equatable {
    /// The formula's text, as a person types it: no `=` before it.
    case formula(String)
    /// `CANNOT`, and why (empty when it doesn't say).
    case cannot(String)
    /// It declined to answer.
    case declined
    /// Cut off, stopped early or empty.
    case unusable

    /// The word that says no formula is meant.
    static let cannotWord = "CANNOT"

    /// Reads an answer: its text unwrapped (fence lines, lone tag lines, a `<formula>` block), and of its lines the last, since a
    /// model that reasons first writes the formula last. A first or last line that begins `CANNOT` is that, with what follows it.
    /// Of the formula, one pair of backticks around it and a `=` before it are taken off.
    static func parse(_ response: ModelResponse) -> FormulaWordsAnswer {
        switch response.stopReason {
        case .endTurn: break
        case .refusal: return .declined
        default: return .unusable
        }
        let text = ModelAnswer.unwrapped(response.text, tag: "formula")
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first, let last = lines.last else { return .unusable }
        if let why = cannot(first) ?? cannot(last) { return .cannot(why) }
        let formula = unmarked(last)
        return formula.isEmpty ? .unusable : .formula(formula)
    }

    /// What follows a first word `CANNOT` (any case, a colon or a dash after it), or nil when the line begins with another.
    private static func cannot(_ line: String) -> String? {
        let start = line.drop { $0 == "*" || $0 == "_" }
        let word = start.prefix { $0.isLetter }
        guard word.uppercased() == cannotWord else { return nil }
        let after: Set<Character> = ["*", "_", ":", "-", "–", "—", "."]
        return start.dropFirst(word.count).drop { after.contains($0) || $0.isWhitespace }.trimmingCharacters(in: .whitespaces)
    }

    /// A line of one pair of backticks around it, and a `=` before it, taken off.
    private static func unmarked(_ line: String) -> String {
        var line = line
        if line.count > 2, line.hasPrefix("`"), line.hasSuffix("`"), !line.hasPrefix("``") {
            line = String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if line.hasPrefix("=") { line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return line
    }
}
