import Adornments
import AppKit
import Automation
import Boards
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Clipboard
import Connections
import ContextMenus
import DetailPanel
import Draw
import Drawings
import GitHub
import Keyboard
import Mentions
import Queries
import Scheduling
import Selection
import SlashCommands
import TableOfContents
import TestKit
import Titles
import Topology

// What the groups', the removed ones' and Clear Finished's tests run in: a scripted GitHub and a time of day moved by hand, the kit as the app
// has it, and the tests' own group (a corral), arrow (a link) and note (a jot).

/// A note: text that may mention shapes.
struct Jot: BoxShapeProps {
    static let kind: ShapeKind = "jot"
    static let properties = Properties<Jot> {
        Property("frame", \.frame).required()
        Property("text", \.text)
    }
    var frame: CGRect
    var text: MentionText = ""
    init(frame: CGRect = .zero, text: MentionText = "") {
        self.frame = frame
        self.text = text
    }
    init() { self.init(frame: .zero) }
}

private struct JotDefinition {}
extension JotDefinition: ShapeDefinition {
    func render(_: ShapeRecord<Jot>, in _: RenderContext) {}
}

private enum LinkEdge {}
extension LinkEdge: EdgeType {
    static let id: EdgeTypeID = "test-link"
}

/// Jots, and a link's two ends joined in the file's graph, as an arrow's are.
private struct JotsPlugin: CanvasPlugin {
    var id: PluginID { "test-jots" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(JotDefinition())
        registrar.edgeType(LinkEdge.self)
        registrar.edges(Link.self) { record, _, sink in
            if let link = record.props as? Link, let from = link.from, let to = link.to { sink.emit(LinkEdge.id, from: from, to: to) }
        }
    }
}

@MainActor
final class GroupDesk {
    let github = ScriptedGitHub(login: "zed")
    let clock = TestClock()
    let hub: GitHubHub
    let pasteboard = NSPasteboard.withUniqueName()

    init() {
        let clock = clock
        hub = GitHubHub(client: github, folder: nil, clock: { clock.now })
    }

    isolated deinit { pasteboard.releaseGlobally() }

    func plugins() -> [any CanvasPlugin] {
        [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), QueriesPlugin(), FixturesPlugin(), DrawPlugin(), DrawingsPlugin(), AdornmentsPlugin(), DetailPanelPlugin(),
         AutomationPlugin(), ContextMenusPlugin(), ClipboardPlugin(pasteboard: pasteboard), SlashCommandsPlugin(), TableOfContentsPlugin(), TitlesPlugin(), TitleNamesPlugin(),
         MentionsPlugin(), PortsPlugin(), BoardsPlugin(), LinksPlugin(), JotsPlugin(), CorralsPlugin(), LaddersPlugin(), TilesPlugin(),
         SchedulingPlugin(), GitHubPullRequestsPlugin(), GitHubStacksPlugin(), GitHubRepositoriesPlugin(), GitHubSearchesPlugin(), GitHubItemsPlugin(),
         GitHubPlugin(hub: hub, open: { _ in }), GitHubValuesPlugin(), FreezingPlugin(log: RefusalLog())]
    }

    private(set) var boards: [EditorHarness] = []

    /// A board of `file`, 1600 × 1200 at 100%, its timers this desk's.
    @discardableResult
    func open(_ file: CanvasFile = CanvasFile()) throws -> EditorHarness {
        let board = try EditorHarness(plugins: plugins(), file: file)
        board.editor.viewportDidResize(to: CGSize(width: 1600, height: 1200))
        boards.append(board)
        settle()
        return board
    }

    func settle(file: StaticString = #fileID, line: UInt = #line) {
        if hub.isAsking, !github.holds { spinRunLoop(until: { !hub.isAsking }, file: file, line: line) }
    }

    /// Time passes: the time of day and every board's timers, half a second at a time.
    func pass(_ seconds: TimeInterval = 2) {
        var left = seconds
        while left > 0.001 {
            let step = min(0.5, left)
            clock.advance(step)
            for board in boards { board.scheduler.advance(by: .seconds(step)) }
            settle()
            left -= step
        }
    }

    // MARK: What GitHub has

    /// Puts `pulls` there.
    func there(_ pulls: PullFacts...) { github.put(pulls) }

    /// The plate: those there, by name, under each list.
    func plate(asked: [String] = [], mine: [String] = [], team: [String] = [], reviewed: [String] = []) {
        func entries(_ names: [String]) -> [Plate.Entry] {
            names.map { text in
                let pull = github.pulls[name(text)]
                return Plate.Entry(name: name(text), id: pull?.id ?? "PR_gone", title: pull?.title ?? "", updatedAt: pull?.createdAt ?? acmeNow)
            }
        }
        github.plate = Plate(mine: entries(mine), asked: entries(asked), team: entries(team), reviewed: entries(reviewed))
    }

    /// One asked of zed by name, `days` ago.
    func asked(_ name: String, days: Double = 1) -> PullFacts { pull(name) { $0.asked = [ask("zed", at: .ago(days: days))] } }
}

