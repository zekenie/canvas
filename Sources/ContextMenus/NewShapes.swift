import Canvas
import Selection

// New: a right-click on empty space offers every shape the toolbar can make, put down where it was clicked.

/// What can be made where an empty space was right-clicked, first in the menu: an item a tool of the
/// toolbar's that places a shape ("New Note"), those in no kit. A kit's are in a group of their own after it
/// (`KitMenuGroup`), as the toolbar has them in a control of their own.
public enum NewMenuGroup {}
extension NewMenuGroup: MenuGroup {
    public static var order: Order<Self> { .before(ShapeMenuGroup.self) }
}

/// A kit's shapes, after those in no kit; two kits' in the order they're joined, a line between them.
enum KitMenuGroup<K: Kit> {}
extension KitMenuGroup: MenuGroup {
    static var order: Order<Self> { .after(NewMenuGroup.self) }
}

/// The items that make a shape, for a menu asked for at a point in empty space (`editor.isEmptySpace(at:)`):
/// one for each tool that places one, in the toolbar's groups and order (`editor.toolGroups`), with the
/// symbol of its button. Each runs the tool's Insert command (`CanvasCommand.insert`) at the click, so it is
/// there while Insert's item is: not for a tool that places nothing, whose kit is off in the file, or on a
/// board that takes nothing. A kind with a tool has its item with no code of its own.
///
/// They are the menu on empty board. Where the menu is some shapes' (an empty frame's inside, hollow space in
/// the box of what's selected), which says what can be done to those, they're in a submenu, New, first.
/// Nothing with no click (a menu bar's Shape menu: the menu bar has Insert).
@MainActor
func newShapeItems(for subject: MenuSubject) -> [MenuEntry<MenuSubject>] {
    guard let point = subject.point, subject.editor.isEmptySpace(at: point) else { return [] }
    let alone = subject.shapes.isEmpty
    let items = subject.editor.toolGroups.flatMap { group in
        group.tools.map { tool in
            MenuItem<MenuSubject>(command: .insert(tool.id), title: alone ? "New \(tool.label)" : tool.label, systemImage: tool.systemImage,
                                  image: tool.image == nil ? nil : tool.picture,
                                  in: group.kit.map { menuGroup(of: $0.type) } ?? NewMenuGroup.self, id: tool.id.rawValue).entry
        }
    }
    return alone ? items : [Submenu("New", in: NewMenuGroup.self) { items }.entry]
}

private func menuGroup<K: Kit>(of _: K.Type) -> any MenuGroup.Type { KitMenuGroup<K>.self }
