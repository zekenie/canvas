import AppKit
import Canvas
import Selection

extension PluginRegistrar {
    /// Running a prompt, turning its card over, what comes back kept in the file, and keeping it on the board.
    mutating func promptRuns(reducesMotion: @escaping @MainActor () -> Bool) {
        declare(file: PromptAnswersProperty.self)
        // One line for the app, as four runs go at a time in it.
        let line = RunLine()
        service { editor in
            let runner = PromptRunner(editor: editor, line: line, reducesMotion: reducesMotion)
            editor.promptParts?.runs = runner
            return runner
        }
        raisesShapes(CardTurning())
        cardPresses(on: PromptCard.self, named: "corner", order: -1) { editor, shape in
            guard let runner = editor.promptRunner, let frame = editor.shapeContext.frame(of: AnyShapeRecord(shape)) else { return [] }
            let corner = CGRect(x: frame.maxX - ThreadStyle.corner, y: frame.minY, width: ThreadStyle.corner, height: ThreadStyle.corner)
            return [CardPress("turn", ThreadStyle.turnOver, rect: corner) { _ in runner.turn(shape.id) }]
        }
        keeping()
    }
}

extension PromptRunner: PromptRunning {}

extension CanvasEditor {
    var promptRunner: PromptRunner? { service(PromptRunner.self) }
}
