import AppKit
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import DrawScript
import Engineering
import Foundation
import Highlights
import LanguageModels
import QueryLanguage
import ShippedTesting
import TestKit
import Topology

// The canvas skill (.claude/skills/canvas) teaches agents `canvas draw` and `canvas query` by
// example, so its examples must run: each file's blocks, in order, through `canvas` as built,
// against the app's command server, on a board of the file's own: a fresh one in a 1440 × 900
// window, or, for a file whose first line is `<!-- board: query-story -->`, the story file every
// query example is about (`QueryStory`), as the app opens it, in the same view (and `<!-- board:
// reference-story -->`, the story of reference/references.md, `QueryReferenceStory`). A block tagged
// `draw` runs for real and must succeed, pushing nothing aside (an example says where things go);
// one tagged `draw-error` runs as a dry run and must fail, with the reason its first line names
// (`// reason: <reason>`), changing nothing. A block tagged `query` is a query, run as the skill
// has an agent run one (`canvas query - --board <n>`, the block on standard input), and must answer
// exactly what its first line, a comment, says: `/* matches: "Title", (kind) */`, the shapes it
// lists, in order (an untitled one by its kind in brackets, nothing after the colon for none), or
// `/* count: N */`; one tagged `query-error` must be refused with the reason its first line names
// (`/* reason: <reason> */`). A query block leaves the board as it was: the same file, no more
// edited, and no step to undo. A block tagged `calculate` is a formula, run as `canvas calculate` runs one (`-`, the block's lines after its
// comments on standard input): its leading comments may say which shapes (`/* query: "Acme" */`), and what it answers, `/* answer: 48.5 */`
// for a formula that reads no shape, or `/* answers: "Acme" 48.5, "Globex" 80 */`, each shape's title and its answer; one tagged
// `calculate-error` must be refused with `/* reason: <reason> */`. A calculate block, like a query, changes nothing. A page's leading comment lines may also say `<!-- setup: take-out-endpoint -->` (`skillSetups`: a state
// no statement draws, made on its fresh board first). A page whose first line is `<!-- ids: <sample>, <sample> -->` writes ids as a reader
// sees them in its blocks, ids a block cannot know before the board is drawn (a shape with no title is named by its
// id): each sample stands for the id of the same row of the last query that answered that many (`SampleIDs`).
// SKILL_DUMP=1 prints what each example said, for checking the prose around it.

/// Where the skill is, from the repository's root (where tests run).
let skillFolder = ".claude/skills/canvas"

/// A fenced example in a skill file.
struct SkillExample {
    /// The command it's for: its fence's tag, less `-error`.
    enum Command: String {
        case draw
        case query
        case calculate
    }

    let file: String
    /// The line its fence opens on.
    let line: Int
    let command: Command
    let fails: Bool
    let script: String

