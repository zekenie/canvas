import Canvas
import CanvasRPC
import Foundation

// What a board stores, read off a type's JSON Schema: where each member is and what reading one that's
// left out gives, shapes that between them hold every member and every choice, and where a saved value no
// longer fits. `StoredCheck` holds today's code to what main writes with them.

/// A type's schema, read for what its saved values hold. A member is named as a step names it
/// (`Migration`): `columns[].type`, `drawings.*.board`.
struct StoredSchema {
    let root: JSONObject

    init(_ root: JSONObject) { self.root = root }

    /// One member of a saved value, or the items of a list, or the value itself (an empty path).
    struct Member {
        let path: String
        /// A value without it doesn't read.
        let isRequired: Bool
        /// What reading a value without it gives: nil for nothing (an optional), or a default that varies.
        let initial: JSONValue?
        /// What a string's text means, where its schema says (`contentMediaType`): mention text, a query.
        let means: String?
        let choices: [JSONValue]
        /// Its type, in words: `text`, `number`, `list`.
        let reads: String
    }

    /// The name a made shape gives what a dictionary holds, so a path can say `*` for it.
    static let anyName = "any name"

    static func joined(_ path: String, _ name: String) -> String {
        name == "[]" ? path + name : (path.isEmpty ? "" : path + ".") + (name.hasPrefix(anyName) ? "*" : name)
    }

    /// The path of what holds the member, and its own name.
    static func split(_ path: String) -> (parent: String, name: String) {
        guard let dot = path.lastIndex(of: ".") else { return ("", path) }
        return (String(path[..<dot]), String(path[path.index(after: dot)...]))
    }

    private func resolved(_ schema: JSONValue) -> JSONObject { KindSchema.resolved(schema, in: root) }

    /// The consts a value must be one of; nil for a schema that isn't a choice.
    private static func choices(_ schema: JSONObject) -> [JSONValue]? {
        if let listed = schema["enum"]?.arrayValue { return listed }
        guard let branches = schema["oneOf"]?.arrayValue, !branches.isEmpty else { return nil }
        let consts = branches.compactMap { $0["const"] }
        return consts.count == branches.count ? consts : nil
    }

    /// The forms a value may take, where its schema gives several that aren't plain choices.
    private func forms(_ schema: JSONObject) -> [JSONObject]? {
        guard Self.choices(schema) == nil, let branches = (schema["oneOf"] ?? schema["anyOf"])?.arrayValue else { return nil }
        return branches.map(resolved)
    }

    private static func words(_ schema: JSONObject) -> String {
        if choices(schema) != nil { return "one of its choices" }
        return switch schema["type"]?.stringValue {
        case "string": "text"
        case "boolean": "true or false"
        case "integer": "a whole number"
        case "number": "a number"
        case "array": "a list"
        case "object": "an object"
        default: "something else"
        }
    }

    // MARK: Its members

    /// Every member, each before what's inside it.
    var members: [Member] {
        var found: [Member] = [], seen: Set<String> = []
        walk(.object(root), path: "", isRequired: true, inside: []) { if seen.insert($0.path).inserted { found.append($0) } }
        return found
    }

