import CoreGraphics
import Geometry

// Insert: a shape of what a placing tool places, put down with no tool picked, beside the selection or
// somewhere clear in the middle of the view; or, asked for at a point (a right-click's New Note), there.
// Every tool that places a shape has its item in the Insert menu (`ShapeRegistrar.tool(placing:)`
// declares it), so a new kind is put down from the menu bar and by its key with no code of its own;
// where it lands with no point is the insertion spot's to say (`registrar.insertionSpot`, Draw's in the
// shipped app), the middle of the view otherwise.

extension CanvasCommand {
    /// Insert › the tool's label: what `tool` places, put down beside the selection, or in the middle of
    /// the view with none (`editor.insert(_:beside:)`); asked for at a point (`CommandSubject.point`: a
    /// right-click's New Note), centered on it (`editor.insert(_:at:)`). The core declares one for each
    /// placing tool.
    public static func insert(_ tool: ToolID) -> CanvasCommand { CanvasCommand("insert:\(tool.rawValue)") }

    /// Insert › New (the kind) Beside, first in Insert, and ⇧↩ (Keyboard's): a shape of the selection's kind put down
    /// beside it, whichever kind that is (`editor.insertBeside`): what places the one kind the selected shapes are
    /// (its tool, or what it gives without one), else the tool a plugin claimed for it
    /// (`registrar.insertsBesideByDefault`, StickyNotes' Note). The core declares it, run when nothing is being edited.
    public static let insertBeside: CanvasCommand = "insertBeside"

    /// Insert › New (the kind) in (the container's), and ⌘↩ (Keyboard's): what `registrar.insertsBesideByDefault` claims (StickyNotes'
    /// Note) put down first in the container the selection is, or is in, where that keeps a line (`ShapeContaining.contentLine`;
    /// `editor.insertInside`), or where a right-click there was. The core declares it, run when nothing is being edited.
    public static let insertInside: CanvasCommand = "insertInside"
}

extension CanvasEditor {
    /// Whether Insert can put down what `tool` places: a tool that places a shape, which the board shown
    /// takes (`isToolEnabled`), with no shapes waiting to be placed (`isPlacingLater`), which putting one
    /// down would let go: ⇧↩ then goes on to Return, which puts them down.
    public func canInsert(_ tool: ToolID) -> Bool {
        registry.placement(forTool: tool) != nil && isToolEnabled(tool) && !isPlacingLater
    }

    /// Puts down what `tool` places (its placement, `registry.placement(forTool:)`) without the pointer,
    /// as Insert does: beside `shapes` (the selection, on the board shown), or with none somewhere clear in
    /// the middle of the view, in the frame the insertion spot gives (`registrar.insertionSpot`), else
    /// centered in the view's clear part (`unobscuredViewport`). Beside one shape it's made as its kind
    /// says one beside a shape is (`ShapeRegistrar.madeBeside`). A shape being edited stops being edited
    /// once that's known (a note's ⇧↩), so beside a note left empty, which ending its edit takes away, is
    /// where that note was. Then as `place(_:in:)` puts it: settled, the default tool back unless the tool
    /// is locked, services told (`didPlace`: the selection selects it) and an editing placement's shape
    /// edited, in one step named as the tool's placing is ("Add Note"), which what's typed into it joins.
    /// False, and nothing done, for a tool that places nothing, a board that takes nothing, shapes waiting
    /// to be placed, a press under way, or nowhere to put it (no view, and no spot given).
    @discardableResult
    public func insert(_ tool: ToolID, beside shapes: [ShapeID]) -> Bool {
        guard canInsert(tool), let placement = registry.placement(forTool: tool) else { return false }
        return insert(placement, named: insertStepName(tool), beside: shapes) != nil
    }

    /// Puts down what `tool` places centered on `point` (world units), as a click there with the tool picked
    /// would: what Insert does asked for at a point (`.insert`, a right-click's New Note). In a container (a
    /// frame) it goes in it, where it fits, moved the least way off its edge (`insertionFrame(of:at:)`). As
    /// `insert(_:beside:)` in everything else: a shape being edited stops being edited, the new one is told
    /// of and edited, in one step, "Add Note", which what's typed into it joins. False, and nothing done, for
    /// what that does nothing for, or in a container that takes nothing (a locked frame, heard refused). In a container that keeps a
    /// line it goes in that where the point is, whatever its size.
    @discardableResult
    public func insert(_ tool: ToolID, at point: CGPoint) -> Bool {
        guard canInsert(tool), session == nil, let placement = registry.placement(forTool: tool) else { return false }
        if let line = lineSpot(at: point) { return insert(placement, named: insertStepName(tool), at: line) != nil }
        endEditing()
        return putInserted(placement, in: insertionFrame(of: placement, at: point), named: insertStepName(tool)) != nil
    }

    /// Puts down what `tool` places at a place in a line: what a key that adds to one does. As `insert(_:at:)` in everything else.
    @discardableResult
    public func insert(_ tool: ToolID, at line: LineSpot) -> Bool {
        guard canInsert(tool), let placement = registry.placement(forTool: tool) else { return false }
        return insert(placement, named: insertStepName(tool), at: line) != nil
    }

