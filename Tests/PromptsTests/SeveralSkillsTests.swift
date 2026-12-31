import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import Foundation
import Geometry
import LanguageModels
import Mentions
import Prompts
import Selection
import TestKit
import TextEditing
import Titles

/// A prompt and two skills of its board: `commit-message`, over `changelog`, each with a description.
@MainActor struct Two {
    let desk: Desk, prompt: ShapeID, commit: ShapeID, changelog: ShapeID
    var editor: CanvasEditor { desk.editor }

    init(joined: Bool = true, pasteboard: NSPasteboard? = nil) throws {
        desk = try Desk(pasteboard: pasteboard)
        commit = Self.skill(desk, "commit-message", "Write commit messages.", "Say why.", at: 0)
        changelog = Self.skill(desk, "changelog", "Write the changelog.", "One line a change.", at: 600)
        prompt = desk.h.prompt("Write it", at: CGPoint(x: 600, y: 100))
        if joined { desk.join(prompt, to: changelog); desk.join(prompt, to: commit) }
        editor.undoHistory.seal()
    }

    static func skill(_ desk: Desk, _ name: String, _ description: String, _ body: String, at y: CGFloat) -> ShapeID {
        let skill = desk.h.skill(name, at: CGRect(x: 0, y: y, width: 520, height: 400))
        desk.h.file("SKILL.md", "---\nname: \(name)\ndescription: \(description)\n---\n\(body)\n", in: skill, at: CGPoint(x: 24, y: y + 40))
        return skill
    }

    /// Where the card takes the arrow from a skill, under its top (`CompositionTests` draws the arrows).
    func arrival(_ skill: ShapeID) throws -> CGFloat {
        let card = try require(editor.shapeContext.frame(of: prompt))
        return try require(editor.shapeContext.geometry(of: prompt)?.entriesFrom?[skill]?.first).point.y - card.minY
    }

    /// What its turn says of each skill and file, then the answer.
    func rows() -> [String] { desk.says(prompt).filter { !$0.hasPrefix("finished") } }

    func ask() throws -> ModelRequest { desk.run(prompt, [.text("Done"), .end(.endTurn)]); return try require(desk.model.lastRequest) }
}

