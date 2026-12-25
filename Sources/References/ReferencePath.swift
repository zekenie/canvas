import Boards
import Canvas
import Chrome
import Topology

// Where a reference's original is, as its row in the table of contents says it before its name:
// "Alpha › Beta › Checkout", through Boards' `ShapePaths`.

extension ReferenceState {
    /// The path a direct reference's row shows before the name of the shape it stands for: the shapes
    /// that shape is inside, outermost first (Topology's tree: the frames it's in, the owner of its
    /// board, the frames that one is in, and so on up; the root is never one), less those the
    /// reference is inside too, so the row says only where the shape is from where the reference is:
    /// nothing for a shape in the same frame or on the same board as it, or above it. Each is called
    /// as every path calls a container (Boards' `registry.containerName(of:)`: its title, else what
    /// its kind is called, which the row shows fainter).
    ///
    /// The path is read from shapes the row isn't of, so which were read is noted, for
    /// `rowsAffected(by:)` to name the row when a commit changes one (`pathSources`).
    func rowPath(of reference: ShapeID, to target: ShapeID) -> [ContainerName] {
        #if DEBUG
        pathsRead += 1
        #endif
        let above = paths.containers(of: target), own = paths.containers(of: reference)
        var path = Self.pathBeyond(own, above).map { paths.node($0).name }
        // As the pill says it: a shape on another board than the reference, where no container on the way opens one, is led
        // by its board (the file's name for the top board, else its owner's).
        if !path.contains(where: \.opensBoard), let there = editor.file.board(containing: target), there != editor.file.board(containing: reference) {
            path.insert(leadName(of: there), at: 0)
        }
        // Inside nothing and on the reference's board, it has no path until it's put somewhere, which changes it: a change
        // the row hears of already, as one to the shape it names. Inside what the reference is inside too, it has none yet,
        // but one of those containers moved out of the others gives it one: they're read from all the same.
        guard !above.isEmpty || !path.isEmpty else {
            forgetPath(of: reference)
            return []
        }
        notePath(of: reference, readFrom: Set(above).union(own))
        return Self.unrepeated(path, name: \.text, opensBoard: \.opensBoard) { ContainerName(title: $0.title, placeholder: $0.placeholder, opensBoard: true) }
    }

    /// The steps of a path less each container called exactly as the one it is directly in, which says nothing new
    /// ("Types › Types" is "Types"): the one kept opens a board (`opening` makes it say so) where either did. The pill's place,
    /// its row in the table of contents and a measure's all go through here.
    static func unrepeated<Step>(_ steps: [Step], name: (Step) -> String, opensBoard: (Step) -> Bool, opening: (Step) -> Step) -> [Step] {
        var said: [Step] = []
        for step in steps {
            guard let last = said.last, name(last) == name(step) else {
                said.append(step)
                continue
            }
            if opensBoard(step), !opensBoard(last) { said[said.count - 1] = opening(last) }
        }
        return said
    }

    /// The same of a pill's place.
    static func unrepeated(_ steps: [PlaceStep]) -> [PlaceStep] {
        unrepeated(steps, name: \.name, opensBoard: \.opensBoard) { step in
            PlaceStep(name: step.name, opensBoard: true, isPlaceholder: step.isPlaceholder)
        }
    }

    /// The containers of a shape (`above`, outermost first) that a viewer inside `own` is not inside too: what
    /// they share from the root down is left out.
    static func pathBeyond<Link: Equatable>(_ own: [Link], _ above: [Link]) -> ArraySlice<Link> {
        above.dropFirst(zip(above, own).prefix { $0 == $1 }.count)
    }

    /// What a pill made to stand for `target` says of where it is, over its name, from where the pill sits
    /// (`StandInSeat`): the steps of the containers the shape is inside that the pill isn't, outermost first, the board
    /// that leads when the shape is on another and none of them opens one (`placeOfTarget`); nil for none. A seat in the
    /// file is read through the state's paths (each container called as every path calls one); a written one (a measure's)
    /// is the names it gives, what they share from the top left out, those it says open a board in their own weight, and the board that leads as in the file.
    static func place(of reference: ReferenceTarget, at seat: StandInSeat, in context: ShapeContext) -> [PlaceStep]? {
        let target = reference.id
        let steps: [PlaceStep]
        switch seat {
        case .file(let container, let board):
            guard let state = context.service(ReferenceState.self) else { return nil }
            // A pill for a row says the shape it's in last.
            steps = state.placeSteps(of: target, seatedIn: container, on: board) + state.rowStep(of: reference)
        case .written(let shape, let seat, let opening, let root, let shared):
            guard let state = context.service(ReferenceState.self) else { return nil }
            let dropped = shared ?? zip(shape, seat).prefix { $0 == $1 }.count
            var said = shape.indices.dropFirst(dropped).map { PlaceStep(name: shape[$0], opensBoard: opening.shape.contains($0)) }
            // As in the file, a shape on another board than the pill, with no step that opens one, is led by its board: the
            // card that owns it (the last of its containers that opens a board), else the top board, by the file's name.
            if !said.contains(where: \.opensBoard) {
                // The containers that own the board each is on: none for the top board.
                let there = opening.shape.max(), here = opening.seat.max()
                // The same board is the same owner, which (once the writer says which are the same containers) is one the two
                // share, else one called alike.
                let sameBoard = shared.map { shared in there == here && there.map { $0 < shared } ?? true }
                    ?? ((there.map { Array(shape[...$0]) } ?? []) == (here.map { Array(seat[...$0]) } ?? []))
                if !sameBoard {
                    // The top board by the open file's name, as the pill drawn there says it; "Board" as Boards says it with none.
                    let lead = there.map { shape[$0] } ?? (root.isEmpty ? state.editor.name(of: .root) : root)
                    said.insert(PlaceStep(name: lead, opensBoard: true), at: 0)
                }
            }
            steps = said
        }
        return steps.isEmpty ? nil : unrepeated(steps)
    }

    /// What a pill that is picked to stand for `target` will say of where it is, from where it sits (a pick fits the pill to it).
    func placeOfPick(from pill: ShapeID, _ target: ShapeID) -> [PlaceStep] {
        placeSteps(of: target, beyond: paths.containers(of: pill), from: editor.file.board(containing: pill), noting: false)
    }

    /// The steps `target` is from a pill in `container` (a frame), or directly on `board`: what the pill shows of where
    /// the shape is (`placeOfTarget` reads the pill's own containers, which are these once it sits there).
    func placeSteps(of target: ShapeID, seatedIn container: ShapeID?, on board: BoardID) -> [PlaceStep] {
        let own = container.map { paths.containers(of: $0) + [$0] } ?? board.owner.map { paths.containers(of: $0) + [$0] } ?? []
        return placeSteps(of: target, beyond: own, from: board, noting: false)
    }

    /// Keeps which shapes the row of `reference` read its path from, in place of those it read before.
    private func notePath(of reference: ShapeID, readFrom shapes: Set<ShapeID>) {
        pathSources.set(shapes, for: reference)
    }

    /// Lets go of what the row of `reference` read its path from: the reference changed or went, and
    /// a row made for it again notes what it reads then.
    func forgetPath(of reference: ShapeID) {
        pathSources.forget(reference)
    }
}
