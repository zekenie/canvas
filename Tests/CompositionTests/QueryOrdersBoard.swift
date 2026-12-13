import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import Connections
import CoreGraphics
import Foundation
import Formulas
import Frames
import Mentions
import Queries
import QueryTranslation
import StickyNotes
import TestKit
import Titles
import Types

// The live evaluation's sixth file (scripts/query-prompts, QueryLiveTests), for questions that ask for a number: sums, averages and
// counts worked out from other shapes, which no query says and `canvas calculate` does. The design's orders and sprint: every total
// is its own, so a sum, an average, a least and a most are never the same number, with fixed ids, `00000000-0000-4000-8000-0000000D00NN`.
//
//     Customer  …01  a type: name (titles the note), region (East or West), averageOrder, worked out: avg(orders.total)
//     Order     …02  a type: total (a number), placed (a date), paid (yes or no)
//     Placed by …03  a relationship type from an Order to a Customer; its ends named customer and orders
//     Task      …04  a type: points (a number), done (yes or no)
//     Sprint    …05  a type: capacity (a number)
//
//     Acme (West) has #1041 (32, paid, 2026-11-03) and #1042 (65, paid, 2026-11-20); Globex (East) #1043 (110, paid, 2026-10-12),
//     #1044 (70, 2026-11-28) and #1045 (60, 2026-12-09); Initech (West) none.
//     Sprint 12 (room for 22) holds Fix login (5), Search (8) and Invites (2, done); Sprint 13 (room for 12) Billing page (9).

