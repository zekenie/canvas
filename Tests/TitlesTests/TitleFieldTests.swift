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
// And typed in its tab, on a yard: one that holds shapes, whose name is on its top edge.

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

extension SignDefinition: NamedAsPlaced {
    var kindName: String { "Sign" }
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

/// A yard: it holds shapes, as a frame does, and its name is in a tab on its top edge, typed there as it lands.
struct Yard: BoxShapeProps {
    static let kind: ShapeKind = "yard"
    static let properties = Properties<Yard> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
    init(_ frame: CGRect) { self.frame = frame }
    init() { self.init(.zero) }
}

@MainActor
struct YardDefinition {}

extension YardDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Yard>, in context: RenderContext) {
        context.cg.setFillColor(CGColor(gray: 1, alpha: 1))
        context.cg.fill(shape.frame)
    }
}
extension YardDefinition: ShapeContaining {}
extension YardDefinition: NamedAsPlaced {
    var kindName: String { "Yard" }
}

/// Yards and signs: the Yard tool; its tab green with a darker edge, so its field's colors are told from a pill's.
struct YardsPlugin: CanvasPlugin {
    let surface: NSColor
    var id: PluginID { "yards" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(YardDefinition()) { yard in
            yard.tool(label: "Yard", systemImage: "square.dashed",
                      placing: yard.editingPlacement(size: CGSize(width: 400, height: 300), minimumSize: CGSize(width: 40, height: 40)) { Yard() })
            yard.title(placeholderInPill: "Yard")
            let surface = surface
            yard.titleTab { _, _ in TitleTabLook(surface: surface, edge: yardEdge) }
        }
    }
}

private let yardSurface = NSColor(srgbRed: 0, green: 0.6, blue: 0, alpha: 1), yardEdge = NSColor(srgbRed: 0, green: 0.3, blue: 0, alpha: 1)

/// What an editing view draws at a point of it, its own units.
@MainActor private func color(of view: TitleField, at point: CGPoint) throws -> NSColor {
    let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    let scale = CGFloat(rep.pixelsWide) / view.bounds.width
    return try require(rep.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB))
}

@MainActor private func yards(_ frame: CGRect, surface: NSColor = yardSurface, _ more: [any CanvasPlugin] = []) throws -> (CanvasEditor, ShapeID) {
    let editor = try titleEditor([YardsPlugin(surface: surface)] + more)
    editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    return (editor, editor.add(Yard(frame)))
}

/// Where an editing view goes, and the field in it, laid out there as the canvas lays it.
@MainActor private func laidOutField(_ editor: CanvasEditor) throws -> (field: TitleField, frame: CGRect) {
    let frame = try require(editor.editingFrame), view = try field(editor), zoom = editor.camera.zoom
    view.frame = CGRect(x: 0, y: 0, width: frame.width * zoom, height: frame.height * zoom)
    view.bounds = CGRect(origin: .zero, size: frame.size)
    view.layoutSubtreeIfNeeded()
    return (view, frame)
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
    try require(editor.makeEditingView()?.view as? TitleField)
}

