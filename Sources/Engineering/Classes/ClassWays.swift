import Canvas
import CanvasRPC
import Draw
import Foundation
import SlashCommands
import Titles
import Types

// The ways to a class besides its tool: `/class [NAME]`, a new class named as it's put down, its name typed where none is given; and
// `canvas draw`'s `methods:`, lines in the method grammar or JSON items, joined onto what the class holds by name, so a statement
// names only what it changes, the methods it leaves out stay, and a run again is `unchanged`. A type that names a type note of the
// file is bound to it, a pill, never an arrow.

extension PluginRegistrar {
    /// `/class NAME`, which puts `code` down titled NAME beside the selection, or in view, edited at its first line, in one step ("Add
    /// Class"); with no name, its name typed first, as its tool puts one down.
    mutating func classCommands(placing code: Placement) {
        selectionSlashCommand(.atOnce(ClassWords.command, argument: ClassWords.name, step: ClassStyle.addStep, when: { _, editor in !editor.isBoardReadOnly },
                                      accepts: { _ in true }) { target, arguments, editor in
            let beside: [ShapeID] = if case .selection(let ids) = target { ids } else { [] }
            let named = TitleProperty.folded(arguments.text).map { code.setting(TitleProperty.self, to: $0) } ?? code
            editor.insert(named, named: ClassStyle.addStep, beside: beside)
        })
    }

    /// The writer of a class's `methods:`.
    mutating func classDraw() {
        drawValueWriter(for: "methods", describes: ClassWords.methodLines, write: { value, context throws(DrawError) in
            try ClassWords.methods(written: value, context)
        }, merge: { written, held in
            ClassWords.merged(written, onto: held)
        })
    }
}

/// What `/class` and `canvas draw` say of a class.
enum ClassWords {
    static let command = "class"
    static let name = "name"
    static let methodLines = "lines (name[(argument[: Type], …)] [→ Type])"
    static let reason = "invalid_value"

    /// The methods a script wrote, each as the members it says of a method: a line's (what it takes and gives back null where it
    /// doesn't say, so a method written again without them loses them; never its summary, which a line can't say), or a JSON item's as
    /// given, a name written as a whole line read as one, an argument written as a string its line's (`dto: NewRefund`), a type
    /// as its words. An id is given to each with none, and each type that names a type note is bound to it.
    @MainActor
    static func methods(written value: JSONValue, _ context: DrawTextContext) throws(DrawError) -> JSONValue {
        var items: [[String: JSONValue]] = []
        switch value {
        case .string(let text): items = MethodGrammar.read(lines: text).map(said)
        case .array(let given): for item in given { items.append(try members(of: item)) }
        default: return value
        }
        for index in items.indices {
            if let type = items[index]["returns"]?.objectValue { items[index]["returns"] = .object(try bound(type, context)) }
            guard let arguments = items[index]["arguments"]?.arrayValue else { continue }
            var typed: [JSONValue] = []
            for argument in arguments {
                guard var members = argument.objectValue, let type = members["type"]?.objectValue else { typed.append(argument); continue }
                members["type"] = .object(try bound(type, context))
                typed.append(.object(members))
            }
            items[index]["arguments"] = .array(typed)
        }
        return .array(items.map(JSONValue.object))
    }

    /// The members a line says of its method.
    private static func said(_ method: ClassMethod) -> [String: JSONValue] {
        var members = (try? JSONValue(encoding: method))?.objectValue ?? [:]
        members["summary"] = nil
        for part in ["arguments", "returns"] where members[part] == nil { members[part] = .null }
        return members
    }

    /// The members a JSON item says: a string is a line.
    private static func members(of item: JSONValue) throws(DrawError) -> [String: JSONValue] {
        if case .string(let line) = item, let method = MethodGrammar.read(line) { return said(method) }
        guard var members = item.objectValue else { throw refused(item) }
        if let line = members["name"]?.stringValue, let method = MethodGrammar.read(line), method.arguments != nil || method.returns != nil {
            members.merge(said(method).filter { $0.value != .null && $0.key != "id" }) { given, read in given.stringValue == line ? read : given }
        }
        if members["id"] == nil { members["id"] = .string(PartID().description) }
        if let arguments = members["arguments"]?.arrayValue {
            members["arguments"] = .array(arguments.map { argument in
                if case .string(let text) = argument {
                    return MethodGrammar.read("f(\(text))")?.arguments?.first.flatMap { try? JSONValue(encoding: $0) } ?? argument
                }
                guard var fields = argument.objectValue else { return argument }
                if let words = fields["type"]?.stringValue { fields["type"] = .object(["words": .string(words)]) }
                return .object(fields)
            })
        }
        if let words = members["returns"]?.stringValue { members["returns"] = .object(["words": .string(words)]) }
        guard (try? JSONValue.object(members.filter { $0.value != .null }).decode(ClassMethod.self)) != nil else { throw refused(item) }
        return members
    }

    private static func refused(_ item: JSONValue) -> DrawError {
        DrawError("\(item.compactText) isn't a method it takes", reason: reason, hint: "a line: create(order) → Refund")
    }

    @MainActor
    private static func bound(_ type: [String: JSONValue], _ context: DrawTextContext) throws(DrawError) -> [String: JSONValue] {
        guard type["shape"] == nil, let words = type["words"]?.stringValue, let note = try RowTypes.drawn(words, context) else { return type }
        var bound = type
        bound["shape"] = .string(note.description)
        return bound
    }

    /// The methods `written` says joined onto `held`, by id or by name (`MethodGrammar.merge`): the members one gives read over the
    /// method held (a null takes one out), the rest as they were.
    static func merged(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard case .array(let items) = written else { return written }
        let held = held.flatMap { try? $0.decode([ClassMethod].self) } ?? [], given = items.compactMap(\.objectValue)
        let matches = MethodGrammar.matches(of: given.map { ($0["id"].flatMap { try? $0.decode(PartID.self) }, $0["name"]?.stringValue) }, in: held)
        let methods = zip(given, matches).compactMap { given, id -> ClassMethod? in
            let match = held.first { $0.id == id }
            var members = match.flatMap { try? JSONValue(encoding: $0).objectValue } ?? [:]
            for (key, member) in given where match == nil || key != "id" { members[key] = member == .null ? nil : member }
            return (try? JSONValue.object(members).decode(ClassMethod.self)).map(MethodGrammar.normalized)
        }
        return (try? JSONValue(encoding: MethodGrammar.merge(methods, onto: held))) ?? written
    }
}
