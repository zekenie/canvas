import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import Foundation
import TestKit
import Types

// What the list by a formula being written, and the light on the board, wait for: answers the engine works out off the main actor.

extension WritingRig {
    /// Everything the list and the light are working out has landed: what each row comes to, the names of what the shape holds, what is
    /// lit on the board.
    func land() {
        settle()
        for _ in 0..<3 {
            _ = spinRunLoop(until: {
                self.h.scheduler.advance(by: .milliseconds(100))
                return self.editor.inPlaceWriting?.isWorking != true && self.editor.formulaFaces?.isWorking != true && self.editor.formulas?.isBusy != true
            }, timeout: 8)
            window.settle()
        }
    }

    /// Types, and waits for the list.
    func write(_ words: String) {
        type(words)
        land()
    }

    /// Everything typed in the field with the keyboard is taken away.
    func clear() {
        field?.selectAll(nil)
        press(.delete)
        land()
    }

    /// The rows of the list that can be picked, without the notes and the heading.
    var choices: [String] { rows.filter { !$0.isEmpty } }

    /// The faces of what is lit: which values are lit as what.
    func lit(_ shape: ShapeID, _ slot: String) -> FormulaMark.Part? { editor.formulaMark(of: FormulaCell(shape, slot))?.part }
}
