import Automation
import Canvas
import CanvasRPC
import Foundation
import os
import Queries
import QueryLanguage
import QueryTranslation

// What `canvas query` answers, and how it says it can't: the result as the wire's JSON, built from
// the rows member for member (never written as text and read back), off the main actor, where the
// result is let go of too; a refusal as the command line reports it, with where in the query it is;
// and `query-vocabulary`'s answer.

/// A query's answer as the command line gets it:
/// `{board, query, count, rows, warnings?, absent?}`, with `asked` for a question (`--ask`), and without
/// `rows` for `--count`, and with `grouped` in their place for `--by`, and what `--sum` and the like came to over all of them. `board` is where the query ran, `{shows, showsPath}`, the board shown as it
/// took up the file, which the command server completes with the file's id and name. Each row is
/// an object of its members, as `QueryRow` writes itself (what's absent left out), its `properties`
/// the shape's own JSON mapped member for member, its `at` where it is (`[[x, y], [width, height]]`, absent for a shape
/// with no box) and the members the query's words add; `absent` lists what its words name that the file no longer holds
/// (`{id, …members}` each), only when something is; a connection that went through a stand-in also
/// says `via` (the stand-in at each end that was one) and, for one that stands for several shapes,
/// `more` (its other pairs).
public enum QueryOutput {
    /// The most of a query's line a refusal quotes, in characters (`QueryError.located`): a line
    /// longer is quoted around what's wrong.
    public static let quoted = AutomationError.queryQuoted

    /// A query's answer, built off the main actor, where `result`, handed over whole, is let go of
    /// too: however many rows, the main actor neither builds nor frees them.
    @concurrent
    public nonisolated static func json(_ result: consuming QueryResult, countOnly: Bool, onlyMember: String? = nil) async -> JSON {
        build(result, countOnly: countOnly, onlyMember: onlyMember, asked: nil)
    }

    /// `--ask`'s answer: its query's, and the question asked.
    @concurrent
    public nonisolated static func json(_ outcome: consuming AskOutcome, countOnly: Bool, onlyMember: String? = nil) async -> JSON {
        build(outcome.result, countOnly: countOnly, onlyMember: onlyMember, asked: outcome.question)
    }

    private nonisolated static func build(_ result: borrowing QueryResult, countOnly: Bool, onlyMember: String?, asked: String?) -> JSON {
        #if DEBUG
        builtOnMain.withLock { $0 = pthread_main_np() != 0 }
        #endif
        var answer: [String: JSON] = ["query": .string(result.query), "count": .number(Double(result.count))]
        answer[RPC.boardParam] = .object(["shows": .string(result.shown.description),
                                          "showsPath": .array(result.shownPath.map { .string($0.description) })])
        if let asked { answer["asked"] = .string(asked) }
        if let groups = result.groups {
            answer.merge(measured(groups.whole, groups.grouping)) { said, _ in said }
            if !groups.grouping.by.isEmpty { answer["grouped"] = .array(groups.groups.map { group($0, groups.grouping) }) }
        } else if !countOnly { answer["rows"] = .array(result.rows.map { listed in onlyMember.map { only($0, of: listed) } ?? row(listed) }) }
        // Answers the query went by (an edge's, a formula's) were still arriving when the wait for them ran out.
        if result.warnings.contains(where: { $0.reason == .pending }) { answer["pending"] = .bool(true) }
        if !result.warnings.isEmpty {
            answer["warnings"] = .array(result.warnings.map { .object(["reason": .string($0.reason.rawValue), "message": .string($0.message)]) })
        }
        // What the query's words name that the file no longer holds: an id and the word's members, as `--count` keeps it.
        if !result.absent.isEmpty {
            answer["absent"] = .array(result.absent.map { item in
                var object = item.members
                object["id"] = .string(item.id)
                return .object(object)
            })
        }
        return .object(answer)
    }

    /// A group: what its shapes have in common, by the name it was asked by (null where they have none), how many they are and what each measure
    /// came to (`sum(additions)`, null for no value to go by; `without(additions)`, how many have none, where any has). Flat, so a person reads
    /// a table. One inside a shape says that shape's id too.
    private nonisolated static func group(_ group: QueryGroups.Group, _ grouping: QueryGrouping) -> JSON {
        var object = measured(group.measured, grouping)
        object["count"] = .number(Double(group.count))
        for (name, value) in zip(grouping.by, group.values) {
            switch value {
            case .none: object[name] = .null
            case .text(let text), .day(let text): object[name] = .string(text)
            case .number(let number): object[name] = .number(number)
            case .flag(let flag): object[name] = .bool(flag)
            case .shape(let id, let called): (object[name], object["id"]) = (.string(called), .string(id.description))
            }
        }
        return .object(object)
    }

    private nonisolated static func measured(_ measured: [QueryGroups.Measured], _ grouping: QueryGrouping) -> [String: JSON] {
        var object: [String: JSON] = [:]
        for (measure, came) in zip(grouping.measures, measured) {
            object["\(measure.function.rawValue)(\(measure.of))"] = came.value ?? .null
            if came.without > 0 { object["without(\(measure.of))"] = .number(Double(came.without)) }
        }
        return object
    }

