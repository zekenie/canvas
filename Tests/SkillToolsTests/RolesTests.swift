import CanvasRPC
import Foundation
import SkillTesting
import TestKit

// A module's role is what its line in Package.swift says, and the audit holds the graph to it (build.sh). The guide's table, the map in CLAUDE.md and the lens
// this repository is drawn by say the roles too, in words and colors: here they are held to those lines and to each other. (test.sh runs this again when a
// doc it names has changed: the guide, CLAUDE.md, and the cards the map is of, ".claude/rules/*.md".)

@MainActor let rolesTests = Suite("roles: the guide's table, the map and the lens this repository is drawn by say the ones Package.swift's lines do", [
    test("the guide's table has a row for each role a line says, and what it gives for example is of that role") {
        let tags = try moduleTags(), roles = try guideRoles()
        expectEqual(roles.map(\.tag).sorted(), Set(tags.values.map(told)).sorted())
        for role in roles {
            expect(!role.examples.isEmpty, "\(role.name): no example")
            for module in role.examples { expectEqual(tags[module].map(told), role.tag, "\(module), for example of \(role.name)") }
        }
    },
    test("each topic of the map in CLAUDE.md is under the role of a module its card is for") {
        let tags = try moduleTags(), roles = try guideRoles(), map = try text("CLAUDE.md")
        for role in roles where role.tag != "core" {
            // **Platform**, engines (work that other modules ask for), and for the verticals **Product** (the verticals, the kinds)
            let heading = try require(map.components(separatedBy: "\n").first { $0.hasPrefix("**") && $0.lowercased().contains(role.name.lowercased() + "s ") || $0.hasPrefix("**Product**") && role.tag == "product" }, "no heading for \(role.name)")
            let topics = map.components(separatedBy: heading + "\n")[1].components(separatedBy: "\n\n")[0].matches(of: #/- \[([^\]]+)\]\((\.claude/rules/[^)]+)\)/#)
            expect(!topics.isEmpty, "no topic under \(heading)")
            for topic in topics {
                let paths = try text(String(topic.2)).components(separatedBy: "\n---")[0]   // the sources and tests the card is for
                let modules = paths.matches(of: #/"(?:Sources|Examples)/(\w+)/#).map { String($0.1) }
                expect(modules.contains { tags[$0] == role.tag }, "\(topic.1) is under \(role.name), and its card is for \(Set(modules).sorted().map { "\($0) (\(tags[$0] ?? "?"))" }.joined(separator: ", "))")
            }
        }
    },
    test("the lens has each role as the guide says it: a type of its name and words with a color no other has, on the card of a module whose line says it") {
        let folder = try scratchFolder("roles")
        defer { try? FileManager.default.removeItem(at: folder) }
        let roles = try guideRoles(), said = Set(try moduleTags().values).sorted()
        // a package with a module for each tag Package.swift's lines have
        let repo = try makeRepository("roles", in: folder, files: Dictionary(uniqueKeysWithValues: said.indices.map { ("Sources/M\($0)/M.swift", "struct M {}\n") }).merging([
            "Package.swift": "let ships = [\n]\nlet package = Package(name: \"Roles\", targets: [\n" + said.enumerated().map { "    .target(name: \"M\($0)\"), // layer: \($1)\n" }.joined() + "])\n",
            "docs/plugin-system.md": "`registry.report` prints who contributes what: the runtime half of the graph, pinned by a test.\n\n```\n```\n",
            "Sources/Canvas/Plugins/Registry.swift": "",
        ]) { $1 })
        let scan = folder.appendingPathComponent("scan.json"), graph = folder.appendingPathComponent("graph.json")
        let scanned = try run(URL(fileURLWithPath: python), ["-s", "-B", ingestSkill("scanners/swift_analyze.py").path, repo.path, scan.path])
        expectEqual(scanned.status, 0, scanned.output + scanned.error)
        let made = try lensRunner(repo, scan: scan, graph: graph, lens: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".canvas/lens.py"))
        expectEqual(made.status, 0, made.output + made.error)
        expect(!made.error.contains("roles leave out"), made.error)
        let nodes = try json(graph)["nodes"]?.arrayValue ?? []
        func node(_ key: String) -> JSON? { nodes.first { $0["key"] == .string(key) } }
        var colors: [String] = []
        for role in roles {
            let name = role.name == "Core" ? "Core module" : role.name   // the band under the others is called Core
            let type = try require(node("type:\(name)"), "no type \(name): \(made.error)")
            expectEqual(type["props"]?["text"]?.stringValue, role.words.prefix(1).uppercased() + role.words.dropFirst() + ".")
            expectEqual(type["props"]?["is"], ["type:Module"])
            colors.append(type["props"]?["schema"]?["properties"]?["$color"]?["const"]?.stringValue ?? "")
            for (i, tag) in said.enumerated() where told(tag) == role.tag { expectEqual(node("module:M\(i)")?["props"]?["is"], .array([.string("type:\(name)")]), tag) }
        }
        expect(Set(colors).count == roles.count && !colors.contains(""), "a color each: \(colors)")
        expectEqual(nodes.compactMap { $0["key"]?.stringValue }.filter { $0.hasPrefix("legend:") }.map { String($0.split(separator: ":")[2]) }, roles.map { $0.name == "Core" ? "Core module" : $0.name }, "the key's order is the table's")
    },
])

private func text(_ path: String) throws -> String {
    try String(contentsOf: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(path), encoding: .utf8)
}

/// What each module's line in Package.swift says it is, the tests' and their support's aside, without what an extension is of: `core private`, `platform trait`.
private func moduleTags() throws -> [String: String] {
    var tags: [String: String] = [:]
    for line in try text("Package.swift").components(separatedBy: "\n") {
        guard let name = line.firstMatch(of: #/name: "(\w+)"/#)?.1, let tag = line.firstMatch(of: #/// layer: ([a-z ]+?)(?: of \w+)?\s*$/#)?.1, !tag.hasPrefix("test") else { continue }
        tags[String(name)] = String(tag)
    }
    return tags
}

/// A tag as the guide's table says it, where the core's private modules are the core's.
private func told(_ tag: String) -> String { tag == "core private" ? "core" : tag }

/// The guide's table of roles, a row each: | **Trait** | something any shape can have | `platform trait` | Titles, Locking, Mentions |
private func guideRoles() throws -> [(name: String, words: String, tag: String, examples: [String])] {
    let section = try text("docs/plugin-system.md").components(separatedBy: "\n### Roles\n")[1].components(separatedBy: "\n### ")[0]
    return section.matches(of: #/\| \*\*([^*]+)\*\* \| ([^|]+) \| `([^`]+)` \| ([^|]+) \|/#).map { (String($0.1), String($0.2), String($0.3), $0.4.components(separatedBy: ", ")) }
}