@MainActor let severalSkillsTests = Suite("Several skills", [
    test("each is joined beside the last, and the card takes their arrows one under another in the order the skills stand") {
        let two = try Two()
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.commit, two.changelog])
        two.desk.h.wait(60)
        expectEqual(try two.arrival(two.commit).rounded(), 28)
        expectEqual(try two.arrival(two.changelog).rounded(), 50)
        // Moved past each other, they change places.
        two.editor.transact { $0.update(two.commit, as: Skill.self) { $0.props.frame.origin.y = 1200 } }
        two.desk.h.wait(60)
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.changelog, two.commit])
        expectEqual(try two.arrival(two.changelog).rounded(), 28)
        expectEqual(try two.arrival(two.commit).rounded(), 50)
        // Taking one off leaves the other at the top.
        two.editor.transact { $0.delete(Set(two.editor.joinedSkills(of: two.prompt).filter { $0.skill == two.changelog }.flatMap(\.arrows))) }
        two.desk.h.wait(60)
        expectEqual(try two.arrival(two.commit).rounded(), 28)
    },
    test("with two the model is offered each one's name and description, with how to load one, and its SKILL.md is a file under its name") {
        let two = try Two(), asked = try two.ask()
        let system = try require(asked.system)
        expect(system.contains("- commit-message: Write commit messages.\n- changelog: Write the changelog."), system)
        expect(system.contains("read its <name>/SKILL.md first"), system)
        expect(!system.contains("Say why."), system)
        expectEqual(asked.files?.files.map(\.path), ["commit-message/SKILL.md", "changelog/SKILL.md"])
        expectEqual(two.rows().filter { $0.hasPrefix("offered") }.count, 2, "\(two.rows())")
        expectEqual(two.rows().filter { $0.hasPrefix("loaded") }, [], "none was chosen")
    },
    test("where Claude picks every turn says how each skill stands, a skill named first in the words as loaded again") {
        let two = try Two()
        two.desk.run(two.prompt, [.read("changelog/SKILL.md"), .text("Done"), .end(.endTurn)])
        for words in ["/changelog Again", "And again"] {
            two.desk.write(words, on: two.prompt)
            two.desk.run(two.prompt, [.text(words), .end(.endTurn)])
            let rows = two.rows()
            expect(rows.contains { $0.hasPrefix("loaded changelog ") } && rows.contains { $0.hasPrefix("offered commit-message ") }, "\(words): \(rows)")
        }
    },
    test("what it reads is loaded, the rest offered, and what it reads stays loaded in the turns after") {
        let two = try Two()
        two.desk.run(two.prompt, [.read("changelog/SKILL.md"), .text("Done"), .end(.endTurn)])
        let rows = two.rows()
        expect(rows.contains { $0.hasPrefix("offered commit-message ") } && rows.contains { $0.hasPrefix("loaded changelog ") }, "\(rows)")
        expectEqual(two.rows().first?.hasPrefix("offered commit-message"), true, "in the order they stand: \(rows)")
        two.editor.selection = two.prompt
        two.desk.h.wait(60)
        expect(two.desk.board.isRead(try require(SkillContents(of: two.changelog, on: two.editor.document)?.main?.id)), "its page is lit")
        two.desk.write("Shorter", on: two.prompt)
        let asked = try two.ask()
        expect(asked.messages.first?.reads.contains { $0.path == "changelog/SKILL.md" } == true, "\(asked.messages)")
        expect(two.rows().contains { $0.hasPrefix("offered commit-message ") }, "\(two.rows())")
    },
    test("with one it's loaded every time, and Claude picks turned on offers it; turned off with two, both are loaded whole") {
        let h = try Two(joined: false)
        h.desk.join(h.prompt, to: h.commit)
        var asked = try h.ask()
        expectEqual(asked.system, "Say why.\n")
        expectEqual(asked.files?.files.map(\.path) ?? [], [])
        h.editor.transact { $0.update(h.prompt, as: PromptCard.self) { $0.props.picks = true } }
        h.desk.write("Again", on: h.prompt)
        asked = try h.ask()
        expect(asked.system?.contains("- commit-message: Write commit messages.") == true && asked.system?.contains("its SKILL.md first") == true, "\(asked.system ?? "")")
        let two = try Two()
        two.editor.transact { $0.update(two.prompt, as: PromptCard.self) { $0.props.picks = false } }
        asked = try two.ask()
        let system = try require(asked.system)
        expect(system.contains("Base directory for this skill: commit-message\n\nSay why.") && system.contains("Base directory for this skill: changelog\n\nOne line a change."), system)
        expectEqual(two.rows().filter { $0.hasPrefix("loaded") }.count, 2, "\(two.rows())")
        expectEqual(two.rows().filter { $0.hasPrefix("offered") }, [])
    },
    test("`/name` first in a turn puts that one before its words for that turn, and only the first counts") {
        let two = try Two()
        two.desk.write("/changelog /commit-message Now the entry", on: two.prompt)
        let asked = try two.ask()
        let message = try require(asked.messages.last?.text)
        expect(message.hasPrefix("<skill name=\"changelog\">") && message.hasSuffix("/changelog /commit-message Now the entry"), message)
        expect(!message.contains("Say why."), message)
        expect(two.rows().contains { $0.hasPrefix("loaded changelog ") } && two.rows().contains { $0.hasPrefix("offered commit-message ") }, "\(two.rows())")
        expectEqual(two.desk.turns(two.prompt), ["/changelog /commit-message Now the entry"])
    },
    test("of two of one name only one is offered, the upper one, and the other says it's hidden") {
        let two = try Two()
        two.editor.transact { $0.update(two.changelog) { $0[TitleProperty.self] = "commit-message" } }
        let asked = try two.ask()
        expectEqual(asked.system?.components(separatedBy: "- commit-message:").count, 2)
        expect(asked.system?.contains("Write the changelog.") == false, "\(asked.system ?? "")")
        expect(two.rows().contains("hidden commit-message same name"), "\(two.rows())")
    },
    test("with none, its words go alone") {
        let two = try Two(joined: false), asked = try two.ask()
        expectEqual(asked.system, nil)
        expectEqual(asked.messages.map(\.text), ["Write it"])
        expectEqual(two.desk.buttons(two.prompt).contains { $0.hasPrefix("skill: no skill") }, true, "\(two.desk.buttons(two.prompt))")
    },
    test("the card names them all, the settings' line the first and how many more, and VoiceOver hears each") {
        let two = try Two()
        expect(two.desk.buttons(two.prompt).contains("skills: commit-message and changelog"), "\(two.desk.buttons(two.prompt))")
        _ = try two.ask()
        expect(two.desk.buttons(two.prompt).contains("skills: commit-message and changelog"), "\(two.desk.buttons(two.prompt))")
        expect(two.editor.accessibleDescription(of: two.prompt)?.label.contains("commit-message and changelog") == true, "\(String(describing: two.editor.accessibleDescription(of: two.prompt)))")
    },
    test("Try It with a prompt and skills selected joins them to it, and another prompt beside it has them all") {
        let two = try Two(joined: false)
        two.editor.selectedShapeIDs = [two.prompt, two.commit, two.changelog]
        two.editor.perform(.trySkill)
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.commit, two.changelog])
        two.editor.undo()
        expectEqual(two.editor.skills(triedBy: two.prompt), [], "one step")
        two.editor.redo()
        two.editor.selection = two.prompt
        expect(two.editor.insert(ToolID(placing: PromptCard.kind), beside: [two.prompt]))
        let made = try require(two.editor.editingShapeID)
        two.editor.endEditing()
        expectEqual(two.editor.skills(triedBy: made), [two.commit, two.changelog])
    },
    test("`/` and some letters offers the file's skills; Return finishes the name, and the space after it joins that one") {
        let two = try Two(joined: false), typing = try Typing(two.desk.h, two.prompt)
        typing.text.setSelectedRange(NSRange(location: 0, length: typing.text.string.utf16.count))
        typing.type("/cha")
        typing.press("\r", 36)
        expect(typing.text.string.hasPrefix("/changelog"), typing.text.string)
        if !typing.text.string.hasSuffix(" ") { typing.type(" ") }
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.changelog])
        two.editor.endEditing()
    },
    test("a skill's name before the words is in the card's own letters, tinted whole and not checked, typed and at rest alike, in a reply and in a turn that's sent; no longer a skill's, it's words") {
        let two = try Two(), typing = try Typing(two.desk.h, two.prompt)
        let storage = try require(typing.text.textStorage)
        @MainActor func isMono(_ index: Int) -> Bool { (storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)?.isFixedPitch == true }
        typing.text.setSelectedRange(NSRange(location: 0, length: storage.length))
        typing.type("/changelo")
        expect(!isMono(0) && typing.text.highlights.isEmpty, "words so far")
        typing.type("g now")
        expect((0..<10).allSatisfy(isMono) && !isMono(10) && !isMono(12), "\(storage)")
        expect(typing.text.highlights.map(\.range) == [NSRange(location: 0, length: 10)] && typing.text.highlights.allSatisfy(\.isName))
        let frame = try require(typing.text.frames(of: typing.text.highlights[0]).first)
        let next = try require(typing.text.frames(of: TextHighlight(range: NSRange(location: 11, length: 1), fill: .clear, padding: 0)).first)
        expect(frame.minX >= 0 && typing.text.textContainerOrigin.x > 0 && frame.maxX < next.minX, "its rounded start isn't cut, and it's clear of the words after it")
        two.editor.endEditing()
        // At rest it's where it was typed.
        let style = try require(two.editor.registry.mentionTextPlacements(of: try require(two.editor.document[two.prompt]), in: two.editor.shapeContext).last).style
        expectEqual(style.opening?.letters, 10)
        let room = try require(style.opening).room, letters = ("/changelog" as NSString).size(withAttributes: [.font: try require(style.opening).font]).width
        expect(room > 0 && abs(frame.width - letters - room * 2) < 0.5, "as much room at both ends: \(frame.width), \(letters)")
        expect(abs(style.lineRects(of: [NSRange(location: 0, length: 10)], in: style.measuredString("/changelog now" as MentionText, width: 300), size: CGSize(width: 300, height: 18))[0][0].width
            - letters - room) < 0.5, "the words after it start where they were typed")
        two.desk.run(two.prompt, [.text("Done"), .end(.endTurn)])
        let placed = two.editor.registry.mentionTextPlacements(of: try require(two.editor.document[two.prompt]), in: two.editor.shapeContext)
        expectEqual(placed.map { $0.style.opening?.letters }, [10, nil], "the turn, and the empty reply")
        two.editor.transact { $0.delete(Set(two.editor.joinedSkills(of: two.prompt).flatMap(\.arrows))) }
        expectEqual(two.editor.registry.mentionTextPlacements(of: try require(two.editor.document[two.prompt]), in: two.editor.shapeContext).first?.style.opening, nil)
    },
    test("the skill row's list by keys alone: ticks a skill, moves to Claude picks and turns it, and Escape closes it") {
        let two = try Two(joined: false)
        two.editor.selection = two.prompt
        try require(two.editor.shapeParts(of: two.prompt).first { $0.title == "skill: none" }, "\(two.editor.shapeParts(of: two.prompt).map(\.title))").press(two.editor)
        let (field, window) = try listField(two.desk.h)
        defer { window.close() }
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.commit])
        field.doCommand(by: #selector(NSResponder.moveDown(_:)))
        field.doCommand(by: #selector(NSResponder.moveDown(_:)))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(two.editor.document[two.prompt]?.typed(as: PromptCard.self)?.props.picks, true)
        field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(two.editor.card?.id, nil)
    },
    test("the list's tick is a joined skill's alone, whichever is lit, and the names line up") {
        let two = try Two(joined: false)
        two.desk.join(two.prompt, to: two.changelog)
        try two.desk.press("skill: changelog", on: two.prompt)
        let (field, window) = try listField(two.desk.h)
        defer { window.close() }
        let view = try require(two.editor.card?.view), pane = try require(view.subviews.first { $0 is CaretListPane })
        /// How many of the pixels before each skill's name aren't their row's fill: the two under the board's name.
        @MainActor func marks() throws -> [Int] {
            let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / view.bounds.width
            @MainActor func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? { rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) }
            return [1, 2].map { row in
                let y = pane.frame.minY + CGFloat(row) * 24, fill = color(view.bounds.midX, y + 12)
                return stride(from: 13, to: 31, by: 1).reduce(0) { total, x in
                    total + stride(from: 5, to: 20, by: 1).filter { dy in
                        guard let color = color(CGFloat(x), y + CGFloat(dy)), let fill else { return false }
                        return abs(color.redComponent - fill.redComponent) + abs(color.greenComponent - fill.greenComponent) > 0.1
                    }.count
                }
            }
        }
        for lit in ["commit-message", "changelog", "neither"] {
            let marks = try marks()
            expectEqual(marks[0], 0, "commit-message isn't joined, \(lit) lit")
            expect(marks[1] > 5, "changelog is, \(lit) lit: \(marks[1])")
            field.doCommand(by: #selector(NSResponder.moveDown(_:)))
        }
    },
    test("a name that matches no skill lights nothing: Return leaves Claude picks as it is, and an arrow goes to it") {
        let two = try Two()
        try two.desk.press("skills: commit-message and changelog", on: two.prompt)
        let (field, window) = try listField(two.desk.h)
        defer { window.close() }
        field.insertText("xyz", replacementRange: NSRange(location: 0, length: 0))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let picks = { two.editor.document[two.prompt]?.typed(as: PromptCard.self)?.props.picks }
        expectEqual(picks(), nil)
        expectEqual(field.string, "xyz", "nor is it a line of the name")
        field.doCommand(by: #selector(NSResponder.moveDown(_:)))
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(picks(), false)
        field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(picks(), true, "it stays lit, to be turned back")
    },
    test("a row's list is one panel under the whole of its row, as wide as the card, its field and its rows in it, and the row is lit while it's open") {
        let two = try Two(), h = two.desk.h, card = try require(two.editor.shapeContext.frame(of: two.prompt))
        two.editor.transact { $0.update(two.prompt, as: PromptCard.self) { $0.props.text = "Write {{change}}" } }
        two.editor.selection = nil
        for row in ["change:", "skills:"] {
            let part = try require(two.editor.shapeParts(of: two.prompt).first { $0.title.hasPrefix(row) }), at = part.rect
            // Between a row's name and its value there's only the paper.
            let spot = h.view(CGPoint(x: card.minX + 110, y: at.midY))
            @MainActor func isLit() -> Bool {
                let shade = pixel(renderBitmap(two.editor, size: CGSize(width: 1400, height: 1000)), at: spot)
                return shade[2] > shade[0] + 15
            }
            expect(!isLit())
            part.press(two.editor)
            let shown = try require(two.editor.card), size = shown.size(CGSize(width: 900, height: 700))
            expectEqual(shown.anchor, CGRect(x: card.minX, y: at.minY, width: card.width, height: at.height))
            expectEqual(size.width, card.width * two.editor.camera.zoom)
            expect(isLit(), row)
            let (field, window) = try listField(h)
            let pane = try require(shown.view.subviews.first { $0 is CaretListPane })
            expect(field.superview === shown.view && pane.frame.minY > field.frame.maxY && pane.frame.width == size.width && pane.frame.maxY <= size.height, "\(pane.frame) under \(field.frame)")
            expect((field as? EditingTextView)?.caretListWindow == nil, "no window of its own")
            field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            expect(!isLit())
            window.close()
        }
        // Zoomed out it's still wide enough to read, and it's never taller than there's room. However wide its card is shown, it's as wide.
        two.editor.camera.zoom = 0.5
        try two.desk.press("skills: commit-message and changelog", on: two.prompt)
        let shown = try require(two.editor.card)
        expectEqual(shown.size(CGSize(width: 900, height: 700)).width, 260)
        for zoom in [0.8, 1, 1.25, 2] {
            two.editor.camera.zoom = zoom
            expectEqual(shown.size(CGSize(width: 900, height: 700)).width, card.width * zoom)
        }
        two.editor.camera.zoom = 0.5
        expectEqual(shown.size(CGSize(width: 200, height: 90)), CGSize(width: 200, height: 90))
    },
    test("a row something's carried over has one ring and one tint, the canvas's, zoomed out and not: a note's, and a skill's before a turn and after") {
        for zoom in [1, 0.6] {
            for (name, isAsked) in [("change", false), ("skill", false), ("skill", true)] {
                let two = try Two(joined: false), h = two.desk.h, size = CGSize(width: 1400, height: 1000)
                two.editor.transact { $0.update(two.prompt, as: PromptCard.self) { $0.props.text = "Write {{change}}" } }
                let carried = name == "skill" ? two.changelog : h.memo("Keep it", "Keep the zoom", at: CGPoint(x: 1100, y: 100))
                if isAsked {
                    two.desk.write("Write", on: two.prompt)
                    two.desk.run(two.prompt, [.text("Done"), .end(.endTurn)])
                }
                two.editor.selection = nil
                two.editor.camera.zoom = zoom
                let box = try require(two.editor.document[carried]?.box), before = renderBitmap(two.editor, size: size, scale: 2)
                h.press(at: h.view(CGPoint(x: box.minX + 1, y: box.midY)))
                let at = try require(two.editor.shapeParts(of: two.prompt).last { $0.title.hasPrefix(name) }).rect
                h.drag(to: h.view(CGPoint(x: at.maxX - 30, y: at.midY)))
                h.wait(60)
                let lit = try require(two.editor.hintedPart)
                let row = try require(two.editor.shapeContext.geometry(of: two.prompt)?.parts.first { $0.id == lit }).rect
                let during = renderBitmap(two.editor, size: size, scale: 2), left = h.view(CGPoint(x: row.minX, y: row.midY)), top = h.view(row.origin)
                @MainActor func shade(_ x: CGFloat) -> [Int] { pixel(during, at: CGPoint(x: left.x + x, y: left.y), scale: 2) }
                let of = "\(name) at \(zoom)\(isAsked ? ", asked" : "")"
                // The card's would go round the row at its very edge; the canvas's is a little inside, as wide on screen at any zoom.
                let edge = CGPoint(x: top.x + 14, y: top.y + 0.3)
                expectEqual(pixel(during, at: edge, scale: 2), pixel(before, at: edge, scale: 2), of)
                let ring = shade(2), tint = shade(5)
                expect(ring[2] > ring[0] + 100, "its ring, \(of): \(ring)")
                expect(tint[2] > tint[0] + 15 && tint[2] < tint[0] + 60, "its one tint, \(of): \(tint)")
                h.release()
            }
        }
    },
    test("a skill dragged onto the card is joined, the row says so while it's there, and the skill goes back where it was") {
        let two = try Two(joined: false), h = two.desk.h
        let before = try require(two.editor.document[two.changelog]?.box), card = try require(two.editor.shapeContext.frame(of: two.prompt))
        two.editor.selection = nil
        h.press(at: h.view(CGPoint(x: before.minX + 1, y: before.midY)))
        h.drag(to: h.view(CGPoint(x: card.midX, y: card.midY)))
        expectEqual(two.editor.hintedShapeID, two.prompt)
        expectEqual(two.editor.promptBoard.map { _ in two.desk.buttons(two.prompt).contains { $0.contains("skill") } }, true)
        h.release()
        h.wait(60)
        expectEqual(two.editor.skills(triedBy: two.prompt), [two.changelog])
        expectEqual(two.editor.document[two.changelog]?.box, before)
    },
])
