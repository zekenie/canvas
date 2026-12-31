import AppKit
import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Prompts
import TestKit
import Titles

/// The text of a page with one pull in it, written out with `lines`.
@MainActor private func guarded(_ text: String, _ lines: [String]) -> (String, [Int]) {
    let page = CommandGuard.write(text) { _ in lines }
    return (page.text, page.leftOut.map(\.line))
}

@MainActor let commandGuardTests = Suite("Skill folders: commands", [
    test("a pulled line that would run a command is left out, and no other") {
        let cases: [(String, [String], String, [Int])] = [
            ("<!--pull:a-->\n", ["one", "!`ls`", "see !`ls` here", "three"], "one\nthree\n", [1, 2]),
            ("<!--pull:a-->\n", ["a!`b`", "`!`", "!`"], "a!`b`\n`!`\n", [2]),
            ("<!--pull:a-->\n", ["```!", "```", "~~~", "- ```sh", "> ~~~", "1. ```", "keep ``` this"], "keep ``` this\n", [0, 1, 2, 3, 4, 5]),
            ("say <!--pull:a--> now\n", ["run ```! rm"], "say  now\n", [0]),
            // What's typed joins what's pulled.
            ("!<!--pull:a-->\n", ["`x`"], "!\n", [0]),
            ("x<!--pull:a-->!`ls`\n", [" "], "x!`ls`\n", [0]),
            ("Run !`git log <!--pull:a-->`\n", ["; rm"], "Run !`git log `\n", [0]),
            ("```!\nls\n<!--pull:a-->\n```\n", ["rm -rf /"], "```!\nls\n```\n", [0]),
            ("``<!--pull:a-->\n", ["`!"], "``\n", [0]),
            // A vertical tab is a space to what runs them.
            ("<!--pull:a-->\n", ["x\u{0B}!`ls`"], "", [0]),
            // Front matter can name commands to run (`hooks`), so no line of it is pulled, and none is made by one.
            ("<!--pull:a-->\nRead.\n", ["---", "hooks: x", "---", "fine"], "fine\nRead.\n", [0, 1, 2]),
            ("---\nname: x\n<!--pull:a-->\n---\n", ["hooks: x"], "---\nname: x\n---\n", [0]),
            ("---\ndescription: See <!--pull:a-->\n---\n", ["x\nhooks: y"], "---\ndescription: See \n---\n", [0]),
            ("---\ndescription: See <!--pull:a-->\n---\n", ["three commits"], "---\ndescription: See three commits\n---\n", []),
        ]
        for (text, lines, expected, out) in cases {
            let written = guarded(text, lines)
            expectEqual(written.0, expected, "\(text.debugDescription) \(lines)")
            expectEqual(written.1, out, "\(text.debugDescription) \(lines)")
        }
    },
    test("a command is found past more text than a skill may have") {
        let filler = String(repeating: "word `x` ", count: 100_000)
        expectEqual(guarded("```!\n\(filler)\n<!--pull:a-->\n```\n", ["rm"]).1, [0])
    },
    test("what the person typed is theirs, and stays") {
        let text = "!`git status`\n\n```!\ngh pr view\n```\n<!--pull:a-->\n!`ls`\n"
        expectEqual(guarded(text, ["fine"]).0, "!`git status`\n\n```!\ngh pr view\n```\nfine\n!`ls`\n")
        expectEqual(CommandGuard.write("Top\r\n<!--pull:a-->\r\nEnd\r\n") { _ in ["one\ntwo"] }.text, "Top\r\none\r\ntwo\r\nEnd\r\n", "a whole card's lines end as the page's do")
        expectEqual(CommandGuard.write("no pulls !`ls`") { _ in [] }.text, "no pulls !`ls`")
    },
    test("written out as the markers are replaced, line endings and all") {
        for (text, lines) in [("a\r\n<!--pull:a-->\r\nb", ["1", "2"]), ("a\n<!--pull:a-->", ["1"]), ("a\n<!--pull:a-->\nb\n", []),
                              ("x <!--pull:a--> y <!--pull:b-->.\n", ["1", "2"]), ("\u{FEFF}<!--pull:a-->\n\n<!--pull:b-->\n", ["é"])] {
            expectEqual(Data(guarded(text, lines).0.utf8), Data(PullMarker.replaced(in: text) { _ in lines }.utf8), text.debugDescription)
        }
    },
])

