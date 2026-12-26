import Canvas
import Selection

/// The pill at the view's edge that leads back to what's pinned (`PinState.mark`).
struct PinOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let mark = context.editor.pin?.mark else { return }
        let button = AnyHashable(PinButton())
        let fill = context.editor.pressedButton == button ? PinStyle.pressed : context.editor.hoveredButton == button ? PinStyle.hovered : PinStyle.fill
        Self.pill(named: mark.name, hasWay: mark.angle != nil)
            .draw(in: mark.rect, angle: mark.angle, look: EdgePill.Look(fill: fill, ink: PinStyle.ink, edge: ReachStyle.pinned), context.cg)
    }

    static func pill(named name: String, hasWay: Bool) -> EdgePill { EdgePill(lead: .symbol(PinStyle.symbol), name: name, hasWay: hasWay) }
}

/// The pill as a canvas button: there is one.
struct PinButton: Hashable, Sendable {}
