import CanvasRPC
import Foundation
import TestKit

/// A command whose params are one of each kind of value, as an app would describe them (its point
/// and size as the core's schemas write them).
let sample = CommandSpec(
    name: "create", summary: "Put a shape on a board.", discussion: "It goes in the middle of the view.", scope: .board,
    params: [
        "type": "object",
        "properties": [
            "kind": ["type": "string", "description": "The kind."],
            "at": ["$ref": "#/$defs/core.point", "description": "Where its middle goes."],
            "size": ["$ref": "#/$defs/core.size"],
            "set": ["type": "array", "items": ["type": "string"], "x-value-name": "name=value", "description": "A property."],
            "props": ["type": "object"],
            "count": ["type": "integer"],
            "scale": ["type": "number", "default": 1],
            "startArrowhead": ["type": "boolean"],
            "status": ["type": "string", "oneOf": [["const": "todo", "title": "To do"], ["const": "done", "title": "Done"]]],
        ],
        "required": ["kind"],
        "additionalProperties": false,
        "$defs": [
            "core.point": ["description": "[x, y]", "type": "array", "prefixItems": [["type": "number"], ["type": "number"]], "items": false, "minItems": 2],
            "core.size": ["description": "[width, height]", "type": "array", "prefixItems": [["type": "number"], ["type": "number"]], "items": false, "minItems": 2],
        ],
    ],
    positionals: ["kind"],
    examples: [CommandExample("canvas create note --at 10,20", "A note at (10, 20).")])

/// A command that reads a script: text, which standard input may give (`x-stdin`).
let scripted = CommandSpec(
    name: "draw", summary: "Draw.", scope: .board,
    params: [
        "type": "object",
        "properties": [
            "script": ["type": "string", "x-stdin": true, "x-value-name": "script", "description": "What to draw, one statement a line."],
            "note": ["type": "string"],
        ],
        "required": ["script"],
    ],
    positionals: ["script"])

@MainActor func parse(_ arguments: [String], input: String = "") throws(ArgumentError) -> [String: JSON] {
    try sample.params(from: arguments, standardInput: { input })
}

@MainActor func parseError(_ arguments: [String]) -> ArgumentError? {
    do throws(ArgumentError) {
        _ = try parse(arguments)
        return nil
    } catch {
        return error
    }
}

