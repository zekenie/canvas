import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Mentions
import Prompts
import Selection
import TestKit
import Titles
import Topology

// A card that stands for another, as a reference pill does (`Pointing`, the fixture), put in a prompt: it says what its original says, or why
// nothing is sent. And every other card with nothing to say.

/// A stand-in: for the shape it names (not one titled "secret"), or for what's provided to it under its query.
struct Pointing: BoxShapeProps {
    static let kind: ShapeKind = "pointing"
    static let properties = Properties<Pointing>(title: "Pointing") {
        Property("frame", \.frame).required()
        Property("target", \.target)
        Property("query", \.query)
    }
    var frame = CGRect.zero
    var target: String?
    var query: String?
}

private struct PointerDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Pointing>, in context: RenderContext) {}
    func indicatorPath(of shape: ShapeRecord<Pointing>, in context: ShapeContext) -> CGPath { CGPath(rect: shape.frame, transform: nil) }
}

struct PointersPlugin: CanvasPlugin {
    let id: PluginID = "pointing"
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PointerDefinition()) { tag in
            tag.standsIn(admitting: { _ in { $0[TitleProperty.self] != "secret" } }, calls: { shape, _ in shape.props.query }) { shape, _ in
                if let target = shape.props.target.flatMap(UUID.init(uuidString:)) { return .shapes([ShapeID(target)]) }
                return shape.props.query.map { .provided(ForwardingKey($0)) }
            }
        }
    }
}

extension EditorHarness {
    func tag(_ target: ShapeID? = nil, query: String? = nil, at y: CGFloat = 600) -> ShapeID {
        let record = ShapeRecord(Pointing(frame: CGRect(x: 40 + CGFloat(editor.document.shapes.count) * 120, y: y, width: 100, height: 30),
                                     target: target?.rawValue.uuidString, query: query))
        editor.transact { $0.insert(record) }
        return record.id
    }

    fileprivate func sent(_ prompt: ShapeID) throws -> PromptRequest { try require(editor.promptParts?.prompt?.request(of: prompt, at: nil)) }
    fileprivate func message(_ prompt: ShapeID) throws -> String? { try sent(prompt).runs.first?.message }
    fileprivate func row(_ prompt: ShapeID) -> String? { editor.shapeParts(of: prompt).map(\.title).first { $0.hasPrefix("a:") } }

    /// A prompt with one card in its row.
    fileprivate func asking(_ card: ShapeID, at y: CGFloat = 0) -> ShapeID {
        let prompt = prompt("{{a}}", at: CGPoint(x: 0, y: y))
        editor.transact("Fill") { _ = $0.put(card, called: "old name", in: prompt, at: "a") }
        return prompt
    }
}

