import Canvas
import Engineering
import Foundation
import TestKit
import Types

// A type's fields as lines (`FieldGrammar`), the types they say as JSON Schema (`TypeExpression`), and the two kept saying one thing
// (`TypeCardSchema`): pure, no editor. The card's look, its typing and its ways in are CompositionTests' (`TypeCardShippedTests`).

/// Lines as people write fields, in the languages they do, and what each is printed as.
private let corpus: [(line: String, printed: String)] = [
    ("total", "total"),
    ("total number", "total number"),
    ("total: number", "total number"),
    ("note?: string;", "note? string"),
    ("note: String?", "note? String"),
    ("copies?: number = 3,", "copies? number = 3"),
    ("delay number >= 0 <= 900 = 20", "delay number ≥ 0 ≤ 900 = 20"),
    ("limit number ≥1 ≤5", "limit number ≥ 1 ≤ 5"),
    ("size int > 0", "size int > 0"),
    ("readonly id: string", "readonly id: string"),
    ("private final String name;", "private final name: String"),
    ("let count: Int = 0", "let count: Int = 0"),
    ("tags string[]", "tags string[]"),
    ("extra: Record<string, unknown>", "extra Record<string, unknown>"),
    ("kind: \"plain\" | \"fancy\" = \"plain\"", "kind \"plain\" | \"fancy\" = \"plain\""),
    ("on: (order: Order) => void", "on (order: Order) => void"),
    ("address.city string", "address.city string"),
    ("\"post code\": string", "\"post code\" string"),
    ("'post code' string", "\"post code\" string"),
    ("content-type string", "content-type string"),
    ("made Date = now()", "made Date = now()"),
    ("link string = \"https://example.com//a\"", "link string = \"https://example.com//a\""),
    ("\"open\"", "\"open\""),
    ("| 'open'", "\"open\""),
    ("404", "404"),
    ("\"Issue # 5\"", "\"Issue # 5\""),
    ("'a // b' string", "\"a // b\" string"),
    ("= Cat | Dog", "= Cat | Dog"),
    ("= int >= 0", "= int ≥ 0"),
    ("= string <= 80 = \"none\"", "= string ≤ 80 = \"none\""),
    ("= (order: Order) => void", "= (order: Order) => void"),
    ("// An order as placed", "// An order as placed"),
    ("/** An order as placed */", "// An order as placed"),
]

private func field(_ line: String) -> TypeField { FieldGrammar.read(line) ?? TypeField(name: "nothing read") }
private func fields(_ lines: String) -> [TypeField] { FieldGrammar.read(lines: lines) }
private func printed(_ rows: [TypeField]) -> [String] { rows.map(FieldGrammar.written) }
private func json(_ text: String) throws -> SchemaValue { SchemaValue(try JSONReader.read(text)) }
private func schema(_ lines: String, onto held: SchemaValue? = nil) -> SchemaValue { TypeCardSchema.written(fields(lines), onto: held) }
private func rows(_ schema: SchemaValue, held: [TypeField] = []) -> [String] { printed(TypeCardSchema.rows(of: schema, held: held) { _ in "Order" }) }

