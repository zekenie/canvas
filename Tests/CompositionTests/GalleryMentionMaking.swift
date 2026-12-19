import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Colors
import CoreGraphics
import Frames
import Geometry
import Mentions
import Selection
import StickyNotes
import TestKit
import Titles

// A mention of a name nothing has, from the cold first minute on: a new board's one note with `@` typed, the name, the note sliding out
// and at rest with the thought gone on; the list among names that match; and where it goes with things round the note.

@MainActor private func note(_ words: String, _ rect: CGRect, title: String? = nil, color: String? = nil, id: ShapeID = ShapeID()) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(id: id, StickyNote(frame: rect, text: MentionText(plain: words))))
    record[TitleProperty.self] = title
    if let color { record[ColorProperty.self] = .named(color) }
    return record
}

/// The board with `words` typed into the note at `typed`, then what `after` does (true: the list is in the picture).
@MainActor private func typing(_ words: String, over records: [AnyShapeRecord], in typed: ShapeID, on stage: GalleryStage, then after: (GalleryStage) -> Bool) throws -> GalleryOutput {
    stage.editor.replaceFile(with: CanvasFile(root: CanvasDocument(shapes: records)))
    stage.look(at: .zero)
    let view = try stage.edit(typed)
    stage.window.type(words)
    guard after(stage) else { return .image(stage.picture()) }
    guard view.picker != nil else { throw GalleryFailure("the picker is open") }
    let caret = view.firstRect(forCharacterRange: NSRange(location: view.selectedRange().location, length: 0), actualRange: nil)
    return .image(try stage.pictureWithList(stage.listRows(in: view.caretListWindow), below: stage.window.convertFromScreen(caret)))
}

private let typedNote = ShapeID()
/// The view a new board's window leaves clear of its panel, and the note in the middle of it.
private let clear = CGSize(width: 900, height: 720)
@MainActor private var alone: [AnyShapeRecord] { [note("", CGRect(x: 330, y: 220, width: 260, height: 200), id: typedNote)] }
@MainActor private var among: [AnyShapeRecord] {
    [note("", CGRect(x: 350, y: 270, width: 260, height: 200), color: "blue", id: typedNote), note("What others charge", CGRect(x: 690, y: 270, width: 260, height: 200), title: "Pricing research"),
     note("Posters by the 4th", CGRect(x: 40, y: 250, width: 240, height: 200), title: "Print shop", color: "green"),
     note("Who signs off?", CGRect(x: 350, y: 24, width: 240, height: 160), title: "Legal"), note("Spring concert, our notes", CGRect(x: 690, y: 40, width: 240, height: 150))]
}

@MainActor let mentionMakingStates: [GalleryState] = [
    GalleryState("mention-new-1-at", "a new board, `@` typed: nothing to mention yet, so the list says what a name would make", size: clear) { stage in
        try typing("We still need a @", over: alone, in: typedNote, on: stage) { _ in true }
    },
    GalleryState("mention-new-2-name", "the name typed: the one row makes it", size: clear) { stage in
        try typing("We still need a @Pricing page", over: alone, in: typedNote, on: stage) { _ in true }
    },
    GalleryState("mention-new-3-sliding", "Return: its pill is in the words, and the note slides out from under them", size: clear) { stage in
        try typing("We still need a @Pricing page", over: alone, in: typedNote, on: stage) { stage in
            stage.window.pressReturn()
            stage.scheduler.advance(by: .milliseconds(70))
            return false
        }
    },
    GalleryState("mention-new-4-made", "at rest, the thought gone on", size: clear) { stage in
        try typing("We still need a @Pricing page", over: alone, in: typedNote, on: stage) { stage in
            stage.window.pressReturn()
            stage.window.type("before launch")
            stage.scheduler.advance(by: .seconds(1))
            return false
        }
    },
    GalleryState("mention-new-5-among", "`@pri` among notes: what is called that first, then the new one, then what has the letters", size: CGSize(width: 980, height: 720)) { stage in
        try typing("Ask about @pri", over: among, in: typedNote, on: stage) { _ in true }
    },
    GalleryState("mention-new-6-crowded", "`@Pricing page` with notes on three sides: under it, in its color", size: CGSize(width: 980, height: 760)) { stage in
        try typing("Ask about @Pricing page", over: among, in: typedNote, on: stage) { stage in
            stage.window.pressReturn()
            stage.window.type("first")
            stage.scheduler.advance(by: .seconds(1))
            return false
        }
    },
]
