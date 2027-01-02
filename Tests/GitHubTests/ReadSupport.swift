import Adornments
import AppKit
import Automation
import Boards
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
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

// What the commands' tests run in: a board with the kit as the app has it, on a scripted GitHub and a time of day moved by hand, and the
// commands run on it as the app's command server runs them.

/// A box that's a group: it holds cards, has a title and may ask a question.
struct Basket: BoxShapeProps {
    static let kind: ShapeKind = "basket"
    static let properties = Properties<Basket> {
        Property("frame", \.frame).required()
    }
    var frame: CGRect
}
extension Basket {
    init() { self.init(frame: .zero) }
}
private struct BasketStub {}
extension BasketStub: ShapeDefinition {
    func render(_: ShapeRecord<Basket>, in _: RenderContext) {}
}
extension BasketStub: ShapeContaining {}

/// Groups.
private struct BasketsPlugin: CanvasPlugin {
    var id: PluginID { "test-baskets" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(BasketStub()) { $0.title() }
    }
}

/// A board with the kit on, in a window, as zed.
@MainActor
final class Agents {
    let github = ScriptedGitHub(login: "zed")
    let clock = TestClock()
    let hub: GitHubHub
    let h: EditorHarness
    /// The tests' own: no test touches the person's.
    private let pasteboard = NSPasteboard.withUniqueName()
    private var placed = 0

    /// What answers are kept in: give a second board the first's, for another board file on the same Mac.
    let folder: URL

