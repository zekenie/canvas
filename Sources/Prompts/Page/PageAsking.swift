import AppKit
import Canvas
import CoreGraphics
import Geometry
import Selection

// A question on a file changes no size: it hangs over what's under it, past the card's foot where it must. A section Find holds open makes the
// card taller with nothing written, so nothing under it moves. While a file asks, or Find is at it, it's over what it reaches: drawn there, and
// pressed there.

/// A choice of a file's question, where another card may lie over it.
struct AskedFace: Hashable, @unchecked Sendable {
    /// Made only of a `CardPress`'s id, which is `Sendable`.
    let id: AnyHashable
}

/// The files that ask something, and the one Find is at, drawn over the rest while they do.
public struct AskingCards: ShapeRaising {
    public init() {}

    public func raised(in editor: CanvasEditor) -> [RaisedShape] {
        // What it asks, which may hang past its foot, is in front of its outline and handles.
        Self.files(in: editor).map { file in
            let asked = editor.document[file.id]?.typed(as: SkillFile.self).flatMap { PageSheet.asked(on: $0, in: editor)?.rect }
            let front = asked.map { CGPath(roundedRect: $0, cornerWidth: PromptStyle.bubbleRadius, cornerHeight: PromptStyle.bubbleRadius, transform: nil) }
            return RaisedShape(file.id, through: .identity, settled: file.frame, risen: 0, front: front)
        }
    }

    /// Darker than a card's own, and wider: it lies over the next one, which is as white.
    public func drawShadows(of shapes: [RaisedShape], in context: OverlayContext) {
        let cg = context.cg, scale = context.zoom
        for shape in shapes {
            cg.setShadow(offset: CGSize(width: 0, height: -PromptStyle.liftDown * scale), blur: PromptStyle.liftBlur * scale, color: PromptStyle.liftShade.cgColor)
            cg.setFillColor(PromptStyle.paper.cgColor)
            cg.addPath(PromptStyle.path(shape.settled))
            cg.fillPath()
        }
    }

    /// The files of the board shown that are over the rest, back to front.
    @MainActor static func files(in editor: CanvasEditor) -> [(id: ShapeID, frame: CGRect)] {
        guard let board = editor.promptBoard else { return [] }
        let asking = Set(board.asking).union(board.foundAt.map { [$0] } ?? [])
        guard !asking.isEmpty else { return [] }
        let document = editor.document
        return asking.compactMap { id in document.index(of: id).map { (id, $0) } }.sorted { $0.1 < $1.1 }.compactMap { id, _ in
            guard document[id]?.kind == SkillFile.kind, let frame = editor.shapeContext.frame(of: id) else { return nil }
            return (id, frame)
        }
    }
}

extension PluginRegistrar {
    mutating func pageAsking() {
        raisesShapes(AskingCards())
        decorationHits(withParts: { editor, point, include in
            for (id, frame) in AskingCards.files(in: editor).reversed() {
                guard let record = editor.document[id], include(record), let file = record.typed(as: SkillFile.self) else { continue }
                let asked = PageSheet.asked(on: file, in: editor)
                guard frame.contains(point) || asked?.rect.contains(point) == true else { continue }
                if let asked, asked.rect.contains(point) {
                    return DecorationHit(shape: id, part: asked.presses.last { $0.rect.contains(point) }.map { AskedFace(id: AnyHashable($0.id)) })
                }
                if id == editor.promptBoard?.foundAt { return DecorationHit(shape: id, part: nil) }
            }
            return nil
        })
        shapeFaces(atPart: { _, shape, part -> AskedFace? in shape.kind == SkillFile.kind ? part : nil }, click: { face, editor in
            guard let id = editor.selection, let file = editor.document[id]?.typed(as: SkillFile.self) else { return }
            PageSheet.asked(on: file, in: editor)?.presses.last { AnyHashable($0.id) == face.id }?.press(editor)
        })
    }
}

extension PageSheet {
    /// Where what's asked on a file's card is, and its choices, in world units.
    @MainActor static func asked(on file: ShapeRecord<SkillFile>, in editor: CanvasEditor) -> (rect: CGRect, presses: [CardPress])? {
        asked(on: file, in: editor.shapeContext)
    }

    @MainActor static func asked(on file: ShapeRecord<SkillFile>, in shapes: ShapeContext) -> (rect: CGRect, presses: [CardPress])? {
        guard let corner = shapes.frame(of: AnyShapeRecord(file))?.origin,
              let asked = PageSheet.of(file, reading: shapes.layoutInput(PageReading.key, of: file), looks: shapes.service(PageLooks.self)).asked else { return nil }
        let origin = asked.origin + corner
        return (CGRect(origin: origin, size: asked.piece.size), asked.piece.presses(at: origin))
    }
}
