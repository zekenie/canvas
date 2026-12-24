import Canvas
import Foundation
import Types

// A field's type, as people write one in their language (`string[]`, `Optional[int]`, `map[string]Money`, `"open" | "paid"`), read
// as the JSON Schema that says it, and a schema's said back in words. What the words name of the file is a `$ref` to it. A word nothing
// knows is kept as the schema's `$comment`, so the two always say the same and no word is lost. Pure.

public enum TypeExpression {
    // MARK: Words to a schema

    /// The members that say `words` in a schema: none for no words. `names` are the types of the file they name, by the words that say
    /// each.
    public static func members(of words: String, names: [TypeRef]) -> [SchemaMember] {
        guard !words.allSatisfy(\.isWhitespace) else { return [] }
        var reader = Reader(words, names: names)
        guard let value = reader.union(), reader.isDone else { return comment(words) }
        return value.members ?? comment(words)
    }

    private static func comment(_ words: String) -> [SchemaMember] {
        [SchemaMember(key: "$comment", value: .string(words.trimmingCharacters(in: .whitespacesAndNewlines)))]
    }

    /// Where `words` say a name that may be a type of the file's: any word that is no language's own type, what wraps others
    /// (`Page<Order>`) and a member of an object written out left out. `known`: names of the file's, found whole whatever is in them.
    public static func names(in words: String, known: [String] = []) -> [NSRange] {
        let tokens = Reader.tokens(of: words, known: known)
        return tokens.indices.compactMap { index in
            guard case .word(let word, let isKnown) = tokens[index].what else { return nil }
            if !isKnown {
                guard plain(word) == nil, !wrappers.contains(word.lowercased()) else { return nil }
                var next = index + 1
                if tokens.indices.contains(next), tokens[next].what == .mark("<") { return nil }
                if tokens.indices.contains(next), tokens[next].what == .mark("?") { next += 1 }
                if tokens.indices.contains(next), tokens[next].what == .mark(":") { return nil }
            }
            return tokens[index].range
        }
    }

    /// The runs of `words` that are literals, for their ink: `"open"`, `404`, `true`.
    public static func literals(in words: String) -> [NSRange] {
        guard words.contains(where: { $0 == "\"" || $0 == "'" || $0.isNumber }) else { return [] }
        return Reader.tokens(of: words, known: []).compactMap { token in
            switch token.what {
            case .string, .number: token.range
            default: nil
            }
        }
    }

    /// The schema of a word that is a type of the languages', in the words of any of them.
    static func plain(_ word: String) -> SchemaValue? {
        func type(_ name: String, _ format: String? = nil) -> SchemaValue {
            .object([SchemaMember(key: "type", value: .string(name))] + (format.map { [SchemaMember(key: "format", value: .string($0))] } ?? []))
        }
        // Capital and small are two types in one language.
        if word == "date" { return type("string", "date") }
        return switch word.lowercased() {
        case "string", "str", "text", "varchar", "char", "character", "nsstring", "symbol", "id": word == "ID" || word.lowercased() != "id" ? type("string") : nil
        case "number", "float", "decimal", "numeric", "real", "bigdecimal", "float64", "f64", "cgfloat": type("number")
        case "double": type("number", "double")
        case "float32", "f32": type("number", "float")
        case "integer", "int", "bigint", "long", "short", "byte", "uint", "smallint", "i64", "u64", "u32": type("integer")
        case "int32", "i32": type("integer", "int32")
        case "int64": type("integer", "int64")
        case "boolean", "bool": type("boolean")
        case "null", "none", "nil", "undefined", "void": type("null")
        case "unknown", "any", "json", "jsonb", "mixed": .object([])
        case "object", "struct", "record", "dict", "map", "hash": type("object")
        case "date", "datetime", "timestamp", "timestamptz", "instant": type("string", "date-time")
        case "uuid", "email", "uri", "time", "duration", "hostname", "ipv4", "ipv6", "binary": type("string", word.lowercased())
        case "url": type("string", "uri")
        case "true": .object([SchemaMember(key: "const", value: .bool(true))])
        case "false": .object([SchemaMember(key: "const", value: .bool(false))])
        default: nil
        }
    }

