import AppKit
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import Find
import Foundation
import Geometry
import Highlights
import Keyboard
import Neighbors
import Queries
import Selection
import SwiftUI
import TableOfContents
import TestKit
import Topology

// A board of the tests' own kinds, never a real vertical's: leaves (a white card with a name, and words on one line), rosters (a card of
// rows), wires (an arrow: black, bound at both ends, with a head), corrals (a region that holds shapes), pockets (a card that owns a board) and
// proxies (a small card that stands for a shape on another board, or for a row of it). Each is called what its caption says, for commands,
// queries, VoiceOver and the table of contents. Two lights follow the wires, as the shipped ones follow arrows.

/// A white card with words on one line, in a grid a test can find a character in (`rect(_:)`).
struct Leaf: BoxShapeProps {
    static let kind: ShapeKind = "leaf"
    static let properties = Properties<Leaf> {
        Property("frame", \.frame).required()
        Property("says", \.says)
    }
    var frame: CGRect
    var says: String

    init(_ frame: CGRect, says: String = "") {
        self.frame = frame
        self.says = says
    }
}

extension Leaf {
    init() { self.init(.zero) }

    /// Where characters `range` of what it says are, from its top left corner: 8 wide each, 16 tall.
    static func rect(_ range: Range<Int>) -> CGRect { CGRect(x: 10 + CGFloat(range.lowerBound) * 8, y: 12, width: CGFloat(range.count) * 8, height: 16) }
}

struct LeafDefinition {}
extension LeafDefinition: ShapeDefinition {
    /// White, with a black bar down the middle of each character, so ink over words is told from ink beside them.
    func render(_ shape: ShapeRecord<Leaf>, in context: RenderContext) {
        let cg = context.cg, frame = shape.frame
        cg.setFillColor(CGColor(gray: 1, alpha: 1))
        cg.fill(frame)
        cg.setFillColor(CGColor(gray: 0, alpha: 1))
        for (at, character) in shape.props.says.enumerated() where character != " " {
            let box = Leaf.rect(at..<at + 1).offsetBy(dx: frame.minX, dy: frame.minY)
            cg.fill(CGRect(x: box.midX - 1, y: box.minY, width: 2, height: box.height))
        }
    }
}

/// An arrow: a black line `width` wide from the right of one shape to the left of another, a head at its end, and two bars across it by its
/// start where it has them.
struct Wire: ShapeProps {
    static let kind: ShapeKind = "wire"
    static let properties = Properties<Wire> {
        Property("from", \.from)
        Property("to", \.to)
        Property("says", \.says)
        Property("bars", \.bars)
    }
    static let width: CGFloat = 4
    var from: ShapeID?
    var to: ShapeID?
    var says: String
    var bars = false

    init(from: ShapeID?, to: ShapeID?, says: String = "", bars: Bool = false) {
        self.from = from
        self.to = to
        self.says = says
        self.bars = bars
    }
}

extension Wire {
    init() { self.init(from: nil, to: nil) }
}

struct WireDefinition {}
extension WireDefinition: ShapeDefinition {
    @MainActor private func ends(_ shape: ShapeRecord<Wire>, _ context: ShapeContext) -> (CGPoint, CGPoint)? {
        guard let start = shape.props.from, let end = shape.props.to, let from = context.geometry(of: start)?.bounds, let to = context.geometry(of: end)?.bounds
        else { return nil }
        return (CGPoint(x: from.maxX, y: from.midY), CGPoint(x: to.minX, y: to.midY))
    }

