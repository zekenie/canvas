import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Formulas
import Mentions
import Prompts
import TestKit
import Titles

@MainActor let skillEditTests = Suite("Edits to a skill", [
    test("a file goes in at the next free path, held by its skill, which grows to it; one Undo takes it out") {
        let h = try promptHarness(), it = h.skill()
        h.file("notes.md", "a", in: it.skill, at: CGPoint(x: 24, y: 220))
        let before = h.editor.document
        let made = try require(h.editor.transact("Add File") { t in
            let spot = t.freeSpot(for: CGSize(width: 420, height: 100), in: it.skill)
            return t.addFile(SkillFile(frame: spot!, text: "b"), at: FilePath("Notes.md"), to: it.skill)
        })
        let page = try require(h.page(made))
        expectEqual(page.path?.text, "Notes-2.md")
        expectEqual(h.editor.document[made]?.container, it.skill)
        expect(try require(h.editor.document[it.skill]?.box).contains(try require(h.editor.shapeContext.frame(of: made))))
        h.editor.undo()
        expectEqual(h.editor.document, before)
    },
    test("a free spot is right of the file it's beside, and under what's there already") {
        let h = try promptHarness(), it = h.skill(), size = CGSize(width: 420, height: 100)
        let first = try require(h.editor.transact { $0.freeSpot(for: size, in: it.skill, beside: it.main) })
        expectEqual(first.origin, CGPoint(x: 24 + 420 + SkillSpace.across, y: 40))
        let file = h.file("a.md", "a", in: it.skill, at: first.origin), taken = try require(h.editor.shapeContext.frame(of: file))
        expectEqual(h.editor.transact { $0.freeSpot(for: size, in: it.skill, beside: it.main) }?.origin, CGPoint(x: first.minX, y: taken.maxY + SkillSpace.gap))
        let bare = h.skill("bare", at: CGRect(x: 2000, y: 0, width: 520, height: 400))
        expectEqual(h.editor.transact { $0.freeSpot(for: size, in: bare) }?.origin, CGPoint(x: 2000 + SkillSpace.inset, y: SkillSpace.top))
    },
    test("a free spot is under the notes the skill holds too") {
        let h = try promptHarness(), it = h.skill(), size = CGSize(width: 420, height: 100)
        let note = h.memo("kept here", at: CGPoint(x: 24 + 420 + SkillSpace.across, y: 40))
        h.editor.put([note], in: it.skill)
        let taken = try require(h.editor.shapeContext.frame(of: note))
        expectEqual(h.editor.transact { $0.freeSpot(for: size, in: it.skill, beside: it.main) }?.minY, taken.maxY + SkillSpace.gap)
    },
    test("a locked skill takes nothing: the file isn't left on the board, and the skill is what refused") {
        let h = try promptHarness(), it = h.skill()
        h.editor.transact { $0.update(it.skill) { $0[Frozen.self] = true } }
        let count = h.editor.document.shapes.count
        let refused = h.editor.transact { t -> Set<ShapeID> in
            expectEqual(t.addFile(SkillFile(frame: CGRect(x: 30, y: 200, width: 420, height: 60)), at: FilePath("a.md"), to: it.skill), nil)
            return t.refusedShapes
        }
        expectEqual(refused, [it.skill])
        expectEqual(h.editor.document.shapes.count, count)
    },
    test("a note becomes a file and is the same shape; a file taken out is a new note of its words, its pulls written out") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("One\ntwo", "Zoom notes", at: CGPoint(x: 1200, y: 40))
        expect(h.editor.transact { $0.turnIntoFile(memo, saying: "One\ntwo", at: FilePath(pageFor: "Zoom notes"), in: it.skill) })
        let page = try require(h.page(memo))
        expectEqual(page.path?.text, "zoom-notes.md")
        expectEqual(page.props.text, "One\ntwo")
        expectEqual(h.editor.document[memo]?.container, it.skill)
        h.editor.transact {
            $0.update(memo, as: SkillFile.self) { $0.props.text = "Said:\n\(PullMarker.text("a"))" }
            $0.keep(["a": [PulledLine("yes")]], of: memo)
        }
        let registry = h.editor.registry
        let note = try require(h.editor.transact { $0.turnIntoNote(memo, in: CGRect(x: 1200, y: 40, width: 220, height: 120), by: registry) })
        expect(note != memo)
        expectEqual(h.editor.document[memo], nil)
        expectEqual(h.editor.document[note]?.typed(as: Memo.self)?.props.text.plainText(), "Said:\nyes")
        expectEqual(h.editor.document[note]?.container, nil)
    },
    test("SKILL.md keeps its name and its place: no edit renames it, takes it out or makes it a note") {
        let h = try promptHarness(), it = h.skill(), before = h.editor.document, registry = h.editor.registry
        h.editor.transact {
            expectEqual($0.renameFile(it.main, to: FilePath("a.md")!), nil)
            expect(!$0.removeFile(it.main))
            expectEqual($0.turnIntoNote(it.main, in: .zero, by: registry), nil)
        }
        expectEqual(h.editor.document, before)
    },
    test("a file renamed to one that's taken gets the next number, and to its own name in other capitals keeps it") {
        let h = try promptHarness(), it = h.skill()
        let a = h.file("a.md", "a", in: it.skill, at: CGPoint(x: 24, y: 300)), b = h.file("b.md", "b", in: it.skill, at: CGPoint(x: 24, y: 500))
        expectEqual(h.editor.transact { $0.renameFile(b, to: FilePath("A.md")!) }?.text, "A-2.md")
        expectEqual(h.editor.transact { $0.renameFile(a, to: FilePath("A.md")!) }?.text, "A.md")
        expectEqual(h.page(a)?.path?.text, "A.md")
        expectEqual(h.editor.transact { $0.renameFile(a, to: .main) }?.text, "SKILL-2.md")
        expect(h.editor.transact { $0.removeFile(a) })
        expectEqual(h.editor.document[a], nil)
    },
    test("words added to a page go after a blank line, every byte before them as it was, its lines ending as they did") {
        expectEqual(PageEdits.appending("new", to: "old"), "old\n\nnew")
        expectEqual(PageEdits.appending("new", to: "old\n"), "old\n\nnew\n")
        expectEqual(PageEdits.appending("new\n", to: "old\n\n"), "old\n\nnew\n")
        expectEqual(PageEdits.appending("a\nb", to: "old\r\n"), "old\r\n\r\na\r\nb\r\n")
        expectEqual(PageEdits.appending("new", to: ""), "new\n")
        expectEqual(PageEdits.appending("", to: "old"), "old")
        let h = try promptHarness(), it = h.skill(saying: "---\nname: x\n---\n\nHi\n")
        expect(h.editor.transact { $0.append("There", toPage: it.main) })
        expectEqual(h.page(it.main)?.props.text, "---\nname: x\n---\n\nHi\n\nThere\n")
        let script = h.asset("a.sh", FileAsset(bytes: Data("ls".utf8)), in: it.skill, at: CGPoint(x: 24, y: 300))
        expect(!h.editor.transact { $0.append("There", toPage: script) })
    },
    test("a pull kept as text is its lines in its marker's place, and its formula goes; another pull's stays") {
        let h = try promptHarness(), it = h.skill(saying: "Top\n\(PullMarker.text("a"))\nMid \(PullMarker.text("b"))\n")
        h.editor.transact {
            $0.update(it.main) { $0[FormulasProperty.self] = ShapeFormulas([PullMarker.slot("a"): KeptFormula(FormulaText("1")), PullMarker.slot("b"): KeptFormula(FormulaText("2"))]) }
        }
        expect(h.editor.transact { $0.keepAsText("a", of: it.main, saying: ["one", "two"]) })
        expectEqual(h.page(it.main)?.props.text, "Top\none\ntwo\nMid \(PullMarker.text("b"))\n")
        expectEqual(h.editor.document[it.main]?[FormulasProperty.self].map { Array($0.bySlot.keys) }, [PullMarker.slot("b")])
        expect(h.editor.transact { $0.keepAsText("b", of: it.main, saying: ["3"]) })
        expectEqual(h.editor.document[it.main]?[FormulasProperty.self], nil)
        expect(!h.editor.transact { $0.keepAsText("b", of: it.main, saying: ["3"]) })
    },
    test("a locked skill leaves a note the note it was, where it was, and refuses every edit of its files") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("One", "Zoom", at: CGPoint(x: 1200, y: 40)), registry = h.editor.registry
        let file = h.file("a.md", PullMarker.text("p"), in: it.skill, at: CGPoint(x: 24, y: 220))
        h.editor.transact { $0.update(it.skill) { $0[Frozen.self] = true } }
        let before = h.editor.document
        h.editor.transact { t in
            expect(!t.turnIntoFile(memo, saying: "One", at: FilePath("zoom.md")!, in: it.skill))
            expectEqual(t.renameFile(file, to: FilePath("b.md")!), nil)
            expectEqual(t.turnIntoNote(file, in: CGRect(x: 0, y: 900, width: 200, height: 100), by: registry), nil)
            expect(!t.removeFile(file))
            expect(!t.append("x", toPage: file))
            expect(!t.keepAsText("p", of: file, saying: ["x"]))
            expect(t.refusedShapes.contains(it.skill))
        }
        expectEqual(h.editor.document, before)
    },
    test("a note made a file is one step: Undo brings the note back out of the skill, as it was, and Redo makes it the file again") {
        let h = try promptHarness(), it = h.skill(), memo = h.memo("One", "Zoom", at: CGPoint(x: 1200, y: 40)), before = h.editor.document
        expect(h.editor.transact("Add File") { $0.turnIntoFile(memo, saying: "One", at: FilePath("zoom.md")!, in: it.skill) })
        h.editor.undo()
        expectEqual(h.editor.document, before)
        h.editor.redo()
        expectEqual(h.page(memo)?.path?.text, "zoom.md")
    },
    test("a page whose lines end as Windows' do gives a note whose lines don't, and a pull kept in it as text ends as the page's do") {
        let h = try promptHarness(), it = h.skill(), registry = h.editor.registry
        let file = h.file("a.md", "One\r\n\(PullMarker.text("p"))\r\nEnd\r\n", in: it.skill, at: CGPoint(x: 24, y: 220))
        expect(h.editor.transact { $0.keepAsText("p", of: file, saying: ["a\nb"]) })
        expectEqual(h.page(file)?.props.text, "One\r\na\r\nb\r\nEnd\r\n")
        let note = try require(h.editor.transact { $0.turnIntoNote(file, in: CGRect(x: 1200, y: 0, width: 200, height: 100), by: registry) })
        expectEqual(h.editor.document[note]?.typed(as: Memo.self)?.props.text.plainText(), "One\na\nb\nEnd\n")
    },
    test("two files of one name, as a folder never has, are both kept: each is renamed and taken out by itself") {
        let h = try promptHarness(), it = h.skill()
        let a = h.file("a.md", "1", in: it.skill, at: CGPoint(x: 24, y: 220)), b = h.file("a.md", "2", in: it.skill, at: CGPoint(x: 24, y: 420))
        expectEqual(h.editor.transact { $0.renameFile(b, to: FilePath("a.md")!) }?.text, "a-2.md")
        expect(h.editor.transact { $0.removeFile(a) })
        expectEqual(h.page(b)?.props.text, "2")
        // A skill with no `SKILL.md` but that one: beside another, a file added so is given the next number.
        let other = h.skill("other", at: CGRect(x: 600, y: 0, width: 520, height: 400))
        let main = h.file("skill.md", "3", in: other, at: CGPoint(x: 624, y: 40))
        expect(!h.editor.transact { $0.removeFile(main) }, "in other letters it's SKILL.md to a Mac")
    },
    test("a skill on a board that isn't shown takes a file, a rename and words, a step each") {
        let h = try promptHarness(), pocket = ShapeRecord(Pocket(CGRect(x: 0, y: 0, width: 200, height: 200)))
        h.editor.transact { $0.insert(pocket) }
        let inside = BoardID(owner: pocket.id)
        h.editor.showBoard(inside)
        let it = h.skill()
        h.editor.showBoard(.root)
        expectEqual(h.editor.document[it.skill], nil)
        let made = try require(h.editor.transact(on: inside, "Add File") { t in
            t.addFile(SkillFile(frame: t.freeSpot(for: CGSize(width: 420, height: 100), in: it.skill)!, text: "b"), at: FilePath("b.md"), to: it.skill)
        } ?? nil)
        expectEqual(h.editor.file.board(containing: made), inside)
        expectEqual(h.editor.skillLinks(in: it.skill)?.unlinked, [made])
        expectEqual(h.editor.transact(on: inside, "Rename") { $0.renameFile(made, to: FilePath("c.md")!) }??.text, "c.md")
        expectEqual(h.editor.transact(on: inside, "Edit") { $0.append("[c](c.md)", toPage: it.main) }, true)
        expectEqual(h.editor.skillLinks(in: it.skill)?.unlinked, [])
        h.editor.undo()
        h.editor.undo()
        h.editor.undo()
        expectEqual(h.editor.file.record(made), nil)
        expectEqual(h.editor.file.record(it.main)?.typed(as: SkillFile.self)?.props.text, "# Hi\n")
    },
    test("a file from its bytes is a page where it's markdown, and else an asset the folder's hash finds again") {
        expectEqual(SkillFile(bytes: Data("# Hi".utf8), at: FilePath("a.md")!).text, "# Hi")
        let script = try require(SkillFile(bytes: Data("echo\nls".utf8), at: FilePath("a.sh")!, mode: 0o755).asset)
        expectEqual([script.firstLines, script.hash, "\(script.mode)"], ["echo\nls", FileAsset.hash(of: Data("echo\nls".utf8)), "\(0o755)"])
        expectEqual(script.data, Data("echo\nls".utf8))
        let broken = SkillFile(bytes: Data([0xFF, 0xFE]), at: FilePath("a.md")!)
        expect(!broken.isPage, "bytes that aren't text are kept as they are")
        let large = FileAsset(bytes: Data(count: FileAsset.mostHeld + 1))
        expectEqual(large.base64, nil)
        expectEqual(large.size, FileAsset.mostHeld + 1)
    },
])

