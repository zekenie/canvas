import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import Colors
import CoreGraphics
import Mentions
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// A plain note beside a typed one: few words, some and many, one that names a shape, a colored one, and a card of a type;
// then further out, and one as it is typed. Added to `galleryStates` (GalleryTypesLook.swift) as `paperStates`.

private let paperStage = CGSize(width: 1080, height: 600)

extension GalleryStage {
    /// Four plain notes over a pink one, a green one and a task, as a person's board has them; the last plain one's id.
    @discardableResult
    fileprivate func stickies(square: Bool) -> ShapeID {
        let size = square ? StickyNote.placedSize : StickyNote.defaultSize
        func note(_ text: MentionText, _ x: CGFloat, _ y: CGFloat, color: ShapeColor? = nil, title: String? = nil) -> ShapeID {
            var note = ShapeRecord(StickyNote(frame: CGRect(origin: CGPoint(x: x, y: y), size: size), text: text, givenHeight: square ? size.height : nil))
            note[ColorProperty.self] = color
            note[TitleProperty.self] = title
            editor.transact { $0.insert(note) }
            return note.id
        }
        let step = size.width + (square ? 36 : 6)
        let task = editor.addTypeNote(#"{"type": "object", "properties": {"status": {"type": "string"}, "owner": {"type": "string"}, "due": {"type": "string"}}}"#,
                                      text: "", title: "Task", frame: CGRect(x: 4000, y: 0, width: 260, height: 200))
        _ = note("Refunds?", 30, 40)
        let billing = note("Retry failed webhooks 3x, then page someone", 30 + step, 40, color: .pink)
        _ = note("Ask Priya if refunds over $500 still need a second sign-off. Ops thinks the rule changed in October, but nobody can find it written down.", 30 + step * 2, 40)
        _ = note(MentionText([.text("Talk to "), .mention(billing, label: "Retry failed webhooks 3x, then page someone"), .text(" first")]), 30, 40 + size.height + 50, color: .green)
        let last = note("Milk\nEggs\nBread\nCoffee\nThe good butter", 30 + step, 40 + size.height + 50)
        let card = editor.add(StickyNote(frame: CGRect(x: 30 + step * 2, y: 40 + size.height + 50, width: 260, height: 200), text: "Move refunds to the new ledger"))
        editor.addTypeLink(task, to: card)
        editor.fieldWriter?.set("in review", at: FieldPath(field: "status"), of: card)
        editor.fieldWriter?.set("Marcus", at: FieldPath(field: "owner"), of: card)
        editor.fieldWriter?.set("Nov 14", at: FieldPath(field: "due"), of: card)
        editor.selection = nil
        return last
    }
}

@MainActor let paperStates: [GalleryState] = [
    GalleryState("Paper1-new", answers: "-", "plain notes as they are put down now, squares, beside a task", size: paperStage) { stage in
        stage.stickies(square: true)
        return .image(stage.render(at: .zero))
    },
    GalleryState("Paper2-kept", answers: "-", "the notes a board already has, 260 by 200, beside a task", size: paperStage) { stage in
        stage.stickies(square: false)
        return .image(stage.render(at: .zero))
    },
    GalleryState("Paper3-out", answers: "-", "the same squares at 40%", size: CGSize(width: 480, height: 260)) { stage in
        stage.stickies(square: true)
        return .image(stage.render(at: .zero, zoom: 0.4))
    },
    GalleryState("Paper4-bars", answers: "-", "and at 30%, where text is bars", size: CGSize(width: 480, height: 260)) { stage in
        stage.stickies(square: true)
        return .image(stage.render(at: .zero, zoom: 0.3))
    },
    GalleryState("Paper5-typed", answers: "-", "one being typed: a letter past what fits, the letters a step smaller", size: paperStage) { stage in
        let id = stage.stickies(square: true)
        _ = stage.render(at: .zero)
        _ = try stage.edit(id)
        stage.typeLine("and flour for the cake")
        return .image(stage.picture())
    },
]
