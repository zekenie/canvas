@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Foundation
import TestKit

// The steps a kind's history is made of (`Migration`), and what a board keeps when a newer build added
// something this one doesn't know: additions take no step, so an older build must never drop one.

/// A crate as one build has it.
private struct Cargo: BoxShapeProps {
    static let kind: ShapeKind = "crate"
    static let properties = Properties<Cargo> {
        Property("frame", \.frame).required()
        Property("label", \.label)
        Property("items", \.items)
    }
    var frame: CGRect = .zero
    var label = ""
    var items: [Item] = []

    struct Item: SchemaDefined, Equatable {
        static let properties = Properties<Item> {
            Property("id", \.id).required()
            Property("name", \.name)
        }
        var id = PartID()
        var name = ""
    }
}

/// The same crate in a newer build, at the same version: it and its items gained members.
private struct NewerCargo: BoxShapeProps {
    static let kind: ShapeKind = "crate"
    static let properties = Properties<NewerCargo> {
        Property("frame", \.frame).required()
        Property("label", \.label)
        Property("items", \.items)
        Property("note", \.note)
        Property("sealed", \.sealed)
    }
    var frame: CGRect = .zero
    var label = ""
    var items: [Item] = []
    var note: String?
    var sealed = false

    struct Item: SchemaDefined, Equatable {
        static let properties = Properties<Item> {
            Property("id", \.id).required()
            Property("name", \.name)
            Property("weight", \.weight)
            Property("fragile", \.fragile)
        }
        var id = PartID()
        var name = ""
        var weight: Double?
        var fragile = false
    }
}

/// How a crate is stacked: an added property whose value is a struct, and which a newer build added to.
private struct Stacking: SchemaDefined, Equatable {
    static let properties = Properties<Stacking> { Property("layers", \.layers) }
    var layers = 1
}

private struct NewerStacking: SchemaDefined, Equatable {
    static let properties = Properties<NewerStacking> {
        Property("layers", \.layers)
        Property("strapped", \.strapped)
    }
    var layers = 1
    var strapped: Bool?
}

private enum Stacked: ShapeProperty {
    static let key: PropertyKey = "stacked"
    static var defaultValue: Stacking? { nil }
}

private enum NewerStacked: ShapeProperty {
    static let key: PropertyKey = "stacked"
    static var defaultValue: NewerStacking? { nil }
}

private enum Yard: FileProperty {
    static let key: PropertyKey = "yard"
    static var defaultValue: Stacking { Stacking() }
}

private enum NewerYard: FileProperty {
    static let key: PropertyKey = "yard"
    static var defaultValue: NewerStacking { NewerStacking() }
}

/// A shipper, coded by hand, as a build has it: it reads past nothing a board holds without saying so.
private struct Shipper: Codable, Equatable, Sendable, SchemaDescribed {
    var name = ""

    private enum Key: String, CodingKey, CaseIterable { case name }

    init(name: String) { self.name = name }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        decoder.noteUnknownMembers(besides: Key.self)
        if let read = try? container.decode(String.self, forKey: .name) { name = read } else { decoder.noteUnread(Key.name) }
    }

    static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "properties": ["name": ["type": "string"]], "additionalProperties": false]
    }
}

private enum ShippedBy: ShapeProperty {
    static let key: PropertyKey = "shipper"
    static var defaultValue: Shipper? { nil }
}

@MainActor private func older() throws -> BoardCodec {
    BoardCodec(registry: try Registry(plugins: [Contributor(id: "crates") { r in
        r.declare(Stacked.self)
        r.declare(ShippedBy.self)
        r.declare(file: Yard.self)
        r.shape(PlainDefinition<Cargo>()) { $0.optIn(to: Stacked.self); $0.optIn(to: ShippedBy.self) }
    }]))
}

@MainActor private func newer() throws -> BoardCodec {
    BoardCodec(registry: try Registry(plugins: [Contributor(id: "crates") { r in
        r.declare(NewerStacked.self)
        r.declare(ShippedBy.self)
        r.declare(file: NewerYard.self)
        r.shape(PlainDefinition<NewerCargo>()) { $0.optIn(to: NewerStacked.self); $0.optIn(to: ShippedBy.self) }
    }]))
}

