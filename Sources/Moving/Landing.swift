import Canvas
import CoreGraphics
import Draw
import DrawScript

// Where moved shapes land is Draw's (its placement for plugins, the solver `canvas draw` places shapes with); this
// is the glue that hands it a `Block`.

extension Surroundings {
    /// `board` as it is now, for `block` to land on, as one box: the box around them all. Nil for a board
    /// the editor can't show.
    init?(on board: BoardID, moving block: Block, in editor: CanvasEditor) {
        guard !block.box.isNull else { return nil }
        self.init(on: board, moving: block.box.size, carrying: block.shapes.map(\.id), held: Array(block.carried), in: editor)
    }

    /// Beside `card`, never on what its board has on its floor (`area`, `editor.boardArea(of:)`: a day's hours, where shapes laid down
    /// take a time). A card on the floor has its room to the right of it, past what's beside it there, so they go right; any
    /// other has the whole floor to keep off.
    func near(_ card: ShapeID, within holder: ShapeID?, clearOf area: CGRect) -> Landing? {
        guard !area.isNull, let bounds = reading.shapes.geometry(of: card)?.bounds else { return near(card, within: holder) }
        if area.intersects(bounds), bounds.minX >= area.minX { return near(card, within: holder, sides: [.right]) }
        return near(bounds, avoiding: [area], within: holder, besides: [card])
    }
}
