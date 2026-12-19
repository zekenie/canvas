import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Mentions
import Selection
import TestKit
import TextEditing
import Titles

// What a mention of a name nothing has makes (`MentionMakings`): the picker's row that makes it, under what is called that and over
// what only has its letters; where it goes and what it's called; the keyboard, which stays in the words; and the text's undo, which
// takes the shape back with them. The kind made is the fixtures' plate, opted in here, so the other tests hold a list with none.

/// Plates are made by mentioning them.
private struct MakesPlates: CanvasPlugin {
    var id: PluginID { "makes-plates" }
    func register(into registrar: inout PluginRegistrar) { registrar.contribute(true, to: MentionMakings.self, for: .kind(Plate.kind)) }
}

/// One kind made by a mention that can't be.
private struct Makes: CanvasPlugin {
    var id: PluginID { "makes" }
    let target: ShapeTarget
    func register(into registrar: inout PluginRegistrar) { registrar.contribute(true, to: MentionMakings.self, for: target) }
}

private let view = CGSize(width: 1000, height: 800)

@MainActor private func session(_ text: MentionText = "", view: CGSize? = view, board: @escaping (CanvasEditor) -> Void = { _ in }) throws -> EditedJot {
    try EditedJot(text, plugins: [MakesPlates()]) { editor in
        board(editor)
        guard let view else { return }
        editor.viewportDidResize(to: view)
        editor.camera = Camera(origin: CGPoint(x: -300, y: -200), zoom: 1)
    }
}

extension EditedJot {
    /// The plate made last, which isn't one of the board's own.
    fileprivate var made: AnyShapeRecord? { h.editor.document.shapes.last { $0.kind == Plate.kind && $0.id != idA && $0.id != idB } }
    fileprivate var rows: [String] { described(textView.picker) }
    fileprivate func undo() { textView.undoManager?.undo() }
    fileprivate func redo() { textView.undoManager?.redo() }
}

/// What the registry says of a list whose mentions make shapes of `target`: nil where it takes it.
@MainActor private func refused(_ target: ShapeTarget) -> String? {
    do {
        _ = try Registry(plugins: mentionPlugins([Makes(target: target)]))
    } catch {
        return "\(error)"
    }
    return nil
}