@MainActor let fieldGrammarTests = Suite("Field grammar", [
    test("a line is read however a language writes a field, printed one way, and reads back the same") {
        for (line, expected) in corpus {
            let row = field(line)
            expectEqual(FieldGrammar.print(row), expected, line)
            expectEqual(FieldGrammar.read(expected, id: row.id), row, "\(expected) reads back otherwise")
        }
        expectEqual(FieldGrammar.read("   "), nil)
    },
    test("a line says each part: what's optional, its limits, its default and, after //, what it's for") {
        let row = field("readonly copies?: number >= 1 <= 5 = 3 // how many to print")
        expectEqual([row.modifiers, row.name, row.type, row.limits, row.default ?? "", row.summary], ["readonly", "copies", "number", "≥ 1 ≤ 5", "3", "how many to print"])
        expect(row.optional && row.isField)
        expect(field("\"open\"").isValue && field("404").isValue && field("= Cat").isAlias && field("// words").isNote)
        expect(!field("\"post code\" string").isValue)
        expectEqual(field("\"Issue # 5\" // the last").summary, "the last")
    },
    test("a field of a field is under it by its name, however the lines come, and called there by what is left") {
        let rows = fields("id uuid\naddress object\n.city string\n.geo object\naddress.geo.lat number\ntotal number")
        expectEqual(rows.map(\.name), ["id", "address", "address.city", "address.geo", "address.geo.lat", "total"])
        let places = FieldGrammar.places(of: rows)
        expectEqual(places.map(\.depth), [0, 0, 1, 1, 2, 0])
        expectEqual(places.map(\.name), ["id", "address", "city", "geo", "lat", "total"])
        expectEqual(FieldGrammar.places(of: fields("a.b.c string")).map(\.name), ["a.b.c"], "one whose parent isn't there is whole")
    },
    test("a declaration pasted is its fields, those in braces under theirs, and the words over each what it's for") {
        let rows = fields("""
        /** An order as placed */
        export interface Order {
          /** Never reused */
          readonly id: string;
          address?: {
            city: string;
            geo: {
              lat: number;
            };
          };
          lines: {
            sku: string;
          }[];
          total: number;
        }
        """)
        expectEqual(printed(rows), ["// An order as placed", "readonly id: string // Never reused", "address? object", "address.city string", "address.geo object", "address.geo.lat number",
                                    "lines object[]", "lines.sku string", "total number"])
    },
    test("an enum pasted is its values, a union what it may be, and a declaration on one line its fields") {
        let values = ["\"open\"", "\"paid\""]
        expectEqual(printed(fields("enum Status {\n  case open\n  case paid\n}")), values)
        expectEqual(printed(fields("enum Status: String { case open, paid }")), values)
        expectEqual(printed(fields("export enum Status {\n  /** Not yet */\n  Open = \"open\",\n  Paid = 'paid', // all of it\n}")), ["\"open\" // Not yet", "\"paid\" // all of it"])
        expectEqual(printed(fields("public enum Status {\n  OPEN(\"o\"), PAID(\"p\");\n  String label() {\n    return code;\n  }\n}")), ["\"OPEN\"", "\"PAID\""])
        expectEqual(printed(fields("type Status = \"open\" | \"paid\";")), values)
        expectEqual(printed(fields("export type Status =\n  | \"open\"\n  | \"paid\";")), values)
        expectEqual(printed(fields("type Pet =\n  | Cat\n  | Dog;")), ["= Cat | Dog"])
        expectEqual(printed(fields("export type Money = number;")), ["= number"])
        expectEqual(printed(fields("interface Point { x: number; y?: { z: string } }")), ["x number", "y? { z: string }"])
        expectEqual(printed(fields("type Point = { x: number, y: number };")), ["x number", "y number"])
        expectEqual(printed(fields("type Point = {\n  x: number;\n};")), ["x number"])
        expectEqual(printed(fields("struct Point { let x: Int; var y: Int? }")), ["let x: Int", "var y?: Int"])
        // Fields called by the words that declare one.
        expectEqual(printed(fields("type Kind = \"a\"\nclass string\nrecord object")), ["type Kind = \"a\"", "class string", "record object"])
        expectEqual(printed(fields("type \"a\" | \"b\" = \"a\"")), ["type \"a\" | \"b\" = \"a\""])
    },
    test("words over a field with fields of its own say what it's for, a list of them too") {
        expectEqual(printed(fields("interface A {\n  /** Where it goes */\n  address: {\n    city: string;\n  }[];\n}")), ["address object[] // Where it goes", "address.city string"])
    },
    test("lines marked as a diff's are; a removed and an added line of a name are one, changed") {
        let rows = fields("- total number\n+ total Money\n+ paid boolean")
        expectEqual(rows.map(\.diff), [.modified, .added])
        expectEqual(rows[0].was, "total number")
        expectEqual(rows[0].type, "Money")
    },
])