    init(folder: URL? = nil) throws {
        let folder = folder ?? temporaryFolder()
        self.folder = folder
        let clock = clock
        let hub = GitHubHub(client: github, folder: folder, clock: { clock.now })
        self.hub = hub
        let pasteboard = pasteboard
        let plugins: [any CanvasPlugin] = [
            KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), QueriesPlugin(), FixturesPlugin(), DrawPlugin(), DrawingsPlugin(), AdornmentsPlugin(), DetailPanelPlugin(),
            AutomationPlugin(), ContextMenusPlugin(), ClipboardPlugin(pasteboard: pasteboard), SlashCommandsPlugin(), TableOfContentsPlugin(), TitlesPlugin(),
            TitleNamesPlugin(), MentionsPlugin(), PortsPlugin(), BoardsPlugin(), SchedulingPlugin(), GitHubPullRequestsPlugin(), GitHubStacksPlugin(),
            GitHubRepositoriesPlugin(), GitHubSearchesPlugin(), GitHubItemsPlugin(), GitHubPlugin(hub: hub, open: { _ in }), GitHubValuesPlugin(), BasketsPlugin(),
        ]
        h = try EditorHarness(plugins: plugins)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        h.editor.turn(GitHubKit.self, on: true)
        h.editor.undoHistory.seal()
        github.branches["acme/shop/main"] = BranchFacts(name: "main", head: commit("6b0a3f1"), headAt: .ago(hours: 3))
    }

    isolated deinit { pasteboard.releaseGlobally() }

    var editor: CanvasEditor { h.editor }

    // MARK: The board

    private func corner() -> CGPoint {
        defer { placed += 1 }
        return CGPoint(x: CGFloat(placed % 2) * 420 + 40, y: CGFloat(placed / 2) * 200 + 60)
    }

    private func insert<P: ShapeProps & BoxShapeProps>(_ props: P) -> ShapeID {
        let record = ShapeRecord(props)
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }

    @discardableResult
    func card(_ text: String, says: String? = nil, about: String? = nil, drawn: String? = nil) -> ShapeID {
        insert(PullRequestCard(frame: CGRect(origin: corner(), size: CGSize(width: 360, height: 121)), pull: name(text), says: says, saysAbout: about,
                               drawn: drawn))
    }

    @discardableResult
    func stackCard(_ text: String, heading: String = "") -> ShapeID {
        insert(StackCard(frame: CGRect(origin: corner(), size: CGSize(width: 360, height: 160)), of: StackName(name(text)), heading: heading))
    }

    @discardableResult
    func repositoryCard(_ text: String) -> ShapeID {
        insert(RepositoryCard(frame: CGRect(origin: corner(), size: CGSize(width: 360, height: 121)), repo: repo(text)))
    }

    @discardableResult
    func searchCard(_ text: String) -> ShapeID {
        insert(SearchCard(frame: CGRect(origin: corner(), size: CGSize(width: 360, height: 162)), query: SearchText(text)))
    }

    /// A group around `ids`, named, asking `question` where it says one.
    @discardableResult
    func group(_ title: String, around ids: [ShapeID], asking question: String? = nil) -> ShapeID {
        let frame = ids.compactMap { editor.document[$0]?.box }.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -20, dy: -20)
        let box = insert(Basket(frame: ids.isEmpty ? CGRect(origin: corner(), size: CGSize(width: 200, height: 100)) : frame))
        editor.transact { transaction in
            transaction.setContainer(ids, to: box)
            transaction.update(box) {
                $0[TitleProperty.self] = title
                $0[GroupAsks.self] = question.flatMap(GroupQuestion.init)
            }
        }
        editor.undoHistory.seal()
        return box
    }

    /// zed's stack of #447 (merged by zed an hour ago), #450 and #451, both ready, on GitHub and on a card.
    @discardableResult
    func loginStack(_ change: (inout PullFacts) -> Void = { _ in }) -> ShapeID {
        let facts = stack(["acme/shop#447", "acme/shop#450", "acme/shop#451"], merged: 1)
        var merged = pull("acme/shop#447", "Read accounts from both", by: "zed") { $0.state = .merged }
        merged.mergedAt = .ago(hours: 1)
        merged.mergedBy = "zed"
        var next = readyPull("acme/shop#450", change)
        var top = readyPull("acme/shop#451")
        for index in [0, 1, 2] {
            if index == 0 { merged.stack = facts } else if index == 1 { next.stack = facts } else { top.stack = facts }
        }
        github.put([merged, next, top])
        return stackCard("acme/shop#447", heading: "Login")
    }

    // MARK: Commands

    static func id(_ id: ShapeID) -> String { "#\(id)" }

    /// A command, as the command line spells it.
    func run(_ command: String, _ arguments: String..., file: StaticString = #fileID, line: UInt = #line) throws -> Result<JSON, RPCError> {
        try run(command, arguments, file: file, line: line)
    }

    private func run(_ command: String, _ arguments: [String], file: StaticString, line: UInt) throws -> Result<JSON, RPCError> {
        let spec = try require(editor.registry.automationCommands.first { $0.name == command }, "no command \(command)", file: file, line: line)
        let params = try spec.params(from: arguments, standardInput: { "" })
        let editor = editor
        return try awaitResult(file: file, line: line) { () async -> Result<JSON, RPCError> in
            do throws(RPCError) {
                return .success(try await editor.registry.runAutomationCommand(command, params: .object(params), editor: editor))
            } catch {
                return .failure(error)
            }
        }
    }

    @discardableResult
    func answer(_ command: String, _ arguments: String..., file: StaticString = #fileID, line: UInt = #line) throws -> JSON {
        try run(command, arguments, file: file, line: line).get()
    }

    /// Why a command that should fail did.
    func refusal(_ command: String, _ arguments: String..., file: StaticString = #fileID, line: UInt = #line) throws -> String {
        try refusal(command, arguments: arguments, file: file, line: line)
    }

    func refusal(_ command: String, arguments: [String], file: StaticString = #fileID, line: UInt = #line) throws -> String {
        switch try run(command, arguments, file: file, line: line) {
        case .success(let json):
            expect(false, "\(command) should have been refused, and said \(json.compactText)", file: file, line: line)
            return ""
        case .failure(let error):
            return "\(error.data?["reason"]?.stringValue ?? ""): \(error.message)"
        }
    }

    func read(_ arguments: String..., file: StaticString = #fileID, line: UInt = #line) throws -> JSON {
        try run("github", arguments, file: file, line: line).get()
    }

    /// The card of `id` as the read has it.
    func shown(_ id: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws -> JSON {
        let cards = try read(file: file, line: line)["cards"]?.arrayValue ?? []
        return try require(cards.first { $0["id"]?.stringValue == Self.id(id) }, "no card in the read", file: file, line: line)
    }

    /// The verdict on landing the card of `id`: "yes" with the number, or every reason.
    func land(_ id: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws -> [String] {
        let land = try shown(id, file: file, line: line)["land"]
        if let number = land?["number"]?.numberValue { return ["yes #\(Int(number))"] }
        return land?["no"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// The yes to the login stack as it is, as an agent gives it.
    func allowLogin(_ id: ShapeID, file: StaticString = #fileID, line: UInt = #line) throws {
        try answer("github allow land", "--card", Self.id(id), "--at", "450@9c1d2ef 451@9c1d2ef", file: file, line: line)
    }

    /// A menu over the cards of `ids`, opened by a right-click on the first.
    func menu(_ ids: [ShapeID]) throws -> NSMenu {
        editor.selectedShapeIDs = ids
        let frame = try require(editor.document[ids[0]]?.box)
        return try require(h.secondaryClick(at: CGPoint(x: frame.minX + 20, y: frame.minY + 20)))
    }

    /// The items of a card's menu about what an agent may do.
    func allowances(_ ids: ShapeID...) throws -> [String] {
        try menu(ids).outline.filter { $0.contains("Land When Green") || $0.contains("Re-run Flaky Checks") }
    }
}