@MainActor let argumentTests = Suite("Arguments", [
    test("each value is written as its schema says: text, numbers, a point, a flag, a list, JSON, a choice") {
        let params = try parse(["note", "--at", "10,-20.5", "--size=200, 100", "--set", "text=Hi", "--set", "title=T", "--props", #"{"a": 1}"#,
                                "--count", "3", "--start-arrowhead", "--status", "done", "--board", "2"])
        expectEqual(JSON.object(params), [
            "kind": "note", "at": [10, -20.5], "size": [200, 100], "set": ["text=Hi", "title=T"], "props": ["a": 1], "count": 3,
            "startArrowhead": true, "status": "done", "board": "2",
        ])
    },
    test("a flag is on, off with --no-, or says which; a camelCase option may be typed either way") {
        expectEqual(try parse(["n", "--no-start-arrowhead"])["startArrowhead"], false)
        expectEqual(try parse(["n", "--start-arrowhead=false"])["startArrowhead"], false)
        expectEqual(try parse(["n", "--startArrowhead"])["startArrowhead"], true)
        expectEqual(try parse(["n", "--scale", "2.5"])["scale"], 2.5)
    },
    test("a point may be JSON; a positional may come after the options, or be given by name") {
        expectEqual(try parse(["--at", "[1, 2]", "note"]), ["kind": "note", "at": [1, 2]])
        expectEqual(try parse(["--kind", "note"]), ["kind": "note"])
    },
    test("an optional positional before a required one takes a word only when there is one to spare") {
        let command = CommandSpec(name: "calculate", summary: "Calculate.", scope: .board,
                                  params: ["type": "object", "properties": ["query": ["type": "string"], "formula": ["type": "string"]], "required": ["formula"]],
                                  positionals: ["query", "formula"])
        expectEqual(try command.params(from: ["1 + 1"]), ["formula": "1 + 1"])
        expectEqual(try command.params(from: ["chore", "1 + 1"]), ["query": "chore", "formula": "1 + 1"])
        expectEqual(try command.params(from: ["--formula", "1", "chore"]), ["query": "chore", "formula": "1"], "one named leaves the word to the other")
        expectEqual(command.usage(), "canvas calculate [<query>] <formula> [--board <board>]")
        do throws(ArgumentError) {
            _ = try command.params(from: ["a", "b", "c"])
            expect(false, "a third word is refused")
        } catch {
            expectEqual(error.message, "calculate doesn't take c")
        }
    },
    test("-- ends the options, so a value may start with them") {
        expectEqual(try parse(["--", "--odd"]), ["kind": "--odd"])
    },
    test("JSON given as - is read from standard input") {
        expectEqual(try parse(["n", "--props", "-"], input: #"{"b": [true]}"#)["props"], ["b": [true]])
    },
    test("text whose schema says x-stdin is read from standard input when it's given as -, by position or by name; other text is as typed") {
        let script = "box \"A\"\nbox \"B\" right of \"A\"\n"
        let arguments = scripted.arguments
        expectEqual(arguments.map(\.readsStandardInput), [true, false, false])
        expectEqual(try scripted.params(from: ["-"], standardInput: { script }), ["script": .string(script)])
        expectEqual(try scripted.params(from: ["--script", "-", "--note", "-"], standardInput: { script }),
                    ["script": .string(script), "note": "-"], "a note's - is a note")
        expectEqual(try scripted.params(from: [#"box "A""#], standardInput: { throw ArgumentError("read") }), ["script": #"box "A""#],
                    "standard input is read only for -")
        do throws(ArgumentError) {
            _ = try scripted.params(from: ["-"], standardInput: { throw CocoaError(.fileReadUnknown) })
            expect(false, "it read nothing")
        } catch {
            expect(error.message.hasPrefix("<script>: standard input couldn't be read"), error.message)
        }
    },
    test("standard input is read by one argument: a second - is refused, and not read as nothing") {
        let schema: JSON = ["type": "object", "properties": ["query": ["type": "string", "x-stdin": true], "formula": ["type": "string", "x-stdin": true]], "required": ["formula"]]
        let two = CommandSpec(name: "calculate", summary: "Work a formula out.", scope: .board, params: schema, positionals: ["query", "formula"])
        expectEqual(try two.params(from: ["-", "a"], standardInput: { "note" }), ["query": "note", "formula": "a"])
        do throws(ArgumentError) {
            _ = try two.params(from: ["-", "-"], standardInput: { "note" })
            expect(false, "both read it")
        } catch {
            expectEqual(error.message, "<formula>: standard input couldn't be read: another argument has read it")
        }
    },
    test("help writes a value standard input can give as <name>|-, and says so") {
        expectEqual(scripted.usage(), "canvas draw <script>|- [--note <note>] [--board <board>]")
        let help = scripted.help()
        expect(help.contains("Arguments:\n  <script>|-"), help)
        expect(help.contains("What to draw, one statement a line. Given as -, it's read from standard input."), help)
        do throws(ArgumentError) {
            _ = try scripted.params(from: [], standardInput: { "" })
            expect(false, "it took no script")
        } catch {
            expectEqual(error.message, "draw needs <script>|-")
        }
    },
    test("arguments that don't spell the params say what's wrong, and what would help") {
        expectEqual(parseError([])?.message, "create needs <kind>")
        expectEqual(parseError([])?.hint, "Usage: \(sample.usage())")
        let unknown = parseError(["n", "--st", "x"])
        expectEqual(unknown?.message, "create has no option --st")
        expectEqual(unknown?.hint, "Did you mean --set?")
        expectEqual(parseError(["n", "--at", "1"])?.message, "--at is 2 numbers, as x,y, not 1")
        expectEqual(parseError(["n", "--at", "1,x"])?.message, "--at is 2 numbers, as x,y, not 1,x")
        expectEqual(parseError(["n", "--count", "1.5"])?.message, "--count is a whole number, not 1.5")
        expectEqual(parseError(["n", "--scale", "big"])?.message, "--scale is a number, not big")
        let choice = parseError(["n", "--status", "don"])
        expectEqual(choice?.message, "--status is one of todo, done, not don")
        expectEqual(choice?.hint, "Did you mean done?")
        expectEqual(parseError(["n", "--at", "1,2", "--at", "3,4"])?.message, "--at is given twice")
        expectEqual(parseError(["n", "m"])?.message, "create doesn't take m")
        expectEqual(parseError(["n", "--props", "{nope"])?.message, "--props takes JSON, which '{nope' isn't")
        expectEqual(parseError(["n", "--at"])?.message, "--at needs a value: <x,y>")
        expectEqual(parseError(["n", "--start-arrowhead=maybe"])?.message, "--start-arrowhead is on or off: true or false, not maybe")
    },
    test("a board command that works with none too says --board's default is the board in front, if any; the member is written only when true, and an older description has none") {
        let optional = CommandSpec(name: "peek", summary: "Look.", scope: .board, boardOptional: true)
        let required = CommandSpec(name: "poke", summary: "Poke.", scope: .board)
        expectEqual(optional.boardOptional, true)
        expectEqual(required.boardOptional, nil, "a command that needs its board says nothing")
        // Help wraps its lines: read it as one.
        func flat(_ spec: CommandSpec) -> String { spec.help().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        expect(flat(optional).contains("Default: the board in front, if any."), optional.help())
        expect(flat(required).contains("Default: the board in front."), required.help())
        expect(!flat(required).contains("if any"), required.help())
        let written = try JSON(encoding: optional).compactText
        expect(written.contains(#""boardOptional":true"#), written)
        expect(!(try JSON(encoding: required).compactText).contains("boardOptional"))
        expectEqual(try JSON(text: written).decode(CommandSpec.self), optional)
        let older = try JSON(text: #"{"name": "poke", "summary": "Poke.", "scope": "board", "params": {"type": "object"}, "positionals": [], "examples": []}"#)
        expectEqual(try older.decode(CommandSpec.self).boardOptional, nil, "absent decodes as nil")
        var described = optional
        described.scope = .app
        expect(!described.arguments.contains { $0.name == "board" }, "an app command takes none")
    },
    test("an app command takes no --board") {
        var app = sample
        app.scope = .app
        do throws(ArgumentError) {
            _ = try app.params(from: ["n", "--board", "1"], standardInput: { "" })
            expect(false, "it took --board")
        } catch {
            expectEqual(error.message, "create has no option --board")
        }
    },
    test("usage and help come from the schema: value names, choices, defaults, what repeats, examples") {
        expectEqual(sample.usage(), "canvas create <kind> [--at <x,y>] [--count <number>] [--props <json>] [--scale <number>] "
            + "[--set <name=value>]... [--size <width,height>] [--start-arrowhead] [--status <todo|done>] [--board <board>]")
        let help = sample.help()
        expect(help.hasPrefix("Put a shape on a board.\n\nUsage: canvas create <kind>"), help)
        expect(help.contains("It goes in the middle of the view."), help)
        expect(help.contains("Arguments:\n  <kind>"), help)
        expect(help.contains("--at <x,y>"), help)
        expect(help.contains("Where its middle goes."), help)
        expect(help.contains("--scale <number>"), help)
        expect(help.contains("Default: 1."), help)
        expect(help.contains("A property. Repeatable."), help)
        expect(help.contains("Examples:\n  canvas create note --at 10,20\n      A note at (10, 20)."), help)
        expect(help.contains("--board <board>"), help)
    },
    test("a param whose choices say what each is has them listed on their own, a line each, and is refused anything else") {
        let marked = CommandSpec(name: "mark", summary: "Mark a shape.", scope: .app, params: [
            "type": "object",
            "properties": [
                "look": ["type": "string", "description": "How it is marked.", "default": "ring", "oneOf": [
                    ["const": "ring", "title": "Ring", "description": "A line round it. Take it for a card."],
                    ["const": "glow", "title": "Glow", "description": "Light from under it. Take it for a frame."],
                ]],
                "size": ["type": "string", "oneOf": [["const": "small", "title": "Small"], ["const": "large", "title": "Large"]]],
            ],
        ])
        expectEqual(marked.usage(), "canvas mark [--look <ring|glow>] [--size <small|large>]")
        let help = marked.help()
        expect(help.contains("--look is one of:\n  ring      A line round it. Take it for a card.\n  glow      Light from under it. Take it for a frame."), help)
        expect(!help.contains("--size is one of"), "nothing is said of these: \(help)")
        do throws(ArgumentError) {
            _ = try marked.params(from: ["--look", "rnig"], standardInput: { "" })
            expect(false, "it took a look there isn't")
        } catch {
            expectEqual(error.message, "--look is one of ring, glow, not rnig")
            expectEqual(error.hint, "Did you mean ring?")
        }
    },
])
