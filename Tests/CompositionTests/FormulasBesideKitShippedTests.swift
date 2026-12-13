import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Connections
import Engineering
import Formulas
import Geometry
import LanguageModels
import Selection
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types

// Formulas and the engineering kit, where the two meet, shipped: a line on a titled channel (`writes`) that holds values says both on
// its one pill; a key's stretch over a card fades with the board in a formula's light.

private let writing = #"""
    api "orders API" server: "api.shop.dev/v1 bearer" endpoints: "POST /orders"
    table "orders" right of "orders API" (gap: 360) columns: "id uuid pk\ntotal_cents int"
    edge "orders API"."POST /orders" -> "orders" channel: writes
    """#

@MainActor private func arrow(_ editor: CanvasEditor) throws -> AnyShapeRecord { try require(editor.document.shapes.first { $0.kind == Arrow.kind }) }

/// What leads the label of the board's one arrow.
@MainActor private func leads(_ editor: CanvasEditor) throws -> [AdornmentFrame] {
    let pills: Set<AdornmentID> = [.of(ChannelPill.self), .of(ValuesPill.self), .of(RelationshipPill.self), .of(RelationshipOfferPill.self)]
    return editor.adornmentFrames(of: try arrow(editor).id).filter { pills.contains($0.adornment) }
}

@MainActor let formulasBesideKitTests = Suite("Formulas beside the engineering kit, shipped", [
    test("a line on a titled channel says the channel's word and then its value, on one pill as long as both; the next value goes on that pill; selected, or with nothing to say, the word alone") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(writing)
        let editor = desk.editor
        let bare = try leads(editor)
        expectEqual(bare.map(\.adornment), [.of(ChannelPill.self)])
        expectEqual(bare.first?.label.text, "writes")
        expectEqual(editor.formulaPlaces(of: try arrow(editor)).first { $0.content == .new }?.rect, bare.first?.rect, "where the first value goes")
        _ = try desk.draw(#"edge "orders API"."POST /orders" -> "orders" channel: writes fieldValues: {"qty": 3, "kind": "new"} formulas: {"twice": "qty * 2"}"#)
        let said = try require(try leads(editor).first), word = try require(bare.first)
        expectEqual(try leads(editor).count, 1, "one pill")
        expectEqual(said.label.text, "writes")
        expect(said.label.tint == word.label.tint, "in the channel's color")
        expectEqual(said.parts.map(\.spoken), ["twice, 6, worked out", "2 more"])
        expect(said.parts.allSatisfy { said.rect.contains($0.rect) }, "on the pill: \(said.parts.map(\.rect)) in \(said.rect)")
        expectClose(said.textRect.width, word.rect.width, within: 0.5)
        expect(try require(said.parts.first).rect.minX >= said.rect.minX + word.rect.width - 14, "after the word")
        editor.selectedShapeIDs = [try arrow(editor).id]
        expectEqual(try leads(editor).map(\.parts.count), [2], "selected too")
        editor.selectedShapeIDs = []
        _ = try desk.draw(#"edge "orders API"."POST /orders" -> "orders" channel: writes fieldValues: null formulas: {"twice": null}"#)
        expectEqual(try leads(editor).map(\.adornment), [.of(ChannelPill.self)], "with none left, its word alone")
        expectEqual(try leads(editor).first?.rect, word.rect)
    },
    test("a key's stretch over a card between its tables fades with the board where a light dims it") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let dim = Dim(), scheduler = ManualScheduler()
        let plugins = ShippedPlugins.plugins(pasteboard: pasteboard, model: ScriptedLanguageModel()) + [Contributor(id: "dimmer") { $0.outlines { _ in Outlines(dim: dim.dim) } }]
        let editor = CanvasEditor(registry: try Registry(plugins: plugins), document: CanvasDocument(), scheduler: scheduler)
        _ = try drawnInProcess(#"""
            table "customers" columns: "id uuid pk\nname text"
            table "between" right of "customers" (gap: 80) columns: "a text\nb text\nc text\nd text"
            table "orders" right of "between" (gap: 80) columns: "id uuid pk\ncustomer_id uuid"
            edge "orders".customer_id -> "customers".id via: none
            """#, on: editor)
        let key = try require(editor.document.shapes.first { $0.kind == Arrow.kind }), card = try require(editor.document.shapes.first { $0[TitleProperty.self] == "between" })
        let frames = editor.document.shapes.compactMap { editor.shapeContext.frame(of: $0) }, all = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
        let size = CGSize(width: all.width + 80, height: all.height + 80)
        editor.viewportDidResize(to: size)
        editor.camera = Camera(origin: CGPoint(x: all.minX - 40, y: all.minY - 40), zoom: 1)
        // A dim waits for the camera to rest.
        scheduler.advance(by: .seconds(1))
        let over = editor.camera.toView(try require(editor.shapeContext.frame(of: card)).insetBy(dx: 60, dy: 0))
        // How much darker the darkest of the stretch is than the card, down the middle of it: the line alone changes between the two pictures.
        @MainActor func stretch(_ picture: NSBitmapImageRep, _ bare: NSBitmapImageRep) -> Int {
            stride(from: over.minY, to: over.maxY, by: 1).map { y in
                let at = CGPoint(x: over.midX, y: y)
                return zip(pixel(bare, at: at), pixel(picture, at: at)).map { $0 - $1 }.prefix(3).max() ?? 0
            }.max() ?? 0
        }
        @MainActor func pictures() -> (with: NSBitmapImageRep, without: NSBitmapImageRep) {
            let with = renderBitmap(editor, size: size)
            editor.transact { $0.delete([key.id]) }
            let without = renderBitmap(editor, size: size)
            editor.undo()
            return (with, without)
        }
        let lit = pictures(), full = stretch(lit.with, lit.without)
        expect(full > 40, "the line is drawn over the card: \(full)")
        dim.dim = Dimming(focus: [:], dimsAdornments: true)
        let faded = pictures(), faint = stretch(faded.with, faded.without)
        expect(faint < full * 2 / 3, "and fades with it: \(faint) of \(full)")
    },
])

@MainActor private final class Dim { var dim: Dimming? }
