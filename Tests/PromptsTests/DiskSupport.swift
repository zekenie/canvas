import AppKit
import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Prompts
import TestKit
import Titles

/// A folder of the test's own, gone when it ends; its path as `realpath` has it.
@MainActor func scratch() -> URL {
    let made = FileManager.default.temporaryDirectory.appending(path: "prompts-\(UUID().uuidString)", directoryHint: .isDirectory)
    try! FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    let real = URL(filePath: String(cString: realpath(made.path, &buffer)!), directoryHint: .isDirectory)
    afterThisTest { try? FileManager.default.removeItem(at: real) }
    return real
}

/// Writes a file under a folder, its folders made.
/// What a folder lists, hidden names too.
@MainActor func names(in folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

@MainActor func lay(_ path: String, _ text: String, in folder: URL, mode: Int? = nil) {
    lay(path, Data(text.utf8), in: folder, mode: mode)
}

@MainActor func lay(_ path: String, _ data: Data, in folder: URL, mode: Int? = nil) {
    let url = folder.appending(path: path)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! data.write(to: url)
    if let mode { chmod(url.path, mode_t(mode)) }
}

@MainActor func read(_ path: String, in folder: URL) -> String? {
    (try? Data(contentsOf: folder.appending(path: path))).map { String(decoding: $0, as: UTF8.self) }
}

@MainActor func mode(of path: String, in folder: URL) -> Int {
    var info = stat()
    return lstat(folder.appending(path: path).path, &info) == 0 ? Int(info.st_mode) & 0o7777 : -1
}

/// Every file under a folder, hidden ones too, by its path.
@MainActor func everything(in folder: URL) -> [String: Data] {
    var found: [String: Data] = [:]
    for path in FileManager.default.enumerator(atPath: folder.path)?.compactMap({ $0 as? String }) ?? [] {
        var isFolder: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: folder.appending(path: path).path, isDirectory: &isFolder)
        if !isFolder.boolValue { found[path] = try? Data(contentsOf: folder.appending(path: path)) }
    }
    return found
}

/// Moves what it's given into a folder of its own, never the Mac's Trash.
final class FakeTrash: Trashing, @unchecked Sendable {
    let folder: URL
    private let lock = NSLock()
    private var names: [String] = []

    init(_ folder: URL) { self.folder = folder }

    var trashed: [String] { lock.withLock { names } }

    func trash(_ file: URL) throws -> URL? {
        let to = folder.appending(path: "\(UUID().uuidString)-\(file.lastPathComponent)")
        try FileManager.default.moveItem(at: file, to: to)
        lock.withLock { names.append(file.lastPathComponent) }
        return to
    }
}

/// Says a folder changed when the test does.
final class FakeWatcher: FolderWatching, @unchecked Sendable {
    final class Watch: FolderWatch {
        let folder: URL
        let changed: @MainActor @Sendable () -> Void
        var isStopped = false

        init(_ folder: URL, _ changed: @escaping @MainActor @Sendable () -> Void) {
            self.folder = folder
            self.changed = changed
        }

        func stop() { isStopped = true }
    }

    @MainActor private(set) var watches: [Watch] = []

    @MainActor func watch(_ folder: URL, changed: @escaping @MainActor @Sendable () -> Void) -> any FolderWatch {
        let watch = Watch(folder, changed)
        watches.append(watch)
        return watch
    }

    @MainActor func fire() {
        for watch in watches where !watch.isStopped { watch.changed() }
    }
}

/// A skill on a board, the folder it's saved in, and what stands in for the Mac: its Trash, its file events, its Application Support.
@MainActor final class Rig {
    let h: EditorHarness
    let skill: ShapeID
    let home: URL
    let folder: URL
    let support: URL
    let board: URL
    let trash: FakeTrash
    let watcher = FakeWatcher()
    let folders: SkillFolders
    var kept = KeptPulls()
    var reports: [FolderReport] = []
    var link: FolderLink?

    init(_ name: String = "commit") throws {
        h = try promptHarness()
        skill = h.skill(name, at: CGRect(x: 0, y: 0, width: 900, height: 700))
        home = scratch()
        folder = home.appending(path: ".claude/skills/\(name)", directoryHint: .isDirectory)
        support = scratch()
        board = scratch().appending(path: "a.canvasboard")
        try Data().write(to: board)
        trash = FakeTrash(scratch())
        folders = SkillFolders(home: home, support: support, trash: trash, watcher: watcher)
    }

    @discardableResult func file(_ path: String, _ text: String, at y: CGFloat = 0) -> ShapeID {
        h.file(path, text, in: skill, at: CGPoint(x: 20, y: 20 + y))
    }

    var side: BoardSkill { BoardSkill(of: skill, in: h.editor.file, kept: kept, board: board)! }

    var report: FolderReport? { reports.last }
    var edits: [String] { (report?.edits ?? []).map { "\($0.kind) \($0.path)" } }

    /// Save To, then held together.
    @discardableResult func save() -> SaveResult {
        let result = folders.save(side, to: folder)
        open()
        return result
    }

    /// As a board is opened: a link, and its first comparison.
    func open(_ folders: SkillFolders? = nil) {
        link?.close()
        link = (folders ?? self.folders).link(folder, holding: side, on: h.scheduler) { [unowned self] in reports.append($0) }
        (folders ?? self.folders).finish()
    }

    /// The board changed, and its two seconds went by.
    func changed() {
        link?.board(side)
        wait(.seconds(2))
    }

    /// The folder was heard from, and its half second went by.
    func heard() {
        watcher.fire()
        wait(.milliseconds(500))
    }

    func wait(_ time: Duration) {
        h.scheduler.advance(by: time)
        folders.finish()
    }

    func id(_ path: String) -> ShapeID? { FilePath(path).flatMap { side.snapshot[$0]?.id } }

    func text(_ path: String) -> String? { id(path).flatMap { h.editor.file.record($0)?.typed(as: SkillFile.self)?.props.text } }

    func set(_ path: String, _ text: String) {
        let id = id(path)!
        h.editor.transact { $0.update(id, as: SkillFile.self) { $0.props.text = text } }
    }

    func rename(_ path: String, to new: String) {
        let id = id(path)!
        h.editor.transact { $0.update(id, as: SkillFile.self) { $0[TitleProperty.self] = new } }
    }

    func delete(_ path: String) {
        let id = id(path)!
        h.editor.transact { $0.delete([id]) }
    }

    /// Makes the board's edits the report asks, as the kit's service would, and says so.
    func take(where isTaken: (FolderEdit) -> Bool = { _ in true }) {
        guard let report else { return }
        let edits = report.edits.filter { $0.kind != .ask && isTaken($0) }
        for edit in edits {
            switch edit.kind {
            case .remove: h.editor.transact { $0.delete([edit.file!]) }
            case .take:
                let disk = edit.disk!
                if let id = edit.file, h.editor.file.record(id) != nil {
                    h.editor.transact {
                        $0.update(id, as: SkillFile.self) {
                            $0.props = disk.props().keeping(frame: $0.props.frame)
                            $0[TitleProperty.self] = edit.path.text
                        }
                    }
                } else {
                    file(edit.path.text, disk.text ?? "", at: 300)
                }
            case .ask: break
            }
        }
        link?.took(edits, leaving: side)
        folders.finish()
    }
}

extension SkillFile {
    func keeping(frame: CGRect) -> SkillFile {
        var file = self
        file.frame = frame
        return file
    }
}
