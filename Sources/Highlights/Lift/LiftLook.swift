import AppKit
import Canvas
import CoreGraphics
import Geometry
import Neighbors

/// Lift: the thing comes up off the board toward the person and stays up until it is put down. No line, no color and, with nothing said, no
/// words: only that it is nearer than everything round it.
@MainActor
final class LiftLook: RaisingLook {
    let leaves = LiftStyle.leaves
    let lifting = Lifting()

    func settles(_ scene: HighlightScene) -> Double {
        let words = scene.shown.words == nil ? 0 : LiftStyle.words + LiftStyle.wordsAppear
        guard !scene.clock.isReduced else { return LiftStyle.fades }
        return max(LiftStyle.settles + LiftStyle.stagger * Double(max(Lifting.shapes(scene).count - 1, 0)), words)
    }

    func lights(_ scene: HighlightScene) -> Double { scene.clock.isReduced ? 0 : LiftStyle.lights }

    func things(_ scene: HighlightScene) -> [Lifted] {
        lifting.things(scene) { shapes in
            let first = scene.clock.since + min(LiftStyle.lead, scene.clock.travel * LiftStyle.leadPart)
            return shapes.indices.map { first - Double($0) * LiftStyle.stagger }
        }
    }

    // MARK: Words

    /// Under the card, on the board, once it has settled; where there is no room, over its name. Beside it they would lie on an arrow and read
    /// as the arrow's own.
    func drawOver(_ scene: HighlightScene, in cg: CGContext) {
        guard scene.shown.words != nil, let first = scene.first?.place else { return }
        let clock = scene.clock
        let opacity = (clock.isReduced ? ramp(clock.since, 0, LiftStyle.fades) : ramp(clock.since, LiftStyle.words, LiftStyle.wordsAppear))
            * (1 - ramp(clock.left, 0, LiftStyle.wordsLeave))
        scene.sayUnder(first, lifting, opacity: opacity, in: cg)
    }

    func draw(_ scene: HighlightScene, in minimap: MinimapContext) { lifting.draw(things(scene), scene, in: minimap) }

    // MARK: At the view's edge

    /// The app's own pill, as white as what is up; black on a light board.
    func label(_ name: String, for view: CGRect?, in editor: CanvasEditor, clearOf occupied: inout [CGRect]) -> EdgeLabel {
        .pill(name, lead: .none, for: view, in: editor, clearOf: &occupied) { isDark, touch in
            EdgePill.Look(fill: LiftStyle.labelFill(touch, isDark: isDark), ink: LiftStyle.labelInk(isDark: isDark))
        }
    }
}

extension HighlightScene {
    /// Draws the words by something that is up: under a card, else over its name or beside it; by an arrow's words or its line.
    @MainActor
    func sayUnder(_ place: HighlightPlace, _ lifting: Lifting, opacity: CGFloat, in cg: CGContext) {
        if case .line(let strokes) = place.form { return sayAlong(place, strokes, off: LiftStyle.wordsOffLine, opacity: opacity, in: cg) }
        guard let record = editor.document[place.shape] else { return }
        let lifted = lifting.card(record, [place], self), card = lifted.rect(1)
        let name = editor.nameRect(over: place.shape, place.card).map { lifted.raised(editor.camera.toView($0), 1) }
        sayBeside(place, { size in
            let low = card.maxY + LiftStyle.wordsUnder - 12 + size.height / 2, high = (name?.minY ?? card.minY) - LiftStyle.wordsOver + 12 - size.height / 2
            return [low, high].flatMap { y in [card.minX + size.width / 2, card.midX, card.maxX - size.width / 2].map { CGPoint(x: $0, y: y) } }
                + (name.map { [CGPoint(x: $0.maxX + LiftStyle.wordsByName + size.width / 2, y: $0.midY)] } ?? [])
        }, opacity: opacity, in: cg)
    }
}
