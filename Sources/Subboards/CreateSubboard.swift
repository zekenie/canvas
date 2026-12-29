import Canvas
import CoreGraphics
import Scheduling
import SlashCommands

extension CanvasEditor {
    /// Puts an untitled subboard down where these shapes are, taking them onto its board (the core's
    /// `place(_:taking:)`), in one step named "Create Subboard": a subboard's size, its top-left corner at
    /// theirs, as Turn into Subboard puts one at a frame's, in the frame they're all in, where the lowest
    /// of them was in the stack; they go onto its board where they are, with what they hold and the arrows
    /// between them. Selected, its name typed as it lands; the board shown stays. A locked one that would
    /// move leaves it all as it was, and shakes. On a day's hours it takes the time those in slots had between them, from when the first
    /// starts to when the last ends, and lies there, wherever the others were.
    func createSubboard(for ids: [ShapeID]) {
        let hours = hours(on: board), timed = hours == nil ? [] : ids.compactMap { document[$0] }.filter { $0[SlotProperty.self] != nil }
        let slots = timed.compactMap { $0[SlotProperty.self] }
        undoHistory.group("Create Subboard") {
            guard let sub = place(ShapeRecord(Subboard(frame: CGRect(origin: .zero, size: Subboard.defaultSize))), taking: ids, editing: true),
                  let hours, let start = slots.map(\.start).min(), let end = slots.map(\.end).max() else { return }
            let slot = Slot(start: start, end: end), x = timed.compactMap { $0.box?.minX }.min() ?? hours.origin.x
            transact("Create Subboard") { transaction in
                transaction.update(sub, as: Subboard.self) {
                    $0[SlotProperty.self] = slot
                    $0.props.frame.origin = CGPoint(x: x, y: hours.frame(of: slot).minY)
                }
            }
        }
    }
}

extension PluginID {
    public static let subboardSlash: PluginID = "subboard-slash"
}

/// `/create-subboard`: a subboard made for the shapes it's typed for, holding them on its board
/// (`createSubboard(for:)`), in the command bar (the shapes selected, or every shape on the board with
/// none) or on a line of a shape's text (that shape), on the kinds whose shapes a board takes (those with a
/// box, `forShapes(adopting: .box)`), so a selection's arrow isn't among them (`2 of 3`), though one between
/// two of them goes along. It makes `SubboardsPlugin`'s kind and goes with it. A plugin value of its own so
/// that it comes after the plugins whose every-shape commands a note lists before it (Moving's):
/// `SubboardsPlugin` is among the kinds, before Titles, and a command of its plugin would head every
/// shape's list, before `title` and `lock`.
public struct SubboardSlashPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .subboardSlash }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(adopting: .box) { boxes in
            boxes.slashCommands {
                // Never on a read-only shape, as any command that isn't a declared one: the bar lists no row
                // that can only be refused.
                SlashCommand.together("create-subboard") { ids, _, editor in editor.createSubboard(for: ids) }
            }
        }
    }
}
