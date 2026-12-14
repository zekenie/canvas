import Canvas
import ContextMenus
import CoreGraphics
import Titles
import Transform

// Create Database: a database around the selection, in the selection's menu and as `/database` (MakingCommands.swift) makes one.
// It's the kit's, gone from a file with it off.

extension CanvasCommand {
    /// Create Database: a database around the selection, as Create Frame puts a frame round it.
    public static let createDatabase: CanvasCommand = "createDatabase"
}

/// Create Database's group in a context menu: with Create Frame's, after what turns a shape into another.
public enum DatabaseMenuGroup {}
extension DatabaseMenuGroup: MenuGroup {
    public static var order: Order<Self> { .after(TransformMenuGroup.self) }
}

extension CanvasEditor {
    /// Puts a database called `name` (nil: untitled) down around these shapes in one step, "Create Database": holding
    /// them where they are, `DatabaseStyle.padding` past them, never under its smallest size, selected (the core's
    /// `place(_:around:)`, as Create Frame's), an untitled one's name typed as it lands; all or nothing, a locked shape
    /// among them leaving it all as it was, and shaking. Around nothing, an empty one goes down in view, where Insert puts
    /// one.
    func createDatabase(named name: String?, around ids: [ShapeID]) {
        guard let placement = registry.placement(for: Database.kind) else { return }
        undoHistory.group(DatabaseStyle.createStep) {
            guard !ids.isEmpty else {
                insert(name.map { placement.setting(TitleProperty.self, to: $0).unedited() } ?? placement, named: DatabaseStyle.createStep, beside: [])
                return
            }
            var record = AnyShapeRecord(ShapeRecord(Database()))
            record[TitleProperty.self] = name
            place(record, around: ids, padding: DatabaseStyle.padding, minimumSize: placement.minimumSize, editing: name == nil)
        }
    }
}

extension PluginRegistrar {
    /// Create Database, the command and its item in the menu of shapes that hold a table or an enum, run on its shapes,
    /// never mid-press or while a shape is edited.
    mutating func createDatabaseCommand() {
        command(.createDatabase, title: DatabaseStyle.createStep, runs: .whenIdle, isEnabled: { subject in
            let document = subject.editor.document
            return subject.shapes.contains { id in document[id].map { [DatabaseTable.kind, DatabaseEnum.kind].contains($0.kind) } ?? false }
        }) { $0.editor.createDatabase(named: nil, around: $0.shapes) }
        contextMenuForCanvas {
            MenuItem(command: .createDatabase, in: DatabaseMenuGroup.self)
        }
    }
}