    private func walk(_ written: JSONValue, path: String, isRequired: Bool, inside references: [String], _ body: (Member) -> Void) {
        let reference = written["$ref"]?.stringValue
        let schema = resolved(written), references = references + (reference.map { [$0] } ?? [])
        body(Member(path: path, isRequired: isRequired, initial: schema["default"], means: schema["contentMediaType"]?.stringValue,
                    choices: Self.choices(schema) ?? [], reads: Self.words(schema)))
        // A type that holds itself is described once.
        guard reference.map({ name in references.count { $0 == name } < 2 }) ?? true else { return }
        for form in forms(schema) ?? [schema] {
            let required = Set((form["required"]?.arrayValue ?? []).compactMap(\.stringValue))
            for (name, member) in (form["properties"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
                walk(member, path: Self.joined(path, name), isRequired: required.contains(name), inside: references, body)
            }
            if let items = form["items"], items.objectValue != nil { walk(items, path: path + "[]", isRequired: true, inside: references, body) }
            if let any = form["additionalProperties"], any.objectValue != nil {
                walk(any, path: Self.joined(path, Self.anyName), isRequired: true, inside: references, body)
            }
        }
    }

    // MARK: Shapes that hold everything

    /// Values that between them hold every member, every choice and every form, each as unlike a default
    /// as it can be: text with odd characters in it and what might be taken for a mention, numbers with a
    /// fraction, a list of every form its items take. The same each time, whatever is added elsewhere.
    func examples() -> [JSONValue] { made(.object(root), at: "", inside: []) ?? [] }

    /// What a value here may be, each once; nil for one that would hold itself without end.
    private func made(_ written: JSONValue, at path: String, inside references: [String]) -> [JSONValue]? {
        var references = references
        if let reference = written["$ref"]?.stringValue {
            guard !references.contains(reference) else { return nil }
            references.append(reference)
        }
        let schema = resolved(written)
        if let stated = schema["examples"]?.arrayValue, !stated.isEmpty { return stated }
        if let choices = Self.choices(schema) { return choices.sorted { a, _ in a != schema["default"] } }
        if let forms = forms(schema) { return forms.enumerated().flatMap { made(.object($1), at: "\(path)|\($0)", inside: references) ?? [] } }
        switch schema["type"]?.stringValue {
        case "string": return [.string(Self.text(schema["format"]?.stringValue, path))]
        case "boolean": return [.bool(schema["default"]?.boolValue != true)]
        case "number", "integer": return [.number(Self.number(schema, path))]
        case "array":
            if let places = schema["prefixItems"]?.arrayValue {
                return [.array(places.enumerated().compactMap { made($1, at: "\(path)|\($0)", inside: references)?.first })]
            }
            return [.array(schema["items"].flatMap { made($0, at: path + "[]", inside: references) } ?? [])]
        case "object":
            guard let properties = schema["properties"]?.objectValue else {
                guard let any = schema["additionalProperties"], any.objectValue != nil else { return [Self.anything] }
                let held = made(any, at: Self.joined(path, Self.anyName), inside: references) ?? []
                return [.object(Dictionary(uniqueKeysWithValues: held.enumerated().map { ($0 == 0 ? Self.anyName : "\(Self.anyName) \($0 + 1)", $1) }))]
            }
            func member(_ name: String, at path: String) -> [JSONValue] { made(properties[name] ?? [:], at: path, inside: references) ?? [] }
            var members: [String: [JSONValue]] = [:]
            for name in properties.keys { members[name] = member(name, at: Self.joined(path, name)) }
            // Each member's first choice, then its second beside the others', and so on; one with no choice to
            // make holds something else each time, as a list that keeps no two alike needs.
            let turns = members.values.map(\.count).max() ?? 1
            return (0..<max(turns, 1)).map { (turn: Int) -> JSONValue in
                var object: JSONObject = [:]
                for (name, choices) in members {
                    if choices.count > 1 {
                        object[name] = choices[turn % choices.count]
                    } else {
                        object[name] = turn == 0 ? choices.first : member(name, at: "\(Self.joined(path, name)) \(turn + 1)").first
                    }
                }
                return .object(object)
            }
        default: return [Self.anything]
        }
    }

    /// What JSON of no particular form holds.
    private static let anything: JSONValue = ["any": "text", "more": ["n": 2.5, "list": [true, "item"]]]

    private static func text(_ format: String?, _ path: String) -> String {
        switch format {
        case "uuid": uuid(path)
        case "date-time": "2026-01-02T03:04:05Z"
        default: #"Odd "text" \ in @[a name](shape:\#(uuid("a shape no board has"))), \#(hash(path) % 10_000)"#
        }
    }

    /// Within its bounds, if it has any, never whole unless it must be, and not its default.
    private static func number(_ schema: JSONObject, _ path: String) -> Double {
        let least = schema["minimum"]?.numberValue, most = schema["maximum"]?.numberValue
        let some = Double(1 + hash(path) % 90)
        if schema["type"]?.stringValue == "integer" { return (least ?? 0) + (schema["default"]?.numberValue == some ? some + 1 : some) }
        guard let least, let most else { return (least ?? 0) + some + 0.5 }
        let within = ((least + (most - least) * 0.6) * 100).rounded() / 100
        return schema["default"]?.numberValue == within ? ((least + (most - least) * 0.7) * 100).rounded() / 100 : within
    }

    private static func uuid(_ path: String) -> String {
        let digits = Array(String(format: "%016llX%016llX", hash(path), hash(path + " again")))
        return "\(String(digits[0..<8]))-\(String(digits[8..<12]))-4\(String(digits[13..<16]))-8\(String(digits[17..<20]))-\(String(digits[20..<32]))"
    }

    /// FNV-1a, the same in every process and on every Mac.
    private static func hash(_ text: String) -> UInt64 { text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 } }

