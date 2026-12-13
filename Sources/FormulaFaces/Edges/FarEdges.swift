import AppKit
import Canvas
import Formulas
import Geometry
import Selection

/// Which edge of the window what was read is past.
public enum FarSide: Hashable, CaseIterable, Sendable {
    case left, right, above, below

    /// What the count says: how many, and which way.
    public func words(_ count: Int) -> String {
        switch self {
        case .left: "‹ \(count) more"
        case .right: "\(count) more ›"
        case .above: "↑ \(count) more"
        case .below: "↓ \(count) more"
        }
    }
}

/// A shape that was read, as it is on the board shown: itself, or the card that holds it there. What the counts count and what
/// bringing them into view fits, kept while the board is laid out as it was.
struct ReadCards {
    let landed: Int
    let layout: Int
    let cards: [(id: ShapeID, middle: CGPoint)]
}

/// A count at the window's edge, a button: where it stands in view points.
struct FarButton {
    let side: FarSide
    let words: String
    let rect: CGRect
}

@MainActor
extension FormulaLooking {
    /// The shapes lit at `FacesStyle.countsFrom` or more, and not left out, on the board shown, the one the answer is on among them: a
    /// shape on another board is the card that holds it on this one.
    private var cards: [(id: ShapeID, middle: CGPoint)] {
        guard let landed else { return [] }
        if let readCards, readCards.landed == landedCount, readCards.layout == editor.layoutRevision { return readCards.cards }
        let file = editor.file, board = editor.board, document = editor.document, shapes = editor.shapeContext
        var seen: Set<ShapeID> = [], cards: [(id: ShapeID, middle: CGPoint)] = []
        for (id, shape) in landed.reach.shapes where shape.strength >= FacesStyle.countsFrom && !shape.isLeftOut {
            guard let card = document[id] != nil ? id : file.shape(on: board, holding: id), seen.insert(card).inserted,
                  let bounds = shapes.bounds(of: [card]) else { continue }
            cards.append((card, CGPoint(x: bounds.midX, y: bounds.midY)))
        }
        readCards = ReadCards(landed: landedCount, layout: editor.layoutRevision, cards: cards)
        return cards
    }

    /// How many of them have their middle out of the part of the canvas the panels leave, by the edge it is past: left or right first,
    /// then above or below.
    func makeCounts() -> [FarSide: Int] {
        let viewport = editor.unobscuredViewport
        guard !viewport.isEmpty else { return [:] }
        let inner = editor.camera.toWorld(viewport.insetBy(dx: FacesStyle.countOutset, dy: FacesStyle.countOutset))
        var counts: [FarSide: Int] = [:]
        for card in cards {
            let at = card.middle
            let side: FarSide? = at.x > inner.maxX ? .right : at.x < inner.minX ? .left : at.y < inner.minY ? .above : at.y > inner.maxY ? .below : nil
            if let side { counts[side, default: 0] += 1 }
        }
        return counts
    }

    /// The counts' buttons: left and right at the window's bottom corners, above and below in the middle of its top and its bottom.
    var farButtons: [FarButton] {
        let viewport = editor.unobscuredViewport
        guard !viewport.isEmpty else { return [] }
        let counts = self.counts
        var buttons: [FarButton] = []
        for side in FarSide.allCases {
            guard let count = counts[side], count > 0 else { continue }
            let words = side.words(count)
            let width = FarEdgeText.width(of: words)
            let inset = FacesStyle.countInset, height = FacesStyle.countHeight
            let origin: CGPoint = switch side {
            case .left: CGPoint(x: viewport.minX + inset, y: viewport.maxY - inset - height)
            case .right: CGPoint(x: viewport.maxX - inset - width, y: viewport.maxY - inset - height)
            case .above: CGPoint(x: viewport.midX - width / 2, y: viewport.minY + inset)
            case .below: CGPoint(x: viewport.midX - width / 2, y: viewport.maxY - inset - height)
            }
            buttons.append(FarButton(side: side, words: words, rect: CGRect(origin: origin, size: CGSize(width: width, height: height))))
        }
        return buttons
    }

    /// What bringing what was read into view fits: all of it, with what it was read for.
    var wholeView: [ShapeID] { cards.map(\.id) }

    /// Whether something that was read is out of view.
    var canBringIntoView: Bool { !counts.isEmpty }
}

@MainActor
enum FarEdgeText {
    static let font = NSFont.systemFont(ofSize: FacesStyle.countFont, weight: .medium)

    static func width(of words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: font]).width) + 2 * FacesStyle.countPadding
    }
}

/// The counts, in view points over the canvas.
struct FarEdgesOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let looking = context.editor.formulaFaces, looking.landed != nil else { return }
        let cg = context.cg, words: [NSAttributedString.Key: Any] = [.font: FarEdgeText.font, .foregroundColor: NSColor.white]
        for button in looking.farButtons {
            cg.saveGState()
            cg.setAlpha(looking.pillOpening)
            // Core Graphics takes a shadow's offset with y up, in a flipped view too.
            cg.setShadow(offset: CGSize(width: 0, height: -FacesStyle.countShadowDrop), blur: FacesStyle.countShadowBlur, color: CGColor(gray: 0, alpha: FacesStyle.countShadow))
            cg.addPath(CGPath(roundedRect: button.rect, cornerWidth: button.rect.height / 2, cornerHeight: button.rect.height / 2, transform: nil))
            cg.setFillColor(FormulaMarkLook.color.cgColor)
            cg.fillPath()
            cg.restoreGState()
            cg.saveGState()
            cg.setAlpha(looking.pillOpening)
            let text = button.words as NSString
            text.draw(at: CGPoint(x: button.rect.minX + FacesStyle.countPadding, y: button.rect.midY - text.size(withAttributes: words).height / 2), withAttributes: words)
            cg.restoreGState()
        }
    }
}
