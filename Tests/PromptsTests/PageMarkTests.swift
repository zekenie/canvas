import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import CoreGraphics
import Foundation
import LanguageModels
import Prompts
import Selection
import TestKit

/// A skill whose `SKILL.md` names `a.md`, which names `b.md`; `c.md` and `d.md` name only each other.
@MainActor private func linkedUp() throws -> (h: EditorHarness, skill: ShapeID, main: ShapeID, files: [String: ShapeID]) {
    let h = try promptHarness()
    let (skill, main) = h.skill(saying: "Read [a.md](a.md).\n")
    var files: [String: ShapeID] = [:]
    for (at, (name, words)) in [("a.md", "See [b.md](b.md)."), ("b.md", "B."), ("c.md", "See [d.md](d.md)."), ("d.md", "See [c.md](c.md).")].enumerated() {
        files[name] = h.file(name, words, in: skill, at: CGPoint(x: 420, y: 40 + CGFloat(at) * 90))
    }
    h.editor.undoHistory.seal()
    return (h, skill, main, files)
}

extension EditorHarness {
    @MainActor func chips(_ id: ShapeID) -> [String] { editor.adornmentFrames(of: id).compactMap { $0.label.text } }
    @MainActor func said(_ id: ShapeID) -> String { editor.accessibleDescription(of: id)?.label ?? "" }
}