    /// `insert(_:at:)` of a placement, in a step named `step`: the shape's id; nil, and nothing done, with a press's session or shapes
    /// waiting to be placed, and for a container that keeps no line or takes nothing (heard refused).
    @discardableResult
    public func insert(_ placement: Placement, named step: String, at line: LineSpot) -> ShapeID? {
        guard session == nil, !isPlacingLater, let standing = shapeContext.line(in: line.container) else { return nil }
        endEditing()
        // Ending an edit takes away a note left empty, perhaps the one it goes after: then after the one before that.
        var line = line
        if let after = line.after, let place = standing.ids.firstIndex(of: after) { line.after = standing.ids[...place].last { document[$0] != nil } }
        var placed: ShapeID?
        undoHistory.group(step) { placed = place(placement, at: line) }
        return placed
    }

    /// Where Insert puts what `placement` makes, asked for at `point`: centered on it, and inside the container the
    /// point is in, the innermost it fits in. Settling goes by area, which would put one centered by a frame's
    /// corner, mostly past it, out of the frame that was clicked. One that says how small it can be
    /// (`Placement.minimumSize`: a frame) and is too big to lie clear of the edge of the innermost is made smaller to,
    /// so a frame made in a frame of its own size is in it, not over all of it.
    private func insertionFrame(of placement: Placement, at point: CGPoint) -> CGRect {
        let sites = containerSites(at: point)
        var size = placement.size
        let least = placement.minimumSize
        if least != .zero, let box = ContainerRule.innermostFirst(sites).first?.room {
            let room = CGSize(width: box.width - 2 * Settlement.gap, height: box.height - 2 * Settlement.gap)
            if room.width >= least.width, room.height >= least.height {
                size = CGSize(width: min(size.width, room.width), height: min(size.height, room.height))
            }
        }
        return ContainerRule.kept(CGRect(center: point, size: size), in: sites)
    }

    /// The containers on the board shown a point is in.
    func containerSites(at point: CGPoint) -> [ContainerRule.Site] {
        var clicked: [ShapeID] = []
        document.shapes.forEach { if registry.isContainer($0), $0.box?.contains(point) == true { clicked.append($0.id) } }
        return ContainerRule.sites(clicked, excluding: [], in: document, of: registry)
    }

    /// The step an insert of what `tool` places is: "Add Note", as a click's with the tool is named.
    private func insertStepName(_ tool: ToolID) -> String { "Add \(registry.tools.first { $0.id == tool }?.label ?? "Shape")" }

    /// Puts down a shape of `placement`, as `insert(_:beside:)` puts down what a tool places, in one step named
    /// `step` ("Add Table"): beside `shapes`, or with none somewhere clear in the middle of the view, in the frame
    /// the insertion spot gives, made as its kind says one beside a shape is, when it's beside one (`madeBeside`),
    /// settled, the default tool back unless the tool is locked, services told (`didPlace`) and an editing
    /// placement's shape edited. The step stays open while the new shape is edited, so what is typed into it is
    /// the one step. The one insertion spot: a tool's insert calls it. Returns the shape's id; nil, and nothing
    /// done, for shapes waiting to be placed, a press under way, nowhere to put it (no view, and no spot given), or
    /// a board or container that takes nothing (heard refused, so it shakes). Beside shapes that stand in a line it's right under the last
    /// of them, in the line.
    @discardableResult
    public func insert(_ placement: Placement, named step: String, beside shapes: [ShapeID]) -> ShapeID? {
        guard session == nil, !isPlacingLater else { return nil }
        var placement = placement
        let line = lineSpot(after: shapes)
        guard let frame = line == nil ? insertionFrame(of: placement.size, beside: shapes) : .zero else { return nil }
        if shapes.count == 1, let neighbor = document[shapes[0]], let made = registry.madeBeside(placement.kind) {
            placement = placement.mapping { made($0, neighbor) }
        }
        if let line {
            placingBeside = shapes
            defer { placingBeside = [] }
            return insert(placement, named: step, at: line)
        }
        endEditing()
        placingBeside = shapes
        defer { placingBeside = [] }
        return putInserted(placement, in: frame, named: step) { [unowned self] in insertionFrame(of: $0, beside: shapes) }
    }

    /// What every insert ends in: the shape put down in `frame`. In a group, as a press is for a placing
    /// tool: the step stays open while the new shape is edited, so what is typed into it is the one step.
    private func putInserted(_ placement: Placement, in frame: CGRect, named step: String, spot: PlacementSpot? = nil) -> ShapeID? {
        var placed: ShapeID?
        undoHistory.group(step) {
            placed = place(placement, in: frame, spot: spot)
        }
        return placed
    }

    /// Where Insert puts a shape of `size` beside `shapes` (world units): the frame the insertion spot gives
    /// (`registrar.insertionSpot`), else, with none, one centered in the view's clear part (`unobscuredViewport`). Nil for
    /// nowhere (no view, and no spot given). For a plugin that puts its own shape down where Insert would (rows taken out
    /// into a new table).
    public func insertionFrame(of size: CGSize, beside shapes: [ShapeID]) -> CGRect? {
        let view = unobscuredViewport
        return registry.insertionSpot?(self, size, shapes) ?? (view.isEmpty ? nil : CGRect(center: CGPoint(x: view.midX, y: view.midY), size: size))
    }