    /// What its leading comments say as `name: value` (`// name: value` for a script, `/* name: value */` for a query or a formula); nil
    /// when none says anything by that name.
    func directive(_ name: String) -> String? {
        for line in script.split(separator: "\n", omittingEmptySubsequences: false) {
            var said = line.trimmingCharacters(in: .whitespaces)
            switch command {
            case .draw:
                guard said.hasPrefix("//") else { return nil }
                said = String(said.dropFirst(2))
            case .query, .calculate:
                guard said.hasPrefix("/*"), said.hasSuffix("*/") else { return nil }
                said = String(said.dropFirst(2).dropLast(2))
            }
            said = said.trimmingCharacters(in: .whitespaces)
            if said.hasPrefix(name + ":") { return said.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        return nil
    }

    /// What a formula's block works out: the lines after its comments.
    var formula: String {
        var lines = script.split(separator: "\n", omittingEmptySubsequences: false)[...]
        while let first = lines.first, first.trimmingCharacters(in: .whitespaces).hasPrefix("/*") { lines = lines.dropFirst() }
        return lines.joined(separator: "\n")
    }

    /// The shapes and answers a formula's block says it comes to, by title: `"Acme" 48.5, "Globex" 80`.
    var answers: [(title: String, answer: JSON)]? {
        guard let said = directive("answers") else { return nil }
        var rest = Substring(said), found: [(title: String, answer: JSON)] = []
        while let quote = rest.firstIndex(of: "\"") {
            let after = rest.index(after: quote)
            guard let close = rest[after...].firstIndex(of: "\"") else { return [("?", .null)] }
            let title = String(rest[after..<close])
            rest = rest[rest.index(after: close)...].drop { $0 == " " }
            let end = rest.range(of: ", \"")?.lowerBound ?? rest.endIndex
            guard let answer = try? JSON(text: String(rest[..<end])) else { return [("?", .null)] }
            found.append((title, answer))
            rest = rest[end...].drop { $0 == "," || $0 == " " }
        }
        return found
    }

    /// The reason a failing one names.
    var reason: String? { directive("reason") }

    /// The shapes a query lists, in order, as `matches:` writes them (`skillLabel`); empty for
    /// none. Nil when it doesn't say, and `["?"]` for what can't be read.
    var matches: [String]? {
        guard let said = directive("matches") else { return nil }
        var rest = Substring(said)
        var shapes: [String] = []
        while let first = rest.first {
            switch first {
            case " ", ",":
                rest = rest.dropFirst()
            case "\"", "(":
                let close: Character = first == "(" ? ")" : "\""
                guard let end = rest.dropFirst().firstIndex(of: close) else { return ["?"] }
                shapes.append(String(rest[...end]))
                rest = rest[rest.index(after: end)...]
            default:
                return ["?"]
            }
        }
        return shapes
    }

    /// How many a query matches, as `count:` says.
    var count: Int? { directive("count").flatMap { Int($0) } }

    var place: String { "\(file):\(line)" }
}

/// A shape a query's answer lists, as `matches:` writes it: its title in double quotes, or its kind
/// in brackets.
func skillLabel(_ row: JSON) -> String {
    row["title"]?.stringValue.map { "\"\($0)\"" } ?? "(\(row["kind"]?.stringValue ?? "?"))"
}

/// The skill's files: SKILL.md, then its references.
func skillFiles() throws -> [String] {
    let references = try FileManager.default.contentsOfDirectory(atPath: "\(skillFolder)/reference").filter { $0.hasSuffix(".md") }.sorted()
    return ["\(skillFolder)/SKILL.md"] + references.map { "\(skillFolder)/reference/\($0)" }
}

/// The whole query language, every block of it run as a page of the skill's is: this repository's, no page of the skill, which has an
/// agent ask in English.
let queryLanguagePage = "docs/query-language.md"
/// What a query asks of the engineering kit and of references, form by form: this repository's too.
let queryPages = [queryLanguagePage, "docs/query-engineering.md", "docs/query-references.md"]

/// A file's ```draw, ```query and ```calculate blocks and their -error ones, in order.
func skillExamples(in path: String) throws -> [SkillExample] {
    let lines = try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n")
    var examples: [SkillExample] = []
    var open: (line: Int, command: SkillExample.Command, fails: Bool, body: [String])?
    for (index, line) in lines.enumerated() {
        if var block = open {
            if line.hasPrefix("```") {
                examples.append(SkillExample(file: path, line: block.line, command: block.command, fails: block.fails,
                                             script: block.body.joined(separator: "\n")))
                open = nil
            } else {
                block.body.append(line)
                open = block
            }
        } else if line.hasPrefix("```") {
            let tag = line.dropFirst(3)
            let fails = tag.hasSuffix("-error")
            if let command = SkillExample.Command(rawValue: String(fails ? tag.dropLast("-error".count) : tag)) {
                open = (index + 1, command, fails, [])
            }
        }
    }
    return examples
}

/// The boards a skill file's examples may run on, by the name its first line gives (`<!-- board:
/// query-story -->`): a story, as the app opens it. A file with no such line runs on a new board.
/// Each is the board of exactly one file.
@MainActor let skillStories: [String: @MainActor () throws -> BoardDocument] = [
    "query-story": { try QueryStory.document(windowed: false) },
    "reference-story": { try QueryReferenceStory.document(windowed: false) },
]

/// The sample ids a skill file writes in its first line (`<!-- ids: 7C1E…, B3D9… -->`): ids a block can't know before the board
/// is drawn, written in the blocks of the page as a reader would see them. A block is run with each sample replaced by the id of
/// the shape the same place of the last query that found as many (`SampleIDs`): the first sample is the first row's.
func skillSampleIDs(in text: String) -> [String] {
    guard let ids = skillDirective("ids", in: text) else { return [] }
    return ids.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
}

/// What a page's leading comment lines say by `name` (`<!-- name: value -->`, each on a line of its own before any other line):
/// nil for nothing.
func skillDirective(_ name: String, in text: String) -> String? {
    for line in text.components(separatedBy: "\n") {
        guard line.hasPrefix("<!-- "), line.hasSuffix(" -->") else { return nil }
        let said = line.dropFirst("<!-- ".count).dropLast(" -->".count)
        if said.hasPrefix(name + ": ") { return String(said.dropFirst(name.count + 2)) }
    }
    return nil
}

/// What a page's sample ids stand for as the page runs: the ids of the rows the last query that listed enough of them answered,
/// in order.
struct SampleIDs {
    let samples: [String]
    private(set) var bound: [String] = []

    init(_ samples: [String]) { self.samples = samples }

    /// A query that answered these rows, which names none of the samples: the samples stand for them from now on, if there are enough.
    mutating func found(_ ids: [String], by example: SkillExample) {
        guard !samples.isEmpty, ids.count >= samples.count, !samples.contains(where: { example.script.contains($0) }) else { return }
        bound = ids
    }

    /// The example with each sample id replaced by the id it stands for.
    func resolved(_ example: SkillExample) -> SkillExample {
        guard !bound.isEmpty else { return example }
        var script = example.script
        for (sample, id) in zip(samples, bound) { script = script.replacingOccurrences(of: sample, with: id) }
        return SkillExample(file: example.file, line: example.line, command: example.command, fails: example.fails, script: script)
    }
}

/// The story a skill file names in its first line: nil for none.
func skillStoryName(in text: String) -> String? { skillDirective("board", in: text) }

/// What a page's first lines make of its fresh board before its blocks run (`<!-- setup: take-out-endpoint -->`): a state no
/// statement draws, as a person's steps in the app make it. An endpoint taken out of its API (K16) is one: nothing draws an `endpoint`.
@MainActor let skillSetups: [String: @MainActor (BoardDocument) throws -> Void] = [
    "take-out-endpoint": { board in
        // Far from what the page draws, named as a person names one in its card: a title of its own, its row's method and whole path.
        board.editor.add(StandaloneEndpoint(frame: CGRect(x: 3200, y: 3200, width: 420, height: 44),
                                            endpoint: Endpoint(method: "POST", path: "/hooks/stripe", name: "stripeHook")))
    },
]

/// A board as the app makes a new one, in a window of 1440 × 900 points: its view is (0, 0) to
/// (1440, 900).
@MainActor func windowedBoard() -> BoardDocument {
    let board = newBoard()
    board.editor.viewportDidResize(to: CGSize(width: 1440, height: 900))
    return board
}

/// `canvas draw -` with `script` on standard input, on `board`.
@MainActor func draw(_ script: String, on board: BoardDocument, _ server: CommandServer, _ options: [String] = []) throws -> ProcessOutput {
    try canvas(server, ["draw", "-", "--board", "\(board.number)"] + options, input: script)
}

/// Whether to print what each example said (SKILL_DUMP=1).
let dumpsExamples = ProcessInfo.processInfo.environment["SKILL_DUMP"] == "1"

/// Runs a skill file's query example on `board`, and holds it to what it says it answers, or the
/// reason it says it's refused, and to changing nothing.
@MainActor @discardableResult func runQueryExample(_ example: SkillExample, on board: BoardDocument, _ server: CommandServer) throws -> [String] {
    let file = board.editor.file, edited = board.isDocumentEdited
    let undo = (board.editor.undoHistory.canUndo, board.editor.undoHistory.undoName, board.editor.undoHistory.canRedo)
    let result = try canvas(server, ["query", "-", "--board", "\(board.number)"], input: example.script)
    if dumpsExamples { print("== \(example.place)\n\(example.script)\n\(result.output)\(result.error)") }
    if example.fails {
        expectEqual(result.status, 1, "\(example.place) should be refused: \(result.output)\(result.error)")
        let reason = (try? JSON(text: result.error))?["error"]?["reason"]?.stringValue
        expect(example.reason != nil, "\(example.place) says the reason it's refused: /* reason: … */")
        expectEqual(reason, example.reason, "\(example.place): \(result.error)")
    } else {
        expectEqual(result.status, 0, "\(example.place) should answer: \(result.error)")
        let answer = (try? JSON(text: result.output)) ?? .null
        let rows = answer["rows"]?.arrayValue ?? []
        switch (example.matches, example.count) {
        case (let matches?, nil):
            expectEqual(rows.map(skillLabel), matches, "\(example.place) matches")
            expectEqual(answer["count"], .number(Double(matches.count)), "\(example.place): every shape it matches, listed")
        case (nil, let count?):
            expectEqual(answer["count"], .number(Double(count)), "\(example.place) counts")
        default:
            expect(false, "\(example.place) says what it answers, on its first line: /* matches: … */ or /* count: N */")
        }
    }
    expectEqual(board.editor.file, file, "\(example.place) changed nothing")
    expectEqual(board.isDocumentEdited, edited, "\(example.place) edited nothing")
    expect(board.editor.undoHistory.canUndo == undo.0 && board.editor.undoHistory.undoName == undo.1 && board.editor.undoHistory.canRedo == undo.2,
           "\(example.place) made no step to undo")
    return ((try? JSON(text: result.output))?["rows"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }
}

/// Runs a skill file's formula example on `board`, as `canvas calculate` runs a formula, and holds it to what it says it answers, or the
/// reason it says it's refused, and to changing nothing.
@MainActor func runCalculateExample(_ example: SkillExample, on board: BoardDocument, _ server: CommandServer) throws {
    let file = board.editor.file, edited = board.isDocumentEdited
    let undo = (board.editor.undoHistory.canUndo, board.editor.undoHistory.undoName, board.editor.undoHistory.canRedo)
    let which = example.directive("query").map { [$0] } ?? []
    let result = try canvas(server, ["calculate"] + which + ["-", "--board", "\(board.number)"], input: example.formula)
    if dumpsExamples { print("== \(example.place)\n\(example.script)\n\(result.output)\(result.error)") }
    if example.fails {
        expectEqual(result.status, 1, "\(example.place) should be refused: \(result.output)\(result.error)")
        expect(example.reason != nil, "\(example.place) says the reason it's refused: /* reason: … */")
        expectEqual((try? JSON(text: result.error))?["error"]?["reason"]?.stringValue, example.reason, "\(example.place): \(result.error)")
    } else {
        expectEqual(result.status, 0, "\(example.place) should answer: \(result.error)")
        let answer = (try? JSON(text: result.output)) ?? .null
        switch (example.directive("answer"), example.answers) {
        case (let said?, nil):
            expectEqual(answer["answer"], try? JSON(text: said), "\(example.place) answers")
        case (nil, let said?):
            let rows = answer["rows"]?.arrayValue ?? []
            expectEqual(rows.map { $0["title"]?.stringValue }, said.map(\.title), "\(example.place) is worked out for")
            expectEqual(rows.map { $0["answer"] ?? .null }, said.map(\.answer), "\(example.place) answers")
        default:
            expect(false, "\(example.place) says what it answers, on its first line: /* answer: … */ or /* answers: … */")
        }
    }
    expectEqual(board.editor.file, file, "\(example.place) changed nothing")
    expectEqual(board.isDocumentEdited, edited, "\(example.place) edited nothing")
    expect(board.editor.undoHistory.canUndo == undo.0 && board.editor.undoHistory.undoName == undo.1 && board.editor.undoHistory.canRedo == undo.2,
           "\(example.place) made no step to undo")
}

@MainActor let skillTests = Suite("The canvas skill", [
    test("the skill's room under a table, an enum or an API is the room the kit keeps below them") {
        let skill = try String(contentsOfFile: "\(skillFolder)/SKILL.md", encoding: .utf8)
        let room = Int(KitStyle.roomKeptBelow.rounded())
        expect(skill.contains("at least \(room) under it"), "the Gaps line says at least \(room) under it")
    },
    test("every example in the skill runs as it says: each file's blocks in order on a board of its own") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        let files = try skillFiles() + queryPages
        expect(files.count >= 3, "SKILL.md and the references: \(files)")
        var ran = 0, filesOnStory: [String: [String]] = [:]
        for file in files {
            let text = try String(contentsOfFile: file, encoding: .utf8)
            let story = skillStoryName(in: text)
            var samples = SampleIDs(skillSampleIDs(in: text))
            let make = story.flatMap { skillStories[$0] }
            expect(story == nil || make != nil, "\(file) names a story that isn't one: \(story ?? "")")
            let onStory = make != nil
            let board = try make?() ?? windowedBoard()
            defer { board.close() }
            if let setup = skillDirective("setup", in: text) {
                let made = try require(skillSetups[setup], "\(file) names a setup that isn't one: \(setup)")
                try made(board)
            }
            if let story, onStory {
                filesOnStory[story, default: []].append(file)
                expect(!board.isDocumentEdited && !board.editor.undoHistory.canUndo, "\(file): the story as the app opens it")
            }
            let server = try startCommandServer(boards: [board], frontmost: board)
            defer { server.stop() }
            // A page that goes on from the board another draws (`<!-- after: <page> -->`): that page's setup and its drawings first.
            if let page = skillDirective("after", in: text) {
                if let setup = skillDirective("setup", in: try String(contentsOfFile: page, encoding: .utf8)) { try require(skillSetups[setup], setup)(board) }
                for example in try skillExamples(in: page) where example.command == .draw && !example.fails {
                    let result = try draw(example.script, on: board, server)
                    expectEqual(result.status, 0, "\(example.place), for \(file), should draw: \(result.error)")
                }
            }
            let examples = try skillExamples(in: file)
            // reference/kinds.md is written from canvas kinds; calendars.md needs a person's calendar, and showing.md's commands draw nothing.
            let withoutExamples = ["kinds.md", "calendars.md", "showing.md"]
            expect(!examples.isEmpty || withoutExamples.contains((file as NSString).lastPathComponent), "\(file) has examples")
            for written in examples {
                ran += 1
                // A page's sample ids stand for the shapes its last query found, wherever the blocks write them.
                let example = samples.resolved(written)
                guard example.command == .draw else {
                    if example.command == .calculate {
                        try runCalculateExample(example, on: board, server)
                    } else {
                        let found = try runQueryExample(example, on: board, server)
                        samples.found(found, by: written)
                    }
                    continue
                }
                let before = board.editor.document
                let result = try draw(example.script, on: board, server, example.fails ? ["--dry-run"] : [])
                if dumpsExamples { print("== \(example.place)\n\(example.script)\n\(result.output)\(result.error)") }
                if example.fails {
                    expectEqual(result.status, 1, "\(example.place) should fail: \(result.output)\(result.error)")
                    if let reason = example.reason {
                        expectEqual((try? JSON(text: result.error))?["error"]?["reason"]?.stringValue, reason, "\(example.place): \(result.error)")
                    }
                    expectEqual(board.editor.document, before, "\(example.place) changed nothing")
                } else {
                    expectEqual(result.status, 0, "\(example.place) should draw: \(result.error)")
                    guard result.status == 0 else { continue }
                    let pushed = (try JSON(text: result.output)["changes"]?.arrayValue ?? []).filter { $0["pushedPast"] != nil }
                    expectEqual(pushed, [], "\(example.place) pushes nothing aside")
                }
            }
            if !samples.samples.isEmpty {
                expect(samples.bound.count >= samples.samples.count, "\(file): a query on the page answers the shapes its sample ids stand for")
                expect(Set(samples.bound).isDisjoint(with: samples.samples), "\(file): the sample ids are not the board's own")
            }
            if onStory {
                expect(!board.isDocumentEdited && !board.editor.undoHistory.canUndo, "\(file): its queries left the story as it was")
            }
        }
        expect(ran > 30, "the skill has its examples: \(ran)")
        for story in skillStories.keys.sorted() {
            expect(filesOnStory[story]?.isEmpty == false, "\(story) is the board of a page")
        }
        expectEqual((filesOnStory["query-story"] ?? []).map { ($0 as NSString).lastPathComponent }, ["query.md", "query-language.md"], "the skill's page and the language's run on the story")
        expectEqual((filesOnStory["reference-story"] ?? []).map { ($0 as NSString).lastPathComponent }, ["references.md", "query-references.md"], "the skill's page and the docs' run on its story")
    },
    test("SKILL.md, which is read whole for any drawing, stays under 24,000 bytes, about 8,000 tokens: what only some drawings need is a page it points to") {
        let skill = try String(contentsOfFile: "\(skillFolder)/SKILL.md", encoding: .utf8)
        expect(skill.utf8.count < 24_000, "SKILL.md is \(skill.utf8.count) bytes: move what only some drawings need to a page in reference/")
        for file in try skillFiles().dropFirst() {
            let page = "reference/\((file as NSString).lastPathComponent)"
            expect(skill.contains("(\(page)"), "SKILL.md says when to read \(page)")
        }
    },
    test("SKILL.md's description fits the frontmatter's 1,024 characters, says both what draws and what reads, and names both ways of asking a formula") {
        let skill = try String(contentsOfFile: "\(skillFolder)/SKILL.md", encoding: .utf8)
        let lines = skill.components(separatedBy: "\n")
        expectEqual(lines.first, "---")
        let end = try require(lines.dropFirst().firstIndex(of: "---"), "the frontmatter ends")
        let description = try require(lines[1..<end].first { $0.hasPrefix("description: ") }, "the frontmatter's description")
            .dropFirst("description: ".count)
        expect(description.count <= 1_024, "\(description.count) characters")
        expect(description.contains("`canvas draw`") && description.contains("`canvas query`"), String(description))
        expect(description.contains("\"total these\"") && description.contains("\"make the late ones red\""), "both ways of asking a formula: \(description)")
    },
    test("every skill the app carries for agents keeps to the Agent Skills spec (agentskills.io): the name is the folder's, lowercase letters, digits and hyphens, at most 64; the description at most 1,024 characters; SKILL.md under 500 lines; and no page of one says build/canvas but the one sentence that says where canvas is") {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SkillSpec-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try run(URL(fileURLWithPath: "/bin/zsh"), ["-c", #"./build.sh agents "$0""#, folder.path], timeout: 120)
        expectEqual(made.status, 0, made.output + made.error)
        let skills = folder.appendingPathComponent("canvas/skills")
        let names = try FileManager.default.contentsOfDirectory(atPath: skills.path).sorted()
        expect(names.contains("canvas") && names.contains("canvas-digest") && names.contains("canvas-ingest") && names.contains("canvas-pr"), "\(names)")
        for name in names {
            let page = try String(contentsOf: skills.appendingPathComponent("\(name)/SKILL.md"), encoding: .utf8)
            let lines = page.components(separatedBy: "\n")
            expect(lines.count < 500, "\(name): SKILL.md has \(lines.count) lines")
            expectEqual(lines.first, "---", "\(name): frontmatter starts the file")
            let end = try require(lines.dropFirst().firstIndex(of: "---"), "\(name): the frontmatter ends")
            let front = lines[1..<end]
            let fields = Dictionary(uniqueKeysWithValues: front.compactMap { line -> (String, String)? in
                guard let colon = line.firstIndex(of: ":"), !line.hasPrefix(" ") else { return nil }
                return (String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
            })
            expectEqual(fields["name"], name, "the frontmatter's name is the folder's")
            expect(name.count <= 64 && name.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil, "\(name) is a name the standard allows")
            let description = fields["description"] ?? ""
            expect(!description.isEmpty && description.count <= 1_024, "\(name): the description has \(description.count) characters")
        }
        let walker = try require(FileManager.default.enumerator(atPath: skills.path))
        for case let path as String in walker where path.hasSuffix(".md") {
            let text = try String(contentsOf: skills.appendingPathComponent(path), encoding: .utf8)
            let mentions = text.components(separatedBy: "build/canvas").count - 1
            expectEqual(mentions, path == "canvas/SKILL.md" ? 1 : 0, "\(path) says build/canvas")
        }
    },
    test("a style of canvas highlight says what it is for in the same words in the skill as in the command's help, and the skill names every option of it") {
        let skill = try String(contentsOfFile: "\(skillFolder)/reference/showing.md", encoding: .utf8), spec = try require(ShippedPlugins.registry(model: ScriptedLanguageModel()).automationCommands.first { $0.name == "highlight" })
        let start = try require(skill.range(of: "## Pointing\n")), section = String(skill[start.upperBound...].components(separatedBy: "\n## ")[0])
        let help = spec.help().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for style in HighlightStyle.allCases {
            let words = try require(style.schemaDescription)
            expect(section.contains("- **`--style \(style.rawValue)`**") && section.contains(words), "the skill says of \(style.rawValue): \(words)")
            expect(help.contains(words), "the help says of \(style.rawValue): \(words)")
        }
        for option in ["--say", "--upstream", "--downstream"] { expect(section.contains(option) && help.contains(option), option) }
    },
    test("every skill the app carries has an agent point at where it works, and gives canvas highlight only options and styles it has") {
        let spec = try require(ShippedPlugins.registry(model: ScriptedLanguageModel()).automationCommands.first { $0.name == "highlight" })
        let options = dashedWords(in: spec.help()).union(["--board"]), styles = HighlightStyle.allCases.map(\.rawValue)
        let skills = URL(fileURLWithPath: skillFolder).deletingLastPathComponent()
        let command = try NSRegularExpression(pattern: "canvas highlight[^`\n]*"), style = try NSRegularExpression(pattern: "--style ([a-z]+)")
        for name in ["canvas", "canvas-digest", "canvas-github", "canvas-ingest", "canvas-pr"] {
            let page = try String(contentsOf: skills.appendingPathComponent("\(name)/SKILL.md"), encoding: .utf8)
            let written = command.matches(in: page, range: NSRange(page.startIndex..., in: page)).map { (page as NSString).substring(with: $0.range) }
            expect(written.contains { $0.contains("--style \(HighlightStyle.pointer.rawValue)") && $0.contains("--say") }, "\(name) shows where it works: \(written)")
            expect(name == "canvas" || page.contains("(../canvas/SKILL.md#pointing-something-out)"), "\(name) says where the canvas skill has the rest")
            for line in written {
                expect(dashedWords(in: line).isSubset(of: options), "\(name): \(line)")
                for match in style.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    expect(styles.contains((line as NSString).substring(with: match.range(at: 1))), "\(name): \(line)")
                }
            }
        }
    },
    test("every endRule the skill writes in its prose is a JSON object, as canvas draw reads it") {
        for file in try skillFiles() {
            let text = try String(contentsOfFile: file, encoding: .utf8)
            let pattern = try NSRegularExpression(pattern: #"endRule: (\{[^}]*\})"#)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let written = (text as NSString).substring(with: match.range(at: 1))
                let object = try? JSONSerialization.jsonObject(with: Data(written.utf8))
                expect(object is [String: Any], "\(file): \(written) is not a JSON object")
            }
        }
    },
    test("the reference's table of an edge's keys has a row for each key the language keeps for edges, and its measure section names every member canvas measure answers") {
        let reference = try String(contentsOfFile: "\(skillFolder)/reference/language.md", encoding: .utf8)
        let skill = try String(contentsOfFile: "\(skillFolder)/SKILL.md", encoding: .utf8)
        let edgeKeys = try require(markdownTables(in: reference).first { table in table.contains { backticked($0[0]) == ["from:"] } }, "the table of an edge's keys")
        let written = Set(edgeKeys.dropFirst().compactMap { backticked($0[0]).first })
        for key in EdgeKey.allCases { expect(written.contains("\(key.rawValue):"), "the reference's table of an edge's keys has \(key.rawValue):") }
        expect(reference.contains("share: true") && skill.contains("reference/language.md#through-a-reference"), "the reference teaches share:, and SKILL.md points to it")
        expect(skill.contains("canvas measure -"), "SKILL.md points to measure")

        let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
        let commands = registry.hostCommands
        let script = "sticky-note \"A\" text: \"x\"\nsticky-note \"B\"\nedge \"A\" -> \"B\" via: reference\nsticky-note \"C\" is: \"Nobody\""
        let answer = try awaitResult { try await commands.run("measure", ["script": .string(script)], nil) }
        let start = try require(reference.range(of: "## Measuring a script")), end = try require(reference.range(of: "## Errors"))
        let section = String(reference[start.lowerBound..<end.lowerBound])
        var members = Set(answer.objectValue?.keys.map { $0 } ?? [])
        for row in answer["shapes"]?.arrayValue ?? [] { members.formUnion(row.objectValue?.keys.map { $0 } ?? []) }
        for row in answer["references"]?.arrayValue ?? [] { members.formUnion(row.objectValue?.keys.map { $0 } ?? []) }
        for row in answer["warnings"]?.arrayValue ?? [] { members.formUnion(row.objectValue?.keys.map { $0 } ?? []) }
        expect(members.contains("warnings"), "a name measure can't find is a warning: \(members.sorted())")
        // `board` is the app's, for a board command run on one; held by MeasureTests, where a board is in front.
        expect(section.contains("`board`"), "...and it says the board it read")
        members.formUnion(answer["constants"]?.objectValue?.keys.map { $0 } ?? [])
        expect(members.count >= 15, "measure answers: \(members.sorted())")
        for member in members.sorted() { expect(section.contains("`\(member)`"), "the reference's section on measure names \(member)") }
        for name in GapName.allCases { expect(section.contains(name.rawValue), "...and the gap \(name.rawValue)") }
    },
    test("the reference's table of an edge's keys has a row for each key an edge is written with, and for no other: the language's own and the arrow's attributes as canvas kinds says them, its heads aside") {
        let reference = try String(contentsOfFile: "\(skillFolder)/reference/language.md", encoding: .utf8)
        let table = try require(markdownTables(in: reference).first { table in table.contains { backticked($0[0]) == ["from:"] } }, "the table of an edge's keys")
        let written = Set(table.dropFirst().flatMap { backticked($0[0]) })
        let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
        let listed = try awaitResult { try await registry.hostCommands.run("kinds", [:], nil) }.arrayValue ?? []
        let arrow = try require(listed.first { $0["kind"]?.stringValue == "arrow" }, "canvas kinds lists the arrow")
        let heads: Set<String> = ["startArrowhead", "endArrowhead"]
        var keys = Set(EdgeKey.allCases.map(\.rawValue))
        keys.formUnion((arrow["attributes"]?.objectValue?.keys.map { $0 } ?? []).filter { !heads.contains($0) })
        // And the look of what it goes through.
        for kind in registry.standIns.makers { keys.formUnion(registry.standIns.cardKeys(kind).map { [$0.look] + $0.also } ?? []) }
        for key in ["is", "look", "fieldValues", "endRule", "channel", "text"] { expect(keys.contains(key), "an edge is written with \(key): \(keys.sorted())") }
        for key in keys.sorted() { expect(written.contains("\(key):"), "the reference's table of an edge's keys has \(key):") }
        for row in written.sorted() { expect(keys.contains(String(row.dropLast())), "...and \(row) is a key an edge is written with") }
    },
    test("the query reference has every construct of the design's table as a block, answering or refused as the table says") {
        let examples = try skillExamples(in: queryLanguagePage)
        /// How `matches:` writes each of the story's shapes.
        let labels = ["P": #""Payments""#, "A": #""API gateway""#, "U": #""Auth""#, "N1": "(sticky-note)", "W": #""Warehouse""#,
                      "S": #""Order""#, "V": "(sticky-note)", "R1": "(arrow)", "R2": "(arrow)", "L": #""Ledger""#, "T1": #""Person""#, "T2": #""Employee card""#, "I": #""Ann""#, "C": #""Checkout""#,
                      "F": #""Refunds""#, "N2": "(sticky-note)", "Y": #""Refund policy""#]
        for row in StoryQuery.table {
            let said = "row \(row.number), \(row.query)"
            let block = examples.first { example in
                example.command == .query && example.script.components(separatedBy: "\n").dropFirst().joined(separator: "\n") == row.query
            }
            guard let block else {
                expect(false, "\(said) is a block of \(queryLanguagePage)")
                continue
            }
            switch row.answer {
            case .shapes(let letters):
                expect(!block.fails, "\(block.place): \(said) answers")
                let shapes = letters.split(separator: ",").map { labels[$0.trimmingCharacters(in: .whitespaces)] ?? "?" }
                expect(block.matches == shapes || block.count == shapes.count, "\(block.place): \(said) answers \(shapes)")
            case .refused(let reason):
                expect(block.fails, "\(block.place): \(said) is refused")
                expectEqual(block.reason, reason.rawValue, "\(block.place): \(said)")
            }
        }
    },
    test("the query reference's tables of plugins' words and edge types are what canvas query-vocabulary says") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try ShippedPlugins.registry(pasteboard: pasteboard, model: ScriptedLanguageModel())
        let commands = registry.hostCommands
        let vocabulary = try awaitResult { try await commands.run("query-vocabulary", [:], nil) }
        let reference = try String(contentsOfFile: queryLanguagePage, encoding: .utf8)
        let tables = markdownTables(in: reference)

        // Each word a plugin adds: its form in backticks (`:mentions(S)`), the plugin whose it is,
        // and what it means, in the vocabulary's order.
        let words = try require(tables.first { $0.first == ["pseudo-class", "from", "means"] }, "the reference's table of plugins' words")
        let listed = words.dropFirst().map { row -> [String] in
            let form = backticked(row[0]).first ?? row[0]
            let word = form.drop { $0 == ":" }.prefix { !"([".contains($0) }
            return [String(word), backticked(row[1]).first ?? row[1], row[2]]
        }
        let added = (vocabulary["words"]?.arrayValue ?? []).filter { $0["from"] != "queries" }.map { word in
            [word["word"]?.stringValue ?? "?", word["from"]?.stringValue ?? "?", word["summary"]?.stringValue ?? "?"]
        }
        expect(!added.isEmpty, "the shipped plugins add words")
        expectEqual(listed, added, "the reference's plugins' words")

        // Each edge type, the type it's under (— for a root) and what it means, in the tree's order.
        let types = try require(tables.first { $0.first == ["edge type", "under", "means"] }, "the reference's table of edge types")
        let written = types.dropFirst().map { row in [backticked(row[0]).first ?? row[0], backticked(row[1]).first ?? "", row[2]] }
        let declared = (vocabulary["edgeTypes"]?.arrayValue ?? []).map { type in
            [type["type"]?.stringValue ?? "?", type["under"]?.stringValue ?? "", type["summary"]?.stringValue ?? ""]
        }
        expectEqual(written, declared, "the reference's edge types")
    },
    test("the skill's pages leave a kind's size, attributes, channels and smallest to reference/kinds.md, which the kind-pages test holds to canvas kinds, and link to it") {
        let registry = try ShippedPlugins.registry(model: ScriptedLanguageModel())
        let commands = registry.hostCommands
        let listed = try awaitResult { try await commands.run("kinds", [:], nil) }.arrayValue ?? []
        let kinds = listed.filter { $0["drawable"] == true }
        expect(kinds.count >= 3, "the shipped kinds")
        let page = try String(contentsOfFile: "\(skillFolder)/reference/kinds.md", encoding: .utf8)
        for kind in kinds {
            let name = kind["kind"]?.stringValue ?? "?"
            expect(page.contains("## `\(name)`"), "reference/kinds.md has a section for \(name)")
        }
        expect(kinds.contains { $0["smallest"] != nil }, "a shipped kind has a smallest size (a frame)")
        for file in ["SKILL.md", "reference/language.md"] {
            let text = try String(contentsOfFile: "\(skillFolder)/\(file)", encoding: .utf8)
            expect(text.contains("kinds.md"), "\(file) links to reference/kinds.md")
            expect(!markdownTables(in: text).contains { $0.first?.first == "kind" && ($0.first ?? []).contains("size") }, "\(file) has a table of kinds, which kinds.md is")
            for kind in kinds {
                if let smallest = kind["smallest"]?.stringValue {
                    expect(!text.contains("is at least \(smallest)"), "\(file) says a \(kind["kind"]?.stringValue ?? "?")'s smallest size, which kinds.md does")
                }
            }
        }
    },
    test("every pull request canvas-pr draws as an example, a section of a page on a board of its own, draws with nothing pushed, nothing warned of and only the change marked") {
        let pages = ["\(prSkillFolder)/SKILL.md", "\(prSkillFolder)/reference/examples.md"]
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try configureBoards(pasteboard: pasteboard)
        var drawn = 0
        for page in pages {
            for (section, scripts) in try drawScriptsBySection(in: page) {
                expect(scripts.count % 2 == 0, "\(page), \(section): what was there, then the change over it, a script for each board it takes: \(scripts.count)")
                let board = windowedBoard()
                defer { board.close() }
                let server = try startCommandServer(boards: [board], frontmost: board)
                defer { server.stop() }
                var marked = 0
                for (step, script) in scripts.enumerated() {
                    let result = try draw(script, on: board, server)
                    expectEqual(result.status, 0, "\(page), \(section): \(result.error)")
                    guard result.status == 0 else { continue }
                    let answer = try JSON(text: result.output)
                    expectEqual(answer["warnings"]?.arrayValue ?? [], [], "\(page), \(section), script \(step + 1)")
                    expectEqual((answer["changes"]?.arrayValue ?? []).filter { $0["pushedPast"] != nil }, [], "\(page), \(section), script \(step + 1)")
                    let marks = try diffMarks(on: board, server)
                    expect(step < scripts.count / 2 ? marks.isEmpty : marks.count > marked, "\(page), \(section), script \(step + 1): only the change is marked, and it is: \(marks)")
                    marked = marks.count
                }
                drawn += 1
            }
        }
        expect(drawn >= 7, "SKILL.md's example and the reference's: \(drawn)")
    },
    test("canvas-ingest's pages name only options `ingest --help` lists, wherever they run ingest, and name every option it lists") {
        let listed = try ingestHelpOptions()
        expect(listed.isSuperset(of: ["--commit", "--board", "--on", "--drawing", "--scan", "--where"]), "ingest --help lists its options: \(listed.sorted())")
        let pages = try ingestSkillPages()
        expect(pages.count >= 5, "SKILL.md, the references and the examples' READMEs: \(pages)")
        var named = Set<String>()
        for page in pages {
            let text = try String(contentsOfFile: page, encoding: .utf8)
            for option in ingestOptionsRun(in: text) {
                expect(listed.contains(option) || option == "--help", "\(page) runs ingest with \(option), which ingest --help doesn't list")
            }
            if !page.hasSuffix("README.md") { named.formUnion(dashedWords(in: text)) }
        }
        for option in listed.sorted() { expect(named.contains(option), "SKILL.md or a reference names \(option), which ingest --help lists") }
    },
])

/// Where canvas-pr is, from the repository's root.
let prSkillFolder = ".claude/skills/canvas-pr"

/// A page's `draw` blocks, by the `## ` heading they're under; a section with none is left out.
func drawScriptsBySection(in page: String) throws -> [(section: String, scripts: [String])] {
    let headings = try String(contentsOfFile: page, encoding: .utf8).components(separatedBy: "\n").enumerated().filter { $0.element.hasPrefix("## ") }
    var sections: [(section: String, scripts: [String])] = []
    for example in try skillExamples(in: page) where example.command == .draw {
        let heading = headings.last { $0.offset < example.line }?.element ?? page
        if sections.last?.section != heading { sections.append((heading, [])) }
        sections[sections.count - 1].scripts.append(example.script)
    }
    return sections
}

/// Every mark of a change on the board, as a query reads it: a card's own and each of its rows', by what it's on.
@MainActor func diffMarks(on board: BoardDocument, _ server: CommandServer) throws -> [String] {
    let answer = try JSON(text: try canvas(server, ["query", "table, api, class, arrow", "--limit", "500", "--board", "\(board.number)"]).output)
    return (answer["rows"]?.arrayValue ?? []).flatMap { row -> [String] in
        let title = row["title"]?.stringValue ?? row["kind"]?.stringValue ?? "?", held = row["properties"]
        let rows = ["columns", "rules", "endpoints", "methods"].flatMap { held?[$0]?.arrayValue ?? [] }.compactMap { $0["diff"]?.stringValue }
        return (rows + [held?["diff"]?.stringValue].compactMap { $0 }).map { "\(title): \($0)" }
    }
}

/// Where canvas-ingest is, from the repository's root.
let ingestSkillFolder = ".claude/skills/canvas-ingest"

/// The options `ingest --help` lists (it prints its help on standard error and exits 2).
@MainActor func ingestHelpOptions() throws -> Set<String> {
    let help = try run(URL(fileURLWithPath: "\(ingestSkillFolder)/ingest"), ["--help"])
    expectEqual(help.status, 2, help.output + help.error)
    return dashedWords(in: help.error)
}

/// canvas-ingest's pages: SKILL.md, its references, and each example's README.
func ingestSkillPages() throws -> [String] {
    let references = try FileManager.default.contentsOfDirectory(atPath: "\(ingestSkillFolder)/reference").filter { $0.hasSuffix(".md") }.sorted()
    let examples = try FileManager.default.contentsOfDirectory(atPath: "\(ingestSkillFolder)/examples").filter { !$0.hasPrefix(".") && (try? FileManager.default.contentsOfDirectory(atPath: "\(ingestSkillFolder)/examples/\($0)")) != nil }.sorted()
    return ["\(ingestSkillFolder)/SKILL.md"] + references.map { "\(ingestSkillFolder)/reference/\($0)" } + examples.map { "\(ingestSkillFolder)/examples/\($0)/README.md" }
}

/// Every `--word` in a text.
func dashedWords(in text: String) -> Set<String> {
    let pattern = try! NSRegularExpression(pattern: #"(?<![\w-])--[a-z][a-z0-9-]*"#)
    return Set(pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { (text as NSString).substring(with: $0.range) })
}

/// The options a page gives `ingest` where it runs it: in a line of a fenced block, or a code span, the `--words` after the word
/// `ingest` (as a command: after a space, a slash or a quote, or at the start).
func ingestOptionsRun(in text: String) -> [String] {
    var segments: [String] = []
    var fenced = false
    let span = try! NSRegularExpression(pattern: "`[^`\n]+`")
    for line in text.components(separatedBy: "\n") {
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { fenced.toggle(); continue }
        if fenced { segments.append(line); continue }
        segments += span.matches(in: line, range: NSRange(line.startIndex..., in: line)).map { (line as NSString).substring(with: $0.range) }
    }
    let command = try! NSRegularExpression(pattern: #"(?:^|[\s/"'`])ingest(?=[\s"'`]|$)"#)
    return segments.flatMap { segment -> [String] in
        guard let found = command.firstMatch(in: segment, range: NSRange(segment.startIndex..., in: segment)) else { return [] }
        let after = (segment as NSString).substring(from: found.range.upperBound)
        return dashedWords(in: after).sorted()
    }
}

/// A Markdown file's tables, each its rows (the header first), each row its cells, trimmed; the
/// line under the header left out. A `|` escaped (`\|`, in a cell's code) is the cell's.
func markdownTables(in text: String) -> [[[String]]] {
    var tables: [[[String]]] = [], table: [[String]] = []
    for line in text.components(separatedBy: "\n") {
        guard line.hasPrefix("|") else {
            if !table.isEmpty { tables.append(table) }
            table = []
            continue
        }
        let escaped = "\u{0}"
        let cells = line.replacingOccurrences(of: "\\|", with: escaped).split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
            .map { $0.replacingOccurrences(of: escaped, with: "|").trimmingCharacters(in: .whitespaces) }
        if cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { continue }
        table.append(cells)
    }
    if !table.isEmpty { tables.append(table) }
    return tables
}

/// What's in backticks, in order.
func backticked(_ text: String) -> [String] {
    text.components(separatedBy: "`").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
}

/// What's in bold, in order.
func boldWords(_ text: String) -> [String] {
    text.components(separatedBy: "**").enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
}

/// The sides a cell names: `top`, `right`, `bottom`, `left`, or all four.
func sideWords(_ text: String) -> Set<String> {
    let all: Set<String> = ["top", "right", "bottom", "left"]
    if text.contains("all four") { return all }
    return all.filter { side in text.split(whereSeparator: { !$0.isLetter }).contains { $0 == side } }
}

/// Attributes as the skill lists them: each a name in backticks, and its choices in brackets after
/// it (`status` (todo, doing, blocked, done)), if the brackets hold only words; backticks inside
/// brackets are what the attribute takes, not attributes.
func attributeList(_ text: String) -> [(name: String, choices: [String]?)] {
    var found: [(name: String, choices: [String]?)] = []
    var rest = Substring(text), depth = 0, bracket = ""
    while let character = rest.popFirst() {
        switch character {
        case "(":
            depth += 1
            bracket = ""
        case ")":
            depth -= 1
            if depth == 0, !found.isEmpty, found[found.count - 1].choices == nil {
                let words = bracket.components(separatedBy: ", ")
                if words.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) }) { found[found.count - 1].choices = words }
            }
        case "`" where depth == 0:
            guard let end = rest.firstIndex(of: "`") else { return found }
            found.append((String(rest[..<end]), nil))
            rest = rest[rest.index(after: end)...]
        default:
            if depth > 0 { bracket.append(character) }
        }
    }
    return found
}
