import Adornments
import Canvas
import CanvasRPC
import CoreGraphics
import DrawScript
import Foundation
import Queries
import Topology

// `canvas measure` of a document: how big each node would be drawn, how wide a pill for each node an edge reaches would be
// where it would sit, and which edges the app would refuse, by key, for a render layer that lays a document out before it
// applies it. Each node is a shape statement named by an id picked for it, written with every property the document gives
// it (so a type's schema, a note's `is` by key and its values, and the ends between them size it as a draw does), measured
// by `measure`'s own drawing on a board of its own; nothing is placed and no board is touched. It also says which edges the app
// draws as the halves of one line through a node (a relationship type's two ends: `DrawLines`), so a layout sees that arc.

/// What a document's measure answers.
public struct DocumentMeasure: Encodable, Sendable {
    struct Node: Encodable, Sendable {
        /// Width and height, world units: the room it takes once drawn.
        let size: [CGFloat]
        /// How far its title's pill and chips reach above it, at 100% (0 for none).
        let above: CGFloat
        /// How wide it must be for its title (a pill, or a tab on its edge) and chips to show whole (0 for none).
        let titleWidth: CGFloat
        /// The middle of each of its rows an edge names, from the top of its room, by the name the edge writes; nil for none.
        var rows: [String: CGFloat]?
        /// Where an arrow to it as a whole meets it; nil where it has no place of its own for one, and is met at the middle of a side.
        let level: Level?
    }

    /// The place at a node's left and right where an arrow to it as a whole comes in, as arrows read it (`ShapeGeometry.entries`): the
    /// line a class has over its methods, a table's first row.
    struct Level: Encodable, Sendable {
        /// Its middle, from the top of the node's room.
        let y: CGFloat
        /// Whether every arrow to the node as a whole is drawn level; else one is only where its other end is at a row, a pill or a
        /// node of which that is true.
        let always: Bool

        init?(_ geometry: ShapeGeometry?, in room: CGRect?) {
            guard let geometry, let room, let side = geometry.entries.first(where: { $0.normal.y == 0 }) else { return nil }
            (y, always) = (side.point.y - room.minY, geometry.line != nil || geometry.isMetLevel)
        }
    }

    struct Pill: Encodable, Sendable {
        /// The key of the node it stands for.
        let target: String
        /// The row of it the pill stands for, where the app makes a pill for a row of its own; nil for the node.
        let row: String?
        /// The key of the node holding the pill (a frame, or a node that holds a board): `place.pill.in`, else the board it is
        /// on; for an edge that says no pill, what holds the other end. Nil for the top of the drawing's board.
        let from: String?
        /// The room it takes: what `place.pill.at` is the top-left of.
        let size: [CGFloat]
    }

    struct RefusedEdge: Encodable, Sendable {
        let edge: Int
        let from: String
        let to: String
        let refused: DocumentError.Refusal
    }

    /// Two edges the app draws as one line through a node, one arc from the far end of the first through the node's middle to the
    /// far end of the second, where both are drawn as arrows into the node itself (an edge through a pill that stands for the node
    /// is no half of it).
    struct Line: Encodable, Sendable {
        /// The key of the node the line runs through.
        let through: String
        /// The two edges, by place in the document's list: the one into the node, then the one out of it.
        let edges: [Int]
    }

    let nodes: [String: Node]
    let pills: [Pill]
    let edges: [RefusedEdge]
    /// The lines through a node, in the order the document's edges first reach each node; nil for none.
    let lines: [Line]?
    let constants: MeasureResult.Constants
    let warnings: [String]?
    /// How alike the two notes of each link are, when asked for (`canvas measure --tightness`, `DocumentTightness`); nil: not asked.
    /// Set by the command, which asks the embedding model: Draw knows no model.
    public var tightness: DocumentTightness?
}