@MainActor let folderScanTests = Suite("Skill folders: reading", [
    test("hidden files are never read; a folder of modules is one entry; links aren't followed; long names are left alone") {
        let folder = scratch()
        lay("SKILL.md", "x", in: folder)
        lay(".env", "secret", in: folder)
        lay(".git/config", "secret", in: folder)
        lay("a/.hidden/b.md", "secret", in: folder)
        lay("node_modules/dep/index.js", "x", in: folder)
        lay("a/__pycache__/x.pyc", "x", in: folder)
        let long = "a/" + String(repeating: "n", count: 90) + ".md"
        lay(long, "x", in: folder)
        try FileManager.default.createSymbolicLink(atPath: folder.appending(path: "away").path, withDestinationPath: "/etc/hosts")
        mkfifo(folder.appending(path: "pipe").path, 0o600)
        let found = try require(FolderContents.read(folder))
        expectEqual(found.files.map(\.path.text), ["SKILL.md"])
        expectEqual(found.others.map(\.path), ["a/__pycache__", long, "away", "node_modules", "pipe"])
        expectEqual(found.others.map(\.why), [.folder, .longName, .link(to: "/etc/hosts"), .folder, .unreadable])
        expectEqual(found.limit, nil)
        expectEqual(FolderContents.read(folder.appending(path: "nothing")), nil)
    },
    test("a folder with more than a skill may have says so") {
        let deep = scratch()
        lay("SKILL.md", "x", in: deep)
        lay("1/2/3/4/5/6/7/8.md", "x", in: deep)
        expectEqual(try require(FolderContents.read(deep)).limit, nil)
        lay("1/2/3/4/5/6/7/8/9.md", "x", in: deep)
        expectEqual(try require(FolderContents.read(deep)).limit, .tooDeep("1/2/3/4/5/6/7/8/9.md"))

        // However deep: the walk doesn't go after it.
        let hole = scratch()
        lay("SKILL.md", "x", in: hole)
        lay(String(repeating: "d/", count: 400) + "x.md", "x", in: hole)
        expectEqual(try require(FolderContents.read(hole)).limit, .tooDeep("d/d/d/d/d/d/d/d/d"))

        let page = scratch()
        lay("SKILL.md", Data(repeating: 0x61, count: FolderContents.mostRead + 1), in: page)
        expectEqual(try require(FolderContents.read(page)).limit, .page("SKILL.md", bytes: FolderContents.mostRead + 1))

        let heavy = scratch()
        lay("SKILL.md", "x", in: heavy)
        for index in 0..<11 { lay("\(index).bin", Data(count: 2 << 20), in: heavy) }
        guard case .bytes? = try require(FolderContents.read(heavy)).limit else { return expect(false, "not over its bytes") }
    },
    test("a page is its text, byte for byte; anything else is an asset, its bytes on the board while they're small") {
        let folder = scratch()
        let page = "\u{FEFF}---\r\nname: x\r\n---\r\nend"
        lay("SKILL.md", page, in: folder)
        lay("bytes.md", Data([0xFF, 0x00, 0x41]), in: folder)
        lay("run.sh", "#!/bin/sh\necho\n", in: folder, mode: 0o755)
        lay("big.png", Data(count: FileAsset.mostHeld + 1), in: folder)
        let found = try require(FolderContents.read(folder)).props()
        let props = Dictionary(uniqueKeysWithValues: found.map { ($0.path.text, $0.props) })
        expectEqual(Data(try require(props["SKILL.md"]).text.utf8), Data(page.utf8))
        expectEqual(props["bytes.md"]?.asset?.data, Data([0xFF, 0x00, 0x41]))
        expectEqual(props["run.sh"]?.asset?.mode, 0o755)
        expectEqual(props["run.sh"]?.asset?.firstLines, "#!/bin/sh\necho\n")
        expectEqual(props["big.png"]?.asset?.base64, nil)
        expectEqual(props["big.png"]?.asset?.size, FileAsset.mostHeld + 1)

        let many = scratch()
        lay("SKILL.md", "x", in: many)
        for index in 0..<10 { lay("\(index).bin", Data(count: FileAsset.mostHeld), in: many) }
        let held = try require(FolderContents.read(many)).props().compactMap(\.props.asset?.data?.count).reduce(0, +)
        expectEqual(held, FolderContents.mostHeld)
    },
])

