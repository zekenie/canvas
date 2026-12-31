import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Find
import Foundation
import Mentions
import Prompts
import TestKit
import Titles
import Types

@MainActor let cardWordTests = Suite("What a card says", [
    test("a note is its words, a mention by its card's name, with a line under them for each value") {
        let h = try promptHarness(), other = h.memo("x", "Zoom", at: CGPoint(x: 600, y: 0))
        let memo = h.memo(MentionText([.text("Like "), .mention(other, label: "old")]), "Style", at: .zero)
        expectEqual(try h.editor.cardWords(of: memo).get(), CardWords(title: "Style", text: "Like @Zoom"))
        h.editor.transact { $0.update(memo) { $0[FieldValuesProperty.self] = FieldValues(["liked": true, "files": ["a.md", "b.md"]]) } }
        let words = try h.editor.cardWords(of: memo).get().text.components(separatedBy: "\n")
        expectEqual(Array(words.prefix(2)), ["Like @Zoom", ""])
        expectEqual(Set(words.dropFirst(2)), ["liked: yes", "files: a.md, b.md"])
    },
    test("a file is its text with its pulls written out, a script its text, a picture no words") {
        let h = try promptHarness(), it = h.skill(saying: "Top\n\(PullMarker.text("a"))\n")
        h.editor.transact { $0.keep(["a": [PulledLine("one"), PulledLine("two")]], of: it.main) }
        expectEqual(try h.editor.cardWords(of: it.main).get(), CardWords(title: "SKILL.md", text: "Top\none\ntwo\n"))
        let script = h.asset("run.sh", FileAsset(bytes: Data("ls\n".utf8)), in: it.skill, at: CGPoint(x: 24, y: 300))
        let picture = h.asset("a.png", FileAsset(bytes: Data([0x89, 0x50, 0, 1])), in: it.skill, at: CGPoint(x: 24, y: 400))
        expectEqual(try h.editor.cardWords(of: script).get().text, "ls\n")
        expectEqual(h.editor.cardWords(of: picture), .failure(.notText))
        expectEqual(h.editor.cardWords(of: ShapeID()), .failure(.gone))
    },
    test("a prompt is its latest answer, and has none to give before it's run") {
        let h = try promptHarness(), prompt = h.asked("Ask", at: .zero)
        expectEqual(h.editor.cardWords(of: prompt), .failure(.noAnswer))
        h.keep("Done", for: prompt)
        expectEqual(try h.editor.cardWords(of: prompt).get().text, "Done")
    },
    test("a container is each shape in it as they're read, down and then across, each under its title; what has no words is left out") {
        let h = try promptHarness(), box = ShapeRecord(Corral(CGRect(x: 0, y: 0, width: 900, height: 900)))
        h.editor.transact { $0.insert(box) }
        let last = h.memo("three", "C", at: CGPoint(x: 20, y: 500)), second = h.memo("two", "B", at: CGPoint(x: 400, y: 20)), first = h.memo("one", nil, at: CGPoint(x: 20, y: 20))
        let prompt = h.prompt("Ask", at: CGPoint(x: 400, y: 500))
        h.editor.put([last, second, first, prompt], in: box.id)
        expectEqual(try h.editor.cardWords(of: box.id).get().text, "one\n\n## B\n\ntwo\n\n## C\n\nthree")
    },
    test("a card's words are under its title but where their first line is it: a title they only begin with is said") {
        expectEqual(CardWords(title: "A", text: "Another thing").titled, "## A\n\nAnother thing")
        expectEqual(CardWords(title: "Style", text: "# Style\nPlain").titled, "# Style\nPlain")
        expectEqual(CardWords(title: "Style", text: "Style\nPlain").titled, "Style\nPlain")
        expectEqual(CardWords(title: "Style", text: "").titled, "Style")
    },
    test("a note called by its first line has no title of its own, so nothing says it twice, a card it names and all") {
        let h = try promptHarness(), other = h.memo("x", "Zoom", at: CGPoint(x: 600, y: 0))
        let memo = h.memo(MentionText([.text("Like "), .mention(other, label: "Zoom")]), nil, at: .zero)
        expectEqual(try h.editor.cardWords(of: memo).get(), CardWords(text: "Like @Zoom"))
    },
    test("cards that name themselves, or each other, say the name and no more: a note, and a prompt whose answer does") {
        let h = try promptHarness(), a = h.memo("", "A", at: .zero), b = h.memo(MentionText([.mention(a, label: "A")]), "B", at: CGPoint(x: 300, y: 0))
        h.editor.transact { $0.update(a, as: Memo.self) { $0.props.text = MentionText([.mention(a, label: "A"), .text(" "), .mention(b, label: "B")]) } }
        expectEqual(try h.editor.cardWords(of: a).get().text, "@A @B")
        let box = ShapeRecord(Corral(CGRect(x: 0, y: 600, width: 900, height: 900))), prompt = h.asked(MentionText([.mention(box.id, label: "Box")]), at: CGPoint(x: 20, y: 620))
        h.editor.transact { $0.insert(box) }
        h.keep("@Ask says {{Ask}}", for: prompt)
        h.editor.put([prompt], in: box.id)
        expect(try h.editor.cardWords(of: box.id).get().text.contains("@Ask says"))
    },
    test("a skill is its files as its folder has them, SKILL.md first though it's the lowest") {
        let h = try promptHarness(), skill = h.skill("commit", at: CGRect(x: 0, y: 0, width: 520, height: 900))
        h.file("a.md", "one", in: skill, at: CGPoint(x: 24, y: 40))
        h.file("SKILL.md", "main", in: skill, at: CGPoint(x: 24, y: 400))
        expectEqual(try h.editor.cardWords(of: skill).get().text, "## SKILL.md\n\nmain\n\n## a.md\n\none")
    },
    test("a frame of thousands of cards is read in well under a second") {
        let h = try promptHarness(), box = ShapeRecord(Corral(CGRect(x: 0, y: 0, width: 90_000, height: 9_000)))
        let memos = (0..<4_000).map { ShapeRecord(Memo(frame: CGRect(x: Double($0 % 80) * 240, y: Double($0 / 80) * 160, width: 220, height: 120), text: MentionText(plain: "Card \($0)"))) }
        h.editor.transact { transaction in
            transaction.insert(box)
            for memo in memos {
                transaction.insert(memo)
                transaction.setContainer(memo.id, to: box.id)
            }
        }
        var words = ""
        let spent = try threadCPUTime { words = try h.editor.cardWords(of: box.id).get().text }
        expectEqual(words.components(separatedBy: "\n\n").count, 4_000)
        expect(spent < .milliseconds(500), "\(spent)")
    },
    test("any other card is the texts it shows, its name apart") {
        let boxes = Contributor(id: "box-words") { registrar in
            registrar.findableTexts("words", of: Box.self, texts: { _, _ in [FindableText(field: "a", text: "one"), FindableText(field: "b", text: "two")] },
                                    rects: { _, _, ranges, _ in ranges.map { _ in [] } })
        }
        let h = try EditorHarness(plugins: promptPlugins() + [boxes]), box = ShapeRecord(Box(CGRect(x: 0, y: 0, width: 80, height: 40)))
        h.editor.transact { $0.insert(box) }
        expectEqual(try h.editor.cardWords(of: box.id).get(), CardWords(text: "one\ntwo"))
    },
])
