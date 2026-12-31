import Canvas
import Geometry

/// A place a plugin has the person at that no board, selection and camera say: a shape opened to fill the window, at the part of it
/// they were at (`registrar.navigationPlace`). Back leaves one, and goes back to one.
public struct NavigationPlace {
    /// Which place it is: two with one id are the same place, wherever in it the person was.
    public let id: AnyHashable
    /// Whether it can still be gone to (its shape is there); one that can't is passed over.
    public let isThere: @MainActor (CanvasEditor) -> Bool
    /// Goes to it, its board shown already, with what was selected there.
    public let go: @MainActor (CanvasEditor) -> Void

    public init(id: AnyHashable, isThere: @escaping @MainActor (CanvasEditor) -> Bool, go: @escaping @MainActor (CanvasEditor) -> Void) {
        self.id = id
        self.isThere = isThere
        self.go = go
    }
}

/// What says where the person is besides the board, the selection and the camera, and leaves it (`registrar.navigationPlace`). At most
/// one: there is one window's worth of place.
public enum NavigationPlaces {}

extension NavigationPlaces: KeyedExtensionPoint {
    public typealias Contribution = NavigationPlacing
    public static var owner: PluginID { .selection }
    public static func uniqueKeys(of _: NavigationPlacing, for _: ShapeTarget) -> [AnyHashable] { ["place"] }
    public static func summary(of _: NavigationPlacing, for _: ShapeTarget) -> String { "place gone back to" }
}

/// What `NavigationPlaces` stores. Only the sugar makes one.
@MainActor
public struct NavigationPlacing {
    let current: @MainActor (CanvasEditor) -> NavigationPlace?
    let leave: @MainActor (CanvasEditor) -> Void
}

extension PluginRegistrar {
    /// Has Back and Forward (⌘[, ⌘]) go to and from places this plugin keeps: `current` says the one the person is at (nil: only on the
    /// board), read as they go from it, so it can note where in it they were, and `leave` puts them back on the board. Going there and
    /// leaving are steps back like any other when done in `editor.navigate(_:)`.
    public mutating func navigationPlace(current: @escaping @MainActor (CanvasEditor) -> NavigationPlace?,
                                         leave: @escaping @MainActor (CanvasEditor) -> Void) {
        contribute(NavigationPlacing(current: current, leave: leave), to: NavigationPlaces.self)
    }
}

/// The way back through the places the person has been, and forward again, one per editor (VS Code's
/// navigation history, over data-canvas's selection history, with a browser's Forward): each time they
/// go somewhere (follow a link to shapes, show another board, select what wasn't in the view they had),
/// the place they leave goes on the stack, its board, what was selected there and the camera they had,
/// and going back (`editor.goBack()`) takes the last one off and restores it, putting where it was on the
/// way forward (`editor.goForward()`), which goes back to it. A new place lets the way forward go.
struct SelectionHistory {
    struct Entry: Equatable {
        let board: BoardID
        let selection: [ShapeID]
        let camera: Camera
        /// The way around this place is the start of (`NavigationStart.serial`), which finds it here again;
        /// nil for every other place, so one left earlier that looks the same is never taken for it.
        var start: Int? = nil
        /// The plugin's place the person was at (`NavigationPlace`); nil for only on the board.
        var within: NavigationPlace? = nil
        /// What's done once Back is there again (`editor.navigate(returning:_:)`): what they were in the middle of, taken up.
        var returning: (@MainActor (CanvasEditor) -> Void)? = nil

        static func == (a: Entry, b: Entry) -> Bool {
            a.board == b.board && a.selection == b.selection && a.camera == b.camera && a.start == b.start && a.within?.id == b.within?.id
        }
    }

    /// data-canvas's MAX_HISTORY_SIZE, and VS Code's: past it, the oldest entry goes, each way.
    static let limit = 50

    private(set) var entries: [Entry] = []
    /// The steps gone back from, the latest last: where going forward goes.
    private(set) var ahead: [Entry] = []

    /// A new step: adds `entry` on top, unless the top one selects the same shapes (in any order) on the
    /// same board, and lets the way forward go.
    mutating func push(_ entry: Entry) {
        ahead.removeAll()
        Self.add(entry, to: &entries)
    }

    mutating func pop() -> Entry? { entries.popLast() }

    /// Going back from `current`: it is where going forward returns.
    mutating func wentBack(from current: Entry) { Self.add(current, to: &ahead) }

    mutating func popAhead() -> Entry? { ahead.popLast() }

    /// Going forward from `current`: it is a step back again, and the way forward stays.
    mutating func wentForward(from current: Entry) { Self.add(current, to: &entries) }

    /// A repeat of the top is the same shapes on the same board; for a way around's place (`start`), which
    /// is gone back to by its camera, at the same camera too, so a move after a move is a place of its own.
    private static func add(_ entry: Entry, to stack: inout [Entry]) {
        if let top = stack.last, top.board == entry.board, top.within?.id == entry.within?.id, Set(top.selection) == Set(entry.selection),
           entry.start == nil || top.camera == entry.camera {
            // The same place, left this time in the middle of something.
            if let returning = entry.returning { stack[stack.count - 1].returning = returning }
            return
        }
        stack.append(entry)
        if stack.count > limit { stack.removeFirst(stack.count - limit) }
    }
}
