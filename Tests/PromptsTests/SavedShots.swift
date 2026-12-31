import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Prompts
import Selection
import TestKit

/// The pictures of what a skill says of its folder, for the eye: nothing is drawn, or asked of it, without a folder to write them in.
@MainActor let folderShots = Suite("Skill folders: pictures", [
    test("every state a skill's folder can be in, and what's asked of a page") {
        guard shotsFolder != nil else { return }
        var rows: [(String, CardNotice)] = []
        @MainActor func note(_ name: String, _ board: SavedBoard, _ shape: ShapeID? = nil) { if let notice = board.notice(shape) { rows.append((name, notice)) } }
        let board = try SavedBoard()
        note("unsaved", board)
        board.save()
        note("saved", board)
        lay("SKILL.md", "Own\n", in: board.mac.own())
        board.hear()
        note("hidden", board)
        let own = try SavedBoard()
        lay("SKILL.md", "Theirs\n", in: own.mac.skill())
        own.save("Every project")
        note("hides", own)
        lay("big.md", String(repeating: "x", count: FolderContents.mostRead + 1), in: board.mac.skill())
        board.hear()
        note("limit", board)
        try FileManager.default.removeItem(at: board.mac.skill())
        board.hear()
        note("missing", board)
        board.choose("Save Again")
        board.editor.fileLocationDidChange(to: board.mac.board("copy"))
        board.pause()
        note("another board", board)
        board.choose("Use This Board")
        chmod(board.mac.skill().path, 0o555)
        board.type("Two\n", in: board.main)
        board.pause()
        note("failed", board)
        chmod(board.mac.skill().path, 0o755)
        expect(own.editor.beginEditing(own.main))
        lay("SKILL.md", "Theirs\n", in: own.mac.own())
        own.hear()
        note("both changed", own, own.main)
        own.editor.endEditing()
        own.rest()
        let away = try SavedBoard(FakeMac(), at: .some(nil), file: own.editor.file)
        away.type("Elsewhere\n", in: away.main)
        own.editor.replaceFile(with: away.editor.file)
        own.pause()
        note("different", own)
        let pulled = try SavedBoard()
        pulled.save()
        pulled.pull("a", ["- x"], in: pulled.examples)
        pulled.pause()
        lay("examples.md", "- one\n- two\n- y\n", in: pulled.mac.skill())
        pulled.hear()
        note("reworded", pulled, pulled.examples)
        for dark in [false, true] {
            for width in [CGFloat(480), 300] {
                let pieces = rows.map { CardPiece.notice($0.1, width: width) { _, _ in } }, size = CGSize(width: width + 40, height: pieces.map { $0.size.height + 16 }.reduce(20, +))
                try shoot(drawing(size, dark: dark, on: NSColor(white: dark ? 0.15 : 0.97, alpha: 1)) {
                    var y: CGFloat = 16
                    for piece in pieces {
                        piece.draw(at: CGPoint(x: 20, y: y))
                        y += piece.size.height + 16
                    }
                }, "rows-\(Int(width))-\(dark ? "dark" : "light")")
            }
        }
    },
    test("a skill whose name is taken, a page with new lines, and the list of places") {
        guard shotsFolder != nil else { return }
        let board = try SavedBoard()
        board.saving.save(board.skill)
        let items = board.editor.menuToPopUp?.menu.items ?? []
        for dark in [false, true] {
            try shoot(drawing(CGSize(width: 260, height: 90), dark: dark, on: .windowBackgroundColor) {
                for (index, item) in items.enumerated() { item.attributedTitle?.draw(at: CGPoint(x: 12, y: 8 + CGFloat(index) * 20)) }
            }, "places-\(dark ? "dark" : "light")")
        }
        lay("SKILL.md", "# Theirs\n", in: board.mac.skill())
        board.pick("This project")
        for dark in [false, true] { try shoot(renderBitmap(board.editor, size: CGSize(width: 1000, height: 700), scale: 2, dark: dark), "taken-\(dark ? "dark" : "light")") }
        try FileManager.default.removeItem(at: board.mac.skill())
        board.save()
        board.pull("a", ["- feat: add x", "- fix: mend y"], in: board.examples)
        board.pause()
        lay("SKILL.md", "# Commits\n\nSay why, not what.\n\n- Keep it short\n- One idea each\n", in: board.mac.skill())
        lay("examples.md", "- one\n- two\n- feat: add x\n- fix: repair y\n", in: board.mac.skill())
        board.hear()
        for dark in [false, true] { try shoot(renderBitmap(board.editor, size: CGSize(width: 1000, height: 700), scale: 2, dark: dark), "changed-\(dark ? "dark" : "light")") }
    },
])
