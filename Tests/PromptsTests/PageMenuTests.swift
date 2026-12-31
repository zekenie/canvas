import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import Adornments
import CoreGraphics
import Foundation
import Prompts
import Selection
import TestKit
import Titles

/// The folder's and the container's parts, stood in for: what was asked of them.
@MainActor private final class Asked: SkillSaving, SkillKeeping {
    var said: [String] = []
    var saved = true
    func save(_: ShapeID) {}
    func chooseToOpen() {}
    func skill(at _: URL) -> ShapeID? { nil }
    func isOnDisk(_: ShapeID) -> Bool { saved }
    func showInFinder(_: ShapeID) { said.append("show") }
    func openInEditor(_: ShapeID) { said.append("open") }
    func lacks(_: ShapeID) -> Bool { false }
    func open(_: URL) {}
    func editName(of _: ShapeID) { said.append("name") }
}

/// A skill with a page, a script and `SKILL.md`, its folder's part watched.
@MainActor private func menued() throws -> (h: EditorHarness, main: ShapeID, page: ShapeID, script: ShapeID, asked: Asked) {
    let h = try promptHarness()
    let (skill, main) = h.skill(saying: "Read [a.md](a.md).\n")
    let page = h.file("a.md", "# A\n\nWords.\n", in: skill, at: CGPoint(x: 40, y: 200))
    let script = h.asset("run.py", FileAsset(size: 5, hash: "x", mode: 0o755, firstLines: "x"), in: skill, at: CGPoint(x: 40, y: 340))
    let asked = Asked()
    h.editor.promptParts?.folder = asked
    h.editor.promptParts?.container = asked
    return (h, main, page, script, asked)
}

extension EditorHarness {
    @MainActor func items(_ id: ShapeID) -> [String] {
        editor.selectedShapeIDs = [id]
        return editor.menuForSelection(omitting: [.showContextMenu])?.outline ?? []
    }
}

@MainActor private func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

@MainActor let pageMenuTests = Suite("A file's menu", [
    test("A file's menu edits it, shows it where it's saved and turns it into a note") {
        let (h, main, page, script, asked) = try menued()
        for title in ["Edit", "Show in Finder", "Open in Editor", "Turn into Note", "Delete"] { expect(h.items(page).contains(title), "\(title) of \(h.items(page))") }
        expect(!h.items(script).contains("Turn into Note"))
        expect(!h.items(script).contains("Edit"))
        expect(!h.items(main).contains("Turn into Note"))
        h.editor.selectedShapeIDs = [script]
        h.editor.perform(CanvasCommand("show-file-in-finder"))
        h.editor.perform(CanvasCommand("open-file-in-editor"))
        expectEqual(asked.said, ["show", "open"])
        asked.saved = false
        expect(!h.items(page).contains("Show in Finder"))
    },
    test("Turn into Note puts its words down beside the skill, in one step") {
        let (h, _, page, _, asked) = try menued()
        defer { withExtendedLifetime(asked) {} }
        h.editor.selectedShapeIDs = [page]
        h.editor.perform(CanvasCommand("turn-file-into-note"))
        expect(h.editor.document[page] == nil)
        let note = try require(h.editor.selectedShapeIDs.first)
        expectEqual(h.editor.document[note]?[TitleProperty.self], "a", "the file's name stays with it")
        let frame = try require(h.editor.shapeContext.frame(of: note))
        expect(frame.minX > 520, "outside the skill: \(frame)")
        expectEqual(h.editor.undoHistory.undoName, "Turn into Note")
        h.editor.undo()
        expect(h.editor.document[page] != nil)
    },
    test("A script is opened in the person's editor and not typed in") {
        let (h, _, _, script, asked) = try menued()
        expect(h.editor.beginEditing(script))
        _ = h.editor.makeEditingView()
        wait()
        expect(h.editor.editingShapeID == nil)
        expectEqual(asked.said, ["open"])
    },
    test("A double-click on SKILL.md's name is for the skill's name") {
        let (h, main, _, _, asked) = try menued()
        let pill = try require(h.editor.adornmentFrames(of: main).first?.rect)
        h.click(at: CGPoint(x: pill.midX, y: pill.midY))
        h.click(at: CGPoint(x: pill.midX, y: pill.midY), clickCount: 2)
        _ = h.editor.makeEditingView()
        wait()
        expectEqual(asked.said, ["name"])
        expect(h.editor.editingShapeID == nil)
    },
])
