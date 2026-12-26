import Canvas
import ContextMenus
import Selection
import SwiftUI

// Sugar, so opting in is one line and never names the extension points.
extension ShapeRegistrar where Definition: BoardOwning {
    /// Opening this kind's shapes shows their boards: a double-click, Return, ⌘↓ and Return on their
    /// picked row (Selection's `opens`), and Open first in their context menu, which runs what ⌘↓ does
    /// (`.openSelection`, on one shape, or into a group of them selected whole). `placeholder` is what
    /// a board is called while its owner has no title (on the path, in the table of contents'
    /// heading), and `systemImage` its symbol.
    ///
    ///     sub.opensBoard(placeholder: "Untitled Subboard", systemImage: "rectangle.stack")
    ///
    /// `whenEmpty`: what opening one does instead while its board has nothing on it, for a kind that stands for something
    /// outside the file (a pull request, on GitHub). Its menu then has Open Board, which shows the board either way, in
    /// place of Open; and following one that is empty (`follow`: Jump To, a crumb) goes to it and opens nothing.
    public mutating func opensBoard(placeholder: String, systemImage: String, whenEmpty: BoardKind.WhenEmpty? = nil) {
        let kind = BoardKind(placeholder: placeholder, systemImage: systemImage, whenEmpty: whenEmpty)
        contribute(kind, to: BoardKinds.self)
        opens("Open") { shape, editor in editor.openBoard(of: shape.id, as: kind) }
        contextMenu { kind.menuItem() }
    }
}

extension PluginRegistrar {
    /// The same for a kind another plugin registers. Its definition must be `BoardOwning`:
    /// the registry refuses the plugin list otherwise (`BoardKinds.check`).
    public mutating func opensBoard<P: ShapeProps>(_: P.Type, placeholder: String, systemImage: String, whenEmpty: BoardKind.WhenEmpty? = nil) {
        let kind = BoardKind(placeholder: placeholder, systemImage: systemImage, whenEmpty: whenEmpty)
        contribute(kind, to: BoardKinds.self, for: .kind(P.kind))
        opens(P.self, "Open") { shape, editor in editor.openBoard(of: shape.id, as: kind) }
        contextMenu(P.self) { kind.menuItem() }
    }
}

extension BoardKind {
    /// Its shapes' menu's item: Open, which does what ⌘↓ does, or Open Board where that may open something else.
    @MainActor
    func menuItem<P: ShapeProps>() -> MenuItem<P> {
        whenEmpty == nil ? MenuItem(command: .openSelection, title: "Open", in: BoardsMenuGroup.self) : MenuItem(command: .openBoard, in: BoardsMenuGroup.self)
    }
}
