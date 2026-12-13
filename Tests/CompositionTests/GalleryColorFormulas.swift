import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import FormulaFaces
import Formulas
import Foundation
import Geometry
import Neighbors
import Selection
import TestKit
import Titles
import Types

// The gallery's states for a color that is a formula (added to `galleryStates` in GalleryTypesLook.swift as `colorFormulaStates`), on the
// sprint board: the late task red by its type's formula with the pointer on its dot and what it read lit, the type notes' `color` rows,
// a sprint frame turned orange by its own type's formula, and a note whose own formula gives its color.

private let boardSize = CGSize(width: 1_180, height: 912)

private let taskSchema = """
    {"type": "object", "properties": {"points": {"type": "number"}, "due": {"type": "string", "format": "date"}, "done": {"type": "boolean"},
      "$color": {"x-canvas-formula": "if(due < today and not done, 'red')"}}}
    """
private let sprintSchema = """
    {"type": "object", "properties": {"capacity": {"type": "number"}, "points": {"type": "number", "x-canvas-formula": "sum(inside.points)"},
      "$color": {"x-canvas-formula": "if(points >= capacity, 'orange')"}}}
    """

private let kindsScript = #"""
    sticky-note "Thing" schema: "{\"type\": \"object\", \"properties\": {\"hot\": {\"type\": \"boolean\"}}}" color: blue formulas: {"$color": "if(hot, 'red')"}
    sticky-note "Link" right of "Thing" gap: 60 relationship: true schema: "{\"type\": \"object\", \"properties\": {\"strength\": {\"type\": \"number\"}}}" color: blue formulas: {"$color": "if(strength > 4, 'red')"}
    sticky-note "Hot" below "Thing" gap: 40 is: "Thing" fieldValues: {"hot": true}
    sticky-note "Cold" right of "Hot" gap: 200 is: "Thing"
    sticky-note "Own color" below "Cold" gap: 120 is: "Thing" fieldValues: {"hot": true} color: green
    sticky-note "Own formula" below "Hot" gap: 120 is: "Thing" fieldValues: {"hot": true} formulas: {"$color": "'purple'"}
    frame "Hot frame" right of "Cold" gap: 60 size: 280x140 is: "Thing" fieldValues: {"hot": true}
    subboard "Hot board" below "Hot frame" gap: 60 is: "Thing" fieldValues: {"hot": true}
    reference below "Hot board" gap: 60 query: "[title=\"Hot\"]"
    edge "Hot" -> "Cold" is: "Link" fieldValues: {"strength": 5}
    edge "Own formula" -> "Own color" is: "Link"
    """#

@MainActor
private extension GalleryStage {
    func settle(_ ms: Int) {
        for _ in 0...(ms / 20) {
            scheduler.advance(by: .milliseconds(20))
            spinRunLoop(until: {
                self.scheduler.advance(by: .zero)
                return self.editor.formulas?.isBusy != true && self.editor.formulaFaces?.isWorking != true && self.editor.reach?.isAsking != true
            }, timeout: 10)
        }
    }

    func point(at location: CGPoint) {
        editor.pointerMoved(PointerEvent(location: location, timestamp: 0))
        settle(600)
    }
}

@MainActor
private func sprintBoard(_ stage: GalleryStage, task: Bool = true, sprint: Bool = true) -> ShapesByName {
    let editor = stage.editor, names = editor.addSprintBoard()
    func write(_ type: String, _ schema: String) {
        guard let id = names[type] else { return }
        editor.transact { $0.update(id) { $0[TypeSchemaProperty.self] = SchemaText(schema) } }
    }
    if task { write("Task", taskSchema) }
    if sprint { write("Sprint", sprintSchema) }
    stage.settle(1_000)
    stage.look(at: .zero)
    return names
}

@MainActor
let colorFormulaStates: [GalleryState] = [
    GalleryState("Colors-formulas-red", answers: "d-red", "the sprint board: the late task red by its type's formula, the pointer on the dot that says so (what the formula read lit, its pill open), the type's `color` row", size: boardSize) { stage in
        let names = sprintBoard(stage, sprint: false)
        let place = try require(stage.editor.formulaPlace(of: FormulaCell(try require(names["Fix login"]), "$color")), "the dot of Fix login's color")
        stage.point(at: stage.editor.camera.toView(CGPoint(x: place.midX, y: place.midY)))
        expect(stage.editor.formulaFaces?.reach != nil, "resting on the dot lights what the formula read")
        return .image(stage.picture())
    },
    GalleryState("Colors-formulas-rows", answers: "c-n-colordone", "the type notes: Task's `color` row after its fields with the dot of the color its formula names, Sprint's under its formula", size: boardSize) { stage in
        _ = sprintBoard(stage)
        stage.editor.selection = nil
        return .image(stage.picture())
    },
    GalleryState("Colors-formulas-frame", answers: "c-n-colordone", "Sprint 12 orange by its type's formula (its tab, border and surface), the dot on its type's chip", size: boardSize) { stage in
        _ = sprintBoard(stage)
        stage.editor.selection = nil
        stage.look(at: CGPoint(x: 330, y: 0))
        return .image(stage.picture())
    },
    GalleryState("Colors-formulas-own", answers: "-", "a note whose own formula gives its color: the dot after its title's pill", size: CGSize(width: 520, height: 300)) { stage in
        let editor = stage.editor
        let note = editor.formulaNote(of: [], title: "Total", ["cost": 40], at: CGPoint(x: 60, y: 80), width: 220)
        _ = editor.fieldWriter?.setFormula(FormulaText("if(cost > 30, 'red')"), of: note, "$color")
        stage.settle(600)
        editor.selection = nil
        return .image(stage.picture())
    },
    GalleryState("Colors-formulas-kinds", answers: "-", "what a formula gives on every kind that holds a color, with the dot that says so: a note, a frame, a subboard, an arrow in its type's pill, and a reference, drawn as its original is; beside each, the type's own blue where the formula gives none, a color set by hand, and a note's own formula", size: CGSize(width: 1_290, height: 900)) { stage in
        _ = try draw(script: kindsScript, dryRun: false, reveal: false, program: "canvas", in: stage.editor)
        stage.settle(800)
        stage.editor.selection = nil
        let all = stage.editor.document.shapes.compactMap { stage.editor.frame(inFile: $0.id) }.reduce(CGRect.null) { $0.union($1) }
        stage.look(at: CGPoint(x: all.minX - 30, y: all.minY - 40))
        return .image(stage.picture())
    },
]
