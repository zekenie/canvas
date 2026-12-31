import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Geometry
import Mentions
import Prompts
import Selection
import TestKit

// A skill's cards that open and close where they are: a file, its sections, its description. Closed, all is where it was.

private let names = ["pruning", "watering", "grafting", "mulching", "sowing", "staking", "thinning", "weeding", "wintering"]
private let longest = "Which plants to cut, when, and how far back. " + String(repeating: "What to look for on the branch first. ", count: 14)
private let long = "---\nname: pruning\ndescription: \(longest)\n---\n" + ["Before", "Cuts", "After"].map { "## \($0)\n\n" + (1...30).map { "\($0). A line of it.\n" }.joined() }.joined(separator: "\n")

/// A skill as it's opened from a folder: its page, and nine files a line each beside it, the first a long one. Under it on the board, two notes.
@MainActor private struct Garden {
    let h: EditorHarness, skill: ShapeID, main: ShapeID, files: [ShapeID], under: [ShapeID]
    var editor: CanvasEditor { h.editor }

    init() throws {
        h = try promptHarness()
        skill = h.skill("gardening", at: CGRect(x: 40, y: 60, width: 1036, height: 524))
        main = h.file("SKILL.md", "Read [pruning.md](pruning.md) and [sowing.md](sowing.md).\n", in: skill, at: CGPoint(x: 64, y: 116))
        var files: [ShapeID] = []
        for (at, name) in names.enumerated() {
            let file = h.file("\(name).md", at == 0 ? long : "# \(name)\n\nA little of it.\n", in: skill, at: CGPoint(x: 556, y: 116 + CGFloat(at) * 48))
            h.editor.transact { $0.update(file, as: SkillFile.self) { $0.props.fold = .line; $0.props.frame.size = SkillSpace.line } }
            files.append(file)
        }
        self.files = files
        let main = main
        h.editor.transact { $0.update(main, as: SkillFile.self) { $0.props.links = [PageLink(path: "pruning.md", target: files[0]), PageLink(path: "sowing.md", target: files[4])] } }
        under = [h.memo("Under it", at: CGPoint(x: 60, y: 620)), h.memo("And under that", at: CGPoint(x: 700, y: 700))]
        h.wait(1)
        h.editor.undoHistory.seal()
    }

    init(_ garden: Garden, on h: EditorHarness) { (self.h, skill, main, files, under) = (h, garden.skill, garden.main, garden.files, garden.under) }

    /// The same file, saved and opened again.
    func reopened() throws -> Garden {
        let codec = BoardCodec(registry: editor.registry)
        let h = try EditorHarness(plugins: promptPlugins(), file: codec.decode(codec.encode(editor.file)).file)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        return Garden(self, on: h)
    }

    /// Every shape's record, in the bytes a board has them in, and where each lies.
    var shapes: Data { (try? BoardCodec(registry: editor.registry).encode(editor.document)) ?? Data() }
    var frames: [CGRect] { editor.document.shapes.compactMap { editor.shapeContext.frame(of: $0) } }
    func frame(_ id: ShapeID) -> CGRect { editor.shapeContext.frame(of: id) ?? .null }
    /// Where the arrows from its page are walked.
    var arrows: [String] { editor.shapeParts(of: main).filter { $0.role == .connection }.map(\.title) }

    func press(_ title: String, of id: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        let parts = editor.shapeParts(of: id)
        try require(parts.first { $0.title == title }, "no part “\(title)”: \(parts.map(\.title))", file: file, line: line).press(editor)
        h.wait(1)
    }
    /// Opens or closes the card of one file.
    func turn(_ at: Int) throws {
        let isOpen = h.page(files[at])?.props.fold == .opened
        try press("\(names[at]).md, headings, \(isOpen ? "expanded" : "collapsed")", of: files[at])
    }

    /// Two shapes at one level over each other; "" for none.
    var overlaps: String {
        let shapes = editor.document.shapes.filter { $0.box != nil }
        for (index, a) in shapes.enumerated() {
            for b in shapes.dropFirst(index + 1) where editor.holder(of: a.id) == editor.holder(of: b.id) {
                let over = frame(a.id).intersection(frame(b.id))
                if !over.isNull, over.width > 0.01, over.height > 0.01 { return "\(frame(a.id)) over \(frame(b.id))" }
            }
        }
        return ""
    }
}