    /// What wraps other types, by its small letters.
    private static let wrappers = lists.union(maps).union(maybes).union(passing)
    private static let lists: Set<String> = ["array", "list", "set", "readonlyarray", "sequence", "iterable", "vec", "slice", "arraylist", "hashset"]
    private static let maps: Set<String> = ["record", "map", "dict", "dictionary", "hashmap", "mapping", "hash"]
    private static let maybes: Set<String> = ["optional", "option", "maybe", "nullable"]
    private static let passing: Set<String> = ["promise", "readonly", "partial", "required", "awaited", "box", "arc", "rc", "future"]

    /// Reads a type's words, a token at a time: `union` of `|`, of `&`, of a type and what follows it (`[]`, `?`).
    private struct Reader {
        enum What: Equatable {
            case word(String, isKnown: Bool), string(String), number(Double), mark(Character)
        }
        struct Token {
            let what: What
            let range: NSRange
        }
        private let tokens: [Token]
        private let named: [String: ShapeID]
        private var at = 0

        init(_ words: String, names: [TypeRef]) {
            named = Dictionary(names.compactMap { ref in ref.shape.map { (ref.words, $0) } }, uniquingKeysWith: { first, _ in first })
            tokens = Self.tokens(of: words, known: Array(named.keys))
        }

        static func tokens(of words: String, known: [String]) -> [Token] {
            let text = Characters(words), known = known.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
            func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" || character == "$" }
            var tokens: [Token] = [], at = 0
            func add(_ what: What, to end: Int) {
                tokens.append(Token(what: what, range: NSRange(location: at, length: end - at)))
                at = end
            }
            while at < text.count {
                let character = text[at]
                if character.isWhitespace { at += 1; continue }
                // A name of the file's, whole: one of several words, or with a mark in it.
                if let name = known.first(where: { name in
                    let end = at + (name as NSString).length
                    return end <= text.count && text.string(at..<end) == name && (end == text.count || !isWord(text[end]) || !(name.last.map(isWord) ?? false))
                }) {
                    add(.word(name, isKnown: true), to: at + (name as NSString).length)
                    continue
                }
                if "\"'`".contains(character), let close = ((at + 1)..<text.count).first(where: { text[$0] == character }) {
                    add(.string(text.string((at + 1)..<close)), to: close + 1)
                    continue
                }
                let isNegative = character == "-" && at + 1 < text.count && text[at + 1].isNumber
                if character.isNumber || isNegative {
                    var end = at + 1
                    while end < text.count, text[end].isNumber || text[end] == "." || text[end] == "_" { end += 1 }
                    if let number = Double(text.string(at..<end).replacingOccurrences(of: "_", with: "")) { add(.number(number), to: end); continue }
                }
                if isWord(character) {
                    var end = at + 1
                    // `decimal.Decimal` is one word.
                    while end < text.count, isWord(text[end]) || text[end] == "." && end + 1 < text.count && isWord(text[end + 1]) { end += 1 }
                    add(.word(text.string(at..<end), isKnown: false), to: end)
                    continue
                }
                add(.mark(character), to: at + 1)
            }
            return tokens
        }

        var isDone: Bool { at == tokens.count }
        private var next: What? { tokens.indices.contains(at) ? tokens[at].what : nil }

        private mutating func take(_ mark: Character) -> Bool {
            guard next == .mark(mark) else { return false }
            at += 1
            return true
        }

        mutating func union() -> SchemaValue? {
            // A union written over several lines starts with its mark.
            _ = take("|")
            guard let first = both() else { return nil }
            var branches = [first]
            while take("|") {
                guard let branch = both() else { return nil }
                branches.append(branch)
            }
            return TypeExpression.either(branches)
        }

        private mutating func both() -> SchemaValue? {
            guard let first = suffixed() else { return nil }
            var parts = [first]
            while take("&") {
                guard let part = suffixed() else { return nil }
                parts.append(part)
            }
            return parts.count == 1 ? first : .object([SchemaMember(key: "allOf", value: .array(parts))])
        }

