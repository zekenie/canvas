import AppKit
import Palette

/// What the kit's cards share in how they look: their sizes, their fonts, the papers a card's tone picks, and the inks on them. World units,
/// the model's, as a note's are. A bright card is the same paper in both appearances; a dim one steps back into the canvas it's on.
@MainActor
enum CardStyle {
    /// A pull request's and a repository's card: as wide whatever it says.
    static let width: CGFloat = 360
    static let cornerRadius: CGFloat = 6
    /// Above the first row and below the last.
    static let topInset: CGFloat = 8
    static let bottomInset: CGFloat = 10
    /// The title's row, and the line under it with the room round it.
    static let titleHeight: CGFloat = 22
    static let ruleHeight: CGFloat = 9
    static let rowHeight: CGFloat = 24
    /// The least room between a title's or a row's words and the paper's edges.
    static let inset: CGFloat = 14
    /// Where a row's words start, after the gutter its mark is in, and where the mark's middle is.
    static let wordsInset: CGFloat = 35
    static let gutterMiddle: CGFloat = 19
    /// Between a row's words and what's at its end, at least.
    static let trailingGap: CGFloat = 10
    /// The least a row's words keep of it, however long what's at its end is.
    static let leastWords: CGFloat = 80
    /// An agent's line's band, at the card's foot, over the last row.
    static let bandHeight: CGFloat = 34

    // A stack's rows, on their rail.

    /// A pull request: its title and number, and under them its words and its checks.
    static let pullHeight: CGFloat = 46
    static let pullTitleHeight: CGFloat = 22
    static let pullWordsHeight: CGFloat = 18
    /// Between the turn's line and the first of them.
    static let pullsGap: CGFloat = 6
    /// The line at a stack's foot, with the room under it.
    static let footHeight: CGFloat = 36
    static let railWidth: CGFloat = 1.5
    static let nodeSize: CGFloat = 10
    static let nodeRing: CGFloat = 2
    /// From a pull request's top to its node's middle.
    static let nodeMiddle: CGFloat = 11
    /// How far over the first shown the rail starts where there are others above it.
    static let railRise: CGFloat = 4
    static let checkSize: CGFloat = 10
    static let checkGap: CGFloat = 5
    /// A pull request's bars, where nothing is known: its title's and its words'.
    static let pullBars: [CGFloat] = [170, 80]
    static let baseSymbol = "arrow.triangle.branch"
    static let baseSize: CGFloat = 12

    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .medium)
    static let wordsFont = NSFont.systemFont(ofSize: 15)
    /// A time, a count or a size at a row's end.
    static let trailingFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    /// What's at a title's end: "2 of 4 merged".
    static let noteFont = NSFont.systemFont(ofSize: 13)
    static let bandFont = NSFont.systemFont(ofSize: 14)
    /// A mark, and the widest one is drawn; and the bubble before a count of comments.
    static let markSize: CGFloat = 11.5
    static let widestMark: CGFloat = 14
    static let bubbleSize: CGFloat = 11
    static let bubble = "bubble.left"
    /// Between the bubble and its count, and between the count and what's after it.
    static let bubbleGap: CGFloat = 3
    /// Between who and which, in a last row.
    static let whoGap: CGFloat = 8

    /// The rule under a title, and the bars that stand for what isn't known yet, on any paper.
    static let rule = CGColor(gray: 0, alpha: 0.12)
    static let rail = CGColor(gray: 0, alpha: 0.22)
    /// The yellow an agent's line is on, and its ink.
    static let band = RGB(hex: 0xFFE48A)
    static let bandInk = RGB(hex: 0x1F1F1F)

    /// The bars of a card nothing is known of: as thick as these, and as long.
    static let titleBar = CGSize(width: 190, height: 10)
    static let rowBar: CGFloat = 9
    static let rowBars: [CGFloat] = [150, 120, 80]

    /// Between the panel's lines, view points.
    static let panelSpacing: CGFloat = 6

    // MARK: Papers and inks

    /// A card's paper and what's drawn on it, for its tone and the appearance.
    struct Inks {
        let paper: RGB
        /// Its words, and the softer ink of what's beside them and of its last row.
        let ink: RGB
        let quiet: RGB
        /// The marks', by what each says.
        let marks: [MarkInk: RGB]
        /// A stack's nodes: what a hollow one is filled with, its ring, and the ring of the next to merge.
        let node: RGB
        let nodeRing: RGB
        let next: RGB
        /// The line round a paper with no shadow; nil for one that has it.
        let edge: CGColor?
        /// Zoomed out, where a card has neither a shadow nor text: the ring round its paper, and its bars.
        let skeletonEdge: CGColor?
        let skeletonBar: CGColor

        func color(of mark: MarkInk) -> RGB { marks[mark] ?? quiet }
    }

    /// What a mark's color says: something's wrong, something waits for you, all's well, it's done, or nothing in particular.
    enum MarkInk: Hashable { case wrong, waits, well, merged, quiet }

    private static let hues: [MarkInk: RGB] = [.wrong: RGB(hex: 0xBC0014), .waits: RGB(hex: 0x8A5C00), .well: RGB(hex: 0x006E27), .merged: RGB(hex: 0x9229B2)]

    /// `paper` with its inks, each moved only as far as it takes to read on it: words at 4.5:1, a mark at 3:1.
    private static func inks(paper: RGB, ink: RGB, quiet: RGB, marks: [MarkInk: RGB], node: RGB = RGB(hex: 0xEBEBEB),
                             edge: CGColor? = nil, skeletonEdge: CGColor? = nil, bars: Double) -> Inks {
        Inks(paper: paper, ink: Swatch.reading(ink, against: [paper], atLeast: Swatch.textContrast),
             quiet: Swatch.reading(quiet, against: [paper], atLeast: Swatch.textContrast),
             marks: marks.mapValues { Swatch.reading($0, against: [paper], atLeast: Swatch.lineContrast) },
             node: node, nodeRing: Swatch.reading(RGB(hex: 0x9B9B9B), against: [node], atLeast: Swatch.lineContrast),
             next: Swatch.reading(RGB(hex: 0x0A84FF), against: [node], atLeast: Swatch.lineContrast),
             edge: edge, skeletonEdge: skeletonEdge, skeletonBar: CGColor(gray: 0, alpha: bars))
    }

    private static let brightInLight = inks(paper: RGB(hex: 0xEBEBEB), ink: RGB(hex: 0x111113), quiet: RGB(hex: 0x69696D), marks: hues,
                                            skeletonEdge: CGColor(gray: 0, alpha: 0.3), bars: 0.42)
    private static let brightInDark = inks(paper: RGB(hex: 0xEBEBEB), ink: RGB(hex: 0x111113), quiet: RGB(hex: 0x69696D), marks: hues, bars: 0.3)
    private static let dimInLight = inks(paper: RGB(hex: 0xF8F8F8), ink: RGB(hex: 0x66666A), quiet: RGB(hex: 0x6E6E73),
                                         marks: [.wrong: RGB(hex: 0xA8474F), .waits: RGB(hex: 0x86703F), .well: RGB(hex: 0x4B7D58), .merged: RGB(hex: 0x8E5AA3)],
                                         node: RGB(hex: 0xF8F8F8),
                                         edge: CGColor(gray: 0, alpha: 0.13), skeletonEdge: CGColor(gray: 0, alpha: 0.13), bars: 0.16)
    private static let dimInDark = inks(paper: RGB(hex: 0x8F8F8F), ink: RGB(hex: 0x111113), quiet: RGB(hex: 0x333333),
                                        marks: [.wrong: RGB(hex: 0x7A0E12), .waits: RGB(hex: 0x4A3200), .well: RGB(hex: 0x003D15), .merged: RGB(hex: 0x4B0F60)],
                                        bars: 0.24)

    static func inks(_ tone: CardFace.Tone, dark: Bool) -> Inks {
        switch tone {
        case .bright: dark ? brightInDark : brightInLight
        case .dim: dark ? dimInDark : dimInLight
        }
    }

    // MARK: Zoomed out

    /// The colors a row is barred in, for what its mark says: louder than the marks', since a bar is all there is of it.
    static let skeletonHues: [MarkInk: CGColor] = [.wrong: RGB(hex: 0xD92D2D).cgColor, .waits: RGB(hex: 0xB07A00).cgColor,
                                                   .well: RGB(hex: 0x23833A).cgColor, .merged: RGB(hex: 0xA23BC2).cgColor]
    /// The next to merge, on a stack's rail.
    static let skeletonNext = RGB(hex: 0x0A84FF).cgColor
    /// A node, and the least it is on screen, view points.
    static let skeletonNode: CGFloat = 14
    static let skeletonLeastNode: CGFloat = 4
    static let skeletonEdgeWidth: CGFloat = 1
    static let skeletonBarHeight: CGFloat = 8
    /// The bar of the row that matters most.
    static let skeletonLoudBar: CGFloat = 13
    static let skeletonColumn: CGFloat = 0.52 * 15
    static let skeletonMostColumns = 42
    /// The least a row is on screen, view points, for its bar to be drawn. The loud one is, however small.
    static let skeletonLeastRow: CGFloat = 3
}