/// The crate, how it's stacked and the yard, each called something else in a later build, where each has also gone a step on.
private struct Barrel: BoxShapeProps {
    static let kind: ShapeKind = "barrel"
    static let formerly: [ShapeKind] = ["crate"]
    static let migrations: [Migration] = [.rename("label", to: "title")]
    static let properties = Properties<Barrel> {
        Property("frame", \.frame).required()
        Property("title", \.title)
        Property("items", \.items)
    }
    var frame: CGRect = .zero
    var title = ""
    var items: [Cargo.Item] = []
}

private struct Piling: SchemaDefined, Equatable {
    static let properties = Properties<Piling> { Property("rows", \.rows) }
    var rows = 1
}

private enum Piled: ShapeProperty {
    static let key: PropertyKey = "piled"
    static let formerly: [PropertyKey] = ["stacked"]
    static let migrations: [Migration] = [.rename("layers", to: "rows")]
    static var defaultValue: Piling? { nil }
}

private enum Depot: FileProperty {
    static let key: PropertyKey = "depot"
    static let formerly: [PropertyKey] = ["yard"]
    static let migrations: [Migration] = [.rename("layers", to: "rows")]
    static var defaultValue: Piling { Piling() }
}

@MainActor private func renamed() throws -> BoardCodec {
    BoardCodec(registry: try Registry(plugins: [Contributor(id: "crates") { r in
        r.declare(Piled.self)
        r.declare(file: Depot.self)
        r.shape(PlainDefinition<Barrel>()) { $0.optIn(to: Piled.self) }
    }]))
}

private func uuid(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))!) }
private let box = CGRect(x: 0, y: 0, width: 10, height: 10)

/// `json` as `steps` leave it.
private func after(_ steps: [Migration], _ json: JSONValue) throws -> JSONValue {
    var json = json
    for step in steps { try step.apply(to: &json) }
    return json
}

/// A kind with one step, for a board to run.
private struct Told: BoxShapeProps {
    static let kind: ShapeKind = "told"
    static let migrations: [Migration] = [.change("scale") { (scale: Double) in scale * 100 }]
    static let properties = Properties<Told> {
        Property("frame", \.frame)
        Property("scale", \.scale)
    }
    var frame: CGRect = .zero
    var scale = 100.0
}

