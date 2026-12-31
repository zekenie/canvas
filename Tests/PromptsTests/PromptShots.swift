import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TextEditing
import TestKit

/// The states of a prompt's card as the design's pictures have them, written where `PROMPT_SHOTS` says.
@MainActor private struct Scene {
    let h: EditorHarness
    let skill: ShapeID
    let prompt: ShapeID
    let card: ShapeID

    init(_ text: MentionText, joined: Bool = true) throws {
        h = try promptHarness()
        let it = h.skill(saying: "---\nname: commit-message\n---\n\n# Commit messages\nSay why the change was made, then what it does.\n")
        skill = it.skill
        h.file("examples.md", "An example", in: skill, at: CGPoint(x: 24, y: 200))
        card = h.memo(MentionText([.text(String(repeating: "diff --git a/Sources/CanvasUI/Board.swift\n+ keep the zoom\n", count: 120))]), "Keep the zoom when a board opens", at: CGPoint(x: 1600, y: 0))
        prompt = h.prompt(text, at: CGPoint(x: 700, y: 60))
        if joined {
            let registry = h.editor.registry, prompt = prompt, skill = skill
            _ = h.editor.transact("Join") { $0.join(prompt, to: skill, by: registry) }
        }
    }

    func fill(_ cards: [ShapeID]) {
        for card in cards { _ = h.editor.transact("Fill") { $0.put(card, called: "Keep the zoom when a board opens", in: prompt, at: "change") } }
    }

    /// The card alone, with room about it for its pill and its ring.
    func picture(_ name: String, selected: Bool = false, dark: Bool = false) throws {
        h.editor.selectedShapeIDs = selected ? [prompt] : []
        let frame = try require(h.editor.shapeContext.frame(of: prompt)).insetBy(dx: -30, dy: -46)
        h.editor.camera.origin = frame.origin
        try shoot(renderBitmap(h.editor, size: frame.size, scale: 2, dark: dark), name)
    }
}

private let asked: MentionText = "Write the commit message for {{change}}"

