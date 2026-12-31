import CoreGraphics
import Foundation
import Titles

/// What a skill's folder holds, read once: each file by its path, what of the folder is left as it is, and whether there is more of it than a
/// skill may have. Hidden files are never read or named.
public struct FolderContents: Sendable, Equatable {
    public struct File: Sendable, Equatable {
        public let path: FilePath
        public let size: Int
        /// Its permissions, as `chmod` has them.
        public let mode: Int
        /// SHA-256 of its bytes, in hexadecimal.
        public let hash: String
        /// Its bytes; nil for a file over `mostRead`, which only its hash is known of.
        public let data: Data?

        init(path: FilePath, data: Data, mode: Int) {
            self.path = path
            size = data.count
            self.mode = mode
            hash = FileAsset.hash(of: data)
            self.data = data.count <= FolderContents.mostRead ? data : nil
        }

        /// Its bytes as a page's text, every one of them kept; nil for bytes that aren't UTF-8, or aren't held.
        public var text: String? { data.flatMap { String(everyByteOf: $0) } }

        /// It as a file of a board: a page's text, or else an asset, whose bytes the board holds only with `holding`.
        public func props(holding: Bool = true) -> SkillFile {
            guard let data else { return SkillFile(asset: FileAsset(size: size, hash: hash, mode: mode)) }
            return SkillFile(bytes: data, at: path, mode: mode, holding: holding)
        }
    }

    /// Something in the folder that is shown at most, and never read, written, moved or removed.
    public struct Other: Sendable, Equatable {
        public enum Why: Sendable, Equatable {
            /// A folder whose insides aren't a skill's (`node_modules`).
            case folder
            /// A link to a file or folder, never followed.
            case link(to: String)
            /// A path too long to be a card's name, or one that can't be a path (`FilePath`).
            case longName, name
            /// Neither a file nor a folder, or one that can't be read.
            case unreadable
        }

        public let path: String
        public let why: Why
    }

    /// Why a folder can only be read: it has more in it than a skill may, so it's never written in part.
    public enum Limit: Sendable, Equatable {
        case files(Int)
        case tooDeep(String)
        case page(String, bytes: Int)
        case bytes(Int)
    }

    public static let mostFiles = 200
    public static let deepest = 8
    /// The largest page, and the largest file whose bytes are kept.
    public static let mostRead = 1 << 20
    public static let mostBytes = 20 << 20
    /// The most of a skill's assets a board holds the bytes of, altogether.
    public static let mostHeld = 2 << 20
    /// Folders that are a card of their own and are never looked into.
    private static let closed: Set<String> = ["node_modules", "__pycache__"]
    /// Past this many entries the walk stops: whatever this is, it isn't a skill.
    private static let mostWalked = 5000

    /// By path.
    public let files: [File]
    public let others: [Other]
    public let limit: Limit?
    private let byKey: [String: Int]

