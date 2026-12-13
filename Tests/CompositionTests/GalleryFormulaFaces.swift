import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import FormulaFaces
import Formulas
import Geometry
import Neighbors
import Selection
import TestKit
import Types

// The gallery's states for resting on an answer (added to `galleryStates` in GalleryTypesLook.swift as `formulaFacesStates`), each on one
// of the three boards with formulas (`FormulaBoards`), the pointer rested or the keyboard put there and waited out: an average, a type's
// formula, a chain of steps and one name of its formula, two frames' sums, a loop, an answer that waits for it, one with nothing to read, what was read past the
// window's edge, and the keyboard on an answer in a note being edited.

private let boardSize = CGSize(width: 1_180, height: 912)
private let planSize = CGSize(width: 1_180, height: 672)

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

    /// The pointer on a point of the window, left there until what it lights is lit.
    func point(at location: CGPoint) {
        editor.pointerMoved(PointerEvent(location: location, timestamp: 0))
        settle(600)
    }

    /// The pointer on a value of a shape, until what it read is lit.
    func rest(on shape: ShapeID?, _ slot: String, _ content: FormulaCell.Content = .value) throws {
        settle(1_000)
        let place = try require(editor.formulaPlace(of: FormulaCell(try require(shape), slot, content)), "a place for \(slot)")
        point(at: editor.camera.toView(CGPoint(x: place.midX, y: place.midY)))
        expect(editor.formulaFaces?.reach != nil, "\(slot) is lit")
    }
}

@MainActor
private func state(_ file: String, answers: String, _ draws: String, size: CGSize = boardSize, board: @escaping @MainActor (CanvasEditor) -> ShapesByName,
                   _ look: @escaping @MainActor (GalleryStage, ShapesByName) throws -> Void) -> GalleryState {
    GalleryState("Formulas-\(file)", answers: answers, draws, size: size) { stage in
        let names = board(stage.editor)
        stage.look(at: .zero)
        try look(stage, names)
        return .image(stage.picture())
    }
}

@MainActor
let formulaFacesStates: [GalleryState] = [
    state("rest-average", answers: "o-rest", "the pointer on Acme's average order: its two orders' totals and arrows lit, the formula after its chip, the rest of the board dimmed",
          board: { $0.addOrdersBoard() }) { stage, names in
        try stage.rest(on: names["Acme"], "averageOrder")
    },
    state("rest-type", answers: "s-type", "the pointer on the formula of the Customer type: every customer, and what each read", board: { $0.addOrdersBoard() }) { stage, names in
        try stage.rest(on: names["Customer"], "averageOrder", .formula)
    },
    state("rest-nothing", answers: "-", "the pointer on an average with no orders to read", board: { $0.addOrdersBoard() }) { stage, names in
        try stage.rest(on: names["Initech"], "averageOrder")
    },
    state("rest-chain", answers: "d-launch", "the pointer on the end of the last step of a plan: each step before it fainter, the one another outlasted faintest", size: planSize,
          board: { $0.addPlanBoard() }) { stage, names in
        try stage.rest(on: names["Launch"], "ends")
    },
    state("rest-name", answers: "d-launch", "the pointer on one name of the formula in the pill: what that name read, the rest of it fainter", size: planSize,
          board: { $0.addPlanBoard() }) { stage, names in
        try stage.rest(on: names["Launch"], "ends")
        let pill = try require(stage.editor.formulaFaces?.pillInfo)
        for x in stride(from: pill.rect.minX + 4, to: pill.rect.maxX, by: 4) where stage.editor.formulaFaces?.look?.only == nil {
            stage.editor.pointerMoved(PointerEvent(location: stage.editor.camera.toView(CGPoint(x: x, y: pill.rect.midY)), timestamp: 0))
            stage.settle(0)
        }
        stage.settle(600)
    },
    state("rest-loop", answers: "-", "a plan whose first step comes after its last: the loop lit red, its pill naming the arrow that closes it", size: planSize,
          board: { $0.addPlanBoard() }) { stage, names in
        stage.editor.formulaArrow(try require(names["Design"]), try require(names["Build"]), of: names["After"])
        stage.editor.selectedShapeIDs = []
        try stage.rest(on: names["Build"], "ends")
    },
    state("rest-waits", answers: "-", "the pointer on an answer that waits: the shape with the trouble and the arrow there, what is wrong in the pill", size: planSize,
          board: { $0.addPlanBoard() }) { stage, names in
        stage.editor.formulaArrow(try require(names["Design"]), try require(names["Build"]), of: names["After"])
        stage.editor.selectedShapeIDs = []
        try stage.rest(on: names["Test"], "ends")
    },
    state("rest-sum", answers: "d-total", "the pointer on the points of a task that is a bug: its severity lit, its formula after its chip", size: CGSize(width: 1_180, height: 664),
          board: { $0.addSprintBoard() }) { stage, names in
        try stage.rest(on: names["Crash on save"], "points")
    },
    state("rest-sprints", answers: "-", "the pointer on the formula of the Sprint type: both sprints, and the points each adds up", size: CGSize(width: 1_180, height: 664),
          board: { $0.addSprintBoard() }) { stage, names in
        try stage.rest(on: names["Sprint"], "points", .formula)
    },
    state("rest-far", answers: "-", "close up, what was read past the edges of the window counted there", size: CGSize(width: 800, height: 420), board: { $0.addOrdersBoard() }) { stage, names in
        stage.look(at: CGPoint(x: 380, y: 440), zoom: 1.2)
        try stage.rest(on: names["Globex"], "averageOrder")
    },
    state("rest-keys", answers: "o-rest", "a note being edited with the keyboard on its answer: lit as the pointer lights it", board: { $0.addPlanBoard() }) { stage, names in
        stage.settle(1_000)
        let launch = try require(names["Launch"])
        let row = try require(stage.editor.rowBook?.rows(of: launch).first { $0.name == "days" })
        stage.editor.selection = launch
        expect(stage.editor.beginEditing(launch, at: CGPoint(x: row.valueRect.minX + 6, y: row.rect.midY)))
        stage.settle(0)
        KeyDriver(stage.window).send(.tab)
        stage.settle(600)
    },
]