@MainActor let promptShots = Suite("Pictures of a prompt", [
    test("every state of the card") {
        guard shotsFolder != nil else { return }
        try Scene("").picture("empty", selected: true)
        try Scene(asked).picture("blank", selected: true)
        try Scene(asked).picture("blank-dark", selected: true, dark: true)
        let pill = try Scene("")
        pill.h.editor.transact("Type") { $0.update(pill.prompt, as: PromptCard.self) { $0.props.text = MentionText([.text("Write the commit message for "), .mention(PartAddress(pill.card), label: "Keep the zoom when a board opens")]) } }
        try pill.picture("mention")
        try pill.picture("mention-dark", dark: true)
        let typing = try Scene(asked)
        expect(typing.h.editor.beginEditing(typing.prompt))
        let view = try require(typing.h.editor.makeEditingView())
        (view.firstResponder as? NSTextView)?.setSelectedRange(NSRange(location: 38, length: 0))
        try typing.picture("typing", selected: true)
        try typing.picture("typing-dark", selected: true, dark: true)
        typing.h.editor.endEditing()
        try Scene("Turn these into release notes:", joined: false).picture("no-skill")
        let one = try Scene(asked)
        one.fill([one.card])
        try one.picture("filled")
        try one.picture("filled-dark", dark: true)
        let several = try Scene(asked)
        several.fill([several.card, several.h.memo("two", "Two", at: CGPoint(x: 1900, y: 0)), several.h.memo("three", "Three", at: CGPoint(x: 2200, y: 0))])
        try several.picture("several")
        several.h.editor.transact("Delete") { $0.delete([several.card]) }
        try several.picture("several-gone")
        let narrow = try Scene(asked)
        narrow.fill([narrow.card])
        narrow.h.editor.transact("Narrow") { $0.update(narrow.prompt, as: PromptCard.self) { $0.props.frame.size.width = 200 } }
        try narrow.picture("narrow")
        narrow.h.editor.transact("Delete") { $0.delete([narrow.card]) }
        try narrow.picture("narrow-gone")
        let deleted = try Scene(asked)
        deleted.fill([deleted.card])
        deleted.h.editor.transact("Delete") { $0.delete([deleted.card]) }
        try deleted.picture("gone")
        let needed = try Scene(asked)
        _ = needed.h.editor.promptParts?.prompt?.request(of: needed.prompt, at: nil)
        needed.h.editor.promptParts?.prompt?.show([.needed(blank: "change")], of: needed.prompt)
        try needed.picture("needed")
        let retired = try Scene(asked)
        retired.h.editor.transact("Model") { $0.update(retired.prompt, as: PromptCard.self) { $0.props.models = ["claude-opus-4"] } }
        try listed(retired.h, retired.prompt)
        try retired.picture("retired")
        let long = try Scene(MentionText([.text(String(repeating: "word ", count: 700_000))]))
        try long.picture("too-long")
        let notice = try Scene(asked)
        notice.h.editor.promptBoard?.say(CardNotice("Not signed in to a model", tone: .amber, choices: [.init("settings", "Settings…")]), of: notice.prompt)
        try notice.picture("not-signed-in")
        try notice.picture("not-signed-in-dark", dark: true)
        let far = try Scene(asked)
        far.h.editor.camera.origin = CGPoint(x: 640, y: 0)
        far.h.editor.camera.setZoom(0.2, around: .zero)
        try shoot(renderBitmap(far.h.editor, size: CGSize(width: 120, height: 80), scale: 2), "far")
    },
    test("notes in a prompt's rows") {
        guard shotsFolder != nil else { return }
        let both: MentionText = "Write the commit message for {{change}}. Keep it {{length}}."
        for (suffix, dark) in [("", false), ("-dark", true)] {
            let scene = try Scene(both)
            scene.fill([scene.card])
            let length = scene.h.memo("under five lines", "length", at: CGPoint(x: 1600, y: 300)), longer = scene.h.memo("as long as it needs", "longer", at: CGPoint(x: 1600, y: 500))
            scene.h.editor.transact("Fill") { _ = $0.put(length, called: "length", in: scene.prompt, at: "length") }
            try scene.picture("note-row\(suffix)", selected: true, dark: dark)
            let part = try require(scene.h.editor.shapeParts(of: scene.prompt).first { $0.title.hasPrefix("length:") })
            scene.h.editor.camera.origin = .zero
            scene.h.editor.camera.setZoom(1, around: .zero)
            scene.h.press(at: scene.h.view(CGPoint(x: 1610, y: 510)))
            scene.h.drag(to: scene.h.view(CGPoint(x: part.rect.midX, y: part.rect.midY)))
            let frame = try require(scene.h.editor.shapeContext.frame(of: scene.prompt)).insetBy(dx: -30, dy: -46)
            @MainActor func carried(_ name: String) throws { try shoot(renderBitmap(scene.h.editor, size: CGSize(width: frame.maxX + 60, height: frame.maxY + 60), scale: 2, dark: dark), "\(name)\(suffix)") }
            try carried("note-drop")
            // On the words: at the caret, on a blank with nothing in it, and on one that's filled.
            for (name, x, y) in [("note-use", 60.0, 23.0), ("note-swap", 60.0, 41.0)] {
                scene.h.drag(to: scene.h.view(CGPoint(x: part.rect.minX + x, y: frame.minY + 46 + y)))
                try carried(name)
            }
            scene.h.drag(to: scene.h.view(CGPoint(x: part.rect.midX, y: part.rect.midY)))
            scene.h.release()
            scene.h.wait(1000)
            _ = longer
            try scene.picture("note-two\(suffix)", selected: true, dark: dark)
            // The row's list, which is a window of its own: its picture is taken by itself.
            let tone = scene.h.memo("plainly, as you’d tell a teammate", "tone", at: CGPoint(x: 1600, y: 700))
            try require(scene.h.editor.shapeParts(of: scene.prompt).first { $0.title.hasPrefix("length:") }).press(scene.h.editor)
            let (field, window) = try listField(scene.h)
            field.doCommand(by: #selector(NSResponder.moveDown(_:)))
            let list = try require(field.superview)
            list.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            list.layoutSubtreeIfNeeded()
            let picture = try require(list.bitmapImageRepForCachingDisplay(in: list.bounds))
            list.cacheDisplay(in: list.bounds, to: picture)
            try shoot(picture, "note-list\(suffix)")
            field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            window.close()
            _ = tone
            scene.h.editor.promptBoard?.look(at: scene.prompt) { $0.isTurned = true }
            try scene.picture("note-sent\(suffix)", dark: dark)
        }
    },
])