    func geometry(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> ShapeGeometry {
        guard let (from, to) = ends(shape, context) else { return ShapeGeometry(outline: [], bounds: .zero, isClosed: false) }
        return ShapeGeometry(outline: [from, to], isClosed: false)
    }

    func render(_ shape: ShapeRecord<Wire>, in context: RenderContext) {
        context.cg.addPath(linePath(of: shape, in: context.shapes))
        context.cg.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.cg.setLineWidth(Wire.width)
        context.cg.strokePath()
    }
}

extension WireDefinition: StrokedShape {
    func lineWidth(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGFloat { Wire.width }

    func linePath(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGPath {
        let path = CGMutablePath()
        path.addPath(bodyPath(of: shape, in: context))
        path.addPath(endsPath(of: shape, in: context))
        return path
    }

    func bodyPath(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGPath {
        let path = CGMutablePath()
        if let (from, to) = ends(shape, context) { path.addLines(between: [from, to]) }
        return path
    }

    func endsPath(of shape: ShapeRecord<Wire>, in context: ShapeContext) -> CGPath {
        let path = CGMutablePath()
        guard let (from, to) = ends(shape, context) else { return path }
        path.addLines(between: [to + CGPoint(x: -10, y: -8), to, to + CGPoint(x: -10, y: 8)])
        if shape.props.bars { for out: CGFloat in [10, 16] { path.addLines(between: [from + CGPoint(x: out, y: -10), from + CGPoint(x: out, y: 10)]) } }
        return path
    }
}

extension WireDefinition: ShapeReferencing {
    func remappingReferences(of shape: ShapeRecord<Wire>, _ map: (ShapeID) -> ShapeID?, in _: ShapeContext) -> Wire? {
        Wire(from: shape.props.from.flatMap(map), to: shape.props.to.flatMap(map), says: shape.props.says, bars: shape.props.bars)
    }
}

/// A small card that stands for a shape, or for one row of it, as a reference does.
struct Proxy: BoxShapeProps {
    static let kind: ShapeKind = "proxy"
    static let properties = Properties<Proxy> {
        Property("frame", \.frame).required()
        Property("stands", \.stands)
        Property("row", \.row)
    }
    var frame: CGRect
    var stands: ShapeID?
    var row: PartID?

    init(_ frame: CGRect, stands: ShapeID? = nil, row: PartID? = nil) {
        self.frame = frame
        self.stands = stands
        self.row = row
    }
}

extension Proxy {
    init() { self.init(.zero) }
}

struct ProxyDefinition {}
extension ProxyDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Proxy>, in context: RenderContext) {
        context.cg.setFillColor(CGColor(gray: 1, alpha: 1))
        context.cg.fill(shape.frame)
    }
}

enum WireEdge {}
extension WireEdge: EdgeType {
    static let id: EdgeTypeID = "wire"
}

/// What a shape is called.
enum Caption {}
extension Caption: ShapeProperty {
    static let key: PropertyKey = "caption"
    static var defaultValue: String? { nil }
    static func isNone(_ value: String) -> Bool { value.allSatisfy(\.isWhitespace) }
}

private let fold: @Sendable (String) -> String? = { text in
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

/// The tests' kinds, what they are called, and the wires between them.
func leavesPlugin() -> Contributor {
    Contributor(id: "leaves") { registrar in
        registrar.shape(LeafDefinition()) { leaf in
            leaf.findableTexts("says", texts: { leaf, _ in leaf.props.says.isEmpty ? [] : [FindableText(field: "says", text: leaf.props.says)] },
                               rects: { _, _, ranges, _ in ranges.map { [Leaf.rect($0)] } })
        }
        registrar.shape(WireDefinition()) { wire in
            wire.accessibility { shape, _ in AccessibleTraits(value: shape.props.says) }
            wire.findableTexts("says", texts: { wire, _ in wire.props.says.isEmpty ? [] : [FindableText(field: "says", text: wire.props.says)] },
                               rects: { _, _, ranges, _ in ranges.map { [Leaf.rect($0)] } })
        }
        registrar.shape(ProxyDefinition()) { proxy in
            proxy.standsIn { shape, _ in
                guard let stands = shape.props.stands else { return nil }
                return shape.props.row.map { .row(stands, $0) } ?? .shapes([stands])
            }
        }
        let wire = WireEdge.id.rawValue, standing = StandingEdge.id.rawValue
        registrar.neighborLight("Wired To", color: .systemGreen, direction: .downstream, query: { ":edge-from(\($0), \(wire)|\(standing)), :end-of(\($0), \(wire))" },
                                between: { ":starts-at(\($0), \(wire))" })
        registrar.neighborLight("Wired From", color: .systemPurple, keys: .option, direction: .upstream, query: {
            ":edge-to(\($0), \(wire)), :edge-to(\($0), \(standing)):as-drawn(:edge-from(*, \(wire)), :not(:edge-to(*, \(wire)))), :start-of(\($0), \(wire))"
        }, between: { ":ends-at(\($0), \(wire))" })
        registrar.edgeType(WireEdge.self)
        registrar.edges(Wire.self) { record, _, sink in
            guard let wire = record.props as? Wire, let from = wire.from, let to = wire.to else { return }
            sink.emit(WireEdge.id, from: from, to: to)
        }
        registrar.declare(Caption.self)
        registrar.optInEveryShape(to: Caption.self, where: { _ in true })
        registrar.forShapes(holding: Caption.self) { captioned in
            captioned.accessibility { record, _ in AccessibleTraits(name: record[Caption.self]) }
        }
        registrar.contentsRow(Leaf.self) { leaf in ContentsLabel(leaf[Caption.self] ?? "") }
        registrar.contentsRow(Roster.self) { roster in ContentsLabel(roster[Caption.self] ?? "") }
        registrar.contentsRow(Pocket.self) { pocket in ContentsLabel(pocket[Caption.self] ?? "") }
        registrar.queryNames(attribute: Caption.key.rawValue, source: { _, _ in .named }, named: { $0[Caption.self].flatMap(fold) }, derived: { _, _ in nil },
                             fold: fold)
        registrar.drawNames(name: { record, _ in record[Caption.self].flatMap(fold) }, namingProperty: { _, _ in Caption.key.rawValue },
                            isDerived: { _, _ in false }, fold: fold)
    }
}

let view = CGSize(width: 1000, height: 700)

/// An editor of `file` in a view 1000 × 700, with the highlights: `reducesMotion` in place of the system's own word.
@MainActor func highlightHarness(_ file: CanvasFile, reducesMotion: Bool = false, more: [any CanvasPlugin] = []) throws -> EditorHarness {
    let h = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), RostersPlugin(), CorralsPlugin(), PocketsPlugin(),
                                        TableOfContentsPlugin(), leavesPlugin(), DrawPlugin(), AutomationPlugin(), QueriesPlugin(),
                                        FindPlugin(),
                                        NeighborsPlugin(reach: ReachSettings(reducesMotion: { true })),
                                        HighlightsPlugin(settings: HighlightSettings(reducesMotion: { reducesMotion }))] + more, file: file)
    h.editor.viewportDidResize(to: view)
    return h
}

