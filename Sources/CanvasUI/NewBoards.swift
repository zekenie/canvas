import AppKit
@_spi(Host) import Canvas
import SwiftUI

// The files plugins can start (`NewFiles`, File ▸ New from …): the submenus' items, the board an item makes, open in its own window
// and unedited, and the small window an item asks in first.

extension BoardMenus {
    /// Each submenu of files plugins can start, in plugin order, for File, under New.
    static func newFiles(_ registry: Registry) -> [NSMenuItem] {
        var titles: [String] = [], items: [String: [NSMenuItem]] = [:]
        for file in registry.newFiles {
            let item = NSMenuItem(title: file.title, action: #selector(NewBoards.start(_:)), keyEquivalent: "")
            item.target = NewBoards.shared
            item.representedObject = file
            if items[file.menu] == nil { titles.append(file.menu) }
            items[file.menu, default: []].append(item)
        }
        return titles.map { title in
            let menu = NSMenu(title: title), item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            items[title]!.forEach(menu.addItem)
            item.submenu = menu
            return item
        }
    }
}

/// What File ▸ New from …'s items run: they are the app's, there with no board open, so no window answers them.
@MainActor
public final class NewBoards: NSObject {
    public static let shared = NewBoards()
    /// The window an item asks in, one at a time, while it's open.
    public private(set) var asking: NSWindow?
    /// The item it's open for, and a number for each window made, so a form hands over once and only from its own window.
    private var askingFor: (menu: String, title: String)?
    private var askings = 0
    /// Shows a board made, and brings forward a window that asks; tests put in their own.
    public var show: @MainActor (BoardDocument) -> Void = { $0.openWindow() }
    public var bringForward: @MainActor (NSWindow) -> Void = { $0.makeKeyAndOrderFront(nil) }

    @objc func start(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? NewFileItem else { return }
        if let file = item.file { open(file()) } else { ask(item) }
    }

    /// A new board started as `file` says, in its window.
    private func open(_ file: NewFile) {
        do {
            let board = try BoardDocument(type: BoardConfiguration.typeIdentifier)
            board.start(file)
            show(board)
        } catch {
            NSApp.presentError(error)
        }
    }

    /// The item's form in a window of its own, which closes as the form hands over a file, or none. Asked for again while
    /// it's open, it's that window, with what was typed in it; another item's takes its place.
    private func ask(_ item: NewFileItem) {
        if let asking, let askingFor, askingFor == (item.menu, item.title) { return bringForward(asking) }
        asking?.close()
        guard let form = item.form else { return }
        askings += 1
        let number = askings
        let view = form { [weak self] file in
            guard let self, let window = asking, askings == number else { return }
            window.close()
            if let file { open(file) }
        }
        let controller = NSHostingController(rootView: view)
        controller.view.setFrameSize(controller.view.fittingSize)
        let window = SecondaryWindow(contentViewController: controller)
        window.title = item.title.hasSuffix("…") ? String(item.title.dropLast()) : item.title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        (asking, askingFor) = (window, (item.menu, item.title))
        bringForward(window)
    }
}

extension NewBoards: NSWindowDelegate {
    /// Closed however it was (Escape, its close button, ⌘W, or by the form), the next asking makes a new one.
    public func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === asking else { return }
        (asking, askingFor) = (nil, nil)
    }
}