        private mutating func suffixed() -> SchemaValue? {
            guard var value = one() else { return nil }
            while true {
                if next == .mark("["), tokens.indices.contains(at + 1), tokens[at + 1].what == .mark("]") {
                    at += 2
                    value = TypeExpression.list(of: value)
                } else if take("?") {
                    value = TypeExpression.either([value, TypeExpression.plain("null")!])
                } else if take("!") {
                    continue
                } else {
                    return value
                }
            }
        }

        private mutating func one() -> SchemaValue? {
            switch next {
            case .string(let string)?:
                at += 1
                return .object([SchemaMember(key: "const", value: .string(string))])
            case .number(let number)?:
                at += 1
                return .object([SchemaMember(key: "const", value: .number(number))])
            case .mark("(")?:
                at += 1
                guard let inner = union(), take(")") else { return nil }
                return inner
            case .mark("{")?: return object()
            case .mark("*")?, .mark("&")?:
                at += 1
                return one()
            case .mark("[")?:
                at += 1
                // Go's `[]Money`; Swift's `[Money]` and `[String: Money]`; TypeScript's `[string, number]`.
                if take("]") { return suffixed().map(TypeExpression.list(of:)) }
                guard let first = union() else { return nil }
                if take(":") {
                    guard let value = union(), take("]") else { return nil }
                    return TypeExpression.map(to: value)
                }
                var items = [first]
                while take(",") {
                    guard let item = union() else { return nil }
                    items.append(item)
                }
                guard take("]") else { return nil }
                guard items.count > 1 else { return TypeExpression.list(of: first) }
                return .object([SchemaMember(key: "type", value: .string("array")), SchemaMember(key: "prefixItems", value: .array(items))])
            case .word(let word, let isKnown)?:
                at += 1
                if isKnown || named[word] != nil {
                    guard let shape = named[word] else { return nil }
                    return .object([SchemaMember(key: "$ref", value: .string(SchemaReferences.uri(of: shape)))])
                }
                return generic(word) ?? TypeExpression.plain(word) ?? .object(TypeExpression.comment(word))
            default: return nil
            }
        }

        /// A word that wraps others, and what's in it: `Array<Money>`, `Optional[int]`, `map[string]Money`. Nil where it wraps nothing;
        /// one nothing knows is kept as written.
        private mutating func generic(_ word: String) -> SchemaValue? {
            let start = at
            let close: Character
            switch next {
            case .mark("<")?: close = ">"
            case .mark("[")? where tokens.indices.contains(at + 1) && tokens[at + 1].what != .mark("]"): close = "]"
            default: return nil
            }
            at += 1
            guard let first = union() else { at = start; return nil }
            var inner = [first]
            while take(",") {
                guard let one = union() else { at = start; return nil }
                inner.append(one)
            }
            guard take(close) else { at = start; return nil }
            let name = word.lowercased().split(separator: ".").last.map(String.init) ?? ""
            if TypeExpression.maps.contains(name) {
                // Go's `map[string]Money` says its values after the bracket.
                if inner.count == 1, close == "]", let value = suffixed() { return TypeExpression.map(to: value) }
                return TypeExpression.map(to: inner.last!)
            }
            if inner.count == 1 {
                if TypeExpression.lists.contains(name) {
                    let list = TypeExpression.list(of: first)
                    return name.hasSuffix("set") ? .object((list.members ?? []) + [SchemaMember(key: "uniqueItems", value: .bool(true))]) : list
                }
                if TypeExpression.maybes.contains(name) { return TypeExpression.either([first, TypeExpression.plain("null")!]) }
                if TypeExpression.passing.contains(name) { return first }
            }
            if name == "union" { return TypeExpression.either(inner) }
            if name == "literal" { return TypeExpression.either(inner) }
            let from = tokens[start - 1].range.location, end = NSMaxRange(tokens[at - 1].range)
            return .object(TypeExpression.comment(text(from: from, to: end)))
        }