// MARK: Records

func named(_ record: AnyShapeRecord, _ name: String) -> AnyShapeRecord {
    var record = record
    record[Caption.self] = name
    return record
}

/// A leaf 200 × 100 called `name`, its corner at `origin`.
func leaf(_ name: String, at origin: CGPoint, says: String = "", id: ShapeID = ShapeID(), size: CGSize = CGSize(width: 200, height: 100)) -> AnyShapeRecord {
    named(AnyShapeRecord(ShapeRecord(id: id, Leaf(CGRect(origin: origin, size: size), says: says))), name)
}

/// A roster 200 wide called `name`, a row for each of `rows`.
func roster(_ name: String, at origin: CGPoint, rows: [String], id: ShapeID = ShapeID()) -> AnyShapeRecord {
    let frame = CGRect(origin: origin, size: CGSize(width: 200, height: Roster.head + CGFloat(rows.count) * Roster.rowHeight + 10))
    return named(AnyShapeRecord(ShapeRecord(id: id, Roster(frame, rows: rows.map { RosterRow(name: $0) }))), name)
}

func wire(_ from: ShapeID, _ to: ShapeID, says: String = "", bars: Bool = false, id: ShapeID = ShapeID()) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Wire(from: from, to: to, says: says, bars: bars)))
}

/// A proxy 100 × 40 for a shape, or a row of it.
func proxy(for shape: ShapeID, row: PartID? = nil, at origin: CGPoint, id: ShapeID = ShapeID()) -> AnyShapeRecord {
    AnyShapeRecord(ShapeRecord(id: id, Proxy(CGRect(origin: origin, size: CGSize(width: 100, height: 40)), stands: shape, row: row)))
}

/// A card 100 × 60 called `name` that owns a board.
func pocket(_ name: String, at origin: CGPoint, id: ShapeID) -> AnyShapeRecord {
    named(AnyShapeRecord(ShapeRecord(id: id, Pocket(CGRect(origin: origin, size: CGSize(width: 100, height: 60))))), name)
}

/// Three leaves far apart, the first in view from the start: "here" at (400, 300), "far" at (4000, 300) and "low" at (400, 3000).
struct Apart {
    let here = ShapeID(), far = ShapeID(), low = ShapeID()

    var records: [AnyShapeRecord] {
        [leaf("here", at: CGPoint(x: 400, y: 300), id: here), leaf("far", at: CGPoint(x: 4000, y: 300), id: far),
         leaf("low", at: CGPoint(x: 400, y: 3000), id: low)]
    }