@MainActor let makingTests = Suite("What a mention makes", [
    test("a name nothing has: Return puts a plate called that beside the jot, its pill and a space where the words were, and the typing goes on") {
        let s = try session()
        s.type("See @Pricing page")
        expectEqual(s.rows, ["+ Pricing page"])
        expectEqual(s.textView.picker?.list.rows.first?.item?.title, "New plate “Pricing page”")
        expectEqual(s.textView.picker?.highlighted, 0)
        s.window.pressReturn()
        let made = try require(s.made)
        expectEqual(made[TitleProperty.self], "Pricing page")
        expectEqual(made.box, CGRect(x: 0, y: 280, width: 120, height: 80), "its gap under the jot: the plates are in the way on the right")
        expectEqual(s.committed, MentionText([.text("See "), .mention(made.id, label: "Pricing page"), .text(" ")]))
        expectEqual(s.pills.map(\.pill.shownLabel), ["Pricing page"], "a live pill")
        expect(s.textView.picker == nil)
        expectEqual(s.h.editor.selection, s.jot)
        expectEqual(s.h.editor.editingShapeID, s.jot)
        expect(s.window.firstResponder === s.textView, "the keyboard is where it was")
        expect(s.h.editor.isGliding(made.id), "it slides out to its place")
        expectEqual(s.h.editor.announcements.last, "New Plate")
        s.type("first")
        expectEqual(s.committed?.plainText(), "See @Pricing page first")
        // It is there by then, and recent: the next @ finds it.
        s.type(" @pri")
        expectEqual(s.pickerTargets, [made.id])
        s.window.press("\u{1B}", code: 53)
        s.type(" @Sign-up")
        s.tab()
        expectEqual(s.made?[TitleProperty.self], "Sign-up", "Tab picks it too, as it picks any row")
    },

    test("what is called that comes first, however it's found, then the new one, then what only has the letters; none by a name there is") {
        let s = try session { editor in
            editor.add(Plate(CGRect(x: 0, y: 500, width: 120, height: 80)), titled: "Spring concert, our notes")
        }
        s.type("@gro")
        expectEqual(s.rows, ["Groceries", "Grocery List", "+ gro", "Spring concert, our notes"], "the last has the letters, here and there")
        expectEqual(s.highlighted, idA, "Return still mentions what is there")
        expectEqual(s.textView.picker?.list.rows.map { $0.item?.separated ?? false }, [false, false, true, true])
        s.type("ceries")
        expectEqual(s.rows, ["Groceries"], "called just that")
        s.window.press("\u{1B}", code: 53)
        s.type(" @grocery list")
        expectEqual(s.rows, ["Grocery List"], "case aside")
        s.window.press("\u{1B}", code: 53)
        s.type(" @grcy")
        expectEqual(s.rows.last, "+ grcy", "letters left out of a word are short for it")
        expectEqual(s.highlighted.map { [idA, idB].contains($0) }, true)
        s.window.press("\u{1B}", code: 53)
        s.type(" @scent")
        expectEqual(s.rows, ["+ scent", "Spring concert, our notes"], "letters here and there aren't")
        expectEqual(s.textView.picker?.list.rows.map { $0.item?.separated ?? false }, [false, true])
        s.window.press("\u{1B}", code: 53)
        s.type(" @Grocary")
        expectEqual(s.rows, ["+ Grocary", "Grocery List"], "nor is a slip, which is still listed")
    },

    test("with nothing to mention, the list says what a name would make; with something, it lists that alone until one is typed") {
        let s = try session { $0.delete(idA, idB) }
        s.type("@")
        expectEqual(s.rows, ["- New plate “…”"])
        expect(s.textView.picker?.highlighted == nil, "nothing to pick yet")
        s.type("B")
        expectEqual(s.rows, ["+ B"])
        let more = try session()
        more.type("@")
        expectEqual(more.rows, ["# Nearby", "Groceries", "Grocery List"])
    },

    test("a name has spaces and stays open through them; a sentence closes the list, and Return is then a line break") {
        @MainActor func typed(_ words: String) throws -> Bool {
            let s = try session()
            s.type(words)
            return s.textView.picker != nil
        }
        for name in ["@Pricing page ", "@The plan for next spring term", "@Dr. Osei ", "@Phase 1: Discovery", "@Inc. Q3", "@v2.1 notes", "@Why not? Or"] {
            expectEqual(try typed(name), name != "@Why not? Or", name)
        }
        for sentence in ["@ home", "@noon, then", "@noon. Then", "@noon; ", "@noon! ", "@the plan for next spring term is"] {
            expect(!(try typed(sentence)), sentence)
        }
        // While something there is called that, what follows is that name's still.
        let s = try session { $0.rename(idA, "Groceries, and the rest of what we need to buy") }
        s.type("@groceries, and the rest of what we")
        expectEqual(s.pickerTargets, [idA])
    },

    test("one undo takes the plate away and gives back the words as typed, and redo puts both back, the plate the very one") {
        let s = try session()
        s.type("See @Pricing page")
        s.window.settle()
        s.window.pressReturn()
        let made = try require(s.made), text = try require(s.committed)
        expectEqual(s.h.editor.undoHistory.undoName, "New Plate")
        s.window.settle()
        expectEqual(s.textView.undoManager?.undoActionName, "New Plate")
        s.undo()
        expectEqual(s.string, "See @Pricing page")
        expectEqual(s.committed, MentionText(plain: "See @Pricing page"))
        expect(s.h.editor.document[made.id] == nil)
        expect(s.textView.picker == nil)
        expectEqual(s.h.editor.undoHistory.undoName, "Typing", "it leaves no step on the board: what's undone next is the typing before it")
        for _ in 0..<2 {
            s.window.settle()
            s.redo()
            let again = try require(s.h.editor.document[made.id])
            expectEqual(again.box, made.box)
            expectEqual(again[TitleProperty.self], "Pricing page")
            expectEqual(s.h.editor.document.shapes.last?.id, made.id, "on top, as it was")
            expectEqual(s.committed, text)
            expectEqual(s.pills.map(\.pill.shownLabel), ["Pricing page"])
            expectEqual(s.h.editor.undoHistory.undoName, "New Plate")
            s.window.settle()
            s.undo()
            expect(s.h.editor.document[made.id] == nil, "and gone again")
            expectEqual(s.h.editor.undoHistory.undoName, "Typing")
        }
        s.window.settle()
        s.redo()
        let file = s.h.editor.file
        // Once the words are left, the board's undo takes the step: both go, then the typing.
        s.window.press("\u{1B}", code: 53)
        expect(s.h.editor.editingShapeID == nil)
        s.h.editor.undo()
        expect(s.h.editor.document[made.id] == nil)
        expectEqual(s.committed, MentionText(plain: "See @Pricing page"))
        s.h.editor.undo()
        expectEqual(s.committed, "")
        s.h.editor.redo()
        s.h.editor.redo()
        expectEqual(s.h.editor.file, file)
    },

    test("undone after more typing, it goes with its own words, not before; a plate changed since it was made stays") {
        let s = try session()
        s.type("@Pricing page")
        s.window.settle()
        s.window.pressReturn()
        s.window.settle()
        s.type("first")
        s.window.settle()
        let made = try require(s.made)
        s.undo()
        expectEqual(s.committed, MentionText([.mention(made.id, label: "Pricing page"), .text(" ")]))
        expect(s.h.editor.document[made.id] != nil)
        s.window.settle()
        s.undo()
        expect(s.h.editor.document[made.id] == nil)
        expectEqual(s.committed, MentionText(plain: "@Pricing page"))
        s.window.settle()
        s.redo()
        s.h.editor.rename(made.id, "Pricing")
        s.window.settle()
        s.undo()
        expectEqual(s.h.editor.document[made.id]?[TitleProperty.self], "Pricing", "someone has it by now")
        expectEqual(s.committed, MentionText(plain: "@Pricing page"))
    },

    test("with no room in view the view moves the least that shows it beside the words; where both don't fit, as zoomed in, it stays on the words") {
        @MainActor func made(view: CGSize, zoom: CGFloat, top: CGFloat) throws -> (moved: Bool, jot: CGRect, plate: CGRect, shown: CGRect) {
            let s = try session(view: view)
            s.h.editor.camera = Camera(origin: CGPoint(x: -20, y: -top), zoom: zoom)
            let before = s.h.editor.camera
            s.type("@Pricing page")
            s.window.pressReturn()
            s.h.scheduler.advance(by: .seconds(2))
            let camera = s.h.editor.camera, plate = try require(s.made?.box)
            return (camera != before, camera.toView(CGRect(x: 0, y: 0, width: 200, height: 200)), camera.toView(plate), CGRect(origin: .zero, size: view))
        }
        let small = try made(view: CGSize(width: 300, height: 470), zoom: 1, top: 135)
        expect(small.moved && small.shown.contains(small.jot) && small.shown.contains(small.plate), "\(small)")
        let near = try made(view: CGSize(width: 700, height: 600), zoom: 3, top: 60)
        expect(!near.moved, "\(near)")
    },

    test("nowhere to put one: a board that takes nothing offers none, and one refused where it would go leaves the words as typed") {
        let s = try EditedJot("", plugins: [MakesPlates(), CorralsPlugin(), FreezingPlugin()]) { editor in
            editor.viewportDidResize(to: view)
            var locked = AnyShapeRecord(ShapeRecord(Corral(CGRect(x: -4000, y: -4000, width: 8000, height: 8000))))
            locked[Frozen.self] = true
            editor.transact { $0.insert(locked) }
        }
        s.type("@Pricing page")
        s.window.pressReturn()
        if let box = s.made?.box {
            expect(!CGRect(x: -4000, y: -4000, width: 8000, height: 8000).intersects(box), "past its edge: \(box)")
        } else {
            expectEqual(s.string, "@Pricing page")
        }
    },

    test("only where a mention is what's typed: not for words handed to a host, nor on a command's line; and not in a list where no kind says so") {
        let s = try session()
        s.textView.onWords = { _, _ in }
        s.type("@Pricing")
        expectEqual(s.rows, ["… Pricing"])
        let shapes = try session()
        shapes.textView.onShape = { _, _ in }
        shapes.type("@Pricing")
        expectEqual(shapes.rows, ["- No matches"])
        let none = try EditedJot()
        none.type("@Pricing")
        expectEqual(none.rows, ["- No matches"])
        none.type(" ")
        expect(none.textView.picker == nil)
    },

    test("a kind is made so only if a mention can name one: mentionable, titled, and placed by a tool; once, and by kind") {
        expectEqual(refused(.kind(Plate.kind)), nil)
        expectEqual(refused(.kind(Brief.kind))?.contains("can't be mentioned"), true)
        expectEqual(refused(.kind(Token.kind))?.contains("holds no title"), true)
        expect(refused(.any) != nil, "never every kind")
    },
])