        /// The words of the tokens from one place to another, as written but for the spaces, which are one after each comma.
        private func text(from: Int, to: Int) -> String {
            var said = ""
            for token in tokens where token.range.location >= from && NSMaxRange(token.range) <= to {
                switch token.what {
                case .word(let word, _): said += word
                case .string(let string): said += "\"\(string)\""
                case .number(let number): said += SchemaValue.number(number).pretty
                case .mark(let mark): said += mark == "," ? ", " : mark == "|" || mark == "&" ? " \(mark) " : String(mark)
                }
            }
            return said
        }

        /// An object written out: `{ city: string; zip?: string }`.
        private mutating func object() -> SchemaValue? {
            guard take("{") else { return nil }
            var properties: [SchemaMember] = [], required: [SchemaValue] = [], extra: SchemaValue?
            while !take("}") {
                if take(";") || take(",") { continue }
                // `[key: string]: Money`.
                if take("[") {
                    while let what = next, what != .mark("]") { at += 1 }
                    guard take("]"), take(":"), let value = union() else { return nil }
                    extra = value
                    continue
                }
                let name: String
                switch next {
                case .word(let word, _)?: name = word
                case .string(let string)?: name = string
                default: return nil
                }
                at += 1
                let isOptional = take("?")
                var value: SchemaValue = .object([])
                if take(":") {
                    guard let said = union() else { return nil }
                    value = said
                }
                properties.removeAll { $0.key == name }
                properties.append(SchemaMember(key: name, value: value))
                if !isOptional { required.append(.string(name)) }
            }
            var members = [SchemaMember(key: "type", value: .string("object"))]
            if !properties.isEmpty { members.append(SchemaMember(key: "properties", value: .object(properties))) }
            if !required.isEmpty { members.append(SchemaMember(key: "required", value: .array(required))) }
            if let extra { members.append(SchemaMember(key: "additionalProperties", value: extra)) }
            return .object(members)
        }
    }

    private static func list(of item: SchemaValue) -> SchemaValue {
        .object([SchemaMember(key: "type", value: .string("array"))] + (item.members?.isEmpty == true ? [] : [SchemaMember(key: "items", value: item)]))
    }

    private static func map(to value: SchemaValue) -> SchemaValue {
        .object([SchemaMember(key: "type", value: .string("object"))] + (value.members?.isEmpty == true ? [] : [SchemaMember(key: "additionalProperties", value: value)]))
    }

    /// One of several: values are an `enum`; one that may be none is itself, null among its types; else each, in `anyOf`.
    private static func either(_ branches: [SchemaValue]) -> SchemaValue {
        guard branches.count > 1 else { return branches[0] }
        let null = plain("null")!, others = branches.filter { $0 != null }, isMaybe = others.count < branches.count
        guard !others.isEmpty else { return null }
        let constants = others.compactMap { $0.members?.count == 1 ? $0["const"] : nil }
        if constants.count == others.count {
            let type: String? = isMaybe ? nil : constants.allSatisfy { $0.string != nil } ? "string"
                : constants.allSatisfy { $0.number != nil } ? constants.allSatisfy { $0.number?.rounded() == $0.number } ? "integer" : "number" : nil
            return .object((type.map { [SchemaMember(key: "type", value: .string($0))] } ?? []) + [SchemaMember(key: "enum", value: .array(constants + (isMaybe ? [.null] : [])))])
        }
        if isMaybe, others.count == 1, var members = others[0].members, let at = members.firstIndex(where: { $0.key == "type" }), let type = members[at].value.string {
            members[at].value = .array([.string(type), .string("null")])
            return .object(members)
        }
        // One branch that says anything says all of them.
        if others.contains(where: { $0.members?.isEmpty == true }) { return .object([]) }
        return .object([SchemaMember(key: "anyOf", value: .array(others + (isMaybe ? [null] : [])))])
    }

    // MARK: A schema to words

