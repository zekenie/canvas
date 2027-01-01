import Canvas
import Colors
import CoreGraphics
import Titles

/// On the main actor as a whole, so its drawing helpers share the protocol's isolation.
@MainActor
struct InboxDefinition {}

/// A well with a lip along its foot, open on top. Pressed anywhere, unlike a frame: its room is no more than what is round its things.
extension InboxDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Inbox>, in context: RenderContext) {
        InboxStyle.draw(shape.frame, zoom: context.zoom, color: context.colors(of: shape)?.solid, isTaking: context.isTaking, in: context.cg)
    }

    func indicatorPath(of shape: ShapeRecord<Inbox>, in context: ShapeContext) -> CGPath { InboxLip.well(shape.frame) }
}

/// It keeps what's in it in a column, over its lip, and takes in only what's put in it.
extension InboxDefinition: ShapeContaining {
    var takesInWhatItLandsOn: Bool { false }
    var contentInsets: ContentInsets { ContentInsets(bottom: InboxLip.height) }
    var contentLine: ContentLine? { Inbox.column }
}

/// Its name is typed in its tab as it's put down.
extension InboxDefinition: NamedAsPlaced {
    var kindName: String { "Inbox" }
}

/// Zoomed out: the well, and the lip with no notch.
extension InboxDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<Inbox>, in context: RenderContext) {
        InboxStyle.drawSkeleton(shape.frame, color: context.colors(of: shape)?.solid, isTaking: context.isTaking, in: context.cg)
    }
}