extension CardFace.Mark {
    /// The SF Symbol it's drawn as.
    var symbol: String {
        switch self {
        case .yourTurn: "eye"
        case .changes, .comment, .pushed: "arrow.uturn.backward"
        case .failed: "xmark.circle.fill"
        case .conflicts: "exclamationmark.triangle.fill"
        case .behind: "arrow.down.circle.fill"
        case .ready: "checkmark.circle.fill"
        case .passed, .approved: "checkmark"
        case .running: "circle.lefthalf.filled"
        case .draft: "pencil"
        case .merging: "clock"
        case .merged: "arrow.triangle.merge"
        case .closed: "xmark"
        case .branch: "arrow.triangle.branch"
        case .release: "tag"
        case .pulls: "arrow.triangle.pull"
        case .issue: "smallcircle.filled.circle"
        case .done: "checkmark.circle"
        case .notPlanned: "slash.circle"
        case .offline: "wifi.slash"
        case .notInstalled: "terminal"
        case .signedOut: "person.crop.circle"
        case .noAccess: "lock"
        case .limited: "hourglass"
        }
    }

    /// What its color says.
    var ink: CardStyle.MarkInk {
        switch self {
        case .failed, .conflicts: .wrong
        case .changes, .comment, .pushed, .behind: .waits
        case .ready: .well
        case .merged, .done: .merged
        case .yourTurn, .passed, .running, .draft, .merging, .closed, .approved, .branch, .release, .pulls, .issue, .notPlanned,
             .offline, .notInstalled, .signedOut, .noAccess, .limited: .quiet
        }
    }
}

extension CardFace {
    /// The line that matters most, by its mark: what's wrong, then what waits for you, then what's ready, then what's merged. Nil when none
    /// says any of those.
    var loudest: (line: Int, ink: CardStyle.MarkInk)? {
        let marks = lines.map { $0.mark?.ink }
        for ink in [CardStyle.MarkInk.wrong, .waits, .well, .merged] {
            if let line = marks.firstIndex(of: ink) { return (line, ink) }
        }
        return nil
    }
}
