import Canvas
import CanvasRPC
import CoreGraphics
import DrawScript

// Values that say where a shape goes (a time, on a board with a day's hours). A new shape whose statement gives one and no placement is
// put there, as where a program's run says (`ShapeItem.exact`), so a script may draw several that way: without one, the shapes it may
// leave unplaced are one. The rest of the script's are placed clear of them.

/// A property whose values say where shapes go. Only the sugar makes one (`registrar.drawPlaces`).
@MainActor
public struct DrawPlacing {
    let property: PropertyKey
    let places: @MainActor ([AnyShapeRecord], BoardID, CanvasEditor) -> [CGPoint?]
}

/// What says where shapes go by a value of theirs: at most one plugin for each property.
public enum DrawPlaces {}

extension DrawPlaces: KeyedExtensionPoint {
    public typealias Contribution = DrawPlacing
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of placing: DrawPlacing, for _: ShapeTarget) -> [AnyHashable] { [DrawPointKey(name: summary(placing))] }
    public static func summary(of placing: DrawPlacing, for _: ShapeTarget) -> String { summary(placing) }
    private static func summary(_ placing: DrawPlacing) -> String { "draw places by \(placing.property.rawValue)" }
}

extension PluginRegistrar {
    /// Says where new shapes go by what their statements give for `property`, on a board where that says it. `places` gets those a run draws
    /// with one and no placement of their own, in script order and as they will be, the board, and the editor, whose file is as it is before
    /// the run; it answers each one's top-left, nil for one the value doesn't place, which is then placed as any shape is. At most one plugin
    /// places by a property.
    public mutating func drawPlaces(by property: PropertyKey, places: @escaping @MainActor ([AnyShapeRecord], BoardID, CanvasEditor) -> [CGPoint?]) {
        contribute(DrawPlacing(property: property, places: places), to: DrawPlaces.self)
    }
}

extension Drawing {
    /// Puts the new shapes that say nothing of where they go but by a value of theirs at the places that gives them.
    mutating func placeByValues() {
        for placing in registry.contributions(to: DrawPlaces.self).map(\.value) {
            let key = placing.property.rawValue
            let those = items.indices.filter { index in
                let item = items[index]
                return item.existing == nil && item.exact == nil && item.holder == nil && !item.implied && item.shape.clauses.isEmpty
                    && item.written[key].map { $0 != .null } ?? false
            }
            guard !those.isEmpty else { continue }
            let places = placing.places(those.map { items[$0].record }, target.board, namesBeyond ?? editor)
            for (index, place) in zip(those, places) { (items[index].exact, items[index].isPutByValue) = (place, place != nil) }
        }
    }
}
