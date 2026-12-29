import AppKit
import Canvas
import SwiftUI

/// A shape as one line of what another draws: a card that lists what's on its board (a subboard's in a day's slot). What the list's row says,
/// as words: a mark, a name, and at the end what it's known by, or how many it holds.
public struct ContentsLine: Hashable {
    public var words: String
    /// Its words stand in for a name it hasn't: drawn dimmed.
    public var isPlaceholder: Bool
    /// An SF Symbol. Nil only from a kind's own `contentsLine`, for the kind's symbol, which `ContentsState.lines(of:most:)` puts in.
    public var symbol: String?
    /// The symbol's color, following the appearance; nil for the color of what is quiet where it's drawn. Whoever draws it makes it read there.
    public var color: NSColor?
    /// What stands at the line's end: "#431".
    public var trailing: String?
    /// What its symbol and color say, where they say something, for whoever hears the line: "6 checks passed".
    public var spoken: String?

    public init(_ words: String, placeholder: String? = nil, symbol: String? = nil, color: NSColor? = nil, trailing: String? = nil, spoken: String? = nil) {
        let folded = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        self.words = folded.isEmpty ? placeholder ?? "" : folded
        isPlaceholder = folded.isEmpty
        self.symbol = symbol
        self.color = color
        self.trailing = trailing
        self.spoken = spoken
    }

    /// What a row's label says.
    @MainActor init(_ label: ContentsLabel) {
        self.init(label.isPlaceholder ? "" : label.text, placeholder: label.text, symbol: label.systemImage, color: label.color.map { NSColor($0) }, trailing: label.badge)
    }
}

/// How a kind's shapes read as one line where its row says too little of them (`ContentsLine`): a pull request's row is its name, and its line the
/// title GitHub gives it, whose turn it is and its number. A kind with none reads as its row does. At most one per kind: two are
/// `RegistryError.conflict` at startup. It may read a service, which says when what it lends changes (`editor.contentsLinesDidChange(for:)`); it reads
/// no other shape.
public enum ContentsLineForms {}

extension ContentsLineForms: KeyedExtensionPoint {
    public typealias Contribution = @MainActor (AnyShapeRecord, ContentsContext) -> ContentsLine?
    public static var owner: PluginID { .tableOfContents }
    public static func uniqueKeys(of _: Contribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
}

extension ShapeRegistrar {
    /// How this kind's shapes read as one line of what another shape draws (`ContentsLineForms`):
    ///
    ///     pull.contentsLine { pull, context in ContentsLine(title(of: pull, context.service(GitHubBoard.self)), trailing: "#431") }
    public mutating func contentsLine(_ line: @escaping @MainActor (ShapeRecord<Definition.Props>, ContentsContext) -> ContentsLine) {
        contribute({ record, context in record.typed(as: Definition.Props.self).map { line($0, context) } }, to: ContentsLineForms.self)
    }
}

/// The first lines of what's on a board, and how many there are of them all; with nothing there that has a line, how many shapes there are.
public struct ContentsLines: Equatable {
    public let lines: [ContentsLine]
    public let count: Int

    public init(_ lines: [ContentsLine], of count: Int) {
        self.lines = lines
        self.count = count
    }
}

/// A board's lines, kept while it's as it was: its top level, back first, and those asked for so far.
struct KeptLines {
    /// The board's (`file.revision(of:)`), as its top level was read, and the editor's, as its lines that read other shapes were.
    let revision: Int
    var heard: Int
    let shapes: [ShapeID]
    /// `ContentsLines.count`.
    let count: Int
    var lines: [ContentsLine] = []
}

extension ContentsState {
    /// How many boards' lines are kept before the lot is let go.
    private static let linesCapacity = 256

    /// What's on a board, a line a shape of its top level, back first: the order they were put there. Nothing that is under another's row in the
    /// list, and nothing the list sets apart in a section (`ContentsSections`: a pill for a shape that is somewhere else). Only shapes with a box: an
    /// arrow is between things, and no thing. At most `most` lines, which are all that is made. Kept while the board is as it was, so a card may ask
    /// each frame; it says what it says as it's drawn, and is drawn again when that changes.
    public func lines(of board: BoardID, most: Int) -> ContentsLines {
        let revision = editor.file.revision(of: board), now = editor.revision
        let document = editor.contents(of: board)
        var kept: KeptLines
        if let found = keptLines.removeValue(forKey: board), found.revision == revision {
            kept = found
        } else {
            if keptLines.count >= Self.linesCapacity { keptLines.removeAll(keepingCapacity: true) }
            let shapes = topLevel(of: document)
            kept = KeptLines(revision: revision, heard: now, shapes: shapes, count: shapes.isEmpty ? document.shapes.count : shapes.count)
        }
        if kept.heard != now {
            if mayHaveRenamed(since: kept.heard) {
                for index in kept.lines.indices {
                    guard let record = document[kept.shapes[index]], readsOtherShapes(record.kind) else { continue }
                    kept.lines[index] = line(of: record)
                }
            }
            kept.heard = now
        }
        let count = min(max(most, 0), kept.shapes.count)
        while kept.lines.count < count {
            kept.lines.append(document[kept.shapes[kept.lines.count]].map(line) ?? ContentsLine(""))
        }
        keptLines[board] = kept
        return ContentsLines(Array(kept.lines.prefix(count)), of: kept.count)
    }

    private func topLevel(of document: CanvasDocument) -> [ShapeID] {
        document.shapes.filter { record in
            guard record.box != nil, lists(record), section(of: record.kind) == nil else { return false }
            guard let parent = parent(of: record, in: document), let above = document[parent] else { return true }
            return !lists(above)
        }.map(\.id)
    }

    private func line(of record: AnyShapeRecord) -> ContentsLine {
        let own = editor.registry.contributions(to: ContentsLineForms.self, for: record.kind).first
        var line = own?(record, ContentsContext(editor: editor)) ?? rowLine(of: record)
        if line.symbol == nil { line.symbol = symbol(of: record.kind) }
        if line.words.isEmpty { (line.words, line.isPlaceholder) = (name(of: record.kind), true) }
        return line
    }

    /// These shapes' lines are said another way: whether any made is one of theirs.
    func forgetLines(of ids: Set<ShapeID>) -> Bool {
        let boards = keptLines.filter { $0.value.shapes.prefix($0.value.lines.count).contains(where: ids.contains) }.map(\.key)
        for board in boards { keptLines[board] = nil }
        return !boards.isEmpty
    }
}

extension CanvasEditor {
    /// What these shapes' lines say (`ContentsLineForms`) changed other than through a commit: what a service lends them arrived. What draws them is
    /// drawn again. They may be on any board of the file.
    public func contentsLinesDidChange(for ids: Set<ShapeID>) {
        if tableOfContents?.forgetLines(of: ids) == true { setNeedsDisplay() }
    }
}
