import Foundation
import Formulas
import LanguageModels
import QueryTranslation

/// What the model is told of the formula to write, as the request lays it out: tagged blocks, each `<tag>`, its text, `</tag>`, a blank
/// line between them, one with nothing to say left out. Nothing but names, kinds, titles and what the sample's values come to goes
/// out: no shape's words.
struct FormulaWordsFacts: Equatable, Sendable {
    /// A value a shape answers to.
    struct Value: Equatable, Sendable {
        /// As a formula says it (`FormulaText.saying(_:afterDot:)`).
        var name: String
        /// What it is (`FormulaKind.words`); nil for any.
        var kind: String?
        /// What it comes to on the sample, as a formula would write it; nil where that isn't known.
        var comes: String?
    }

    /// What leads to other shapes: a row a shape's relationships give it, or what every shape has (`inside`, `incoming`).
    struct Row: Equatable, Sendable {
        var name: String
        /// The types of what it leads to.
        var types: [String]
        /// What those have: their values, once each, and how many more there are; and what the arrows that lead there have.
        var values: [Value]
        var valuesLeftOut = 0
        var arrowValues: [Value] = []
        /// The rows what it leads to has, which a formula reads on down.
        var rows: [String] = []
        /// The query for what it leads to, what that leads to by the same row, and so on: of a row to more of its own type.
        var allTheWay: String?
        /// What it holds on the sample: how many shapes, and their titles when there are few.
        var here: String?
    }

    /// Said after what a formula fills where that may be a list.
    static let takesSeveral = "It takes one value or several: give several as a list, never joined."

    /// The words, as typed.
    var words: String
    /// What the formula fills.
    var fills: String
    /// The formula there was before the words were changed; empty for none.
    var had = ""
    /// The shape it is tried on, or what kind of shape it is for.
    var shape: String
    var today: String
    var values: [Value] = []
    var valuesLeftOut = 0
    var rows: [Row] = []
    var rowsLeftOut = 0
    /// What every shape has that leads to something here, beyond its rows.
    var around: [Row] = []
    /// What the file's types say of themselves: their fields and relationships.
    var types = ""

    /// The user message.
    var message: String {
        [Self.block("words", words), Self.block("fills", fills), Self.block("had", had), Self.block("shape", shape + "\ntoday: " + today),
         Self.block("names", namesText), Self.block("fields", types)].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// The request: the system prompt and the message, asked in `style` (the model, and how).
    func request(system: String, style: AskStyle) -> ModelRequest {
        ModelRequest(system: system, messages: [.user(message)], maxTokens: style.maxTokens, temperature: style.temperature,
                     model: style.model, effort: style.effort, fallbacks: style.fallbacks)
    }

    /// The second try: the request, what the model wrote, and what was wrong with it.
    static func repairing(_ request: ModelRequest, answer: String, formula: String, slip: String) -> ModelRequest {
        var request = request
        request.messages += [.assistant(answer.trimmingCharacters(in: .whitespacesAndNewlines)),
                             .user(block("error", "formula: \(formula)\nslip: \(slip)") ?? "")]
        return request
    }

    /// `Values:`, `Rows:` and, where there is any, `Around it:`, each a line a name, the kinds in parentheses.
    private var namesText: String {
        var lines = ["Values:"] + values.map { "- " + Self.said($0) } + Self.left(valuesLeftOut).map { "- " + $0 }
        if values.isEmpty { lines.append("- none") }
        lines.append("Rows:")
        lines += rows.map(Self.said) + Self.left(rowsLeftOut).map { "- " + $0 }
        if rows.isEmpty { lines.append("- none") }
        if !around.isEmpty { lines += ["Around it:"] + around.map(Self.said) }
        return lines.joined(separator: "\n")
    }

    /// `region (choice of East, West): 'West'`.
    private static func said(_ value: Value) -> String {
        value.name + (value.kind.map { " (\($0))" } ?? "") + (value.comes.map { ": " + $0 } ?? "")
    }

    /// `- orders (Order): total (number), placed (day); on the arrows: discount (number); rows: placed by. Here: 2 shapes: "#1041",
    /// "#1042"`.
    private static func said(_ row: Row) -> String {
        var line = "- " + row.name
        if !row.types.isEmpty { line += " (" + row.types.joined(separator: ", ") + ")" }
        var has = [(row.values.map(said) + left(row.valuesLeftOut)).joined(separator: ", ")].filter { !$0.isEmpty }
        if !row.arrowValues.isEmpty { has.append("on the arrows: " + row.arrowValues.map(said).joined(separator: ", ")) }
        if !row.rows.isEmpty { has.append("rows: " + row.rows.joined(separator: ", ")) }
        if let query = row.allTheWay { has.append("all the way: " + query) }
        if !has.isEmpty { line += ": " + has.joined(separator: "; ") }
        if let here = row.here { line += ". Here: " + here }
        return line
    }

    /// What says how many more there are, when there are.
    private static func left(_ count: Int) -> [String] { count > 0 ? ["and \(count) more"] : [] }

    /// `<tag>`, the text trimmed, `</tag>`; nil for no text.
    private static func block(_ tag: String, _ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : "<\(tag)>\n\(text)\n</\(tag)>"
    }
}