    /// A row, as `QueryRow` encodes itself: an untitled shape has no `title`, one on the top board no
    /// `inside`, and one with nothing to say no `properties`, `cut`, `connection` or `editing`.
    public nonisolated static func row(_ row: QueryRow) -> JSON {
        var object: [String: JSON] = ["id": .string(row.id.description), "kind": .string(row.kind.rawValue), "board": .string(row.board.description)]
        if let title = row.title { object["title"] = .string(title) }
        if !row.inside.isEmpty { object["inside"] = .array(row.inside.map(JSON.string)) }
        // Where the shape is, as a draw's `at` says it: [[x, y], [width, height]], world units.
        if let at = row.at {
            object["at"] = .array([.array([.number(Double(at.origin.x)), .number(Double(at.origin.y))]),
                                   .array([.number(Double(at.size.width)), .number(Double(at.size.height))])])
        }
        if let properties = row.properties { object["properties"] = .object(properties) }
        if let cut = row.cut { object["cut"] = .array(cut.map(JSON.string)) }
        if let connection = row.connection {
            // An edge type is written as its id, as it encodes itself.
            var drawn: [String: JSON] = ["type": .string("\(connection.type)"), "from": end(connection.from), "to": end(connection.to)]
            // Present only when an end went through a stand-in (and, for `more`, a stand-in for several shapes).
            if let via = connection.via {
                var through: [String: JSON] = [:]
                if let from = via.from { through["from"] = end(from) }
                if let to = via.to { through["to"] = end(to) }
                drawn["via"] = .object(through)
            }
            if let more = connection.more { drawn["more"] = .array(more.map { .object(["from": end($0.from), "to": end($0.to)]) }) }
            object["connection"] = .object(drawn)
        }
        if let editing = row.editing { object["editing"] = .bool(editing) }
        if let problems = row.problems { object["problems"] = .array(problems.map(problem)) }
        // A word's members, flat beside the row's own (the registry keeps their names from being one of those).
        if let members = row.members { for (key, value) in members where object[key] == nil { object[key] = value } }
        return .object(object)
    }

    /// A row that says only the shape's id and title and one member a word adds (`--fields computed`).
    public nonisolated static func only(_ member: String, of row: QueryRow) -> JSON {
        var object: [String: JSON] = ["id": .string(row.id.description)]
        if let title = row.title { object["title"] = .string(title) }
        if let value = row.members?[member] { object[member] = value }
        return .object(object)
    }

    /// A problem, as `ShapeProblem` encodes itself: a rule across the whole shape has no `field` or `path`.
    private nonisolated static func problem(_ problem: ShapeProblem) -> JSON {
        var object: [String: JSON] = ["class": .string(problem.problemClass), "message": .string(problem.message)]
        if let field = problem.field { object["field"] = .string(field) }
        if let path = problem.path { object["path"] = .string(path) }
        return .object(object)
    }

    private nonisolated static func end(_ end: QueryEnd) -> JSON {
        var object: [String: JSON] = ["id": .string(end.id.description)]
        if let title = end.title { object["title"] = .string(title) }
        if let row = end.row { object["row"] = .string(row) }
        return .object(object)
    }

    #if DEBUG
    /// Whether the last answer was built on the main thread (debug builds): never, since it's built
    /// off the main actor. Nil before the first.
    public nonisolated static var lastBuiltOnMainThread: Bool? { builtOnMain.withLock { $0 } }
    private nonisolated static let builtOnMain = OSAllocatedUnfairLock<Bool?>(initialState: nil)
    #endif
}

// MARK: Refusals


// MARK: query-vocabulary

/// What `canvas query-vocabulary` answers: the `<vocabulary>` block `--ask` sends, and the same as
/// lists: each kind (`naming`, how its shapes are named: `named`, `derived` or `none`; `holdsShapes`,
/// whether shapes can be inside its shapes, and `holdsBoard`, whether by a board of their own; each
/// attribute and what it takes), each edge type (`under` the one it's a kind of), and each word
/// (`from` the plugin whose it is: the language's own are `queries`'). Not `titles`, Titles' plugin
/// id, which the id audit keeps a module that doesn't depend on Titles from writing, as a reader of
/// this would.
struct VocabularyAnswer: Encodable {
    struct KindLine: Encodable {
        let kind: String
        let label: String
        let naming: String
        let holdsShapes: Bool
        let holdsBoard: Bool
        let attributes: [String: String]
    }

    struct EdgeTypeLine: Encodable {
        let type: String
        let under: String?
        let summary: String?
    }

    struct WordLine: Encodable {
        let word: String
        let takes: String
        let summary: String
        let example: String
        let from: String
    }

    let vocabulary: String
    let kinds: [KindLine]
    let edgeTypes: [EdgeTypeLine]
    let words: [WordLine]

    init(_ vocabulary: QueryVocabulary) {
        self.vocabulary = vocabulary.text
        kinds = vocabulary.kinds.map { entry in
            let naming = switch entry.names {
            case .none: "none"
            case .named: "named"
            case .derived: "derived"
            }
            var attributes: [String: String] = [:]
            for attribute in entry.attributes { attributes[attribute.name] = attribute.compactType + (attribute.reads.map { " (\($0))" } ?? "") }
            return KindLine(kind: entry.kind.rawValue, label: entry.label, naming: naming, holdsShapes: entry.holdsShapes,
                            holdsBoard: entry.holdsBoard, attributes: attributes)
        }
        // Edge types are written as their ids, as they encode themselves.
        edgeTypes = vocabulary.edgeTypes.map { EdgeTypeLine(type: "\($0.type)", under: $0.parent.map { "\($0)" }, summary: $0.summary) }
        words = vocabulary.words.map { WordLine(word: $0.word, takes: $0.takes, summary: $0.summary, example: $0.example, from: $0.from.rawValue) }
    }
}