    // MARK: Where a saved value doesn't fit

    enum Misfit: Equatable {
        /// It's there, and nothing reads it.
        case unread(String)
        /// It's there as another type than it reads as.
        case retyped(String, held: JSONValue, reads: String)
        /// It's a choice there's none of now.
        case unknownChoice(String, held: JSONValue)
        /// It isn't there, and must be.
        case missing(String)

        /// Whether it says what `other` does: of a member held as another type, one value is as good as the next.
        func says(_ other: Misfit) -> Bool {
            if case (.retyped(let path, _, _), .retyped(let another, _, _)) = (self, other) { return path == another }
            return self == other
        }
    }

    func misfits(of value: JSONValue) -> [Misfit] {
        var found: [Misfit] = []
        compare(value, with: .object(root), at: "") { misfit in if !found.contains(where: misfit.says) { found.append(misfit) } }
        return found
    }

    private func compare(_ value: JSONValue, with written: JSONValue, at path: String, _ report: (Misfit) -> Void) {
        let schema = resolved(written)
        if let choices = Self.choices(schema) {
            if !choices.contains(value) { report(.unknownChoice(path, held: value)) }
            return
        }
        if let forms = forms(schema) {
            // The form it was saved in: the one that knows the most of what it holds.
            func fit(_ form: JSONObject) -> Int {
                let known = form["properties"]?.objectValue ?? [:], held = value.objectValue ?? [:]
                let missing = (form["required"]?.arrayValue ?? []).count { $0.stringValue.map { held[$0] == nil } ?? false }
                return held.keys.count { known[$0] != nil } * 2 - missing * 3
            }
            if let form = forms.max(by: { fit($0) < fit($1) }) { compare(value, with: .object(form), at: path, report) }
            return
        }
        func fails() { report(.retyped(path, held: value, reads: Self.words(schema))) }
        switch schema["type"]?.stringValue {
        case "string": if value.stringValue == nil { fails() }
        case "boolean": if value.boolValue == nil { fails() }
        case "number": if value.numberValue == nil { fails() }
        case "integer": if value.intValue == nil { fails() }
        case "array":
            guard let items = value.arrayValue else { return fails() }
            let places = schema["prefixItems"]?.arrayValue ?? []
            for (index, item) in items.enumerated() {
                if let place = index < places.count ? places[index] : schema["items"], place.objectValue != nil { compare(item, with: place, at: path + "[]", report) }
            }
        case "object":
            guard let held = value.objectValue else { return fails() }
            let properties = schema["properties"]?.objectValue
            for (name, value) in held.sorted(by: { $0.key < $1.key }) where value != .null {
                if let property = properties?[name] {
                    compare(value, with: property, at: Self.joined(path, name), report)
                } else if let any = schema["additionalProperties"], any.objectValue != nil {
                    compare(value, with: any, at: Self.joined(path, name), report)
                } else if properties != nil || schema["additionalProperties"] == false {
                    report(.unread(Self.joined(path, name)))
                }
            }
            for name in (schema["required"]?.arrayValue ?? []).compactMap(\.stringValue) where (held[name] ?? .null) == .null {
                report(.missing(Self.joined(path, name)))
            }
        default: return
        }
    }

    // MARK: As it's recorded

    /// The schema less what says nothing of what's stored: descriptions, titles, bounds, a plugin's own
    /// keywords. So a better description changes no record.
    static func plain(_ schema: JSONObject) -> JSONObject {
        var kept: JSONObject = [:]
        for (keyword, value) in schema {
            switch keyword {
            case "$ref", "type", "required", "const", "enum", "default", "examples", "contentMediaType", "format": kept[keyword] = value
            case "properties", "$defs": kept[keyword] = .object((value.objectValue ?? [:]).mapValues { .object(plain($0.objectValue ?? [:])) })
            case "items", "additionalProperties": kept[keyword] = value.objectValue.map { .object(plain($0)) } ?? value
            case "prefixItems", "oneOf", "anyOf": kept[keyword] = .array((value.arrayValue ?? []).map { .object(plain($0.objectValue ?? [:])) })
            default: break
            }
        }
        return kept
    }
}
