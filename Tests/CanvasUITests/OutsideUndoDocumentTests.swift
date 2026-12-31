import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import SwiftUI
import TestKit

// A file value Undo leaves alone (`FileProperty.isUndone`) and the board's document: edited until it's saved, however
// the undo steps around it go.

@MainActor let outsideUndoDocumentTests = Suite("Documents and values outside undo", [
    test("writing one leaves the board edited, after an undo past the save too") {
        BoardDocument.configuration = BoardConfiguration(registry: try Registry(plugins: [FixturesPlugin(), PostmarkPlugin()])) { _ in AnyView(EmptyView()) }
        let board = BoardDocument()
        defer {
            board.updateChangeCount(.changeCleared)
            board.close()
        }
        let editor = board.editor
        @MainActor func stamp(_ value: String) { editor.transact { $0.setFileValue(Postmark.self, to: value) } }
        stamp("one")
        expect(board.isDocumentEdited)
        board.updateChangeCount(.changeCleared)
        // A step after it, taken back, leaves what was written after the save.
        editor.add(Box(CGRect(x: 0, y: 0, width: 10, height: 10)))
        stamp("two")
        editor.undo()
        expect(board.isDocumentEdited)
        // Saved with a step to undo, undone past the save, then written: the count doesn't come back to clean.
        editor.redo()
        board.updateChangeCount(.changeCleared)
        editor.undo()
        stamp("three")
        expect(board.isDocumentEdited)
        editor.redo()
        expect(board.isDocumentEdited)
        editor.undo()
        expect(board.isDocumentEdited)
    },
    test("written after a save, then a step from before it undone: what was written and what was undone are both unsaved") {
        BoardDocument.configuration = BoardConfiguration(registry: try Registry(plugins: [FixturesPlugin(), PostmarkPlugin()])) { _ in AnyView(EmptyView()) }
        let board = BoardDocument()
        defer {
            board.updateChangeCount(.changeCleared)
            board.close()
        }
        let editor = board.editor
        for x in 0..<3 { editor.add(Box(CGRect(x: CGFloat(x) * 20, y: 0, width: 10, height: 10))) }
        board.updateChangeCount(.changeCleared)
        editor.transact { $0.setFileValue(Postmark.self, to: "one") }
        editor.undo()
        expect(board.isDocumentEdited)
        editor.undo()
        editor.transact { $0.setFileValue(Postmark.self, to: "two") }
        editor.redo()
        editor.redo()
        expect(board.isDocumentEdited)
        // Written once a save has taken the file: that save doesn't hold it.
        let token = board.changeCountToken(for: .autosaveInPlaceOperation)
        editor.transact { $0.setFileValue(Postmark.self, to: "three") }
        board.updateChangeCount(withToken: token, for: .autosaveInPlaceOperation)
        editor.undo()
        expect(board.isDocumentEdited)
        // Saved with it, a step undone and redone reads unedited, as ever.
        board.updateChangeCount(withToken: board.changeCountToken(for: .saveOperation), for: .saveOperation)
        expect(!board.isDocumentEdited)
        editor.redo()
        editor.undo()
        expect(!board.isDocumentEdited)
    },
])
