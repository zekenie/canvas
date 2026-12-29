import Canvas
import CoreGraphics

/// One arrow key on what's selected, as a plugin that moves some shapes its own way hears it.
public struct ArrowStep: Sendable {
    /// What the arrow would move by, in world units: one, ten with ⇧.
    public let delta: CGPoint
    /// The resize handle it moves, by the side of the box it's on along each axis (−1, 0 or 1); nil for a nudge.
    public let edge: CGPoint?
}

/// What an arrow key does to shapes that aren't moved or resized by points (a shape in a time slot moves by the quarter hour): each is asked
/// with the shapes about to be nudged or resized, moves those it takes, in the step under way, and answers which. The rest go on as ever.
public enum ArrowSteps {}

extension ArrowSteps: ExtensionPoint {
    public typealias Contribution = @MainActor (CanvasEditor, [ShapeID], ArrowStep) -> Set<ShapeID>
    public static var owner: PluginID { .selection }
    public static func summary(of _: Contribution, for _: ShapeTarget) -> String { "arrow keys" }
}

extension PluginRegistrar {
    /// Moves some shapes its own way under the arrow keys (`ArrowSteps`).
    public mutating func arrowSteps(_ steps: @escaping ArrowSteps.Contribution) { contribute(steps, to: ArrowSteps.self) }
}

extension CanvasEditor {
    /// The shapes of `ids` a plugin took the step for.
    func arrowStepped(_ step: ArrowStep, on ids: [ShapeID]) -> Set<ShapeID> {
        var taken: Set<ShapeID> = []
        for entry in registry.contributions(to: ArrowSteps.self) { taken.formUnion(entry.value(self, ids.filter { !taken.contains($0) }, step)) }
        return taken
    }
}
