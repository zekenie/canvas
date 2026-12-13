import Adornments
import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Formulas
import Foundation
import Frames
import Mentions
import Selection
import StickyNotes
import Subboards
import TestKit
import Titles
import Types

// What a frame, a subboard and an arrow say of their values (the approved picture puts the four beside each other): a frame's tab after its title,
// the foot of a subboard's card under its small picture, an arrow's pill. Added to `galleryStates` (GalleryTypesLook.swift) as `elsewhereStates`.
// The stage is the size of the picture's own cells: 390 by 170 points, and 200 for a card and an arrow.

private let cell = CGSize(width: 390, height: 170)
private let tallCell = CGSize(width: 390, height: 200)
private let wideCell = CGSize(width: 560, height: 170)
private let crowdedCell = CGSize(width: 590, height: 400)
/// An arrow's pill is whole where the line is 128 points longer than it is wide: the notes are further apart than in the picture's cell.
private let arrowCell = CGSize(width: 480, height: 200)

private func elsewhereID(_ n: Int) -> ShapeID {
    ShapeID(UUID(uuidString: String(format: "0E5B2F%02X-0000-4000-8000-0000000000%02X", n, n))!)
}

/// Until every answer stands.
@MainActor
private func landAnswers(_ stage: GalleryStage) {
    for _ in 0..<400 {
        stage.spin(0.02)
        if stage.editor.formulas?.isBusy != true { break }
    }
    stage.spin(0.02)
}

private let sprintSchema = #"{"type": "object", "properties": {"points": {"type": "number", "x-canvas-formula": "sum(inside.points)"}, "capacity": {"type": "number"}}}"#
private let taskSchema = #"{"type": "object", "properties": {"points": {"type": "number"}, "due": {"type": "string", "format": "date"}, "done": {"type": "boolean"}}}"#

/// The sprint of the picture: a frame of the Sprint type, its points the sum of its tasks' and its capacity 22, holding two tasks in view and two below.
@MainActor
private func sprint(_ stage: GalleryStage, width: CGFloat = 362) -> (frame: ShapeID, fix: ShapeID, csv: ShapeID) {
    let editor = stage.editor
    let type = editor.formulaType(elsewhereID(6), "Sprint", "", sprintSchema, at: CGPoint(x: 3000, y: 3000))
    let task = editor.formulaType(elsewhereID(0), "Task", "", taskSchema, at: CGPoint(x: 3000, y: 3300))
    let frame = editor.add(Frame(frame: CGRect(x: 14, y: 38, width: width, height: 340)), title: "Sprint 12")
    editor.addTypeLink(type, to: frame)
    editor.transact("Capacity") { $0.update(frame) { $0[FieldValuesProperty.self] = FieldValues(["capacity": 22]) } }
    var tasks: [ShapeID] = []
    let fix = editor.formulaNote(of: [task], title: "Fix login", ["points": 5, "due": "2020-12-09", "done": false], at: CGPoint(x: 30, y: 84), width: 160)
    let csv = editor.formulaNote(of: [task], title: "CSV export", ["points": 3, "due": "2099-12-18", "done": false], at: CGPoint(x: 206, y: 84), width: 160)
    let search = editor.formulaNote(of: [task], title: "Search", ["points": 8, "due": "2099-12-21", "done": false], at: CGPoint(x: 30, y: 244), width: 160)
    let invites = editor.formulaNote(of: [task], title: "Invites", ["points": 8, "due": "2099-12-22", "done": false], at: CGPoint(x: 206, y: 244), width: 160)
    tasks = [fix, csv, search, invites]
    editor.put(tasks, in: frame)
    landAnswers(stage)
    editor.selection = nil
    return (frame, fix, csv)
}

/// The Types module of the picture: a card on the Module type's indigo holding 133 small notes, `files = 133` and `lines = 28,649` along its foot.
@MainActor
private func module(_ stage: GalleryStage, width: CGFloat = 250, formulas: Bool = true) throws -> ShapeID {
    let editor = stage.editor
    let type = editor.formulaType(elsewhereID(1), "Module", "", TypeSchemaProperty.starter, at: CGPoint(x: 3000, y: 3000))
    let card = editor.add(Subboard(frame: CGRect(x: 70, y: 42, width: width, height: 130)), title: "Types")
    editor.addTypeLink(type, to: card)
    editor.transact(on: BoardID(owner: card), "Files") { transaction in
        for index in 0..<133 {
            let frame = CGRect(x: CGFloat(index % 21) * 90, y: CGFloat(index / 21) * 70, width: 72, height: 48)
            transaction.insert(ShapeRecord(StickyNote(frame: frame, text: MentionText(plain: ""), givenHeight: 48)))
        }
    }
    let writer = try require(editor.fieldWriter)
    if formulas {
        writer.setFormula(FormulaText("130 + 3", order: .labelsFirst), of: card, "files")
        writer.setFormula(FormulaText("28000 + 649", order: .labelsFirst), of: card, "lines")
    } else {
        writer.addValue(HeldValue(typed: 133), named: "files", to: card)
        writer.addValue(HeldValue(typed: 28_649), named: "lines", to: card)
    }
    landAnswers(stage)
    // The picture of the card's board takes a few frames to build.
    for _ in 0..<8 {
        _ = stage.picture()
        stage.spin(0.05)
    }
    editor.selection = nil
    return card
}

