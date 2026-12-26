import Adornments
import Canvas
import Foundation

/// The pill at a card's top right once the agent that said it would watch it is three visits late: "Nobody watching since 10:04". Pressing it
/// takes it away; it goes by itself when the card's pull requests have merged, or somebody watches again. Beside "What it changes" it's its symbol
/// alone, with the words for VoiceOver and the pointer: a card's right end has room for one pill's words.
enum WatchingPill {}

extension WatchingPill: Adornment {
    static var placement: AdornmentPlacement { .aboveTopRight }
    /// Farthest from the corner: it comes and goes, and the others keep their places.
    static var order: Order<Self> { .last }
}

extension WatchingPill: ClickableAdornment {
    static var partTitle: String { WatchingStyle.name }
    static func help(for click: AdornmentClick, in editor: CanvasEditor) -> String? {
        guard editor.drawnCards?.isDrawn(click.shape) == true, let board = editor.gitHub, let since = board.nobodyWatching(card: click.shape) else {
            return WatchingStyle.help
        }
        return WatchingStyle.words(since: Faces.moment(since, now: board.hub.now))
    }
    /// A turn later: the press the click ends is still under way, and the pill goes.
    static func click(_ click: AdornmentClick, in editor: CanvasEditor) {
        _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.gitHub?.hub.unwatch(card: click.shape) }
    }
}

@MainActor
enum WatchingStyle {
    static let symbol = "eye.slash"
    nonisolated static let name = "Nobody Watching"
    static let help = "Stop Watching"

    static func words(since: String) -> String { "Nobody watching since \(since)" }

    /// No symbol beside the words: with one they'd be wider than a row's right end may be, on a 12-hour clock.
    static func label(since: String, isBesideAnother: Bool) -> AdornmentLabel {
        let words = words(since: since), alone = AdornmentLabel(systemImage: symbol).spoken(words)
        return isBesideAnother ? alone : AdornmentLabel(words).compact(alone)
    }
}

extension PluginRegistrar {
    mutating func watchingPills() {
        forShapes(adopting: .gitHubCards) { cards in
            cards.adornment(WatchingPill.self) { record, context in
                guard let board = context.service(GitHubBoard.self), let since = board.nobodyWatching(card: record.id) else { return nil }
                return WatchingStyle.label(since: Faces.moment(since, now: board.hub.now),
                                           isBesideAnother: context.service(DrawnCards.self)?.isDrawn(record.id) == true)
            }
        }
    }
}
