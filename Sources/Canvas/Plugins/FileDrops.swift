import CoreGraphics
import Foundation

// Files dragged from the Finder onto the canvas. The core knows nothing of files: a plugin says what it would do with
// these ones at this place (`registrar.fileDrop`), the canvas shows its words while they hover, and letting go has it
// done as one undo step.

/// What a plugin would do with files dropped at a place on the board (`PluginRegistrar.fileDrop`).
@MainActor
public struct FileDrop {
    /// What the canvas says by the pointer while the files hover there.
    public var caption: String
    /// What the undo step is called.
    public var step: String
    /// The shape lit as the one that takes them (`editor.hintedShapeID`), with a part of it (`hintedPart`); nil for the
    /// board itself. A shape that can't change takes nothing.
    public var shape: ShapeID?
    public var part: PartID?
    /// Does it, as the files are let go: what it commits is the one step.
    public var perform: @MainActor (CanvasEditor) -> Void

    public init(_ caption: String, step: String, shape: ShapeID? = nil, part: PartID? = nil, perform: @escaping @MainActor (CanvasEditor) -> Void) {
        self.caption = caption
        self.step = step
        self.shape = shape
        self.part = part
        self.perform = perform
    }
}

extension PluginRegistrar {
    /// Files dragged over the board: `offer` says what it would do with `files` at `point` (world units), or nil for
    /// nothing. Asked at every move of the drag and again as they're let go, so it reads no file's contents and changes
    /// nothing; the first plugin's that answers is the one done, in plugin order. Not asked on a board that can't change.
    /// A kit switches it.
    public mutating func fileDrop(_ offer: @escaping @MainActor (CanvasEditor, _ files: [URL], _ point: CGPoint) -> FileDrop?) {
        contribute(offer, to: CorePoints.FileDrops.self)
    }
}

extension CorePoints {
    enum FileDrops: ExtensionPoint, KitSwitched {
        typealias Contribution = @MainActor (CanvasEditor, [URL], CGPoint) -> FileDrop?
        static var owner: PluginID { .core }
    }
}
