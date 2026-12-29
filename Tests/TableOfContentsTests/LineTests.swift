import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import SwiftUI
import TableOfContents
import TestKit

// What's on a board as lines, for a shape that draws them (`ContentsState.lines(of:most:)`): the list's top level, back first, said as each
// kind says it (`contentsLine`), else as its row does, and kept until something changes them.

/// A box a service tells the name of, which changes with no commit.
struct Lent: BoxShapeProps {
    static let kind: ShapeKind = "lent"
    static let properties = Properties<Lent> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

private struct LentDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Lent>, in context: RenderContext) {}
}

@MainActor private final class Lender {
    var name = "Lent"
}
extension Lender: EditorService {}

private struct LentPlugin: CanvasPlugin {
    var id: PluginID { "lent" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.service { _ in Lender() }
        registrar.shape(LentDefinition()) { lent in
            lent.contentsRow { _ in ContentsLabel("Its row") }
            lent.contentsLine { _, context in
                ContentsLine(context.service(Lender.self)?.name ?? "", symbol: "eye", color: .systemRed, trailing: "#7")
            }
        }
    }
}

private final class DisplayCounter: CanvasEditorDelegate {
    private(set) var redraws = 0
    func editorNeedsDisplay(_ editor: CanvasEditor) { redraws += 1 }
    func editorCursorDidChange(_ editor: CanvasEditor) {}
    func editorEditingDidChange(_ editor: CanvasEditor) {}
}

private let frame = CGRect(x: 0, y: 0, width: 100, height: 60)
private func shape<P: ShapeProps>(_ props: P, _ id: ShapeID = ShapeID()) -> AnyShapeRecord { AnyShapeRecord(ShapeRecord(id: id, props)) }

/// A root holding pocket P, and `shapes` on P's board.
private func inPocket(_ p: ShapeID, _ shapes: [AnyShapeRecord], beside others: [AnyShapeRecord] = []) -> CanvasFile {
    CanvasFile(root: CanvasDocument(shapes: [shape(Pocket(frame), p)] + others), children: [p: CanvasDocument(shapes: shapes)])
}

extension CanvasEditor {
    fileprivate func words(of owner: ShapeID, most: Int = 100) -> [String] { contents.lines(of: BoardID(owner: owner), most: most).lines.map(\.words) }
}

@MainActor let lineTests = Suite("Table of contents: a board's lines", [
    test("a board's lines are its top level, back first: nothing under another's row, in a section, unlisted or without a box") {
        let p = ShapeID(), a = ShapeID()
        let editor = try contentsEditor([PocketsPlugin(), AliasesPlugin()], file: inPocket(p, [
            shape(Widget(frame, name: "A"), a), shape(Alias("One")), shape(Pin("On A", on: a)), shape(Widget(frame, name: "Hidden", isHidden: true)),
            shape(CanvasTesting.Tag(target: nil)), shape(Widget(frame, name: "B")), shape(Pin("On nothing", on: nil)), shape(Alias("Two")),
        ]))
        expectEqual(editor.words(of: p), ["A", "B", "On nothing"], "what the list sets apart is somewhere else")
        let two = editor.contents.lines(of: BoardID(owner: p), most: 2)
        expectEqual(two.lines.map(\.words), ["A", "B"])
        expectEqual(two.count, 3, "how many there are is of them all")
        expectEqual(editor.contents.lines(of: BoardID(owner: a), most: 2), ContentsLines([], of: 0), "a board nobody made is empty")
    },
    test("a board with nothing that has a line says how many shapes it has") {
        let p = ShapeID()
        let editor = try contentsEditor([PocketsPlugin(), AliasesPlugin()], file: inPocket(p, [shape(CanvasTesting.Tag(target: nil)), shape(Alias("One"))]))
        expectEqual(editor.contents.lines(of: BoardID(owner: p), most: 2), ContentsLines([], of: 2))
    },
    test("a line is what the kind's says, else its row, with the kind's symbol where neither has one; without words it's the kind's name, dimmed") {
        let p = ShapeID()
        let editor = try contentsEditor([PocketsPlugin(), LentPlugin()], file: inPocket(p, [
            shape(Lent(frame)), shape(Widget(frame, name: "Two\n lines", count: 3)), shape(Widget(frame)), shape(Pin("", on: nil)), shape(Gizmo(frame)),
        ]))
        expectEqual(editor.contents.lines(of: BoardID(owner: p), most: 9).lines, [
            ContentsLine("Lent", symbol: "eye", color: .systemRed, trailing: "#7"),
            ContentsLine("Two lines", symbol: "gearshape", trailing: "3"),
            ContentsLine("", placeholder: "Unnamed", symbol: "gearshape"),
            ContentsLine("", placeholder: "pin", symbol: "pin"),
            ContentsLine("Gizmo", symbol: "cube"),
        ])
    },
    test("a frame asks again and nothing is made again; what a service lends a line changes it when it says so, and has the canvas drawn") {
        let p = ShapeID(), lent = ShapeID(), widget = ShapeID()
        let editor = try contentsEditor([PocketsPlugin(), LentPlugin()], file: inPocket(p, [shape(Widget(frame, name: "W"), widget), shape(Lent(frame), lent)]))
        expectEqual(editor.words(of: p), ["W", "Lent"])
        let host = DisplayCounter(), made = widgetRowsMade
        editor.delegate = host
        editor.service(Lender.self)?.name = "Renamed"
        expectEqual(editor.words(of: p), ["W", "Lent"], "kept: nobody said it changed")
        editor.contentsLinesDidChange(for: [p])
        expectEqual(host.redraws, 0, "no line of the pocket's own is drawn")
        expectEqual(editor.words(of: p), ["W", "Lent"])
        expectEqual(widgetRowsMade, made)
        editor.contentsLinesDidChange(for: [lent])
        expectEqual(host.redraws, 1)
        expectEqual(editor.words(of: p), ["W", "Renamed"])
        editor.service(Lender.self)?.name = "Again"
        editor.contentsDidChange(for: [lent])
        expectEqual(editor.words(of: p), ["W", "Again"], "what changes its row changes its line")
    },
    test("a write to the board while another is shown is said, and so is a rename a line reads elsewhere; a move of one makes none") {
        let p = ShapeID(), a = ShapeID(), b = ShapeID()
        let file = inPocket(p, [shape(Ref(to: a)), shape(Widget(frame, name: "B"), b)], beside: [shape(Widget(frame, name: "A"), a)])
        let editor = try refsEditor([PocketsPlugin()], file: file), board = BoardID(owner: p)
        expectEqual(editor.words(of: p), ["→ A", "B"])
        var made = refRowsMade
        editor.transact("Move") { $0.translate([a], by: CGPoint(x: 5, y: 0)) }
        expectEqual(editor.words(of: p), ["→ A", "B"])
        expectEqual(refRowsMade, made)
        editor.transact("Rename") { $0.update(a, as: Widget.self) { $0.props.name = "Renamed" } }
        expectEqual(editor.words(of: p), ["→ Renamed", "B"])
        made = widgetRowsMade
        expectEqual(editor.words(of: p, most: 1), ["→ Renamed"])
        expectEqual(widgetRowsMade, made)
        editor.transact(on: board, "Add") { $0.insert(shape(Widget(frame, name: "C"))) }
        expectEqual(editor.words(of: p), ["→ Renamed", "B", "C"])
        editor.undo()
        expectEqual(editor.words(of: p), ["→ Renamed", "B"])
    },
])
