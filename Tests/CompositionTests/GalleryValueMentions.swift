import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Foundation
import Mentions
import Neighbors
import Selection
import StickyNotes
import TestKit
import Titles
import Types

// Values that mention shapes: a note's rows beside rows of plain text, a row with its list open, the card of a list and the card of a group,
// the panel's boxes, and what the Connections tab of a note mentioned in a value says. Added to `galleryStates` (GalleryTypesLook.swift) as
// `valueMentionStates`.

private func mentionID(_ n: Int) -> ShapeID { ShapeID(UUID(uuidString: String(format: "0E5B2B%02X-0000-4000-8000-0000000000%02X", n, n))!) }

private let launch = mentionID(1), ann = mentionID(2), sam = mentionID(3), printShop = mentionID(4), gone = mentionID(5), plan = mentionID(6)

private let launchSchema = #"""
{"type": "object", "properties": {
  "owner": {"type": "string"}, "stage": {"enum": ["draft", "ready"]}, "reviewers": {"type": "array", "items": {"type": "string"}},
  "where": {"type": "object", "properties": {"printed": {"type": "string"}, "by": {"type": "string", "format": "date"}}},
  "note": {"type": "string"}, "budget": {"type": "number"}}}
"""#

private func says(_ id: ShapeID, _ name: String) -> JSONValue { .string(MentionText([.mention(id, label: name)]).stored) }

@MainActor
private func launchBoard(_ stage: GalleryStage, height: CGFloat = 300) throws -> ShapeID {
    let editor = stage.editor
    editor.addTypeNote(launchSchema, text: "A launch has an owner, a stage, reviewers, where it is printed, a note and a budget.", title: "Launch",
                       frame: CGRect(x: 2_000, y: 0, width: 260, height: 200), id: launch)
    func note(_ id: ShapeID, _ title: String, _ words: String, at origin: CGPoint) {
        var record = AnyShapeRecord(ShapeRecord(id: id, StickyNote(frame: CGRect(origin: origin, size: CGSize(width: 190, height: 110)), text: MentionText(plain: words))))
        record[TitleProperty.self] = title
        editor.transact { $0.insert(record) }
    }
    note(ann, "Ann", "Runs the spring launch", at: CGPoint(x: 440, y: 40))
    note(sam, "Sam", "Design", at: CGPoint(x: 440, y: 180))
    note(printShop, "Print shop on the corner", "Posters by the 4th", at: CGPoint(x: 440, y: 320))
    let id = editor.add(StickyNote(frame: CGRect(x: 40, y: 40, width: 330, height: height), text: "Spring launch"))
    editor.addTypeLink(launch, to: id)
    let values: [(String, JSONValue)] = [
        ("owner", says(ann, "Ann")), ("stage", "ready"), ("reviewers", [says(ann, "Ann"), says(sam, "Sam"), "the board"]),
        ("where", ["printed": says(printShop, "Print shop on the corner"), "by": "2026-11-04"]),
        ("note", .string(MentionText([.text("ask "), .mention(sam, label: "Sam"), .text(" before "), .mention(gone, label: "Kim"), .text(" does")]).stored)), ("budget", 1480),
    ]
    for (name, value) in values { expect(try require(editor.fieldWriter).set(value, at: FieldPath(field: name), of: id)) }
    return id
}

/// A press on a row's value, as the click on it: its own pills take the press where they are, so it lands at the value's end.
@MainActor
private func pressRow(_ stage: GalleryStage, _ note: ShapeID, _ name: String) throws {
    let row = try require(stage.editor.rowBook?.rows(of: note).first { $0.name == name }, "a row \(name)")
    let point = stage.viewPoint(CGPoint(x: row.valueRect.maxX - 2, y: row.rect.midY))
    stage.press(at: point)
    stage.release(at: point)
    stage.spin()
    stage.spin()
}

/// The list open at the caret of the text with the keyboard, after `typed`, over the picture.
@MainActor
private func withList(_ stage: GalleryStage, typing typed: String) throws -> GalleryOutput {
    stage.window.type(typed)
    let view = try require(stage.window.firstResponder as? MentionTextView<AnyMentionable>, "a text that mentions")
    guard view.picker != nil else { throw GalleryFailure("the picker is open") }
    let caret = view.firstRect(forCharacterRange: NSRange(location: view.selectedRange().location, length: 0), actualRange: nil)
    return .image(try stage.pictureWithList(stage.listRows(in: view.caretListWindow), below: stage.window.convertFromScreen(caret)))
}

private let boardSize = CGSize(width: 680, height: 460)

@MainActor let valueMentionStates: [GalleryState] = [
    GalleryState("value-mentions-1-rows", "a note's rows: a pill for a shape, a list of them, a group that holds one, words round two, one deleted", size: boardSize) { stage in
        _ = try launchBoard(stage)
        return .image(stage.picture())
    },
    GalleryState("value-mentions-2-hover", "the pointer on the owner's pill: Ann's note is lit", size: boardSize) { stage in
        let note = try launchBoard(stage)
        let row = try require(stage.editor.rowBook?.rows(of: note).first { $0.name == "owner" })
        stage.hover(at: stage.viewPoint(CGPoint(x: row.valueRect.minX + 12, y: row.rect.midY)))
        stage.spin(0.4)
        return .image(stage.picture())
    },
    GalleryState("value-mentions-3-row-at", "`@s` typed in the owner's row: what can be mentioned", size: boardSize) { stage in
        let note = try launchBoard(stage)
        try pressRow(stage, note, "note")
        return try withList(stage, typing: " and @s")
    },
    GalleryState("value-mentions-4-card-list", "the card of the reviewers, a pill each", size: boardSize) { stage in
        let note = try launchBoard(stage)
        try pressRow(stage, note, "reviewers")
        return .image(stage.picture())
    },
    GalleryState("value-mentions-5-card-group", "the card of where: a pill in its cell", size: boardSize) { stage in
        let note = try launchBoard(stage)
        try pressRow(stage, note, "where")
        return .image(stage.picture())
    },
    GalleryState("value-mentions-6-panel", "the panel's boxes", size: boardSize) { stage in
        .image(try stage.panelPicture(of: try launchBoard(stage)))
    },
    GalleryState("value-mentions-7-connections", "the Connections tab of Ann's note: what mentions it, the value's name first", size: boardSize) { stage in
        _ = try launchBoard(stage)
        return .image(try stage.connectionsPicture(of: ann))
    },
]
