import Canvas
import Foundation

/// What was last written of one file, or taken from it: what the next comparison is made against.
public struct WrittenFile: Codable, Sendable, Equatable {
    /// The card it was.
    public var file: ShapeID
    public var path: String
    /// What the folder had, and what the board would have written then, by their hashes. They differ only where a page can't be written
    /// back as it was found.
    public var diskHash: String
    public var renderHash: String
    /// What the board would have written before, newest last: a board that's one of these is older than the folder.
    public var earlier: [String] = []
    /// A page's text as agreed, and where its pulled lines are in it.
    public var text: String?
    public var pulled: [PulledSpan] = []
    /// Whether the board holds its bytes: what it doesn't is brought back from the Trash, not written anew.
    public var isHeld = true

    public var key: String { FilePath(path)?.key ?? path }

    static let mostEarlier = 20
}

/// A file put in the Trash whose bytes no board holds, and where it went.
struct TrashedFile: Codable, Sendable, Equatable {
    var hash: String
    var url: URL
}

/// What this Mac has written in one folder, and for which board: the permission to write there again. A board that arrives from somewhere
/// else has none, so it can write nothing until the person says.
struct FolderRecord: Codable, Sendable, Equatable {
    /// The board file's path, empty for one never saved, and the skill's card in it.
    var board: String
    var skill: ShapeID
    var files: [WrittenFile] = []
    var trashed: [TrashedFile] = []

    static let mostTrashed = 20
}

/// Every folder's record, as `links.json`, readable by this user alone and written whole. One thread at a time uses it.
struct FolderRecords {
    private struct Store: Codable {
        var version = 1
        var folders: [String: FolderRecord] = [:]
    }

    /// The folder `links.json` is in; nil keeps them in memory.
    private let folder: URL?
    private var store: Store?

    init(folder: URL?) { self.folder = folder }

    private var file: URL? { folder?.appending(path: "links.json", directoryHint: .notDirectory) }

    /// Read at the first use. One of another version, or that can't be read, is dropped: nothing is permitted by it.
    private mutating func folders() -> [String: FolderRecord] {
        if let store { return store.folders }
        var read = Store()
        if let file, let data = try? Data(contentsOf: file), let found = try? JSONDecoder().decode(Store.self, from: data), found.version == read.version {
            read = found
        }
        store = read
        return read.folders
    }

    /// By the folder's path as `realpath` has it.
    subscript(path: String) -> FolderRecord? {
        mutating get { folders()[path] }
        set {
            guard folders()[path] != newValue else { return }
            store?.folders[path] = newValue
            save()
        }
    }

    private func save() {
        guard let folder, let file, let store else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let files = FileManager.default, draft = folder.appending(path: ".\(UUID().uuidString)", directoryHint: .notDirectory)
        // A failure keeps them in memory: the next change writes them all again.
        guard let data = try? encoder.encode(store),
              (try? files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil,
              files.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(draft.path, file.path) != 0 { try? files.removeItem(at: draft) }
    }
}