/// Measures `text`, a graph document, over `registry`'s kinds; `editor`, the open file, if any, whose types and names a
/// value's title finds (a key names a node of the document). `target` is the board it will be drawn on as `apply`'s `--on`
/// names it; left out, where the open file's drawing of that name was drawn, else the root: a pill says where its shape is
/// from there. Refused as `apply` refuses a document it can't read.
@MainActor
public func measure(document text: String, on target: String? = nil, program: String, in registry: Registry,
                    namesBeyond editor: CanvasEditor?) throws(DocumentError) -> DocumentMeasure {
    let document = try DrawDocument(parsing: text, registry: registry)
    // The board the drawing goes on, as apply puts it, and the names of what holds that board, outermost first, which every
    // place a pill there says starts from; the ones among them that own a board.
    var top: BoardID = .root
    if let editor {
        if let target {
            top = try DocumentRun.board(named: target, in: editor, program: program)
        } else if let name = document.drawing, let record = registry.drawRecording?.read(name, editor.file),
                  let recorded = BoardID(recorded: record.board), editor.canShow(recorded) {
            top = recorded
        }
    }
    var prefix: [String] = [], prefixOpening: Set<Int> = []
    if let editor, let owner = top.owner {
        for id in Drawing.containers(above: owner, in: editor).reversed() + [owner] {
            guard let record = editor.file.record(id) else { continue }
            let name = registry.drawNaming?.name(record, registry) ?? registry.label(of: record.kind).name
            prefix.append(name)
            if registry.boardOwningKinds.contains(record.kind) { prefixOpening.insert(prefix.count - 1) }
        }
    }
    var ids: [String: ShapeID] = [:]
    for node in document.nodes { ids[node.key] = ShapeID() }
    let reserved = Set(ids.values)

    // Every node, with what it is; then every edge, laid out with them (an end gives the notes of its types a row).
    var lines: [String] = [], about: [DocumentRun.Subject] = []
    for node in document.nodes {
        var line = "\(node.kind.rawValue) \(ShapeName.idMark)\(ids[node.key]!)"
        let vocabulary = KindVocabulary(node.kind, in: registry)
        for (key, value) in node.props.sorted(by: { $0.key < $1.key }) {
            if key == LanguageKey.title.rawValue || key == vocabulary.namingProperty {
                if let title = value.stringValue { line += " \(LanguageKey.title.rawValue): \(DrawDocument.quotedLiteral(title))" }
                continue
            }
            if key == LanguageKey.size.rawValue {
                line += " \(key): \(value.stringValue ?? value.compactText)"
                continue
            }
            let takesText: Bool = if case .string? = vocabulary.schema.shape(of: key) { true } else { false }
            line += " \(key): \(DrawDocument.literal(value, takesText: takesText))"
        }
        // The size it is drawn at, where the document says one, as `apply` draws it: what a card shown inside a pill follows.
        if let size = node.place?.size, node.props[LanguageKey.size.rawValue] == nil {
            line += " \(LanguageKey.size.rawValue): \(KindSchema.number(Double(size.width)))x\(KindSchema.number(Double(size.height)))"
        }
        lines.append(line)
        about.append(.node(node.key))
    }
    let edgeKind = registry.drawEdging.flatMap { $0.kind(registry) }
    let edgeVocabulary = edgeKind.map { KindVocabulary($0, in: registry) }
    // The edges that can change a node's size or join a line: those drawn between two nodes (through no pill), and every
    // edge that is a statement about its ends (a type's row), each written once.
    var written: Set<String> = []
    for edge in document.edges where edge.pill == nil || registry.drawEdgeIdentityKeys.contains(where: { edge.props[$0] != nil }) {
        func end(_ key: String, _ row: String?) -> String {
            "\(ShapeName.idMark)\(ids[key]!)" + (row.map(ShapeName.writtenRow) ?? "")
        }
        var line = "\(Keyword.edge.rawValue) \(end(edge.from, edge.fromRow)) -> \(end(edge.to, edge.toRow))"
        for (key, value) in edge.props.sorted(by: { $0.key < $1.key }) {
            let takesText: Bool = if case .string? = edgeVocabulary?.schema.shape(of: key) { true } else { false }
            line += " \(key): \(DrawDocument.literal(value, takesText: takesText))"
        }
        guard written.insert(line).inserted else { continue }
        lines.append(line)
        about.append(.edge(edge.index))
    }
    let options = DrawOptions(reserved: reserved, keys: ids, program: true)
    func run() throws(DrawError) -> (result: MeasureResult, drawing: Drawing, scratch: CanvasEditor) {
        try Draw.measured(script: lines.joined(separator: "\n"), program: program, options: options, in: registry, namesBeyond: editor)
    }
    let measured: (result: MeasureResult, drawing: Drawing, scratch: CanvasEditor)
    do throws(DrawError) {
        do throws(DrawError) {
            measured = try run()
        } catch {
            // An edge at a row its node doesn't have is one the app would refuse, said below: measured without it.
            let unrowed = Set((error.errors.isEmpty ? [error] : error.errors).compactMap { problem -> Int? in
                guard problem.reason == ScriptError.Reason.unknownRow.rawValue, let line = problem.line, line >= 1, line <= about.count,
                      case .edge = about[line - 1] else { return nil }
                return line - 1
            })
            guard !unrowed.isEmpty else { throw error }
            lines = lines.enumerated().filter { !unrowed.contains($0.offset) }.map(\.element)
            about = about.enumerated().filter { !unrowed.contains($0.offset) }.map(\.element)
            measured = try run()
        }
    } catch {
        let keyOf = keys(of: ids)
        throw DocumentError((error.errors.isEmpty ? [error] : error.errors).map { problem in
            var key: String?, index: Int?
            if let line = problem.line, line >= 1, line <= about.count {
                switch about[line - 1] {
                case .node(let found): key = found
                case .edge(let found): index = found
                }
            }
            return DocumentError.Refusal(key: key, edge: index, reason: problem.reason, message: keyed(problem.message, keyOf),
                                         hint: problem.hint.map { keyed($0, keyOf) }, column: problem.column, length: problem.length)
        })
    }
    let (result, drawing, scratch) = measured

    // The document's shapes on the scratch board, so what they show of each other reads them: a node's type chips name the
    // document's own types (not a type the board lacks, "Deleted"), as wide as they are drawn.
    let nodeRecords = drawing.items.compactMap { item -> AnyShapeRecord? in
        guard item.statement.line >= 1, item.statement.line <= document.nodes.count, case .node = about[item.statement.line - 1] else { return nil }
        return item.record
    }
    scratch.transact("Measure") { transaction in for record in nodeRecords { transaction.insert(record) } }

    var nodes: [String: DocumentMeasure.Node] = [:], geometries: [String: ShapeGeometry] = [:]
    for item in drawing.items {
        guard item.statement.line >= 1, item.statement.line <= document.nodes.count,
              case .node(let key) = about[item.statement.line - 1] else { continue }
        var record = item.record
        record.box = CGRect(origin: .zero, size: item.room)
        geometries[key] = scratch.shapeContext.geometry(of: record.id)
        nodes[key] = DocumentMeasure.Node(size: [item.room.width, item.room.height], above: scratch.adornmentExtent(of: record),
                                          titleWidth: scratch.adornmentLeastWidth(of: record),
                                          level: DocumentMeasure.Level(geometries[key], in: scratch.shapeContext.frame(of: record.id)))
    }

    // The rows the edges name, each found on its node's record as `draw` finds one, and where the node draws it.
    let fold: (String) -> String? = { registry.drawNaming?.fold($0) ?? $0 }
    let records = Dictionary(uniqueKeysWithValues: drawing.items.compactMap { item -> (String, AnyShapeRecord)? in
        guard item.statement.line >= 1, item.statement.line <= document.nodes.count, case .node(let key) = about[item.statement.line - 1] else { return nil }
        return (key, item.record)
    })
    var parts: [String: [PartName]?] = [:]
    func part(_ row: String, of key: String) throws(DrawError) -> PartName {
        guard let record = records[key] else { throw DrawError("\(quoted(key)) has no rows", reason: ScriptError.Reason.unknownRow.rawValue) }
        if parts[key] == nil { parts[key] = .some(registry.parts(of: record)) }
        guard let found = parts[key]! else {
            throw DrawError("\(quoted(key)) is \(indefinite(record.kind)), which has no rows", reason: ScriptError.Reason.unknownRow.rawValue,
                            hint: "name a row of a shape that has them, as \"orders\".customer_id")
        }
        return try Drawing.row(named: row, among: found, said: quoted(key), fold: fold)
    }
    for edge in document.edges {
        for (key, row) in [(edge.from, edge.fromRow), (edge.to, edge.toRow)] {
            guard let row, nodes[key]?.rows?[row] == nil, let found = try? part(row, of: key), let record = records[key] else { continue }
            guard let frame = geometries[key]?.parts.frame(found.id), let room = scratch.shapeContext.frame(of: record.id) else { continue }
            if nodes[key]?.rows == nil { nodes[key]?.rows = [:] }
            nodes[key]?.rows?[row] = frame.rect.midY - room.minY
        }
    }

    // Where each node is: the board it is on (the top, or a node that holds a board), and its containers' titles, outermost first.
    let naming = registry.drawNaming
    func title(_ key: String) -> String? {
        guard let node = document.node(key), let text = node.props[LanguageKey.title.rawValue]?.stringValue else { return nil }
        return naming?.fold(text) ?? text
    }
    // A container a pill's place names: a node, or one of a person's own that the file has round a shape of the drawing.
    enum Holder: Equatable { case node(String), theirs(ShapeID) }
    let known = editor.flatMap { editor in document.drawing.flatMap { registry.drawRecording?.read($0, editor.file)?.idsByKey } } ?? [:]
    let drawn = Set(known.values), kept = Set(document.nodes.compactMap { known[$0.key] })
    func board(of key: String) -> BoardID? { document.board(key, in: registry).map { known[$0].map(BoardID.init(owner:)) } ?? top }
    let company = editor.map { DrawCompany(document, ids: known, drawn: drawn, in: $0.file, registry: registry, board: board(of:)) }
    /// A person's containers round a node's shape in the file, outermost first, inside what the drawing has it in: they stay round
    /// it, whichever frames of the drawing's come or go, but for one that stays where it is as the document takes the node elsewhere.
    func theirs(round key: String) -> [ShapeID] {
        guard let editor, let company, let id = known[key], let node = document.node(key), let board = board(of: key),
              editor.file.board(containing: id) == board else { return [] }
        let above = editor.file[board].containers(of: id, containingKinds: registry.containingKinds), inside = above.prefix { !kept.contains($0) }
        let into = DrawCompany.place(of: node, in: document, registry: registry).container, holder = above.dropFirst(inside.count).first
        let isThere = into.map { known[$0] != nil && known[$0] == holder } ?? (holder == nil)
        return inside.filter { !drawn.contains($0) }.prefix { isThere || company.goes[$0] != nil }.reversed()
    }
    /// What holds a node, outermost first.
    func chain(above key: String) -> [Holder] {
        var holders: [Holder] = [], at = key
        while let node = document.node(at) {
            holders = theirs(round: at).map(Holder.theirs) + holders
            guard let up = node.container else { break }
            holders.insert(.node(up), at: 0)
            at = up
        }
        return holders
    }

    // A pill for each end of an edge that a pill can stand for, sized where it would sit: in the container of the other end.
    let standIns = registry.standIns
    var pillKinds: [ShapeKind: ShapeKind?] = [:]
    func pillKind(of kind: ShapeKind) -> ShapeKind? {
        if let known = pillKinds[kind] { return known }
        let found = registry.placement(for: kind).flatMap { placement -> ShapeKind? in
            let blank = placement.shape(at: .zero)
            return standIns.makers.first { maker in
                var probe = blank
                return standIns.fulfil(maker, &probe)
            }
        }
        pillKinds[kind] = .some(found)
        return found
    }
    var pills: [DocumentMeasure.Pill] = [], seen: [[String]: Bool] = [:]
    /// The pill for `far` (and `row` of it, where the app makes one for the row) held by `from`, `size` large where it shows
    /// what it stands for, once for each. False where nothing shows `far` that large: a pill for a row, or one of a kind with
    /// no such look.
    @discardableResult
    func pill(for far: String, row: String?, from: String?, size: CGSize?) -> Bool {
        guard let node = document.node(far), let kind = pillKind(of: node.kind) else { return true }
        var own: (name: String, part: PartID)?
        if let row, standIns.makesRows(kind), let found = try? part(row, of: far), found.standsAlone { own = (row, found.id) }
        let question = [far, own?.name ?? "", from ?? "", size.map { "\($0.width) \($0.height)" } ?? ""]
        if let shown = seen[question] { return shown }
        seen[question] = true
        var label = title(far) ?? records[far].map(registry.drawLabel) ?? far
        if let own, let found = try? part(own.name, of: far) { label = found.name(in: label) }
        let made = own.map { standIns.make(kind, standingFor: ShapeID(), row: $0.part, label: label) } ?? standIns.make(kind, standingFor: ShapeID(), label: label)
        guard var record = made, record.box != nil else { return true }
        // Each container by the name a path calls it in the drawn pill (its title, else what its kind is called: an untitled
        // frame is "Frame" and an untitled subboard "Untitled Subboard", as the app says them, not their keys), from the board the
        // drawing goes on. Two containers called alike are still two:
        // `shared` says how many of the first the pill and the shape it stands for have in common, by key.
        let name = { (key: String) -> String in
            title(key) ?? document.node(key).map { registry.queryBoardPlaceholder(of: $0.kind) ?? registry.label(of: $0.kind).name } ?? key
        }
        let called = { (holder: Holder) -> String in
            switch holder {
            case .node(let key): name(key)
            case .theirs(let id): editor?.file.record(id).map { naming?.name($0, registry) ?? registry.label(of: $0.kind).name } ?? ""
            }
        }
        let owning = { (holder: Holder) -> Bool in
            guard case .node(let key) = holder, let node = document.node(key) else { return false }
            return registry.boardOwningKinds.contains(node.kind)
        }
        let shapeChain = chain(above: far), seatChain = from.map { chain(above: $0) + [.node($0)] } ?? []
        // A pill for a row says the shape the row is in last.
        let shape = prefix + shapeChain.map(called) + (own == nil ? [] : [name(far)]), seat = prefix + seatChain.map(called)
        var opening = StandInOpening(shape: prefixOpening, seat: prefixOpening)
        for (index, holder) in shapeChain.enumerated() where owning(holder) { opening.shape.insert(prefix.count + index) }
        for (index, holder) in seatChain.enumerated() where owning(holder) { opening.seat.insert(prefix.count + index) }
        let shared = prefix.count + zip(shapeChain, seatChain).prefix { $0 == $1 }.count
        standIns.seat(&record, at: .written(shape: shape, seat: seat, opening: opening, root: editor?.rootName ?? "", shared: shared),
                      in: scratch.shapeContext)
        var taken = record.box!.size
        if let size {
            guard own == nil, let original = nodes[far]?.size, let frame = standIns.showCard(&record, of: CGSize(width: original[0], height: original[1]), at: .fitting(size)) else {
                seen[question] = false
                return false
            }
            taken = frame.size
        }
        pills.append(DocumentMeasure.Pill(target: far, row: own?.name, from: from, size: [taken.width, taken.height]))
        return true
    }
    /// The edges whose pill has a size nothing shows, which `apply` refuses in the same words.
    var unshown: [DocumentMeasure.RefusedEdge] = []
    // A document that says which edges go through pills (`place.pill`) has those pills, where it puts them; one that says none
    // yet, a pill for each end of each edge, beside the other.
    let said = document.edges.filter { $0.pill != nil }
    if said.isEmpty {
        for edge in document.edges {
            for (far, near) in [(edge.to, edge.from), (edge.from, edge.to)] {
                pill(for: far, row: nil, from: document.node(near)?.container, size: nil)
                if let row = edge.row(of: far) { pill(for: far, row: row, from: document.node(near)?.container, size: nil) }
            }
        }
    } else {
        for edge in said {
            guard let place = edge.pill, place.share == nil else { continue }
            let far = place.standsFor ?? edge.to
            let near = far == edge.to ? edge.from : edge.to
            if !pill(for: far, row: edge.row(of: far), from: place.container ?? document.board(near, in: registry), size: place.size) {
                unshown.append(DocumentMeasure.RefusedEdge(edge: edge.index, from: edge.from, to: edge.to, refused: .unshownSize(of: far, edge: edge)))
            }
        }
    }

    // The edges the app won't draw: asked of what makes edges, as `draw` asks it, over the two ends alone (what a drag would
    // refuse: two kinds that share no channel), the end that goes through a pill as the pill that would stand there. An edge
    // between boards that says no pill is the render layer's to lay out. Each different question is asked once: by the two
    // kinds, the rows named, which end is the pill and the attributes.
    let keyOf = keys(of: ids)
    var refused = unshown
    if let edging = registry.drawEdging {
        /// Stand for each end's words in an answer kept, so it is said of each edge that asks the same.
        let start = "\u{1}from", end = "\u{1}to"
        var answers: [[String]: DrawError?] = [:]
        func ask(_ edge: DrawDocument.Edge, _ from: AnyShapeRecord, _ to: AnyShapeRecord) -> DrawError? {
            let far = edge.pill.map { $0.standsFor ?? edge.to }
            let question = [from.kind.rawValue, to.kind.rawValue, edge.fromRow ?? "", edge.toRow ?? "",
                            far.map { $0 == edge.from ? "start" : "end" } ?? ""]
                + edge.props.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.compactText)" }
            if let known = answers[question] { return known }
            var attributes: [String: String] = [:]
            for key in edging.attributes { if let value = edge.props[key] { attributes[key] = value.stringValue ?? value.compactText } }
            var answer: DrawError?
            do throws(DrawError) {
                var fromRow: PartName?, toRow: PartName?
                if let row = edge.fromRow { fromRow = try part(row, of: edge.from) }
                if let row = edge.toRow { toRow = try part(row, of: edge.to) }
                var request = EdgeRequest(from: from.id, to: to.id, fromPart: fromRow?.id, toPart: toRow?.id, attributes: attributes,
                                          fromName: start, toName: end, written: "\(start) -> \(end)")
                var shapes = from.id == to.id ? [from] : [from, to]
                if let far {
                    let isStart = far == edge.from, stood = isStart ? from : to
                    if let kind = pillKind(of: stood.kind) {
                        // A row with a pill of its own is that pill's, not the arrow's.
                        let row = (isStart ? fromRow : toRow).flatMap { standIns.makesRows(kind) && $0.standsAlone ? $0.id : nil }
                        let made = row.map { standIns.make(kind, standingFor: stood.id, row: $0, label: far) }
                            ?? standIns.make(kind, standingFor: stood.id, label: far)
                        if let pill = made {
                            shapes.append(pill)
                            if isStart {
                                request.from = pill.id
                                request.fromStandsFor = [stood.kind]
                                if row != nil { request.fromPart = nil }
                            } else {
                                request.to = pill.id
                                request.toStandsFor = [stood.kind]
                                if row != nil { request.toPart = nil }
                            }
                        }
                    }
                }
                _ = try edging.make(request, nil, ShapeContext(document: CanvasDocument(shapes: shapes), registry: registry))
            } catch {
                answer = error
            }
            // A row that isn't there is its own node's to say: no answer for the next edge of these kinds.
            if answer?.reason != ScriptError.Reason.unknownRow.rawValue { answers[question] = .some(answer) }
            return answer
        }
        for edge in document.edges where edge.pill != nil || document.board(edge.from, in: registry) == document.board(edge.to, in: registry) {
            guard !unshown.contains(where: { $0.edge == edge.index }), let from = records[edge.from], let to = records[edge.to], let error = ask(edge, from, to) else { continue }
            func said(_ message: String) -> String {
                keyed(message, keyOf)
                    .replacingOccurrences(of: start, with: quoted(edge.from) + (edge.fromRow.map(ShapeName.writtenRow) ?? ""))
                    .replacingOccurrences(of: end, with: quoted(edge.to) + (edge.toRow.map(ShapeName.writtenRow) ?? ""))
            }
            refused.append(DocumentMeasure.RefusedEdge(edge: edge.index, from: edge.from, to: edge.to,
                                                       refused: DocumentError.Refusal(edge: edge.index, reason: error.reason, message: said(error.message),
                                                                                      hint: error.hint.map(said))))
        }
    }
    // The edges the app draws as the halves of one line through a node, as the plugin that says so has it (`DrawLines`), over the
    // arrows the measure laid out with the nodes: by place in the document's list, the node by its key.
    var through: [DocumentMeasure.Line] = []
    if let lining = registry.drawLining {
        var edgeOf: [ShapeID: Int] = [:], connections: [DrawnConnection] = []
        for item in drawing.edges {
            guard let record = item.provisional, item.statement.line >= 1, item.statement.line <= about.count,
                  case .edge(let index) = about[item.statement.line - 1] else { continue }
            edgeOf[record.id] = index
            connections.append(DrawnConnection(record: record, from: item.from, to: item.to))
        }
        let shapes = Dictionary(drawing.items.map { ($0.record.id, $0.record) }, uniquingKeysWith: { first, _ in first })
        for line in lining.lines(connections, shapes, registry) {
            guard let first = edgeOf[line.first], let second = edgeOf[line.second], let node = keyOf[line.through] else { continue }
            through.append(DocumentMeasure.Line(through: node, edges: [first, second]))
        }
    }
    let warnings = (result.warnings ?? []).map { warning -> String in
        let subject = warning.line >= 1 && warning.line <= about.count ? about[warning.line - 1] : nil
        let what: String = switch subject {
        case .node(let key)?: quoted(key) + ": "
        case .edge(let index)?: "edges[\(index)]: "
        case nil: ""
        }
        return what + keyed(warning.message, keyOf)
    }
    return DocumentMeasure(nodes: nodes, pills: pills, edges: refused, lines: through.isEmpty ? nil : through, constants: result.constants,
                           warnings: warnings.isEmpty ? nil : warnings, tightness: nil)
}