    var file: CanvasFile { CanvasFile(root: CanvasDocument(shapes: records)) }
}

/// `payments` on a board of its own, with what is wired to it on three others and beside it.
///
/// The top board: the cards of the three, a proxy of payments and `audit`, wired to that. Data: payments, `orders` wired to it, and `ledger` it
/// is wired to. Billing: `charge` and `refund`, each wired to a proxy of payments there; and `retry`, wired to `charge`. Mail: `receipt`, wired to
/// a proxy of `charge`.
struct Town {
    let data = ShapeID(), billing = ShapeID(), mail = ShapeID()
    let payments = ShapeID(), orders = ShapeID(), ledger = ShapeID(), audit = ShapeID()
    let charge = ShapeID(), refund = ShapeID(), retry = ShapeID(), receipt = ShapeID()
    let onTop = ShapeID(), onBilling = ShapeID(), onMail = ShapeID()

    var file: CanvasFile {
        CanvasFile(root: CanvasDocument(shapes: [
            pocket("Data", at: CGPoint(x: 100, y: 100), id: data), pocket("Billing", at: CGPoint(x: 400, y: 100), id: billing), pocket("Mail", at: CGPoint(x: 700, y: 100), id: mail),
            proxy(for: payments, at: CGPoint(x: 600, y: 400), id: onTop), leaf("audit", at: CGPoint(x: 200, y: 400), id: audit), wire(audit, onTop),
        ]), children: [
            data: CanvasDocument(shapes: [
                leaf("payments", at: CGPoint(x: 400, y: 300), id: payments), leaf("orders", at: CGPoint(x: 100, y: 300), id: orders),
                leaf("ledger", at: CGPoint(x: 700, y: 300), id: ledger), wire(orders, payments), wire(payments, ledger),
            ]),
            billing: CanvasDocument(shapes: [
                leaf("charge", at: CGPoint(x: 3000, y: 0), id: charge), leaf("refund", at: CGPoint(x: 3000, y: 200), id: refund), leaf("retry", at: CGPoint(x: 2700, y: 0), id: retry),
                proxy(for: payments, at: CGPoint(x: 3400, y: 100), id: onBilling), wire(charge, onBilling), wire(refund, onBilling), wire(retry, charge),
            ]),
            mail: CanvasDocument(shapes: [
                leaf("receipt", at: .zero, id: receipt), proxy(for: charge, at: CGPoint(x: 400, y: 0), id: onMail), wire(receipt, onMail),
            ]),
        ])
    }
}

// MARK: What shows

extension EditorHarness {
    var highlights: HighlightState { editor.highlights! }

    @discardableResult
    func show(_ shapes: ShapeID..., say words: String? = nil) -> HighlightState.Outcome {
        highlights.show(Highlight(shapes.map { HighlightTarget($0) }, words: words))
    }

    @discardableResult
    func show(_ target: HighlightTarget, say words: String? = nil) -> HighlightState.Outcome { highlights.show(Highlight([target], words: words)) }

    /// The shapes pointed at now.
    var shown: [ShapeID]? { highlights.current?.targets.map(\.shape) }

    /// The row of a roster called `name`.
    func row(_ name: String, of roster: ShapeID) throws -> HighlightTarget {
        let rows = try require(editor.shape(inFile: roster)?.typed(as: Roster.self)).props.rows
        return HighlightTarget(roster, .row(try require(rows.first { $0.name == name }).id))
    }

    /// Until what a highlight leads to is lit on the board shown.
    func settle() {
        let editor = editor
        play(1200)
        try? awaitResult { await editor.reach?.landed() }
        play(300)
    }

    /// Where a shape is in the view.
    func inView(_ id: ShapeID) throws -> CGRect { editor.camera.toView(try require(editor.shapeContext.geometry(of: id)).bounds) }

    /// In steps of a frame, as the view draws.
    func play(_ ms: Int) {
        for _ in 0..<ms / 16 { wait(16) }
        wait(ms % 16)
    }
}

/// Counts what the editor asks of its view.
@MainActor final class Redraws: CanvasEditorDelegate {
    var count = 0
    func editorNeedsDisplay(_ editor: CanvasEditor) { count += 1 }
    func editorCursorDidChange(_ editor: CanvasEditor) {}
    func editorEditingDidChange(_ editor: CanvasEditor) {}
}
