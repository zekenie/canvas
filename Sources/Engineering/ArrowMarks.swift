import Adornments
import AppKit
import Canvas
import Connections
import Foundation
import Palette
import Topology

// What is to become of an arrow. One at a row or a card that's about to come is new with it, and one at a row or a card about to go
// goes with it: worked out from its two ends, never stored, so marking a row says it of every arrow at it and nothing has to be kept in
// step. One between two that stay says it for itself (`DiffProperty`). Its pill starts with the sign (`+ writes`; the sign alone where
// its channel goes without saying), its line stays ink, and one that's going is faint. An end at a pill for a card on another board is at
// that card, so what's marked there is said here.

/// The marks of the file's arrows. Nothing of them is kept: what a commit marks has the arrows at it drawn again.
@MainActor
final class ArrowMarks {
    unowned let editor: CanvasEditor
    /// The shapes a change marked, that the arrows at them are drawn by, and the arrows it marked themselves: looked at once it has settled.
    private var marked: Set<ShapeID> = []
    private var remarked: Set<ShapeID> = []

    /// Found once, since every end of every arrow laid out asks them.
    private lazy var markedShapes = editor.service(MarkedShapes.self)
    private lazy var topology = editor.topology

    init(editor: CanvasEditor) { self.editor = editor }

    /// What is to become of an arrow, as the file has it: of one drawn for several (a folded group's), what they all are, if they agree.
    func mark(of arrow: AnyShapeRecord, bundled: [ShapeID] = []) -> Diff? {
        let others = bundled.filter { $0 != arrow.id }.compactMap(editor.shape(inFile:))
        let marks = ([arrow] + others).map { record in
            Self.mark(own: record.diff, ends: ends(of: record).map { mark(at: $0, editor.shape(inFile:)) })
        }
        return marks.dropFirst().allSatisfy { $0 == marks[0] } ? marks[0] : nil
    }

    /// What an arrow joins, as the topology keeps it; as its record says for one it hasn't heard of.
    private func ends(of arrow: AnyShapeRecord) -> [PartAddress] {
        let kept = topology?.edges(carriedBy: arrow.id) ?? []
        return kept.isEmpty ? arrow.ends(in: editor.registry) : kept.ends
    }

    /// An arrow that says `own` of itself, its ends at what says `ends`: it can't outlast a row that goes; else what it says; else it's new
    /// with one that is.
    nonisolated static func mark(own: Diff?, ends: [Diff?]) -> Diff? {
        ends.contains(.removed) ? .removed : own ?? (ends.contains(.added) ? .added : nil)
    }

    /// What an end at `address` says of its arrow: what is to become of the row it's at, or of its card, whose rows come and go with it. A
    /// pill, or a mirror, stands for a card or a row of one, wherever that is. Nil for one that stays, changed or not.
    func mark(at address: PartAddress, _ shape: (ShapeID) -> AnyShapeRecord?) -> Diff? {
        if let target = topology?.directTarget(of: address.shape), target != address.shape {
            return editor.shape(inFile: target).flatMap { Self.mark(of: $0, row: address.part ?? topology?.directPart(of: address.shape)) }
        }
        // Most cards say nothing, which is kept: a table of a hundred keys isn't read again for each.
        if let markedShapes, !markedShapes.ids.contains(address.shape), editor.document[address.shape] != nil { return nil }
        return shape(address.shape).flatMap { Self.mark(of: $0, row: address.part) }
    }

    private static func mark(of card: AnyShapeRecord, row: PartID?) -> Diff? {
        let marks = [card.diff, row.flatMap(card.diff(ofRow:))]
        return marks.contains(.removed) ? .removed : marks.contains(.added) ? .added : nil
    }

    /// How an arrow whose own look is `look` is drawn: faint where it's going.
    static func look(_ look: ConnectionLook?, _ query: ConnectionLookQuery) -> ConnectionLook? {
        guard let marks = query.shapes.service(ArrowMarks.self), marks.goes(query) else { return look }
        // Drawn for several, it's faint where they all go.
        let bundled = query.shapes.layoutInput(ConnectionBundle.input, of: query.connection)?.bundled ?? []
        let others = bundled.filter { $0 != query.connection.id }.compactMap(query.shapes.shape)
        let registry = query.shapes.registry
        guard others.allSatisfy({ other in
            mark(own: other.diff, ends: other.ends(in: registry).map { marks.mark(at: $0, query.shapes.shape) }) == .removed
        }) else { return look }
        var faint = look ?? ConnectionLook()
        faint.isFaint = true
        return faint
    }

