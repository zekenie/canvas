import Foundation
import SkillTesting
import TestKit

// The lint (scripts/lint.py), run on small checkouts the tests write: each rule finds its mistake at its line, and nothing in a
// comment, a string or a file the rule allows. That this repository passes is the build's to say: build.sh runs it first.

@MainActor let lintTests = Suite("lint: each rule finds its mistake at its line, and only there", [
    test("a checkout that keeps the rules passes, whatever its comments and strings say; --quiet says nothing of it") {
        let kept = [
            "Sources/Kit/Kit.swift": #"""
            /* Task.sleep(for: .zero) /* nested */ NSPasteboard.general */
            // NSLog("a key"), and lineSubtracting
            let said = "NSPasteboard.general \(name("Task.sleep")) asyncAfter", more = """
            print("here")
            """
            final class Keeper: Codable {}
            extension Keeper: EditorService {}
            public enum Plain: ExtensionPoint { static var owner: PluginID { .kit } }
            struct Row { func print(_ row: Row) -> String { "" } }
            extension Row { var line: String { print(self) } }

            """#,
            "Sources/Canvas/Editor/Scheduler.swift": "func wait() async { try? await Task.sleep(for: .zero) }\n",
            "Sources/Clipboard/Clipboard.swift": "let board = NSPasteboard.general\n",
            "Sources/CanvasCLI/main.swift": "print(\"done\")\n",
            ".claude/skills/canvas-digest/tool/lib/geom.mjs": "// not Math.sin\nexport const half = (x) => Math.sqrt(x) / 2;\n",
            ".claude/skills/canvas-digest/tool/test/geom.mjs": "same(sind(1), Math.sin(1));\n",
            "docs/topics/kit.md": "# Kit\n\n## The check on a note's rows (`Kit.swift`)\n\n<a id=\"here\"></a>[up](#kit), [rows](#the-check-on-a-notes-rows-kitswift),\n"
                + "[here](#here), [card](../../.claude/rules/kit.md#kit), `[code](nowhere.md)`, [a row](shape:ID)\n\n"
                + "```\n[fenced](nowhere.md)\n```\n\n| " + String(repeating: "a table's row ", count: 20) + "|\n",
        ]
        let passed = try lint(kept)
        expectFound(passed, [])
        expect(passed.output.hasPrefix("lint passed: "), passed.output)
        expectEqual(try lint(kept, arguments: ["--quiet"]).output, "")
    },
    test("in the code: a timer, the person's pasteboard, a log, a print, lineSubtracting, and the digest tool's engine-made numbers") {
        let result = try lint([
            "Sources/Kit/Timers.swift": "import AppKit\nfunc a() async { try? await Task.sleep(for: .zero) }\nlet b = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in }\n",
            "Sources/Kit/Later.swift": "\nDispatchQueue.main.asyncAfter(deadline: .now()) {}\n",
            "Sources/Kit/Board.swift": "let text = \"\\(1)\"; let board = NSPasteboard.general\n",
            "Tests/KitTests/BoardTests.swift": "let plugin = ClipboardPlugin(pasteboard: .general)\n",
            "Sources/Kit/Log.swift": "func a() {\n    NSLog(\"%@\", key)\n    print(key)\n}\nlet log = Logger(subsystem: \"a\", category: \"b\")\n",
            "Examples/Cut/Cut.swift": "let cut = path.lineSubtracting(other)\n",
            ".claude/skills/canvas-digest/tool/lib/turn.mjs": "const a = 1;\nconst b = Math.sin(a), c = names.sort((x, y) => x.localeCompare(y));\n",
        ])
        expectFound(result, [
            ".claude/skills/canvas-digest/tool/lib/turn.mjs:2: comes out another way in another engine",
            "Examples/Cut/Cut.swift:1: Core Graphics' lineSubtracting",
            "Sources/Kit/Board.swift:1: the person's own pasteboard",
            "Sources/Kit/Later.swift:2: a timer of its own",
            "Sources/Kit/Log.swift:2: a log",
            "Sources/Kit/Log.swift:3: print",
            "Sources/Kit/Log.swift:5: a log",
            "Sources/Kit/Timers.swift:2: a timer of its own",
            "Sources/Kit/Timers.swift:3: a timer of its own",
            "Tests/KitTests/BoardTests.swift:1: the person's own pasteboard",
        ])
    },
    test("a conformance on the declaration: the protocols named, what refines them, and an extension point that implements check or summary") {
        let result = try lint([
            "Sources/Canvas/Capabilities.swift": "public protocol Editable: ShapeDefinition {}\npublic protocol Typed<A>: Sendable, Editable where A: Equatable {}\n",
            "Sources/Kit/Kinds.swift": """
            @MainActor
            public final class Service:
                EditorService {}
            struct Note: Typed {}
            enum Point: KeyedExtensionPoint {
                enum Inner { static func summary() {} }
                static func check(_ registry: Registry) throws {}
            }
            enum Quiet: ExtensionPoint { static var owner: PluginID { .kit } }
            struct Box<Content: Tool>: Codable {}

            """,
        ])
        expectFound(result, [
            "Sources/Kit/Kinds.swift:2: Service conforms to EditorService in its own declaration",
            "Sources/Kit/Kinds.swift:4: Note conforms to Typed in its own declaration",
            "Sources/Kit/Kinds.swift:5: Point conforms to KeyedExtensionPoint in its own declaration",
        ])
    },
    test("in the docs: a link to nothing, a fence left open, a line and a card too long, a path that matches nothing, a card with no paths, a source with no card") {
        let long = String(repeating: "word ", count: 33)
        let result = try lint([
            ".claude/rules/kit.md": "---\npaths:\n  - \"Sources/Kit/**\"\n  - \"Tests/GoneTests/**\"\n---\n\n# Kit\n\n" + String(repeating: "⌘ rule. ", count: 320) + "\n",
            ".claude/rules/loose.md": "# Loose\n",
            "Sources/Kit/Kit.swift": "let kit = 1\n",
            "Sources/Other/Other.swift": "let one = 1\n",
            "docs/topics/kit.md": "# Kit\n\n[gone](gone.md) and [no heading](#rows)\n\(long)\n\n```\nnever closed\n\n## Rows\n",
        ])
        expectFound(result, [
            ".claude/rules/kit.md:1: a card of 2,566 characters without its paths, over 2,500",
            ".claude/rules/kit.md:4: the path Tests/GoneTests/** matches no file",
            ".claude/rules/loose.md:1: a card with no paths",
            "Sources/Other/Other.swift:1: no card's paths match it",
            "docs/topics/kit.md:3: a link to #rows, and docs/topics/kit.md has no heading or anchor of that name",
            "docs/topics/kit.md:3: a link to gone.md, and there is no docs/topics/gone.md",
            "docs/topics/kit.md:4: a line of 165 characters, over 160",
            "docs/topics/kit.md:6: a code fence that never closes",
        ])
    },
    test("CLAUDE.md: its length, a card its map doesn't name, and a name in it with no card; a line before the map, a link and a sentence are no names") {
        let kept = [
            "CLAUDE.md": "# App\n\n- build: not the map's\n\n## Map\n\n**Core**\n- kit: what a kit is\n- [notes](docs/notes.md): a page\n- Lines have no card: see kit.\n",
            ".claude/rules/kit.md": "---\npaths:\n  - \"Sources/Kit/**\"\n---\n\n# Kit\n",
            "Sources/Kit/Kit.swift": "let kit = 1\n",
            "docs/notes.md": "# Notes\n",
        ]
        expectFound(try lint(kept), [])
        var gone = kept
        gone["CLAUDE.md"] = "# App\n\n## Map\n\n- kits: what a kit is\n" + String(repeating: "⌘ rule. ", count: 2200)
        expectFound(try lint(gone), [
            ".claude/rules/kit.md:1: a card the map in CLAUDE.md doesn't name",
            "CLAUDE.md:1: 17,637 characters, over 17,000",
            "CLAUDE.md:5: the map names kits, and there is no .claude/rules/kits.md",
        ])
    },
    test("a card's paths however YAML writes them, with braces too; three backticks round words on a line are no fence") {
        let kept = [
            ".claude/rules/one.md": "---\npaths: [\"Sources/One/**\", 'Tests/One{Tests,Bench}/**']\n---\n# One\n\n```canvas draw``` draws: [two](two.md).\n",
            ".claude/rules/two.md": "---\ndescription: Two\npaths:\n  - 'Sources/Two/*.{swift,md}'\n  - Sources/Three/Three.swift  # the third\n---\n# Two\n",
            "Sources/One/One.swift": "let one = 1\n", "Tests/OneBench/Bench.swift": "let bench = 1\n",
            "Sources/Two/Two.swift": "let two = 2\n", "Sources/Three/Three.swift": "let three = 3\n",
        ]
        expectFound(try lint(kept), [])
        var gone = kept
        gone[".claude/rules/one.md"] = "---\npaths: [\"Sources/One/**\", 'Tests/Gone/**']\n---\n# One\n\n```canvas draw``` draws: [three](three.md).\n"
        gone[".claude/rules/two.md"] = "---\npaths:\n  - 'Sources/Two/*.{swift,md}'\n  - Sources/Three/*.{md,mjs}\n---\n# Two\n"
        expectFound(try lint(gone), [
            ".claude/rules/one.md:2: the path Tests/Gone/** matches no file",
            ".claude/rules/one.md:6: a link to three.md",
            ".claude/rules/two.md:4: the path Sources/Three/*.{md,mjs} matches no file",
            "Sources/Three/Three.swift:1: no card's paths match it",
        ])
    },
    test("the commit that lands: its Session: trailer names a record it holds") {
        let folder = try checkout(["history/sessions/one/transcript.md": "# One\n"])
        defer { try? FileManager.default.removeItem(at: folder) }
        @MainActor func landing(_ message: String, _ expected: [String], line: Int = #line) throws {
            try git(folder, ["commit", "-q", "--allow-empty", "-m", message])
            var result = try runLint(in: folder, ["--landing"])
            // Each begins with the commit's short hash.
            result.found = result.found.map { String($0.drop { $0 != " " }.dropFirst()) }
            expectFound(result, expected, line: line)
        }
        try landing("Why\n\nSession: history/sessions/one/\nCo-Authored-By: T <t@example.com>", [])
        try landing("None\n\nCo-Authored-By: T <t@example.com>", ["None: no Session"])
        try landing("Two\n\nSession: history/sessions/one/\nSession: history/sessions/two/", ["Two: Session: history/sessions/two/ names a record that isn't in the commit (no transcript.md)"])
        try landing("File\n\nSession: history/sessions/one.md", ["File: Session: history/sessions/one.md isn't a record, history/sessions/<record>/"])
    },
])

/// What the lint said of a checkout: a line for each problem, sorted.
private struct Linted {
    let status: Int32
    let output: String
    var found: [String]
}

/// Each problem found begins as `expected` says, in order, and there are no others; it fails if there are any, and only then.
@MainActor private func expectFound(_ result: Linted, _ expected: [String], line: Int = #line) {
    let agrees = result.found.count == expected.count && zip(result.found, expected).allSatisfy { $0.hasPrefix($1) }
    expect(agrees, "line \(line): found\n\(result.found.joined(separator: "\n"))\nexpected\n\(expected.joined(separator: "\n"))")
    expectEqual(result.status, expected.isEmpty ? 0 : 1)
}

/// A checkout of `files`, all of them added: with a card for every source, unless `files` has cards of its own.
@MainActor private func checkout(_ files: [String: String]) throws -> URL {
    let folder = try scratchFolder("lint")
    var files = files
    if !files.keys.contains(where: { $0.hasPrefix(".claude/rules/") }) {
        files[".claude/rules/kit.md"] = "---\npaths:\n  - \"**/*.swift\"\n---\n\n# Kit\n"
        files["Sources/Kit/Empty.swift"] = "\n"
    }
    for (path, text) in files { try write(text, to: folder.appendingPathComponent(path)) }
    try git(folder, ["init", "-q"])
    try git(folder, ["add", "-A"])
    return folder
}

@MainActor private func lint(_ files: [String: String], arguments: [String] = []) throws -> Linted {
    let folder = try checkout(files)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try runLint(in: folder, arguments)
}

@MainActor private func runLint(in folder: URL, _ arguments: [String]) throws -> Linted {
    let script = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("scripts/lint.py")
    let done = try run(URL(fileURLWithPath: "/bin/sh"), ["-c", "cd \"$0\" && exec \"$@\"", folder.path, python, "-s", "-B", script.path] + arguments)
    return Linted(status: done.status, output: done.output,
                  found: done.error.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("lint: ") })
}
