import CanvasRPC
import CryptoKit
import Foundation
import SkillTesting
import TestKit

// The canvas-ingest skill (.claude/skills/canvas-ingest) where no app is needed: `ingest` run as an agent runs it but with a driver
// of its own that logs its arguments and draws nothing (`stubbedSkill`), the lens runner and the scanners on scratch git
// repositories, and lenskit's readers and builder as scripts of Python. Every test gives `ingest` a cache of its own
// (CANVAS_INGEST_CACHE) in a scratch folder, and the repositories it ingests are scratch git repositories there, never this one. The
// tests that draw into the app's command server are CompositionTests' IngestTests.

@MainActor let ingestScriptsTests = Suite("canvas-ingest: lenskit's readers, builder and collapse run as scripts, a lens's own modules, and the repository's settings and what to scan with", [
    test("the SQL and YAML readers on the words, strings and shapes that used to fool them, and a chain of modules a recursion could not hold") {
        let done = try pythonScript("gaps.py")
        expectEqual(done.status, 0, done.output + done.error)
        let out = try JSON(text: done.output)
        func strings(_ key: String) -> [String] { (out[key]?.arrayValue ?? []).compactMap(\.stringValue) }
        // a column named for a word that can start a constraint is a column
        expectEqual(strings("key_columns"), ["key:text:not null:pk", "value:text:null"], "key text PRIMARY KEY")
        expectEqual(strings("soft_words"), ["index:int:null", "period:text:null", "exclude:bool:null", "fulltext:text:null", "like:varchar(9):null"], "and the constraints beside them are none")
        expectEqual(strings("alter_key"), ["a:int:null", "key:text:null", "index:int:null"], "ADD key text, ADD COLUMN index int; ADD INDEX and ADD KEY are none")
        // a string is read before a comment
        expectEqual(strings("dashes"), ["a:text:null", "b:int:not null"], "DEFAULT '--' keeps the rest of its line")
        expectEqual(strings("slash"), ["t", "u"], "DEFAULT '/*' with a real comment after it: both tables")
        expectEqual(strings("dollar"), ["t", "u"], "DEFAULT '$$' and a real $$ body")
        expectEqual(strings("dollar_columns"), ["a:text:null", "b:int:null"])
        expectEqual(strings("comments"), ["a:text:null", "b:int:null"], "comments between the pieces of a definition")
        // what says a column is not null
        expectEqual(strings("check"), ["x:int:null", "y:int:not null", "z:int:null"], "CHECK (x IS NOT NULL) says nothing of x; NOT NULL does")
        expectEqual(strings("alter_column"), ["x:bigint:not null", "y:text:not null:pk"], "ALTER COLUMN SET NOT NULL, TYPE (USING), SET DATA TYPE, and DROP NOT NULL on a primary key")
        expectEqual(strings("t_sql"), ["x:varchar(10):not null"], "T-SQL's ALTER COLUMN x varchar(10) NOT NULL")
        expectEqual(strings("unicode"), ["naïve:int:null", "größe:text:null"], "letters outside ASCII stay in a name")
        expectEqual(out["unicode_table"], true)
        expectEqual(strings("after"), ["a:int:null", "b:int:null", "c:text:null"], "AFTER x and FIRST are no part of a type")
        expectEqual(strings("temp"), ["d"], "a temporary table is none")
        expectEqual(strings("modify"), ["a:bigint:not null", "c:text:null"], "MODIFY and CHANGE define a column again, in its place")
        // YAML
        expectEqual(out["bom"], ["key": 1, "other": 2], "a byte order mark is no part of the first key")
        expectEqual(out["keep"], ["a": "x\n\n\n", "b": "y\n", "c": "z", "d": 1], "|+ keeps the blank lines, | clips them, |- strips the line break")
        expectEqual(out["keep_end"], ["a": "x\n\n"], "and at the end of the text")
        expect(out["escape"]?.stringValue?.hasPrefix("line 1: ") == true && out["escape"]?.stringValue?.contains("U00110000") == true, "an escape that is no character is a YamlError naming its line: \(out["escape"] ?? .null)")
        expectEqual(out["surrogate"]?.stringValue?.hasPrefix("line 1: "), true)
        // a chain of 500 modules, the first the deepest user: a level for each, with no recursion
        expectEqual(out["chain"], [499, 0], "levels of a reverse-ordered chain")
        expectEqual(out["levels"], ["A": 1, "B": 1, "C": 0, "D": 2], "a cycle shares a level")
    },
    test("lenskit's readers: YAML (block and flow, quoted, comments, block scalars; refusing anchors, tags, documents) and SQL (CREATE TABLE and ALTER TABLE, skipping the rest)") {
        let done = try pythonScript("readers.py")
        expectEqual(done.status, 0, done.output + done.error)
        let out = try JSON(text: done.output)
        let compose = try require(out["compose"], done.output)
        expectEqual(compose["version"], "3.8", "a quoted string stays text")
        expectEqual(compose["services"]?["web"]?["image"], "nginx:1.2", "a trailing comment is not the value")
        expectEqual(compose["services"]?["web"]?["ports"], ["80:80", 443], "a quoted number is text, a plain one a number")
        expectEqual(compose["services"]?["web"]?["environment"]?.arrayValue?.last, ["B": "two", "C": [1, 2, ["x": "y"]]], "a mapping in a list, a flow list and mapping inside it")
        expectEqual(compose["services"]?["web"]?["command"], "echo hi\necho there\n", "a literal block scalar")
        expectEqual(compose["services"]?["web"]?["note"], "one two three\n", "a folded one")
        expectEqual(compose["services"]?["web"]?["flag"], true)
        expectEqual(compose["services"]?["web"]?["empty"], .null)
        expectEqual(compose["services"]?["web"]?["words"], ["yes", "on", "no"], "yes and on are text, as in YAML 1.2")
        expectEqual(compose["services"]?["db"], ["image": "pg", "size": 3.5, "quoted": "it's # not a comment"], "a flow mapping, a float, a # inside quotes")
        expectEqual(compose["list"], ["a", "b", ["nested"], .null], "a list at its key's indent, a nested list, an empty item")
        expectEqual(compose["after"], "last", "and a key after a block scalar")
        for label in ["anchor", "alias", "tag", "documents", "flow", "twice", "tab", "indent", "complex", "merge", "plain"] {
            expect(out["refused"]?[label]?.stringValue?.hasPrefix("line ") == true, "\(label) is refused, naming its line: \(out["refused"]?[label] ?? .null)")
        }
        expect(out["refused"]?["anchor"]?.stringValue?.contains("anchor") == true && out["refused"]?["documents"]?.stringValue?.contains("more than one document") == true)
        expectEqual(out["single_document"], ["a": 1], "one document with its --- is read")

        let tables = try require(out["tables"], done.output)
        expectEqual(tables["users"]?["columns"]?.arrayValue?.compactMap { $0["name"]?.stringValue }, ["id", "email", "created", "tags", "name", "age"], "CREATE TABLE's columns, then ALTER TABLE ... ADD COLUMN's")
        expectEqual(tables["users"]?["columns"]?.arrayValue?.compactMap { $0["type"]?.stringValue }, ["bigserial", "character varying(255)", "timestamp with time zone", "text[]", "text", "int"])
        expectEqual(tables["users"]?["columns"]?.arrayValue?.compactMap { $0["nullable"]?.boolValue }, [false, false, true, true, false, true], "NOT NULL and PRIMARY KEY say not null")
        expectEqual(tables["users"]?["columns"]?.arrayValue?.first?["primary_key"], true)
        expectEqual(tables["orders"]?["columns"]?.arrayValue?.compactMap { $0["name"]?.stringValue }, ["id", "uid"], "a column dropped, one renamed")
        expectEqual(tables["orders"]?["columns"]?.arrayValue?.first?["primary_key"], true, "a table-level PRIMARY KEY (id)")
        expectEqual(tables["app.audit"]?["columns"]?.arrayValue?.count, 1, "a schema before the name is kept (public. is none)")
        expectEqual(out["table_names"], ["users", "orders", "app.audit", "renamed"], "tables in the order created; dropped ones gone, a rename kept")
    },
    test("lenskit's Graph writes the graph document as it is given: keys, `in` by key, props and layout passed through, titles that repeat left alone, nothing refused but structure; the same under another hash seed") {
        let seeds = try ["1", "2"].map { try pythonScript("builder.py", environment: ["PYTHONHASHSEED": $0]) }
        for seed in seeds { expectEqual(seed.status, 0, seed.output + seed.error) }
        expectEqual(seeds[0].output, seeds[1].output, "the same document under another hash seed")
        let out = try JSON(text: seeds[0].output)
        func strings(_ key: String) -> [String] { (out[key]?.arrayValue ?? []).compactMap(\.stringValue) }
        // a document, as written: the drawing's name and its layout, then nodes keyed, held by key, with props and layout as given
        let doc = try require(out["document"])
        expectEqual(doc["drawing"], "shop")
        expectEqual(doc["layout"], ["ranks": "rows"])
        expectEqual(doc["warnings"], ["a thing it could not do"], "the warnings the lens gathered, for ingest to say and take off")
        let nodes = doc["nodes"]?.arrayValue ?? []
        expectEqual(nodes.compactMap { $0["key"]?.stringValue }, ["band:Core", "module:Core", "file:src/index.ts", "file:lib/index.ts"], "in the order made")
        expectEqual(nodes.map { $0["in"]?.stringValue ?? "-" }, ["-", "band:Core", "module:Core", "module:Core"], "`in` is the holder's key, given as a node or as a key")
        expectEqual(nodes[0]["layout"], ["rank": 0], "layout is the layout's, beside props")
        expectEqual(nodes[2]["props"], ["title": "index.ts", "is": ["type:File"], "fieldValues": ["lines": 3]], "a type is named by its key")
        expectEqual(nodes[3]["props"]?["futureAttribute"], ["any": ["thing"]], "an attribute the builder never heard of passes through, and keywords join props")
        expectEqual(nodes[3]["props"]?["color"], "blue")
        for node in nodes { expect(Set(node.objectValue?.keys.map { $0 } ?? []).isSubset(of: ["key", "in", "kind", "props", "layout"]), "a node has only what the format has: \(node)") }
        let edges = doc["edges"]?.arrayValue ?? []
        expectEqual(edges[0], ["from": "file:src/index.ts", "to": "file:lib/index.ts", "props": ["text": "uses"], "layout": ["weight": 3]])
        expectEqual(edges[1]["key"], "edge:back", "an edge may have a key of its own")
        expectEqual(out["again"], true, "and finishing again changes nothing")
        expectEqual(out["get"], [true, true, .null], "a node is found by its key, or by itself")
        // no props and no layout: neither is written; None is a value like any other
        expectEqual(out["bare"], ["nodes": [["key": "x", "kind": "frame"], ["key": "y", "kind": "sticky-note", "props": ["text": .null]]], "edges": [], "warnings": []])
        // titles and kinds are not the builder's: two nodes of one title are two nodes, a kind it doesn't know is written
        expectEqual(strings("same_title"), ["index.ts", "index.ts"])
        expectEqual(out["any_kind"], "no-such-kind")
        // what is refused: structure only, naming the key
        expect(out["twice"]?.stringValue?.contains("two nodes have the key 'a'") == true, "\(out["twice"] ?? .null)")
        expect(out["empty_key"]?.stringValue?.contains("non-empty string") == true && out["not_a_string"]?.stringValue?.contains("non-empty string") == true)
        expect(out["bad_in"]?.stringValue?.contains("'nowhere'") == true && out["bad_end"]?.stringValue?.contains("'ghost'") == true, "an `in` or an end that names no node")
        expect(out["circle"]?.stringValue?.contains("held by itself") == true && out["self"]?.stringValue?.contains("held by itself") == true, "an `in` in a circle")
        // a mention of a node is by its key, escaped as the app reads one
        expectEqual(strings("mention"), ["@[table:orders]", #"@[file:src/[id\].ts]"#, #"@[a\\b]"#, "@[two  spaces]"])
        // a value from the code is its characters, at any depth: none of it is a mention
        expectEqual(out["as_value"], ["doc": #"see \@[orders]"#, "rules": [#"\@[a]"#, 3, .null], "at": ["path": #"src/\@[id].ts"#], "odd": #"\\\@[x]"#])
        expectEqual(out["whole"], true, "half a character reads as U+FFFD")
    },
    test("the default lens and the two worked examples' lenses, run twice in isolation by the runner on their scans, make well-formed graph documents: keyed by the code, titled by name, every `in`, type and mention a key, the drawing named") {
        let folder = try scratchFolder("lenses")
        defer { try? FileManager.default.removeItem(at: folder) }
        let done = try pythonScript("lenses.py", arguments: [folder.path], timeout: 280)
        expectEqual(done.status, 0, done.output + done.error)
        expect(done.output.hasPrefix("ok "), done.output + done.error)
        let summary = try JSON(text: String(done.output.dropFirst(3)))
        for name in ["default", "bookshelf", "orders"] {
            expect((summary[name]?.arrayValue?.first?.intValue ?? 0) > 0, "\(name) made nodes: \(summary)")
        }
    },
    test("the collapse rule: folders of two files or more, the deepest first, then the biggest, then by path, until at most the most are left") {
        let folder = try scratchFolder("collapse")
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("collapse.py")
        try write("""
            import json, sys
            sys.path.insert(0, \(pythonString(ingestSkill().path)))
            from lenskit import default
            rels = ["x/y/1", "x/y/2", "x/y/3", "x/1", "x/2", "p/1", "p/2", "p/3", "p/4", "1", "2"]
            files = {("A", r): None for r in rels}
            files[("B", "q/1")] = None
            files[("B", "q/2")] = None
            out = {}
            for most in (13, 12, 9, 8, 7, 6, 5, 1):
                out[str(most)] = [list(f) for f in default.collapse(files, most)]
            print(json.dumps(out))
            """, to: script)
        let done = try run(URL(fileURLWithPath: python), ["-s", "-B", script.path], timeout: 60)
        expectEqual(done.status, 0, done.output + done.error)
        let out = try JSON(text: done.output)
        func folders(_ most: String) -> [String] { (out[most]?.arrayValue ?? []).map { ($0.arrayValue ?? []).compactMap(\.stringValue).joined(separator: ":") } }
        expectEqual(folders("13"), [], "13 files fit in 13")
        expectEqual(folders("12"), ["A:x/y"], "one over: the deepest folder")
        expectEqual(folders("9"), ["A:x/y", "A:p"], "then, at one depth, the one with more files (p has four, x two)")
        expectEqual(folders("8"), ["A:x/y", "A:p"], "and it stops as soon as the notes fit")
        expectEqual(folders("7"), ["A:x/y", "A:p", "A:x"], "then equal depth and size: by path, A's x before B's q")
        expectEqual(folders("6"), ["A:x/y", "A:p", "A:x", "B:q"])
        expectEqual(folders("5"), ["A:x/y", "A:p", "A:x", "B:q", "A:"], "a module's own files last")
        expectEqual(folders("1"), ["A:x/y", "A:p", "A:x", "B:q", "A:"], "and when that is not enough, all of them (a folder of one file saves nothing)")
    },
    test("a lens's own modules come first and the skill's are not importable by name; the clock a lens reads keeps isinstance true and every reading of it moves; Repo keeps no root to read") {
        let folder = try scratchFolder("lens-imports")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("repo", in: folder)
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        try write(tinyModel, to: scan)
        let lens = folder.appendingPathComponent("lens/lens.py")
        try write("WHO = \"the lens's own settings\"\n", to: folder.appendingPathComponent("lens/settings.py"))
        try write("""
            import datetime, importlib.util, json, settings
            from lenskit import default

            def digest(scan, repo):
                d = default.digest(scan, repo)
                said = {
                    "who": settings.WHO,
                    "skill_modules": [name for name in ("stamp", "run", "child", "ingest", "scanners") if importlib.util.find_spec(name) is not None],
                    "has_root": hasattr(repo, "root"),
                    "now_is_date": isinstance(datetime.datetime.now(), datetime.date),
                    "today_is_date": isinstance(datetime.date.today(), datetime.date),
                    "today_is_datetime": isinstance(datetime.date.today(), datetime.datetime),
                    "made_is_datetime": isinstance(datetime.datetime(2020, 1, 2), datetime.datetime),
                    "made_is_date": isinstance(datetime.datetime(2020, 1, 2), datetime.date),
                    "sum_is_datetime": isinstance(datetime.datetime.now() + datetime.timedelta(days=1), datetime.datetime),
                    "subclass": issubclass(datetime.datetime, datetime.date),
                    "json": json.dumps({"t": datetime.datetime(2020, 1, 2, 3, 4, 5)}, default=lambda o: o.isoformat() if isinstance(o, datetime.date) else None),
                }
                d["said"] = json.dumps(said, sort_keys=True)
                return d
            """, to: lens)
        let made = try lensRunner(repo, scan: scan, graph: graph, lens: lens)
        expectEqual(made.status, 0, made.output + made.error)
        let said = try JSON(text: try require(try json(graph)["said"]?.stringValue, "what the lens said"))
        expectEqual(said["who"], "the lens's own settings", "a helper beside the lens, named as one of the skill's, is the lens's")
        expectEqual(said["skill_modules"], [], "and none of the skill's is importable by its name")
        expectEqual(said["has_root"], false, "Repo has no root to read")
        for key in ["now_is_date", "today_is_date", "made_is_datetime", "made_is_date", "sum_is_datetime", "subclass"] {
            expectEqual(said[key], true, "\(key)")
        }
        expectEqual(said["today_is_datetime"], false)
        expectEqual(said["json"], #"{"t": "2020-01-02T03:04:05"}"#, "a default= hook that asks isinstance(x, datetime.date) is called")
        // settings.py is a program, not a module: importing it runs nothing
        let imported = try run(URL(fileURLWithPath: python), ["-s", "-B", "-c", "import sys; sys.path.insert(0, \(pythonString(ingestSkill().path))); import settings; print(settings.KEYS[0])"])
        expectEqual(imported.status, 0, imported.output + imported.error)
        expectEqual(imported.output.trimmingCharacters(in: .whitespacesAndNewlines), "scanner")
    },
    test("repo reads the commit and never the working tree; the lens is the checkout's, never the commit's; and a spec.py is refused") {
        let folder = try scratchFolder("repo")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder, files: ["notes.txt": "committed\n", "src/a.txt": "a", "src/deep/b.txt": "b", "src/deep/c.md": "c", "x y/space.txt": "s"])
        func lens(_ title: String) -> String {
            """
            import json
            def digest(scan, repo):
                seen = {"notes": repo.read("notes.txt"), "all": repo.files(), "deep": repo.files("src/**/*.txt"), "top": repo.files("*.txt"),
                        "any": repo.files("**/*.md"), "one": repo.files("src/*"), "gone": repo.exists("src/a.txt"), "new": repo.exists("untracked.txt"),
                        "bytes": len(repo.read_bytes("notes.txt")), "sha": len(repo.commit)}
                try:
                    repo.read("untracked.txt")
                except FileNotFoundError:
                    seen["missing"] = True
                return {"drawing": "\(title)", "seen": json.dumps(seen), "nodes": [], "edges": []}
            """
        }
        let lensFile = repo.appendingPathComponent(".canvas/lens.py")
        try write(lens("committed lens"), to: lensFile)
        try git(repo, ["add", "-A"])
        try git(repo, ["commit", "-q", "-m", "a lens"])
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        try putScan(tinyModel, in: kept)
        // edits no commit holds: a file changed, one added, one removed, and the lens itself
        try write("edited\n", to: repo.appendingPathComponent("notes.txt"))
        try write("new", to: repo.appendingPathComponent("untracked.txt"))
        try FileManager.default.removeItem(at: repo.appendingPathComponent("src/a.txt"))
        try write(lens("working lens"), to: lensFile)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        let ran = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(ran.status, 0, ran.output + ran.error)
        let graph = try json(lastRun(in: kept).appendingPathComponent("graph.json"))
        expectEqual(graph["drawing"], "working lens", "the lens is the checkout's, whatever the commit holds")
        let seen = try JSON(text: graph["seen"]?.stringValue ?? "{}")
        expectEqual(seen["notes"], "committed\n", "the file as committed, not as edited")
        expectEqual(seen["gone"], true, "a file removed from the working tree is still in the commit")
        expectEqual(seen["new"], false, "and one that was never committed is not")
        expectEqual(seen["bytes"], 10)
        expectEqual(seen["sha"], 40)
        expectEqual(seen["missing"], true, "reading what the commit lacks raises FileNotFoundError")
        let paths = (seen["all"]?.arrayValue ?? []).compactMap(\.stringValue)
        expectEqual(paths, [".canvas/lens.py", "README.md", "notes.txt", "src/a.txt", "src/deep/b.txt", "src/deep/c.md", "x y/space.txt"], "the commit's paths, sorted")
        expectEqual((seen["deep"]?.arrayValue ?? []).compactMap(\.stringValue), ["src/a.txt", "src/deep/b.txt"], "** crosses folders, and matches none")
        expectEqual((seen["top"]?.arrayValue ?? []).compactMap(\.stringValue), ["notes.txt"], "* stays in a folder")
        expectEqual((seen["any"]?.arrayValue ?? []).compactMap(\.stringValue), ["README.md", "src/deep/c.md"])
        expectEqual((seen["one"]?.arrayValue ?? []).compactMap(\.stringValue), ["src/a.txt"])

        // a spec.py is the old way: refused before anything is asked of the app, saying where its names go
        try write("TITLE = 'x'\n", to: repo.appendingPathComponent(".canvas/spec.py"))
        let calls = driverCalls(log).count
        let refused = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(refused.status, 1, refused.output)
        expect(refused.error.contains("spec.py") && refused.error.contains(".canvas/lens.py") && refused.error.contains("lenskit.default.digest"), refused.error)
        expectEqual(driverCalls(log).count, calls, "the driver was not asked")
    },
    test("the settings: keys read and handed to the driver, each beaten by its option, an unknown key warned, a bad value refused naming its key") {
        let folder = try scratchFolder("settings")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        try putScan(tinyModel, in: kept)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        let settings = repo.appendingPathComponent(".canvas/ingest.json")
        @MainActor func ingestLine(_ arguments: [String] = []) throws -> (process: ProcessOutput, line: String) {
            let before = driverCalls(log).count
            let process = try ingest([repo.path, "--scan", handScan(kept)] + arguments, with: script, environment: env)
            expectEqual(process.status, 0, process.output + process.error)
            let calls = driverCalls(log)
            expectEqual(calls.count, before + 1, "the driver is asked once, to draw the whole: \(calls)")
            return (process, calls.last ?? "")
        }

        // the keys: the window is the driver's --view; the ranks and the drawing's name are written into the graph document, which the driver
        // draws from (`all <run>/graph.json --out <run>/out`), the drawing's name being in it; the dial that was is a key no more
        try write(#"{"scanner": "swift", "mess": 0.5, "ranks": "columns", "window": [1000, 700], "drawing": "mine", "colour": "red"}"#, to: settings)
        let read = try ingestLine()
        expect(read.line.hasPrefix("all ") && read.line.contains("\(kept.path)/runs/") && read.line.contains("/graph.json --out ") && read.line.contains("/out"), "a run's own folder holds its graph and its out: \(read.line)")
        expect(read.line.contains("--view 1000x700") && !read.line.contains("--on"), "the window is the driver's option: \(read.line)")
        for gone in ["--board", "--new-file", "--replace", "--records", "--mess", "--ranks"] { expect(!read.line.contains(gone), "\(gone) is not the driver's to be told: \(read.line)") }
        expect(read.process.error.contains("unknown key \"colour\"") && read.process.error.contains("unknown key \"mess\""), "an unknown key is said: \(read.process.error)")
        var graph = try json(try lastRun(in: kept).appendingPathComponent("graph.json"))
        expectEqual(graph["drawing"], "mine", "the settings name the drawing, in the document")
        expectEqual(graph["layout"], ["ranks": "columns"], "and the ranks are its layout")

        // an option given beats the setting it is for, and only that one
        let beaten = try ingestLine(["--ranks", "rows", "--window", "900x600", "--drawing", "other", "--on", "Notes", "--board", "7"])
        expect(beaten.line.contains("--view 900x600") && beaten.line.contains("--on Notes") && beaten.line.contains("--board 7"), beaten.line)
        expect(!beaten.line.contains("1000x700"), "and the setting is not passed as well: \(beaten.line)")
        graph = try json(try lastRun(in: kept).appendingPathComponent("graph.json"))
        expectEqual(graph["drawing"], "other")
        expectEqual(graph["layout"], ["ranks": "rows"])
        let partly = try ingestLine(["--drawing", "other"])
        expect(partly.line.contains("--view 1000x700") && !partly.line.contains("--on") && !partly.line.contains("--board"), partly.line)
        graph = try json(try lastRun(in: kept).appendingPathComponent("graph.json"))
        expectEqual(graph["drawing"], "other")
        expectEqual(graph["layout"], ["ranks": "columns"], "only the option's one beats its setting")

        // no window: the driver is not told one, and asks the app's
        try write(#"{"scanner": "swift"}"#, to: settings)
        let bare = try ingestLine()
        expect(!bare.line.contains("--view") && !bare.line.contains("--on"), "no setting, no option: \(bare.line)")
        graph = try json(try lastRun(in: kept).appendingPathComponent("graph.json"))
        expectEqual(graph["drawing"], "repo", "no name given: the repository's folder name")
        expect(graph["layout"] == nil, "and no layout")
        try FileManager.default.removeItem(at: settings)
        let none = try ingestLine()
        expect(!none.line.contains("--view"), "with no settings file at all: \(none.line)")

        // a bad value is refused, naming its key, before the driver is asked anything
        let calls = driverCalls(log).count
        let bad: [(key: String, settings: String)] = [
            ("scanner", #"{"scanner": "ruby"}"#), ("window", #"{"window": [1440]}"#), ("window", #"{"window": [0, 700]}"#), ("window", #"{"window": "big"}"#),
            ("ranks", #"{"ranks": "diagonal"}"#), ("scip", #"{"scip": "make an index"}"#),
            ("prepare", #"{"prepare": 3}"#), ("drawing", #"{"drawing": 3}"#), ("drawing", #"{"drawing": "  "}"#), ("window", #"{"window": [1e400, 5]}"#), ("window", #"{"window": [5, 99999999999]}"#),
            ("window", #"{"window": [NaN, 5]}"#),
        ]
        for (key, text) in bad {
            try write(text, to: settings)
            let refused = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
            expectEqual(refused.status, 1, "\(text): \(refused.output)")
            expect(refused.error.contains("\"\(key)\""), "\(text) is refused naming \(key): \(refused.error)")
            expect(!refused.error.contains("Traceback"), "\(text) is refused in words, not with a traceback: \(refused.error)")
        }
        try write("{not json", to: settings)
        let broken = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(broken.status, 1, broken.output)
        expect(broken.error.contains("ingest.json"), broken.error)
        expectEqual(driverCalls(log).count, calls, "none of them got as far as the driver")
    },
    test("what to scan with: a Package.swift is Swift's without settings, anything else is refused with what to write, scip runs its command at the checkout's root, and prepare runs first") {
        let folder = try scratchFolder("scanner")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        let settings = repo.appendingPathComponent(".canvas/ingest.json")

        // a folder that is no repository is named, not "the current folder"
        let away = folder.appendingPathComponent("no/such/folder").path
        let notThere = try ingest([away], with: script, environment: env)
        expectEqual(notThere.status, 1, notThere.output)
        expect(notThere.error.contains("\(away) is not in a git repository") && !notThere.error.contains("the current folder"), notThere.error)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("plain"), withIntermediateDirectories: true)
        let notGit = try ingest([folder.appendingPathComponent("plain").path], with: script, environment: env)
        expect(notGit.error.contains("plain is not in a git repository"), notGit.error)

        // no settings, no Package.swift: nothing to go by, and nothing asked of the app
        let nothing = try ingest([repo.path], with: script, environment: env)
        expectEqual(nothing.status, 1, nothing.output)
        expect(nothing.error.contains(".canvas/ingest.json") && nothing.error.contains("\"scanner\"") && nothing.error.contains("scip"), "it says what to write: \(nothing.error)")
        expect(driverCalls(log).isEmpty && runFolders(in: kept).isEmpty, "refused before anything was asked or made")
        // settings that name a scanner it can't use
        try write(#"{"scanner": "swift"}"#, to: settings)
        let noPackage = try ingest([repo.path], with: script, environment: env)
        expectEqual(noPackage.status, 1, noPackage.output)
        expect(noPackage.error.contains("Package.swift"), noPackage.error)
        try write(#"{"scanner": "scip"}"#, to: settings)
        let noCommand = try ingest([repo.path], with: script, environment: env)
        expectEqual(noCommand.status, 1, noCommand.output)
        expect(noCommand.error.contains("\"scip\""), noCommand.error)
        expect(driverCalls(log).isEmpty, "and none of them asked the driver")

        // scip: the command runs at the checkout's root, with {index} the file the scan is read from (this one writes none that
        // means anything, so the scan has no module in it)
        try write(#"{"scanner": "scip", "scip": "pwd > where.txt; echo made > {index}"}"#, to: settings)
        let scip = try ingest([repo.path], with: script, environment: env)
        expectEqual(scip.status, 0, scip.output + scip.error)
        expect(scip.output.contains("modules 0"), "the index was scanned: \(scip.output)")
        expectEqual(try String(contentsOf: kept.appendingPathComponent("index/index.scip"), encoding: .utf8), "made\n")
        let checkout = kept.appendingPathComponent("checkout")
        let ranIn = try String(contentsOf: checkout.appendingPathComponent("where.txt"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        expectEqual(realPath(URL(fileURLWithPath: ranIn)), realPath(checkout), "at the checkout's root, the commit's code and never the working tree")
        expect(!FileManager.default.fileExists(atPath: repo.appendingPathComponent("where.txt").path), "nothing is written in the repository")
        let sha = try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        let scans = try FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)
        expect(scans.count == 1 && scans[0].hasSuffix(".json") && scans[0].contains("-scip-") && !scans[0].hasPrefix(sha), "and the scan is kept by the commit's code and the scanner: \(scans)")
        expect(scip.output.contains("checking out \(sha.prefix(12))"), scip.output)

        // the command runs in a shell of its own, as prepare does: none of ingest's variables are in it (CACHE is ingest's; a name nobody
        // set is empty there, where in ingest's own shell, which stops on one, it would end the run)
        try write(#"{"scanner": "scip", "scip": "printf '%s' \"${CACHE-unset}\" > env.txt; echo \"$NOBODY_SET_THIS\"; echo made > {index}"}"#, to: settings)
        let own = try ingest([repo.path], with: script, environment: env)
        expectEqual(own.status, 0, own.output + own.error)
        expectEqual(try String(contentsOf: checkout.appendingPathComponent("env.txt"), encoding: .utf8), "unset", "ingest's variables are not the command's")
        // the last index is never read as the next commit's: a command that exits 0 and writes none is refused, and nothing is kept
        let scansBefore = try FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)
        try git(repo, ["commit", "-q", "--allow-empty", "-m", "next"])
        let next = try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        try write(#"{"scanner": "scip", "scip": "true # {index}"}"#, to: settings)
        let stale = try ingest([repo.path], with: script, environment: env)
        expectEqual(stale.status, 1, stale.output + stale.error)
        expect(stale.error.contains("wrote no index"), stale.error)
        expect(!FileManager.default.fileExists(atPath: kept.appendingPathComponent("index/index.scip").path), "the old index was removed before the command")
        let keptScans = try FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)
        expectEqual(keptScans.sorted(), scansBefore.sorted(), "and no scan is kept for the commit: \(keptScans) (\(next))")

        // prepare runs first, and a failing one stops the run before the scanner
        try write(#"{"scanner": "scip", "prepare": "echo ready > prepared.txt; exit 3", "scip": "echo ran > scanned.txt; echo made > {index}"}"#, to: settings)
        let prepared = try ingest([repo.path], with: script, environment: env)
        expectEqual(prepared.status, 1, prepared.output)
        expect(prepared.error.contains("prepare"), prepared.error)
        expect(FileManager.default.fileExists(atPath: checkout.appendingPathComponent("prepared.txt").path) && !FileManager.default.fileExists(atPath: checkout.appendingPathComponent("scanned.txt").path), "prepare ran, and the scanner did not")
    },
    test("what a run's commands say is kept, not said: prepare's and the indexer's output go to the run's folder, said only when they fail (their end), a lens's warnings past twenty go to a file, and the scan says what the index left out") {
        let folder = try scratchFolder("quiet")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        // an install that prints a line a package, as a yarn install does
        let chatty = folder.appendingPathComponent("chatty.sh")
        try write("i=0; while [ $i -lt 300 ]; do echo \"fetching package $i\"; i=$((i+1)); done\n", to: chatty)
        let settings = repo.appendingPathComponent(".canvas/ingest.json")
        try write(#"{"scanner": "scip", "prepare": "sh \#(chatty.path)", "scip": "sh \#(chatty.path) && echo made > {index}"}"#, to: settings)
        let quiet = try ingest([repo.path], with: script, environment: env)
        expectEqual(quiet.status, 0, quiet.output + quiet.error)
        expect(!quiet.output.contains("fetching package") && !quiet.error.contains("fetching package"), "what the commands print is not said: \(quiet.output)\(quiet.error)")
        expect(quiet.output.contains("prepare.log") && quiet.output.contains("scip.log"), "the steps say where it goes: \(quiet.output)")
        let newest = try lastRun(in: kept)
        for name in ["prepare.log", "scip.log"] {
            expect(try String(contentsOf: newest.appendingPathComponent(name), encoding: .utf8).contains("fetching package 299"), "\(name) holds all of it")
        }
        // a prepare that fails says the end of what it said, and where the rest is
        try write(#"{"scanner": "scip", "prepare": "sh \#(chatty.path) && echo the last words && exit 3", "scip": "echo made > {index}"}"#, to: settings)
        let failed = try ingest([repo.path], with: script, environment: env)
        expectEqual(failed.status, 1, failed.output)
        expect(failed.error.contains("fetching package 299") && failed.error.contains("the last words") && !failed.error.contains("fetching package 0\n"), "its last 40 lines: \(failed.error)")
        expect(failed.error.contains("prepare command failed") && failed.error.contains("prepare.log"), failed.error)

        // a lens that warns 25 times: the first 20 said, all of them in a file beside the digest
        try putScan(tinyModel, in: kept)
        try write("from lenskit import Graph\n\ndef digest(scan, repo):\n    d = Graph('warned')\n    for i in range(25):\n        d.warn('warning %02d' % i)\n    return d.finish()\n", to: repo.appendingPathComponent(".canvas/lens.py"))
        let warned = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(warned.status, 0, warned.output + warned.error)
        let file = try lastRun(in: kept).appendingPathComponent("lens-warnings.txt")
        expect(warned.error.contains("lens: warning 19\n") && !warned.error.contains("lens: warning 20") && warned.error.contains("lens: and 5 more warnings (all 25: \(file.path))"), warned.error)
        expectEqual(try String(contentsOf: file, encoding: .utf8).split(separator: "\n").count, 25)

        // the scan says what the index left out: a source file no project took in (one config file in .js a project took in doesn't make the
        // scripts in .js sources), and packages whose declared dependencies on each other it has no use of
        let tree = try makeRepository("tree", in: folder, files: [
            "packages/a/package.json": #"{"name": "@x/a", "dependencies": {"@x/b": "1", "@x/c": "1"}}"#,
            "packages/b/package.json": #"{"name": "@x/b", "dependencies": {"@x/c": "1"}}"#,
            "packages/c/package.json": #"{"name": "@x/c"}"#,
            "packages/a/src/a.ts": "export const a = 1\n", "packages/b/src/b.ts": "export const b = 1\n", "packages/c/src/c.ts": "export const c = 1\n",
            "packages/d/src/d.ts": "export const d = 1\n", "packages/a/src/a.test.ts": "it('works')\n",
            "jest.config.js": "module.exports = {}\n", "scripts/release.js": "run()\n", "scripts/clean.js": "run()\n"])
        let said = try run(URL(fileURLWithPath: python), ["-B", "-c", """
            import sys
            sys.path.insert(0, sys.argv[1])
            from scip_read import not_indexed, unconnected
            ix = {'documents': [{'path': 'packages/%s/src/%s.ts' % (p, p)} for p in 'abc'] + [{'path': 'jest.config.js'}]}
            paths = {'@x/a': 'packages/a/src', '@x/b': 'packages/b/src', '@x/c': 'packages/c/src'}
            print(not_indexed(sys.argv[2], ix))
            print(unconnected(sys.argv[2], paths, {}))
            print(unconnected(sys.argv[2], paths, {'@x/a': {'@x/b'}}))
            """, ingestSkill("scanners").path, tree.path])
        expectEqual(said.status, 0, said.error)
        let lines = said.output.split(separator: "\n").map(String.init)
        expectEqual(lines.first, "scan: not in the index: 1 of the commit's 4 .ts files, tests aside (no project the indexer read takes them in), in packages/d/src (1)")
        expect(lines.count == 3 && lines[1].hasPrefix("scan: the index barely connects the packages: of the 3 dependencies their package.json files declare on each other, the index found a use of 0."), "\(lines)")
        expectEqual(lines.last, "None", "a fifth of them used is enough")
    },
])

@MainActor let ingestLensTests = Suite("canvas-ingest: the default lens against its fixtures, and lenses refused or raising", [
    test("the Swift scanner's cards and calls: a card for each type in each file it is written in and one for a file's free functions, a row for each method another card calls, told apart by name over all the card's methods, its labels the symbol's and an unlabeled parameter its own name, a call for what a row asks of another card through its own helpers, and one from the card for a call no row leads to") {
        let folder = try scratchFolder("cards")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("repo", in: folder, files: [
            "Package.swift": "// swift-tools-version: 5.9\nimport PackageDescription\nlet package = Package(name: \"Carded\", targets: [\n    .target(name: \"Core\"),\n    .target(name: \"Kit\", dependencies: [\"Core\"]),\n])\n",
            "Sources/Core/Store.swift": """
                /// Keeps things. And more.
                public struct Store {
                    public init(size: Int) { load() }
                    private func load() {}
                    public func put(_ number: Double) {}
                    public func put(_ key: String, value: Int) { check(key) }
                    public func put(all keys: [String]) {}
                    private func check(_ key: String) { Log.note(key) }
                    public func untouched() {}
                }
                enum Log {
                    static func note(_ text: String) {}
                }
                public func watch(when: (@MainActor (Int, String) -> Bool)? = nil, _ change: @escaping (Int, String) -> Void, @Built body: () -> Int) -> (Int) -> Bool { { _ in true } }
                public func pieces(of text: String, at mark: String = ",") -> [String] { [] }
                public func a(f: String = ")", b: Int) {}
                public func less(x: Bool = 1 < 2, y: Int = 0 /* ) */) -> Int { 0 }
                public func link(to url: String = "https://x", // ) , (
                                 then next: Int = 0) async throws -> [String: Int] { [:] }
                public func scaled(_ scale: Double) -> Double { scale }
                public func paired(_ pairs: [String: (Int, Int)] = [:], to other: Int) {}
                public func flagged(_ a: Bool = 1 < 2, _ b: Int) {}
                public func unread(_ made: Any = Dictionary<String, Int>(), to other: Int) {}
                @resultBuilder public enum Listed<T> { public static func buildBlock(_ value: Int) -> Int { value } }
                public func built(@Listed<Int> _ body: () -> Int) {}
                public struct Sized { public init?(_ size: Int) { Log.note(\"\") }; public static func + (a: Sized, b: Sized) -> Sized { a } }
                public func first() -> Int { 1 }; public func second<T: Sequence>(all: T) -> String where T.Element == Int { "" }
                @resultBuilder public enum Built {
                    public static func buildBlock(_ value: Int) -> Int { value }
                }

                """,
            "Sources/Core/Store+Extra.swift": "extension Store {\n    public func sum() -> Int {\n        put(\"a\", value: 1)\n        return 1\n    }\n}\n",
            "Sources/Kit/Lazy.swift": """
                import Core
                import Observation

                @Observable final class Watched {
                    var seen = 0
                }
                struct Lazy {
                    var total: Int { Store(size: 2).sum() }
                    static var shared: Int { _ = watch({ _, _ in }) { 2 }; return 1 }
                    var behind: Int { helper() }
                    private func helper() -> Int { Store(size: 3).sum() }
                }
                final class Ending {
                    deinit { _ = Store(size: 4).sum() }
                }
                func touch(_ watched: Watched) { watched.seen += 1 }

                """,
            "Sources/Kit/Lazy+Watched.swift": """
                extension Watched {
                    func peek() { access(keyPath: \\.seen) }
                }

                """,
            "Sources/Kit/Kit.swift": "import Core\n\npublic func run() {\n    let store = Store(size: 1)\n    store.put(\"x\", value: 2)\n    store.put(\"y\", value: 3)\n    store.put(all: [])\n    _ = store.sum()\n    _ = watch({ _, _ in }) { 1 }\n    _ = pieces(of: \"\")\n    a(b: 1)\n    _ = less()\n    Task { _ = try await link() }\n    _ = first()\n    _ = second(all: [1])\n    _ = scaled(1)\n    paired(to: 1)\n    flagged(true, 1)\n    unread(to: 1)\n    built { 1 }\n    if let one = Sized(1) { _ = one + one }\n}\n\nstruct Quiet {\n    var one = 1\n}\n",
        ])
        let scratch = folder.appendingPathComponent("index"), scan = folder.appendingPathComponent("scan.json")
        let sdk = (try? String(contentsOfFile: "build/.sdk", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        @MainActor func scanner(_ script: String, _ arguments: [String]) throws {
            let done = try run(URL(fileURLWithPath: python), ["-s", "-B", ingestSkill("scanners").appendingPathComponent(script).path] + arguments,
                               environment: sdk.map { ["SDKROOT": $0] } ?? [:], timeout: 280)
            expectEqual(done.status, 0, done.output + done.error)
        }
        try scanner("swift_analyze.py", [repo.path, scan.path])
        try scanner("swift_index_build.py", [repo.path, scratch.path])
        try scanner("swift_index_read.py", [scratch.appendingPathComponent("store").path, scan.path, repo.path])
        let made = try json(scan)
        let cards = made["cards"]?.arrayValue ?? []
        let said = cards.map { card in
            "\(card["file"]?.arrayValue?.compactMap(\.stringValue).joined(separator: "/") ?? "") \(card["title"]?.stringValue ?? "") \(card["kind"]?.stringValue ?? ""): "
                + (card["rows"]?.arrayValue ?? []).compactMap { $0["line"]?.stringValue }.joined(separator: "; ")
        }
        expectEqual(said, [
            "Core/Store+Extra.swift Store+Extra extension: sum() → Int",
            "Core/Store.swift Log type: note(text)",
            "Core/Store.swift Sized type: init(size); +(a, b) → Sized",
            "Core/Store.swift Store type: put\u{200B}(key, value); put\u{200B}\u{200B}(all)",
            "Core/Store.swift Store functions functions: watch(when, change, body) → (Int) -> Bool; pieces(of, at) → [String]; a(f, b); less(x, y) → Int; "
                + "link(to, then) → [String: Int]; scaled(scale) → Double; paired(pairs, to); flagged(a, b); unread(_, to); built(body); first() → Int; second(all) → String",
            "Kit/Kit.swift Kit functions functions: run()",
            "Kit/Lazy.swift Ending type: ",
            "Kit/Lazy.swift Lazy type: ",
        ], "an initializer, a helper, a method nothing calls and a type with nothing to say have no row, nor has what a macro makes; a card with calls and no row has none")
        expectEqual(cards.map { $0["name"] ?? .null }, ["Store", "Log", "Sized", "Store", .null, .null, "Ending", "Lazy"])
        expectEqual(cards[3]["doc"], "Keeps things.")
        expectEqual(cards[3]["line"], 2)
        let calls = (made["calls"]?.arrayValue ?? []).map { call in
            func end(_ end: JSON?) -> String {
                let pair = end?.arrayValue ?? []
                return "\(cards[pair.first?.intValue ?? 0]["title"]?.stringValue ?? "")" + (pair.last?.stringValue.map { ".\($0)" } ?? "")
            }
            return "\(end(call["from"])) > \(end(call["to"])) x\(call["count"]?.intValue ?? 0)"
        }
        expectEqual(calls, [
            "Store+Extra.sum > Store.put\u{200B} x1",
            "Sized.init > Log.note x1",
            "Store.put\u{200B} > Log.note x1",
            "Kit functions.run > Store+Extra.sum x1",
            "Kit functions.run > Sized.+ x1",
            "Kit functions.run > Store.put\u{200B} x2",
            "Kit functions.run > Store.put\u{200B}\u{200B} x1",
            "Kit functions.run > Store functions.a x1",
            "Kit functions.run > Store functions.built x1",
            "Kit functions.run > Store functions.first x1",
            "Kit functions.run > Store functions.flagged x1",
            "Kit functions.run > Store functions.less x1",
            "Kit functions.run > Store functions.link x1",
            "Kit functions.run > Store functions.paired x1",
            "Kit functions.run > Store functions.pieces x1",
            "Kit functions.run > Store functions.scaled x1",
            "Kit functions.run > Store functions.second x1",
            "Kit functions.run > Store functions.unread x1",
            "Kit functions.run > Store functions.watch x1",
            "Ending > Store+Extra.sum x1",
            "Lazy > Store+Extra.sum x2",
            "Lazy > Store functions.watch x1",
        ], "a call made in a property or a deinit, or in a helper only those reach, is from the card")
    },
    test("the default lens on a scan with cards: files are frames of the type File holding their class cards, calls run from row to row, a use with no call is a quiet link, a module without cards keeps notes, a large module is in parts, and past the most a document may have files are notes") {
        let folder = try scratchFolder("carded")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("repo", in: folder)
        @MainActor func draw(_ name: String, modules: [(String, [String])], uses: [(String, String)], cards: [(String, String)], calls: [(Int, Int)]) throws -> (nodes: [JSON], edges: [JSON], said: String) {
            func pair(_ path: String) -> JSON { .array(path.split(separator: "/", maxSplits: 1).map { .string(String($0)) }) }
            let scan: JSON = .object([
                "language": "swift",
                "modules": .array(modules.map { name, deps in .object(["name": .string(name), "path": .string("Sources/\(name)"), "deps": .array(deps.map { .string($0) }), "test": false, "layer": .null, "doc": .null, "folders": [:]]) }),
                "files": .array(Set(uses.flatMap { [$0.0, $0.1] } + cards.map(\.0)).sorted().map { path in
                    let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
                    return .object(["module": .string(parts[0]), "rel": .string(parts[1]), "path": .string("Sources/\(path)"), "lines": 3, "doc": .null, "decls": []])
                }),
                "uses": .array(uses.map { .object(["from": pair($0.0), "to": pair($0.1), "names": ["x"]]) }),
                "cards": .array(cards.map { .object(["file": pair($0.0), "name": .string($0.1), "title": .string($0.1), "kind": "type", "line": 1, "doc": .null,
                                                     "rows": [["name": "go", "line": "go() → Int"]]]) }),
                "calls": .array(calls.map { .object(["from": .array([.number(Double($0.0)), "go"]), "to": .array([.number(Double($0.1)), "go"]), "count": 1]) }),
            ])
            let scanFile = folder.appendingPathComponent("\(name).scan.json"), graph = folder.appendingPathComponent("\(name).graph.json")
            try write(scan.compactText, to: scanFile)
            let made = try lensRunner(repo, scan: scanFile, graph: graph)
            expectEqual(made.status, 0, made.output + made.error)
            let document = try json(graph)
            return (document["nodes"]?.arrayValue ?? [], document["edges"]?.arrayValue ?? [], made.error)
        }
        let small = try draw("small", modules: [("App", ["Core"]), ("Core", []), ("Bare", [])],
                             uses: [("App/Main.swift", "Core/Store.swift"), ("App/ui/Extra.swift", "Core/Store.swift"), ("App/Main.swift", "Bare/Const.swift"), ("Core/Empty.swift", "Core/Store.swift")],
                             cards: [("App/Main.swift", "Main"), ("Core/Store.swift", "Store")], calls: [(0, 1)])
        func node(_ key: String, _ nodes: [JSON]) -> JSON? { nodes.first { $0["key"] == .string(key) } }
        let main = try require(node("file:Sources/App/Main.swift", small.nodes))
        expectEqual(main["kind"], "frame")
        expectEqual(main["layout"], ["stands": true])
        expectEqual(main["props"], ["title": "Main.swift", "is": ["type:File"], "fieldValues": ["path": "Sources/App/Main.swift", "lines": 3]])
        let card = try require(node("class:Sources/App/Main.swift#Main", small.nodes))
        expectEqual(card["in"], main["key"])
        expectEqual(card["kind"], "class")
        expectEqual(card["props"], ["title": "Main", "methods": "go() → Int"])
        expectEqual(node("file:Sources/Core/Empty.swift", small.nodes)?["kind"], "frame", "a file without a card is a frame all the same")
        expectEqual(node("file:Sources/Bare/Const.swift", small.nodes)?["kind"], "sticky-note", "a module with no cards keeps notes")
        expectEqual(node("file:Sources/App/ui/Extra.swift", small.nodes)?["in"], "module:App", "and files that are frames are in no folder frame")
        let store: JSON = "file:Sources/Core/Store.swift", extra: JSON = "file:Sources/App/ui/Extra.swift"
        expect(small.edges.contains(["from": "class:Sources/App/Main.swift#Main", "fromRow": "go", "to": "class:Sources/Core/Store.swift#Store", "toRow": "go", "props": ["channel": "calls"]]), "\(small.edges)")
        expect(small.edges.contains(["from": extra, "to": store, "layout": ["quiet": true]]), "a use with no call: \(small.edges)")
        expect(!small.edges.contains { $0["from"] == main["key"] && $0["to"] == store }, "a file that calls another has its calls and no link")
        expect(small.edges.contains(["from": main["key"] ?? .null, "to": "file:Sources/Bare/Const.swift", "props": ["channel": "none"], "layout": ["weight": 1]]),
               "a frame and a note share no channel: \(small.edges)")
        expect(small.edges.contains(["from": "module:App", "to": "module:Core"]), "the modules' imports stay: \(small.edges)")

        // parts: past 60 files, or 150 cards, below the one folder all are in; a file beside the folders is a part of its own
        let many = (0..<76).map { ("Core/src/\($0 % 2 == 0 ? "a" : "b")/F\($0).swift", "T\($0)") } + [("Core/src/Loose.swift", "Loose"), ("Core/src/a.swift", "A")]
        let parts = try draw("parts", modules: [("Core", [])], uses: [], cards: many + many.map { ($0.0, $0.1 + "2") }, calls: [])
        let boards = parts.nodes.filter { $0["kind"] == "subboard" && $0["key"] != "board:Code types" }
        expectEqual(boards.compactMap { $0["key"]?.stringValue }, ["module:Core", "module:Core/src/Loose", "module:Core/src/a", "module:Core/src/b"])
        expectEqual(boards.compactMap { $0["props"]?["title"]?.stringValue }, ["Core", "Loose", "a", "b"])
        expect(boards.dropFirst().allSatisfy { $0["in"] == "module:Core" }, "\(boards)")
        expectEqual(node("file:Sources/Core/src/Loose.swift", parts.nodes)?["in"], "module:Core/src/Loose")
        func said(_ key: String) -> String { boards.first { $0["key"] == .string(key) }?["props"]?["description"]?.stringValue ?? "" }
        expect(said("module:Core/src/Loose").contains(": a file of "), said("module:Core/src/Loose"))
        expect(said("module:Core/src/a").contains(": a folder of "), "a.swift beside a/ is one of what the board holds: \(said("module:Core/src/a"))")

        // past the most a document may have: notes, and said
        let over = try draw("over", modules: [("Core", [])], uses: [], cards: (0..<4000).map { ("Core/One.swift", "T\($0)") }, calls: [])
        expect(!over.nodes.contains { $0["kind"] == "class" }, "no class cards")
        expectEqual(node("file:Sources/Core/One.swift", over.nodes)?["kind"], "sticky-note")
        expect(over.said.contains("files are drawn as notes, with no class cards"), over.said)
    },
    test("the default lens makes the graph documents its fixtures hold, byte for byte: every fixture scan, and the overrides a spec.py once gave") {
        // The documents and what the lens said are checked in (Fixtures/ingest-lens, `<name>.graph.json` and `<name>.said`): the document the
        // runner writes for the scan (tiny, awkward, awkward with a big module) and for the overrides, and standard error. They are written
        // by this test, never by hand: CANVAS_WRITE_INGEST_LENS=1 writes them instead of holding them (mise run skill:lens-fixtures).
        // The lens's structure (keys by the code, every `in` and end a key, no id, source or naming report) is Scripts/lenses.py's.
        let writing = ProcessInfo.processInfo.environment["CANVAS_WRITE_INGEST_LENS"] == "1"
        let folder = try scratchFolder("parity")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("project", in: folder)
        let long = "@my-company/" + String(repeating: "very-long-package-name-", count: 4) + "x"
        let scans = ["tiny": tinyModel, "awkward": awkwardModel(long: long, big: false), "awkward-big": awkwardModel(long: long, big: true)]
        @MainActor func hold(_ name: String, _ made: ProcessOutput, _ graph: URL) throws {
            expectEqual(made.status, 0, made.output + made.error)
            let document = try String(contentsOf: graph, encoding: .utf8)
            if writing {
                try write(document, to: lensFixture(name, "graph.json"))
                try write(made.error, to: lensFixture(name, "said"))
                return
            }
            expect(document == (try String(contentsOf: lensFixture(name, "graph.json"), encoding: .utf8)), "\(name): the document differs from its fixture's (CANVAS_WRITE_INGEST_LENS=1 writes them again, if the lens was meant to change)")
            expectEqual(made.error, try String(contentsOf: lensFixture(name, "said"), encoding: .utf8), "\(name): what the lens said")
            expectEqual(try json(graph)["drawing"], "repo", "the runner's name for the drawing, the lens having none")
        }
        for (name, scan) in scans.sorted(by: { $0.key < $1.key }) {
            let scanFile = folder.appendingPathComponent("\(name).scan.json"), graph = folder.appendingPathComponent("\(name).graph.json")
            try write(scan, to: scanFile)
            try hold(name, try lensRunner(repo, scan: scanFile, graph: graph), graph)
        }
        // a spec.py's names (BANDS, GROUPS, PURPOSES, FOLDER_BOARDS, BY_MODULE and LAYER_NAMES, as the old lens read them), as the arguments of
        // default.digest (a TITLE is `drawing` now, and the runner gives it a name otherwise)
        let scanFile = folder.appendingPathComponent("tiny.scan.json")
        let specRepo = try makeRepository("spec", in: folder)
        try write("""
            from lenskit import default

            def digest(scan, repo):
                return default.digest(scan, repo, bands=[("Apps", ["App", "Ghost"]), ("Foundations", ["Core"])],
                                      groups={"App": [("Screens", ["Screen.swift"], [])]},
                                      purposes={"App": "Draws the screens @[x]", "Core": "Keeps the models", "Nowhere": "x"},
                                      folder_boards={"Core": ["Hidden"]}, by_module=[("Core", "Store.swift")],
                                      layer_names={"x": "y"})
            """, to: specRepo.appendingPathComponent(".canvas/lens.py"))
        let specGraph = folder.appendingPathComponent("spec.graph.json")
        let lensed = try lensRunner(specRepo, scan: scanFile, graph: specGraph, lens: specRepo.appendingPathComponent(".canvas/lens.py"))
        try hold("spec", lensed, specGraph)
        for said in ["Ghost", "Nowhere", "Hidden", "leave out Main.swift"] {
            expect(lensed.error.contains(said), "said: \(said)\n\(lensed.error)")
        }
        // the drawing's name: the lens's own beats the runner's default, and the settings' (--drawing) beats the lens's
        try write("from lenskit import default\n\ndef digest(scan, repo):\n    return default.digest(scan, repo, drawing='Spec drawing')\n", to: specRepo.appendingPathComponent(".canvas/named.py"))
        let named = specRepo.appendingPathComponent(".canvas/named.py")
        _ = try lensRunner(specRepo, scan: scanFile, graph: folder.appendingPathComponent("named.json"), lens: named)
        expectEqual(try json(folder.appendingPathComponent("named.json"))["drawing"], "Spec drawing")
        _ = try lensRunner(specRepo, scan: scanFile, graph: folder.appendingPathComponent("beaten.json"), lens: named, extra: ["--drawing", "From settings"])
        expectEqual(try json(folder.appendingPathComponent("beaten.json"))["drawing"], "From settings")
        // an argument the default lens has not got is a TypeError that says which are
        try write("from lenskit import default\n\ndef digest(scan, repo):\n    return default.digest(scan, repo, colour='red')\n", to: specRepo.appendingPathComponent(".canvas/typo.py"))
        let typo = try lensRunner(specRepo, scan: scanFile, graph: folder.appendingPathComponent("typo.json"), lens: specRepo.appendingPathComponent(".canvas/typo.py"))
        expectEqual(typo.status, 1, typo.output)
        expect(typo.error.contains("colour") && typo.error.contains("bands, purposes"), typo.error)
    },
    test("the default lens told what kind of module each is: a type built on Module for each role, its color on the module's card, its parts' and what is drawn for it elsewhere, a row of names under the bands, and gray for what has no role") {
        let folder = try scratchFolder("told")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("told", in: folder, files: [".canvas/lens.py": """
            from lenskit import default

            def digest(scan, repo):
                return default.digest(scan, repo, folder_boards={"Core": ["Store"]}, roles=[
                    ("Shell", "What starts.", "#C2570C", ["App", "Ghost"]), ("Library", "What others use.", "#7C3AED", ["Core", "App"]), ("Nobody", "None.", "#000000", ["Ghost"])])
            """])
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        try write(tinyModel.replacingOccurrences(of: "{\"name\": \"Core\"", with: "{\"name\": \"Loose\", \"path\": \"Sources/Loose\", \"deps\": [], \"test\": false, \"layer\": null, \"files\": [], \"lines\": 0, \"doc\": null, \"folders\": {}},\n  {\"name\": \"Core\""), to: scan)
        let made = try lensRunner(repo, scan: scan, graph: graph, lens: repo.appendingPathComponent(".canvas/lens.py"))
        expectEqual(made.status, 0, made.output + made.error)
        for said in ["roles name modules the code lacks, passed over: Ghost, Ghost", "roles give App two: it stays Shell, not Library", "roles leave out Loose: gray, of the type Module alone"] {
            expect(made.error.contains(said), "\(said)\n\(made.error)")
        }
        let nodes = try json(graph)["nodes"]?.arrayValue ?? []
        @MainActor func node(_ key: String) throws -> JSON { try require(nodes.first { $0["key"] == .string(key) }, "no \(key): \(nodes.compactMap { $0["key"]?.stringValue })") }
        func look(_ color: String) -> JSON { ["look": ["frame": ["color": .string(color)], "edge": ["color": .string(color)]]] }
        for (module, type, color) in [("App", "Shell", "#C2570C"), ("Core", "Library", "#7C3AED")] {
            let card = try node("module:\(module)")
            expectEqual(card["props"]?["is"], .array([.string("type:\(type)")]))
            expectEqual(card["layout"], look(color), "what is drawn for \(module) on other boards")
            expectEqual(card["props"]?["color"], nil, "its type says it")
            let note = try node("type:\(type)")
            expectEqual(note["in"], "board:Code types")
            expectEqual(note["props"]?["is"], ["type:Module"], "so it has Module's formulas, and a query for Modules finds the card")
            expectEqual(note["props"]?["schema"], ["type": "object", "properties": ["$color": ["const": .string(color)]]])
        }
        let part = try node("module:Core/Store"), loose = try node("module:Loose")
        expectEqual(part["props"]?["is"], ["type:Module"], "a part of a Library isn't one")
        expectEqual(part["props"]?["color"], "#7C3AED")
        expectEqual(part["layout"], nil, "it has its module's look by being in it")
        expectEqual(loose["props"]?["is"], ["type:Module"])
        expectEqual(loose["layout"], nil)
        for key in ["type:Module", "type:Folder"] { expectEqual(try node(key)["props"]?["schema"]?["properties"]?["$color"], ["const": "gray"], key) }
        expectEqual(try node("type:File")["props"]?["schema"]?["properties"]?["$color"], ["const": "yellow"])
        let types = try node("board:Code types"), names = nodes.filter { $0["key"]?.stringValue?.hasPrefix("legend:") == true }
        expectEqual(types["props"]?["color"], "gray")
        expectEqual(names, [("00:Shell", "Shell", "#C2570C"), ("01:Library", "Library", "#7C3AED")].map { key, title, color in
            ["key": .string("legend:\(key)"), "kind": "frame", "props": ["title": .string(title), "color": .string(color)], "layout": types["layout"] ?? .null]
        }, "a frame each, in the types' card's row, and none for a role no module has")
    },
    test("this repository's lens: a module's card is of its role's type, built on Module, whose formulas count the File notes under it and so say what the files are, no card says it in words, one with no role is a Module and said, and a plugin is found by an id kept on its own type") {
        let folder = try scratchFolder("ours")
        defer { try? FileManager.default.removeItem(at: folder) }
        let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let report = "`registry.report` prints who contributes what: the runtime half of the graph, pinned by a test.\n\n```\nkit-faces  command showKit\n```\n"
        let repo = try makeRepository("ours", in: folder, files: [
            "Package.swift": """
                let ships = [
                    "Kit.KitFacesPlugin",
                ]
                let package = Package(name: "Ours", targets: [
                    .target(name: "Canvas"),                         // layer: core private of Ours
                    .target(name: "Kit", dependencies: ["Canvas"]),  // layer: platform
                ])

                """,
            "docs/plugin-system.md": report,
            "Sources/Canvas/Plugins/Registry.swift": "/// What is registered.\npublic struct Registry {\n}\n",
            "Sources/Canvas/Canvas.swift": "struct Canvas {}\n",
            "Sources/Kit/Kit.swift": "struct Kit {\n    var one = 1\n}\n",
            "Sources/Kit/Faces/KitFaces.swift": "import Canvas\n\npublic struct KitFacesPlugin: ListedPlugin {\n    public nonisolated static let id: PluginID = \"kit-faces\"\n    public var id: PluginID { Self.id }\n}\n",
        ])
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        let scanned = try run(URL(fileURLWithPath: python), ["-s", "-B", ingestSkill().appendingPathComponent("scanners/swift_analyze.py").path, repo.path, scan.path])
        expectEqual(scanned.status, 0, scanned.output + scanned.error)
        let made = try run(URL(fileURLWithPath: python), ["-s", "-B", ingestSkill().appendingPathComponent("runner/run.py").path, repo.path, scan.path, graph.path,
                                                          "--drawing", "Ours", "--lens", here.appendingPathComponent(".canvas/lens.py").path])
        expectEqual(made.status, 0, made.output + made.error)
        expect(!made.error.contains("no `var id") && !made.error.contains("doesn't ship"), made.error)
        let nodes = try json(graph)["nodes"]?.arrayValue ?? []
        func titled(_ title: String) -> [JSON] { nodes.filter { $0["props"]?["title"] == .string(title) } }
        func holders(_ node: JSON) -> [JSON] { nodes.first { $0["key"] == node["in"] && node["in"] != nil }.map { [$0] + holders($0) } ?? [] }
        let module = try require(titled("Module").first), files = nodes.filter { $0["props"]?["fieldValues"]?["path"] != nil }
        expectEqual(module["props"]?["formulas"], ["files": "count({:is-a('File'):inside(:scope)}) + sum({:is-a('Folder'):inside(:scope)}.files)", "lines": "sum({:is-a('File'):inside(:scope)}.lines) + sum({:is-a('Folder'):inside(:scope)}.lines)"])
        expectEqual(try json(scan)["modules"]?.arrayValue?.map { [$0["layer"] ?? .null, $0["tag"] ?? .null] }, [["core", "core private of Ours"], ["platform", "platform"]], "the scan has a tag's first word and the whole of it")
        expect(made.error.contains("roles leave out Kit"), made.error)
        expectEqual(titled("Core module").first?["props"]?["is"], .array([module["key"] ?? .null]))
        for (name, type, count, lines) in [("Canvas", "type:Core module", 2, 4), ("Kit", "type:Module", 2, 9)] {
            let card = try require(nodes.first { $0["kind"] == "subboard" && $0["props"]?["title"] == .string(name) }, made.error), under = files.filter { holders($0).contains(card) }
            expectEqual(card["props"]?["is"], .array([.string(type)]))
            expectEqual(under.count, count, name)
            expectEqual(under.reduce(0) { $0 + ($1["props"]?["fieldValues"]?["lines"]?.numberValue ?? 0) }, Double(lines), name)
            expect(card["props"]?["description"]?.stringValue?.contains(" lines") == false, card.compactText)
        }
        expectEqual(titled("KitFacesPlugin").first?["props"]?["fieldValues"]?["id"], "kit-faces")
    },
    test("a lens that gives two documents is refused, naming where they differ and the usual causes: a set of strings, the clock, the environment") {
        let folder = try scratchFolder("refused")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        try putScan(tinyModel, in: kept)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        let lens = repo.appendingPathComponent(".canvas/lens.py")
        let cases: [(name: String, lens: String, says: [String])] = [
            ("a set of strings", """
                def digest(scan, repo):
                    names = {"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu"}
                    return {"drawing": "T", "nodes": [{"key": n, "kind": "sticky-note"} for n in names], "edges": []}
                """, ["two different documents", "node that differs is number 1", "a set"]),
            ("the clock", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": str(int(time.time()))}}], "edges": []}
                """, ["two different documents", "\"made\"", "the clock"]),
            ("the date", """
                import datetime
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": str(datetime.date.today())}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("datetime.now", """
                from datetime import datetime
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "a", "kind": "frame"}, {"key": "b", "kind": "frame"}], "edges": [{"from": "a", "to": "b", "props": {"text": datetime.now().isoformat()}}]}
                """, ["two different documents", "first edge that differs is number 1"]),
            ("strftime without a time", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": time.strftime("%Y")}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("asctime", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": time.asctime()}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("ctime", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": time.ctime()}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("localtime", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": str(time.localtime().tm_year)}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("gmtime", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": str(time.gmtime().tm_year)}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("the real-time clock", """
                import time
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "made", "kind": "sticky-note", "props": {"text": str(int(time.clock_gettime(time.CLOCK_REALTIME)))}}], "edges": []}
                """, ["two different documents", "the clock"]),
            ("the environment", """
                import os
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "home", "kind": "sticky-note", "props": {"text": os.environ["HOME"]}}], "edges": []}
                """, ["two different documents", "the environment", "HOME"]),
            ("the current folder", """
                import os
                def digest(scan, repo):
                    return {"drawing": "T", "nodes": [{"key": "here", "kind": "sticky-note", "props": {"text": os.getcwd()}}], "edges": []}
                """, ["two different documents"]),
        ]
        for (name, text, says) in cases {
            try write(text, to: lens)
            let refused = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
            expectEqual(refused.status, 1, "\(name): \(refused.output)")
            for word in says { expect(refused.error.contains(word), "\(name) is refused saying \(word): \(refused.error)") }
            expect(!driverCalls(log).contains { $0.hasPrefix("all ") }, "\(name): nothing was drawn")
            expect(!FileManager.default.fileExists(atPath: try lastRun(in: kept).appendingPathComponent("graph.json").path), "\(name): no graph was kept")
        }
        // the same lens with its set sorted is accepted, and writes the graph the run keeps
        try write("""
            def digest(scan, repo):
                names = {"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu"}
                return {"drawing": "T", "nodes": [{"key": n, "kind": "sticky-note"} for n in sorted(names)], "edges": []}
            """, to: lens)
        let accepted = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(accepted.status, 0, accepted.output + accepted.error)
        expectEqual(try json(lastRun(in: kept).appendingPathComponent("graph.json"))["nodes"]?.arrayValue?.count, 12)
        // a document without its basic shape is refused before anything is drawn
        for (text, says) in [("def digest(scan, repo):\n    return [1]\n", "not a dict"), ("def digest(scan, repo):\n    return {\"drawing\": \" \", \"nodes\": [], \"edges\": []}\n", "\"drawing\""),
                             ("def digest(scan, repo):\n    return {\"nodes\": [{\"title\": \"no key\"}], \"edges\": []}\n", "no \"key\""),
                             ("def digest(scan, repo):\n    return {\"nodes\": [{\"key\": \"a\"}, {\"key\": \"a\"}], \"edges\": []}\n", "have the key 'a'"),
                             ("def digest(scan, repo):\n    return {\"nodes\": [{\"key\": \"a\", \"in\": \"b\"}], \"edges\": []}\n", "which no node has"),
                             ("def digest(scan, repo):\n    return {\"nodes\": [{\"key\": \"a\"}], \"edges\": [{\"from\": \"a\", \"to\": \"z\"}]}\n", "which no node has"),
                             ("def digest(scan, repo):\n    return {\"drawing\": \"T\", \"nodes\": {}, \"edges\": []}\n", "\"nodes\""),
                             ("def digest(scan, repo):\n    return {\"drawing\": \"T\", \"nodes\": [{\"key\": \"a\", \"x\": {1}}], \"edges\": []}\n", "JSON"),
                             ("x = 1\n", "no function digest")] {
            try write(text, to: lens)
            let refused = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
            expectEqual(refused.status, 1, refused.output)
            expect(refused.error.contains(says), "\(text) is refused saying \(says): \(refused.error)")
        }
    },
    test("a lens that raises stops the run with its traceback, before anything is drawn") {
        let folder = try scratchFolder("raises")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        try putScan(tinyModel, in: kept)
        try write("def digest(scan, repo):\n    raise ValueError('the lens broke on ' + scan.name)\n", to: repo.appendingPathComponent(".canvas/lens.py"))
        let broken = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path]))
        expectEqual(broken.status, 1, broken.output)
        expect(broken.error.contains("Traceback") && broken.error.contains("ValueError: the lens broke on TinyPackage") && broken.error.contains("lens.py"), broken.error)
        expect(!driverCalls(log).contains { $0.hasPrefix("all ") }, "nothing was drawn: \(driverCalls(log))")
        expect(!FileManager.default.fileExists(atPath: try lastRun(in: kept).appendingPathComponent("graph.json").path), "and no graph was written")
        expect(!FileManager.default.fileExists(atPath: kept.appendingPathComponent("lock").path), "the lock is freed")
    },
])

@MainActor let ingestBigScanTests = Suite("canvas-ingest: big scans through the lens runner, and what a lens passes over", [
    test("a codebase of 30,000 files in 2,000 modules is drawn in the time a person waits: no board looks at every file or every module to find its own") {
        let folder = try scratchFolder("many-modules")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("repo", in: folder)
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        try write(bigScan(modules: 2000, folders: 1, subfolders: 1, files: 15), to: scan)
        let made = try lensRunner(repo, scan: scan, graph: graph)
        expectEqual(made.status, 0, made.output + made.error)
        expectEqual(try json(graph)["nodes"]?.arrayValue?.filter { $0["kind"] == "subboard" && $0["key"] != "board:Code types" }.count, 2000, "a card for each module")
        let cpu = made.output.range(of: #"[0-9.]+(?= s of cpu)"#, options: .regularExpression).flatMap { Double(made.output[$0]) }
        expect((cpu ?? 1000) < 12, "the lens ran twice in \(cpu.map { "\($0)" } ?? "an unknown time") s of cpu (it took ten times that, a run, when each module looked through every file): \(made.output)")
    },
    test("a codebase of 5,000 files is drawn as at most 4,000 notes: folders are collapsed deepest first, then biggest, then by path, their edges merged up to weight 4") {
        let folder = try scratchFolder("scale")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = try makeRepository("repo", in: folder)
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        try write(bigScan(modules: 50, folders: 5, subfolders: 4, files: 5), to: scan)
        let made = try lensRunner(repo, scan: scan, graph: graph)
        expectEqual(made.status, 0, made.output + made.error)
        let document = try json(graph)
        let nodes = document["nodes"]?.arrayValue ?? [], edges = document["edges"]?.arrayValue ?? []
        let notes = nodes.filter { $0["kind"] == "sticky-note" && !($0["key"]?.stringValue ?? "").hasPrefix("type:") }
        expectEqual(notes.count, 4000, "5,000 files, 250 folders of five collapsed to a note each")
        expect(made.error.contains("250 folders were collapsed"), "the warning says how many: \(made.error)")
        let keys = Set(notes.compactMap { $0["key"]?.stringValue })
        expect(keys.contains("files:src/Mod00/d0/s0"), "the first folders by path are collapsed, keyed by the folder: \(keys.sorted().prefix(3))")
        expect(keys.contains("files:src/Mod12/d2/s1") && !keys.contains("files:src/Mod12/d2/s2"), "250 folders end in Mod12's tenth: \(keys.filter { $0.contains("/Mod12/") }.sorted())")
        expect(keys.contains("file:src/Mod12/d2/s2/File0.ts") && keys.contains("file:src/Mod49/d4/s3/File4.ts"), "and the files of the rest are notes of their own")
        let collapsed = try require(notes.first { $0["key"] == "files:src/Mod00/d0/s0" }, "a collapsed folder's note")
        expectEqual(collapsed["props"]?["title"], "s0/", "titled for the folder")
        let text = collapsed["props"]?["text"]?.stringValue ?? ""
        expect(text.hasPrefix("File0.ts: Thing0") && text.contains("File3.ts: Thing3") && !text.contains(" lines"), "its text lists its files and what each declares: \(text)")
        expectEqual(collapsed["props"]?["is"], ["type:Folder"], "a Folder, since no File is in it")
        expectEqual(collapsed["props"]?["fieldValues"], ["path": "src/Mod00/d0/s0", "files": 5, "lines": 50], "which holds its own files and lines, so its module's formulas count them")
        let typed = nodes.filter { $0["props"]?["is"] == ["type:File"] }
        expectEqual(typed.count, 3750, "the 3,750 files left are Files, and the 250 folders are Folders")
        expect(edges.allSatisfy { ($0["layout"]?["weight"]?.intValue ?? 1) >= 1 && ($0["layout"]?["weight"]?.intValue ?? 1) <= 4 }, "merged weights stop at 4")
        expect(edges.contains { $0["layout"]?["weight"]?.intValue == 4 }, "and reach it")
        // File0.ts is in every folder, and a title is no key: one note for each, keyed by its path
        expect(notes.filter { $0["props"]?["title"] == "File0.ts" }.count > 500, "the files of one name in many folders keep the name they have: \(notes.filter { $0["props"]?["title"] == "File0.ts" }.count)")
        expectEqual(keys.count, notes.count, "and each has a key of its own")
        let pairs = edges.map { "\($0["from"]?.stringValue ?? "") > \($0["to"]?.stringValue ?? "")" }
        expectEqual(Set(pairs).count, pairs.count, "and one edge to a pair of ends")
        expect(pairs.allSatisfy { pair in pair.components(separatedBy: " > ").allSatisfy { !$0.isEmpty } }, "every edge has its ends")
        // canvas-digest's own check finds nothing wrong
        let checked = try digestCheck(graph)
        expectEqual(checked.status, 0, String(checked.output.prefix(2000)) + checked.error)
        expectEqual(try JSON(text: checked.output)["errors"], .array([]), "check finds nothing wrong")
        // the lens's CPU time, the two runs and git's, is held to a budget: the processes' own, never the wall clock
        let cpu = made.output.range(of: #"[0-9.]+(?= s of cpu)"#, options: .regularExpression).flatMap { Double(made.output[$0]) }
        expect((cpu ?? 1000) < 8, "the lens ran twice in \(cpu.map { "\($0)" } ?? "an unknown time") s of cpu: \(made.output)")
        // a scan that fits is not touched
        let small = folder.appendingPathComponent("small.json")
        try write(bigScan(modules: 4, folders: 2, subfolders: 2, files: 3), to: small)
        let kept = try lensRunner(repo, scan: small, graph: folder.appendingPathComponent("small.graph.json"))
        expectEqual(kept.status, 0, kept.output + kept.error)
        expect(!kept.error.contains("collapsed"), kept.error)
    },
    test("the orders lens passes over what its conventions don't read and says so where it can: a serverless.yml that is no mapping, SQL words that are no tables, a proxy made in a helper, a multi-line JSDoc, a service outside services/") {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("IngestExampleTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = folder.appendingPathComponent("shop")
        func put(_ text: String, _ path: String) throws {
            let url = repo.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try put("CREATE TABLE payments (id text PRIMARY KEY);\nCREATE TABLE orders (id text PRIMARY KEY);\n", "db/migrations/001_init.sql")
        // line 8 is the workflow: a JSDoc of several lines over it, and its calls through a namespace
        try put("""
            import { proxyActivities } from "@temporalio/workflow";
            const acts = proxyActivities<any>({ startToCloseTimeout: "1 minute" });

            /**
             * Pays an order through the provider. The rest of the comment
             * is for people reading the code.
             */
            export async function payWorkflow(): Promise<void> {
              await acts.pay();
              await acts.audit();
            }

            """, "services/shop/src/workflows/pay.ts")
        // the SDK imported as a namespace (`wf.proxyActivities`), as half of Temporal's own samples do: read
        try put("""
            import * as wf from "@temporalio/workflow";
            const { pay } = wf.proxyActivities<any>({});

            export async function nsWorkflow(): Promise<void> {
              await pay();
            }

            """, "services/shop/src/workflows/ns.ts")
        // a form the lens doesn't read: the proxy is made in a helper
        try put("""
            import { proxyActivities } from "@temporalio/workflow";
            function make() { return proxyActivities<any>({}); }
            const acts = make();

            export async function lostWorkflow(): Promise<void> {
              await acts.pay();
            }

            """, "services/shop/src/workflows/lost.ts")
        // words that are no tables: EXTRACT(.. FROM ..), prose, a WITH's name, FOR UPDATE OF
        try put("""
            /** Takes the money. */
            export async function pay(): Promise<void> {
              await query(`SELECT EXTRACT(epoch FROM created_at) FROM payments`);
              await query("cannot read from stream");
              await query(`WITH recent AS (SELECT id FROM orders) SELECT id FROM recent`);
              await query(`SELECT id FROM orders WHERE id = $1 FOR UPDATE OF orders`);
            }

            /** Logs. */
            export async function audit(): Promise<void> {}

            /** An exported helper no workflow runs. */
            export async function helper(): Promise<void> {}

            """, "services/shop/src/activities/pay.ts")
        try put("functions: ${file(./functions.yml)}\n", "services/shop/serverless.yml")
        try put("- a\n- b\n", "apps/legacy/serverless.yml")
        try put("export async function oldWorkflow(): Promise<void> {}\n", "apps/legacy/src/workflows/old.ts")
        try put(try String(contentsOf: example(".canvas/lens.py"), encoding: .utf8), ".canvas/lens.py")
        try git(repo, ["init", "-q"])
        try git(repo, ["add", "-A"])
        try git(repo, ["commit", "-q", "-m", "a service outside the example's conventions"])
        let sha = try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        func file(_ module: String, _ rel: String, _ path: String, decls: [(String, String, String, Int)]) -> String {
            let decls = decls.map { #"{"name": "\#($0.0)", "kind": "\#($0.1)", "visibility": "\#($0.2)", "line": \#($0.3)}"# }.joined(separator: ", ")
            return #"{"module": "\#(module)", "rel": "\#(rel)", "path": "\#(path)", "lines": 12, "doc": null, "api": true, "decls": [\#(decls)]}"#
        }
        let scan = """
            {"language": "typescript", "name": "shop",
             "modules": [
              {"name": "@shop/shop", "path": "services/shop/src", "deps": [], "test": false, "layer": null, "lines": 40, "doc": null, "folders": {},
               "files": ["workflows/pay.ts", "workflows/ns.ts", "workflows/lost.ts", "activities/pay.ts"]},
              {"name": "@shop/legacy", "path": "apps/legacy/src", "deps": [], "test": false, "layer": null, "lines": 1, "doc": null, "folders": {}, "files": ["workflows/old.ts"]}],
             "files": [
              \(file("@shop/shop", "workflows/pay.ts", "services/shop/src/workflows/pay.ts", decls: [("acts", "value", "private", 2), ("payWorkflow", "function", "public", 8)])),
              \(file("@shop/shop", "workflows/ns.ts", "services/shop/src/workflows/ns.ts", decls: [("nsWorkflow", "function", "public", 4)])),
              \(file("@shop/shop", "workflows/lost.ts", "services/shop/src/workflows/lost.ts", decls: [("make", "function", "private", 2), ("acts", "value", "private", 3), ("lostWorkflow", "function", "public", 5)])),
              \(file("@shop/shop", "activities/pay.ts", "services/shop/src/activities/pay.ts", decls: [("pay", "function", "public", 2), ("audit", "function", "public", 10), ("helper", "function", "public", 13)])),
              \(file("@shop/legacy", "workflows/old.ts", "apps/legacy/src/workflows/old.ts", decls: [("oldWorkflow", "function", "public", 1)]))],
             "uses": []}
            """
        try scan.write(to: folder.appendingPathComponent("scan.json"), atomically: true, encoding: .utf8)
        let runner = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".claude/skills/canvas-ingest/runner/run.py")
        let digestFile = folder.appendingPathComponent("graph.json")
        let made = try run(URL(fileURLWithPath: "/usr/bin/python3"), [runner.path, repo.path, folder.appendingPathComponent("scan.json").path, digestFile.path,
                                                                    "--lens", repo.appendingPathComponent(".canvas/lens.py").path, "--commit", sha, "--drawing-default", "shop"], timeout: 120)
        expectEqual(made.status, 0, made.output + made.error)
        let said = made.error
        // what it can tell it says, naming the file
        expect(said.contains("services/shop/serverless.yml: functions is not a mapping here"), said)
        expect(said.contains("apps/legacy/serverless.yml is not a mapping at its top level"), said)
        expect(said.contains("services/shop/src/workflows/lost.ts mentions proxyActivities and none of its workflows runs an activity"), said)
        expect(said.contains("@shop/legacy (apps/legacy/src) has a workflows/ or activities/ folder but is not under services/"), said)
        expect(!said.contains("which no migration makes"), "words that are no tables are not tables: \(said)")
        expect(!said.contains("payWorkflow") && !said.contains("ns.ts"), "the namespace forms are read: \(said)")
        let document = try json(digestFile)
        expectEqual(document["drawing"], "shop" , "the runner's name, from the scan's")
        let nodes = document["nodes"]?.arrayValue ?? [], edges = document["edges"]?.arrayValue ?? []
        func node(_ key: String) -> JSON? { nodes.first { $0["key"] == .string(key) } }
        func targets(_ relation: String, from: String) -> [String] {
            edges.filter { $0["props"]?["is"] == [.string("type:\(relation)")] && $0["from"] == .string(from) }.compactMap { $0["to"]?.stringValue }.sorted()
        }
        let pay = "workflow:services/shop/src/workflows/pay.ts#payWorkflow", ns = "workflow:services/shop/src/workflows/ns.ts#nsWorkflow"
        let lost = "workflow:services/shop/src/workflows/lost.ts#lostWorkflow"
        let activity = { (name: String) in "activity:services/shop/src/activities/pay.ts#\(name)" }
        // the namespace forms give runs, with their steps; the SQL words give the reads they should, and no write
        expectEqual(targets("runs", from: pay), [activity("audit"), activity("pay")])
        expectEqual(targets("runs", from: ns), [activity("pay")])
        expectEqual(edges.first { $0["props"]?["is"] == ["type:runs"] && $0["to"] == .string(activity("pay")) && $0["from"] == .string(pay) }?["props"]?["fieldValues"]?["step"]?.numberValue, 1)
        expectEqual(targets("runs", from: lost), [])
        expectEqual(targets("reads", from: activity("pay")), ["table:orders", "table:payments"])
        expectEqual(targets("writes", from: activity("pay")), [])
        // a multi-line JSDoc gives its first sentence
        expectEqual(node(pay)?["props"]?["text"], "Pays an order through the provider.")
        expectEqual(node(activity("pay"))?["props"]?["text"], "Takes the money.")
        // an exported helper in activities/ that no workflow runs is a note nothing runs: :incomplete in the drawing
        expectEqual(node(activity("helper"))?["props"]?["is"], ["type:Activity"])
        expect(!edges.contains { $0["props"]?["is"] == ["type:runs"] && $0["to"] == .string(activity("helper")) })
        // no Lambda was drawn from a config the reader took for a string
        expectEqual(nodes.filter { $0["props"]?["is"] == ["type:Lambda"] }.count, 0)
        // and every node is keyed by the code and every end is a key
        let keys = Set(nodes.compactMap { $0["key"]?.stringValue })
        expectEqual(keys.count, nodes.count)
        expect(edges.allSatisfy { keys.contains($0["from"]?.stringValue ?? "") && keys.contains($0["to"]?.stringValue ?? "") })
    },
])

@MainActor let ingestPrepareTests = Suite("canvas-ingest: prepare runs in the checkout when what it reads has changed, one ingest at a time, and a run stopped", [
    test("prepare runs in the checkout when a lockfile of the commit, or the command, has changed, and not for any other move") {
        let folder = try scratchFolder("prepare")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let counter = folder.appendingPathComponent("prepare.count"), ready = folder.appendingPathComponent("ready")
        let repo = try makeRepository("repo", in: folder, files: ["package-lock.json": "{\"v\": 1}\n", "web/app.js": "1\n"])
        @MainActor func commit(_ files: [String: String]) throws -> String {
            for (path, text) in files { try write(text, to: repo.appendingPathComponent(path)); try git(repo, ["add", path]) }
            try git(repo, ["commit", "-q", "-m", files.keys.sorted().joined(separator: " ")])
            return try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        let settings = repo.appendingPathComponent(".canvas/ingest.json")
        // the counter is outside the checkout: what git doesn't know is removed with each move
        func configure(_ prepare: String) throws {
            try write(#"{"scanner": "scip", "scip": "echo made > {index}", "prepare": "\#(prepare)"}"#, to: settings)
        }
        try configure("echo run >> \(counter.path)")
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        func runs() -> Int { ((try? String(contentsOf: counter, encoding: .utf8)) ?? "").split(separator: "\n").count }
        @MainActor func ingestIt(_ more: [String] = [], status: Int32 = 0) throws -> ProcessOutput {
            let done = try ingest([repo.path] + more, with: script, environment: env)
            expectEqual(done.status, status, done.output + done.error)
            return done
        }
        func prepared() -> Bool { FileManager.default.fileExists(atPath: kept.appendingPathComponent("checkout.prepared").path) }

        _ = try ingestIt()
        expectEqual(runs(), 1, "the first time")
        expect(prepared(), "and the stamp is beside the checkout")
        _ = try commit(["web/app.js": "2\n"])
        let quiet = try ingestIt()
        expectEqual(runs(), 1, "a commit that changes no lockfile")
        expect(quiet.output.contains("not preparing"), quiet.output)
        _ = try commit(["package-lock.json": "{\"v\": 2}\n"])
        _ = try ingestIt()
        expectEqual(runs(), 2, "a lockfile changed")
        _ = try commit(["web/yarn.lock": "# yarn\n"])
        _ = try ingestIt()
        expectEqual(runs(), 3, "a lockfile at depth, added")
        _ = try commit(["api/requirements-dev.txt": "requests==1\n"])
        _ = try ingestIt()
        expectEqual(runs(), 4, "requirements*.txt at depth")
        _ = try commit(["go.mod": "module x\n", "notes/lock.txt": "x\n", "web/package-lock.json.bak": "x\n"])
        _ = try ingestIt()
        expectEqual(runs(), 4, "files that are not lockfiles")
        let sameCommit = try ingestIt(["--rescan"])
        expectEqual(runs(), 4, "the same commit scanned again: nothing it reads has changed. \(sameCommit.output)")

        // the command is part of it
        try configure("echo run again >> \(counter.path)")
        _ = try ingestIt(["--rescan"])
        expectEqual(runs(), 5, "another command")
        // a prepare that fails stops the run and leaves no stamp, so the next run tries it again though no lockfile has changed since
        try configure("echo failing >> \(counter.path); [ -f \(ready.path) ]")
        _ = try commit(["package-lock.json": "{\"v\": 3}\n"])
        let failed = try ingestIt(status: 1)
        expect(failed.error.contains("prepare"), failed.error)
        expectEqual(runs(), 6)
        try write("", to: ready)
        _ = try ingestIt()
        expectEqual(runs(), 7, "tried again")
        _ = try ingestIt(["--rescan"])
        expectEqual(runs(), 7, "and then it holds")
        // a checkout made again has nothing prepared in it
        try FileManager.default.removeItem(at: kept.appendingPathComponent("checkout/.git/HEAD"))
        _ = try ingestIt(["--rescan"])
        expectEqual(runs(), 8, "a new checkout is prepared")
    },
    test("one ingest a repository at a time: a lock held by a live process refuses a second run at once, a dead process's is taken over, and it is held for the whole run and freed on any exit") {
        let folder = try scratchFolder("lock")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        try putScan(tinyModel, in: kept)
        let lock = kept.appendingPathComponent("lock")
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path, "STUB_LOCK": lock.path])

        // held by a live process (this one): refused, naming it, and the lock is still its own
        try write("\(getpid())\n", to: lock.appendingPathComponent("pid"))
        let started = Date()
        let refused = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(refused.status, 1, refused.output)
        expect(refused.error.contains("pid \(getpid())"), "it names the holder: \(refused.error)")
        expect(Date().timeIntervalSince(started) < 10, "and refuses at once")
        expect(driverCalls(log).isEmpty && runFolders(in: kept).isEmpty, "before it asked the app or made anything")
        expectEqual(try String(contentsOf: lock.appendingPathComponent("pid"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), "\(getpid())", "the holder's lock is left alone")

        // held by a process that is gone: taken over, held while the run draws, and freed when it ends
        let gone = Process()
        gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try gone.run()
        gone.waitUntilExit()
        try write("\(gone.processIdentifier)\n", to: lock.appendingPathComponent("pid"))
        let taken = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(taken.status, 0, taken.output + taken.error)
        let held = driverCalls(log).filter { $0.hasPrefix("held ") }
        expectEqual(held.count, 1, "asked once, with the lock held: \(driverCalls(log))")
        for line in held {
            let words = line.split(separator: " ").map(String.init)
            expect(words.count == 4 && words[1] == words[3] && words[1] != "\(gone.processIdentifier)", "the lock is the run's own, not the dead process's: \(line)")
        }
        expect(!FileManager.default.fileExists(atPath: lock.path), "freed when the run ended")

        // freed on any exit: a driver that refuses (as an app that isn't running does), and a stop by a signal
        let failing = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path, "STUB_LOCK": lock.path, "STUB_FAIL": "1"]))
        expectEqual(failing.status, 1, failing.output)
        expect(!FileManager.default.fileExists(atPath: lock.path), "freed when the driver refused")
        let refusedRun = try lastRun(in: kept)
        expect(runFolders(in: kept).count == 2 && FileManager.default.fileExists(atPath: refusedRun.appendingPathComponent("graph.json").path), "and the refused run kept its folder, with the graph it made: \(runFolders(in: kept))")
        try write("#!/bin/sh\necho started >> \"$STUB_LOG\"\nexec sleep 30\n", to: script.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("canvas-digest/digest"))
        let slow = Process()
        slow.executableURL = script
        slow.arguments = [repo.path, "--scan", handScan(kept)]
        slow.environment = ProcessInfo.processInfo.environment.merging(env) { _, new in new }
        try slow.run()
        defer { if slow.isRunning { slow.terminate() } }
        let begun = Date(timeIntervalSinceNow: 60)
        while !driverCalls(log).contains("started"), Date() < begun { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        expect(FileManager.default.fileExists(atPath: lock.path), "held while the run is under way")
        let second = try ingest([repo.path, "--scan", handScan(kept)], with: script, environment: env)
        expectEqual(second.status, 1, second.output)
        expect(second.error.contains("pid \(slow.processIdentifier)"), "a run under way is the holder: \(second.error)")
        // stopped as a terminal stops a run: the signal goes to the run, and to what it waits for (which the run, a shell, sees first)
        slow.terminate()
        let pause = Date(timeIntervalSinceNow: 0.5)
        while Date() < pause { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        _ = try run(URL(fileURLWithPath: "/usr/bin/pkill"), ["-TERM", "-P", "\(slow.processIdentifier)"])
        let deadline = Date(timeIntervalSinceNow: 30)
        while slow.isRunning, Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        expect(!FileManager.default.fileExists(atPath: lock.path), "freed when the run was stopped")
    },
    test("a repository's long command is stopped with the run: a signal frees the lock at once, and nothing it started is left running") {
        let folder = try scratchFolder("stopped")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let repo = try makeRepository("repo", in: folder)
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        let begun = folder.appendingPathComponent("begun")
        try write(#"{"scanner": "scip", "scip": "echo made > {index}", "prepare": "echo begun > \#(begun.path); sleep 47"}"#, to: repo.appendingPathComponent(".canvas/ingest.json"))
        let slow = Process()
        slow.executableURL = script
        slow.arguments = [repo.path]
        slow.environment = ProcessInfo.processInfo.environment.merging(ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])) { _, new in new }
        try slow.run()
        defer { if slow.isRunning { slow.terminate() } }
        let waitUntil = Date(timeIntervalSinceNow: 90)
        while !FileManager.default.fileExists(atPath: begun.path), Date() < waitUntil { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        expect(FileManager.default.fileExists(atPath: begun.path), "prepare began")
        expect(FileManager.default.fileExists(atPath: kept.appendingPathComponent("lock").path), "the lock is held while it runs")
        let signalled = Date()
        // the signal goes to ingest alone (Process.terminate reaches what it waits for too, as a terminal's does)
        _ = try run(URL(fileURLWithPath: "/bin/kill"), ["-TERM", "\(slow.processIdentifier)"])
        let deadline = Date(timeIntervalSinceNow: 30)
        while slow.isRunning, Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        expect(!slow.isRunning && Date().timeIntervalSince(signalled) < 15, "ingest ended at the signal, not when prepare did: \(Date().timeIntervalSince(signalled)) s")
        if !slow.isRunning { expectEqual(slow.terminationStatus, 143) }
        expect(!FileManager.default.fileExists(atPath: kept.appendingPathComponent("lock").path), "the lock is freed")
        let left = try run(URL(fileURLWithPath: "/usr/bin/pgrep"), ["-f", "sleep 47"])
        expectEqual(left.status, 1, "the sleep prepare started is gone: \(left.output)")
    },
])

@MainActor let ingestLockfilesTests = Suite("canvas-ingest: prepare for each of the other lockfiles, and one cache for a repository's worktrees", [
    test("prepare runs in the checkout for each of the other lockfiles and manifests, and a path that git would quote (a space, a quote, letters outside ASCII), added and changed") {
        let folder = try scratchFolder("prepare")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let counter = folder.appendingPathComponent("prepare.count")
        let repo = try makeRepository("repo", in: folder, files: ["package-lock.json": "{\"v\": 1}\n", "web/app.js": "1\n"])
        @MainActor func commit(_ files: [String: String]) throws -> String {
            for (path, text) in files { try write(text, to: repo.appendingPathComponent(path)); try git(repo, ["add", path]) }
            try git(repo, ["commit", "-q", "-m", files.keys.sorted().joined(separator: " ")])
            return try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        _ = try cacheFolder(of: repo, cache: cache, with: script)
        let settings = repo.appendingPathComponent(".canvas/ingest.json")
        // the counter is outside the checkout: what git doesn't know is removed with each move
        func configure(_ prepare: String) throws {
            try write(#"{"scanner": "scip", "scip": "echo made > {index}", "prepare": "\#(prepare)"}"#, to: settings)
        }
        try configure("echo run >> \(counter.path)")
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        func runs() -> Int { ((try? String(contentsOf: counter, encoding: .utf8)) ?? "").split(separator: "\n").count }
        @MainActor func ingestIt(_ more: [String] = [], status: Int32 = 0) throws -> ProcessOutput {
            let done = try ingest([repo.path] + more, with: script, environment: env)
            expectEqual(done.status, status, done.output + done.error)
            return done
        }

        _ = try ingestIt()
        var most = 1
        expectEqual(runs(), most, "the first time")
        for path in ["package.json", "api/Cargo.lock", "go.sum", "php/composer.lock", "py/Pipfile.lock", "jvm/gradle.lockfile", "bun/bun.lock",
                     "we b/ünï \"quoted\"/Gemfile.lock"] {
            _ = try commit([path: "one\n"])
            _ = try ingestIt()
            most += 1
            expectEqual(runs(), most, "\(path) is a file prepare reads")
            _ = try commit([path: "two\n"])
            _ = try ingestIt()
            most += 1
            expectEqual(runs(), most, "and \(path), changed, has it run again")
        }
    },
    test("one cache a repository, whatever worktree it is run from: two worktrees of a repository share its scan and its runs, draw under one name, and the last five runs are kept") {
        let folder = try scratchFolder("worktrees")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        let repo = try makeRepository("repo", in: folder)
        let worktree = folder.appendingPathComponent("worktree")
        try git(repo, ["worktree", "add", "-q", worktree.path, "-b", "elsewhere"])
        let again = try makeRepository("again", in: folder)

        let main = try cacheFolder(of: repo, cache: cache, with: script)
        let other = try cacheFolder(of: worktree, cache: cache, with: script)
        expectEqual(other.path, main.path, "a worktree of the repository keeps what it makes where the repository does")
        let digest = SHA256.hash(data: Data(realPath(repo.appendingPathComponent(".git")).utf8)).map { String(format: "%02x", $0) }.joined().prefix(12)
        expectEqual(main.lastPathComponent, "repo-\(digest)", "named for the folder the git directory is in, and a hash of its path")
        expectEqual(realPath(main.deletingLastPathComponent()), realPath(cache))
        expect(try cacheFolder(of: again, cache: cache, with: script).path != main.path, "and another repository has its own")
        let inside = try run(URL(fileURLWithPath: "/bin/sh"), ["-c", #"mkdir -p "$0/Sources/deep" && cd "$0/Sources/deep" && exec "$@""#, worktree.path, script.path, "--where"], environment: env)
        expectEqual(inside.output.trimmingCharacters(in: .whitespacesAndNewlines), main.path, "from inside a folder of the worktree, without naming it")
        expect(!FileManager.default.fileExists(atPath: worktree.appendingPathComponent(".canvas").path) && !FileManager.default.fileExists(atPath: repo.appendingPathComponent(".canvas").path), "ingest writes nothing into either")

        // a scan the repository's own checkout made is the worktree's to draw from, and a run from the worktree is the repository's
        try putScan(tinyModel, in: main)
        let drawn = try run(URL(fileURLWithPath: "/bin/sh"), ["-c", #"cd "$0" && exec "$@""#, worktree.path, script.path, "--scan", handScan(main)], environment: env)
        expectEqual(drawn.status, 0, drawn.output + drawn.error)
        let digestFile = try lastRun(in: main).appendingPathComponent("graph.json")
        expectEqual(try json(digestFile)["drawing"], "repo", "the drawing is named for the repository's folder, the same from either worktree (the app's record is by that name)")
        expect(driverCalls(log).contains { $0.hasPrefix("all \(main.path)/runs/") }, "drawn from a run of the repository's cache: \(driverCalls(log))")
        expect(!FileManager.default.fileExists(atPath: main.appendingPathComponent("drawn").path), "and the cache keeps no record of what was drawn: the app's file does")

        // the last five runs are kept
        for number in 1...6 { try write("{}", to: main.appendingPathComponent("runs/2020010\(number)-000000-1/graph.json")) }
        let more = try ingest([repo.path, "--scan", handScan(main)], with: script, environment: env)
        expectEqual(more.status, 0, more.output + more.error)
        let names = runFolders(in: main).map(\.lastPathComponent)
        expectEqual(names.count, 5, "\(names)")
        expect(!names.contains("20200101-000000-1") && !names.contains("20200102-000000-1") && names.contains("20200106-000000-1"), "the oldest went: \(names)")
        expect(names.last?.hasPrefix("20200106") == false, "and the newest is this run's: \(names)")
    },
])

@MainActor let ingestCheckoutTests = Suite("canvas-ingest: the checkout moved to each commit, partial clones, and the Swift index of a package that ships a list", [
    test("one checkout in the cache, moved to each commit: borrowing the repository's objects, never a worktree of the user's, untracked files removed and ignored ones kept, and made again when it is broken") {
        let folder = try scratchFolder("checkout")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        let counter = folder.appendingPathComponent("scans.count")
        let repo = try makeRepository("repo", in: folder, files: [".gitignore": "node_modules/\n", "a.txt": "one\n"])
        @MainActor func head() throws -> String { try git(repo, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines) }
        @MainActor func commit(_ text: String) throws -> String {
            try write(text, to: repo.appendingPathComponent("a.txt"))
            try git(repo, ["commit", "-q", "-a", "-m", "a is \(text)"])
            return try head()
        }
        let kept = try cacheFolder(of: repo, cache: cache, with: script)
        let checkout = kept.appendingPathComponent("checkout")
        try write(#"{"scanner": "scip", "scip": "echo scanned >> \#(counter.path); echo made > {index}"}"#, to: repo.appendingPathComponent(".canvas/ingest.json"))
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        @MainActor func ingestIt(_ more: [String] = []) throws -> ProcessOutput {
            let done = try ingest([repo.path] + more, with: script, environment: env)
            expectEqual(done.status, 0, done.output + done.error)
            return done
        }
        func scans() -> Int { ((try? String(contentsOf: counter, encoding: .utf8)) ?? "").split(separator: "\n").count }
        @MainActor func checkedOut() throws -> (sha: String, a: String) {
            let sha = try run(URL(fileURLWithPath: "/usr/bin/git"), ["-C", checkout.path, "rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
            return (sha, try String(contentsOf: checkout.appendingPathComponent("a.txt"), encoding: .utf8))
        }
        let c1 = try head()

        // made once, borrowing the repository's objects (every commit of it is there, with no fetch), and nothing in the user's own worktree list
        let made = try ingestIt()
        expect(made.output.contains("checking out \(c1.prefix(12))"), made.output)
        let alternates = try String(contentsOf: checkout.appendingPathComponent(".git/objects/info/alternates"), encoding: .utf8)
        expectEqual(realPath(URL(fileURLWithPath: alternates.trimmingCharacters(in: .whitespacesAndNewlines))), realPath(repo.appendingPathComponent(".git/objects")), "the checkout borrows the repository's objects")
        expectEqual(try checkedOut().sha, c1)
        expectEqual(try git(repo, ["worktree", "list"]).output.split(separator: "\n").count, 1, "no worktree is added to the repository")
        expect(!FileManager.default.fileExists(atPath: repo.appendingPathComponent("where.txt").path), "nothing is written into the repository")
        expectEqual(scans(), 1)

        // moved to the next commit: what git doesn't know is removed, what it ignores stays (node_modules)
        try write("x\n", to: checkout.appendingPathComponent("node_modules/dep/x.js"))
        try write("x\n", to: checkout.appendingPathComponent("stray.txt"))
        let c2 = try commit("two\n")
        let moved = try ingestIt()
        expect(moved.output.contains("checking out \(c2.prefix(12))"), moved.output)
        expectEqual(try checkedOut().sha, c2)
        expectEqual(try checkedOut().a, "two\n")
        expect(FileManager.default.fileExists(atPath: checkout.appendingPathComponent("node_modules/dep/x.js").path), "an ignored file stays")
        expect(!FileManager.default.fileExists(atPath: checkout.appendingPathComponent("stray.txt").path), "an untracked one goes")
        expectEqual(scans(), 2)

        // a scan made already is not made again, and the checkout is not moved for it
        try write("dirty\n", to: repo.appendingPathComponent("a.txt"))
        let kept1 = try ingestIt(["--commit", c1])
        expect(kept1.output.contains("the scan of \(c1.prefix(12)) is kept, so nothing is scanned") && !kept1.output.contains("checking out"), kept1.output)
        expectEqual(scans(), 2)
        expectEqual(try checkedOut().sha, c2, "nothing was checked out")
        // --rescan scans it again, and the code is the commit's, not the working tree's
        let rescanned = try ingestIt(["--commit", c1, "--rescan"])
        expect(rescanned.output.contains("checking out \(c1.prefix(12))"), rescanned.output)
        expectEqual(scans(), 3)
        expectEqual(try checkedOut().a, "one\n", "the commit's file, though the working tree's is changed")
        expectEqual(try String(contentsOf: repo.appendingPathComponent("a.txt"), encoding: .utf8), "dirty\n", "and the working tree is as it was")
        // a revision is resolved once to a sha, as HEAD is
        let named = try ingestIt(["--commit", "HEAD~0"])
        expect(named.output.contains("the scan of \(c2.prefix(12)) is kept"), named.output)

        // the scan is kept by the commit's code, the scanner and what made it: another scip command is another scan
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)) ?? []).sorted()
        expectEqual(names.count, 2, "\(names)")
        for name in names {
            let parts = name.dropLast(".json".count).split(separator: "-")
            expect(parts.count == 3 && parts[0].count == 40 && parts[0].allSatisfy { $0.isHexDigit } && ![c1, c2].contains(String(parts[0])) && parts[1] == "scip" && parts[2].count == 12 && parts[2].allSatisfy { $0.isHexDigit }, "<hash of the code>-<scanner>-<12 hex>: \(name)")
        }
        expectEqual(try json(kept.appendingPathComponent("scans/\(names[0])"))["name"], "repo", "the scan is named for the repository, never the checkout")
        try write(#"{"scanner": "scip", "scip": "echo scanned >> \#(counter.path); echo again > {index}"}"#, to: repo.appendingPathComponent(".canvas/ingest.json"))
        _ = try ingestIt(["--commit", c2])
        expectEqual(scans(), 4, "a different command is a different scan")
        expectEqual(((try? FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)) ?? []).count, 3)

        // the last 20 scans are kept, the most recently made or used
        for number in 1...21 {
            let old = kept.appendingPathComponent("scans/\(String(format: "%040d", number))-scip-000000000000.json")
            try write("{}", to: old)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: TimeInterval(1_000 + number))], ofItemAtPath: old.path)
        }
        _ = try ingestIt(["--commit", c2])
        let pruned = ((try? FileManager.default.contentsOfDirectory(atPath: kept.appendingPathComponent("scans").path)) ?? []).sorted()
        expectEqual(pruned.count, 20, "\(pruned)")
        expectEqual(pruned.filter { !$0.hasPrefix("0000") }.count, 3, "the scans made or used lately are kept: \(pruned)")
        expect(!pruned.contains { $0.hasPrefix(String(format: "%040d", 1)) } && pruned.contains { $0.hasPrefix(String(format: "%040d", 21)) }, "the oldest went: \(pruned)")

        // a checkout the repository's objects no longer cover (the source pruned one it lent) is made again, and said
        try FileManager.default.removeItem(at: checkout.appendingPathComponent(".git/objects/info/alternates"))
        let c3 = try commit("three\n")
        let healed = try ingestIt()
        expect(healed.error.contains("the checkout in the cache is broken") && healed.error.contains("making it again"), healed.error)
        expectEqual(try checkedOut().sha, c3)
        expectEqual(try checkedOut().a, "three\n")
        expect(!FileManager.default.fileExists(atPath: checkout.appendingPathComponent("node_modules").path), "made again from nothing")
        // ... and so is a folder that is no checkout at all, and one with its git directory gone, without taking some other repository's for it
        try FileManager.default.removeItem(at: checkout.appendingPathComponent(".git"))
        let c4 = try commit("four\n")
        let gone = try ingestIt()
        expect(gone.error.contains("broken"), gone.error)
        expectEqual(try checkedOut().sha, c4)
        expectEqual(try git(repo, ["status", "--porcelain", "--untracked-files=no"]).output, "", "the repository was not touched")

        // a commit that is not one is said, with nothing asked of the app
        let calls = driverCalls(log).count
        let nothing = try ingest([repo.path, "--commit", "no-such-branch"], with: script, environment: env)
        expectEqual(nothing.status, 1, nothing.output)
        expect(nothing.error.contains("can't find the commit no-such-branch"), nothing.error)
        expectEqual(driverCalls(log).count, calls, "refused before the driver was asked")
    },
    test("a partial clone draws a commit whose files it hasn't fetched (what the commit lacks is fetched from its remote first, as git fetches it), and a shallow clone refuses a commit it doesn't have, saying it is shallow") {
        let folder = try scratchFolder("clones")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("cache")
        let (script, log) = try stubbedSkill(in: folder)
        // the remote: two commits, serving partial clones and the objects they ask for by name over file://, as a host serves them
        let origin = try makeRepository("origin", in: folder, files: ["src/a.txt": "one\n", "src/deep/b.txt": "bee\n"])
        try git(origin, ["config", "uploadpack.allowFilter", "true"])
        try git(origin, ["config", "uploadpack.allowAnySHA1InWant", "true"])
        let c1 = try git(origin, ["rev-parse", "HEAD"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
        try write("two\n", to: origin.appendingPathComponent("src/a.txt"))
        try write("cee\n", to: origin.appendingPathComponent("src/deep/c.txt"))
        try git(origin, ["add", "-A"])
        try git(origin, ["commit", "-q", "-m", "two"])
        let env = ingestEnvironment(cache: cache, extra: ["STUB_LOG": log.path])
        // a lens that reads the commit's files through repo, so the digest's title says which commit it read
        let lens = """
            from lenskit import Graph

            def digest(scan, repo):
                return Graph("a is " + repo.read("src/a.txt").strip() + ", b is " + repo.read("src/deep/b.txt").strip()).finish()
            """
        for filter in ["blob:none", "tree:0"] {
            let clone = folder.appendingPathComponent("partial-" + filter.replacingOccurrences(of: ":", with: "-"))
            try git(folder, ["clone", "-q", "--filter=\(filter)", "file://\(origin.path)", clone.path])
            let counter = folder.appendingPathComponent("\(clone.lastPathComponent).scans")
            try write(#"{"scanner": "scip", "scip": "cat src/a.txt >> \#(counter.path); echo made > {index}"}"#, to: clone.appendingPathComponent(".canvas/ingest.json"))
            try write(lens, to: clone.appendingPathComponent(".canvas/lens.py"))
            let kept = try cacheFolder(of: clone, cache: cache, with: script)
            // HEAD, which the clone checked out, is whole: nothing is fetched
            let head = try ingest([clone.path], with: script, environment: env)
            expectEqual(head.status, 0, "\(filter): \(head.output)\(head.error)")
            expect(!head.output.contains("fetching"), "\(filter): \(head.output)")
            expectEqual(try json(lastRun(in: kept).appendingPathComponent("graph.json"))["drawing"], "a is two, b is bee")
            // the first commit's files (and, treeless, its folders) were never fetched, and are now, from the clone's remote
            expect(try unfetched(clone, c1) > 0, "\(filter): the clone lacks the first commit's files to begin with")
            let older = try ingest([clone.path, "--commit", c1], with: script, environment: env)
            expectEqual(older.status, 0, "\(filter): \(older.output)\(older.error)")
            expect(older.output.contains("fetching the") && older.output.contains("of \(c1.prefix(12)) that this partial clone hasn't fetched, from its remote origin"), "\(filter): \(older.output)")
            expectEqual(try unfetched(clone, c1), 0, "\(filter): nothing of the commit is missing now")
            expectEqual(try String(contentsOf: counter, encoding: .utf8), "two\none\n", "\(filter): the scan of each commit ran on that commit's files")
            expectEqual(try json(lastRun(in: kept).appendingPathComponent("graph.json"))["drawing"], "a is one, b is bee", "\(filter): the lens read the commit")
            // drawn again, the commit is whole: nothing is fetched
            let again = try ingest([clone.path, "--commit", c1, "--rescan"], with: script, environment: env)
            expectEqual(again.status, 0, again.error)
            expect(!again.output.contains("fetching"), "\(filter): \(again.output)")
        }

        // a shallow clone has only its latest commit: an older one is refused, saying why, with nothing asked of the app
        let shallow = folder.appendingPathComponent("shallow")
        try git(folder, ["clone", "-q", "--depth", "1", "file://\(origin.path)", shallow.path])
        let calls = driverCalls(log).count
        let refused = try ingest([shallow.path, "--commit", c1], with: script, environment: env)
        expectEqual(refused.status, 1, refused.output)
        expect(refused.error.contains("can't find the commit \(c1)") && refused.error.contains("a shallow clone") && refused.error.contains("git fetch --unshallow"), refused.error)
        expectEqual(driverCalls(log).count, calls, "refused before the driver was asked")
    },
    test("a package whose product is a list of plugins, as this one is: a line that ends + shipped type-checks against the plugins' modules, and the scan keeps the line's own dependencies") {
        let folder = try scratchFolder("shipped")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = folder.appendingPathComponent("repo"), scratch = folder.appendingPathComponent("index"), model = folder.appendingPathComponent("scan.json")
        func put(_ path: String, _ text: String) throws { try write(text, to: repo.appendingPathComponent(path)) }
        // App names no plugin and is made of the list; its tests call Kit, which their line doesn't write
        try put("Package.swift", listedPackage(testsShip: true))
        try put("Sources/Core/Core.swift", "public func core() -> Int { 1 }\n")
        try put("Sources/Kit/Kit.swift", "import Core\n\npublic struct KitPlugin {\n    public init() {}\n    public var count: Int { core() + 1 }\n}\n")
        try put("Sources/App/main.swift", "import Core\n\nprint(core())\n")
        try put("Tests/AppTests/AppTests.swift", "import Core\nimport Kit\n\nfunc both() -> Int { core() + KitPlugin().count }\n")
        let scanners = ingestSkill("scanners")
        let sdk = (try? String(contentsOfFile: "build/.sdk", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        @MainActor func scanner(_ script: String, _ arguments: [String]) throws -> ProcessOutput {
            try run(URL(fileURLWithPath: python), [scanners.appendingPathComponent(script).path] + arguments,
                    environment: sdk.map { ["SDKROOT": $0] } ?? [:], timeout: 280)
        }
        let built = try scanner("swift_index_build.py", [repo.path, scratch.path])
        expectEqual(built.status, 0, built.output + built.error)
        expect(built.output.contains("interfaces: made 2 of 2 (Core, Kit)\n") && built.output.contains("indexes: made 4 of 4 (App, AppTests, Core, Kit)\n"), built.output)

        // what the board draws its arrows from is what each line writes: the app's card points at Core, never at every plugin
        let analyzed = try scanner("swift_analyze.py", [repo.path, model.path])
        expectEqual(analyzed.status, 0, analyzed.output + analyzed.error)
        let modules = try json(model)["modules"]?.arrayValue ?? []
        func deps(_ name: String) -> [String] { (modules.first { $0["name"] == .string(name) }?["deps"]?.arrayValue ?? []).compactMap(\.stringValue) }
        expectEqual(deps("App"), ["Core"])
        expectEqual(deps("AppTests"), ["Core"])
        expectEqual(deps("Kit"), ["Core"])

        // without + shipped, a line's own dependencies are all a compile of it reads
        try put("Package.swift", listedPackage(testsShip: false))
        let undeclared = try scanner("swift_index_build.py", [repo.path, scratch.path])
        expect(undeclared.status != 0 && undeclared.output.contains("index AppTests: failed") && undeclared.output.contains("no such module 'Kit'"), undeclared.output + undeclared.error)
    },
])