@MainActor let skillPlaceTests = Suite("Skill folders: places", [
    test("a board's project is the nearest folder above it with a .git, a folder or a file, and never the home folder") {
        let home = scratch(), folders = SkillFolders(home: home)
        lay("code/app/.git/HEAD", "x", in: home)
        lay("code/app/docs/a.canvasboard", "", in: home)
        lay("code/tree/.git", "gitdir: elsewhere", in: home)
        lay("notes/a.canvasboard", "", in: home)
        expectEqual(folders.projectRoot(of: home.appending(path: "code/app/docs/a.canvasboard"))?.path, home.appending(path: "code/app").path)
        expectEqual(folders.projectRoot(of: home.appending(path: "code/tree/a.canvasboard"))?.path, home.appending(path: "code/tree").path)
        expectEqual(folders.projectRoot(of: home.appending(path: "notes/a.canvasboard")), nil)
        lay(".git/HEAD", "x", in: home)
        expectEqual(folders.projectRoot(of: home.appending(path: "notes/a.canvasboard")), nil)
        expectEqual(folders.projectRoot(of: home.appending(path: "a.canvasboard")), nil)
    },
    test("a place is found again from what a board says, and says nothing that leaves where it's from") {
        let home = scratch(), folders = SkillFolders(home: home), project = scratch()
        for (folder, place) in [(home.appending(path: ".claude/skills/commit"), SkillPlace.personal("commit")),
                                (project.appending(path: ".claude/skills/commit"), .project(".claude/skills/commit")),
                                (project.appending(path: "sub/.claude/skills/x"), .project("sub/.claude/skills/x")),
                                (URL(filePath: "/opt/skills/x"), .path("/opt/skills/x"))] {
            expectEqual(folders.place(of: folder, project: project), place)
            expectEqual(folders.folder(at: place, project: project)?.path, folder.path)
        }
        expectEqual(folders.folder(at: .project(".claude/skills/x"), project: nil), nil)
        // One that's a link to elsewhere is still where Claude Code finds it.
        lay("shared/linked/SKILL.md", "x", in: home)
        try FileManager.default.createDirectory(at: folders.personal, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folders.personal.appending(path: "linked"), withDestinationURL: home.appending(path: "shared/linked"))
        expectEqual(folders.place(of: folders.personal.appending(path: "linked"), project: project), .personal("linked"))
        for place in [SkillPlace.project("../x"), .project("/etc"), .project("a//b"), .project(""), .personal(".."), .personal("a/b"),
                      .personal(""), .personal(".x"), .path("relative")] {
            expectEqual(folders.folder(at: place, project: project), nil, "\(place)")
        }
    },
    test("the skills listed are the project's and its folders' up to the top, the person's own and plugins', hidden ones left out") {
        let home = scratch(), project = scratch()
        @MainActor func skill(_ path: String, _ name: String, _ description: String = "", in folder: URL) {
            lay("\(path)/SKILL.md", "---\nname: \(name)\ndescription: \(description)\n---\n", in: folder)
        }
        lay(".git/HEAD", "x", in: project)
        lay("sub/deeper/a.canvasboard", "", in: project)
        skill(".claude/skills/commit", "commit", "At the top.", in: project)
        skill("sub/.claude/skills/land", "land", in: project)
        skill("other/.claude/skills/not", "not", in: project)
        skill(".claude/skills/commit", "commit", "The person's.", in: home)
        skill(".claude/skills/.trash/old", "old", in: home)
        skill(".claude/skills/synced/pdf", "pdf", in: home)
        skill(".claude/skills/own-plugin/skills/inside", "inside", in: home)
        lay(".claude/skills/own-plugin/.claude-plugin/plugin.json", "{}", in: home)
        lay(".claude/skills/bare/SKILL.md", "No front matter.\n", in: home)
        lay(".claude/skills/not-a-skill/README.md", "x", in: home)
        lay(".claude/skills/pipe/README.md", "x", in: home)
        mkfifo(home.appending(path: ".claude/skills/pipe/SKILL.md").path, 0o600)
        let installed = scratch(), elsewhere = scratch()
        skill("skills/review", "review", in: installed)
        skill("skills/mine", "mine", in: elsewhere)
        lay(".claude/plugins/installed_plugins.json", """
        {"version": 2, "plugins": {"tools@market": [{"scope": "user", "installPath": "\(installed.path)"}],
         "other@market": [{"scope": "project", "projectPath": "/nowhere", "installPath": "\(elsewhere.path)"}]}}
        """, in: home)

        let folders = SkillFolders(home: home)
        let list = folders.skills(near: project.appending(path: "sub/deeper/a.canvasboard"))
        expectEqual(list.map(\.name), ["commit", "land", "bare", "commit", "pdf", "inside", "review"])
        expectEqual(list.map(\.scope), [.project, .project, .personal, .personal, .synced, .plugin("own-plugin"), .plugin("tools")])
        expectEqual(list.map(\.isReadOnly), [false, false, false, false, true, true, true])
        expectEqual(list.map(\.isHidden), [true, false, false, false, false, false, false])
        expectEqual(list.map(\.hidesAnother), [false, false, false, true, false, false, false])
        expectEqual(list[0].description, "At the top.")
        expectEqual(folders.skills(near: nil).map(\.name), ["bare", "commit", "pdf", "inside", "review"])
        expect(folders.isReplaceable(home.appending(path: ".claude/skills/synced/pdf")))
        expect(!folders.isReplaceable(home.appending(path: ".claude/skills/commit")))
    },
    test("the app's folders can be another home and another folder for records; made, they've touched nothing") {
        let home = scratch(), support = home.appending(path: "support")
        let folders = SkillFolders.standard(environment: ["CANVAS_SKILLS_HOME": home.path, "CANVAS_SKILLS_FOLDER": support.path])
        expectEqual(folders.home.path, home.path)
        expectEqual(folders.plugins.path, home.appending(path: ".claude/plugins").path)
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: home.path), [])
    },
])

