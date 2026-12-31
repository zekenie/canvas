import Canvas
import CoreGraphics
import Foundation
import Titles

/// A skill's files as its board has them: `SKILL.md`, then the rest as they're read on the board, down and then across, each by its path.
/// Read from records alone, so any copy of the file can be read, off the main thread too.
public struct SkillContents: Sendable {
    public struct File: Sendable, Identifiable {
        public let id: ShapeID
        /// Its path in the folder; nil for one with no name yet, or a title that's no path.
        public let path: FilePath?
        public let props: SkillFile
    }

    /// The most tokens advised for `SKILL.md`.
    public static let advisedTokens = 5_000

    public let skill: ShapeID
    public let files: [File]
    private let byKey: [String: Int]

    /// Nil for a shape that isn't a skill on this board.
    public init?(of skill: ShapeID, on board: CanvasDocument) {
        guard board[skill]?.kind == Skill.kind else { return nil }
        let held = board.contents(of: skill, containingKinds: [Skill.kind]).compactMap { id -> File? in
            guard let record = board[id], let file = record.typed(as: SkillFile.self) else { return nil }
            return File(id: id, path: file.path, props: file.props)
        }
        self.skill = skill
        files = held.sorted { Self.order($0) < Self.order($1) }
        byKey = Dictionary(files.enumerated().compactMap { index, file in file.path.map { ($0.key, index) } }, uniquingKeysWith: { first, _ in first })
    }

    /// The same, whichever board of the file it's on.
    public init?(of skill: ShapeID, in file: CanvasFile) {
        guard let board = file.board(containing: skill) else { return nil }
        self.init(of: skill, on: file[board])
    }

    private static func order(_ file: File) -> (Int, CGFloat, CGFloat, String) {
        (file.path?.isMain == true ? 0 : 1, file.props.frame.minY, file.props.frame.minX, file.id.description)
    }

    /// `SKILL.md`.
    public var main: File? { self[.main] }
    /// The file at a path, capitals aside: the first, of two at one.
    public subscript(path: FilePath) -> File? { byKey[path.key].map { files[$0] } }
    public subscript(id: ShapeID) -> File? { files.first { $0.id == id } }
    /// Every path that's taken.
    public var paths: [FilePath] { files.compactMap(\.path) }
}
