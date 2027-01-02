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
import LanguageModels
import Mentions
import Scheduling
import Selection
import SlashCommands
import SwiftUI
import TableOfContents
import TestKit
import Titles
import Topology

/// What each card says in a test, by hand, and the pages opened, in place of GitHub and a browser. A stack, a repository or a search nobody gave words says what
/// the scripted GitHub does (`github`), as the app's cards do.
@MainActor
final class CardDesk {
    var faces: [PullName: CardFace] = [:]
    var stacks: [PullName: CardFace] = [:]
    var repositories: [RepoName: CardFace] = [:]
    var searches: [SearchText: CardFace] = [:]
    let github = ScriptedGitHub(login: "zed")
    /// What answers words typed in the GitHub field.
    let model = ScriptedLanguageModel()
    let hub: GitHubHub
    private let clock = TestClock()
    private(set) var opened: [URL] = []
    /// The tests' own: the kit reads links from Clipboard's, and no test touches the person's.
    let pasteboard = NSPasteboard.withUniqueName()

    init() {
        let clock = clock
        hub = GitHubHub(client: github, folder: nil, clock: { clock.now })
    }

    /// Two seconds go by: `h`'s cards ask GitHub what they have to, and what that has them ask next.
    func settle(_ h: EditorHarness) { pass(2, h) }

    /// Time passes, the time of day and the board's timers, half a second at a time.
    func pass(_ seconds: Int, _ h: EditorHarness) {
        for _ in 0..<(seconds * 2) {
            clock.advance(0.5)
            h.scheduler.advance(by: .seconds(0.5))
            if hub.isAsking { spinRunLoop(until: { !self.hub.isAsking }) }
        }
    }

    /// Time enough for a pasted link to be asked about and made what it is: that asks in a task of its own, which starts at a turn of the run loop.
    func land(_ h: EditorHarness) {
        for _ in 0..<6 {
            for _ in 0..<4 { spinRunLoop(until: { true }) }
            pass(1, h)
        }
    }

    /// Every plugin a card contributes to, then the kit's; boxes besides (CanvasTesting's), and its freezing (a locked shape, without Locking).
    func plugins() -> [any CanvasPlugin] {
        [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), DrawPlugin(), DrawingsPlugin(), AdornmentsPlugin(), DetailPanelPlugin(),
         AutomationPlugin(), ContextMenusPlugin(), ClipboardPlugin(pasteboard: pasteboard), SlashCommandsPlugin(), TableOfContentsPlugin(), TitlesPlugin(),
         TitleNamesPlugin(), MentionsPlugin(), PortsPlugin(), BoardsPlugin(), SchedulingPlugin(),
         GitHubPullRequestsPlugin(faces: CardFaces { [weak self] record, _ in
             record.typed(as: PullRequestCard.self)?.props.pull.flatMap { self?.faces[$0] }
         }),
         GitHubStacksPlugin(faces: CardFaces { [weak self] record, board in
             record.typed(as: StackCard.self)?.props.of.flatMap { self?.stacks[$0.pull] } ?? board?.face(of: record)
         }),
         GitHubRepositoriesPlugin(faces: CardFaces { [weak self] record, board in
             record.typed(as: RepositoryCard.self)?.props.repo.flatMap { self?.repositories[$0] } ?? board?.face(of: record)
         }),
         GitHubSearchesPlugin(faces: CardFaces { [weak self] record, board in
             record.typed(as: SearchCard.self)?.props.query.flatMap { self?.searches[$0] } ?? board?.face(of: record)
         }),
         GitHubItemsPlugin(), GitHubAskingPlugin(prompt: "Find it."), LanguageModelsPlugin(model: model),
         GitHubPlugin(hub: hub, open: { [weak self] in self?.opened.append($0) }), FreezingPlugin(log: RefusalLog())]
    }

    /// An empty board, 1000 × 800 at 100% (view points are world units), the kit on unless `on` is false.
    func harness(on: Bool = true, file: CanvasFile = CanvasFile()) throws -> EditorHarness {
        let h = try EditorHarness(plugins: plugins(), file: file)
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        if on {
            h.editor.turn(GitHubKit.self, on: true)
            h.editor.undoHistory.seal()
        }
        return h
    }

    func paste(_ text: String, in h: EditorHarness) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        h.editor.perform(.paste)
    }

    isolated deinit { pasteboard.releaseGlobally() }
}

/// The dot of the person's turn.
let turnBlue = [10, 122, 255]

/// The faces the approved pictures show, and one for each trouble.
enum HandFaces {
    static func quiet(_ who: String, _ number: Int, _ size: String, comments: Int? = nil) -> CardFace.Line {
        CardFace.Line(nil, "\(who)  #\(number)", trailing: size, isQuiet: true, comments: comments)
    }

