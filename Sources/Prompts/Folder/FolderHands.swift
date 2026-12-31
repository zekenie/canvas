import AppKit
import Canvas
import Foundation
import UniformTypeIdentifiers

/// What a skill's folder asks of the Mac besides its files: a folder picked in an open panel, a file shown in the Finder, or opened in an app.
/// Each does nothing unless it's given, so a test, or a picture, opens no window.
@MainActor
public struct FolderHands: Sendable {
    /// What a folder is picked for.
    public enum Purpose: Sendable, Equatable { case save, find }

    public var pick: @MainActor (Purpose, URL?, @escaping @MainActor (URL) -> Void) -> Void
    public var show: @MainActor (URL) -> Void
    public var open: @MainActor (URL) -> Void

    public nonisolated init(pick: @escaping @MainActor (Purpose, URL?, @escaping @MainActor (URL) -> Void) -> Void = { _, _, _ in },
                            show: @escaping @MainActor (URL) -> Void = { _ in }, open: @escaping @MainActor (URL) -> Void = { _ in }) {
        self.pick = pick
        self.show = show
        self.open = open
    }

    /// The Mac's own.
    public nonisolated static let mac = FolderHands(pick: { purpose, start, picked in
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = purpose == .save
        // Skills are in `.claude`.
        panel.showsHiddenFiles = true
        panel.directoryURL = start
        panel.prompt = purpose == .save ? "Save" : "Choose"
        let answered: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { picked(url) }
        }
        if let window = NSApplication.shared.mainWindow { panel.beginSheetModal(for: window, completionHandler: answered) } else { panel.begin(completionHandler: answered) }
    }, show: { url in
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }, open: { url in
        // A script is opened to be read, and never by what would run it.
        let isSafe = UTType(filenameExtension: url.pathExtension).map { type in
            type.conforms(to: .image) || type.conforms(to: .pdf) || ["md", "markdown"].contains(url.pathExtension.lowercased())
        } == true
        let app = (isSafe ? NSWorkspace.shared.urlForApplication(toOpen: url) : nil) ?? NSWorkspace.shared.urlForApplication(toOpen: .plainText)
        if let app { NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
    })
}
