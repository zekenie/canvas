import Automation
import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import FormulaCommands
import Foundation
import Queries
import TestKit
import Topology

// Fixtures of FormulaCommands' tests' own, over CanvasTesting's chores, pockets and links, never a real plugin's: a caption names
// chores and pockets, an untitled pocket's board is an "Untitled Pocket", and the formulas know no value, row or type of a shape
// but what the language gives every shape (`title`, `inside`, `incoming`), so a test says what the command does and nothing of
// what a plugin makes of values.

enum WireEdge {}
extension WireEdge: EdgeType {
    static let id: EdgeTypeID = "wire"
    static let summary: String? = "a link, from the shape it starts on to the shape it ends on"
}

/// Wires, which links carry.
func graphPlugin() -> Contributor {
    Contributor(id: "graph") { registrar in
        registrar.edgeType(WireEdge.self)
        registrar.edges(Link.self) { record, _, sink in
            guard let link = record.props as? Link, let from = link.from, let to = link.to else { return }
            sink.emit(WireEdge.id, from: from, to: to)
        }
    }
}

/// What a chore or a pocket is called.
enum Caption {}
extension Caption: ShapeProperty {
    static let key: PropertyKey = "caption"
    static var defaultValue: String? { nil }
    static func isNone(_ value: String) -> Bool { value.allSatisfy(\.isWhitespace) }
}

@Sendable func folded(_ text: String?) -> String? {
    guard let text else { return nil }
    let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    return line.isEmpty ? nil : line
}

/// Captions, which chores and pockets hold, and name them for queries.
func namesPlugin() -> Contributor {
    Contributor(id: "names") { registrar in
        registrar.declare(Caption.self)
        registrar.optIn(Chore.self, to: Caption.self)
        registrar.optIn(Pocket.self, to: Caption.self)
        registrar.queryNames(attribute: Caption.key.rawValue,
                             source: { kind, registry in registry.properties(for: kind).contains(Caption.key) ? .named : .none },
                             named: { folded($0[Caption.self]) },
                             derived: { _, _ in nil },
                             fold: { folded($0) })
        registrar.queryBoardNames { kind, _ in kind == Pocket.kind ? "Untitled Pocket" : nil }
    }
}

/// A function of a plugin's own: twice its number.
func doublePlugin() -> Contributor {
    Contributor(id: "double") { registrar in
        registrar.formulaFunction(FormulaFunction(name: "twice", least: 1, most: 1, gives: "its number times two") { lists in
            guard case .number(let number)? = lists.first?.first else { return .blank }
            return .number(number * 2)
        })
    }
}

/// The wire, queries, formulas and the commands.
@MainActor func commandPlugins() -> [any CanvasPlugin] {
    [ChoresPlugin(), PocketsPlugin(), LinksPlugin(), TopologyPlugin(), AutomationPlugin(), QueriesPlugin(), graphPlugin(), namesPlugin(),
     FormulasPlugin(today: { FormulaDay(year: 2026, month: 12, day: 12) }), doublePlugin(), FormulaCommandsPlugin()]
}

let unit = CGRect(x: 0, y: 0, width: 100, height: 60)

func uuid(_ n: Int) -> String { String(format: "00000000-0000-4000-8000-%012d", n) }
func id(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: uuid(n))!) }

func chore(_ id: ShapeID, caption: String? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, Chore(unit)))
    record[Caption.self] = caption
    return record
}

func pocket(_ id: ShapeID, caption: String? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, Pocket(unit)))
    record[Caption.self] = caption
    return record
}

func link(_ id: ShapeID, _ from: ShapeID, _ to: ShapeID) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, Link(from: from, to: to))) }

/// On the top board, chore 1 "Alpha", pocket 2 "Pantry" and link 3 from 1 to 2; on the pantry's board, chore 11 "Beta" and chore 12
/// "Gamma".
func shelf() -> CanvasFile {
    CanvasFile(root: CanvasDocument(shapes: [chore(id(1), caption: "Alpha"), pocket(id(2), caption: "Pantry"), link(id(3), id(1), id(2))]),
               children: [id(2): CanvasDocument(shapes: [chore(id(11), caption: "Beta"), chore(id(12), caption: "Gamma")])])
}

@MainActor func shelfHarness(_ plugins: [any CanvasPlugin] = commandPlugins(), file: CanvasFile = shelf()) throws -> EditorHarness {
    let h = try EditorHarness(plugins: plugins, file: file)
    // The turn the answers' first run is scheduled for.
    h.scheduler.advance(by: .zero)
    return h
}

// MARK: Running commands

/// A command running, and what it answered once it's done.
@MainActor final class Pending {
    var result: Result<JSON, RPCError>?
    var task: Task<Void, Never>?
}

/// Starts a command, as the command line spells it, on `h`'s board, as the app's server runs it; `input` is its standard input.
@MainActor func start(_ line: [String], on h: EditorHarness, input: String = "") throws -> Pending {
    let registry = h.editor.registry
    let spec = try require(registry.automationCommands.first { $0.name == line[0] })
    let params = try spec.params(from: Array(line.dropFirst()), standardInput: { input })
    let editor = h.editor
    let pending = Pending()
    pending.task = Task { @MainActor in
        do throws(RPCError) {
            pending.result = .success(try await registry.runAutomationCommand(spec.name, params: .object(params), editor: editor))
        } catch {
            pending.result = .failure(error)
        }
    }
    return pending
}

/// What a command started answered, the main run loop turned until it has.
@MainActor func finish(_ pending: Pending, file: StaticString = #fileID, line: UInt = #line) throws -> Result<JSON, RPCError> {
    guard spinRunLoop(until: { pending.result != nil }, timeout: 5, file: file, line: line), let result = pending.result else { throw RequireFailed() }
    return result
}

/// A command's answer, which must be one.
@MainActor func answered(_ line: [String], on h: EditorHarness, input: String = "", file: StaticString = #fileID, line number: UInt = #line) throws -> JSON {
    switch try finish(start(line, on: h, input: input), file: file, line: number) {
    case .success(let json): return json
    case .failure(let error):
        expect(false, "\(line) is refused: \(error.reason ?? "") \(error.message)", file: file, line: number)
        throw error
    }
}

/// Why a command was refused, which it must be.
@MainActor func refused(_ line: [String], on h: EditorHarness, input: String = "", file: StaticString = #fileID, line number: UInt = #line) throws -> RPCError {
    switch try finish(start(line, on: h, input: input), file: file, line: number) {
    case .success(let json):
        expect(false, "answered \(json)", file: file, line: number)
        throw RequireFailed()
    case .failure(let error): return error
    }
}

/// The ids of an answer's rows, in order.
func rowIDs(_ json: JSON) -> [String] { json["rows"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? [] }