    /// What `schema` says, in words, and the types of the file they name; `naming` says what a type is called.
    public static func words(of schema: SchemaValue, naming: (ShapeID) -> String?) -> (words: String, names: [TypeRef]) {
        var names: [TypeRef] = []
        let words = said(schema, naming, &names)
        return (words, names)
    }

    /// What a field that says nothing of its type is said to be inside other words.
    private static let anything = "unknown"

    private static func said(_ schema: SchemaValue, _ naming: (ShapeID) -> String?, _ names: inout [TypeRef]) -> String {
        guard let members = schema.members else { return schema.bool == false ? "never" : anything }
        if let ref = schema["$ref"]?.string {
            guard let target = SchemaReferences.target(of: ref) else { return ref.split(separator: "/").last.map(String.init) ?? ref }
            if let held = names.first(where: { $0.shape == target.shape }) { return held.words }
            // Two types of a name are two names in one field's words, or both would be the first.
            let name = naming(target.shape) ?? "Type"
            var words = name, count = 1
            while names.contains(where: { $0.words == words }) {
                count += 1
                words = "\(name) \(count)"
            }
            names.append(TypeRef(words, shape: target.shape))
            return words
        }
        if let values = schema["enum"]?.elements, !values.isEmpty { return values.map(literal).joined(separator: " | ") }
        if let value = schema["const"] { return literal(value) }
        for key in ["anyOf", "oneOf"] {
            if let branches = schema[key]?.elements, !branches.isEmpty { return branches.map { said($0, naming, &names) }.joined(separator: " | ") }
        }
        if let parts = schema["allOf"]?.elements, !parts.isEmpty {
            return parts.map { part in
                let words = said(part, naming, &names)
                return words.contains(" | ") ? "(\(words))" : words
            }.joined(separator: " & ")
        }
        let types = schema["type"]?.string.map { [$0] } ?? schema["type"]?.elements?.compactMap(\.string) ?? []
        guard !types.isEmpty else {
            if schema["properties"] != nil || schema["additionalProperties"]?.isObject == true { return one("object", schema, naming, &names) }
            if schema["items"] != nil { return one("array", schema, naming, &names) }
            return members.first { $0.key == "$comment" }?.value.string ?? anything
        }
        return types.map { one($0, schema, naming, &names) }.joined(separator: " | ")
    }

    private static func one(_ type: String, _ schema: SchemaValue, _ naming: (ShapeID) -> String?, _ names: inout [TypeRef]) -> String {
        switch type {
        case "string":
            switch schema["format"]?.string {
            case "date-time"?: return "datetime"
            case let format? where plain(format)?["format"]?.string == format: return format
            default: return type
            }
        case "integer", "number":
            guard let format = schema["format"]?.string, plain(format)?["format"]?.string == format else { return type }
            return format
        case "array":
            if let items = schema["prefixItems"]?.elements { return "[\(items.map { said($0, naming, &names) }.joined(separator: ", "))]" }
            guard let items = schema["items"], items.members?.isEmpty != true else { return anything + "[]" }
            let words = said(items, naming, &names)
            if schema["uniqueItems"]?.bool == true { return "Set<\(words)>" }
            return words.contains(" | ") || words.contains(" & ") ? "(\(words))[]" : words + "[]"
        case "object":
            if let properties = schema["properties"]?.members?.filter({ SchemaDirectives.isField($0.key) }), !properties.isEmpty {
                let required = Set(schema["required"]?.elements?.compactMap(\.string) ?? [])
                let fields = properties.map { "\(FieldNames.written($0.key))\(required.contains($0.key) ? "" : "?"): \(said($0.value, naming, &names))" }
                return "{ \(fields.joined(separator: "; ")) }"
            }
            guard let value = schema["additionalProperties"], value.isObject else { return type }
            return "Record<string, \(said(value, naming, &names))>"
        default: return type
        }
    }

    /// A value as it's written in code: `"open"`, `404`, `true`.
    static func literal(_ value: SchemaValue) -> String {
        switch value {
        case .string(let string): JSONReader.literal(string)
        case .array, .object: value.pretty.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        default: value.pretty
        }
    }
}
