import Adornments
import AppKit
import Canvas
import Palette
import Titles

/// The pill a card's name is in: every shape's, and quieter over a dim card, so what's bright is bright as a whole.
@MainActor
enum CardPill {
    /// White words still read at 4.5:1 on it in the light; softer words on it in the dark.
    static let dim = AdornmentTint(NSColor(name: nil) { NSColor(white: $0.isDark ? 0.2 : 0.45, alpha: 1) },
                                   ink: NSColor(name: nil) { NSColor(white: $0.isDark ? 0.68 : 1, alpha: 1) }, style: .solid)
}

extension PluginRegistrar {
    /// The look of the pills of `kind`, one of the kit's: dim while its card is.
    mutating func cardPills(of kind: ShapeKind, saying faces: CardFaces) {
        forShapes(adopting: ShapeCapability("of kind \(kind)") { $0.kind == kind }) { cards in
            cards.titlePillLook { record, _, context in
                faces.face(of: record, context.service(GitHubBoard.self)).tone == .dim ? TitlePillLook(tint: CardPill.dim) : nil
            }
        }
    }
}
