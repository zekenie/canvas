import Adornments
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import Foundation
import Keyboard
import Selection
import SlashCommands
import TestKit
import Titles

// Titles written to a property of the kind's own (`title(writtenTo:)`): which thing the shape stands for, so `canvas draw` writes
// it there, a board has one shape of a name whatever its case, and saying it again updates that one where it is.

struct TicketName: Hashable, Sendable, Codable, SchemaDescribed {
    var text: String
    static let pattern = #"^[A-Za-z0-9-]+/[A-Za-z0-9._-]+#[1-9][0-9]*$"#
    init?(_ text: String) {
        guard text.range(of: Self.pattern, options: .regularExpression) != nil else { return nil }
        self.text = text
    }
    init() { text = "" }
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer(), text = try container.decode(String.self)
        if text.isEmpty { self.init(); return }
        guard let name = TicketName(text) else { throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a ticket (owner/repo#number)") }
        self = name
    }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "string", "pattern": .string("^$|" + pattern)] }
}

struct Ticket: BoxShapeProps {
    static let kind: ShapeKind = "ticket"
    static let properties = Properties<Ticket>(title: "Ticket") {
        Property("frame", \.frame).required()
        Property("number", \.number).description("Which one.")
        Property("headline", \.headline).description("Its title.")
    }
    var frame: CGRect = .zero
    var number = TicketName()
    var headline = ""
}
struct TicketDefinition {}
extension TicketDefinition: ShapeDefinition { func render(_ shape: ShapeRecord<Ticket>, in context: RenderContext) {} }
extension TicketDefinition: BoardOwning {}

struct Pen: BoxShapeProps {
    static let kind: ShapeKind = "pen"
    static let properties = Properties<Pen> { Property("frame", \.frame).required() }
    var frame: CGRect = .zero
}
struct PenDefinition {}
extension PenDefinition: ShapeDefinition { func render(_ shape: ShapeRecord<Pen>, in context: RenderContext) {} }
extension PenDefinition: ShapeContaining {}

@MainActor private func ticketEditor() throws -> CanvasEditor {
    let tickets = Contributor(id: "tickets") { registrar in
        registrar.shape(TicketDefinition()) { ticket in
            ticket.tool(label: "Ticket", systemImage: "circle", placing: ticket.placement(size: CGSize(width: 300, height: 100)) { Ticket() })
            ticket.title(writtenTo: "number", contents: false) { $0.props.number.text.isEmpty ? nil : $0.props.number.text }
        }
        registrar.shape(PenDefinition()) { pen in
            pen.tool(label: "Pen", systemImage: "circle", placing: pen.placement(size: CGSize(width: 400, height: 600)) { Pen() })
            pen.title(contents: false)
        }
    }
    let editor = CanvasEditor(registry: try Registry(plugins: [KeyboardPlugin(), SelectionPlugin(), DrawPlugin(), FixturesPlugin(), CardsPlugin(), TilesPlugin(),
                                                               AdornmentsPlugin(), SlashCommandsPlugin(), TitlesPlugin(), fixtureTitles(tilesNamed: false), tickets,
                                                               TitleNamesPlugin()] as [any CanvasPlugin]))
    editor.viewportDidResize(to: CGSize(width: 1600, height: 1200))
    return editor
}