/// The evaluation's sixth file: its shapes' ids, and the file.
@MainActor
enum QueryOrdersBoard {
    /// `…D00NN`: the file's id for `nn`.
    static func id(_ nn: UInt8) -> ShapeID {
        ShapeID(UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000D00%02X", nn))!)
    }

    static let customer = id(0x01), order = id(0x02), placedBy = id(0x03), task = id(0x04), sprint = id(0x05)
    static let acme = id(0x11), globex = id(0x12), initech = id(0x13)

    private static let customerSchema = """
        {"type": "object", "properties": {"name": {"type": "string"}, "region": {"type": "string", "enum": ["East", "West"]}, \
        "averageOrder": {"type": "number", "x-canvas-formula": "avg(orders.total)"}, "$title": {"x-canvas-formula": "name"}}, "required": ["name"]}
        """
    private static let orderSchema = """
        {"type": "object", "properties": {"total": {"type": "number"}, "placed": {"type": "string", "format": "date"}, "paid": {"type": "boolean"}}}
        """
    private static let taskSchema = #"{"type": "object", "properties": {"points": {"type": "number"}, "done": {"type": "boolean"}}}"#
    private static let sprintSchema = #"{"type": "object", "properties": {"capacity": {"type": "number"}}}"#

    static func file(in registry: Registry) -> CanvasFile {
        func record(_ id: ShapeID, _ props: some ShapeProps, _ title: String, of type: ShapeID? = nil, _ values: JSONObject = [:], in frame: ShapeID? = nil) -> AnyShapeRecord {
            var record = AnyShapeRecord(ShapeRecord(id: id, props))
            record[TitleProperty.self] = title
            if let type {
                record[IsAProperty.self] = [TypeLink(type)]
                record[FieldValuesProperty.self] = FieldValues(values)
            }
            return frame.map { record.copy(as: id, container: $0) } ?? record
        }
        func note(_ id: ShapeID, _ title: String, column: Int, row: Int, of type: ShapeID? = nil, _ values: JSONObject = [:], in frame: ShapeID? = nil) -> AnyShapeRecord {
            let origin = CGPoint(x: 80 + column * 320, y: 80 + row * 320)
            return record(id, StickyNote(frame: CGRect(origin: origin, size: StickyNote.defaultSize), text: MentionText(plain: "")), title, of: type, values, in: frame)
        }
        func type(_ id: ShapeID, _ title: String, _ schema: String, column: Int, isRelationship: Bool = false) -> AnyShapeRecord {
            var type = note(id, title, column: column, row: 0)
            type[TypeSchemaProperty.self] = SchemaText(schema)
            if isRelationship { type[RelationshipProperty.self] = true }
            return type
        }
        func ordered(_ nn: UInt8, _ title: String, _ total: Double, _ placed: String, isPaid: Bool) -> AnyShapeRecord {
            note(id(nn), title, column: Int(nn - 0x21), row: 2, of: order, ["total": .number(total), "placed": .string(placed), "paid": .bool(isPaid)])
        }
        let sprint12 = id(0x31), sprint13 = id(0x32)
        let shapes = [
            type(customer, "Customer", customerSchema, column: 0), type(order, "Order", orderSchema, column: 1),
            type(placedBy, "Placed by", #"{"type": "object"}"#, column: 2, isRelationship: true),
            type(task, "Task", taskSchema, column: 3), type(sprint, "Sprint", sprintSchema, column: 4),
            note(acme, "Acme", column: 0, row: 1, of: customer, ["name": "Acme", "region": "West"]),
            note(globex, "Globex", column: 1, row: 1, of: customer, ["name": "Globex", "region": "East"]),
            note(initech, "Initech", column: 2, row: 1, of: customer, ["name": "Initech", "region": "West"]),
            ordered(0x21, "#1041", 32, "2026-11-03", isPaid: true), ordered(0x22, "#1042", 65, "2026-11-20", isPaid: true),
            ordered(0x23, "#1043", 110, "2026-10-12", isPaid: true), ordered(0x24, "#1044", 70, "2026-11-28", isPaid: false),
            ordered(0x25, "#1045", 60, "2026-12-09", isPaid: false),
            record(sprint12, Frame(frame: CGRect(x: 60, y: 1020, width: 980, height: 320)), "Sprint 12", of: sprint, ["capacity": 22]),
            record(sprint13, Frame(frame: CGRect(x: 1340, y: 1020, width: 340, height: 320)), "Sprint 13", of: sprint, ["capacity": 12]),
            note(id(0x33), "Fix login", column: 0, row: 3, of: task, ["points": 5, "done": false], in: sprint12),
            note(id(0x34), "Search", column: 1, row: 3, of: task, ["points": 8, "done": false], in: sprint12),
            note(id(0x35), "Invites", column: 2, row: 3, of: task, ["points": 2, "done": true], in: sprint12),
            note(id(0x36), "Billing page", column: 4, row: 3, of: task, ["points": 9, "done": false], in: sprint13),
        ]
        let context = ShapeContext(document: CanvasDocument(shapes: shapes), registry: registry)
        /// An arrow the shipped connector makes, as a connection made by name is.
        func arrow(_ nn: UInt8, _ from: ShapeID, _ to: ShapeID, says: String = "", is relation: ShapeID? = nil) -> AnyShapeRecord {
            guard var arrow = registry.connection(ConnectionRequest(from: from, to: to, channel: NoteLink.id), in: context)?.copy(as: id(nn)) else {
                preconditionFailure("the shipped connector connects \(from) to \(to)")
            }
            if !says.isEmpty, var typed = arrow.typed(as: Arrow.self) {
                typed.props.text = MentionText(plain: says)
                arrow = AnyShapeRecord(typed)
            }
            if let relation { arrow[IsAProperty.self] = [TypeLink(relation)] }
            return arrow
        }
        let arrows = [arrow(0x41, order, placedBy, says: "customer"), arrow(0x42, placedBy, customer, says: "orders")]
            + [(0x51, 0x21, acme), (0x52, 0x22, acme), (0x53, 0x23, globex), (0x54, 0x24, globex), (0x55, 0x25, globex)].map { arrow($0.0, id($0.1), $0.2, is: placedBy) }
        return CanvasFile(root: CanvasDocument(shapes: shapes + arrows))
    }
}

/// The `canvas calculate` command an answer of `--ask` writes out for a question no query answers, read as a shell reads it, and what
/// it comes to on a file.
struct WrittenCalculation: Sendable {
    let query: String?
    let formula: String

    /// The first such command in `text`; nil where there is none, or its words are more or fewer than the command takes.
    init?(in text: String) {
        guard let start = text.range(of: "canvas calculate ") else { return nil }
        var words: [String] = [], word: String?, quote: Character?
        for character in text[start.upperBound...] {
            if let open = quote {
                if character == open { quote = nil } else { word?.append(character) }
            } else if ".`,;".contains(character) {
                // The sentence it is written in goes on: nothing the command takes has these out of quotes.
                break
            } else if character == "'" || character == "\"" {
                quote = character
                word = word ?? ""
            } else if character == " " {
                if let done = word { words.append(done) }
                word = nil
            } else if word != nil {
                // Nothing a shell would take as one word starts without a quote in what the prompt asks for.
                word?.append(character)
            } else {
                break
            }
        }
        if let done = word { words.append(done) }
        guard quote == nil, (1 ... 2).contains(words.count) else { return nil }
        query = words.count == 2 ? words[0] : nil
        formula = words[words.count - 1]
    }

    /// One answer: of a shape, or of none.
    struct Answer: Hashable {
        let shape: ShapeID?
        let value: String
    }

    enum Trouble: Error { case noAnswer(String) }

    /// Each shape's answer, a number to nine places: two formulas that add in another order come to the same. One answer alone is told
    /// of no shape, since one number has more than one way to be asked for.
    @MainActor
    func answers(in editor: CanvasEditor) async throws -> Set<Answer> {
        let queries = try require(editor.queries), formulas = try require(editor.formulas)
        var shapes: [ShapeID?] = [nil]
        if let query { shapes = try await queries.run(QueryRequest(query, limit: QueryRequest.every, properties: .none)).rows.map(\.id) }
        let asks = shapes.map { FormulaAsk(FormulaText(formula, order: .labelsFirst), on: $0, allowsSeveral: true) }
        let evaluations = try require(await formulas.workings(asks))
        var answers: Set<Answer> = []
        for (shape, evaluation) in zip(shapes, evaluations) {
            switch evaluation.outcome {
            case .value(.number(let number)): answers.insert(Answer(shape: shape, value: String(format: "%.9g", number)))
            case .value(let value): answers.insert(Answer(shape: shape, value: "\(value)"))
            case .problem(let problem): throw Trouble.noAnswer("\(formula): \(problem.line)")
            }
        }
        return answers.count == 1 ? Set(answers.map { Answer(shape: nil, value: $0.value) }) : answers
    }
}

@MainActor let queryOrdersBoardTests = Suite("Query orders board", [
    test("a command written in a sentence is read as a shell reads it") {
        let one = WrittenCalculation(in: #"canvas calculate 'avg({:is-a("Order")}.total)'"#)
        expectEqual(one?.query, nil)
        expectEqual(one?.formula, #"avg({:is-a("Order")}.total)"#)
        let two = WrittenCalculation(in: #"No query adds up. Run canvas calculate '"Globex"' "sum(orders[region = 'East'].total)""#)
        expectEqual(two?.query, "\"Globex\"")
        expectEqual(two?.formula, "sum(orders[region = 'East'].total)")
        expectEqual(WrittenCalculation(in: "Run `canvas calculate 'sum(total)'` for it.")?.formula, "sum(total)", "what is round it is no part of it")
        expectEqual(WrittenCalculation(in: "Run canvas calculate '*' 'title'.")?.formula, "title")
        expect(WrittenCalculation(in: "a sum is canvas calculate's") == nil)
        expect(WrittenCalculation(in: "canvas calculate 'sum(orders.total)") == nil, "a quote that never ends")
        expect(WrittenCalculation(in: "canvas calculate 'a' 'b' 'c'") == nil)
    },
])
