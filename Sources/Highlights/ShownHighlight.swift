import Canvas
import CoreGraphics
import Geometry
import Neighbors

/// A highlight as it plays: when it was begun, when the view came to rest at it, and when it began to go.
@MainActor
final class ShownHighlight {
    let highlight: Highlight
    let look: any HighlightLook
    let began: Duration
    /// When the view set off for it, and where it was then: as it was begun, or as the person went to it by its label. Nil for a board just shown.
    private(set) var starts: Duration
    private(set) var from: Camera?
    /// When the view comes to rest; `starts` where it stays.
    var arrives: Duration
    /// When it began to go; nil while it stays.
    var leaves: Duration?
    /// The view on its way to it; nil once it is there, or once the person took the view elsewhere.
    var travel: ViewTravel?
    /// Whether the view was brought to it, or it was in view: until then it plays when the person goes to it, or comes upon it.
    var wasSeen: Bool
    /// Where the person last went to by a label, by its place in the round of them (`rank(of:)`).
    var gone = -1
    /// Whether what it leads to has been lit.
    var isLit = false
    /// What it leads to that the board shown doesn't show, as it is lit there; and every board that has held some, in the order they came.
    var elsewhere: [ToldReach.Elsewhere] = []
    private var boards: [BoardID] = []
    /// The words beside it; nil for none.
    let words: WordsPill?
    /// Where they stand, chosen once for a zoom and a view.
    var wordsSpot: WordsSpot?

    init(_ highlight: Highlight, began: Duration, from camera: Camera?) {
        self.highlight = highlight
        look = highlight.style.look()
        words = highlight.words.map { WordsPill($0) }
        self.began = began
        starts = began
        arrives = began
        from = camera
        wasSeen = true
    }

    /// The view sets off for it now, and it plays as that arrives.
    func start(at now: Duration, from camera: Camera?) {
        (starts, arrives, from) = (now, now, camera)
    }

    func leads(_ elsewhere: [ToldReach.Elsewhere]) {
        self.elsewhere = elsewhere
        for board in elsewhere.lazy.map(\.board) where !boards.contains(board) { boards.append(board) }
    }

    /// Where a goal comes in the round of them, the same from every board: what is pointed at, in its order, then the boards.
    func rank(of goal: HighlightState.Label.Goal) -> Int {
        switch goal {
        case .target(let index): index
        case .board(let board): highlight.targets.count + (boards.firstIndex(of: board) ?? boards.count)
        }
    }

    func clock(at now: Duration, isReduced: Bool) -> HighlightClock {
        HighlightClock(since: (now - arrives).milliseconds, left: leaves.map { (now - $0).milliseconds } ?? -1, travel: (arrives - starts).milliseconds,
                       age: (now - began).milliseconds, isReduced: isReduced)
    }

    /// Whether nothing of it is drawn any more.
    func isGone(at now: Duration) -> Bool { travel == nil && leaves.map { (now - $0).milliseconds >= look.leaves } ?? false }
}

extension Duration {
    var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
