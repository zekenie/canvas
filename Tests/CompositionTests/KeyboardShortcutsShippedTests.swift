import AppKit
import Canvas
import CanvasUI
import Keyboard
import LanguageModels
import ShippedTesting
import TestKit

// The Keyboard Shortcuts window as the app opens it: the shipped plugins' keys and the menu bar's,
// none of it written by hand, so a key a plugin adds is listed with no change to the window.

@MainActor let keyboardShortcutsShippedTests = Suite("Keyboard Shortcuts window, shipped", [
    test("every key the app answers is listed exactly once, each named: every shortcut a shipped plugin registers, every key in the menu bar, and the hints") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try ShippedPlugins.registry(pasteboard: pasteboard, model: ScriptedLanguageModel())
        let menus = BoardMenus.make(appName: "Infinite Canvas", registry: registry)
        // Every kit on: the keys of the kits' plugins are listed too (a file with a kit off lists none of its).
        let kitsOn = Set(registry.kits.map(\.id))
        let sections = KeyboardShortcutsWindow(registry: registry, menu: { menus.main }, kits: { kitsOn }, autosaveName: nil).sections
        let listed = sections.flatMap { $0.rows.flatMap(\.keys) }
        expectEqual(listed.count, Set(listed).count, "no key twice: \(listed)")
        for row in sections.flatMap(\.rows) { expect(!row.title.isEmpty && !row.keys.isEmpty, "\(row)") }
        let arrows: Set<Character> = [KeyChord.leftArrow.key, KeyChord.upArrow.key, KeyChord.rightArrow.key, KeyChord.downArrow.key]
        for shortcut in registry.shortcuts {
            let written = shortcut.chord.description
            let folded = String(written.dropLast()) + (arrows.contains(shortcut.chord.key) ? "←↑→↓" : "1–9")
            let folds = arrows.contains(shortcut.chord.key) || "123456789".contains(shortcut.chord.key)
            expect(listed.contains(written) || (folds && listed.contains(folded)), "\(written), \(shortcut.action), is listed")
        }
        @MainActor func items(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { $0.submenu.map(items) ?? [$0] } }
        for item in items(menus.main) {
            guard let key = KeyboardShortcutSection.key(of: item) else { continue }
            expect(listed.contains(key), "\(item.title), \(key), is listed")
        }
        for hint in registry.keyboardHelp where hint.place == .pointer || hint.place == .text {
            expect(hint.keys.allSatisfy(listed.contains), "\(hint.title) is listed")
        }
        let rowTitles: Set = ["Next Row; on an Empty Row, Finish", "Move the Row", "Delete the Row", "New Shape Beside It"]
        let rowHints = registry.keyboardHelp.filter { rowTitles.contains($0.title) }
        expectEqual(rowHints.count, 4, "the hints of a row, the engineering kit's")
        let rowKeys = rowHints.flatMap(\.keys)
        expect(rowKeys.allSatisfy(listed.contains), "a row's keys, with the engineering kit on")
        let bare = KeyboardShortcutsWindow(registry: registry, menu: { menus.main }, kits: { [] }, autosaveName: nil).sections.flatMap { $0.rows.flatMap(\.keys) }
        expect(rowKeys.allSatisfy { !bare.contains($0) }, "and none with it off, as in a new file")
    },
    test("each key is filed where a person looks for it: a tool's under Tools, a command's with the menu item that runs it, the rest under the canvas, the pointer and text") {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let registry = try ShippedPlugins.registry(pasteboard: pasteboard, model: ScriptedLanguageModel())
        let menus = BoardMenus.make(appName: "Infinite Canvas", registry: registry)
        let sections = KeyboardShortcutsWindow(registry: registry, menu: { menus.main }, autosaveName: nil).sections
        expectEqual(sections.map(\.title), ["Tools", "Infinite Canvas", "File", "Edit", "Insert", "Arrange", "View", "Go", "Window", "Help", "Canvas", "Pointer", "Editing Text"])
        @MainActor func row(_ section: String, _ title: String) -> [String]? {
            sections.first { $0.title == section }?.rows.first { $0.title == title }?.keys
        }
        expectEqual(row("Tools", "Select"), ["V"])
        expectEqual(row("Tools", "Note"), ["N"])
        expectEqual(row("Edit", "Delete"), ["⌫", "⌦"], "Delete's keys with its item, which has none of its own")
        expectEqual(row("Edit", "Undo"), ["⌘Z"])
        expectEqual(row("Insert", "Connect"), ["⌘L"], "⌘L is filed with the Insert item that runs it, which a note's words reach it by")
        expectEqual(row("Edit", "Find Previous"), ["⇧⌘G"], "a submenu's items in its menu")
        expectEqual(row("Go", "Open Selection"), ["⌘↓", "↩", "⌤", "⌥↩"], "Return and Enter open the selection too, and Return with ⌥ (what waiting shapes are laid out by)")
        expectEqual(row("Go", "Back"), ["⌘[", "⌃-"], "the Mac's key, then VS Code's, which a hidden item of Go answers and no row lists twice")
        expectEqual(row("Go", "Forward"), ["⌘]", "⌃_"], "⌃⇧- types ⌃_ on a US keyboard")
        expectEqual(row("Go", "Next Issue"), ["⌘'"], "the issue walk's items, in Go with their keys")
        expectEqual(row("Go", "Previous Issue"), ["⌘\""], "registered as the \" chord with ⌘, written as the chord is, as ⌘? is")
        expectEqual(row("Go", "Issue List"), ["⌃⌘'"])
        expectEqual(row("Go", "Ignore Issue"), ["⌥⌘'"])
        expect(row("Go", "End Issue Walk") == nil, "End Issue Walk has no key, so no row: its item is in the menu bar")
        expectEqual(row("Go", "Go to Pinned Shape"), ["⇧X"])
        expectEqual(row("Go", "Go to Highlight"), ["⇧H"])
        expectEqual(row("View", "Pin Connections"), ["X"])
        expectEqual(row("Canvas", "Pin What Points to It"), ["⌥X"], "beside the item's own X, the lights with keys of their own")
        expectEqual(row("Canvas", "Pin Mentions"), ["⌃⌥X"])
        expectEqual(row("View", "Zoom to Fit"), ["⇧1"])
        expectEqual(row("View", "Zoom In"), ["⌘=", "="], "the menu's key and the plain one, held to repeat")
        expectEqual(row("View", "Zoom Out"), ["⌘-", "-"])
        expectEqual(row("View", "Actual Size"), ["⌘0", "⇧0"])
        expectEqual(row("View", "Focus Inspector"), ["⌥⌘I"], "a menu item of the window's own: its key from the menu bar")
        expectEqual(row("View", "Show Sidebar"), ["⌃⌘S"])
        expectEqual(row("View", "Focus Sidebar"), ["⌥⌘S"])
        expectEqual(row("View", "Focus Next Pane"), ["F6"])
        expectEqual(row("View", "Focus Previous Pane"), ["⇧F6"])
        expectEqual(row("Edit", "Paste at Pointer"), ["⇧⌘V"], "Clipboard's command, with the item that runs it")
        expectEqual(row("Edit", "Paste as Note"), ["⌥⇧⌘V"], "Clipboard's command, with the item that runs it")
        expectEqual(row("Edit", "Copy as Image"), ["⇧⌘C"], "the window's own item, its key from the menu bar")
        expectEqual(row("Canvas", "Tool Lock"), ["Q"], "a key that runs no command, under the canvas")
        expectEqual(row("Canvas", "Run a Command"), ["/"], "the command bar's: no menu item runs it")
        expectEqual(row("Help", "Keyboard Shortcuts"), ["⌥⌘/"])
        expectEqual(row("Arrange", "Group"), ["⌥⌘G"])
        expectEqual(row("Arrange", "Bring to Front"), ["]"], "the shape commands with a fixed item are filed with it")
        expectEqual(row("Arrange", "Bring Forward"), ["⌥]"])
        expectEqual(row("Arrange", "Send Backward"), ["⌥["])
        expectEqual(row("Arrange", "Send to Back"), ["["])
        expectEqual(row("Canvas", "Lock or Unlock"), ["⇧L"], "no menu bar item runs it (the Shape menu is empty here, and its items run no command a key finds): the canvas's")
        expectEqual(row("Canvas", "Create Frame"), ["⇧⌘F"])
        expectEqual(row("Canvas", "Nudge, Pan or Step Rows"), ["←↑→↓", "⇧←↑→↓"])
        expectEqual(row("Canvas", "Resize or Move Rows"), ["⌥←↑→↓", "⌥⇧←↑→↓"])
        expectEqual(row("Canvas", "Page Up"), ["⇞"], "a command with no menu item: the canvas's")
        expectEqual(row("Canvas", "Page Down"), ["⇟"])
        expectEqual(row("Canvas", "Start of Board"), ["↖"])
        expectEqual(row("Canvas", "End of Board"), ["↘"])
        expectEqual(row("Insert", "New Shape Beside"), ["⇧↩"], "Insert › New Shape Beside's key, filed with its item")
        expectEqual(row("Insert", "Note"), nil, "Insert › Note has no key of its own")
        expectEqual(row("Canvas", "Cancel"), ["⎋", "⌘."])
        expectEqual(row("Canvas", "Next Shape"), ["⇥"])
        expectEqual(row("Canvas", "Previous Shape"), ["⇧⇥"])
        expectEqual(row("Canvas", "Select Nearest Shape"), ["⌥⌘←↑→↓"], "the four arrows are one key")
        expectEqual(row("Canvas", "Add Nearest Shape to Selection"), ["⌥⇧⌘←↑→↓"])
        expectEqual(row("Go", "Enclosing Board"), ["⌘↑"], "named as the command is, whatever step its item names")
        expectEqual(row("Pointer", "Drag a Copy"), ["⌥ Drag"])
        expectEqual(row("Canvas", "Mention a Shape"), ["@"], "on a prompt's empty row and in text alike: listed once")
    },
])
