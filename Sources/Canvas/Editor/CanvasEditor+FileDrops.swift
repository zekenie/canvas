import CoreGraphics
import Foundation
import Geometry

// The host's side of files dragged onto the canvas (`PluginRegistrar.fileDrop`): `CanvasView` says where the drag is, the
// editor lights what would take it and draws the words by the pointer, and letting go does it.

/// Files hovering over the canvas, and what would be done with them there.
struct HoveringFiles {
    let drop: FileDrop
    /// Where the pointer is, in view points.
    let location: CGPoint
}

extension CanvasEditor {
    /// Files are dragged over the canvas at `location` (view points). Whether anything would take them there.
    @discardableResult
    @_spi(Host) public func filesDragged(_ files: [URL], to location: CGPoint) -> Bool {
        hover(offer(for: files, at: location).map { HoveringFiles(drop: $0, location: location) })
        return hoveringFiles != nil
    }

    /// The files left the canvas, or the drag was given up.
    @_spi(Host) public func filesDragEnded() {
        hover(nil)
        fileDrag += 1
    }

    /// The files are let go at `location`: what would take them there does, as one undo step. Whether anything did.
    @discardableResult
    @_spi(Host) public func dropFiles(_ files: [URL], at location: CGPoint) -> Bool {
        hover(nil)
        defer { fileDrag += 1 }
        guard offer(for: files, at: location) != nil else { return false }
        dismissPopover()
        closeCard(.pressedElsewhere)
        endEditing()
        // Asked again: what was being edited may be gone (a new note left empty), or another height.
        guard let drop = offer(for: files, at: location) else { return false }
        undoHistory.group(drop.step) { drop.perform(self) }
        return true
    }

    private func offer(for files: [URL], at location: CGPoint) -> FileDrop? {
        guard !files.isEmpty, session == nil, !isBoardCovered, !isBoardReadOnly else { return nil }
        let point = camera.toWorld(location)
        for offer in contributions(to: CorePoints.FileDrops.self) {
            guard let drop = offer.value(self, files, point) else { continue }
            if let shape = drop.shape, document[shape] == nil || isReadOnly(shape) { return nil }
            return drop
        }
        return nil
    }

    /// Takes `hovering` as what's over the canvas, and lights its shape; what lit before goes dark.
    private func hover(_ hovering: HoveringFiles?) {
        let old = hoveringFiles
        guard hovering != nil || old != nil else { return }
        hoveringFiles = hovering
        if let shape = old?.drop.shape, hovering?.drop.shape != shape, hintedShapeID == shape { hintedShapeID = nil }
        if let shape = hovering?.drop.shape {
            hintedShapeID = shape
            hintedPart = hovering?.drop.part
        }
        setNeedsDisplay()
    }
}
