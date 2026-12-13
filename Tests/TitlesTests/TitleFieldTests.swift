import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Selection
import TestKit
import TextEditing
import Titles

// The title typed in its pill (`TitleField`) and titles as bars zoomed out (`title(bars: true)`), on a sign: a box kind of the
// test's own whose name is typed in its pill as it lands (an editing placement) and said as a bar zoomed out. A sign at
// (100, 100), 200 × 120, at 100% from the origin, so view points are world units: its pill's row is 27 to 9 points above it.

struct Sign: BoxShapeProps {
    static let kind: ShapeKind = "sign"
    static let properties = Properties<Sign> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor
struct SignDefinition {}

extension SignDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Sign>, in context: RenderContext) {
        context.fillWithShadow(CGPath(rect: shape.frame, transform: nil), .white)
    }
}

extension SignDefinition: Editable {
    func editingFrame(of shape: ShapeRecord<Sign>, in context: ShapeContext) -> CGRect? {
        TitleField.editingFrame(around: shape.frame, zoom: context.zoom)
    }

    func makeEditingView(for shape: ShapeRecord<Sign>, context: EditContext<Sign>) -> EditingView {
        TitleField.editingView(for: shape, context: context, systemImage: "signpost.right", tint: nil, name: "Sign name")
    }

    var editingStepName: String? { "Rename Sign" }
}

/// Signs: the Sign tool, placing one whose name is typed at once; titled with the symbol in the pill, bars zoomed out; with
/// `tinted`, a look tinting their pills green.
struct SignsPlugin: CanvasPlugin {
    var tinted = false
    var id: PluginID { "signs" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(SignDefinition()) { sign in
            sign.label("Sign", systemImage: "signpost.right")
            sign.tool(label: "Sign", systemImage: "signpost.right", placing: sign.editingPlacement(size: CGSize(width: 200, height: 120)) { Sign() })
            sign.title(symbolInPill: true, bars: true)
            if tinted { sign.titlePillLook { _, _ in TitlePillLook(tint: AdornmentTint(.systemGreen, style: .solid)) } }
        }
    }
}

@MainActor private func signs(tinted: Bool = false) throws -> (CanvasEditor, ShapeID) {
    let editor = try titleEditor([SignsPlugin(tinted: tinted)])
    editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    var sign = ShapeRecord(Sign(CGRect(x: 100, y: 100, width: 200, height: 120)))
    sign[TitleProperty.self] = "Exit"
    editor.transact { $0.insert(sign) }
    return (editor, sign.id)
}

@MainActor private func field(_ editor: CanvasEditor) throws -> TitleField {
    try require(editor.makeEditingView()?.view as? TitleFieldHost).titleField
}