    init(files: [File], others: [Other] = [], limit: Limit? = nil) {
        self.files = files.sorted { $0.path.text < $1.path.text }
        self.others = others
        self.limit = limit
        byKey = Dictionary(self.files.enumerated().map { ($1.path.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public subscript(path: FilePath) -> File? { byKey[path.key].map { files[$0] } }

    /// Whether it's a skill: it has a `SKILL.md`, or something is there that may be one and isn't read.
    public var isSkill: Bool { self[.main] != nil || covers(.main) || limit != nil }

    /// Whether what's at a path isn't known: it's one of `others`, or in one.
    public func covers(_ path: FilePath) -> Bool {
        let key = path.key
        return others.contains { other in
            let held = other.path.precomposedStringWithCanonicalMapping.lowercased()
            return key == held || key.hasPrefix(held + "/")
        }
    }

    /// The same files, as a board would hold them: a page's text or an asset, with no more bytes of assets than a skill may bring.
    public func props() -> [(path: FilePath, props: SkillFile)] {
        var held = 0
        return files.map { file in
            var props = file.props(holding: held + file.size <= Self.mostHeld)
            if let data = props.asset?.data { held += data.count }
            props.frame = .zero
            return (file.path, props)
        }
    }

    /// What of a board's skill is more than a folder of it may have, so that one is never written that couldn't be read again.
    static func limit(of files: [SkillSnapshot.File]) -> Limit? {
        if files.count > mostFiles { return .files(files.count) }
        if let deep = files.first(where: { depth($0.path.text) > deepest }) { return .tooDeep(deep.path.text) }
        if let page = files.first(where: { $0.path.isPage && size($0) > mostRead }) { return .page(page.path.text, bytes: size(page)) }
        // A size is what the board says of a file it doesn't hold: past the most, how far past is nothing to add up.
        let bytes = files.reduce(0) { $0 + max(0, min(size($1), mostBytes + 1)) }
        return bytes > mostBytes ? .bytes(bytes) : nil
    }

    private static func size(_ file: SkillSnapshot.File) -> Int {
        switch file.content {
        case .bytes(let data): data.count
        case .inFolder(let size, _): size
        }
    }

    private static func depth(_ path: String) -> Int { path.split(separator: "/").count }

    /// What's in the folder at `root`; nil where there is no folder.
    public static func read(_ root: URL) -> FolderContents? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return nil }
        var walk = Walk()
        walk.read(names, in: root.path, under: "")
        return FolderContents(files: walk.files, others: walk.others, limit: walk.count > mostFiles ? .files(walk.count) : walk.limit)
    }

    private struct Walk {
        var files: [File] = []
        var others: [Other] = []
        var limit: Limit?
        var count = 0
        private var bytes = 0
        private var walked = 0

        mutating func read(_ names: [String], in folder: String, under prefix: String) {
            for name in names.sorted() {
                walked += 1
                guard walked <= FolderContents.mostWalked else {
                    count = max(count, walked)
                    return
                }
                guard !name.hasPrefix(".") else { continue }
                let path = prefix + name, place = folder + "/" + name
                if closed.contains(name) {
                    others.append(Other(path: path, why: .folder))
                    continue
                }
                guard FolderContents.depth(path) <= FolderContents.deepest else {
                    limit = limit ?? .tooDeep(path)
                    continue
                }
                var info = stat()
                guard lstat(place, &info) == 0 else {
                    others.append(Other(path: path, why: .unreadable))
                    continue
                }
                switch info.st_mode & S_IFMT {
                case S_IFLNK:
                    others.append(Other(path: path, why: .link(to: (try? FileManager.default.destinationOfSymbolicLink(atPath: place)) ?? "")))
                case S_IFDIR:
                    guard let inside = try? FileManager.default.contentsOfDirectory(atPath: place) else {
                        others.append(Other(path: path, why: .unreadable))
                        continue
                    }
                    read(inside, in: place, under: path + "/")
                case S_IFREG: file(path, at: place, size: Int(info.st_size), mode: Int(info.st_mode) & 0o7777)
                default: others.append(Other(path: path, why: .unreadable))
                }
            }
        }

        private mutating func file(_ path: String, at place: String, size: Int, mode: Int) {
            count += 1
            // The Mac's disk finds it by any capitals, and a board has it by these alone.
            guard let named = FilePath(path).map({ $0.key == FilePath.main.key ? .main : $0 }), !TitleProperty.isNone(path) else {
                others.append(Other(path: path, why: .name))
                return
            }
            guard path.unicodeScalars.count <= TitleProperty.maxLength else {
                others.append(Other(path: path, why: .longName))
                return
            }
            guard count <= FolderContents.mostFiles else { return }
            if named.isPage, size > FolderContents.mostRead { limit = limit ?? .page(path, bytes: size) }
            bytes += size
            guard bytes <= FolderContents.mostBytes else {
                limit = limit ?? .bytes(bytes)
                return
            }
            guard let data = try? Data(contentsOf: URL(filePath: place)) else {
                others.append(Other(path: path, why: .unreadable))
                return
            }
            files.append(File(path: named, data: data, mode: mode))
        }
    }
}
