import CanvasRPC

/// Something boards store that has a history of its own: a kind's props, an added property's value or a
/// file property's. What a check of what boards hold goes over (`Registry.storedTypes`).
public struct StoredType: Sendable {
    public enum Place: Hashable, Sendable {
        case kind(ShapeKind)
        case property(PropertyKey)
        case fileProperty(PropertyKey)

        /// Its kind, or its key: `table`, `title`.
        public var name: String {
            switch self {
            case .kind(let kind): kind.rawValue
            case .property(let key), .fileProperty(let key): key.rawValue
            }
        }
    }

    public let place: Place
    /// What boards may still hold it under (`ShapeProps.formerly`).
    public let formerly: [String]
    /// The type that lists its `migrations`, as code names it: `DatabaseTable`.
    public let typeName: String
    /// What it stores, with the definitions it uses: a kind's own properties alone, since each added one
    /// is stored, and versioned, on its own.
    public let schema: JSONSchema
    public let migrations: [Migration]
    public var version: Int { migrations.count }
}

extension Registry {
    /// Everything boards of these plugins store: each kind, then each added property, then each file
    /// property, each in plugin order.
    public var storedTypes: [StoredType] {
        func described(_ schema: (inout SchemaDefinitions) -> JSONObject) -> JSONSchema {
            var definitions = SchemaDefinitions()
            var json = schema(&definitions)
            if !definitions.json.isEmpty { json["$defs"] = .object(definitions.json) }
            return JSONSchema(json)
        }
        let kinds = kinds.compactMap { kind -> StoredType? in
            guard let definition = definition(for: kind) else { return nil }
            return StoredType(place: .kind(kind), formerly: definition.kindCodec.formerly.map(\.rawValue), typeName: "\(definition.propsType)",
                              schema: described { definition.propsSchema(in: &$0) }, migrations: definition.kindCodec.migrations)
        }
        let added = declaredProperties.compactMap { propertyTable.codecs[$0] }.map {
            StoredType(place: .property($0.key), formerly: $0.formerly.map(\.rawValue), typeName: $0.typeName,
                       schema: described($0.schema), migrations: $0.migrations)
        }
        let files = declaredFileProperties.compactMap { fileProperties[$0] }.map {
            StoredType(place: .fileProperty($0.key), formerly: $0.formerly.map(\.rawValue), typeName: $0.typeName,
                       schema: described($0.schema), migrations: $0.migrations)
        }
        return kinds + added + files
    }
}
