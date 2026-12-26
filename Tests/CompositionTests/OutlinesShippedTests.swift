import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Frames
import Geometry
import LanguageModels
import Mentions
import References
import Selection
import ShippedTesting
import StickyNotes
import Subboards
import TestKit
import Types
import Validation

// Outlines as shipped: the selection's, a hover's and the hint stand off every closed shape's edge by
// the same 4 view points, whatever its kind, its rounded corners growing with it; an arrow's is its
// own line. These editors are the app's (no harness, which draws on the edge), so what's held here is
// what the app draws. Validation's ring round an arrow with a pill or words in its line, too.

@MainActor private func expectBox(_ box: CGRect, _ expected: CGRect, _ message: String) {
    for (actual, wanted) in [(box.minX, expected.minX), (box.minY, expected.minY), (box.width, expected.width), (box.height, expected.height)] {
        expect(abs(actual - wanted) < 0.01, "\(message): \(box), not \(expected)")
    }
}

@MainActor let outlinesShippedTests = Suite("Outlines, as shipped", [
    test("every shipped box kind's outline stands 4 points off its edge, its corners concentric with its own, grown directly; an arrow's is its own line") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        expectEqual(editor.outlineGap, 4, "what ships")
        // Each kind, with the radius its corners are rounded by (PaperStyle's, FrameStyle's,
        // SubboardStyle's and a pill's, half its height).
        let kinds: [(name: String, id: ShapeID, radius: CGFloat)] = [
            ("note", editor.add(StickyNote(frame: CGRect(x: 100, y: 100, width: 200, height: 200), text: "Milk")), 1.5),
            ("frame", editor.add(Frame(frame: CGRect(x: 400, y: 100, width: 300, height: 200))), 12),
            ("subboard", editor.add(Subboard(frame: CGRect(x: 400, y: 400, width: 240, height: 160))), 10),
            ("reference", editor.add(Reference(frame: CGRect(x: 700, y: 400, width: 160, height: 32))), 16),
        ]
        let arrow = editor.add(Arrow(start: .free(CGPoint(x: 800, y: 100)), end: .free(CGPoint(x: 1000, y: 300)), bend: 0))
        // The canvas draws every one of them outlined, as ⌘A has them.
        editor.selectedShapeIDs = kinds.map(\.id) + [arrow]
        _ = renderBitmap(editor, size: CGSize(width: 1200, height: 700))
        let unit = CGFloat(0.5).squareRoot()
        for (name, id, radius) in kinds {
            let record = try require(editor.document[id])
            let frame = try require(record.box)
            let ring = try require(editor.outlinePath(of: record))
            expectBox(ring.boundingBoxOfPath, frame.insetBy(dx: -4, dy: -4), "the \(name), 4 out")
            // On the diagonal from the corner arc's center toward the corner, the ring is radius + 4 from
            // it: 3.5 along is inside, 4.5 is outside.
            let center = CGPoint(x: frame.minX + radius, y: frame.minY + radius)
            func along(_ distance: CGFloat) -> CGPoint { CGPoint(x: center.x - distance * unit, y: center.y - distance * unit) }
            expect(ring.contains(along(radius + 3.5)) && !ring.contains(along(radius + 4.5)), "the \(name)'s corner is the shape's, 4 further round")
        }
        let line = try require(editor.document[arrow])
        let own = try require(editor.registry.indicatorPath(of: line, in: editor.shapeContext))
        expectBox(try require(editor.outlinePath(of: line)).boundingBoxOfPath, own.boundingBoxOfPath, "the arrow's, on its own path")
        #if DEBUG
        expectEqual(editor.outlinesGrownByArithmetic, 0, "each kind's outline is a rounded rect, which the core grows directly")
        #endif
    },
    test("an arrow's ring goes once round what is in its line, red or orange, a relationship's pill, its words or both, at any zoom") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), pasteboard: pasteboard, model: ScriptedLanguageModel())
        // A job runs from a person to a company, all three out of view.
        let named = #"{"type": "object", "properties": {"name": {"type": "string"}}}"#
        @MainActor func type(_ title: String, _ x: CGFloat, id: ShapeID = ShapeID()) -> ShapeID {
            editor.addTypeNote(named, title: title, frame: CGRect(x: x, y: 4_000, width: 200, height: 200), id: id)
        }
        // A type's color is its id's: this one's is green, nothing like a ring.
        let person = type("Person", 4_000), job = type("Employment", 4_400, id: rowsTypeID(98)), company = type("Company", 4_800)
        editor.transact { $0.update(job) { $0[RelationshipProperty.self] = true } }
        editor.galleryArrow(person, job)
        editor.galleryArrow(job, company)
        // Arrows bent far enough over that their rings follow them at 30% too, clear of each other, each with what is wrong
        // with it: one that ends at a person is a misfit, an error; one whose ends are free, or whose words only look like a
        // mention, is a warning.
        @MainActor func arrow(_ y: CGFloat, from start: ArrowTerminal? = nil, to end: ArrowTerminal? = nil, bend: CGFloat = 150, text: MentionText = "", is type: ShapeID? = nil) -> ShapeID {
            var record = ShapeRecord(id: ShapeID(), Arrow(start: start ?? .free(CGPoint(x: 100, y: y)), end: end ?? .free(CGPoint(x: 500, y: y)), bend: bend, text: text))
            if let type { record[IsAProperty.self] = [TypeLink(type)] }
            let inserted = AnyShapeRecord(record)
            editor.transact { $0.insert(inserted) }
            return inserted.id
        }
        @MainActor func bound(_ note: ShapeID) -> ArrowTerminal {
            .bound(ArrowBinding(shapeID: note, normalizedAnchor: CGPoint(x: 0.5, y: 0.5), isPrecise: false, isExact: false))
        }
        let ann = editor.instance(of: [person], at: CGPoint(x: 40, y: 500)), bo = editor.instance(of: [person], at: CGPoint(x: 700, y: 500))
        let arrows: [(what: String, id: ShapeID, severity: Severity)] = [
            ("a pill, red", arrow(0, from: bound(ann), to: bound(bo), bend: 250, is: job), .error),
            ("a pill, orange", arrow(100, is: job), .warning),
            ("a pill and words", arrow(220, text: "since May", is: job), .warning),
            ("words", arrow(340, text: MentionText(stored: "see @[Ann](shape:12)")), .warning),
        ]
        editor.selection = nil
        for (what, id, severity) in arrows {
            expectEqual(editor.validation?.result(for: id)?.worst, severity, "\(what): \(editor.validation?.result(for: id)?.issues.map(\.message) ?? [])")
            let label = try require(editor.arrowLabelFrame(of: id), "\(what) has a label")
            for zoom: CGFloat in [0.3, 1, 2] {
                // The label in the middle of a view of its own.
                editor.camera = Camera(origin: CGPoint(x: label.midX - 300 / zoom, y: label.midY - 60 / zoom), zoom: zoom)
                let rep = renderBitmap(editor, size: CGSize(width: 600, height: 120)), box = editor.camera.toView(label)
                @MainActor func isRing(_ x: CGFloat, _ y: CGFloat) -> Bool {
                    let p = pixel(rep, at: CGPoint(x: x, y: y))
                    return p[0] > 240 && p[2] < 90 && (severity == .error ? p[1] < 90 : (120..<170).contains(p[1]))
                }
                // Zoomed out the ring's inner line met itself, over the capsule that stands for the pill.
                guard zoom >= 1 else {
                    expect((-5 ... -1).contains { isRing(box.midX, box.minY + CGFloat($0)) }, "\(what) at \(zoom): the ring over it")
                    expect(!isRing(box.midX, box.midY), "\(what) at \(zoom): and none across what is in the line: \(pixel(rep, at: CGPoint(x: box.midX, y: box.midY)))")
                    continue
                }
                // Down through the label at its middle and either side: the ring's line, 2 wide, is 3 out of it, above and
                // below. The line there was as far in, over the padding round the pill, isn't there.
                for x in [box.midX - 20, box.midX, box.midX + 20] {
                    expect(isRing(x, box.minY - 3) && isRing(x, box.maxY + 2), "\(what) at \(zoom): the ring round it, at \(x)")
                    expect(!isRing(x, box.minY + 2) && !isRing(x, box.maxY - 3), "\(what) at \(zoom): and none inside it, at \(x)")
                }
            }
        }
    },
])