extension EditorHarness {
    /// A group asking `question` over `frame`, in a step of its own.
    @discardableResult
    func group(_ question: String?, _ frame: CGRect = CGRect(x: 100, y: 100, width: 400, height: 500)) -> ShapeID {
        let record = ShapeRecord(Corral(frame))
        editor.transact { transaction in
            transaction.insert(record)
            if let question { transaction.update(record.id) { $0[GroupAsks.self] = GroupQuestion(question) } }
        }
        editor.undoHistory.seal()
        return record.id
    }

    /// Puts `props` on the board, in `group` if one's given, in a step of its own.
    @discardableResult
    func put<P: ShapeProps>(_ props: P, in group: ShapeID? = nil) -> ShapeID {
        let record = ShapeRecord(props)
        editor.transact { transaction in
            transaction.insert(record)
            if let group { transaction.setContainer(record.id, to: group) }
        }
        editor.undoHistory.seal()
        return record.id
    }

    /// A card of `text` at `corner`.
    @discardableResult
    func pullCard(_ text: String, at corner: CGPoint, in group: ShapeID? = nil) -> ShapeID {
        put(PullRequestCard(frame: CGRect(origin: corner, size: CGSize(width: 360, height: 121)), pull: PullName(text)), in: group)
    }

    var groups: GitHubGroups { editor.gitHubGroups! }
    func missing(_ group: ShapeID) -> [String]? { groups.missing(from: group)?.map(\.text) }
    func members(of group: ShapeID) -> [ShapeRecord<PullRequestCard>] {
        editor.document.shapes.filter { editor.holder(of: $0.id) == group }.compactMap { $0.typed(as: PullRequestCard.self) }
    }
    func exists(_ id: ShapeID) -> Bool { editor.file.record(id) != nil }
    func frame(of id: ShapeID) -> CGRect { editor.file.record(id)?.box ?? .null }
    var removedNames: [String] { groups.removed.map(\.name) }

    func delete(_ ids: ShapeID..., name: String = "Delete") {
        editor.transact(name) { $0.delete(Set(ids)) }
        editor.undoHistory.seal()
    }

    /// Draws `script` as the drawing `name`, as an agent does.
    func drawing(_ script: String, as name: String = "pr") {
        do { _ = try draw(script: script, dryRun: false, reveal: false, program: "canvas", drawing: name, in: editor) } catch { expect(false, "\(error)") }
        editor.undoHistory.seal()
    }
}

/// The label of the chip on `group`'s edge, where it shows one.
@MainActor
func chip(on group: ShapeID, _ board: EditorHarness) -> AdornmentLabel? {
    board.editor.adornmentFrames(of: group).map(\.label).first { $0.systemImage == "plus" }
}
