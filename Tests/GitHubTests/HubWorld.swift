@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import GitHub
import TestKit
import os

// What the hub's and the boards' tests run in: a scripted GitHub, a time of day and the editors' timers moved together by hand, and boards
// whose kinds are the kit's, drawn as nothing.

/// The time of day, moved by hand.
final class TestClock: Sendable {
    private let time = OSAllocatedUnfairLock(initialState: acmeNow)
    var now: Date { time.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }
}

private struct PullRequestDefinition {}
extension PullRequestDefinition: ShapeDefinition {
    func render(_: ShapeRecord<PullRequestCard>, in _: RenderContext) {}
}
private struct StackDefinition {}
extension StackDefinition: ShapeDefinition {
    func render(_: ShapeRecord<StackCard>, in _: RenderContext) {}
}
private struct RepositoryDefinition {}
extension RepositoryDefinition: ShapeDefinition {
    func render(_: ShapeRecord<RepositoryCard>, in _: RenderContext) {}
}
private struct SearchDefinition {}
extension SearchDefinition: ShapeDefinition {
    func render(_: ShapeRecord<SearchCard>, in _: RenderContext) {}
}

private struct ItemDefinition {}
extension ItemDefinition: ShapeDefinition {
    func render(_: ShapeRecord<ItemCard>, in _: RenderContext) {}
}

/// The kinds and the boards' reading of `hub`, as the kit's plugins register them.
struct CardsPlugin: CanvasPlugin {
    let hub: GitHubHub
    var id: PluginID { "test-github-cards" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PullRequestDefinition())
        registrar.shape(StackDefinition())
        registrar.shape(RepositoryDefinition())
        registrar.shape(SearchDefinition())
        registrar.shape(ItemDefinition())
        GitHubBoard.register(hub, into: &registrar)
    }
}

/// A folder of this test's own, gone when it ends.
@MainActor
func temporaryFolder() -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "github-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    afterThisTest { try? FileManager.default.removeItem(at: folder) }
    return folder
}

func frame(_ index: Int = 0) -> CGRect { CGRect(x: CGFloat(index % 20) * 300, y: CGFloat(index / 20) * 200, width: 240, height: 130) }

func pullCard(_ text: String, headline: String = "", at index: Int = 0) -> PullRequestCard {
    PullRequestCard(frame: frame(index), pull: name(text), headline: headline)
}

func stackCard(_ text: String, at index: Int = 0) -> StackCard { StackCard(frame: frame(index), of: StackName(name(text))) }

func searchCard(_ text: String, at index: Int = 0) -> SearchCard { SearchCard(frame: frame(index), query: SearchText(text)) }

func itemCard(_ text: String, headline: String = "", at index: Int = 0) -> ItemCard {
    ItemCard(frame: frame(index), link: ItemName(text), headline: headline)
}

func repositoryCard(_ text: String, at index: Int = 0) -> RepositoryCard { RepositoryCard(frame: frame(index), repo: repo(text)) }

@MainActor
final class World {
    let github = ScriptedGitHub(login: "zed")
    let clock = TestClock()
    let folder: URL?
    let hub: GitHubHub
    let registry: Registry
    private(set) var boards: [EditorHarness] = []

    /// `folder`: where the hub keeps what it keeps; a test's own, or nil for memory only.
    init(folder: URL? = nil, plugins: [any CanvasPlugin] = []) throws {
        self.folder = folder
        let clock = clock
        hub = GitHubHub(client: github, folder: folder, clock: { clock.now })
        registry = try Registry(plugins: [FixturesPlugin(), PocketsPlugin(), CardsPlugin(hub: hub)] + plugins)
    }

    /// A board of `file`, in a window that's seen unless it says.
    @discardableResult
    func open(_ file: CanvasFile = CanvasFile(), seen: Bool = true) -> EditorHarness {
        let registry = registry
        let board = EditorHarness { CanvasEditor(registry: registry, file: file, scheduler: $0) }
        if seen { board.editor.viewportDidResize(to: CGSize(width: 800, height: 600)) }
        boards.append(board)
        settle()
        return board
    }

    /// A board with these cards put on it.
    @discardableResult
    func open(_ cards: [any ShapeProps], seen: Bool = true) -> EditorHarness {
        let board = open(CanvasFile(), seen: seen)
        for card in cards { put(card, on: board) }
        return board
    }

    @discardableResult
    func put(_ card: any ShapeProps, on board: EditorHarness) -> ShapeID {
        let id = switch card {
        case let card as PullRequestCard: board.add(card)
        case let card as StackCard: board.add(card)
        case let card as RepositoryCard: board.add(card)
        case let card as SearchCard: board.add(card)
        case let card as ItemCard: board.add(card)
        default: preconditionFailure("not a card of the kit's")
        }
        settle()
        return id
    }

    /// Closes a board, as its window does.
    func close(_ board: EditorHarness) { boards.removeAll { $0 === board } }

    /// Lets what's being asked land, unless GitHub is holding its answers back.
    func settle(file: StaticString = #fileID, line: UInt = #line) {
        if hub.isAsking, !github.holds { spinRunLoop(until: { !hub.isAsking }, file: file, line: line) }
    }

    /// Time passes: the time of day and every board's timers, half a second at a time.
    func pass(_ seconds: TimeInterval) {
        var left = seconds
        while left > 0.001 {
            let step = min(0.5, left)
            clock.advance(step)
            for board in boards { board.scheduler.advance(by: .seconds(step)) }
            settle()
            left -= step
        }
    }

    /// The names' ids, as `put` gave them.
    func ids(_ names: String...) -> [String] { names.map { github.pulls[name($0)]!.id } }

    var pulses: [[String]] { github.calls.compactMap { if case .pulses(let ids) = $0 { ids } else { nil } } }
    var wholes: [[String]] { github.calls.compactMap { if case .pulls(let ids) = $0 { ids } else { nil } } }
    var searches: [String] { github.calls.compactMap { if case .search(let text) = $0 { text.text } else { nil } } }
    var viewerCalls: Int { github.calls.filter { $0 == .viewer }.count }
}