@MainActor let titleFieldTests = Suite("A title typed in its pill", [
    test("its editing view is its pill's row and nothing of the shape, from its left end, as tall as the pill, at 100% and zoomed; presses are its chip's alone") {
        let (editor, sign) = try signs()
        for zoom in [1.0, 2.0, 0.5] as [CGFloat] {
            editor.camera = Camera(origin: .zero, zoom: zoom)
            let pill = try require(editor.titlePillRect(of: sign))
            editor.beginEditing(sign)
            let frame = try require(editor.editingFrame)
            expectEqual(frame.origin, pill.origin, "the pill's corner at \(zoom)")
            expectEqual(frame.height, pill.height, "as tall as the pill at \(zoom)")
            expectEqual(frame.maxX, 300 + 200 / zoom, "past the sign's right edge, for a name longer than it")
            let view = try field(editor)
            view.frame = CGRect(x: 0, y: 0, width: frame.width * zoom, height: frame.height * zoom)
            view.bounds = CGRect(origin: .zero, size: frame.size)
            view.layoutSubtreeIfNeeded()
            expectEqual(view.field.font?.pointSize ?? 0, AdornmentLabel.rowFont.pointSize * pill.height / AdornmentLayout.rowHeight,
                        "the pill's text, in world units at \(zoom)")
            expect(view.hitTest(CGPoint(x: frame.width * zoom - 4, y: pill.height * zoom / 2)) == nil, "the row past its chip isn't the field's")
            expect(view.hitTest(CGPoint(x: 4, y: pill.height * zoom / 2)) != nil, "the chip is")
            editor.endEditing()
        }
        // A kind with more to type in the shape hosts the field itself, over the shape and the row above it.
        expectEqual(TitleField.editingFrame(around: CGRect(x: 100, y: 100, width: 200, height: 120), zoom: 1), CGRect(x: 100, y: 73, width: 400, height: 147))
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
    test("a kind named as it's put down is edited then and no other time: nothing opens one, its least size is its placement's, and with no placeholder of its own its field says it's untitled") {
        let (editor, sign) = try signs()
        expect(!editor.canOpen(sign), "Return, a double-click and a click on it mean what they do for a shape that isn't edited")
        expect(!editor.open(sign))
        expectEqual(editor.editingShapeID, nil)
        editor.transact { $0.update(sign) { $0[TitleProperty.self] = nil } }
        editor.beginEditing(sign)
        let typed = try field(editor)
        expectEqual(typed.placeholder, "Untitled Sign", "its pill has none")
        expectEqual(typed.field.accessibilityLabel(), "Sign name")
        editor.endEditing()
        let (yarded, yard) = try yards(CGRect(x: 100, y: 100, width: 400, height: 300))
        yarded.beginEditing(yard)
        expectEqual(try field(yarded).placeholder, "Yard", "its tab's own")
        expectEqual(yarded.registry.placement(for: Yard.kind)?.minimumSize, CGSize(width: 40, height: 40))
    },
    test("a title that is a tab is typed over it, wherever it stands: at each zoom, slid past another's, risen over a pill under it; with no room for one, where one starts") {
        let (editor, yard) = try yards(CGRect(x: 100, y: 100, width: 400, height: 300), [SignsPlugin()])
        for zoom in [1, 2, 0.5, 0.3] as [CGFloat] {
            editor.camera = Camera(origin: .zero, zoom: zoom)
            editor.beginEditing(yard)
            let (typed, frame) = try laidOutField(editor)
            expectEqual(frame.origin, CGPoint(x: 100 + 10 / zoom, y: 100 - 9 / zoom), "10 in, half above the edge, at \(zoom)")
            expectEqual(frame.origin, editor.titlePillRect(of: yard)?.origin, "the tab's corner at \(zoom)")
            expectEqual(frame.height, 18 / zoom, "as tall as a tab, the same on screen at \(zoom)")
            expectClose(typed.field.font?.pointSize ?? 0, AdornmentLabel.rowFont.pointSize / zoom, within: 0.001)
            editor.endEditing()
        }
        editor.camera = Camera(origin: .zero, zoom: 1)
        // A bigger yard's tab at the same corner goes first: this one's is past it.
        let bigger = editor.add(Yard(CGRect(x: 100, y: 100, width: 600, height: 400)))
        editor.rename(bigger, "North")
        let north = try require(editor.titlePillRect(of: bigger))
        editor.beginEditing(yard)
        expectEqual(try laidOutField(editor).frame.minX, north.maxX + 4, "slid past the bigger one's")
        editor.endEditing()
        editor.transact { $0.delete([bigger]) }
        // A sign in it near the top: its pill is where the tab would be, which stands over it.
        var sign = ShapeRecord(Sign(CGRect(x: 104, y: 112, width: 100, height: 60)))
        sign[TitleProperty.self] = "Gate"
        editor.transact { $0.insert(sign) }
        editor.put([sign.id], in: yard)
        let pill = try require(editor.titlePillRect(of: sign.id))
        editor.beginEditing(yard)
        expectEqual(try laidOutField(editor).frame.maxY, pill.minY - 4, "over the pill")
        editor.endEditing()
        // Too narrow on screen for a tab: typed where one would start.
        let narrow = editor.add(Yard(CGRect(x: 900, y: 100, width: 40, height: 40)))
        expectEqual(editor.titlePillRect(of: narrow), nil)
        editor.beginEditing(narrow)
        expectEqual(try laidOutField(editor).frame.origin, CGPoint(x: 910, y: 91))
    },
    test("on a column its tab lies flat while its name is typed, the field over it, and turns down the edge once it's done") {
        let (editor, yard) = try yards(CGRect(x: 100, y: 100, width: 80, height: 400))
        let name = "Waiting on somebody else"
        editor.rename(yard, name)
        let turned = try require(editor.titlePillRect(of: yard))
        expect(turned.height > turned.width, "a column's, at rest")
        editor.beginEditing(yard)
        let flat = try require(editor.titlePillRect(of: yard))
        expectEqual(flat, CGRect(x: 110, y: 91, width: 66, height: 18), "flat, as long as the edge leaves it")
        let (typed, frame) = try laidOutField(editor)
        expectEqual(frame.origin, flat.origin)
        expect(typed.chipWidth > flat.width && frame.width >= typed.chipWidth, "and the field as long as the name, past the column's edge")
        editor.endEditing()
        expectEqual(editor.titlePillRect(of: yard), turned)
    },
    test("typed in a tab it wears the tab's colors and corners; in a pill, the pill's capsule") {
        let (editor, yard) = try yards(CGRect(x: 100, y: 100, width: 400, height: 300))
        editor.rename(yard, "North")
        editor.beginEditing(yard)
        let (tab, _) = try laidOutField(editor)
        let (signed, sign) = try signs()
        signed.beginEditing(sign)
        let (pill, _) = try laidOutField(signed)
        // A point 2 in from the chip's corner each way is in a tab's, radius 5, and out of a capsule's, radius 9.
        let inside = try color(of: tab, at: CGPoint(x: 4, y: 9)), corner = try color(of: tab, at: CGPoint(x: 2, y: 2))
        expect(inside.greenComponent > 0.5 && inside.redComponent < 0.2, "the tab's green: \(inside)")
        expect(corner.alphaComponent > 0.9, "a tab's corner: \(corner)")
        let clear = try color(of: pill, at: CGPoint(x: 2, y: 2))
        expect(clear.alphaComponent < 0.5, "a capsule's is clear there: \(clear)")
    },
    test("what's typed in a tab is in the ink its words are in, on the canvas's own appearance whatever the Mac's: dark on a light surface, light on a dark one, and again as the appearance turns") {
        let (editor, yard) = try yards(CGRect(x: 100, y: 100, width: 400, height: 300), surface: NSColor(name: nil) {
            $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.15, alpha: 1) : .white
        })
        editor.rename(yard, "WWWWWW")
        editor.beginEditing(yard)
        let (typed, _) = try laidOutField(editor)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        for (name, isDark) in [(NSAppearance.Name.aqua, false), (.darkAqua, true), (.aqua, false)] {
            let appearance = try require(NSAppearance(named: name))
            window.appearance = appearance
            window.contentView?.addSubview(typed)
            window.displayIfNeeded()
            let rep = try require(typed.bitmapImageRepForCachingDisplay(in: typed.bounds))
            appearance.performAsCurrentDrawingAppearance { typed.cacheDisplay(in: typed.bounds, to: rep) }
            // The words' middle, past the chip's padding: the share of it inked.
            var inked = 0, looked = 0
            for x in 8..<50 { for y in 5..<13 {
                let white = rep.colorAt(x: x * rep.pixelsWide / Int(typed.bounds.width), y: y * rep.pixelsHigh / Int(typed.bounds.height))?.usingColorSpace(.deviceGray)?.whiteComponent ?? 0.5
                looked += 1
                if isDark ? white > 0.7 : white < 0.4 { inked += 1 }
            } }
            expect(inked * 6 > looked, "\(isDark ? "light" : "dark") words: \(inked) of \(looked)")
        }
        typed.removeFromSuperview()
        window.close()
    },
    test("zoomed out to 30%, its title is a name plate just above its shape's left edge, as long as its words, with no cover, the words on it; a look's tint colors it; at 15% it is a bar with no words") {
        let (editor, sign) = try signs()
        editor.camera = Camera(origin: .zero, zoom: 0.3)
        expect(editor.drawsSkeleton(of: sign))
        expectEqual(editor.titleCover(of: sign), nil, "no cover on the shape")
        let plate = editor.camera.toView(try require(editor.titleRect(of: sign), "the plate is where its title is"))
        expect(abs(plate.minX - 30) < 0.01 && abs(plate.minY - 14.5) < 0.01 && abs(plate.maxY - 28.5) < 0.01 && plate.maxX < 88, "\(plate)")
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
        let thin = editor.camera.toView(try require(editor.titleRect(of: sign), "and so is the bar"))
        expect(abs(thin.minX - 15) < 0.01 && abs(thin.maxY - 13.5) < 0.01 && thin.height < 5, "\(thin)")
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
    test("a short shape's plate has its words with another close under it, as far as that one's plate leaves them room") {
        let (editor, sign) = try signs()
        editor.camera = Camera(origin: .zero, zoom: 0.3)
        // Tops 24 view points apart: the plate under it is 14 tall and 6.5 clear of its shape where that is selected. Then 18 apart.
        for (top, hasWords) in [(180.0, true), (160, false)] {
            let (next, other) = (ShapeRecord(Sign(CGRect(x: 100, y: top, width: 200, height: 120))), "Under it")
            editor.transact {
                $0.update(sign) { $0.box = CGRect(x: 100, y: 100, width: 200, height: 32); $0[TitleProperty.self] = "Short" }
                $0.insert(next)
                $0.update(next.id) { $0[TitleProperty.self] = other }
            }
            let drawn = renderBitmap(editor, size: CGSize(width: 200, height: 160))
            var words = 0
            for y in 16...27 { for x in 35...60 where pixel(drawn, at: CGPoint(x: x, y: y))[0] > 200 { words += 1 } }
            expectEqual(words > 10 && pixel(drawn, at: CGPoint(x: 32, y: 17))[0] < 120, hasWords, "\(top): \(words)")
            editor.transact { $0.delete([next.id]) }
        }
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
