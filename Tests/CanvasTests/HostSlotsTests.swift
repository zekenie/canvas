import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import SwiftUI
import TestKit

// The host's slots, with contributors of the tests' own: what a plugin says, and what the host
// reads back. No window here: CanvasUITests place them (`BoardChrome`, the tool picker, Settings,
// the command server's commands).

/// What a view was handed as it was made, and what a test's contributors note and are told.
@MainActor private final class Handed {
    var editor: CanvasEditor?
    var onExit: (@MainActor () -> Void)?
    var content = false
    var wanted = false
    var dismissed = 0
    var exits = 0
    var made: [String] = []
    func note(_ editor: CanvasEditor, _ onExit: @escaping @MainActor () -> Void) {
        self.editor = editor
        self.onExit = onExit
    }
}

/// The line the registry's report gives a plugin, less its id.
@MainActor private func report(_ registry: Registry, of plugin: String) -> String? {
    registry.report.split(separator: "\n").first { $0.hasPrefix(plugin + " ") }.map { String($0.dropFirst(plugin.count)).trimmingCharacters(in: .whitespaces) }
}

@MainActor let hostSlotsTests = Suite("Host slots", [
    test("views over the canvas come in plugin order, each with where it sits and what it covers; the most covered is what a fit leaves clear") {
        let top = Contributor(id: "top") { $0.hostOverlay(alignment: .top, coveredTop: { $0.isRoot ? 0 : 35 }) { _, _ in Text("top") } }
        let middle = Contributor(id: "middle") { $0.hostOverlay { _, _ in Text("middle") } }
        let low = Contributor(id: "low") { $0.hostOverlay(alignment: .top, coveredTop: { _ in 20 }) { _, _ in Text("low") } }
        let registry = try Registry(plugins: [top, middle, low])
        let inside = BoardID(owner: ShapeID())
        expectEqual(registry.hostOverlays.map(\.alignment), [.top, .center, .top])
        expectEqual(registry.hostOverlays.map { $0.coveredTop(inside) }, [35, 0, 20])
        expectEqual(registry.hostCoveredTop(on: inside), 35)
        expectEqual(registry.hostCoveredTop(on: .root), 20)
        expectEqual(report(registry, of: "middle"), "host overlay")
        let none = try Registry(plugins: [])
        expectEqual(none.hostOverlays.count, 0)
        expectEqual(none.hostCoveredTop(on: inside), 0, "nothing over the canvas covers nothing")
    },
    test("a view is made for a window's canvas: handed its editor, and the way to give the keyboard back") {
        let handed = Handed()
        let plugin = Contributor(id: "view") { registrar in
            registrar.hostOverlay { editor, onExit in
                let _ = handed.note(editor, onExit)
                Text("view")
            }
        }
        let registry = try Registry(plugins: [plugin])
        let editor = CanvasEditor(registry: registry, file: CanvasFile(), scheduler: ManualScheduler())
        expect(handed.editor == nil, "not made until the window asks")
        _ = try require(registry.hostOverlays.first).view(for: editor, onExit: { handed.exits += 1 })
        expect(handed.editor === editor)
        handed.onExit?()
        expectEqual(handed.exits, 1)
    },
    test("the sidebar: none unless a plugin gives one, made only when the window asks, its keyboard entry as given, and a second is a conflict") {
        expect(try Registry(plugins: []).hostSidebar == nil)
        let handed = Handed()
        let entry = NSView()
        let list = Contributor(id: "list") { registrar in
            registrar.hostSidebar(keyboardEntry: { _ in entry }) { editor, onExit in
                let _ = handed.note(editor, onExit)
                Text("list")
            }
        }
        let registry = try Registry(plugins: [list])
        let editor = CanvasEditor(registry: registry, file: CanvasFile(), scheduler: ManualScheduler())
        let sidebar = try require(registry.hostSidebar)
        expect(handed.editor == nil, "not made until the window asks")
        _ = sidebar.view(for: editor, onExit: { handed.exits += 1 })
        expect(handed.editor === editor)
        handed.onExit?()
        expectEqual(handed.exits, 1)
        expect(sidebar.keyboardEntry?(editor) === entry)
        expectEqual(report(registry, of: "list"), "host sidebar")
        let plain = Contributor(id: "plain") { $0.hostSidebar { _, _ in Text("plain") } }
        expect(try require(try Registry(plugins: [plain]).hostSidebar).keyboardEntry == nil, "none named: the window looks for one")
        expectThrows(RegistryError.conflict(point: "HostSidebars", key: "sidebar", plugins: ["list", "plain"])) {
            _ = try Registry(plugins: [list, plain])
        }
    },
    test("the inspector: none unless a plugin gives one, with something to show and wanted only when it says, and a second is a conflict") {
        expect(try Registry(plugins: []).hostInspector == nil)
        let handed = Handed()
        let panel = Contributor(id: "panel") { registrar in
            registrar.hostInspector(shownWhile: { _ in handed.content }, isRequested: { _ in handed.wanted },
                                    onDismiss: { _ in handed.dismissed += 1 }) { editor, onExit in
                let _ = handed.note(editor, onExit)
                Text("panel")
            }
        }
        let registry = try Registry(plugins: [panel])
        let editor = CanvasEditor(registry: registry, file: CanvasFile(), scheduler: ManualScheduler())
        let inspector = try require(registry.hostInspector)
        expect(!inspector.shownWhile(editor))
        handed.content = true
        expect(inspector.shownWhile(editor))
        expect(!inspector.isRequested(editor))
        handed.wanted = true
        expect(inspector.isRequested(editor))
        inspector.onDismiss(editor)
        expectEqual(handed.dismissed, 1)
        _ = inspector.view(for: editor, onExit: {})
        expect(handed.editor === editor)
        expectEqual(report(registry, of: "panel"), "host inspector")
        let plain = Contributor(id: "plain") { $0.hostInspector { _, _ in Text("plain") } }
        let unasked = try require(try Registry(plugins: [plain]).hostInspector)
        expect(!unasked.isRequested(editor), "one that never says it's wanted is the person's to show")
        expect(unasked.shownWhile(editor), "and one that never says when it has something to show always has")
        expectThrows(RegistryError.conflict(point: "HostInspectors", key: "inspector", plugins: ["panel", "plain"])) {
            _ = try Registry(plugins: [panel, plain])
        }
    },
    test("the window's subtitle is what one plugin says of the board shown, nil without one; a second is a conflict") {
        let bare = try Registry(plugins: [])
        let editor = CanvasEditor(registry: bare, file: CanvasFile(), scheduler: ManualScheduler())
        expectEqual(bare.windowSubtitle(for: editor), nil)
        let naming = Contributor(id: "naming") { $0.windowSubtitle { $0.board.isRoot ? nil : "Inside" } }
        let registry = try Registry(plugins: [PocketsPlugin(), naming])
        let pocket = ShapeRecord(Pocket(CGRect(x: 0, y: 0, width: 100, height: 60)))
        let file = CanvasFile(root: CanvasDocument(shapes: [AnyShapeRecord(pocket)]), children: [pocket.id: CanvasDocument()])
        let nested = CanvasEditor(registry: registry, file: file, scheduler: ManualScheduler())
        expectEqual(registry.windowSubtitle(for: nested), nil, "none on the root")
        expect(nested.showBoard(BoardID(owner: pocket.id)))
        expectEqual(registry.windowSubtitle(for: nested), "Inside")
        expectEqual(report(registry, of: "naming"), "window subtitle")
        let again = Contributor(id: "again") { $0.windowSubtitle { _ in "Again" } }
        expectThrows(RegistryError.conflict(point: "WindowSubtitles", key: "subtitle", plugins: ["naming", "again"])) {
            _ = try Registry(plugins: [naming, again])
        }
    },
    test("the files plugins can start come in plugin order, made as asked or by a form; a title once a menu") {
        let handed = Handed()
        let days = Contributor(id: "days") { registrar in
            registrar.newFile("Today", in: "New from Days") {
                handed.made.append("Today")
                return NewFile(name: "Monday") { _ in }
            }
            registrar.newFile("Range…", in: "New from Days") { done in Button("Make") { done(NewFile(name: "Range") { _ in }) } }
        }
        let registry = try Registry(plugins: [days])
        expectEqual(registry.newFiles.map(\.title), ["Today", "Range…"])
        expect(handed.made.isEmpty, "none made until it's chosen")
        expectEqual(registry.newFiles[0].file?().name, "Monday")
        expect(registry.newFiles[0].form == nil && registry.newFiles[1].file == nil && registry.newFiles[1].form != nil)
        let again = Contributor(id: "again") { $0.newFile("Today", in: "New from Days") { NewFile(name: "") { _ in } } }
        expectThrows(RegistryError.conflict(point: "NewFiles", key: "New from Days › Today", plugins: ["days", "again"])) {
            _ = try Registry(plugins: [days, again])
        }
    },
    test("settings panes come in plugin order, each made when asked; a title once") {
        let handed = Handed()
        let keys = Contributor(id: "keys") { registrar in
            registrar.settingsPane("Keys") {
                let _ = handed.made.append("Keys")
                Text("keys")
            }
        }
        let looks = Contributor(id: "looks") { registrar in
            registrar.settingsPane("Looks") {
                let _ = handed.made.append("Looks")
                Text("looks")
            }
        }
        let registry = try Registry(plugins: [keys, looks])
        expectEqual(registry.settingsPanes.map(\.title), ["Keys", "Looks"])
        expectEqual(handed.made, [], "none made until the window opens")
        _ = registry.settingsPanes[1].view()
        expectEqual(handed.made, ["Looks"])
        expectEqual(report(registry, of: "keys"), "settings pane Keys")
        expectEqual(try Registry(plugins: []).settingsPanes.count, 0)
        let twice = Contributor(id: "twice") { $0.settingsPane("Keys") { Text("again") } }
        expectThrows(RegistryError.conflict(point: "SettingsPanes", key: "Keys", plugins: ["keys", "twice"])) {
            _ = try Registry(plugins: [keys, twice])
        }
    },
    test("a tool's tip is what one plugin says of it, else its label; a second is a conflict") {
        let tiles = try Registry(plugins: [TilesPlugin()])
        let tool = try require(tiles.tools.first { $0.id == ToolID(placing: Tile.kind) })
        expectEqual(tiles.toolTip(for: tool), tool.label)
        let tips = Contributor(id: "tips") { $0.toolTips { tool, registry in "\(tool.label), one of \(registry.tools.count)" } }
        let registry = try Registry(plugins: [TilesPlugin(), tips])
        expectEqual(registry.toolTip(for: tool), "\(tool.label), one of \(registry.tools.count)")
        expectEqual(report(registry, of: "tips"), "tool tips")
        let again = Contributor(id: "again") { $0.toolTips { tool, _ in tool.label } }
        expectThrows(RegistryError.conflict(point: "ToolTips", key: "tool tips", plugins: ["tips", "again"])) {
            _ = try Registry(plugins: [tips, again])
        }
    },
    test("the Keyboard Shortcuts window's rows: the plugin that keeps the keys gives its own off the built registry, then come the hints, in plugin order, each row once; none without either; a second list is a conflict") {
        let core = try Registry(plugins: [TilesPlugin()])
        expectEqual(core.keyboardHelp, [], "no list, and no hints")
        let rows = Contributor(id: "rows") { $0.keyboardHelp { registry, _ in [KeyboardHelpRow(keys: ["⌘K"], title: "\(registry.tools.count) tools", place: .canvas)] } }
        let hints = Contributor(id: "hints") { registrar in
            registrar.keyHint("⌥ Drag", "Drag a Copy", while: .pointer)
            registrar.keyHint("⌥ Drag", "Drag a Copy", while: .pointer)
            registrar.keyHint("⌘↩", "Finish Editing", while: .text)
        }
        let registry = try Registry(plugins: [TilesPlugin(), rows, hints])
        expectEqual(registry.keyboardHelp.map(\.title), ["\(registry.tools.count) tools", "Drag a Copy", "Finish Editing"])
        expectEqual(registry.keyboardHelp.map(\.place), [.canvas, .pointer, .text])
        expectEqual(report(registry, of: "rows"), "keyboard help")
        expect(report(registry, of: "hints")?.contains("key hint ⌥ Drag Drag a Copy") == true, report(registry, of: "hints") ?? "no report")
        let again = Contributor(id: "again") { $0.keyboardHelp { _, _ in [] } }
        expectThrows(RegistryError.conflict(point: "KeyboardHelp", key: "keyboard help", plugins: ["rows", "again"])) {
            _ = try Registry(plugins: [rows, again])
        }
    },
    test("what Copy as Image draws is one plugin's: the shapes for a board's editor, and whether there are any, asked apart; none without one, and a second is a conflict") {
        expect(try Registry(plugins: []).imageSource == nil)
        let handed = Handed()
        let pictures = Contributor(id: "pictures") { registrar in
            registrar.imageSource(isAvailable: { editor in editor.document.shapes.count > 1 }) { editor in
                handed.editor = editor
                return editor.document.shapes.map(\.id)
            }
        }
        let h = try EditorHarness(plugins: [FixturesPlugin(), pictures])
        let source = try require(h.editor.registry.imageSource)
        h.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        expect(!source.isAvailable(h.editor), "asked without working out the shapes")
        expect(handed.editor == nil)
        h.add(Box(CGRect(x: 20, y: 0, width: 10, height: 10)))
        expect(source.isAvailable(h.editor))
        expectEqual(source.shapes(for: h.editor).count, 2)
        expect(handed.editor === h.editor, "made for the board's editor it's handed")
        expectEqual(report(h.editor.registry, of: "pictures"), "image source")
        let again = Contributor(id: "again") { $0.imageSource(isAvailable: { _ in false }) { _ in [] } }
        expectThrows(RegistryError.conflict(point: "ImageSources", key: "image source", plugins: ["pictures", "again"])) {
            _ = try Registry(plugins: [pictures, again])
        }
    },
    test("a command is called what its plugin says, and a command nobody claims has no name") {
        let registry = try Registry(plugins: [Contributor(id: "stamps") { $0.command("stamp", title: "Stamp") { _ in } }])
        expectEqual(registry.title(of: "stamp"), "Stamp")
        expectEqual(registry.title(of: .undo), "Undo")
        expectEqual(registry.title(of: .zoomToFit), "Zoom to Fit")
        expectEqual(registry.title(of: "nobody"), nil)
    },
    test("the commands the app's server runs are one plugin's, read off the built registry: none without one, and a second is a conflict") {
        let none = try Registry(plugins: []).hostCommands
        expectEqual(none.specs, [])
        do {
            _ = try awaitResult { try await none.run("count", [:], nil) }
            expect(false, "a command nobody gives is unknown")
        } catch let error as RPCError {
            expectEqual(error.code, RPCError.methodNotFound)
            expectEqual(error.reason, "unknown_command")
        }
        let handed = Handed()
        let line = Contributor(id: "line") { registrar in
            registrar.hostCommands(specs: { registry in
                [CommandSpec(name: "count", summary: "Counts \(registry.tools.count) tools.", scope: .app)]
            }) { _, name, params, editor async throws(RPCError) in
                handed.editor = editor
                return ["name": .string(name), "asked": params]
            }
        }
        let registry = try Registry(plugins: [TilesPlugin(), line])
        let commands = registry.hostCommands
        expectEqual(commands.specs.map(\.name), ["count"])
        expectEqual(commands.specs.first?.summary, "Counts \(registry.tools.count) tools.", "its specs are read off the built registry")
        let editor = CanvasEditor(registry: registry, file: CanvasFile(), scheduler: ManualScheduler())
        let answer = try awaitResult { try await commands.run("count", ["n": 2], editor) }
        expectEqual(answer, ["name": "count", "asked": ["n": 2]])
        expect(handed.editor === editor, "run on the board's editor it's handed")
        expectEqual(report(registry, of: "line"), "host commands")
        let again = Contributor(id: "again") { $0.hostCommands(specs: { _ in [] }) { _, _, _, _ async throws(RPCError) in .null } }
        expectThrows(RegistryError.conflict(point: "HostCommands", key: "commands", plugins: ["line", "again"])) {
            _ = try Registry(plugins: [line, again])
        }
    },
])
