import Canvas
import ContextMenus

// A turn's menu reads top to bottom as the design's: what asks it again, what keeps it, what deletes it, then the card's own items. Two parts
// fill it, so the groups are said here.

/// Run Again from a turn, and Edit.
enum TurnMenuGroup {}
extension TurnMenuGroup: MenuGroup {
    static var order: Order<Self> { .before(TurnKeepMenuGroup.self) }
}

/// Keeping and copying an answer: of the turn the menu is over, else the last.
enum TurnKeepMenuGroup {}
extension TurnKeepMenuGroup: MenuGroup {
    static var order: Order<Self> { .before(TurnDeleteMenuGroup.self) }
}

/// Delete from Here, apart from the rest.
enum TurnDeleteMenuGroup {}
extension TurnDeleteMenuGroup: MenuGroup {
    static var order: Order<Self> { .before(ShapeMenuGroup.self) }
}
