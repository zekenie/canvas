import Canvas
import TableOfContents
import Topology

extension TopologySnapshot {
    /// Whether `id` only stands for what is `listed` with it: a key's pill and the table it stands for are one thing, the table, never two of
    /// one name. A pill that stands for nothing listed is a thing of its own (an end that can't be read).
    func isStandIn(_ id: ShapeID, for listed: (ShapeID) -> Bool) -> Bool {
        let forwards = forwards(of: id)
        return !forwards.isEmpty && forwards.allSatisfy(listed)
    }
}

/// What a pill at the view's edge calls a shape (`EdgePill`), and what VoiceOver hears of it.
extension CanvasEditor {
    /// What the table of contents calls the first of them, with how many more there are.
    func neighborName(of shapes: [ShapeID]) -> String {
        guard let first = shapes.first, let record = shape(inFile: first) else { return "" }
        let name = tableOfContents?.name(of: record) ?? registry.label(of: record.kind).name
        return shapes.count > 1 ? "\(name) + \(shapes.count - 1)" : name
    }

    /// The same, with its board's name ("Ledger + 2 · Finance"): for some that aren't on the board shown.
    public func neighborNameWithBoard(of shapes: [ShapeID]) -> String {
        shapes.first.map { withBoard(neighborName(of: shapes), of: $0) } ?? ""
    }

    /// `name`, with what the board a shape is on is called.
    public func withBoard(_ name: String, of id: ShapeID) -> String {
        [name, neighborBoardName(of: id)].compactMap { $0 }.joined(separator: NeighborStyle.boardSeparator)
    }

    /// What the reach is of, called the same, or by its row's name, where it's one row.
    func neighborName(of subject: ReachState.Hovered) -> String {
        (subject.place.part == nil ? nil : accessibleName(of: subject.place)) ?? neighborName(of: subject.shapes)
    }

    func neighborNameWithBoard(of subject: ReachState.Hovered) -> String { withBoard(neighborName(of: subject), of: subject.place.shape) }

    /// What the board a shape is on is called: its owner's name, or the file's.
    private func neighborBoardName(of id: ShapeID) -> String? {
        guard let board = file.board(containing: id) else { return nil }
        guard let owner = owner(of: board) else { return rootName.isEmpty ? NeighborStyle.rootName : rootName }
        return neighborName(of: [owner.id])
    }
}
