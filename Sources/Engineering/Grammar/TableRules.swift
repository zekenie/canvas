import Canvas
import Foundation

/// A table's rules kept in step with its columns, whichever way either changes: a line typed, rows taken out, moved in or pasted,
/// `canvas draw`, a paste of SQL. A rule names its columns by their names, so what a change does to a column is done in the rules
/// as the change is made. Pure.
public enum TableRules {
    /// `columns` and `rules` as a change left them, `held` the columns before it: a rule follows a column given another name, and
    /// goes with one taken out, but while another column has the name the rule says. The rules the change wrote itself (`written`)
    /// stay. Then each says its columns as they are (`settle`).
    public static func follow(_ held: [Column], columns: inout [Column], rules: inout [TableRule], written: Set<PartID> = []) {
        guard !rules.isEmpty else { return }
        var gone: [String] = []
        for column in held where !columns.contains(where: { $0.name.caseInsensitiveCompare(column.name) == .orderedSame }) {
            if let name = columns.first(where: { $0.id == column.id })?.name {
                for index in rules.indices { rules[index].text = RuleGrammar.renaming(column.name, to: name, in: rules[index].text) }
            } else {
                gone.append(column.name)
            }
        }
        if !gone.isEmpty { rules.removeAll { !written.contains($0.id) && !RuleGrammar.columns(in: $0.text, among: gone).isEmpty } }
        settle(&columns, &rules)
    }

    /// Each rule names its columns as they're written, and one that says only what they say themselves is their mark and no rule:
    /// `unique (email)` is the column's `unique`, and `primary key (a, b)` the table's key, those columns and no others, none of
    /// them null.
    public static func settle(_ columns: inout [Column], _ rules: inout [TableRule]) {
        guard !rules.isEmpty else { return }
        let names = columns.map(\.name)
        var kept: [TableRule] = []
        for var rule in rules {
            switch RuleGrammar.mark(in: rule.text, among: names) {
            case .unique(let name):
                if let at = names.firstIndex(of: name) { columns[at].unique = true }
            case .primaryKey(let key):
                let marked = Set(key.compactMap { names.firstIndex(of: $0) })
                for index in columns.indices { columns[index].primaryKey = marked.contains(index) }
                for index in marked { columns[index].nullable = false }
            case nil:
                rule.text = RuleGrammar.spelled(rule.text, as: names)
                kept.append(rule)
            }
        }
        rules = kept
    }
}