    static let pushed = CardFace(isYours: true, title: "Add refunds to orders", lines: [
        .init(.pushed, "priya pushed since your review", trailing: "40 min"), .init(.passed, "24 checks passed"), quiet("priya", 431, "+836 −41"),
    ], head: "9c1d2ef000")
    static let review = CardFace(isYours: true, title: "Email a receipt for refunds", lines: [
        .init(.yourTurn, "Waiting on you", trailing: "1 day"), .init(.passed, "24 checks passed"), quiet("lena", 455, "+148 −12"),
    ])
    static let failed = CardFace(title: "Upgrade to React 20", lines: [
        .init(nil, "Waiting on sam", trailing: "20 hours"), .init(.failed, "e2e failed", trailing: "1 of 31"), quiet("sam", 428, "+96 −88", comments: 3),
    ])
    static let ready = CardFace(isYours: true, title: "Faster product search", lines: [
        .init(.ready, "Ready to merge", trailing: "2 hours"), .init(.passed, "31 checks passed"), quiet("you", 419, "+562 −214"),
    ])
    static let waiting = CardFace(title: "Show stock on the cart page", lines: [
        .init(nil, "Waiting on priya", trailing: "3 hours"), .init(.passed, "24 checks passed"), quiet("you", 458, "+88 −9"),
    ])
    static let merged = CardFace(title: "Retry failed webhooks", lines: [
        .init(.merged, "Merged", trailing: "yesterday"), .init(.branch, "into main"), quiet("you", 436, "+220 −35"),
    ])
    /// The login stack: two merged, the next failing its migrations, a draft on top.
    static let stack = CardFace(isYours: true, title: "New login", note: "2 of 4 merged", lines: [.init(.failed, "#451 migrations failed", trailing: "20 min")], rows: [
        .init(name: name("acme/shop#452"), title: "Delete the old sessions table", words: "Draft", checks: .init(.passed, "24 passed"), place: .open),
        .init(name: name("acme/shop#451"), title: "Switch accounts to the new login", words: "Approved", checks: .init(.failed, "migrations failed"), place: .next),
        .init(name: name("acme/shop#450"), title: "Add the new login", words: "Merged yesterday", checks: nil, place: .merged),
        .init(name: name("acme/shop#447"), title: "Add the session model", words: "Merged Sunday", checks: nil, place: .merged),
    ], base: "main")
    /// Nobody's turn: the lowest waits on priya.
    static let waitingStack = CardFace(title: "Search rewrite", note: "0 of 2 merged", lines: [.init(nil, "#461 Waiting on priya", trailing: "3 hours")], rows: [
        .init(name: name("acme/shop#462"), title: "Index brands", words: "Draft", checks: .init(.running, "3 of 24 passed"), place: .open),
        .init(name: name("acme/shop#461"), title: "Index products", words: "Waiting on priya", checks: .init(.passed, "24 passed"), place: .next),
    ], base: "main")
    static let red = CardFace(lines: [.init(.failed, "build failed on main", trailing: "22 min"), .init(.release, "v4.12.0", trailing: "yesterday"),
                                                     .init(.pulls, "18 open pull requests")])
    static let passing = CardFace(lines: [.init(.passed, "main is passing", trailing: "48 min"), .init(.release, "v4.12.0", trailing: "yesterday"),
                                          .init(.pulls, "18 open pull requests")])
    /// A search with more than its card shows: 20 found, six of them listed here.
    static let search = CardFace(note: "20 found", found: [
        found("acme/shop#431", "Refunds fail on partial orders", .issue, "open issue"),
        found("acme/web#428", "Retry the webhook on a 502", .pulls, "open pull request"),
        found("acme/shop#460", "Checkout hangs on Safari", .issue, "open issue"),
        found("acme/shop#455", "Email a receipt for refunds", .draft, "draft pull request"),
        found("acme/web#419", "Faster product search", .merged, "merged pull request"),
        found("acme/shop#402", "Stock goes below zero", .done, "closed issue"),
    ], count: 20)
    static func found(_ text: String, _ title: String, _ mark: CardFace.Mark, _ words: String) -> CardFace.Found {
        let name = name(text)
        return .init(name: FoundName(repo: name.repo, number: name.number, isIssue: words.contains("issue")), title: title, mark: mark, words: words)
    }
    static let said = CardFace(isYours: true, title: "Switch accounts to the new login", lines: [
        .init(.failed, "migrations failed", trailing: "20 min"), .init(.approved, "Approved"), quiet("you", 451, "+310 −120"),
    ], says: "#440 already used migration 0142.")
}

extension EditorHarness {
    /// A pull request's card at `corner`, in a step of its own.
    @discardableResult
    func card(_ name: String?, at corner: CGPoint = CGPoint(x: 100, y: 100), _ change: (inout PullRequestCard) -> Void = { _ in }) -> ShapeID {
        var props = PullRequestCard(frame: CGRect(origin: corner, size: CGSize(width: 360, height: 121)), pull: name.flatMap { PullName($0) })
        change(&props)
        let record = ShapeRecord(props)
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }

