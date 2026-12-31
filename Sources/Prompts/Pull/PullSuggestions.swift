import Canvas
import Foundation
import Formulas
import Selection
import Types

/// What the words after a `=` may mean without asking anything: the board's types, their yes-or-no fields, and how many.
struct PullSuggestion: Equatable {
    let label: String
    let formula: String

    private static let minor: Set<String> = ["a", "all", "are", "i", "is", "my", "of", "that", "the", "which"]

    /// Those that fit the words, best first.
    @MainActor
    static func matching(_ words: String, in editor: CanvasEditor) -> [PullSuggestion] {
        guard let types = editor.types, let book = editor.fieldBook else { return [] }
        let asked = words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !minor.contains($0) }
        let counting = words.lowercased().hasPrefix("how many") || words.lowercased().hasPrefix("count")
        guard !asked.isEmpty else { return [] }
        func fits(_ names: [String]) -> Int {
            let named = names.flatMap { $0.lowercased().split(separator: " ").map(String.init) }
            return asked.filter { word in named.contains { $0.hasPrefix(word) || word.hasPrefix($0) && word.count <= $0.count + 2 } }.count
        }
        var found: [(named: Int, rank: Int, score: Int, suggestion: PullSuggestion)] = []
        for type in types.types.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            guard let name = types.name(of: type), !name.isEmpty else { continue }
            // Each name as a formula has it: in quotes, what would end them after a backslash, and a field's by its words.
            let quoted = name.reduce(into: "") { $0 += ($1 == "\"" || $1 == "\\" ? "\\" : "") + String($1) }
            let plural = DeleteSteps.plural(name), query = "{:is-a(\"\(quoted)\")}"
            func offer(_ rank: Int, _ score: Int, _ label: String, _ formula: String) {
                if score > 0 { found.append((fits([name]), rank, score, PullSuggestion(label: label, formula: formula))) }
            }
            let flags = book.fields(types: [type]).fields.filter { book.kind(of: $0) == .plain(.yesNo) }
            for flag in flags {
                let word = FieldName.words(of: flag.field), key = FormulaText.words(ofKey: flag.field.name)
                offer(counting ? 1 : 0, fits([name, word]), "\(plural) that are \(word)", "\(query)[\(key)].title")
                offer(counting ? 0 : 2, fits([name, word]), "How many are \(word)", "count(\(query)[\(key)])")
            }
            offer(counting ? 2 : 1, fits([name]), "All \(plural.lowercased())", "\(query).title")
        }
        // The type the words name, then in the order they're most often meant.
        return found.sorted { ($0.named, -$0.rank, $0.score) > ($1.named, -$1.rank, $1.score) }.map(\.suggestion)
    }
}
