import CoreGraphics

/// Where a stack's card puts what it says: its title and its turn, then its pull requests, as many as there's room for, the next to merge always
/// among them, then how many it doesn't show and the branch they go into. Its drawing, zoomed out too, its rows as items and its words to
/// VoiceOver all go by it.
@MainActor
struct StackForm {
    /// The pull requests shown, of the face's: a run of them, the last to merge first.
    let shown: Range<Int>
    /// How many aren't: those merged first, then those farthest from merging.
    let hidden: Int
    let size: CGSize
    /// Whether its foot shows: an agent's line takes its place, unless there are pull requests it doesn't show to say.
    let hasFoot: Bool
    private let hasLine: Bool

    /// `rows`: how many pull requests; `next`: which of them is the next to merge.
    init(rows: Int, next: Int?, hasLine: Bool, size: CGSize) {
        func room(_ foot: CGFloat) -> Int { max(1, Int(((size.height - Self.top - foot) / CardStyle.pullHeight + 0.001).rounded(.down))) }
        var fit = room(CardStyle.footHeight)
        if rows > fit, hasLine { fit = room(CardStyle.rowHeight + CardStyle.bandHeight) }
        fit = min(fit, rows)
        let start = min(max(0, (next ?? 0) - fit + 1), rows - fit)
        shown = start..<(start + fit)
        hidden = rows - fit
        hasFoot = !hasLine || hidden > 0
        self.hasLine = hasLine
        self.size = size
    }

    init(_ face: CardFace, size: CGSize) {
        self.init(rows: face.rows.count, next: face.rows.firstIndex { $0.place == .next }, hasLine: face.says != nil, size: size)
    }

    /// One nothing is known of: as many as it has room for, up to those it's made with room for.
    static func waiting(_ face: CardFace, size: CGSize) -> StackForm {
        let room = StackForm(rows: .max, next: nil, hasLine: face.says != nil, size: size).shown.count
        return StackForm(rows: min(room, defaultRows), next: nil, hasLine: face.says != nil, size: size)
    }

    // MARK: Places, from the card's top left corner

    /// The first pull request's top.
    static let top = CardForm.stack.firstRow + CardStyle.rowHeight + CardStyle.pullsGap

    /// Pull request `index` of the face's, one that's shown.
    func pull(_ index: Int) -> CGRect {
        CGRect(x: 0, y: Self.top + CGFloat(index - shown.lowerBound) * CardStyle.pullHeight, width: size.width, height: CardStyle.pullHeight)
    }

    var foot: CGRect {
        let y = size.height - (hasLine ? CardStyle.bandHeight + CardStyle.rowHeight : CardStyle.footHeight)
        return CGRect(x: 0, y: y, width: size.width, height: CardStyle.rowHeight)
    }

    // MARK: Sizes

    /// The rows a card has room for while nobody knows how many there are, and the most one is made with room for.
    static let defaultRows = 3
    static let mostRows = 6

    /// What one is made as, for the pull requests it has, or while that isn't known.
    static func size(rows: Int?) -> CGSize {
        let rows = min(max(rows ?? defaultRows, 1), mostRows)
        return CGSize(width: CardStyle.width, height: top + CGFloat(rows) * CardStyle.pullHeight + CardStyle.footHeight)
    }

    /// The least one is resized to: the next to merge, how many more there are, and an agent's line.
    static let leastSize = CGSize(width: 240, height: top + CardStyle.pullHeight + CardStyle.rowHeight + CardStyle.bandHeight)
}