    /// A stack's card at (100, 100), in a step of its own; as tall as four rows need, unless it says.
    @discardableResult
    func stack(_ name: String?, height: CGFloat = 289, heading: String = "") -> ShapeID {
        let record = ShapeRecord(StackCard(frame: CGRect(x: 100, y: 100, width: 360, height: height), of: name.flatMap { StackName($0) }, heading: heading))
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }

    /// A search's card at (100, 100), in a step of its own.
    @discardableResult
    func search(_ text: String?, height: CGFloat = 162) -> ShapeID {
        let record = ShapeRecord(SearchCard(frame: CGRect(x: 100, y: 100, width: 360, height: height), query: text.flatMap { SearchText($0) }))
        editor.transact { $0.insert(record) }
        editor.undoHistory.seal()
        return record.id
    }

    var searches: [ShapeRecord<SearchCard>] { editor.document.shapes.compactMap { $0.typed(as: SearchCard.self) } }
    var stacks: [ShapeRecord<StackCard>] { editor.document.shapes.compactMap { $0.typed(as: StackCard.self) } }
    var repositories: [ShapeRecord<RepositoryCard>] { editor.document.shapes.compactMap { $0.typed(as: RepositoryCard.self) } }
    var cards: [ShapeRecord<PullRequestCard>] { editor.document.shapes.compactMap { $0.typed(as: PullRequestCard.self) } }
    var pulls: [String?] { cards.map { $0.props.pull?.text } }

    /// A command typed in the command bar, on the selection or, with none, on every shape on the board.
    @discardableResult
    func slash(_ name: String, _ text: String = "") -> Bool {
        let ids = editor.selectedShapeIDs
        let target: SlashTarget = ids.isEmpty ? .everything(editor.document.shapes.map(\.id)) : .selection(ids)
        return editor.slashCommands?.run(name, for: target, with: SlashArguments(text)) ?? false
    }

    /// The pill at a card's top right, if it shows one.
    func drawnPill(of id: ShapeID) -> AdornmentLabel? {
        editor.adornmentFrames(of: id).map(\.label).first { $0.systemImage == "square.stack" }
    }
}

/// Whether any pixel of `rect` is about `color`.
@MainActor func has(_ color: [Int], _ rep: NSBitmapImageRep, in rect: CGRect, within tolerance: Int = 30) -> Bool {
    stride(from: rect.minY, to: rect.maxY, by: 1).contains { y in
        stride(from: rect.minX, to: rect.maxX, by: 1).contains { x in
            zip(pixel(rep, at: CGPoint(x: x, y: y)), color).allSatisfy { abs($0 - $1) <= tolerance }
        }
    }
}

/// How many pixels of `rect` aren't its paper, which is at `paper`.
@MainActor func ink(_ rep: NSBitmapImageRep, in rect: CGRect, paper: CGPoint = CGPoint(x: 300, y: 104)) -> Int {
    let ground = pixel(rep, at: paper)
    var count = 0
    for y in stride(from: rect.minY, to: rect.maxY, by: 1) {
        for x in stride(from: rect.minX, to: rect.maxX, by: 1) where zip(pixel(rep, at: CGPoint(x: x, y: y)), ground).contains(where: { abs($0 - $1) > 24 }) { count += 1 }
    }
    return count
}

/// The canvas and the panel side by side in an unshown window, as the app places them, on real time: SwiftUI's updates land while the main run loop
/// runs (`window.spin`).
@MainActor
final class CardWindow {
    let editor: CanvasEditor
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
    let canvas: CanvasView
    let hosting: NSView

    init(_ desk: CardDesk, file: CanvasFile = CanvasFile()) throws {
        editor = try CanvasEditor(registry: Registry(plugins: desk.plugins()), file: file, scheduler: TaskScheduler())
        editor.turn(GitHubKit.self, on: true)
        editor.undoHistory.seal()
        window.isReleasedWhenClosed = false
        canvas = CanvasView(editor: editor)
        canvas.frame = CGRect(x: 0, y: 0, width: 1000 - DetailStyle.idealWidth, height: 600)
        let canvas = canvas, window = window
        hosting = NSHostingView(rootView: DetailPanelView(editor: editor, onExit: { [weak window, weak canvas] in
            if let canvas { window?.makeFirstResponder(canvas) }
        }))
        hosting.frame = CGRect(x: 1000 - DetailStyle.idealWidth, y: 0, width: DetailStyle.idealWidth, height: 600)
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 600))
        root.addSubview(canvas)
        root.addSubview(hosting)
        window.contentView = root
        window.makeFirstResponder(canvas)
        window.settle()
    }

    /// The field a new card is named in, while it's open.
    var field: NSTextView? { canvas.descendants(NSTextView.self).first }
}
