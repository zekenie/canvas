import CoreGraphics

/// Where a search's card puts what it found: a row each, as many as there's room for, and a foot in the last row's place while there are more
/// than that, or while what's shown is old. Its drawing, zoomed out too, and its rows as items go by it.
@MainActor
struct SearchForm {
    /// How many of those found are shown, from the first.
    let shown: Int
    /// How many aren't, those GitHub only counted among them.
    let hidden: Int
    let size: CGSize
    let hasFoot: Bool

    init(_ face: CardFace, size: CGSize) {
        let room = Self.room(size), count = max(face.count ?? 0, face.found.count)
        hasFoot = face.foot != nil || count > min(room, face.found.count)
        shown = min(face.found.count, hasFoot ? room - 1 : room)
        hidden = count - shown
        self.size = size
    }

    /// The rows a card this size has room for: two at least, as the least it's resized to has.
    static func room(_ size: CGSize) -> Int {
        max(2, Int(((size.height - CardStyle.topInset - CardStyle.bottomInset) / CardStyle.rowHeight + 0.001).rounded(.down)))
    }

    // MARK: Places, from the card's top left corner

    func row(_ index: Int) -> CGRect { CardForm.search.row(index, size.width) }

    /// At the bottom, whether or not the rows reach it.
    var foot: CGRect { row(Self.room(size) - 1) }

    /// The least one is resized to: a row and the foot.
    static let leastSize = CGSize(width: 240, height: CardStyle.topInset + 2 * CardStyle.rowHeight + CardStyle.bottomInset)
}
