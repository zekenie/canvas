import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Mentions
import SlashCommands
import TestKit
import TextEditing
import Titles
import Topology
import Types

// Shapes mentioned in a value as it is written where it stands: the line that gives a shape its next value, and a value typed over on a shape
// that draws it as words.

@MainActor
private func token(_ id: ShapeID, _ name: String) -> String { MentionText([.mention(id, label: name)]).stored }

@MainActor
private extension WritingRig {
    /// The text with the keyboard, as the one that mentions.
    var mentioning: MentionTextView<AnyMentionable>? { field as? MentionTextView<AnyMentionable> }
    var picked: String? { mentioning?.picker?.highlightedCandidate?.appearance.label }
    /// What each text of the field says, in the stored form of mention text.
    var said: [String] { (card?.view.descendants(MentionTextView<AnyMentionable>.self) ?? []).map(\.mentionText.stored) }
}

@MainActor let writingMentionTests = Suite("Mentions in a value written in place", [
    test("on the line for the next value @ after the name goes on to the value and lists the shapes: a pick is a pill, and Return adds it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("owner @")
        expectEqual(rig.texts, ["owner", "@"], "a name mentions nothing")
        expect(rig.mentioning?.picker != nil, "what can be mentioned is listed as it is typed")
        rig.type("an")
        expectEqual(rig.picked, "Ann")
        rig.press(.return)
        expectEqual(rig.said, ["owner", token(ann, "Ann") + " "])
        expect(rig.isOpen && rig.mentioning?.picker == nil, "Return picked, and the line stays to be gone on with")
        rig.window.undoManager?.undo()
        rig.window.settle()
        expectEqual(rig.said, ["owner", "@an"], "⌘Z gives back what was typed")
        rig.window.undoManager?.redo()
        rig.window.settle()
        rig.press(.return)
        expectEqual(try rig.typed(shape), ["owner": .string(token(ann, "Ann"))], "and ⇧⌘Z the pill")
        expectEqual(try rig.line(shape), ["owner @Ann"])
        expectEqual(rig.editor.undoHistory.undoName, "Add Owner")
        expectEqual(rig.editor.topology?.edges(of: ann, .incoming).filter { $0.type == MentionEdge.id }.map(\.source), [shape])
        expectEqual(rig.texts, ["", ""], "on the next line")
        rig.press(.escape)
        rig.editor.undo()
        expectEqual(try rig.typed(shape), [:], "one step")
    },
    test("with a colon, with words round it, and where the name is only offered") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("owner: ask @an")
        rig.press(.tab)
        expectEqual(rig.said, ["owner", "ask \(token(ann, "Ann")) "], "Tab picks what is lit")
        rig.type("first")
        rig.press(.return)
        expectEqual(try rig.typed(shape)["owner"], .string("ask \(token(ann, "Ann")) first"))
        rig.press(.escape)
        let other = rig.slab("Autumn launch", at: CGPoint(x: 60, y: 400))
        expect(rig.open(FormulaCell(other, "", .new)))
        expectEqual(rig.texts, ["owner", ""], "the likely name")
        rig.type("@an")
        expectEqual(rig.texts, ["owner", "@an"])
        rig.press(.return)
        rig.press(.return)
        expectEqual(try rig.typed(other), ["owner": .string(token(ann, "Ann"))])
        rig.type("editor @an")
        expectEqual(rig.texts, ["editor", "@an"], "a name typed takes the place of one offered")
        rig.press(.escape)
        expect(rig.isOpen, "Escape shuts the list first")
        rig.press(.return)
        expectEqual(try rig.typed(other)["editor"], "@an", "and what was typed is characters")
    },
    test("typed over, a value opens with its pills, whatever their shapes are called by then, and what is done to the rest leaves them") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), sam = rig.slab("Sam", at: CGPoint(x: 500, y: 300))
        let shape = rig.slab("Spring launch", values: ["owner": .string("ask \(token(ann, "Ann"))")])
        rig.editor.transact { $0.update(ann) { $0[TitleProperty.self] = "Ann Lee" } }
        expect(rig.open(FormulaCell(shape, "owner")))
        expectEqual(rig.mentioning?.mentionText.plainText(), "ask @Ann Lee")
        rig.press(.right)
        rig.type(" or @sa")
        expectEqual(rig.picked, "Sam")
        rig.press(.return)
        expectEqual(try rig.typed(shape)["owner"], .string("ask \(token(ann, "Ann Lee")) or \(token(sam, "Sam")) "), "in the file as it is typed")
        rig.press(.delete)
        rig.press(.delete)
        expectEqual(try rig.typed(shape)["owner"], .string("ask \(token(ann, "Ann Lee")) or "), "a pill goes whole")
        rig.press(.escape)
        expect(!rig.isOpen)
        rig.editor.undo()
        expectEqual(try rig.typed(shape)["owner"], .string("ask \(token(ann, "Ann"))"), "all of it one step")
    },
    test("@ typed on a value that is pointed at by keys starts it with the list open") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch", values: ["owner": "Kim"])
        expect(rig.open(FormulaCell(shape, "owner"), typed: "@"))
        expect(rig.mentioning?.picker != nil)
        rig.type("an")
        rig.press(.return)
        expectEqual(try rig.typed(shape)["owner"], .string(token(ann, "Ann") + " "))
        rig.press(.escape)
        expect(rig.open(FormulaCell(shape, "", .new), typed: "@"))
        expect(rig.mentioning?.picker != nil)
    },
    test("in a number, a formula, the name of a field and its kind @ is a letter") {
        let rig = try WritingRig()
        defer { rig.close() }
        _ = rig.slab("Ann", at: CGPoint(x: 500, y: 300))
        let type = rig.type("Launch", [("budget", WritingRig.number, nil), ("owner", WritingRig.text, nil)])
        let shape = rig.slab("Spring launch", of: [type], values: ["budget": .number(5), "owner": "Kim"])
        expect(rig.open(FormulaCell(shape, "budget")))
        rig.type("@an")
        expect(rig.mentioning?.picker == nil, "a number mentions nothing")
        rig.press(.escape)
        expect(rig.open(FormulaCell(shape, "owner")))
        rig.type("@an")
        expect(rig.mentioning?.picker != nil, "text does")
        rig.press(.escape)
        rig.press(.escape)
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("cost = @an")
        expect(rig.mentioning?.picker == nil, "a formula names shapes in words of its own")
        expectEqual(rig.texts, ["cost", "@an"])
        rig.press(.escape)
        expect(rig.open(FormulaCell(type, "", .new)))
        rig.type("size @an")
        expect(rig.mentioning?.picker == nil, "a field is given a kind, no value")
        expectEqual(rig.texts[0], "size @an", "and is called what it is called")
    },
    test("= before a pill begins a formula, in which it is its name, and a value that begins like a call and mentions a shape is words") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch", values: ["owner": .string(token(ann, "Ann"))])
        expect(rig.open(FormulaCell(shape, "owner")))
        rig.press(.left)
        rig.type("=")
        expectEqual(rig.text, "@Ann")
        rig.press(.escape)
        expectEqual(try rig.typed(shape)["owner"], .string(token(ann, "Ann")), "a formula that doesn't read leaves the value")
    },
    test("left with no name it says the name of what it mentions, and is the mention once it has one") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch")
        expect(rig.open(FormulaCell(shape, "", .new)))
        rig.type("@an")
        rig.press(.return)
        rig.press(.escape)
        expect(!rig.isOpen)
        expectEqual(try rig.draft(shape, ""), token(ann, "Ann"))
        expectEqual(try rig.line(shape).map { $0.contains("shape:") }, [false], "never the stored form")
        expect(rig.open(FormulaCell(shape, "", .new)))
        expectEqual(rig.said, ["", token(ann, "Ann")], "as it was left")
        rig.press(.escape)
        expectEqual(rig.editor.fieldWriter?.nameValue("owner", of: shape), "owner")
        expectEqual(try rig.typed(shape), ["owner": .string(token(ann, "Ann"))])
    },
    test("/value with a pill after it gives the shape a value that mentions") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch")
        expect(try require(rig.editor.slashCommands).run("value", on: shape, with: SlashArguments([.text("owner "), .shape(ann, label: "Ann")])))
        expectEqual(try rig.typed(shape), ["owner": .string(token(ann, "Ann"))])
        expect(!rig.isOpen, "a name and a value are added at once")
    },
    test("/value with a formula and a pill in it, and no name, opens the line with the pill's name in the formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let ann = rig.slab("Ann", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch")
        expect(try require(rig.editor.slashCommands).run("value", on: shape, with: SlashArguments([.text("= sum("), .shape(ann, label: "Ann"), .text(".cost)")])))
        expectEqual(rig.texts.last, "sum(@Ann.cost)")
    },
    test("the box grows to a pill, a long name whole while there is room and on lines of its own where there is none") {
        let rig = try WritingRig()
        defer { rig.close() }
        let shop = rig.slab("Print shop on the corner", at: CGPoint(x: 500, y: 80)), shape = rig.slab("Spring launch", values: ["owner": "Kim"])
        expect(rig.open(FormulaCell(shape, "owner")))
        let narrow = try require(rig.field).frame
        rig.type("@print")
        rig.press(.return)
        let wide = try require(rig.field).frame
        expect(wide.width > narrow.width + 60 && wide.height == narrow.height, "\(narrow) to \(wide)")
        for _ in 0..<3 {
            rig.type("and @print")
            rig.press(.return)
        }
        expect(try require(rig.field).frame.height > narrow.height * 1.5, "it wraps")
        expectEqual(rig.mentioning.map { Set($0.mentionText.mentionedTargets.map(\.shape)) }, [shop])
    },
])