/// Two frames, "To review" and "Later", and `acme/shop#431` in the first.
@MainActor private func boardWithATicket() throws -> (CanvasEditor, ShapeID) {
    let editor = try ticketEditor()
    _ = try drawn("pen \"To review\" size: 400x600\npen \"Later\" right of \"To review\" size: 400x600", on: editor)
    _ = try drawn(#"ticket "acme/shop#431" in "To review" headline: "Add refunds""#, on: editor)
    return (editor, try require(shape(called: "acme/shop#431", in: editor)).id)
}

@MainActor private func holder(of id: ShapeID, in editor: CanvasEditor) -> String? {
    editor.document[id]?.container.flatMap { editor.document[$0] }.flatMap { editor.registry.title(of: $0) }
}

@MainActor private func tickets(in editor: CanvasEditor) -> [AnyShapeRecord] { editor.document.shapes.filter { $0.kind == Ticket.kind } }

private func warnings(_ result: JSON) -> [String] { result["warnings"]?.arrayValue?.compactMap { $0["message"]?.stringValue } ?? [] }

@MainActor let writtenTitleTests = Suite("Titles written to a property of the kind's own", [
    test("the title is written to the kind's property, and saying it again changes nothing and warns of nothing") {
        let (editor, id) = try boardWithATicket()
        expectEqual(editor.document[id]?.typed(as: Ticket.self)?.props.number.text, "acme/shop#431")
        expectEqual(holder(of: id, in: editor), "To review")
        let again = try drawn(#"ticket "acme/shop#431" in "To review""#, on: editor)
        expectEqual(again["changes"]?.arrayValue?.first?["did"], "unchanged")
        expectEqual(warnings(again), [])
    },
    test("said in another container, it's updated where it is, with a warning") {
        let (editor, id) = try boardWithATicket()
        let frame = editor.document[id]?.box
        let result = try drawn(#"ticket "acme/shop#431" in "Later" headline: "Refunds""#, on: editor)
        expectEqual(tickets(in: editor).count, 1)
        expectEqual(editor.document[id]?.typed(as: Ticket.self)?.props.headline, "Refunds")
        expectEqual(editor.document[id]?.box, frame)
        expectEqual(holder(of: id, in: editor), "To review")
        expectEqual(warnings(result), [#""acme/shop#431" is on the board already, so it stays where it is, not in "Later""#])
    },
    test("placed against another anchor it stays, with a warning; against one that holds where it is, nothing to say") {
        let (editor, id) = try boardWithATicket()
        let frame = editor.document[id]?.box
        let elsewhere = try drawn(#"ticket "acme/shop#431" right of "Later""#, on: editor)
        expectEqual(editor.document[id]?.box, frame)
        expectEqual(warnings(elsewhere), [#""acme/shop#431" is on the board already, so it stays where it is, not right of "Later""#])
        expectEqual(warnings(try drawn(#"ticket "acme/shop#431" left of "Later""#, on: editor)), [])
        expectEqual(editor.document[id]?.box, frame)
    },
    test("a path through another container says the same shape") {
        let (editor, id) = try boardWithATicket()
        let result = try drawn(#"ticket "Later" > "acme/shop#431""#, on: editor)
        expectEqual(tickets(in: editor).map(\.id), [id])
        expectEqual(warnings(result), [#""acme/shop#431" is on the board already, so it stays where it is, not in "Later""#])
    },
    test("a name is the same whatever its case, in statements, in, edges and anchors") {
        let (editor, id) = try boardWithATicket()
        _ = try drawn(#"ticket "ACME/Shop#431" headline: "Loud""#, on: editor)
        expectEqual(tickets(in: editor).map(\.id), [id])
        expectEqual(editor.document[id]?.typed(as: Ticket.self)?.props.number.text, "acme/shop#431")
        _ = try drawn(#"card "orders" in "Acme/Shop#431""#, on: editor)
        expectEqual(editor.file[BoardID(owner: id)].shapes.count, 1)
        _ = try drawn(#"card "beside" below "ACME/SHOP#431""#, on: editor)
        expect(shape(called: "beside", in: editor) != nil)
        _ = try drawn(#"delete "Acme/Shop#431""#, on: editor)
        expectEqual(tickets(in: editor).count, 0)
    },
    test("one script's two spellings of a new name are one shape, written twice") {
        let editor = try ticketEditor()
        let error = try refused("ticket \"acme/shop#1\"\nticket \"Acme/Shop#1\"", on: editor)
        expectEqual(error["reason"], "duplicate")
        _ = try drawn("ticket \"acme/shop#2\"\ncard \"note\" right of \"ACME/shop#2\"", on: editor)
        expectEqual(tickets(in: editor).count, 1)
    },
    test("a shape of another kind with the name, holding it, is no second statement of it") {
        let editor = try ticketEditor()
        _ = try drawn("pen \"acme/shop#1\" size: 400x600\nticket \"acme/shop#1\" in \"acme/shop#1\"", on: editor)
        expectEqual(tickets(in: editor).count, 1)
        expectEqual(editor.document.shapes.count, 2)
    },
    test("only these kinds match without case") {
        let editor = try ticketEditor()
        _ = try drawn(#"card "Orders""#, on: editor)
        _ = try drawn(#"card "orders""#, on: editor)
        expectEqual(editor.document.shapes.count, 2)
    },
    test("another board's shape of the name is no obstacle") {
        let (editor, id) = try boardWithATicket()
        _ = try drawn(#"ticket "acme/shop#432""#, on: editor)
        let other = try require(shape(called: "acme/shop#432", in: editor)).id
        _ = try drawn(#"ticket "acme/shop#431" in "acme/shop#432""#, on: editor)
        let inside = editor.file[BoardID(owner: other)].shapes
        expectEqual(inside.count, 1)
        expect(inside.first?.id != id)
    },
    test("no near-title warning for another number") {
        let (editor, _) = try boardWithATicket()
        expectEqual(warnings(try drawn(#"ticket "acme/shop#432""#, on: editor)), [])
    },
    test("a statement with no title is refused, saying what the title is") {
        let editor = try ticketEditor()
        let error = try refused("ticket", on: editor)
        expectEqual(error["message"], "a ticket needs a title, which is its number")
        expectEqual(error["hint"], #"write ticket "…". Which one."#)
    },
    test("a title the property can't hold is refused with the schema's words, naming the line") {
        let editor = try ticketEditor()
        let error = try refused("card \"a\"\nticket \"the refunds one\"", on: editor)
        expectEqual(error["line"], 2)
        expect(error["message"]?.stringValue?.contains("isn't a ticket (owner/repo#number)") == true, "\(error)")
        expect(error["message"]?.stringValue?.contains(#"number: "the refunds one""#) == true, "\(error)")
        expectEqual(editor.document.shapes.count, 0)
    },
    test("two of one name on the board (a person's ⌘D) are refused as any two are, unless in says which") {
        let (editor, id) = try boardWithATicket()
        let later = try require(shape(called: "Later", in: editor))
        let copy = try require(editor.document[id])
        let inside = try require(later.box).insetBy(dx: 40, dy: 40).origin
        editor.transact("Duplicate") { transaction in
            var second = copy.copy(as: ShapeID())
            second.box?.origin = inside
            transaction.insert(second)
            transaction.setContainer(second.id, to: later.id)
        }
        expectEqual(tickets(in: editor).count, 2)
        expectEqual(try refused(#"ticket "acme/shop#431""#, on: editor)["reason"], "ambiguous_title")
        _ = try drawn(#"ticket "acme/shop#431" in "Later" headline: "The copy""#, on: editor)
        let headlines = tickets(in: editor).map { $0.typed(as: Ticket.self)?.props.headline }
        expectEqual(headlines, ["Add refunds", "The copy"])
    },
])