@MainActor let titleFieldTests = Suite("A title typed in its pill", [
    test("its editing frame is the shape and the pill's row above it, from its left end; the field is on that row, as tall as the pill, at 100% and zoomed") {
        let (editor, sign) = try signs()
        for zoom in [1.0, 2.0, 0.5] as [CGFloat] {
            editor.camera = Camera(origin: .zero, zoom: zoom)
            let pill = try require(editor.titlePillRect(of: sign))
            editor.beginEditing(sign)
            let frame = try require(editor.editingFrame)
            expectEqual(frame.minX, 100)
            expectEqual(frame.minY, pill.minY, "the pill's top at \(zoom)")
            expectEqual(frame.maxY, 220, "and the shape's bottom")
            let host = try require(editor.makeEditingView()?.view as? TitleFieldHost)
            host.frame = CGRect(x: 0, y: 0, width: frame.width * zoom, height: frame.height * zoom)
            host.bounds = CGRect(origin: .zero, size: frame.size)
            host.layoutSubtreeIfNeeded()
            expectEqual(host.titleField.frame.minY, 0)
            expectEqual(host.titleField.frame.height, pill.height, "as tall as the pill at \(zoom)")
            expectEqual(host.titleField.field.font?.pointSize ?? 0, AdornmentLabel.rowFont.pointSize * pill.height / AdornmentLayout.rowHeight,
                        "the pill's text, in world units at \(zoom)")
            expect(host.hitTest(CGPoint(x: 10, y: frame.height * zoom - 4)) == nil, "the shape under the row isn't the field's")
            expect(host.hitTest(CGPoint(x: 4, y: pill.height * zoom / 2)) != nil, "the chip is")
            editor.endEditing()
        }
    },
    test("each change is the title, in the session's step; Return ends it; a blank title is none; the chip grows with what's typed") {
        let (editor, sign) = try signs()
        editor.beginEditing(sign)
        let typed = try field(editor)
        expectEqual(typed.field.string, "Exit", "its title, the caret after it")
        expectEqual(typed.field.accessibilityLabel(), "Sign name")
        let before = typed.chipWidth
        typed.field.insertText(" left", replacementRange: NSRange(location: 4, length: 0))
        expectEqual(editor.name(sign), "Exit left")
        expect(typed.chipWidth > before, "the chip as wide as what's typed")
        typed.field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        expectEqual(editor.editingShapeID, nil)
        expectEqual(editor.undoHistory.undoName, "Rename Sign")
        editor.beginEditing(sign)
        let blank = try field(editor)
        blank.field.insertText("   ", replacementRange: NSRange(location: 0, length: blank.field.string.utf16.count))
        blank.field.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        expectEqual(editor.name(sign), nil, "a blank title is none, and Escape keeps it")
    },
    test("put down by its tool, its name is typed at once, and joins the step that placed it") {
        let editor = try titleEditor([SignsPlugin()])
        editor.viewportDidResize(to: CGSize(width: 800, height: 600))
        expect(editor.insert(ToolID(placing: Sign.kind), beside: []))
        let made = try require(editor.document.shapes.first { $0.kind == Sign.kind })
        expectEqual(editor.editingShapeID, made.id)
        let typed = try field(editor)
        typed.field.insertText("Fire exit", replacementRange: NSRange(location: 0, length: 0))
        typed.field.doCommand(by: #selector(NSResponder.insertTab(_:)))
        expectEqual(editor.editingShapeID, nil, "Tab ends it too")
        expectEqual(editor.name(made.id), "Fire exit")
        expectEqual(editor.undoHistory.undoName, "Add Sign")
    },
    test("zoomed out to 30%, its title is a name plate just above its shape's left edge, as long as its words, with no cover, the words on it; a look's tint colors it; at 15% it is a bar with no words") {
        let (editor, sign) = try signs()
        editor.camera = Camera(origin: .zero, zoom: 0.3)
        expect(editor.drawsSkeleton(of: sign))
        expectEqual(editor.titleCover(of: sign), nil, "no cover on the shape")
        let drawn = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        // The sign is 30 to 90 across and 30 to 66 down; its plate 14 tall, 1.5 clear above it (14.5 to 28.5), so it reads as the sign's
        // and never as the footer of a shape above (UX walk 3 evolve-8). Its padding, left of the words, is the pill's gray.
        expect(pixel(drawn, at: CGPoint(x: 32, y: 26))[0] < 120, "the plate, the pill's gray: \(pixel(drawn, at: CGPoint(x: 32, y: 26)))")
        expect(pixel(drawn, at: CGPoint(x: 32, y: 17))[0] < 120, "taller than a bar: \(pixel(drawn, at: CGPoint(x: 32, y: 17)))")
        expect(pixel(drawn, at: CGPoint(x: 32, y: 12))[0] > 200, "not above the plate")
        expect(pixel(drawn, at: CGPoint(x: 88, y: 26))[0] > 200, "as long as its words, not the sign")
        var ink = 0
        for y in 16...27 { for x in 35...60 where pixel(drawn, at: CGPoint(x: x, y: y))[0] > 200 { ink += 1 } }
        expect(ink > 10, "the title's words are on the plate: \(ink)")
        let (tinted, green) = try signs(tinted: true)
        tinted.camera = Camera(origin: .zero, zoom: 0.3)
        let colored = pixel(renderBitmap(tinted, size: CGSize(width: 200, height: 120)), at: CGPoint(x: 32, y: 26))
        expect(colored[1] > colored[0] + 40, "a look's tint: \(colored)")
        tinted.transact { $0.update(green) { $0[TitleProperty.self] = nil } }
        expect(pixel(renderBitmap(tinted, size: CGSize(width: 200, height: 120)), at: CGPoint(x: 32, y: 26))[1] > 200, "an untitled one has none")
        // At 15% the sign is 15 to 45 across and 15 to 33 down: its bar 4.3 tall just above it (9.2 to 13.5), no words.
        editor.camera = Camera(origin: .zero, zoom: 0.15)
        let far = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        expect(pixel(far, at: CGPoint(x: 17, y: 12))[0] < 120, "a bar: \(pixel(far, at: CGPoint(x: 17, y: 12)))")
        expect(pixel(far, at: CGPoint(x: 17, y: 5))[0] > 200, "thinner than a plate")
        var words = 0
        for x in 16...30 where pixel(far, at: CGPoint(x: x, y: 11))[0] > 200 { words += 1 }
        expectEqual(words, 0, "no words on it")
    },
    test("a name of a letter or two has its plate wherever its shape is") {
        let (editor, sign) = try signs()
        for zoom in [0.3, 0.27, 0.22] as [CGFloat] {
            editor.camera = Camera(origin: .zero, zoom: zoom)
            for step in 0..<12 {
                let x = 80.1 + CGFloat(step) * 33.3
                editor.transact { $0.update(sign) { $0.box = CGRect(x: x, y: 100, width: 200, height: 120); $0[TitleProperty.self] = "r" } }
                let drawn = renderBitmap(editor, size: CGSize(width: 200, height: 120))
                // Above a bar's 7.2 and its 1.5 of gap, where only a plate reaches.
                let point = CGPoint(x: (x * zoom).rounded() + 3, y: (100 * zoom - 10).rounded())
                expect(pixel(drawn, at: point)[0] < 140, "at \(zoom), \(x): \(pixel(drawn, at: point))")
            }
        }
    },
    test("a plate is cut a spacing short of a neighbor, ending in an ellipsis, and where under 30 points are free it is the bar it was") {
        let (editor, sign) = try signs()
        editor.camera = Camera(origin: .zero, zoom: 0.3)
        editor.transact { $0.update(sign) { $0[TitleProperty.self] = "A name much longer than the sign is wide" } }
        @MainActor func ink(_ bitmap: NSBitmapImageRep, _ xs: ClosedRange<Int>, _ ys: ClosedRange<Int>) -> Int {
            var count = 0
            for y in ys { for x in xs where pixel(bitmap, at: CGPoint(x: x, y: y))[0] > 200 { count += 1 } }
            return count
        }
        let free = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        expect(pixel(free, at: CGPoint(x: 150, y: 16))[0] < 120, "a plate to where the words end, 60 points past the sign's right edge: the board is free")
        // Longer than a plate gets (200 points), it is cut there as well, however free the board is.
        editor.transact { $0.update(sign) { $0[TitleProperty.self] = String(repeating: "W", count: 60) } }
        let long = renderBitmap(editor, size: CGSize(width: 300, height: 120))
        expect(pixel(long, at: CGPoint(x: 228, y: 21))[0] < 120 && pixel(long, at: CGPoint(x: 234, y: 21))[0] > 200, "the plate from 30 to 230")
        expectEqual(ink(long, 225...227, 17...25), 0, "its words end before its padding")
        editor.transact { $0.update(sign) { $0[TitleProperty.self] = "A name much longer than the sign is wide" } }
        // A neighbor from the sign's right edge: room to 4 short of it, the title cut there.
        editor.transact { $0.insert(ShapeRecord(Sign(CGRect(x: 300, y: 100, width: 100, height: 120)))) }
        let cut = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        expect(pixel(cut, at: CGPoint(x: 84, y: 21))[0] < 120, "the plate to a spacing short of the neighbor: \(pixel(cut, at: CGPoint(x: 84, y: 21)))")
        expect(pixel(cut, at: CGPoint(x: 96, y: 21))[0] > 200, "and no further: \(pixel(cut, at: CGPoint(x: 96, y: 21)))")
        // A shape over it, starting at its left edge: no room, the bar it was, with no words on it.
        editor.transact { $0.insert(ShapeRecord(Sign(CGRect(x: 100, y: 0, width: 200, height: 70)))) }
        let none = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        expectEqual(ink(none, 31...60, 22...27), 0, "a bar, no words")
        expect(pixel(none, at: CGPoint(x: 32, y: 26))[0] < 120, "a bar")
    },
    test("zoomed out, a selected shape's bar clears its outline and corner handles, and stands nearer its own shape than the one above when it isn't (UX walk 4 apis-2, review U12-E1, R4)") {
        let (editor, sign) = try signs()
        editor.camera = Camera(origin: .zero, zoom: 0.3)
        let plain = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        editor.selection = sign
        let selected = renderBitmap(editor, size: CGSize(width: 200, height: 120))
        // Selected, the plate is 6.5 clear of the sign's top (9.5 to 23.5), above the outline (4 off the edge, 1.5 wide) and the corner
        // handle (4 across, a 1.5 stroke): its rows are the pill's gray from end to end and none of the selection's is among them.
        for x in 33...34 { for y in [13, 16, 19] {
            expect(pixel(selected, at: CGPoint(x: x, y: y))[0] < 120, "the plate is whole at (\(x), \(y)): \(pixel(selected, at: CGPoint(x: x, y: y)))")
        } }
        // The selection is drawn below it, round the sign.
        var outlined = false
        for y in 24...28 { for x in 31...88 where pixel(selected, at: CGPoint(x: x, y: y)) != pixel(plain, at: CGPoint(x: x, y: y)) && pixel(selected, at: CGPoint(x: x, y: y))[0] > 120 { outlined = true } }
        expect(outlined, "the selection's outline or handle is drawn between the bar and the sign")
        // Not selected, 1.5 clear: the bar is nearer its own shape than the shape above it could be.
        expect(pixel(plain, at: CGPoint(x: 33, y: 26))[0] < 120, "unselected, down at the sign's top edge")
    },
])
