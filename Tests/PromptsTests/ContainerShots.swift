import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Mentions
import Prompts
import Selection
import TestKit
import Titles

/// The states of a skill, as pictures to look at (`PROMPT_SHOTS=<folder>`).
@MainActor private func picture(_ h: EditorHarness, _ name: String, dark: Bool = false, editing: Bool = false) throws {
    try shoot(renderBitmap(h.editor, size: CGSize(width: 720, height: 520), scale: 2, dark: dark), name)
}

@MainActor private func board() throws -> (EditorHarness, skill: ShapeID, main: ShapeID) {
    let h = try promptHarness()
    let skill = h.skill("commit-message", at: CGRect(x: 40, y: 40, width: 620, height: 340))
    let main = h.file("SKILL.md", "---\nname: commit-message\ndescription: Write a commit message. Use when committing.\n---\n# Commit messages\nSay why the change was made before what it does.\n- Before writing, read [examples.md](examples.md)\n",
                      in: skill, at: CGPoint(x: 64, y: 90))
    let examples = h.file("examples.md", "# Good ones\nMatch how these sound.\n", in: skill, at: CGPoint(x: 450, y: 90))
    h.editor.transact { $0.update(examples, as: SkillFile.self) { $0.props.frame.size.width = 190 } }
    h.editor.transact { $0.update(main, as: SkillFile.self) { $0.props.frame.size.width = 380 } }
    h.editor.transact { $0.update(skill, as: Skill.self) { $0.props.frame = CGRect(x: 40, y: 40, width: 620, height: 340) } }
    return (h, skill, main)
}

@MainActor let containerShotTests = Suite("A skill, drawn", [
    test("each state of a skill is drawn, to be looked at") {
        guard shotsFolder != nil else { return }
        do {
            let h = try promptHarness()
            _ = h.key("l")
            h.click(at: CGPoint(x: 340, y: 240))
            h.editor.endEditing()
            h.wait(1)
            h.editor.selection = nil
            try picture(h, "empty")
            try picture(h, "empty-dark", dark: true)
        }
        do {
            let (h, skill, _) = try board()
            try picture(h, "rest")
            try picture(h, "rest-dark", dark: true)
            h.editor.selection = skill
            try picture(h, "selected")
            try picture(h, "selected-dark", dark: true)
            _ = h.editor.shapeParts(of: skill).first { $0.title.contains("tokens") }.map { h.click(at: h.view(CGPoint(x: $0.rect.midX, y: $0.rect.midY))) }
            try picture(h, "tokens")
            try picture(h, "tokens-dark", dark: true)
            h.editor.selection = nil
            h.editor.transact { $0.update(skill, as: Skill.self) { $0.props.origin = "/plugins/x" } }
            try picture(h, "from-a-plugin")
            try picture(h, "from-a-plugin-dark", dark: true)
            h.editor.selection = skill
            try picture(h, "from-a-plugin-selected")
        }
        do {
            let (h, _, _) = try board()
            h.memo("Session: and its folder.", "trailers", at: CGPoint(x: 480, y: 400))
            h.press(at: CGPoint(x: 580, y: 450))
            h.drag(to: CGPoint(x: 400, y: 300))
            h.drag(to: CGPoint(x: 300, y: 250))
            try picture(h, "drag-note-in")
            h.release()
            h.wait(1)
            try picture(h, "note-became-file")
        }
        do {
            let (h, _, _) = try board()
            let ids = [h.memo("Session: and its folder.", "trailers", at: CGPoint(x: 40, y: 400)), h.memo("Two", "two", at: CGPoint(x: 280, y: 400))]
            h.editor.selectedShapeIDs = ids
            h.press(at: CGPoint(x: 100, y: 450))
            h.drag(to: CGPoint(x: 200, y: 400))
            h.drag(to: CGPoint(x: 160, y: 280))
            try picture(h, "drag-notes-in")
        }
        do {
            let h = try promptHarness(), it = h.skill("a-skill-of-a-long-name-in-a-narrow-frame", at: CGRect(x: 40, y: 40, width: 260, height: 200))
            h.editor.selection = it
            try picture(h, "narrow")
            h.editor.promptBoard?.say(CardNotice("Folder not found", tone: .amber, choices: [.init("find", "Find…"), .init("again", "Save Again")]), of: it) { _ in }
            try picture(h, "narrow-missing", dark: true)
        }
        do {
            let (h, skill, _) = try board()
            h.zoom(to: 0.2)
            _ = skill
            try picture(h, "far-out")
        }
        do {
            let (h, skill, _) = try board()
            h.editor.promptBoard?.say(CardNotice("Folder not found", tone: .amber, choices: [.init("find", "Find…"), .init("again", "Save Again")]), of: skill) { _ in }
            try picture(h, "folder-missing")
            h.editor.promptBoard?.say(CardNotice("", path: ".claude/skills/commit-message"), of: skill) { _ in }
            try picture(h, "saved")
        }
    },
])