@MainActor let migrationTests = Suite("Migrations", [
    test("rename moves a member to its new name, wherever it is, and leaves what hasn't it alone") {
        expectEqual(try after([.rename("name", to: "title")], ["name": "Plans", "done": true]), ["title": "Plans", "done": true])
        expectEqual(try after([.rename("name", to: "title")], ["done": true]), ["done": true])
        expectEqual(try after([.rename("columns[].onDelete", to: "onRemove")], ["columns": [["id": 1, "onDelete": "cascade"], ["id": 2]]]),
                    ["columns": [["id": 1, "onRemove": "cascade"], ["id": 2]]])
        expectEqual(try after([.rename("rows[].body.words", to: "text")], ["rows": [["body": ["words": "Order"]], ["header": "/"], 3]]),
                    ["rows": [["body": ["text": "Order"]], ["header": "/"], 3]])
        expectEqual(try after([.rename("pages.*.board", to: "on")], ["pages": ["a": ["board": "root"], "b": ["board": "x"]]]),
                    ["pages": ["a": ["on": "root"], "b": ["on": "x"]]], "the board under every name")
        expectEqual(try after([.rename("[].value", to: "hex")], [["value": "#000000"], ["value": "#FFFFFF"]]), [["hex": "#000000"], ["hex": "#FFFFFF"]],
                    "in a value that is a list")
    },
    test("remove takes a member away") {
        expectEqual(try after([.remove("checklist")], ["checklist": [["text": "Milk"]], "text": "Eggs"]), ["text": "Eggs"])
        expectEqual(try after([.remove("columns[].unread")], ["columns": [["unread": "x", "name": "id"], ["name": "total"]]]),
                    ["columns": [["name": "id"], ["name": "total"]]])
        expectEqual(try after([.remove("checklist")], ["text": "Eggs"]), ["text": "Eggs"])
    },
    test("change makes something else of a value, typed; nil takes it away; what's missing or null is left alone") {
        expectEqual(try after([.change("scale") { (scale: Double) in scale * 100 }], ["scale": 0.5]), ["scale": 50])
        expectEqual(try after([.change("scale") { (scale: Double) in scale * 100 }], ["scale": nil, "look": "pill"]), ["scale": nil, "look": "pill"])
        expectEqual(try after([.change("columns[].type") { (type: JSONValue) in type["words"] ?? type }],
                              ["columns": [["type": ["words": "uuid"]], ["type": "text"], [:]]]), ["columns": [["type": "uuid"], ["type": "text"], [:]]])
        expectEqual(try after([.change("frame") { (frame: CGRect) in frame.insetBy(dx: 1, dy: 2) }], ["frame": [[10, 20], [30, 40]]]), ["frame": [[11, 22], [28, 36]]])
        expectEqual(try after([.change("title") { (title: String) in title.allSatisfy(\.isWhitespace) ? nil : title }], ["title": "  ", "n": 1]), ["n": 1])
        expectEqual(try after([.change("tags[]") { (tag: String) in tag == "old" ? nil : tag.lowercased() }], ["tags": ["A", "old", "B"]]), ["tags": ["a", "b"]])
        expectEqual(try after([.change("look") { (look: String) in look == "pill" ? "chip" : look }], ["look": "pill"]), ["look": "chip"])
    },
    test("fill says what saved shapes hold for a member they don't have, and no more") {
        let dense: [Migration] = [.fill("dense", with: false)]
        expectEqual(try after(dense, ["a": 1]), ["a": 1, "dense": false])
        expectEqual(try after(dense, ["dense": nil]), ["dense": false], "null is missing")
        expectEqual(try after(dense, ["dense": true]), ["dense": true])
        expectEqual(try after([.fill("columns[].comment", with: "—")], ["columns": [["comment": "key"], [:]]]), ["columns": [["comment": "key"], ["comment": "—"]]])
    },
    test("a step of its own does the rest, and steps run in order") {
        let split: [Migration] = [
            Migration("first and last come from name") { person in
                let words = (person["name"]?.stringValue ?? "").split(separator: " ", maxSplits: 1).map(String.init)
                person["first"] = .string(words.first ?? "")
                person["last"] = .string(words.count > 1 ? words[1] : "")
            },
            .remove("name"),
        ]
        expectEqual(try after(split, ["name": "Ada Lovelace"]), ["first": "Ada", "last": "Lovelace"])
        expectEqual(split.map(\.name), ["first and last come from name", "remove name"])
        expectEqual([Migration.rename("a[].b", to: "c"), .change("a") { (a: String) in a }, .fill("d", with: 1)].map(\.name), ["rename a[].b to c", "change a", "fill d"])
    },
    test("a value that isn't what a step changes fails it, and the shape is kept aside as it was") {
        let codec = BoardCodec(registry: try Registry(plugins: [Contributor(id: "told") { $0.shape(PlainDefinition<Told>()) }]))
        func board(_ scale: String) -> Data {
            Data(#"{ "format": 1, "schema": { "told": 0 }, "shapes": [{ "id": "\#(uuid(1))", "index": "a0", "kind": "told", "props": { "scale": \#(scale) } }] }"#.utf8)
        }
        expectEqual(try codec.decode(board("0.5")).document.shapes.first?.typed(as: Told.self)?.props.scale, 50)
        let failed = try codec.decode(board(#""half""#))
        expectEqual(failed.report.keptAside.map(\.reason), [.unreadable("the migration “change scale” failed: scale isn't the Double it changes")])
        expectEqual(failed.document.shapes.first?.isOpaque, true)
        expect(String(decoding: try codec.encode(failed.file), as: UTF8.self).contains(#""scale" : "half""#), "written back as it was")
    },
    test("a property's or a file value's history can't hand a member over: only a kind's does") {
        enum Wrong: ShapeProperty {
            static let key: PropertyKey = "wrong"
            static var defaultValue: String? { nil }
            static let migrations: [Migration] = [.handOver("title", to: Stacked.self)]
        }
        var refused: String?
        do { _ = try Registry(plugins: [Contributor(id: "wrong") { $0.declare(Wrong.self) }]) } catch { refused = "\(error)" }
        expect(refused?.contains("property wrong (from wrong) hands a member over: only a kind does") == true, refused ?? "nothing refused")
    },
])

@MainActor let unknownMemberTests = Suite("What a newer build added", [
    test("an older build keeps aside, whole, a shape that holds a member it doesn't know, saves it as it was, and reads the rest") {
        let item = NewerCargo.Item(id: PartID(uuid(7).rawValue), name: "Bolts", weight: 2.5)
        let document = CanvasDocument(shapes: [
            AnyShapeRecord(ShapeRecord(id: uuid(1), NewerCargo(frame: box, label: "Plain"))),
            AnyShapeRecord(ShapeRecord(id: uuid(2), NewerCargo(frame: box, label: "Noted", note: "fragile"))),
            AnyShapeRecord(ShapeRecord(id: uuid(3), NewerCargo(frame: box, label: "Weighed", items: [item, NewerCargo.Item(id: PartID(uuid(8).rawValue), name: "Nuts")]))),
        ])
        let written = try newer().encode(document)
        let opened = try older().decode(written)
        expectEqual(opened.report.keptAside, [
            LoadReport.KeptShape(id: uuid(2), kind: "crate", reason: .unknownMembers(["note"])),
            LoadReport.KeptShape(id: uuid(3), kind: "crate", reason: .unknownMembers(["items[].weight"])),
        ], "only the two that hold something new, each named where it is")
        expectEqual(opened.document.shapes.map(\.isOpaque), [false, true, true])
        expectEqual(opened.document.shapes.first?.typed(as: Cargo.self)?.props.label, "Plain")

        // The older build changes the one it can use, and saves. The newer build has everything back.
        let changed = CanvasFile(root: CanvasDocument(shapes: opened.document.shapes.map { record in
            var record = record
            record.modify(as: Cargo.self) { $0.props.label = "Changed" }
            return record
        }))
        let again = try newer().decode(try older().encode(changed))
        expect(again.report.isEmpty, "\(again.report)")
        let crates = again.document.shapes.compactMap { $0.typed(as: NewerCargo.self)?.props }
        expectEqual(crates.map(\.label), ["Changed", "Noted", "Weighed"])
        expectEqual(crates.map(\.note), [nil, "fragile", nil])
        expectEqual(crates.last?.items.map(\.weight), [2.5, nil])
    },
    test("a plain flag a newer build added, which every shape has, hides only those where it's set: what's at its default isn't written") {
        let plain = NewerCargo.Item(id: PartID(uuid(7).rawValue), name: "Bolts"), marked = NewerCargo.Item(id: PartID(uuid(8).rawValue), name: "Glass", fragile: true)
        let document = CanvasDocument(shapes: [
            AnyShapeRecord(ShapeRecord(id: uuid(1), NewerCargo(frame: box, label: "Plain", items: [plain]))),
            AnyShapeRecord(ShapeRecord(id: uuid(2), NewerCargo(frame: box, label: "Sealed", sealed: true))),
            AnyShapeRecord(ShapeRecord(id: uuid(3), NewerCargo(frame: box, label: "Glass", items: [plain, marked]))),
        ])
        let written = try newer().encode(document), opened = try older().decode(written)
        expectEqual(opened.report.keptAside.map(\.reason), [.unknownMembers(["sealed"]), .unknownMembers(["items[].fragile"])])
        expectEqual(opened.document.shapes.map(\.isOpaque), [false, true, true])
        let again = try newer().decode(try older().encode(opened.document))
        expect(again.report.isEmpty, "\(again.report)")
        expectEqual(again.document, document, "everything back, the flags and the shapes without")
        let props = try require(try JSON(data: written)["shapes"]?.arrayValue?.first?["props"]?.objectValue)
        expectEqual(props.keys.sorted(), ["frame", "items", "label"])
        expectEqual(props["items"]?.arrayValue?.first?.objectValue?.keys.sorted(), ["id", "name"], "inside a list too")
    },
    test("in an added value, or a file's, only that value is kept aside, and it's read again once the build knows it") {
        var crate = ShapeRecord(id: uuid(1), NewerCargo(frame: box, label: "Stacked"))
        crate[NewerStacked.self] = NewerStacking(layers: 3, strapped: true)
        var made = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(crate)]))
        made[NewerYard.self] = NewerStacking(layers: 9, strapped: false)
        let opened = try older().decode(try newer().encode(made))
        expect(opened.report.keptAside.isEmpty, "the shape is usable")
        expectEqual(opened.report.keptValues.map(\.reason), [.unknownMembers(["strapped"])])
        expectEqual(opened.report.keptFileValues, [LoadReport.KeptFileValue(key: "yard", reason: .unknownMembers(["strapped"]))])
        let record = try require(opened.document.shapes.first)
        expectEqual(record.typed(as: Cargo.self)?.props.label, "Stacked")
        expectEqual(record[Stacked.self], nil)
        // Saved and opened by the older build again, they're still aside: kept, tried, and not read past.
        let twice = try older().decode(try older().encode(opened.file))
        expectEqual(twice.report, opened.report)
        let again = try newer().decode(try older().encode(twice.file))
        expect(again.report.isEmpty, "\(again.report)")
        expectEqual(again.document.shapes.first?[NewerStacked.self], NewerStacking(layers: 3, strapped: true))
        expectEqual(again.file[NewerYard.self], NewerStacking(layers: 9, strapped: false))
    },
    test("a type coded by hand keeps what it doesn't know, or can't read, the same way") {
        func board(_ shipper: String) -> Data {
            Data("""
                { "format": 3, "versions": { "kinds": { "crate": 0 }, "added": { "shipper": 0 } }, "shapes": [
                  { "id": "\(uuid(1))", "index": "a0", "kind": "crate", "props": { "frame": [[0, 0], [10, 10]] }, "added": { "shipper": \(shipper) } }] }
                """.utf8)
        }
        expect(try older().decode(board(#"{ "name": "Acme" }"#)).report.isEmpty)
        expectEqual(try older().decode(board(#"{ "name": "Acme", "port": "Hull" }"#)).report.keptValues.map(\.reason), [.unknownMembers(["port"])])
        let unread = try older().decode(board(#"{ "name": ["Acme", "Ltd"] }"#))
        expectEqual(unread.report.keptValues.map(\.reason), [.unknownMembers(["name"])])
        expect(String(decoding: try older().encode(unread.file), as: UTF8.self).contains(#""Ltd""#), "written back as it was")
    },
    test("a member left behind at an older version is noticed too, after the steps") {
        let codec = BoardCodec(registry: try Registry(plugins: [Contributor(id: "told") { $0.shape(PlainDefinition<Told>()) }]))
        let data = Data(#"{ "format": 1, "schema": { "told": 0 }, "shapes": [{ "id": "\#(uuid(1))", "index": "a0", "kind": "told", "props": { "scale": 1, "look": "pill" } }] }"#.utf8)
        expectEqual(try codec.decode(data).report.keptAside.map(\.reason), [.unknownMembers(["look"])])
    },
    test("a kind, an added property and a file's, each called something else now, read what boards hold under the name they had, and save it under the one they have") {
        var crate = ShapeRecord(id: uuid(1), Cargo(frame: box, label: "Bolts"))
        crate[Stacked.self] = Stacking(layers: 3)
        var made = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(crate)]))
        made[Yard.self] = Stacking(layers: 9)
        let opened = try renamed().decode(try older().encode(made))
        expect(opened.report.isEmpty, "\(opened.report)")
        let barrel = try require(opened.document.shapes.first)
        expectEqual(barrel.typed(as: Barrel.self)?.props.title, "Bolts", "a step of its own after the name")
        expectEqual(barrel[Piled.self], Piling(rows: 3))
        expectEqual(opened.file[Depot.self], Piling(rows: 9))

        let saved = try JSON(data: try renamed().encode(opened.file)), shape = saved["shapes"]?.arrayValue?.first
        expectEqual(shape?["kind"], "barrel")
        expectEqual(shape?["added"]?.objectValue?.keys.sorted(), ["piled"])
        expectEqual(saved["values"]?.objectValue?.keys.sorted(), ["depot"])
        expectEqual(saved["versions"], ["kinds": ["barrel": 1], "added": ["piled": 1]])
        expectEqual(try renamed().decode(JSONEncoder().encode(saved)).file, opened.file)
    },
    test("under the name it had, what can't be used is kept as it was, what a board kept is taken back, and today's name wins over it") {
        func board(_ props: String, _ more: String) -> Data {
            Data("""
                { "format": 3, "versions": { "kinds": { "crate": 0 }, "added": { "stacked": 0, "piled": 1 } }, "shapes": [
                  { "id": "\(uuid(1))", "index": "a0", "kind": "crate", "props": { "frame": [[0, 0], [10, 10]]\(props) }\(more) }] }
                """.utf8)
        }
        let codec = try renamed(), aside = try codec.decode(board(#", "cover": "tin""#, ""))
        expectEqual(aside.report.keptAside, [LoadReport.KeptShape(id: uuid(1), kind: "crate", reason: .unknownMembers(["cover"]))])
        let again = try JSON(data: try codec.encode(aside.file))["shapes"]?.arrayValue?.first
        expectEqual(again?["kind"], "crate", "for a build that knows it so")
        expectEqual(again?["v"], 0)

        let kept = try codec.decode(board("", #", "kept": { "stacked": { "v": 0, "value": { "layers": 4 } } }"#))
        expect(kept.report.isEmpty, "\(kept.report)")
        expectEqual(kept.document.shapes.first?[Piled.self], Piling(rows: 4))

        let both = try codec.decode(board("", #", "added": { "stacked": { "layers": 4 }, "piled": { "rows": 5 } }"#))
        expectEqual(both.document.shapes.first?[Piled.self], Piling(rows: 5))
        expectEqual(both.report.keptValues.map(\.key), ["stacked"])
    },
    test("a copy of a shape's properties under the names they had reads too, and no two things share a name") {
        let record = try renamed().decodeRecord(properties: ["frame": [[0, 0], [10, 10]], "label": "Bolts", "stacked": ["layers": 3]], kind: "crate", version: 0, added: [:])
        expectEqual(record.kind, "barrel")
        expectEqual(record.typed(as: Barrel.self)?.props.title, "Bolts")
        expectEqual(record[Piled.self], Piling(rows: 3))
        // A member that was the kind's own then is handed over by its own step, whatever a property was called.
        struct Bale: BoxShapeProps {
            static let kind: ShapeKind = "bale"
            static let migrations: [Migration] = [.change("stacked") { (layers: Double) in ["rows": .number(layers)] as JSONValue }, .handOver("stacked", to: Piled.self, version: 1)]
            static let properties = Properties<Bale> { Property("frame", \.frame).required() }
            var frame: CGRect = .zero
        }
        let bales = BoardCodec(registry: try Registry(plugins: [Contributor(id: "bales") { r in
            r.declare(Piled.self)
            r.shape(PlainDefinition<Bale>()) { $0.optIn(to: Piled.self) }
        }]))
        expectEqual(try bales.decodeRecord(properties: ["frame": [[0, 0], [10, 10]], "stacked": 4], kind: "bale", version: 0, added: [:])[Piled.self], Piling(rows: 4))
        expectThrows(RegistryError.invalid(point: "Shapes", reason: "barrel was called crate, which something here is called now")) {
            _ = try Registry(plugins: [Contributor(id: "both") { $0.shape(PlainDefinition<Barrel>()); $0.shape(PlainDefinition<Cargo>()) }])
        }
    },
    test("JSON that's no board's is read as it was: a member no one knows is past, not refused") {
        let crate = try JSONDecoder().decode(Cargo.self, from: Data(#"{ "frame": [[0, 0], [1, 1]], "label": "Typed", "note": "x" }"#.utf8))
        expectEqual(crate.label, "Typed")
    },
])