@MainActor let typeCardSchemaTests = Suite("A type's schema", [
    test("a type's words are the schema that says them, in any language's, and the schema's words read as the same") {
        let said: [(words: String, schema: String)] = [
            ("string", #"{"type":"string"}"#), ("int", #"{"type":"integer"}"#), ("Boolean", #"{"type":"boolean"}"#), ("unknown", "{}"),
            ("uuid", #"{"type":"string","format":"uuid"}"#), ("Date", #"{"type":"string","format":"date-time"}"#), ("date", #"{"type":"string","format":"date"}"#),
            ("string[]", #"{"type":"array","items":{"type":"string"}}"#), ("[]string", #"{"type":"array","items":{"type":"string"}}"#),
            ("[String]", #"{"type":"array","items":{"type":"string"}}"#), ("List[str]", #"{"type":"array","items":{"type":"string"}}"#),
            ("Set<string>", #"{"type":"array","items":{"type":"string"},"uniqueItems":true}"#),
            ("Record<string, number>", #"{"type":"object","additionalProperties":{"type":"number"}}"#), ("map[string]number", #"{"type":"object","additionalProperties":{"type":"number"}}"#),
            ("[String: Int]", #"{"type":"object","additionalProperties":{"type":"integer"}}"#),
            ("\"a\" | \"b\"", #"{"type":"string","enum":["a","b"]}"#), ("1 | 2", #"{"type":"integer","enum":[1,2]}"#), ("'a'", #"{"const":"a"}"#),
            ("string | null", #"{"type":["string","null"]}"#), ("Optional[int]", #"{"type":["integer","null"]}"#), ("string | number", #"{"anyOf":[{"type":"string"},{"type":"number"}]}"#),
            ("(string | number)[]", #"{"type":"array","items":{"anyOf":[{"type":"string"},{"type":"number"}]}}"#),
            ("{ city: string; zip?: int }", #"{"type":"object","properties":{"city":{"type":"string"},"zip":{"type":"integer"}},"required":["city"]}"#),
            ("[string, number]", #"{"type":"array","prefixItems":[{"type":"string"},{"type":"number"}]}"#),
            ("Money", ##"{"$comment":"Money"}"##), ("Page<Order>", ##"{"$comment":"Page<Order>"}"##), ("(a) => void", ##"{"$comment":"(a) => void"}"##),
        ]
        for (words, expected) in said {
            let schema = SchemaValue.object(TypeExpression.members(of: words, names: []))
            expectEqual(schema, try json(expected), words)
            let back = TypeExpression.words(of: schema) { _ in nil }.words
            expectEqual(SchemaValue.object(TypeExpression.members(of: back, names: [])), schema, "\(words) came back \(back)")
        }
    },
    test("a type of the file a field names is a reference to it, by its name now where the schema is read") {
        let order = ShapeID()
        let row = TypeField(name: "lines", type: "Ordr[] | null", names: [TypeRef("Ordr", shape: order)])
        let schema = TypeCardSchema.written([row], onto: nil)
        expect(schema.pretty.contains(SchemaReferences.uri(of: order)))
        let read = TypeCardSchema.rows(of: schema) { $0 == order ? "Order" : nil }
        expectEqual(read.map(\.names), [[TypeRef("Order", shape: order)]])
        expect(read[0].type.contains("Order[]"), read[0].type)
        expectEqual(TypeExpression.names(in: "Map<string, Order | Order Line>", known: ["Order Line"]).count, 2)
        expectEqual(TypeExpression.names(in: "{ city: string; at: Place }").count, 1, "a member's name is none")
    },
    test("fields say required, limits by what they are of, defaults, and what each is for; the first words what the type is") {
        expectEqual(schema("// An order\ntotal number ≥ 0 = 0 // in cents\nname? string ≤ 80 = \"none\"\ntags string[] ≤ 5\nmade Date = now()"), try json(#"""
        {"type":"object","properties":{
          "total":{"type":"number","minimum":0,"default":0,"description":"in cents"},
          "name":{"type":"string","maxLength":80,"default":"none"},
          "tags":{"type":"array","items":{"type":"string"},"maxItems":5},
          "made":{"type":"string","format":"date-time"}},
         "required":["total","tags","made"],"description":"An order"}
        """#))
        expectEqual(schema("address? object\n.city string\nlines object[]\n.sku string"), try json(#"""
        {"type":"object","properties":{
          "address":{"type":"object","properties":{"city":{"type":"string"}},"required":["city"]},
          "lines":{"type":"array","items":{"type":"object","properties":{"sku":{"type":"string"}},"required":["sku"]}}},
         "required":["lines"]}
        """#))
        expectEqual(schema("\"open\"\n\"paid\""), try json(#"{"type":"string","enum":["open","paid"]}"#))
        expectEqual(schema("= string | number"), try json(#"{"anyOf":[{"type":"string"},{"type":"number"}]}"#))
        expectEqual(schema(""), try json(#"{"type":"object","properties":{}}"#))
    },
    test("a schema reads as the fields it says, and those write it as it was") {
        for text in [
            #"{"type":"object","description":"An order","properties":{"id":{"type":"string","format":"uuid"},"note":{"type":"string","pattern":"^a","examples":["ab"]},"at":{"type":"object","properties":{"lat":{"type":"number","minimum":-90}}}},"required":["id"],"additionalProperties":false}"#,
            #"{"title":"Order","type":"object","properties":{"$title":"name","name":{"type":"string","description":"What\nit is"},"kind":{"oneOf":[{"type":"string"},{"type":"null"}]},"404":{},"post code":{}},"required":["name","404"]}"#,
            #"{"type":"string","enum":["open","paid"],"x-of":"orders"}"#,
            #"{"type":"string","enum":["open","paid"],"default":"open"}"#,
            #"{"type":"integer","exclusiveMinimum":0,"default":1,"examples":[1250]}"#,
            #"{"anyOf":[{"type":"string"},{"type":"integer"}]}"#,
            #"{"type":"object","additionalProperties":{"type":"number"}}"#,
        ] {
            let schema = try json(text), read = TypeCardSchema.rows(of: schema) { _ in nil }
            expectEqual(TypeCardSchema.written(read, before: read, onto: schema), schema, text)
            expectEqual(TypeCardSchema.rows(of: schema, held: read) { _ in nil }, read, "read again, the same rows: \(text)")
            for row in read { expectEqual(FieldGrammar.read(FieldGrammar.print(row), id: row.id)?.isField, row.isField, FieldGrammar.print(row)) }
        }
        expectEqual(rows(try json(#"{"type":"object","properties":{"at":{"type":"object","properties":{"lat":{"type":"number","minimum":-90}}},"404":{}}}"#)),
                    ["at? object", "at.lat? number ≥ -90", "404?"])
    },
    test("a field renamed or typed again keeps what only the schema says of it, and the rest is as it was") {
        let held = try json(#"{"type":"object","properties":{"code":{"type":"string","pattern":"^a","description":"The code"},"at":{"type":"object","properties":{"lat":{"type":"number","multipleOf":2}}}},"required":["code"]}"#)
        let before = TypeCardSchema.rows(of: held) { _ in nil }
        var now = before
        now[0].name = "sku"
        now[1].name = "place"
        now[2].name = "place.lat"
        now[2].type = "int"
        expectEqual(TypeCardSchema.written(now, before: before, onto: held), try json(
            #"{"type":"object","properties":{"sku":{"type":"string","pattern":"^a","description":"The code"},"place":{"type":"object","properties":{"lat":{"type":"integer","multipleOf":2}}}},"required":["sku"]}"#))
    },
    test("a schema written over its fields keeps each one's id and mark, its words where they say the same, and what no schema says in its place") {
        var held = fields("// An order\nid int\n// money\ntotal Money\nmade Date = now()")
        held[1].diff = .added
        var schema = TypeCardSchema.written(held, onto: nil)
        expectEqual(TypeCardSchema.rows(of: schema, held: held) { _ in nil }, held)
        schema = try json(schema.pretty.replacingOccurrences(of: "\"id\"", with: "\"key\"").replacingOccurrences(of: "An order", with: "A sale"))
        let read = TypeCardSchema.rows(of: schema, held: held) { _ in nil }
        expectEqual(printed(read), ["// A sale", "key int", "// money", "total Money", "made Date = now()"])
        expectEqual(read.map(\.id), held.map(\.id), "one name gone and one come is the field renamed")
        expectEqual(read[1].diff, .added)
    },
    test("an enum that may be null or true too is one line, and keeps its values when a row is written") {
        for (text, said) in [(#"{"type":["string","null"],"enum":["a","b",null]}"#, "= \"a\" | \"b\" | null"), (#"{"enum":["auto",true,false]}"#, "= \"auto\" | true | false")] {
            let schema = try json(text), read = TypeCardSchema.rows(of: schema) { _ in nil }
            expectEqual(printed(read), [said])
            expectEqual(TypeCardSchema.written(read, before: read, onto: schema), schema)
            expectEqual(TypeCardSchema.written([TypeField(name: "", note: "Words")] + read, before: read, onto: schema)["enum"], schema["enum"])
        }
    },
    test("a line no schema says stays when the schema is written, and none is there twice") {
        let alone = fields("="), list = TypeCardSchema.rows(of: try json(#"{"type":"array","items":{"type":"string"}}"#), held: alone) { _ in nil }
        expectEqual(printed(list), ["= string[]"])
        expectEqual(list.map(\.id), alone.map(\.id))
        let mixed = fields("id int\n\"open\"\n= Cat\ntotal int")
        let renamed = try json(TypeCardSchema.written(mixed, onto: nil).pretty.replacingOccurrences(of: "total", with: "sum"))
        let read = TypeCardSchema.rows(of: renamed, held: mixed) { _ in nil }
        expectEqual(printed(read), ["id int", "\"open\"", "= Cat", "sum int"])
        expectEqual(read.map(\.id), mixed.map(\.id))
        expectEqual(printed(TypeCardSchema.rows(of: try json(#"{"type":"string","enum":["paid"]}"#), held: mixed) { _ in nil }), ["\"paid\""])
    },
    test("two types a field names that are called the same, or by nothing yet, are two") {
        let one = ShapeID(), two = ShapeID()
        let schema = TypeCardSchema.written([TypeField(name: "pet", type: "Cat | Dog", names: [TypeRef("Cat", shape: one), TypeRef("Dog", shape: two)])], onto: nil)
        var read = TypeCardSchema.rows(of: schema) { _ in nil }
        expectEqual(read[0].names.map(\.shape), [one, two])
        read[0].default = "null"
        expectEqual(TypeCardSchema.written(read, onto: nil)["properties"]?["pet"]?["anyOf"], schema["properties"]?["pet"]?["anyOf"])
    },
])
