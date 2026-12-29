import AppKit
import Canvas
import Palette
import TableOfContents

/// The kit's cards as one line of what another shape draws (`contentsLine`: a subboard's card in a day's slot): the first mark of what each says, what it's
/// called and what it's known by. `GitHubBoard` says when GitHub's answers change them.
extension CardFace {
    /// `title` named first and `known` at the end; a card with no title is its whole name. `symbol` is the kind's, for a line with no mark.
    @MainActor func line(_ title: String?, known: String?, whole name: String?, placeholder: String, symbol: String) -> ContentsLine {
        let marked = lines.first { $0.mark?.isOfTheCard == true }, mark = marked?.mark
        let said = [spokenState, marked?.spoken].compactMap { $0 }
        return ContentsLine(title ?? name ?? "", placeholder: placeholder, symbol: mark?.symbol ?? symbol, color: mark?.ink.lineColor,
                            trailing: title == nil ? nil : known, spoken: said.isEmpty ? nil : said.joined(separator: ", "))
    }
}

extension CardFace.Mark {
    /// Whether it says how the card's own thing stands: not why GitHub can't be asked, which is no news of one line, nor a repository's release or how
    /// many pull requests it has.
    var isOfTheCard: Bool {
        switch self {
        case .offline, .notInstalled, .signedOut, .noAccess, .limited, .release, .pulls, .branch: false
        case .yourTurn, .changes, .comment, .pushed, .failed, .conflicts, .behind, .ready, .passed, .running, .draft, .merging, .merged, .closed,
             .approved, .issue, .done, .notPlanned: true
        }
    }
}

extension CardStyle.MarkInk {
    /// Off the kit's papers: nil for what is quiet wherever it's drawn.
    @MainActor var lineColor: NSColor? { self == .quiet ? nil : CardStyle.lineColors[self] }
}

extension CardStyle {
    /// The marks' colors as a bright card has them in each appearance; whoever draws one on another ground makes it read there.
    static let lineColors: [MarkInk: NSColor] = Dictionary(uniqueKeysWithValues: [MarkInk.wrong, .waits, .well, .merged].map {
        ($0, NSColor(light: inks(.bright, dark: false).color(of: $0), dark: inks(.bright, dark: true).color(of: $0)))
    })
}
