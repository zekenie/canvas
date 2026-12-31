import Adornments
import AppKit
import Canvas
import CoreGraphics
import Selection

// A double-click on a title's pill or tab types the title, on a shape of any kind whose title is typed at all (it holds
// `TitleProperty`), one that shows only its dim placeholder included. Opening the shape, and typing in its words, is a
// double-click on the shape itself.

extension CanvasEditor {
    /// Types the title of a shape double-clicked at `point` on its pill or tab: in the kind's own editor where that reaches the point
    /// (a name typed as the shape is put down, rows typed under a name), else in a field laid over the pill, as the words under it stay.
    /// False where the point is on neither, or the shape can't change: the double-click goes on to what it does to the shape.
    func nameAtPill(of id: ShapeID, at point: CGPoint) -> Bool {
        guard let pill = titlePillRect(of: id), pill.contains(point), !isReadOnly(id), let record = document[id] else { return false }
        selection = id
        if editingFrame(of: id)?.contains(point) == true { return beginEditing(id, at: point, clickCount: 2) }
        endEditing()
        return showCard(titleCard(for: record, over: pill))
    }

    /// The field over a pill, on a card: each change is the title, in one step ("Rename Note") until the card closes.
    private func titleCard(for record: AnyShapeRecord, over pill: CGRect) -> CanvasCard {
        let id = record.id, kind = registry.label(of: record.kind).name, step = "Rename \(kind)"
        let dress = registry.titleDress(of: record, in: TitleLookContext(self))
        let field = TitleField(title: record[TitleProperty.self], systemImage: dress.symbol, tint: dress.tint,
                               placeholder: dress.placeholder ?? "Untitled \(kind)", overTab: registry.hasTitleTab(record.kind), name: "\(kind) name")
        // The pill's height on screen now, which the field draws at, and its chip's width at that.
        let height: @MainActor () -> CGFloat = { [weak self] in
            guard let zoom = self?.shapeContext.zoom else { return AdornmentLayout.rowHeight }
            return AdornmentLayout.rowHeight * AdornmentLayout.scale(atZoom: zoom) * zoom
        }
        let card = CanvasCard(id: PillNaming(shape: id), about: id, anchor: pill, placement: .over(leading: 0, line: height()), view: field,
                              firstResponder: field.field, stepName: step, accessibilityLabel: "\(kind) name",
                              size: { [weak field] _ in
                                  let height = height()
                                  return CGSize(width: (field?.chipWidth ?? 0) * height / AdornmentLayout.rowHeight, height: height)
                              })
        let key = card.id
        field.typed = { [weak self] text in
            let title = TitleProperty.folded(text)
            // A change that changes nothing (the same blank twice) is no step.
            if self?.document[id]?[TitleProperty.self] != title {
                self?.transact(nil, coalescing: key) { $0.update(id) { $0[TitleProperty.self] = title } }
            }
            self?.cardDidResize()
        }
        field.finished = { [weak self] _ in self?.closeCard() }
        return card
    }
}

/// The card a title is typed on, one a shape.
private struct PillNaming: Hashable, Sendable {
    let shape: ShapeID
}