/// Each node's key by the id picked for it.
func keys(of ids: [String: ShapeID]) -> [ShapeID: String] {
    Dictionary(ids.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
}

/// A message with each node's id said as its key: read off the ids the message writes, never every node's.
func keyed(_ message: String, _ keyOf: [ShapeID: String]) -> String {
    let parts = message.split(separator: ShapeName.idMark, omittingEmptySubsequences: false)
    var out = String(parts[0])
    for part in parts.dropFirst() {
        if let id = UUID(uuidString: String(part.prefix(36))), let key = keyOf[ShapeID(id)] {
            out += quoted(key) + part.dropFirst(36)
        } else {
            out += String(ShapeName.idMark) + part
        }
    }
    return out
}

extension DocumentError.Refusal {
    /// An edge's `place.pill.size` where nothing shows what the pill stands for that large.
    static func unshownSize(of far: String, edge: DrawDocument.Edge) -> DocumentError.Refusal {
        DocumentError.Refusal(key: far, edge: edge.index, reason: ScriptError.Reason.invalidValue.rawValue,
                              message: "edges[\(edge.index)]'s pill has a size, and nothing shows \(quoted(far))\(edge.row(of: far).map(ShapeName.writtenRow) ?? "") that large",
                              hint: "leave place.pill.size out")
    }
}
