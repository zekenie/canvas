import Foundation
import Formulas

/// What a formula of a type can read, in the words a person says it: the values its notes have, each by what its row calls it
/// and the kind it holds, and its relationship rows, each with the values of what is at the other end. It is what the model that
/// writes a type's schema from its words is told (`SchemaPrompts.toSchema`'s `reads`), so a formula it writes names only what is
/// there.
enum FormulaReads {
    /// The block for notes of these types; nil where nothing works formulas out or nothing answers to names.
    @MainActor
    static func text(of key: FormulaNamesKey, in index: FormulaIndex) -> String? {
        guard let names = index.names(for: key) else { return nil }
        var lines = ["Values:"]
        lines += names.values.isEmpty ? ["- none"] : names.values.map { "- \(value($0.label, $0.kind))" }
        lines.append("Rows:")
        lines += names.rows.isEmpty ? ["- none"] : names.rows.map { row($0, in: index) }
        return lines.joined(separator: "\n")
    }

    /// `- orders (Order): total (number), placed (day)`: the row, the types it leads to and what each of them has, once.
    @MainActor
    private static func row(_ row: FormulaNames.Row, in index: FormulaIndex) -> String {
        let far = row.far.compactMap { index.names(for: $0) }
        let types = far.compactMap(\.title)
        var seen: Set<String> = []
        let values = far.flatMap(\.values).filter { seen.insert($0.label).inserted }.map { value($0.label, $0.kind) }
        return "- " + row.label + (types.isEmpty ? "" : " (" + types.joined(separator: ", ") + ")") + (values.isEmpty ? "" : ": " + values.joined(separator: ", "))
    }

    private static func value(_ label: String, _ kind: FormulaKind) -> String {
        kind.words.map { "\(label) (\($0))" } ?? label
    }
}