/// Berlin and Prague, each with the nights it has, and the line between them, which says its hours: an arrow of no type.
@MainActor
private func trip(_ stage: GalleryStage, values: JSONObject = ["hours": 4]) -> ShapeID {
    let editor = stage.editor
    let berlin = editor.formulaNote(of: [], title: "Berlin", ["nights": 3], at: CGPoint(x: 14, y: 62), width: 130)
    let prague = editor.formulaNote(of: [], title: "Prague", ["nights": 2], at: CGPoint(x: 336, y: 62), width: 130)
    let arrow = editor.formulaArrow(berlin, prague)
    editor.transact("Hours") { $0.update(arrow) { $0[FieldValuesProperty.self] = FieldValues(values) } }
    landAnswers(stage)
    editor.selection = nil
    return arrow
}

@MainActor
let elsewhereStates: [GalleryState] = [
    GalleryState("Elsewhere-frame", answers: "where", "a frame's tab: its title, then its values in a line: `points = 24` worked out, `capacity 22` typed", size: cell) { stage in
        _ = sprint(stage)
        return canvas(stage)
    },
    GalleryState("Elsewhere-frame-lit", answers: "-", "resting on the frame's points: the value in its purple box on the tab, the tasks' points it came from outlined", size: cell) { stage in
        let board = sprint(stage)
        stage.editor.formulaLight?.marks = [
            FormulaCell(board.frame, "points"): FormulaMark(.answer),
            FormulaCell(board.fix, "points"): FormulaMark(.read),
            FormulaCell(board.csv, "points"): FormulaMark(.read),
        ]
        return canvas(stage)
    },
    GalleryState("Elsewhere-frame-folded", answers: "-", "a narrow frame: the title whole, what doesn't fit a quiet `+1 ›`", size: cell) { stage in
        _ = sprint(stage, width: 200)
        return canvas(stage)
    },
    GalleryState("Elsewhere-frame-zoomed-out", answers: "-", "zoomed out a tab shows its title alone", size: cell) { stage in
        _ = sprint(stage)
        return canvas(stage, zoom: 0.3)
    },
    GalleryState("Elsewhere-frame-read", answers: "-", "each look a value is lit in on a tab: the answer rested on, one it read, one left out of it, and the one under the pointer", size: wideCell) { stage in
        let editor = stage.editor
        let frame = editor.add(Frame(frame: CGRect(x: 14, y: 38, width: 532, height: 110)), title: "Looks")
        editor.transact("Values") { $0.update(frame) { $0[FieldValuesProperty.self] = FieldValues(["answer": 24, "read": 22, "left": 12, "pointed at": 7, "plain": 3]) } }
        editor.selection = nil
        editor.formulaLight?.marks = [FormulaCell(frame, "answer"): FormulaMark(.answer), FormulaCell(frame, "read"): FormulaMark(.read), FormulaCell(frame, "left"): FormulaMark(.left)]
        let part = try require(editor.adornmentFrames(of: frame).flatMap(\.parts).first { $0.id == AdornmentPartID(FormulaCell(frame, "pointed at")) })
        stage.hover(at: CGPoint(x: part.rect.midX, y: part.rect.midY))
        return canvas(stage)
    },
    GalleryState("Elsewhere-frame-crowded", answers: "-", "nested frames whose tabs meet: every title as it is without values, and after each what fits before the next; one turned down its edge, one too narrow for its title, a title of 200 characters, forty values", size: crowdedCell) { stage in
        let editor = stage.editor
        let long = String(repeating: "a title that goes on and on ", count: 8)
        @MainActor func frame(_ rect: CGRect, _ title: String, _ values: JSONObject) {
            let id = editor.add(Frame(frame: rect), title: title)
            editor.transact("Values") { $0.update(id) { $0[FieldValuesProperty.self] = FieldValues(values) } }
        }
        let many = JSONObject(uniqueKeysWithValues: (1...40).map { ("v\($0)", JSONValue.number(Double($0))) })
        frame(CGRect(x: 14, y: 30, width: 560, height: 150), "Outer", ["points": 24, "capacity": 22, "owner": "Dana Whitfield"])
        frame(CGRect(x: 190, y: 30, width: 260, height: 120), "The one inside", ["points": 8, "capacity": 9])
        frame(CGRect(x: 210, y: 36, width: 130, height: 60), "Inmost", ["points": 8])
        frame(CGRect(x: 14, y: 210, width: 44, height: 170), "Tall", ["points": 24, "capacity": 22])
        frame(CGRect(x: 90, y: 210, width: 60, height: 80), "Narrower than its title", ["points": 24])
        frame(CGRect(x: 180, y: 210, width: 394, height: 70), long, ["points": 24])
        frame(CGRect(x: 180, y: 310, width: 394, height: 70), "Forty", many)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Elsewhere-drafts", answers: "-", "a formula left half written: its `=` and what was typed, quiet; one with no name yet: an amber `name`; a slip in red; a value typed over an answer", size: wideCell) { stage in
        let editor = stage.editor
        let type = editor.formulaType(elsewhereID(7), "Job", "", #"{"type": "object", "properties": {"total": {"type": "number", "x-canvas-formula": "12 * 4"}}}"#, at: CGPoint(x: 3000, y: 3000))
        let frame = editor.add(Frame(frame: CGRect(x: 14, y: 38, width: 532, height: 110)), title: "Drafts")
        editor.addTypeLink(type, to: frame)
        editor.transact("Total") { $0.update(frame) { $0[FieldValuesProperty.self] = FieldValues(["total": 50]) } }
        let writer = try require(editor.fieldWriter)
        writer.put([frame: HeldValue(formula: KeptFormula(draft: "sum(cost"))], as: "cost")
        writer.put([frame: HeldValue(formula: KeptFormula(FormulaText("flights + 1")))], as: "slip")
        writer.put([frame: HeldValue(formula: KeptFormula(draft: "180"))], as: "")
        landAnswers(stage)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Elsewhere-subboard", answers: "where", "a subboard's card: its small picture above, its values along its foot: `files = 133` and `lines = 28,649`", size: tallCell) { stage in
        _ = try module(stage)
        return canvas(stage)
    },
    GalleryState("Elsewhere-subboard-typed", answers: "-", "the same values typed, with no `=`; the card's picture fitted above them", size: tallCell) { stage in
        _ = try module(stage, formulas: false)
        return canvas(stage)
    },
    GalleryState("Elsewhere-subboard-lit", answers: "-", "resting on the card's files: its box on the foot", size: tallCell) { stage in
        let card = try module(stage)
        stage.editor.formulaLight?.marks = [FormulaCell(card, "files"): FormulaMark(.answer)]
        return canvas(stage)
    },
    GalleryState("Elsewhere-subboard-narrow", answers: "-", "a narrow card: `+2 ›` where the values have no room", size: tallCell) { stage in
        _ = try module(stage, width: 120)
        return canvas(stage)
    },
    GalleryState("Elsewhere-arrow", answers: "where", "an arrow of no type that holds a value: a pill of its own on the line, its name quiet, its value in full", size: arrowCell) { stage in
        _ = trip(stage)
        return canvas(stage)
    },
    GalleryState("Elsewhere-arrow-more", answers: "-", "an arrow with three values: the first in its pill, `+2 ›` after it", size: arrowCell) { stage in
        _ = trip(stage, values: ["hours": 4, "stops": 2, "tolls": 12])
        return canvas(stage)
    },
    GalleryState("Elsewhere-arrow-shapes", answers: "-", "the pill on a curved arrow, beside a label, a dot on a short one and on a close loop, whole on a wide one; and a relationship's, which says a value of its own", size: crowdedCell) { stage in
        let editor = stage.editor
        @MainActor func note(_ x: CGFloat, _ y: CGFloat) -> ShapeID { editor.formulaNote(of: [], title: nil, words: "", [:], at: CGPoint(x: x, y: y), width: 60) }
        let a = note(20, 60), b = note(500, 60), c = note(20, 180), d = note(20, 300), e = note(500, 300)
        @MainActor func arrow(_ from: ShapeID, _ to: ShapeID, bend: CGFloat = 0, text: String = "", of type: ShapeID? = nil) {
            let id = editor.formulaArrow(from, to, text: text, of: type)
            editor.transact("Values") { transaction in
                transaction.update(id, as: Arrow.self) { $0.props.bend = bend }
                transaction.update(id) { $0[FieldValuesProperty.self] = FieldValues(["hours": 4, "stops": 2]) }
            }
        }
        arrow(a, b, bend: -50)
        arrow(a, b, bend: 60, text: "by train")
        arrow(a, c)
        for (note, bend) in [(c, -44), (d, -120)] as [(ShapeID, CGFloat)] {
            func side(_ y: CGFloat) -> ArrowTerminal { .bound(ArrowBinding(shapeID: note, normalizedAnchor: CGPoint(x: 1, y: y), isPrecise: true, isExact: false)) }
            editor.transact("Loop") { transaction in
                var loop = AnyShapeRecord(ShapeRecord(id: ShapeID(), Arrow(start: side(0.2), end: side(0.8), bend: bend)))
                loop[FieldValuesProperty.self] = FieldValues(["hours": 4, "stops": 2])
                transaction.insert(loop)
            }
        }
        let type = editor.formulaType(elsewhereID(8), "Leg", "", TypeSchemaProperty.starter, at: CGPoint(x: 3000, y: 3000))
        editor.transact("Relationship") { $0.update(type) { $0[RelationshipProperty.self] = true } }
        arrow(d, e, bend: 60, of: type)
        editor.selection = nil
        return canvas(stage)
    },
    GalleryState("Elsewhere-arrow-lit", answers: "-", "resting on the arrow's hours: its box inside the pill", size: arrowCell) { stage in
        let arrow = trip(stage)
        stage.editor.formulaLight?.marks = [FormulaCell(arrow, "hours"): FormulaMark(.answer)]
        return canvas(stage)
    },
]