@MainActor let skillLinkTests = Suite("Links", [
    test("links are followed from each page's folder, a path in backticks too where there's a file at it; a missing one goes nowhere") {
        let h = try promptHarness(), it = h.skill(saying: "See [a](ref/a.md#top), `ref/run.sh`, `no.sh` and [gone](gone.md).")
        let a = h.file("ref/a.md", "[up](../SKILL.md) [b](b.md)", in: it.skill, at: CGPoint(x: 24, y: 300))
        let b = h.file("ref/b.md", "", in: it.skill, at: CGPoint(x: 24, y: 500))
        let run = h.asset("ref/run.sh", FileAsset(bytes: Data("ls".utf8)), in: it.skill, at: CGPoint(x: 24, y: 700))
        let links = try require(h.editor.skillLinks(in: it.skill))
        expectEqual(links.links(from: it.main).map(\.target), [a, run, nil])
        expectEqual(links.links(from: it.main).first?.anchor, "top")
        expectEqual(links.links(to: it.main).map(\.from), [a])
        expectEqual(links.links(to: b).map(\.path), ["b.md"])
        expectEqual(links.unlinked, [])
    },
    test("a page is not linked where nothing Claude comes to from SKILL.md names it: two that name each other aren't, nor is a script ever") {
        let h = try promptHarness(), it = h.skill(saying: "Nothing")
        let a = h.file("a.md", "[b](b.md)", in: it.skill, at: CGPoint(x: 24, y: 300)), b = h.file("b.md", "[a](a.md)", in: it.skill, at: CGPoint(x: 24, y: 500))
        h.asset("run.sh", FileAsset(bytes: Data("ls".utf8)), in: it.skill, at: CGPoint(x: 24, y: 700))
        expectEqual(h.editor.skillLinks(in: it.skill)?.unlinked, [a, b])
        h.editor.transact { $0.append("[a](a.md)", toPage: it.main) }
        expectEqual(h.editor.skillLinks(in: it.skill)?.unlinked, [])
        expectEqual(h.editor.skillLinks(in: a), nil)
    },
])
