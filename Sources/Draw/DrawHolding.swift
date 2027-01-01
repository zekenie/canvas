import Canvas
import CoreGraphics
import Geometry

// What a document places exactly is never nudged. It is in the container the document says; where that is none, or a
// person has put a container of their own in between, it is in the innermost container that isn't the drawing's and holds
// more than half of it, which grows to hold it whole. Less than half in is out, and may lie over the edge.

/// A document's run, as its shapes are held where it places them.
struct DrawExactly {
    /// The drawing's own shapes: its containers are no person's.
    var drawn: Set<ShapeID>
    /// The container the document says of each node that has one (for one a person carried, `held` "in", the nearest
    /// drawing's frame it is in, however many of theirs are in between). A node without is in none; any other shape the
    /// run draws (a new pill) is where its line's `in` says.
    var stated: [ShapeID: ShapeID]
    /// The nodes the document gives a place, `held` or not: one a person moved stays where they left it.
    var nodes: Set<ShapeID>
    /// A person's containers that go elsewhere in this run and haven't yet (`DrawCompany`): what is put down where one still
    /// stands isn't in it.
    var leaving: Set<ShapeID> = []

    /// The containers on a board that aren't the drawing's, back to front: what `container` chooses among.
    @MainActor
    func others(in document: CanvasDocument, registry: Registry) -> [ShapeID] {
        let kinds = registry.containingKinds
        return document.shapes.filter { kinds.contains($0.kind) && !$0.isOpaque && !drawn.contains($0.id) }.map(\.id)
    }

    /// The container `id` is in, where the document says `stated`: the innermost of `others` in between it and the shape that
    /// holds more than half of it, else `stated`.
    @MainActor
    func container(of id: ShapeID, stated: ShapeID?, among others: [ShapeID], in document: CanvasDocument, registry: Registry) -> ShapeID? {
        guard !others.isEmpty, let box = document[id]?.box else { return stated }
        let kinds = registry.containingKinds, area = box.width * box.height
        var found: (id: ShapeID, depth: Int)?
        // Back to front, so of two as deep the one in front wins.
        for other in others where other != id && !leaving.contains(other) {
            guard let holder = document[other], let edge = holder.box, !box.contains(edge) else { continue }
            let both = box.intersection(edge)
            guard !both.isNull, both.width * both.height * 2 > area else { continue }
            let above = document.containers(of: holder.id, containingKinds: kinds)
            guard !above.contains(id), stated.map(above.contains) != false else { continue }
            if above.count >= found?.depth ?? 0 { found = (holder.id, above.count) }
        }
        return found?.id ?? stated
    }

    /// A person's containers that hold something of the drawing's, at any depth: they stay round it. Any other is as a loose
    /// shape of theirs, and goes in or out of a container of the drawing's put down on it.
    @MainActor
    func company(in document: CanvasDocument, registry: Registry) -> Set<ShapeID> {
        let kinds = registry.containingKinds
        var company: Set<ShapeID> = []
        for shape in document.shapes where shape.container != nil && drawn.contains(shape.id) {
            company.formUnion(document.containers(of: shape.id, containingKinds: kinds).filter { !drawn.contains($0) })
        }
        return company
    }

    /// Grows each container of a person's that holds `id`, from the innermost out, to hold it whole, as far inside its edge
    /// as what's nudged in comes to rest: nothing in it moves, and it never shrinks. The one that is read-only (locked), so
    /// can't, if there is one.
    @MainActor
    func grow(holding id: ShapeID, in transaction: inout Transaction) -> ShapeID? {
        guard var inside = transaction.document[id]?.box, var next = transaction.document[id]?.container else { return nil }
        var seen: Set<ShapeID> = [id]
        while !drawn.contains(next), seen.insert(next).inserted, let holder = transaction.document[next], var edge = holder.box {
            // One that keeps a line is as big as that as the step ends.
            if let room = transaction.shapes.registry.contentRoom(of: holder), transaction.shapes.registry.isRegion(holder), !room.contains(inside) {
                guard !transaction.isReadOnly(holder) else { return next }
                // As much farther out again as it keeps its contents from that side of its box.
                let held = inside.insetBy(dx: -Settlement.gap, dy: -Settlement.gap)
                let left = held.minX - (room.minX - edge.minX), top = held.minY - (room.minY - edge.minY)
                edge = edge.union(CGRect(x: left, y: top, width: held.maxX + (edge.maxX - room.maxX) - left,
                                         height: held.maxY + (edge.maxY - room.maxY) - top))
                transaction.update(next) { $0.box = edge }
            }
            inside = edge
            guard let above = holder.container else { break }
            next = above
        }
        return nil
    }
}

/// A person's containers round the nodes of a document, as the file has them. One goes where the document has all it holds of
/// them, if that is one container on its board and another than it is in: the four cards of a map it was drawn round are in a
/// band now, or their frame is another. Where they part, it stays, and what the document has elsewhere leaves it.
struct DrawCompany {
    /// Where nodes are: in the container of a key, or, without one, on the board itself.
    struct Place: Equatable {
        var container: String?
    }

    /// The nodes in each, by key, but for any that goes to another board.
    private(set) var nodes: [ShapeID: [String]] = [:]
    /// Where all of those go; none for one whose nodes part, or stay in what they are in.
    private(set) var goes: [ShapeID: Place] = [:]

    /// `ids` is the shape of each node, `drawn` every shape of the drawing's in the file, `board` the board a node goes on.
    @MainActor
    init(_ document: DrawDocument, ids: [String: ShapeID], drawn: Set<ShapeID>, in file: CanvasFile, registry: Registry, board: (String) -> BoardID?) {
        let kinds = registry.containingKinds, kept = Set(document.nodes.compactMap { ids[$0.key] })
        var parted: Set<ShapeID> = []
        for node in document.nodes {
            guard let id = ids[node.key], let here = file.board(containing: id), file[here][id]?.container != nil, board(node.key) == here else { continue }
            let place = Self.place(of: node, in: document, registry: registry)
            // From the nearest out, to one the document has a place for: that takes along all it holds.
            for holder in file[here].containers(of: id, containingKinds: kinds).prefix(while: { !kept.contains($0) }) where !drawn.contains(holder) {
                nodes[holder, default: []].append(node.key)
                if goes[holder, default: place] == place { goes[holder] = place } else { parted.insert(holder) }
            }
        }
        goes = goes.filter { holder, place in
            guard !parted.contains(holder), let here = file.board(containing: holder) else { return false }
            // The drawing's container round it, whatever of a person's is in between. A new one is no shape yet, so none it is in.
            let around = file[here].containers(of: holder, containingKinds: kinds).first(where: drawn.contains)
            return place.container.map { ids[$0] == nil || ids[$0] != around } ?? (around != nil)
        }
    }

    /// Where the document has a node: what holds a board holds none of its shapes.
    @MainActor
    static func place(of node: DrawDocument.Node, in document: DrawDocument, registry: Registry) -> Place {
        Place(container: node.container.flatMap { document.node($0) }.flatMap { registry.boardOwningKinds.contains($0.kind) ? nil : $0.key })
    }
}
