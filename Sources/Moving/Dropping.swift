import Canvas
import CoreGraphics
import Draw
import TableOfContents

/// Shapes dropped somewhere they aren't: on a card that keeps them on its board, dragged onto it on the canvas (`CardDrop`), or
/// in the table of contents (`ContentsMoves`), into a frame (its row, or
/// among the rows it holds), onto a subboard's board (its row, or among its board's rows), or out of the
/// frames they're in (among the rows of one they're in, at any depth, or the board's). They move as one
/// block, keeping where they are to each other, placed as the commands place a shape: into a frame as
/// `/move-to` puts one there, onto a board as `/move-to` puts one on a subboard's, and out of frames
/// beside the outermost one they leave, as `/move-near` puts one beside it. Out of a card, onto a board above its own, they land
/// beside the card (the one there whose board, or one under it, they leave), which is where they were as far as that board
/// shows. Then, in the same step,
/// every shape dropped is restacked where the drop says (`ContentsPlace.restack`). From any board the
/// list shows rows of (a subboard's open under its row), onto any.
@MainActor
struct Drop {
    let editor: CanvasEditor
    /// Every shape dropped, those already in the place too: they're restacked together.
    let dropped: [ShapeID]
    /// Those that move: the dropped shapes not in the place yet.
    let block: Block
    let place: ContentsPlace
    let way: Way

    enum Way: Equatable {
        /// Into a container, as `/move-to` puts a shape in a frame.
        case into(ShapeID)
        /// Onto another board, as `/move-to` puts a shape on a subboard's board.
        case onto
        /// Out of the containers they're in, beside the outermost they leave, as `/move-near` puts a shape
        /// beside it, kept within the container they go to, if they go to one.
        case beside(ShapeID, within: ShapeID?)
        /// Off the board of a shape there, or one under it, beside that shape, or the outermost container it's in short of the
        /// place, kept within the container they go to, if they go to one.
        case outOf(ShapeID, within: ShapeID?)
    }

    /// Nil for a drop that doesn't move them: shapes the table of contents doesn't drag together (on
    /// several boards, kept aside, with no box) or that can't change (read-only); all already in the
    /// place; a place that goes with them (in one of them, beside one, or on a board one of them, or
    /// a shape in one, owns: `goesWith`); a board the editor can't show, or that's read-only (a locked
    /// subboard's, at any depth); a container that's read-only or too small for the box around them
    /// (moving in from elsewhere; one that keeps a line grows with it); a place a plugin refuses them (`editor.admits(_:on:into:)`). Cheap: the
    /// table of contents asks it as a drag moves over its rows, and it lays nothing out.
    ///
    /// `loose`: shapes with no box dragged with them (`Block`), which go onto another board with them, or alone, and in no
    /// container.
    init?(_ ids: [ShapeID], loose: [ShapeID] = [], to place: ContentsPlace, in editor: CanvasEditor) {
        guard let all = Block(ids, loose: loose, in: editor), loose.isEmpty || place.container == nil, editor.canShow(place.board) else { return nil }
        let registry = editor.registry, kinds = registry.containingKinds
        let source = all.board, here = editor.contents(of: source)
        guard all.shapes.allSatisfy({ !editor.isReadOnly(inFile: $0.id) }) else { return nil }
        let movers = all.shapes.filter { source != place.board || here.container(of: $0.id, containingKinds: kinds) != place.container }
        guard !movers.isEmpty || !loose.isEmpty && source != place.board, let block = Block(movers.map(\.id), loose: loose, in: editor),
              !goesWith([place.container, place.neighbor].compactMap { $0 }, onto: place.board, moving: all.ids.union(all.carried), in: editor)
        else { return nil }
        if place.board != source, editor.isReadOnly(board: place.board) { return nil }
        // Off a board under the place's: the shape there they come out of.
        let card = place.board == source ? nil : Self.card(on: place.board, over: source, in: editor)
        if let container = place.container {
            let there = editor.contents(of: place.board)
            guard let holder = there[container], !holder.isOpaque, let room = registry.contentRoom(of: holder),
                  !editor.isReadOnly(inFile: container) else { return nil }
            if source == place.board, let first = movers.first, let left = Self.outermostLeft(first.id, for: container, in: here, kinds: kinds) {
                way = .beside(left, within: container)
            } else {
                guard !registry.isRegion(holder) || block.box.width <= room.width && block.box.height <= room.height else { return nil }
                if let card, there.containers(of: card, containingKinds: kinds).contains(container) {
                    way = .outOf(Self.outermostLeft(card, for: container, in: there, kinds: kinds) ?? card, within: container)
                } else {
                    way = .into(container)
                }
            }
        } else if source == place.board {
            guard let first = movers.first, let left = Self.outermostLeft(first.id, for: nil, in: here, kinds: kinds) else { return nil }
            way = .beside(left, within: nil)
        } else if let card {
            way = .outOf(Self.outermostLeft(card, for: nil, in: editor.contents(of: place.board), kinds: kinds) ?? card, within: nil)
        } else {
            way = .onto
        }
        // Last, the dearest: a place a plugin refuses them (a constrained frame, `registrar.admission`) is no
        // place for them, as a locked one isn't, and what's pending isn't refused (it's a try).
        let destination = place.container.map(ShapePlace.container) ?? .board(place.board)
        guard editor.admits(movers.map(\.id), on: source, into: destination) else { return nil }
        self.editor = editor
        dropped = all.shapes.map(\.id) + loose
        self.block = block
        self.place = place
    }