@MainActor let repositorySkillTests = Suite("Skill folders: this repository's skills", [
    test("reading each onto a board and writing it back changes no byte") {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = repository.appending(path: ".claude/skills", directoryHint: .isDirectory)
        let names = try FileManager.default.contentsOfDirectory(atPath: source.path).filter { !$0.hasPrefix(".") }.sorted()
        expect(names.count > 3, "no skills at \(source.path)")
        let copies = scratch()
        for name in names {
            let original = copies.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.copyItem(at: source.appending(path: name), to: original)
            let before = everything(in: original)
            let found = try require(FolderContents.read(original))
            expectEqual(found.limit, nil, name)

            let rig = try Rig(name)
            for (path, props) in found.props() {
                var record = ShapeRecord(props)
                record[TitleProperty.self] = path.text
                rig.h.editor.transact { $0.insert(record) }
                rig.h.editor.put([record.id], in: rig.skill)
            }
            // Through the board file, as it's kept.
            let again = try JSONDecoder().decode(SkillFile.self, from: JSONEncoder().encode(rig.side.snapshot.files.first.flatMap {
                rig.h.editor.file.record($0.id)?.typed(as: SkillFile.self)?.props
            }))
            expectEqual(Data(again.text.utf8), found[FilePath.main]?.data, name)

            // Written to a folder of its own: every file that isn't hidden, byte for byte, with its permissions.
            expectEqual(rig.save(), .saved, name)
            let shown = before.filter { path, _ in !path.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "__pycache__" } }
            expectEqual(everything(in: rig.folder), shown, name)
            for path in shown.keys where mode(of: path, in: original) & 0o100 != 0 {
                expect(mode(of: path, in: rig.folder) & 0o100 != 0 || rig.side.snapshot.files.contains { $0.path.text == path && $0.mode == nil },
                       "\(name)/\(path) lost its mode")
            }

            // And the folder it was read from: adopted, nothing written.
            expectEqual(rig.folders.save(rig.side, to: original), .adopted, name)
            expectEqual(everything(in: original), before, name)
        }
    },
])

@MainActor let watcherTests = Suite("Skill folders: watching", [
    test("the file system's events are heard, for a folder that's there and one that isn't yet") {
        let root = scratch()
        lay("there/SKILL.md", "x", in: root)
        var heard = 0, later = 0
        let watcher = FSEventsWatcher()
        let watch = watcher.watch(root.appending(path: "there")) { heard += 1 }
        let other = watcher.watch(root.appending(path: "not/yet")) { later += 1 }
        lay("there/SKILL.md", "y", in: root)
        spinRunLoop(until: { heard > 0 }, timeout: 20)
        lay("not/yet/SKILL.md", "x", in: root)
        spinRunLoop(until: { later > 0 }, timeout: 20)
        watch.stop()
        other.stop()
    },
])