@MainActor let promptPillTests = Suite("A reference in a prompt", [
    test("it says what its original says, in a row and as an @, is called as it is, and follows it, on this board or another") {
        let h = try promptHarness(), pocket = ShapeRecord(Pocket(CGRect(x: 900, y: 0, width: 200, height: 200)))
        h.editor.transact { $0.insert(pocket) }
        expect(h.enter(pocket.id))
        let memo = h.memo("one\ntwo", "Voice", at: .zero)
        h.editor.showBoard(.root)
        let tag = h.tag(memo), prompt = h.asking(tag)
        expectEqual(try h.sent(prompt).obstacles, [])
        expectEqual(try h.message(prompt), "one\ntwo")
        expectEqual(h.row(prompt), "a: one two, from Voice, note")
        let asked = h.prompt(MentionText([.text("For "), .mention(PartAddress(tag), label: "x")]), at: CGPoint(x: 500, y: 0))
        expectEqual(try h.message(asked), "For\n\n## Voice\n\none\ntwo")
        h.editor.transact(on: BoardID(owner: pocket.id), "Type") { $0.update(memo, as: Memo.self) { $0.props.text = "three"; $0[TitleProperty.self] = "Tone" } }
        expectEqual(try h.message(prompt), "three")
        expectEqual(h.row(prompt), "a: three, from Tone, note")
    },
    test("a frame's is each card in it, a skill's its files; a reference back into the frame that holds it says nothing again") {
        let h = try promptHarness(), corral = ShapeRecord(Corral(CGRect(x: 900, y: 0, width: 600, height: 400)))
        h.editor.transact { $0.insert(corral) }
        let memo = h.memo("inside", at: CGPoint(x: 920, y: 20)), loop = h.tag(corral.id, at: 200)
        h.editor.put([memo, loop], in: corral.id)
        let tag = h.tag(corral.id), prompt = h.asking(tag)
        expectEqual(try h.message(prompt), "inside")
        let it = h.skill(saying: "Say why.\n")
        expectEqual(try h.message(h.asking(h.tag(it.skill), at: 200)), try h.message(h.asking(it.skill, at: 300)))
    },
    test("one whose original is gone, that names nothing or what it may not stand for, refuses, and the run doesn't go") {
        let h = try promptHarness(), memo = h.memo("x", "Voice", at: CGPoint(x: 500, y: 0)), secret = h.memo("y", "secret", at: CGPoint(x: 800, y: 0))
        let gone = h.tag(memo), empty = h.tag(), hidden = h.tag(secret)
        let prompts = [gone, empty, hidden].enumerated().map { h.asking($1, at: CGFloat($0) * 150) }
        h.editor.transact("Delete") { $0.delete([memo]) }
        expectEqual(try prompts.map { try h.sent($0).obstacles }, [
            [.gone(blank: "a", label: "old name")], [.notText(blank: "a", label: "old name")], [.notText(blank: "a", label: "old name")]])
        expectEqual(h.row(prompts[0]), "a: old name · gone")
        h.editor.promptParts?.runs?.run(prompts)
        expectEqual(prompts.flatMap { h.editor.promptBoard?.runs(of: $0)?.runs ?? [] }, [])
        h.editor.undo()
        expectEqual(try h.message(prompts[0]), "x")
        h.editor.transact { $0.update(secret) { $0[TitleProperty.self] = "open" } }
        expectEqual(try h.message(prompts[2]), "y", "made public, it's sent")
    },
    test("one that looks its shapes up waits for them, and says them once they're found, with no commit to tell of it") {
        let h = try promptHarness(), one = h.memo("first", "A", at: CGPoint(x: 500, y: 0)), two = h.memo("second", "B", at: CGPoint(x: 800, y: 0))
        let tag = h.tag(query: "notes"), prompt = h.asking(tag)
        expectEqual(try h.sent(prompt).obstacles, [.notText(blank: "a", label: "old name")])
        expectEqual(h.row(prompt), "a: notes · no words")
        h.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [one, two], revision: 1)])
        expectEqual(h.row(prompt), "a: notes")
        expectEqual(try h.message(prompt), "## A\n\nfirst\n\n## B\n\nsecond")
    },
    test("a card with nothing to say keeps a run from going: an empty note, a frame of nothing, an arrow") {
        let h = try promptHarness(), corral = ShapeRecord(Corral(CGRect(x: 900, y: 0, width: 300, height: 200)))
        var link = ShapeRecord(Link())
        link.props.from = nil
        h.editor.transact { $0.insert(corral); $0.insert(link) }
        let empty = h.memo("  \n", at: CGPoint(x: 500, y: 0))
        for card in [empty, corral.id, link.id, h.tag(empty)] {
            expectEqual(try h.sent(h.asking(card, at: CGFloat(h.editor.document.shapes.count) * 150)).obstacles, [.notText(blank: "a", label: "old name")])
        }
        let asked = h.prompt(MentionText([.text("See "), .mention(PartAddress(empty), label: "it")]), at: CGPoint(x: 1400, y: 0))
        expectEqual(try h.sent(asked).obstacles, [.notText(blank: nil, label: "it")])
    },
    test("an empty note is still dragged into a row, to be typed in; a reference that stands for nothing isn't") {
        let h = try promptHarness(), prompt = h.prompt("Write {{a}}", at: .zero)
        let empty = h.memo("", at: CGPoint(x: 600, y: 300)), tag = h.tag(at: 500)
        for (card, goes) in [(empty, true), (tag, false)] {
            let row = try require(h.editor.shapeParts(of: prompt).first { $0.title.hasPrefix("a") }), from = try require(h.editor.document[card]?.box)
            h.press(at: CGPoint(x: from.midX, y: from.midY))
            h.drag(to: CGPoint(x: row.rect.midX, y: row.rect.midY))
            h.release()
            expectEqual(h.editor.document[prompt]?.typed(as: PromptCard.self)?.props.values(of: "a").contains { $0.card == card }, goes)
        }
    },
    test("a page that pulls a frame holding one says the original's words, and keeps up with them") {
        let h = try pullHarness(), corral = ShapeRecord(Corral(CGRect(x: 600, y: 0, width: 300, height: 200)))
        h.editor.transact { $0.insert(corral) }
        let original = h.memo("first", at: CGPoint(x: 600, y: 400)), tag = h.tag(original, at: 60)
        h.editor.put([tag], in: corral.id)
        let it = h.skill("examples", at: CGRect(x: 0, y: 0, width: 520, height: 500))
        let page = h.file("examples.md", "<!--pull:a1-->\n", in: it, at: CGPoint(x: 24, y: 40))
        let formula = FormulaText(#"{"Box"}"#, names: ["Box": corral.id])
        h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(formula)]) } }
        h.wait(1000)
        let said = { h.editor.promptBoard?.answer(to: "a1", on: page)?.lines.map(\.text) ?? [] }
        // A frame named alone is a list item for each of its cards.
        expect(spinRunLoop(until: { said() == ["- first"] }, timeout: 5), "\(said())")
        h.editor.transact { $0.update(original, as: Memo.self) { $0.props.text = "second" } }
        h.wait(1000)
        expect(spinRunLoop(until: { said() == ["- second"] }, timeout: 5), "\(said())")
    },
    test("the count of tokens and what’s sent are the original's, and are made again when a looked-up answer lands") {
        let h = try promptHarness(), long = String(repeating: "word ", count: 200)
        let memo = h.memo(MentionText([.text(long)]), "Voice", at: CGPoint(x: 600, y: 0)), tag = h.tag(query: "notes")
        let direct = h.asking(memo, at: 0), prompt = h.asking(tag, at: 300)
        let count = { (of: ShapeID) in h.editor.shapeParts(of: of).map(\.title).first { $0.hasPrefix("about") } }
        let empty = count(prompt)
        expect(empty != count(direct), "nothing found yet")
        h.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [memo], revision: 1)])
        expectEqual(count(prompt), count(direct))
        for card in [direct, prompt] { h.editor.promptBoard?.look(at: card) { $0.isTurned = true } }
        let sent = { (of: ShapeID) in h.editor.accessibleDescription(of: of)?.value }
        expect(sent(prompt)?.contains("What’s sent") == true, sent(prompt) ?? "")
        expectEqual(sent(prompt), sent(direct))
    },
    test("an answer is from before a change of a reference's original, and of what a looked-up one finds") {
        let desk = try Desk(), memo = desk.h.memo("A", at: CGPoint(x: 600, y: 0)), other = desk.h.memo("B", at: CGPoint(x: 600, y: 200))
        let tag = desk.h.tag(memo), looking = desk.h.tag(query: "notes", at: 700)
        desk.editor.topology?.provide([looking: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [memo], revision: 1)])
        for (card, change) in [(tag, { desk.editor.transact { $0.update(memo, as: Memo.self) { $0.props.text = "C" } } }),
                               (looking, { _ = desk.editor.topology?.provide([looking: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [other], revision: 2)]) })] {
            let prompt = desk.h.prompt("Say {{it}}", at: CGPoint(x: 0, y: CGFloat(desk.editor.document.shapes.count) * 200))
            desk.editor.transact("Fill") { _ = $0.put(card, called: "it", in: prompt, at: "it") }
            desk.answer(prompt, "one")
            expectEqual(desk.says(prompt).last, "finished 0.0 s")
            desk.h.wait(1000)
            change()
            expectEqual(Array(desk.says(prompt).suffix(2)), ["from before your change", "changed Untitled memo, 1 added, 1 removed"], "\(card == tag ? "named" : "looked up")")
        }
    },
    test("a page that pulls through a looked-up reference follows its answers as they land, shown or not") {
        // Named as the reference itself, and in a frame that's named: a frame's words are its cards'.
        for isFramed in [false, true] {
            let h = try pullHarness(), corral = ShapeRecord(Corral(CGRect(x: 600, y: 0, width: 300, height: 200)))
            h.editor.transact { $0.insert(corral) }
            let one = h.memo("first", at: CGPoint(x: 600, y: 400)), two = h.memo("second", at: CGPoint(x: 900, y: 400)), tag = h.tag(query: "notes", at: 60)
            if isFramed { h.editor.put([tag], in: corral.id) }
            let pocket = h.add(Pocket(CGRect(x: 0, y: 700, width: 100, height: 80)))
            let named = isFramed ? corral.id : tag
            var pages: [ShapeID] = []
            for isShown in [true, false] {
                if !isShown { expect(h.enter(pocket)) }
                let it = h.skill("examples", at: CGRect(x: 0, y: 0, width: 520, height: 500))
                let page = h.file("examples.md", "<!--pull:a1-->\n", in: it, at: CGPoint(x: 24, y: 40))
                h.editor.transact { $0.update(page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"it"}"#, names: ["it": named]))]) } }
                pages.append(page)
                h.editor.showBoard(.root)
            }
            let said = { pages.map { h.editor.promptBoard?.answer(to: "a1", on: $0)?.lines.map(\.text) ?? [] } }
            let kept = { pages.map { h.editor.file[PulledLinesProperty.self]["a1", on: $0]?.map(\.text) ?? [] } }
            @MainActor func becomes(_ words: [String], _ what: String) {
                // A frame named alone is a list item for each of its cards.
                let lines = isFramed ? words.map { "- \($0)" } : words
                spinRunLoop(until: { h.scheduler.advance(by: .milliseconds(200)); return said() == [lines, lines] && kept() == [lines, lines] }, timeout: 5)
                expectEqual(said(), [lines, lines], "\(what), said, framed \(isFramed)")
                expectEqual(kept(), [lines, lines], "\(what), kept, framed \(isFramed)")
            }
            @MainActor func answer(_ shapes: [ShapeID], _ revision: Int) {
                h.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("notes"), shapes: shapes, revision: revision)])
            }
            // Pending: nothing to say and nothing kept.
            for _ in 0..<5 { h.scheduler.advance(by: .milliseconds(200)); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
            expectEqual(said(), [[], []], "pending")
            answer([one], 1)
            becomes(["first"], "arrived")
            answer([two], 2)
            becomes(["second"], "changed")
            // Asked anew, the lines it has stand till the answer is in: a query that finds nothing is an answer.
            h.editor.transact { $0.update(tag, as: Pointing.self) { $0.props.query = "others" } }
            for _ in 0..<10 { h.scheduler.advance(by: .milliseconds(200)); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
            let stands = isFramed ? "- second" : "second"
            expectEqual(kept(), [[stands], [stands]], "asked anew, framed \(isFramed)")
            expectEqual(said(), [[stands], [stands]], "asked anew, framed \(isFramed)")
            h.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("others"), shapes: [], revision: 3)])
            becomes([], "found nothing")
        }
    },
    test("its folder gets the words, and keeps the ones it had while a board just opened still looks") {
        let board = try SavedBoard(pulls: true), h = board.h
        let memo = h.memo("first", at: CGPoint(x: 1200, y: 0)), tag = h.tag(query: "notes", at: 900)
        h.editor.transact {
            $0.update(board.examples, as: SkillFile.self) { $0.props.text = "<!--pull:a1-->\n" }
            $0.update(board.examples) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"it"}"#, names: ["it": tag]))]) }
        }
        board.save()
        let folder = board.mac.skill()
        @MainActor func comes(_ board: SavedBoard, _ text: String, _ what: String) {
            spinRunLoop(until: { board.pause(); return read("examples.md", in: folder) == text }, timeout: 5)
            expectEqual(read("examples.md", in: folder), text, what)
        }
        board.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [memo], revision: 1)])
        comes(board, "first\n", "arrived")
        // Opened again (the first window closed, which alone writes the folder till then), the answer is still to come.
        board.editor.fileLocationDidChange(to: nil)
        board.rest()
        let again = try SavedBoard(board.mac, at: .some(board.mac.project.appending(path: "a.canvasboard")), file: board.editor.file, pulls: true)
        for _ in 0..<5 { again.pause(); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
        expectEqual(read("examples.md", in: folder), "first\n", "still looking")
        expectEqual(again.editor.file[PulledLinesProperty.self]["a1", on: board.examples]?.map(\.text), ["first"])
        again.editor.transact { $0.update(memo, as: Memo.self) { $0.props.text = "second" } }
        again.editor.topology?.provide([tag: ProvidedForwarding(key: ForwardingKey("notes"), shapes: [memo], revision: 1)])
        comes(again, "second\n", "found again")
    },
])