    /// Moves the block where it lands, and restacks every shape dropped where the drop says, in one step,
    /// Move (`Block.commit`). Landing worked out now, against the boards as they are. Where the in-or-out
    /// rule leaves them out of the place (no room there clear of what's in it: put down over a frame in
    /// it, which takes them), nothing changes: a drop puts them where it says, or nowhere. Whether it moved them: a move the
    /// commit refuses (judged again, with the answers that came since the drop was asked) moved nothing. Then `then`: after them,
    /// or staying where the person is.
    @discardableResult
    func commit(then: Block.After = .follows) -> Bool {
        guard let surroundings = Surroundings(on: place.board, moving: block, in: editor) else { return false }
        let landing: Landing?
        switch way {
        case .into(let container): landing = surroundings.inside(container)
        case .onto: landing = surroundings.next(clearOf: editor.boardArea(of: place.board))
        case .beside(let left, within: let holder):
            landing = holder.flatMap { surroundings.inLine(LineSpot(in: $0, after: left)) } ?? surroundings.near(left, within: holder)
        case .outOf(let card, within: let holder):
            landing = holder.flatMap { surroundings.inLine(LineSpot(in: $0, after: card)) }
                ?? surroundings.near(card, within: holder, clearOf: editor.boardArea(of: place.board))
        }
        guard let landing else { return false }
        let place = place, dropped = dropped, moved = block.ids, kinds = editor.registry.containingKinds
        return block.commit(landing, then: then) { transaction in
            let there = transaction.contents(of: place.board)
            guard moved.allSatisfy({ there[$0] != nil && there.container(of: $0, containingKinds: kinds) == place.container }) else {
                throw Transaction.Refused()
            }
            place.restack(dropped, in: &transaction, containingKinds: kinds)
        }
    }

    /// Whether everything goes, what the containers among them hold too: a read-only shape in one goes nowhere, and the commit
    /// then refuses them all. Asked for a drop offered as the pointer passes over it, which it would only shake at.
    var takesWhole: Bool { block.carried.allSatisfy { !editor.isReadOnly(inFile: $0) } }

    /// The shape on `board` whose board is `source`, or is above it: what shapes on `source` come out of, moved to `board`. Nil
    /// where `board` isn't above `source`.
    static func card(on board: BoardID, over source: BoardID, in editor: CanvasEditor) -> ShapeID? {
        guard let path = editor.file.path(to: source), let at = path.firstIndex(of: board), at + 1 < path.count else { return nil }
        return path[at + 1].owner
    }

    /// The outermost container `shape` leaves going to `destination` (nil: its board directly) where that's
    /// one it's in, at any depth: the one it's in that's directly in `destination`. Nil when it isn't in
    /// `destination`, so it goes into it rather than out.
    static func outermostLeft(_ shape: ShapeID, for destination: ShapeID?, in document: CanvasDocument, kinds: Set<ShapeKind>) -> ShapeID? {
        let chain = document.containers(of: shape, containingKinds: kinds)        // the nearest first
        guard let destination else { return chain.last }
        guard let at = chain.firstIndex(of: destination), at > 0 else { return nil }
        return chain[at - 1]
    }
}
