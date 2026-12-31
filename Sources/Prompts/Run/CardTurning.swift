import Canvas
import CoreGraphics
import Selection

extension PromptRunner {
    /// Turns a card to what's sent, or back; a run goes on.
    public func turn(_ prompt: ShapeID) { turn(prompt, to: !(turning[prompt]?.back ?? isTurned(prompt))) }

    private func isTurned(_ prompt: ShapeID) -> Bool { editor.promptBoard?.look(of: prompt).isTurned == true }

    /// To the back, or to the words: a short squash across and back, the sides changed half way; none with less motion asked for.
    func turn(_ prompt: ShapeID, to back: Bool) {
        guard back != (turning[prompt]?.back ?? isTurned(prompt)) else { return }
        if reducesMotion() || editor.document[prompt] == nil {
            turning[prompt] = nil
            turned(prompt, to: back)
        } else {
            turning[prompt] = (editor.scheduler.now, back)
            moveTurning()
        }
    }

    private func turned(_ prompt: ShapeID, to back: Bool) { editor.promptBoard?.look(at: prompt) { $0.isTurned = back } }

    /// How far round a card is, from 0 to 1.
    private func turned(since start: Duration) -> Double { min(1, (editor.scheduler.now - start) / AnswerStyle.turn) }

    private func moveTurning() {
        guard turner == nil, !turning.isEmpty else { return }
        turner = editor.scheduler.schedule(after: AnswerStyle.turnFrame) { [weak self] in
            guard let self else { return }
            turner = nil
            for (prompt, turn) in turning {
                let far = turned(since: turn.start)
                if far >= 0.5, isTurned(prompt) != turn.back { turned(prompt, to: turn.back) }
                if far >= 1 { turning[prompt] = nil }
            }
            editor.setNeedsDisplay()
            moveTurning()
        }
    }

    /// The cards half way round, narrower about their middles.
    var squashed: [RaisedShape] {
        turning.compactMap { prompt, turn in
            guard let record = editor.document[prompt], let frame = editor.shapeContext.frame(of: record) else { return nil }
            let across = max(AnswerStyle.turnEdge, CGFloat(abs(1 - 2 * turned(since: turn.start))))
            let squash = CGAffineTransform(translationX: frame.midX, y: 0).scaledBy(x: across, y: 1).translatedBy(x: -frame.midX, y: 0)
            return RaisedShape(prompt, through: squash, settled: frame, risen: 0)
        }
    }
}

/// Draws the cards that are turning over through their squash.
struct CardTurning: ShapeRaising {
    func raised(in editor: CanvasEditor) -> [RaisedShape] {
        guard let runner = editor.promptRunner, !runner.turning.isEmpty else { return [] }
        return runner.squashed
    }

    func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {}
}