@MainActor let pageMarkTests = Suite("What's said of a file", [
    test("A page no link reaches from SKILL.md says not linked, an island of two too") {
        let (h, _, main, files) = try linkedUp()
        for name in ["a.md", "b.md"] { expectEqual(h.chips(files[name]!), [name]) }
        for name in ["c.md", "d.md"] { expectEqual(h.chips(files[name]!), [name, "not linked"]) }
        expectEqual(h.chips(main), ["SKILL.md"])
        expect(h.said(files["c.md"]!).hasPrefix("c.md, page"), h.said(files["c.md"]!))
        expect(h.said(files["c.md"]!).hasSuffix("not linked"), h.said(files["c.md"]!))
    },
    test("Naming a file takes its chip off, and the files it names with it") {
        let (h, _, main, files) = try linkedUp()
        expectEqual(h.chips(files["d.md"]!), ["d.md", "not linked"])
        h.write(main, "Read [a.md](a.md) and [c.md](c.md).\n")
        for name in ["c.md", "d.md"] { expectEqual(h.chips(files[name]!), [name]) }
        h.editor.undo()
        expectEqual(h.chips(files["d.md"]!), ["d.md", "not linked"])
    },
    test("A script says its size and no page is asked of it; a long page says its tokens") {
        let (h, skill, _, _) = try linkedUp()
        let script = h.asset("scripts/run.py", FileAsset(size: 11_264, hash: "x", mode: 0o755, firstLines: "#!/usr/bin/env python3\n"), in: skill, at: CGPoint(x: 40, y: 400))
        let long = h.file("long.md", String(repeating: "one line of words\n", count: 70), in: skill, at: CGPoint(x: 40, y: 600))
        expectEqual(h.chips(script), ["scripts/run.py", "11 KB"])
        expectEqual(h.chips(long).count, 3)
        expect(h.said(script).contains("script"), h.said(script))
    },
    test("A page's tokens are one count on the skill and on its card: SKILL.md without its front matter, a pull's lines counted") {
        let (h, skill, main, files) = try linkedUp()
        let lines = (0..<70).map { "Line \($0) of what to do." }.joined(separator: "\n")
        h.write(main, "---\nname: review\ndescription: \(String(repeating: "When to use it. ", count: 20))\n---\n\n\(lines)\n[a.md](a.md) [b.md](b.md) [c.md](c.md) [d.md](d.md)\n")
        let pulling = files["a.md"]!, pulled = [PulledLine(String(repeating: "- a line off the board ", count: 40))]
        h.write(pulling, lines + "\n<!--pull:q1-->\n")
        h.editor.transact { $0.keep(["q1": pulled], of: pulling) }
        h.editor.promptBoard?.say(["q1": .lines(pulled)], of: pulling)
        let texts = [main, pulling].map { h.page($0)?.props.text ?? "" }
        func said(_ count: Int) -> String { count < 1000 ? "\(count)" : String(format: "%.1fk", Double(count) / 1000) }
        let used = ModelTokens.estimate(FrontMatter.body(of: texts[0]))
        let asked = ModelTokens.estimate(texts[1].replacingOccurrences(of: "<!--pull:q1-->", with: pulled[0].text))
        let count = try require(h.editor.shapeParts(of: skill).first { $0.title.contains("when it’s used") }).title
        expect(count.contains("when it’s used \(used.formatted())"), count)
        expectEqual(h.chips(main).last, said(used))
        expectEqual(h.chips(pulling).last, said(asked))
    },
    test("A card that asks is over the ones it reaches while it does, drawn and pressed") {
        let (h, _, _, files) = try linkedUp()
        let file = files["a.md"]!, under = files["b.md"]!
        var chosen: [String] = []
        h.editor.promptBoard?.say(CardNotice("Changed in the folder", choices: [.init("formula", "Keep Formula"), .init("text", "Keep Text")]), of: file) { chosen.append($0) }
        let choices = h.editor.shapeParts(of: file).filter { $0.title.hasPrefix("Keep") }, below = try require(h.editor.shapeContext.frame(of: under))
        expectEqual(choices.map(\.title), ["Keep Formula", "Keep Text"])
        // The next file down is over them, by where the two lie.
        h.editor.transact { $0.update(under) { $0.box?.origin.y = choices[0].rect.minY - 4 } }
        expect(below.width > 0 && choices.allSatisfy { h.editor.shapeContext.frame(of: under)?.contains($0.rect) == true })
        for choice in choices { h.click(at: CGPoint(x: choice.rect.midX, y: choice.rect.midY)) }
        expectEqual(chosen, ["formula", "text"])
        expectEqual(h.editor.selection, file)
        expectEqual(AskingCards().raised(in: h.editor).map(\.id), [file])
        h.editor.promptBoard?.say(nil as CardNotice?, of: file)
        expectEqual(AskingCards().raised(in: h.editor).map(\.id), [])
        h.click(at: CGPoint(x: choices[0].rect.midX, y: choices[0].rect.midY))
        expectEqual(h.editor.selection, under)
    },
    test("A card's new lines are green until it's clicked") {
        let (h, _, _, files) = try linkedUp()
        let file = files["a.md"]!
        h.editor.promptBoard?.say(newLines: [0], of: file)
        let frame = try require(h.editor.shapeContext.frame(of: file))
        h.click(at: CGPoint(x: frame.midX, y: frame.maxY - 2))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        expectEqual(h.editor.promptBoard?.newLines(of: file), [])
    },
    test("What's asked of a file is on its card, pressed with the pointer and the keys") {
        let (h, _, _, files) = try linkedUp()
        // The last, which nothing's pill is over.
        let file = files["d.md"]!
        var chosen: [String] = []
        let tall = try require(h.editor.shapeContext.frame(of: file)).height
        h.editor.promptBoard?.say(CardNotice("Also changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: file) { chosen.append($0) }
        expectEqual(try require(h.editor.shapeContext.frame(of: file)).height, tall, "no taller for asking")
        let parts = h.editor.shapeParts(of: file).filter { $0.title.hasPrefix("Keep") }
        expectEqual(parts.map(\.title), ["Keep Mine", "Keep Theirs"])
        parts[1].press(h.editor)
        h.click(at: CGPoint(x: parts[0].rect.midX, y: parts[0].rect.midY))
        expectEqual(chosen, ["theirs", "mine"])
    },
    test("What a card asks is in front of its own outline and handles: none runs through it, and a press there is on the question") {
        let h = try promptHarness(), skill = h.skill(saying: "Say why.\nKeep it short.\n"), file = skill.main
        var chosen: [String] = []
        h.editor.promptBoard?.say(CardNotice("Also changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: file) { chosen.append($0) }
        let parts = h.editor.shapeParts(of: file).filter { $0.title.hasPrefix("Keep") }, frame = try require(h.editor.shapeContext.frame(of: file))
        let buttons = parts.map(\.rect).reduce(CGRect.null) { $0.union($1) }
        // The question hangs from over the card's foot: from there to its buttons' end.
        let region = CGRect(x: buttons.minX, y: frame.maxY - 3, width: buttons.width, height: buttons.maxY - frame.maxY + 3)
        @MainActor func drawn() -> [NSColor] {
            let rep = renderBitmap(h.editor, size: CGSize(width: 1400, height: 1000), scale: 1), view = h.editor.camera.toView(region)
            return (Int(view.minX)..<Int(view.maxX)).flatMap { x in (Int(view.minY)..<Int(view.maxY)).compactMap { rep.colorAt(x: x, y: $0) } }
        }
        h.editor.selectedShapeIDs = []
        let bare = drawn()
        expect(!bare.isEmpty)
        h.editor.hovered = file
        do { let now = drawn(); expectEqual(now.indices.filter { now[$0] != bare[$0] }.count, 0, "hovered") }
        h.editor.hovered = nil
        h.editor.selection = file
        do { let now = drawn(); expectEqual(now.indices.filter { now[$0] != bare[$0] }.count, 0, "selected") }
        for part in parts {
            for y in [part.rect.minY + 1, part.rect.midY, part.rect.maxY - 1] { h.click(at: h.view(CGPoint(x: part.rect.midX, y: y))) }
        }
        expectEqual(chosen, ["mine", "mine", "mine", "theirs", "theirs", "theirs"])
        expectEqual(try require(h.editor.shapeContext.frame(of: file)), frame, "nothing was resized")
        h.editor.beginEditing(file)
        expectEqual(h.editor.editingShapeID, file)
        do { let now = drawn(); expectEqual(now.indices.filter { now[$0] != bare[$0] }.count, 0, "typed in") }
        h.editor.endEditing()
        h.editor.promptBoard?.say(nil as CardNotice?, of: file)
        // Zoomed out, a corner's handle is pressed from over the question: not while it's there.
        h.zoom(to: 0.5)
        h.editor.selection = file
        let beside = CGPoint(x: frame.minX + 20, y: frame.maxY)
        expect(h.editor.handle(atViewPoint: h.view(beside)) != nil, "the corner's, with no question")
        h.editor.promptBoard?.say(CardNotice("Also changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: file) { chosen.append($0) }
        expect(h.editor.handle(atViewPoint: h.view(beside)) == nil, "the question's")
    },
])
