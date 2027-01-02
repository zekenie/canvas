import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import LanguageModels
import Mentions
import Queries
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// A file of the live evaluation (scripts/query-prompts, QueryLiveTests), for a board a minute old: three notes with a
// few words each and a fourth just made a type, whose schema is the starter (an object with no fields), which nothing
// is of yet. `stickies` has the type untitled, as `/is-a type` leaves it, so the model is told of no type at all (no
// `<fields>`, no `<instances>`); `titled-stickies` has it called Chore. Fixed ids, `00000000-0000-4000-8000-0000000B00NN`.

/// The board of a few stickies: its shapes' ids, and the file (`file(in:typeTitled:)`).
@MainActor
enum QueryStickiesBoard {
    /// `…B00NN`: the file's id for `nn`.
    static func id(_ nn: UInt8) -> ShapeID {
        ShapeID(UUID(uuidString: String(format: "00000000-0000-4000-8000-0000000B00%02X", nn))!)
    }

    static let milk = id(0x01), plants = id(0x02), dentist = id(0x03), type = id(0x04)

    /// The file: the three notes, then the type, in a row on the top board.
    static func file(in registry: Registry, typeTitled title: String? = nil) -> CanvasFile {
        func note(_ id: ShapeID, _ place: Int, _ text: String) -> ShapeRecord<StickyNote> {
            let origin = CGPoint(x: 80 + place * 320, y: 80)
            return ShapeRecord(id: id, StickyNote(frame: CGRect(origin: origin, size: StickyNote.defaultSize), text: MentionText(plain: text)))
        }
        var made = note(type, 3, "")
        made[TypeSchemaProperty.self] = SchemaText(TypeSchemaProperty.starter)
        if let title { made[TitleProperty.self] = title }
        return CanvasFile(root: CanvasDocument(shapes: [
            AnyShapeRecord(note(milk, 0, "buy milk")), AnyShapeRecord(note(plants, 1, "water the plants")),
            AnyShapeRecord(note(dentist, 2, "call the dentist")), AnyShapeRecord(made),
        ]))
    }
}

@MainActor let queryStickiesBoardTests = Suite("Query stickies board", [
    test("the stickies board: three plain notes and a type with no fields, titled or not, which :not([schema]) tells apart") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try ShippedPlugins.registry(pasteboard: pasteboard, model: ScriptedLanguageModel())
        typealias S = QueryStickiesBoard
        for title in [nil, "Chore"] {
            let h = EditorHarness { CanvasEditor(registry: registry, file: S.file(in: registry, typeTitled: title), scheduler: $0) }
            let queries = try require(h.editor.queries)
            @MainActor func ids(_ query: String) throws -> Set<ShapeID> {
                Set(try awaitResult { try await queries.run(QueryRequest(query, limit: QueryRequest.every, properties: .none)) }.rows.map(\.id))
            }
            expectEqual(try ids("sticky-note"), [S.milk, S.plants, S.dentist, S.type])
            expectEqual(try ids("sticky-note[schema]"), [S.type], "a type with no fields yet is a type")
            expectEqual(try ids("sticky-note:not([schema])"), [S.milk, S.plants, S.dentist])
            // Of no type is another question: the type is of none either.
            expectEqual(try ids("sticky-note:not(:is-a(*))"), [S.milk, S.plants, S.dentist, S.type])
        }
    },
])