@MainActor let pageRoomTests = Suite("Room under a file that opens", [
    test("a file opened and closed leaves every other, the skill and what's under it where they were") {
        let g = try Garden(), start = g.shapes, frames = g.frames, arrows = g.arrows
        try g.turn(0)
        expect(g.frame(g.files[1]).minY > g.frame(g.files[0]).maxY, "what's under it makes room")
        expect(g.frame(g.skill).height > 524 && g.frame(g.under[1]).minY > 700)
        try g.turn(0)
        expectEqual(g.frames, frames)
        expectEqual(g.arrows, arrows)
        expectEqual(g.editor.undoHistory.undoName, "Close File")
        expectEqual(g.editor.roomTaken(by: g.files[0]), nil)
        // Undone it's as it was open, and undone again as it was before.
        g.editor.undo()
        expect(g.frame(g.files[1]).minY > g.frame(g.files[0]).maxY && g.frame(g.skill).height > 524)
        g.editor.undo()
        expectEqual(g.shapes, start)
        g.editor.redo()
        g.editor.redo()
        expectEqual(g.frames, frames)
    },
    test("files opened under each other close in any order") {
        for order in [[0, 3, 5], [5, 3, 0], [3, 0, 5]] {
            let g = try Garden(), frames = g.frames
            for at in [0, 3, 5] { try g.turn(at) }
            for at in order {
                try g.turn(at)
                expectEqual(g.overlaps, "", "\(order)")
            }
            expectEqual(g.frames, frames, "\(order)")
        }
    },
    test("sections of one that's open give back their own, and the file the rest") {
        let g = try Garden(), frames = g.frames
        try g.turn(0)
        let opened = g.frames
        try g.press("Cuts, collapsed", of: g.files[0])
        let cuts = g.frames
        try g.press("Before, collapsed", of: g.files[0])
        try g.press("Before, expanded", of: g.files[0])
        expectEqual(g.frames, cuts)
        try g.press("Cuts, expanded", of: g.files[0])
        expectEqual(g.frames, opened)
        try g.press("Cuts, collapsed", of: g.files[0])
        // Closed with a section open, all of it goes back.
        try g.turn(0)
        expectEqual(g.frames, frames)
        try g.turn(0)
        expectEqual(g.frames, cuts, "and it opens as it was")
        try g.turn(0)
        expectEqual(g.frames, frames)
    },
    test("a skill's page gives back what its long description and its sections took, in any order") {
        let folds = ["description", "Before", "After"]
        for order in [folds, folds.reversed(), ["Before", "description", "After"]] {
            let g = try Garden(), main = g.main
            g.editor.transact {
                $0.makesRoom = false
                $0.update(main, as: SkillFile.self) { $0.props.text = long; $0.props.links = [] }
            }
            let below = g.h.file("notes.md", "Of it.\n", in: g.skill, at: CGPoint(x: 64, y: g.frame(main).maxY + 40)), start = g.frames
            var last = g.frame(below).minY
            for fold in folds {
                try g.press("\(fold), collapsed", of: main)
                expect(g.frame(below).minY > last + 20, "\(fold): \(g.frame(below).minY), \(last)")
                last = g.frame(below).minY
            }
            for fold in order {
                try g.press("\(fold), expanded", of: main)
                expectEqual(g.overlaps, "")
            }
            expectEqual(g.frames, start, "\(order)")
        }
    },
    test("what's typed in it while it's open is given back with it") {
        let g = try Garden(), frames = g.frames
        try g.turn(3)
        let file = g.files[3], was = g.frame(g.files[4]).minY
        for line in 1...4 { g.editor.transact("Typing") { $0.update(file, as: SkillFile.self) { $0.props.text += "\nMore, \(line).\n" } } }
        try g.turn(3)
        expectEqual(g.frames, frames)
        try g.turn(3)
        let now = g.frame(g.files[4]).minY
        expect(now >= was, "\(now), \(was)")
        try g.turn(3)
        expectEqual(g.frames, frames)
    },
    test("one that was moved while it was open stays, and the others go back round it") {
        let g = try Garden(), frames = g.frames, moved = g.files[2]
        try g.turn(0)
        let to = g.frame(g.files[8]).maxY + 10
        g.editor.transact("Move") { $0.update(moved) { $0.box?.origin.y = to } }
        g.editor.transact("Delete") { $0.delete([g.files[5]]) }
        try g.turn(0)
        expectEqual(g.frame(moved).minY, to)
        for at in [1, 3, 4, 6, 7, 8] { expectEqual(g.frame(g.files[at]).minY, 116 + CGFloat(at) * 48) }
        expectEqual(g.overlaps, "")
        expect(g.frame(g.skill).maxY >= g.frame(moved).maxY, "the skill holds it still")
        expectEqual(frames.count - 1, g.frames.count)
    },
    test("saved while it's open and opened again, it closes the same") {
        let g = try Garden(), start = g.shapes
        try g.turn(0)
        try g.turn(4)
        let again = try g.reopened()
        expectEqual(again.shapes, g.shapes)
        try again.turn(0)
        try again.turn(4)
        expectEqual(again.shapes, start)
    },
    test("a page whose section stood open from the start closes it where it is, and opens it again into the room it left") {
        let g = try Garden()
        let main = g.main, words = (1...3).map { "## Part \($0)\n\n" + String(repeating: "A line of it.\n", count: 40) }.joined(separator: "\n")
        g.editor.transact {
            $0.makesRoom = false
            $0.update(main, as: SkillFile.self) { $0.props.text = words; $0.props.links = []; $0.props.open = ["part-1"] }
            $0.update(g.skill) { $0.box?.size.height = 1500 }
        }
        let below = g.h.file("notes.md", "Of it.\n", in: g.skill, at: CGPoint(x: 64, y: g.frame(main).maxY + 40)), start = g.frames
        try g.press("Part 1, expanded", of: main)
        expectEqual(g.frame(below), start.last)
        try g.press("Part 1, collapsed", of: main)
        expectEqual(g.frames, start)
    },
    test("a file that was pushed, picked up and let go of again with Escape, goes back with the rest") {
        let garden = try Garden(), h = garden.h, was = garden.shapes
        try garden.turn(0)
        garden.editor.undoHistory.clear()
        let pushed = garden.frame(garden.files[4])
        h.press(at: h.view(CGPoint(x: pushed.minX + 60, y: pushed.maxY - 6)))
        h.drag(to: h.view(CGPoint(x: pushed.minX + 160, y: pushed.maxY + 80)))
        expect(garden.frame(garden.files[4]) != pushed)
        h.escape()
        h.release()
        h.wait(50)
        expectEqual(garden.frame(garden.files[4]), pushed)
        expect(!garden.editor.canUndo)
        try garden.turn(0)
        expectEqual(garden.shapes, was)
    },
])