    /// Whether the connection asked about is going, by itself or with an end: asked of every connection laid out.
    private func goes(_ query: ConnectionLookQuery) -> Bool {
        for end in [query.from, query.to] { if let end, mark(at: end, query.shapes.shape) == .removed { return true } }
        return query.connection.diff == .removed
    }

    /// What the pill of an arrow starts with.
    static func sign(of arrow: AnyShapeRecord, in context: AdornmentContext) -> ConnectionSign? {
        let bundled = context.layoutInput(ConnectionBundle.input, of: arrow)?.bundled ?? []
        return context.service(ArrowMarks.self)?.mark(of: arrow, bundled: bundled).map(DiffStyle.sign(_:))
    }
}

extension Registry {
    /// Whether shapes of `kind` are connections, whatever draws them: they hold a channel.
    func isConnection(_ kind: ShapeKind) -> Bool { properties(for: kind).contains(ChannelProperty.key) }
}

extension AnyShapeRecord {
    /// What a connection joins, as its record says: each end's shape, and its row where it's at one. Empty for any other shape.
    @MainActor
    func ends(in registry: Registry) -> [PartAddress] { registry.edges(of: self).ends }
}

extension [Edge] {
    /// What the connections among them join.
    fileprivate var ends: [PartAddress] {
        filter(\.isConnection).flatMap { [PartAddress($0.source, part: $0.sourcePart), PartAddress($0.target, part: $0.targetPart)] }
    }
}

extension ArrowMarks: EditorService {
    /// A card marked, or unmarked, whichever board it's on, says something else of the arrows at it, and so does a pill that stands for
    /// another card.
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument else { return }
        for id in changes.added.union(changes.removed).union(changes.elsewhere).union(changes.changed.subtracting(changes.moved)) {
            let now = editor.shape(inFile: id), before = changes.before(id)
            guard let kind = (now ?? before)?.kind else { continue }
            if [CodeClass.kind, TypeCard.kind, API.kind, DatabaseTable.kind, StandaloneEndpoint.kind, MachineState.kind].contains(kind) {
                if now?.marks ?? [:] != before?.marks ?? [:] { marked.insert(id) }
            } else if editor.topology?.directTarget(of: id) != nil {
                marked.insert(id)
            } else if now?.diff != before?.diff {
                remarked.insert(id)
            }
        }
        guard !marked.isEmpty || !remarked.isEmpty else { return }
        editor.onceSettled { [weak self] in self?.redraw() }
    }

    /// The arrows at what was marked, at it or at a pill for it (one left for a card that's gone among them), and those marked themselves,
    /// drawn again and their pills made again; with each the one drawn for it among others. On any board: one left keeps its geometry.
    private func redraw() {
        var arrows = remarked
        let cards = marked
        (marked, remarked) = ([], [])
        guard let topology = editor.topology else { return }
        for id in cards {
            for end in [id] + topology.standIns(naming: id) {
                topology.forEachEdge(of: end, view: .literal) { if $0.isConnection { arrows.insert($0.carrier) } }
            }
        }
        for id in arrows {
            guard let record = editor.shape(inFile: id), case .member(let lead)? = editor.shapeContext.layoutInput(ConnectionBundle.input, of: record)?.role else { continue }
            arrows.insert(lead)
        }
        guard !arrows.isEmpty else { return }
        editor.adornmentsDidChange(for: arrows)
        editor.shapesDidChangeLayout(Array(arrows))
    }
}

extension DiffStyle {
    /// A mark's tints, made once: a tint is equal to itself only.
    private static let tints: [Diff: AdornmentTint] = Dictionary(uniqueKeysWithValues: Diff.allCases.map { ($0, AdornmentTint(NSColor(ink($0)), ink: .white, style: .solid)) })

    /// A mark in its color, its sign in white: an arrow's pill with nothing else to say, and a marked card's name.
    static func tint(_ diff: Diff) -> AdornmentTint { tints[diff]! }

    /// What an arrow's pill starts with: one that's going is as faint as it can be and be read.
    static func sign(_ diff: Diff) -> ConnectionSign {
        // A minus as wide as the plus, where nobody types it.
        ConnectionSign(diff == .removed ? "\u{2212}" : diff.sign, tint: tint(diff), opacity: diff == .removed ? goingPillOpacity : 1)
    }
    static let goingPillOpacity: CGFloat = 0.75

    /// The symbol a marked card's name starts with, in its kind's place.
    static func symbol(_ diff: Diff) -> String {
        switch diff {
        case .added: "plus"
        case .removed: "minus"
        case .modified: "pencil"
        }
    }
}