    /// The tool ⇧↩ puts a shape down with, beside these shapes: the placing tool of the kind they all are (the
    /// first that places it), else the tool a plugin claimed for any other selection (`registrar.insertsBesideByDefault`:
    /// nothing selected, an arrow, which no tool places, or shapes of several kinds). A tool this file doesn't have
    /// on (a kit that's off here) or the board can't use isn't picked, so a kind of an off kit gets the claim's.
    /// Nil when neither is available, and for shapes of a kind that's placed without a tool (`placedWithoutTool`),
    /// which `insertBeside` puts down one of.
    public func toolBeside(_ shapes: [ShapeID]) -> ToolID? {
        if case .tool(let tool) = whatGoesBeside(shapes) { tool } else { nil }
    }

    /// What ⇧↩ puts down beside shapes: a tool's, or a shape of their kind, which no tool places.
    private enum Beside {
        case tool(ToolID)
        case placement(Placement)
    }

    private func whatGoesBeside(_ shapes: [ShapeID]) -> Beside? {
        var kinds: Set<ShapeKind> = []
        for id in shapes { if let record = document[id] { kinds.insert(record.kind) } }
        if kinds.count == 1, let kind = kinds.first {
            if let tool = registry.placingTool(for: kind), canInsert(tool) { return .tool(tool) }
            if !isBoardReadOnly, !isPlacingLater, let placement = contributions(to: CorePoints.Placements.self, for: kind).first(where: { !$0.isOnlyByPrograms }) {
                return .placement(placement)
            }
        }
        return registry.insertsBesideByDefault.flatMap { canInsert($0) ? .tool($0) : nil }
    }

    /// Whether ⇧↩ can put a shape down beside these shapes (`insertBeside`).
    public func canInsertBeside(_ shapes: [ShapeID]) -> Bool { whatGoesBeside(shapes) != nil }

    /// Puts down beside these shapes what ⇧↩ does: what a tool places (`toolBeside`), else a shape of their one kind,
    /// which no tool places, each as `insert(_:beside:)` puts one down. Whether it did.
    @discardableResult
    public func insertBeside(_ shapes: [ShapeID]) -> Bool {
        switch whatGoesBeside(shapes) {
        case .tool(let tool): insert(tool, beside: shapes)
        case .placement(let placement): insert(placement, named: "Add \(registry.label(of: placement.kind).name)", beside: shapes) != nil
        case nil: false
        }
    }

    /// The container ⌘↩ puts a shape in for these: the one they all are, or are in, that keeps a line. Nil for none.
    private func holderInserting(_ shapes: [ShapeID]) -> ShapeID? {
        let context = shapeContext
        var holders: Set<ShapeID?> = []
        for id in shapes { holders.insert(context.line(in: id) == nil ? context.lineHolder(of: id) : id) }
        return holders.count == 1 ? holders.first! : nil
    }

    /// Whether ⌘↩ can put a shape down in the container these are, or are in (`insertInside`).
    public func canInsertInside(_ shapes: [ShapeID]) -> Bool { toolBeside([]) != nil && holderInserting(shapes) != nil }

    /// Puts what ⇧↩ puts down with nothing selected (a note) in the container these shapes are, or are in, that keeps a line: first in it, or
    /// at `point`, where one is given (a right-click's). As `insert(_:at:)` puts one down. Whether it did.
    @discardableResult
    public func insertInside(_ shapes: [ShapeID], at point: CGPoint? = nil) -> Bool {
        guard let tool = toolBeside([]), let holder = holderInserting(shapes) else { return false }
        return if let point { insert(tool, at: point) } else { insert(tool, at: LineSpot(in: holder)) }
    }

    /// What Insert's item for it is called now: "New Note in Inbox"; "New Shape Inside" while there's nothing it would do.
    public func insertInsideTitle(_ shapes: [ShapeID]) -> String {
        guard let tool = toolBeside([]), let label = registry.tools.first(where: { $0.id == tool })?.label,
              let holder = holderInserting(shapes).flatMap({ document[$0] }) else { return "New Shape Inside" }
        return "New \(label) in \(registry.label(of: holder.kind).name)"
    }

    /// Insert › New (the kind) Beside: what the item is called now, for what it would put down: "New Table Beside"
    /// with a selection, "New Note" with none (nothing to be beside); "New Shape Beside" when there's nothing.
    public func insertBesideTitle(_ shapes: [ShapeID]) -> String {
        let label: String? = switch whatGoesBeside(shapes) {
        case .tool(let tool): registry.tools.first { $0.id == tool }?.label
        case .placement(let placement): registry.label(of: placement.kind).name
        case nil: nil
        }
        guard let label else { return "New Shape Beside" }
        return shapes.isEmpty ? "New \(label)" : "New \(label) Beside"
    }
}
