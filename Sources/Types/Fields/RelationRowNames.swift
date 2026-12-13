import Canvas

/// What a list of types calls the relationship rows its notes get: each row's own name (`RelationshipRow.name`), and the
/// later of two rows of one name says whose it is (`company · Employment`, its relationship type's title). The one place the
/// names are made, so a note's rows and a formula's names say the same.
enum RelationRowNames {
    struct Named {
        var row: RelationshipRow
        /// As shown.
        var name: String
        /// Whether the name has its relationship type's title after it.
        var isSuffixed: Bool
    }

    @MainActor
    static func of(_ rows: [RelationshipRow], in graph: TypeGraph) -> [Named] {
        var named: Set<String> = []
        return rows.map { row in
            var name = row.name(in: graph)
            let own = name
            if !named.insert(name).inserted { name += " · " + (graph.names[row.key.type] ?? TypesStyle.untitledType) }
            return Named(row: row, name: name, isSuffixed: name != own)
        }
    }
}
