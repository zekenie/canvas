import CoreGraphics

/// How a card is laid out: whether it has a title's row, and how many rows under it. What it says never changes its size, so its form is all
/// its size comes from.
@MainActor
struct CardForm: Hashable {
    let hasTitle: Bool
    let rows: Int

    /// A pull request: its title, whose turn, its checks, and who and which.
    static let pull = CardForm(hasTitle: true, rows: 3)
    /// A repository: what its main branch says, its last release, and what's open.
    static let repository = CardForm(hasTitle: false, rows: 3)

    /// Anything else with a page: what it's called, how it stands, and who and which.
    static let item = CardForm(hasTitle: true, rows: 2)

    /// A search: what it found, a row each, as many as its card's height has room for (`SearchForm`).
    static let search = CardForm(hasTitle: false, rows: 6)

    /// A stack: its heading and its turn. Its rows are under them, as many as its card's height has room for (`StackForm`).
    static let stack = CardForm(hasTitle: true, rows: 1)

    var size: CGSize { CGSize(width: CardStyle.width, height: firstRow + CGFloat(rows) * CardStyle.rowHeight + CardStyle.bottomInset) }

    /// From the card's top to its first row's.
    var firstRow: CGFloat { CardStyle.topInset + (hasTitle ? CardStyle.titleHeight + CardStyle.ruleHeight : 0) }

    /// The title's row and row `index`'s, from the card's top left corner, on a card `width` wide.
    func titleRow(_ width: CGFloat) -> CGRect { CGRect(x: 0, y: CardStyle.topInset, width: width, height: CardStyle.titleHeight) }

    func row(_ index: Int, _ width: CGFloat) -> CGRect {
        CGRect(x: 0, y: firstRow + CGFloat(index) * CardStyle.rowHeight, width: width, height: CardStyle.rowHeight)
    }
}
