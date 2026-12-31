import Canvas
import Foundation
import Titles

/// Every file of a skill as its folder would hold it, by path: what's written to disk and what a run may read. Made from board records and
/// nothing else, so it's the same whenever it's made of the same board, and may be made anywhere.
public struct SkillSnapshot: Sendable, Equatable {
    public struct File: Sendable, Equatable {
        public let id: ShapeID
        public let path: FilePath
        public let content: Content
        /// Its permissions; nil for a page, which has whatever its file has.
        public let mode: Int?
    }

    public enum Content: Sendable, Equatable {
        case bytes(Data)
        /// Too large for the board to hold (`FileAsset.mostHeld`): the folder's own, by its size and hash.
        case inFolder(size: Int, hash: String)

        public var bytes: Data? { if case .bytes(let data) = self { data } else { nil } }
    }

    public let skill: ShapeID
    /// The folder's name; nil while the skill has none, or one that isn't a name.
    public let name: SkillName?
    /// In reading order, `SKILL.md` first. A file with no path isn't here, nor the second of two at one path: a folder has no place for it.
    public let files: [File]

    /// `pulls` writes a page's pulled lines out. Nil for a shape that isn't a skill of the file.
    public init?(of skill: ShapeID, in file: CanvasFile, pulls: any PulledText) {
        guard let contents = SkillContents(of: skill, in: file) else { return nil }
        self.skill = skill
        name = file.record(skill)?[TitleProperty.self].flatMap { SkillName($0) }
        files = contents.files.compactMap { file in
            guard let path = file.path, contents[path]?.id == file.id else { return nil }
            guard let asset = file.props.asset else {
                return File(id: file.id, path: path, content: .bytes(Data(pulls.writtenOut(file.props.text, of: file.id).utf8)), mode: nil)
            }
            return File(id: file.id, path: path, content: asset.data.map { .bytes($0) } ?? .inFolder(size: asset.size, hash: asset.hash), mode: asset.mode)
        }
    }

    public subscript(path: FilePath) -> File? { files.first { $0.path.key == path.key } }
}
